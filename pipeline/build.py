"""Daily build: download Rami Levy transparency files and publish static JSON.

Output (in --out):
  meta.json                 generation info
  categories.json           category list for the app
  products.json             tidy names, brands and groups of substitutes by barcode (pipeline/ai/full.py, and
                            tidy_new.py for products that came later)
  tidy-requests.json        products still without a tidy name, as requests for the Worker (pipeline/ai/tidy_worker.js)
  stores.json               all stores with coordinates and deal counts
  deals/<storeId>.json      ranked deals (>= MIN_EXPORT_PCT) for one store
  catalog/<storeId>.json    every product in the store (compact rows) for search / tracking / barcode
  history/<storeId>.json    daily regular and deal price per product over 30 days, for the price graph

Stores that are not built in this run (for example the nightly-only stores during a 3-hourly run, or a store
whose download failed) keep their last published files: with --carry-from, they are copied from the live site.

History (in --history, persisted on the `history` branch):
  <storeId>.json.gz         {"prices": {code: {YYYYMMDD: price}}, "promos": {promoId: firstSeen},
                             "dealPrices": {code: {YYYYMMDD: lowest plain deal unit price that day}}}
"""
from __future__ import annotations

import argparse
import gzip
import json
import math
import sys
import time
import traceback
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

sys.path.insert(0, str(Path(__file__).parent))

import geocode  # noqa: E402
import portal  # noqa: E402
import tidy_new  # noqa: E402
from categories import Categorizer  # noqa: E402
from deals import MIN_EXPORT_PCT, build_deals, per_unit, unit_basis  # noqa: E402
from parse import Store, parse_prices, parse_promos, parse_stores  # noqa: E402

TZ = ZoneInfo("Asia/Jerusalem")
HISTORY_DAYS = 30
NEW_PRODUCT_DAYS = 14  # catalog column "new": first seen in the store within this many days
SCHEMA = 1

# A portal file can be well-formed and still empty or nearly empty. Publishing it would wipe the store's prices and
# deals, forget when each deal was first seen, and make the phones forget which deals were hidden.
# Measured on 64 stores (2026-12-21):
#   products: a day never had under 99.8% of the day before (28 days of store 23), so half is far outside normal.
#   promotions: 900-2,700 per store (none in the online warehouse, 39) and they end in big waves: 64% of store 23's
#   deals end on 2027-01-02. If nothing replaced them, 148 of 2,664 (5.6%) would be left, so only under 3% is refused.
MIN_ITEMS_KEPT = 0.5
MIN_PROMOS_KEPT = 0.03
SMALL_COUNT = 100  # below this a share says little (the smallest real store has 2,685 products): only "none" counts
# The history is saved only by a good build, so its last day tells how long the store has been refused. After this
# many days the drop is taken as real and published. A file without any product is never published.
HOLD_DAYS = 7


def dump(path: Path, obj) -> int:
    path.parent.mkdir(parents=True, exist_ok=True)
    # NaN/Infinity are not JSON and the phones can't read them: fail (this store only) and keep the last good file
    data = json.dumps(obj, ensure_ascii=False, separators=(",", ":"), allow_nan=False)
    path.write_text(data, encoding="utf-8")
    return len(data.encode())


def _not_json(const: str):
    raise ValueError(f"{const} is not valid JSON")


def load_history(path: Path) -> dict | None:
    try:
        raw = gzip.decompress(path.read_bytes())
    except FileNotFoundError:
        return None
    try:
        return json.loads(raw, parse_constant=_not_json)
    except json.JSONDecodeError:
        raise
    except ValueError:
        # saved before NaN/Infinity were refused: drop those entries, or the store would fail until they age out
        hist = json.loads(raw, parse_constant=lambda _: None)
        for key in ("prices", "dealPrices"):
            for code, row in hist.get(key, {}).items():
                hist[key][code] = {d: p for d, p in row.items() if p is not None}
        hist["size"] = {c: sz for c, sz in hist.get("size", {}).items() if None not in sz.values()}
        return hist


