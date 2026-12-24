"""The whole catalog through Sonnet: SQL for the Worker's D1 (see worker.js).

usage: python pipeline/ai/full.py clean catalog.json out-dir
       python pipeline/ai/full.py groups answers.sql out-dir
       python pipeline/ai/full.py publish answers.sql out-dir
clean writes products.json (the snapshot that ids point into) and clean.sql. Phase 1 is a mix of everyday categories, to
check before the rest is let go (UPDATE jobs SET go = 1). groups reads an export of the answered jobs and writes
cleaned.json and groups.sql: look-alikes by our category and the first word of the tidy type. publish
writes pipeline/data/products.json, which build.py puts on the site as products.json for the app.
"""
import json
import re
import sqlite3
import sys
from pathlib import Path

import sample as smp
import trial

# What the family buys most first, so stopping early still leaves the useful part done
ORDER = ["milk", "eggs", "bread", "cheese", "yogurt", "butter", "vegetables", "fruit", "chicken", "beef", "fish", "deli",
         "rice_pasta", "oil", "canned", "sauces_spices", "flour_sugar", "cereal", "spreads", "coffee_tea", "soft_drinks",
         "snacks", "sweets", "cakes", "frozen_veg", "frozen_meals", "ice_cream", "cleaning", "plant_milk", "choco_milk"]
PHASE1_PER_CATEGORY = 2
# As in the app's safe_swap.dart: things nobody swaps by kind alone
NEVER_SWAP = {"baby", "hygiene", "alcohol", "disposables", "home_textile", "fruit", "cakes", "sweets"}
GROUP_BATCH = 45  # products in one groups request


def products(catalog: dict) -> list[dict]:
    ix = {c: i for i, c in enumerate(catalog["cols"])}
    rank = {c: i for i, c in enumerate(ORDER)}
    items = [smp.item(ix, r, None) for r in catalog["rows"]]
    # by category and name: look-alikes share a request, so they get the same kind of name
    return sorted(items, key=lambda p: (rank.get((p["cats"] or [""])[0], len(ORDER)), p["cats"][:1], p["name"], p["code"]))


def quote(s: str) -> str:
    return "'" + s.replace("'", "''") + "'"


def sql(ts: list[dict], go) -> str:
    """One prompt row per kind (long and shared), one task row per request."""
    out = [f"INSERT OR REPLACE INTO prompts VALUES ({quote(t['kind'])}, {quote(t['system'])}, "
           f"{quote(json.dumps(t['schema'], ensure_ascii=False))}, {quote(t['effort'])});"
           for t in {t["kind"]: t for t in ts}.values()]
    out += [f"INSERT OR IGNORE INTO jobs (key, kind, user, go) VALUES ({quote(t['key'])}, {quote(t['kind'])}, "
            f"{quote(t['user'])}, {int(go(t))});" for t in ts]
    return "\n".join(out) + "\n"


def first_of_each(ps: list[dict], ts: list[dict]):
    left = {c: PHASE1_PER_CATEGORY for c in ORDER}
    chosen = set()
    for t in ts:
        c = (ps[t["ids"][0]]["cats"] or [""])[0]
        if left.get(c, 0) > 0:
            left[c] -= 1
            chosen.add(t["key"])
    return lambda t: t["key"] in chosen


def answers(export: str, kind: str) -> list[dict]:
    """The answered jobs of one kind, from a D1 export."""
    db = sqlite3.connect(":memory:")
    db.executescript(export)
    return [json.loads(a) for (a,) in db.execute("SELECT answer FROM jobs WHERE kind = ? AND ok = 1 ORDER BY key", (kind,))]


def group_batches(ps: list[dict], cleaned: dict[int, dict]) -> list[list[int]]:
    """Ids to judge together. Small kinds of one category share a request; only a kind over the limit is split."""
    kinds: dict[tuple, list[int]] = {}
    for i, c in cleaned.items():
        cats = ps[i]["cats"]
        if cats and c["type"].strip() and not NEVER_SWAP & set(cats):
            kinds.setdefault((cats[0], c["type"].split()[0]), []).append(i)
    out: list[list[int]] = []
    last = None
    for (cat, _), ids in sorted(kinds.items()):
        if len(ids) < 2:
            continue
        ids.sort(key=lambda i: (cleaned[i]["type"], cleaned[i]["name"], i))
        if cat == last and len(out[-1]) + len(ids) <= GROUP_BATCH:
            out[-1] += ids
        else:
            parts = -(-len(ids) // GROUP_BATCH)
            out += [ids[len(ids) * n // parts:len(ids) * (n + 1) // parts] for n in range(parts)]
        last = cat
    return [sorted(b) for b in out]


def group_tasks(ps: list[dict], cleaned: dict[int, dict]) -> list[dict]:
    rank = {c: i for i, c in enumerate(ORDER)}
    batches = sorted(group_batches(ps, cleaned), key=lambda b: (rank.get(ps[b[0]]["cats"][0], len(ORDER)), b))
    return [{"key": f"groups-{n:04d}", "kind": "groups", "ids": ids, "system": trial.GROUPS,
             "user": trial.rows(ps, ids), "schema": trial.GROUPS_SCHEMA, "effort": "medium"}
            for n, ids in enumerate(batches)]


def clean_main(src: str, out: Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    ps = products(json.loads(Path(src).read_text(encoding="utf-8")))
    cats = json.loads((trial.HERE.parent / "data" / "categories.json").read_text(encoding="utf-8"))
    ts = trial.tasks(ps, cats["categories"] if isinstance(cats, dict) else cats)
    for t in ts:
        t["key"] = f"clean-{t['ids'][0]:05d}"  # five digits: the Worker takes them in this order
    go = first_of_each(ps, ts)
    (out / "products.json").write_text(json.dumps(ps, ensure_ascii=False), encoding="utf-8")
    (out / "clean.sql").write_text(sql(ts, go), encoding="utf-8")
    print(len(ps), "products,", len(ts), "requests,", sum(map(go, ts)), "in phase 1")


def groups_main(src: str, out: Path) -> None:
    ps = json.loads((out / "products.json").read_text(encoding="utf-8"))
    cleaned = {p["id"]: p for a in answers(Path(src).read_text(encoding="utf-8"), "clean") for p in a["products"]}
    ts = group_tasks(ps, cleaned)
    (out / "cleaned.json").write_text(json.dumps([cleaned.get(i) for i in range(len(ps))], ensure_ascii=False),
                                      encoding="utf-8")
    (out / "groups.sql").write_text(sql(ts, lambda t: True), encoding="utf-8")
    print(len(cleaned), "of", len(ps), "tidy;", len(ts), "requests over", sum(len(t["ids"]) for t in ts), "products")


# Read by eye and dropped: with and without MSG, clear and creamy, or whole and white flour in one group
DROPPED = {"קמח חיטה 80%", "מרק בצל", "מרק פטריות", "אבקת מרק בטעם עוף", "מרק עוף אמיתי"}
MEAT = {"chicken", "beef", "deli"}
# "מה" and "בד" only at the end, where the file cuts names
KASHRUT = {"מהדרין": r"מהד(?:ר|רי|רין)?(?![א-ת])|(?<![א-ת])מה$", "בדץ": r"(?<![א-ת])בד[\"״']*ץ|(?<![א-ת])בד$",
           "מחפוד": r"(?<![א-ת])מחפ(?:ו|וד)?(?![א-ת])", "לפסח": r"לפסח|נטול חמץ"}


def kashrut(p: dict) -> frozenset:
    """The supervision the file's own words name. Only for keeping products apart, never to say anything about it."""
    text = f"{p['maker'] or ''} {p['name']}"
    found = {k for k, r in KASHRUT.items() if re.search(r, text)}
    if MEAT & set(p["cats"]) and re.search(r"(?<![א-ת])(?:חלק|גלאט)(?![א-ת])", text):
        found.add("חלק")
    return frozenset(found)


def swap_groups(ps: list[dict], groups: list[dict]) -> list[list[int]]:
    out = []
    for g in groups:
        if g["label"] in DROPPED:
            continue
        parts: dict[frozenset, list[int]] = {}
        for i in g["ids"]:
            parts.setdefault(kashrut(ps[i]), []).append(i)
        out += [ids for ids in parts.values() if len(ids) > 1]
    return out


def shown_name(c: dict) -> str | None:
    """None when a cut word hides something that matters: there the file's own name says more, since the tidy one drops
    the cut part."""
    name, size = c["name"].strip(), (c["size"] or "").strip()
    return None if c["unsure"] or not name else name if not size or size in name else f"{name}, {size}"


def published(ps: list[dict], cleaned: list[dict], groups: list[list[int]]) -> dict:
    """Rows of code, name to show, brand, group."""
    group = {i: n for n, ids in enumerate(groups) for i in ids}
    rows = [[p["code"], shown_name(c), c["brand"], group.get(i)] for i, (p, c) in enumerate(zip(ps, cleaned))]
    return {"schema": 1, "cols": ["code", "name", "brand", "group"], "rows": sorted(rows, key=lambda r: r[0])}


def publish_main(src: str, out: Path) -> None:
    ps, cleaned = (json.loads((out / n).read_text(encoding="utf-8")) for n in ("products.json", "cleaned.json"))
    export = Path(src).read_text(encoding="utf-8")
    groups = swap_groups(ps, [g for a in answers(export, "groups") for g in a["groups"]])
    data = published(ps, cleaned, groups)
    # one product a line, so a later run shows in git what changed
    body = ",\n".join(json.dumps(r, ensure_ascii=False, separators=(",", ":")) for r in data["rows"])
    head = json.dumps({k: v for k, v in data.items() if k != "rows"}, ensure_ascii=False)[:-1]
    (trial.HERE.parent / "data" / "products.json").write_text(f'{head}, "rows": [\n{body}\n]}}\n', encoding="utf-8")
    print(len(ps), "products,", sum(r[1] is not None for r in data["rows"]), "names,", len(groups), "groups over",
          sum(map(len, groups)))


if __name__ == "__main__":
    {"clean": clean_main, "groups": groups_main, "publish": publish_main}[sys.argv[1]](sys.argv[2], Path(sys.argv[3]))