def save_history(path: Path, hist: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(gzip.compress(json.dumps(hist, separators=(",", ":"), allow_nan=False).encode(), 9))


def history_file(store_id: str, generated: str, prices_h: dict, deal_h: dict, items: dict, deal_since: str) -> dict:
    """Compact price history for the app: per product, the regular price and the deal price as change points.

    rows: [code, [[dayIndex, price], ...], [[dayIndex, dealPrice or null], ...]] over `days` (YYYY-MM-DD).
    A change point holds until the next one; a null deal price = no deal that day. Deal prices exist only
    from `dealSince` on (earlier days are unknown, not "no deal"). Products sold today only.
    """
    days = sorted({d for row in prices_h.values() for d in row} | {d for row in deal_h.values() for d in row})
    ix = {d: i for i, d in enumerate(days)}

    def points(row: dict, fill_none: bool) -> list:
        out, last = [], object()
        for d in days:
            if fill_none and d < deal_since:
                continue
            v = row.get(d)
            if v is None and not fill_none:
                continue  # regular price: a missing day keeps the previous price
            if v != last:
                out.append([ix[d], v])
                last = v
        return out

    rows = []
    for code in items:
        reg = points(prices_h.get(code, {}), False)
        deal = deal_h.get(code)
        rows.append([code, reg, points(deal, True) if deal else []])
    return {
        "schema": SCHEMA,
        "store": store_id,
        "generated": generated,
        "days": [f"{d[:4]}-{d[4:6]}-{d[6:]}" for d in days],
        "dealSince": f"{deal_since[:4]}-{deal_since[4:6]}-{deal_since[6:]}",
        "cols": ["code", "regular", "deal"],
        "rows": rows,
    }


CARRIED_FILES = ("deals", "catalog", "stats")
OPTIONAL_CARRIED = ("history",)  # newer files: a store is still carried over when the live site doesn't have them yet

# Deals anyone gets at the register. Coupons, club, credit card, insurance perks and basket minimums don't count
# as "the price" in the history graph or for price-drop alerts.
CONDITIONAL_TAGS = {"coupon", "club", "credit", "insurance", "minBasket", "complex", "gift"}


def load_config() -> dict:
    return json.loads((Path(__file__).parent / "data" / "config.json").read_text(encoding="utf-8"))


def _fetch(url: str, tries: int = 3) -> bytes:
    if not url.startswith(("http://", "https://")):
        return Path(url).read_bytes()  # a local copy of an earlier site (workflow input restore_run)
    last: Exception | None = None
    for attempt in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "rami-sales-pipeline"})
            with urllib.request.urlopen(req, timeout=60) as r:
                return r.read()
        except Exception as e:  # noqa: BLE001
            last = e
            time.sleep(2 * (attempt + 1))
    raise RuntimeError(f"{url}: {last!r}")


def live_stores(bases: list[str]) -> list[Store]:
    """Store list from the last published stores.json, for runs where the portal has no Stores file
    (seen from 2026-12-20: thousands of PriceFull/PromoFull files listed and no Stores file at all)."""
    for base in bases:
        try:
            live = json.loads(_fetch(f"{base.rstrip('/')}/stores.json"))
        except Exception as e:  # noqa: BLE001
            print(f"  no stores.json at {base} ({e!r})")
            continue
        out = []
        for r in live.get("stores", []):
            sid = r.get("id") if isinstance(r, dict) else None
            if not (isinstance(sid, str) and sid.isascii() and sid.isdigit()):
                continue  # ids become file names; never trust the live site with "../x"
            out.append(Store(id=str(int(sid)), name=str(r.get("name") or ""), address=str(r.get("address") or ""),
                             city=str(r.get("city") or ""), zip="", type=""))
        if out:
            return out
    return []


def carry_over(base: str, out: Path, skip: set[str], fetch=None, threads: int = 8) -> dict[str, dict]:
    """Copy the last published files of every store that has data on the live site and is not in `skip`.

    Returns {store_id: live stores.json row} for the stores that were copied completely.
    """
    fetch = fetch or _fetch
    try:
        live = json.loads(fetch(f"{base}/stores.json"))
    except Exception as e:  # noqa: BLE001 - first deploy, or the site is down: nothing to carry
        print(f"carry-over: no live stores.json ({e!r})")
        return {}
    live_generated = live.get("generated")
    rows = {}
    for r in live.get("stores", []):
        sid = r.get("id") if isinstance(r, dict) else None
        if not (isinstance(sid, str) and sid.isascii() and sid.isdigit()):
            # ids become file names below; never trust the live site with "../x" or similar
            print(f"carry-over: skipping store with bad id {sid!r}")
            continue
        if r.get("hasData") and sid not in skip:
            rows[sid] = r

    def copy(sid: str):
        blobs = {kind: fetch(f"{base}/{kind}/{sid}.json") for kind in CARRIED_FILES}
        for kind in OPTIONAL_CARRIED:
            try:
                # one try: on the first runs after a new file is added, it is missing for every store
                blobs[kind] = fetch(f"{base}/{kind}/{sid}.json", tries=1)
                json.loads(blobs[kind], parse_constant=_not_json)
            except Exception:  # noqa: BLE001 - optional: missing or broken, just not carried
                blobs.pop(kind, None)
        for kind, data in blobs.items():
            json.loads(data, parse_constant=_not_json)  # never republish a truncated or unreadable file
            path = out / kind / f"{sid}.json"
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        return sid

    carried: dict[str, dict] = {}
    with ThreadPoolExecutor(max_workers=threads) as ex:
        futs = {ex.submit(copy, sid): sid for sid in rows}
        for fut in as_completed(futs):
            sid = futs[fut]
            try:
                fut.result()
                row = dict(rows[sid])
                row.setdefault("updated", live_generated)
                carried[sid] = row
            except Exception as e:  # noqa: BLE001
                print(f"  carry-over of store {sid} failed: {e!r}")
    print(f"carry-over: {len(carried)}/{len(rows)} stores copied from {base}")
    return carried


def check_not_gutted(hist: dict | None, n_items: int, n_promos: int, today: str) -> None:
    """Raises when the files hold no products, or far less than the store's last good build (see MIN_ITEMS_KEPT)."""
    if n_items == 0:
        raise RuntimeError("no products in the price file, keeping the last good data")
    last = max((d for row in hist["prices"].values() for d in row), default=None) if hist else None
    if last is None:
        return  # a new store: nothing to compare with
    if (datetime.strptime(today, "%Y%m%d") - datetime.strptime(last, "%Y%m%d")).days >= HOLD_DAYS:
        return
    had_items = sum(1 for row in hist["prices"].values() if last in row)
    for what, now, had, share in (("products", n_items, had_items, MIN_ITEMS_KEPT),
                                  ("promotions", n_promos, len(hist["promos"]), MIN_PROMOS_KEPT)):
        if (now == 0 and had > 0) or (had >= SMALL_COUNT and now < had * share):
            raise RuntimeError(f"only {now} {what}, the last good build ({last}) had {had}: keeping the last good data")


def process_store(store_id, price_file, promo_file, dl, cat, out, hist_dir, today, generated, files=()):
    t0 = time.time()
    if promo_file is None:
        # Without promotions the store would be published with zero deals and replace good data.
        # Failing keeps its last published files (carry-over). Seen on 2026-12-19 when PromoFull files were .locked.
        raise RuntimeError("no usable PromoFull file")
    items = parse_prices(dl.get(price_file.name))
    promos = parse_promos(dl.get(promo_file.name))
    full_items, full_promos = len(items), len(promos)

    # ---- intraday partial updates published after the nightly full files
    applied = []
    for f in portal.deltas_after(list(files), "price", store_id, price_file.ts):
        try:
            items.update(parse_prices(dl.get(f.name)))
            applied.append(f.name)
        except Exception as e:  # noqa: BLE001 - a broken delta must not kill the build
            print(f"  skip delta {f.name}: {e!r}")
    if promo_file:
        by_id = {p.id: p for p in promos}
        for f in portal.deltas_after(list(files), "promo", store_id, promo_file.ts):
            try:
                for p in parse_promos(dl.get(f.name)):
                    by_id[p.id] = p
                applied.append(f.name)
            except Exception as e:  # noqa: BLE001
                print(f"  skip delta {f.name}: {e!r}")
        promos = list(by_id.values())
    # drop promotions that already ended
    iso_now = f"{today[:4]}-{today[4:6]}-{today[6:]}"
    promos = [p for p in promos if not p.end or p.end[:10] >= iso_now]
    # ... and those published ahead of time that haven't started yet: they'd show as live and "new" today
    promos = [p for p in promos if not p.start or p.start[:10] <= iso_now]

    # ---- history: daily regular price + first-seen date per promotion
    hpath = hist_dir / f"{store_id}.json.gz"
    hist = load_history(hpath)
    # the full files are counted before the partial updates, which could hide an empty one
    check_not_gutted(hist, full_items, min(full_promos, len(promos)), today)
    first_run = hist is None
    hist = hist or {"prices": {}, "promos": {}}
    cutoff = (datetime.strptime(today, "%Y%m%d") - timedelta(days=HISTORY_DAYS)).strftime("%Y%m%d")
    prices_h = hist["prices"]
    for code, it in items.items():
        row = prices_h.setdefault(code, {})
        row[today] = it.price
    for code in list(prices_h):
        row = {d: p for d, p in prices_h[code].items() if d > cutoff}
        if row:
            prices_h[code] = row
        else:
            del prices_h[code]
    deal_h = hist.setdefault("dealPrices", {})
    deal_since = hist.setdefault("dealSince", today)  # deal prices are recorded from this day on
    for code in list(deal_h):
        row = {d: p for d, p in deal_h[code].items() if d > cutoff}
        if row:
            deal_h[code] = row
        else:
            del deal_h[code]
    promos_h = hist["promos"]
    iso_today = f"{today[:4]}-{today[4:6]}-{today[6:]}"
    # first day each barcode appeared in this store's price file ("new on the shelf"). Products already
    # there when tracking started have no date, so the first run doesn't mark the whole store as new.
    seen_h = hist.setdefault("firstSeen", {})
    tracking = "productsSince" in hist
    hist.setdefault("productsSince", today)
    for code in items:
        if code not in seen_h:
            seen_h[code] = iso_today if tracking else ""
    iso_cutoff = f"{cutoff[:4]}-{cutoff[4:6]}-{cutoff[6:]}"
    # past the window a date only means "old". Codes missing today are kept, so a product that drops
    # out of one price file isn't marked new when it comes back.
    for c, d in seen_h.items():
        if d and d <= iso_cutoff:
            seen_h[c] = ""
    # package size per barcode, to catch shrinkflation (same product, smaller pack, about the same price)
    size_h = hist.setdefault("size", {})
    for code, it in items.items():
        if it.weighted or it.quantity <= 0:
            continue
        cur = size_h.get(code)
        if cur is None or cur.get("u") != it.unit_of_measure or it.quantity > cur["q"] + 1e-9:
            size_h[code] = {"q": it.quantity, "u": it.unit_of_measure}
        elif it.quantity < cur["q"] - 1e-9 and 0.5 <= it.quantity / cur["q"] <= 0.97:
            before = [p for d, p in sorted(prices_h.get(code, {}).items()) if d < today]
            size_h[code] = {"q": it.quantity, "u": it.unit_of_measure, "prev": cur["q"],
                            "pp": before[-1] if before else it.price, "at": iso_today}
    for code, sz in size_h.items():
        if sz.get("at") and sz["at"] <= iso_cutoff:
            size_h[code] = {"q": sz["q"], "u": sz["u"]}

    def shrink(code, price):
        sz = size_h.get(code)
        if not sz or not sz.get("prev"):
            return None
        pct = (price / sz["q"]) / (sz["pp"] / sz["prev"]) * 100 - 100  # price per unit, now vs before
        return [sz["prev"], sz["q"], round(pct, 1), sz["at"]] if pct >= 3 else None

    new_since = (datetime.strptime(today, "%Y%m%d") - timedelta(days=NEW_PRODUCT_DAYS)).strftime("%Y-%m-%d")
    for p in promos:
        if p.id not in promos_h:
            # On the very first run we don't know what is new; fall back to the promo start date.
            promos_h[p.id] = p.start[:10] if first_run and p.start else iso_today
    active = {p.id for p in promos}
    hist["promos"] = {k: v for k, v in promos_h.items() if k in active}

    def min30(code):
        row = prices_h.get(code)
        return min(row.values()) if row else None

    # ---- deals
    deals = build_deals(promos, items, cat, hist["promos"], iso_today)
    for d in deals:
        for it in d["items"]:
            m = min30(it["code"])
            if m is not None and m < it["regular"] - 0.01:
                it["min30"] = m
    # lowest unconditional deal price per product today (several runs a day keep the lowest)
    for d in deals:
        if set(d["tags"]) & CONDITIONAL_TAGS:
            continue
        for it in d["items"]:
            if it.get("complex") or it["code"] not in items or it["promo"] >= it["regular"]:
                continue
            row = deal_h.setdefault(it["code"], {})
            row[today] = min(row.get(today, it["promo"]), it["promo"])
    dump(out / "history" / f"{store_id}.json", history_file(store_id, generated, prices_h, deal_h, items, deal_since))
    dump(out / "deals" / f"{store_id}.json", {
        "schema": SCHEMA,
        "store": store_id,
        "generated": generated,
        "source": {"prices": price_file.name, "promos": promo_file.name if promo_file else None, "deltas": applied},
        "minPct": MIN_EXPORT_PCT,
        "deals": deals,
    })

    # ---- catalog (compact rows) + set of codes currently on promotion
    on_promo: dict[str, str] = {}
    for d in deals:
        for it in d["items"]:
            on_promo.setdefault(it["code"], d["id"])
    rows = []
    for code, it in items.items():
        basis = unit_basis(it)
        m = min30(code)
        rows.append([
            code,
            it.name,
            it.manufacturer,
            it.price,
            basis[0] if basis else None,
            per_unit(it.price, basis),
            list(cat(it.name)),
            m if m is not None and m < it.price - 0.01 else None,
            on_promo.get(code),
            seen_h.get(code) if seen_h.get(code, "") > new_since else None,
            1 if it.weighted else 0,
            shrink(code, it.price),
        ])
    dump(out / "catalog" / f"{store_id}.json", {
        "schema": SCHEMA,
        "store": store_id,
        "generated": generated,
        "cols": ["code", "name", "manuf", "price", "unit", "perUnit", "cats", "min30", "promoId", "new", "w", "shrink"],
        "rows": rows,
    })
    # category coverage stats (for tuning categories.json)
    import collections
    cov = collections.Counter(c for row in rows for c in row[6])
    uncat = [row[1] for row in rows if not row[6]]
    words = collections.Counter(w for n in uncat for w in n.split()[:2] if len(w) > 2 and not w[0].isdigit())
    dump(out / "stats" / f"{store_id}.json", {
        "items": len(rows),
        "categorized": len(rows) - len(uncat),
        "perCategory": dict(cov.most_common()),
        "topUncategorizedWords": words.most_common(150),
        "dealsUncategorized": [d["desc"] for d in deals if not d["cats"]][:100],
    })
    save_history(hpath, hist)  # last: a store that failed above must not leave its bad price in the history
    good30 = sum(1 for d in deals if d["pct"] >= 30 and d["save"] >= 3)
    return {
        "store": store_id,
        "deltas": len(applied),
        "items": len(items),
        "promos": len(promos),
        "deals": len(deals),
        "good30": good30,
        "secs": round(time.time() - t0, 1),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="site")
    ap.add_argument("--history", default="history")
    ap.add_argument("--stores", help="comma separated store ids or 'all' (default: data/config.json)")
    ap.add_argument("--threads", type=int, default=4)
    ap.add_argument("--carry-from", action="append", default=[],
                    help="site URL or local folder to keep the files of stores not built in this run; "
                         "repeatable, the first source that has a store wins")
    args = ap.parse_args()
    out, hist_dir = Path(args.out), Path(args.history)
    now = datetime.now(TZ)
    today = now.strftime("%Y%m%d")
    generated = now.isoformat(timespec="seconds")

    files = portal.list_files()
    kinds: dict[str, int] = {}
    for f in files:
        kinds[f.kind] = kinds.get(f.kind, 0) + 1
    print(f"listed {len(files)} files {kinds}")
    dl = portal.Downloader()
    stores_files = [f for f in files if f.kind == "stores"]
    if stores_files:
        stores_file = max(stores_files, key=lambda f: f.ts)
        stores = parse_stores(dl.get(stores_file.name))
        stores_src = stores_file.name
    else:
        print("WARNING: the portal has no Stores file, using the store list of the published stores.json")
        stores = live_stores(args.carry_from)
        stores_src = "live stores.json"
        if not stores:
            print("no Stores file on the portal and no published stores.json to fall back on")
            return 1
    print(f"stores: {len(stores)} from {stores_src}")

    price_files = portal.latest_by_store(files, "pricefull")
    promo_files = portal.latest_by_store(files, "promofull")
    config = load_config()
    fixed = [str(int(x)) for x in config["stores"] if x != "all"]
    wanted_list = args.stores.split(",") if args.stores else config["stores"]
    wanted = None if "all" in wanted_list else {str(int(x)) for x in wanted_list}
    targets = [s for s in stores if s.id in price_files and (wanted is None or s.id in wanted)]
    print(f"stores with PriceFull: {len(targets)}")

    cat = Categorizer()
    results, failures = {}, []
    with ThreadPoolExecutor(max_workers=args.threads) as ex:
        futs = {
            ex.submit(process_store, s.id, price_files[s.id], promo_files.get(s.id), dl, cat, out, hist_dir, today, generated, files): s.id
            for s in targets
        }
        for fut in as_completed(futs):
            sid = futs[fut]
            try:
                r = fut.result()
                results[sid] = r
                print(f"  store {sid}: {r}")
            except Exception as e:  # noqa: BLE001
                failures.append(sid)
                print(f"  store {sid} failed, will retry: {e!r}")

    # second chance, one store at a time (parallel downloads sometimes come back corrupted)
    by_id = {s.id: s for s in targets}
    for sid in sorted(failures, key=int):
        s = by_id[sid]
        try:
            r = process_store(s.id, price_files[s.id], promo_files.get(s.id), dl, cat, out, hist_dir, today, generated, files)
            results[sid] = r
            print(f"  store {sid} (retry): {r}")
        except Exception:  # noqa: BLE001
            print(f"  store {sid} FAILED")
            traceback.print_exc()
    failures = [sid for sid in failures if sid not in results]

    carried: dict[str, dict] = {}
    for base in args.carry_from:
        carried.update(carry_over(base.rstrip("/"), out, set(results) | set(carried)))

    coords = geocode.resolve([s for s in stores if s.id in results or s.id in carried])
    store_rows = []
    for s in stores:
        c = coords.get(s.id, {})
        r = results.get(s.id)
        old = carried.get(s.id)
        if r is None and old is not None:
            store_rows.append({
                "id": s.id,
                "name": s.name,
                "address": s.address,
                "city": s.city,
                "lat": c.get("lat"),
                "lon": c.get("lon"),
                "coordSrc": c.get("src"),
                "hasData": True,
                "deals": old.get("deals", 0),
                "items": old.get("items", 0),
                "updated": old.get("updated"),
                "fixed": s.id in fixed,
            })
            continue
        store_rows.append({
            "id": s.id,
            "name": s.name,
            "address": s.address,
            "city": s.city,
            "lat": c.get("lat"),
            "lon": c.get("lon"),
            "coordSrc": c.get("src"),
            "hasData": r is not None,
            "deals": r["deals"] if r else 0,
            "items": r["items"] if r else 0,
            "updated": generated if r else None,
            "fixed": s.id in fixed,
        })
    for row in store_rows:  # shared by all stores: one bad coordinate or carried count must not fail the run
        for k, v in row.items():
            if isinstance(v, float) and not math.isfinite(v):
                row[k] = None
    dump(out / "stores.json", {
        "schema": SCHEMA,
        "generated": generated,
        "defaultStore": "23",
        "fixedStores": fixed,
        "stores": store_rows,
    })
    dump(out / "categories.json", {"schema": SCHEMA, "categories": cat.public()})
    tidy_new.publish(out, args.carry_from or [], _fetch)
    dump(out / "meta.json", {
        "schema": SCHEMA,
        "generated": generated,
        "date": today,
        "storesFile": stores_src,
        "storesOk": len(results),
        "storesFailed": failures,
        "storesCarried": sorted(carried, key=int),
    })
    (out / "index.html").write_text(
        "<!doctype html><meta charset=utf-8><title>rami-sales data</title>"
        f"<p dir=rtl>נתוני מבצעים רמי לוי · עודכן {generated} · {len(results)} סניפים עודכנו, {len(carried)} מריצה קודמת."
        " <a href=stores.json>stores.json</a> · <a href=deals/23.json>deals/23.json</a></p>",
        encoding="utf-8",
    )
    located = sum(1 for r in store_rows if r["lat"] is not None)
    print(f"done: {len(results)} ok, {len(failures)} failed, {len(carried)} carried, {located}/{len(store_rows)} stores located")
    # fail the run (so GitHub emails) only if most stores failed
    return 1 if len(results) < max(1, len(targets) // 2) else 0


if __name__ == "__main__":
    sys.exit(main())
