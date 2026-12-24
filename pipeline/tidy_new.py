"""Tidy names and substitute groups for products that came after the big run (ai/full.py).

The build writes what is missing to tidy-requests.json on the site. A Worker (ai/tidy_worker.js) sends those requests
through claude-gateway once a day, names daily and groups on Sundays, and serves the answers. The next build adds them
to products.json. So nothing here needs a key, and everything is worked out again from the answers on every build.
"""
from __future__ import annotations

import hashlib
import json
import sys
from collections import Counter
from pathlib import Path

HERE = Path(__file__).parent
sys.path.insert(0, str(HERE / "ai"))

import full  # noqa: E402
import sample as smp  # noqa: E402
import trial  # noqa: E402

STORE = "23"
NEAREST = 20  # products of its kind shown next to the new ones
ANSWERS = "https://rami-tidy.beitar-alerts.workers.dev/answers"


def kind_of(p: dict, types: dict[str, str]) -> tuple | None:
    """Look-alikes: our category and the first word of the type. None for what nobody swaps by kind alone."""
    t = types.get(p["code"], "").split()
    return (p["cats"][0], t[0]) if t and p["cats"] and not full.NEVER_SWAP & set(p["cats"]) else None


def names_from(answers: list[dict]) -> dict[str, dict]:
    """Tidy records by barcode. An answer that skips, repeats or invents an id is left out whole."""
    out = {}
    for a in answers:
        if a["kind"] != "clean" or trial.problems({"kind": "clean", "ids": list(range(len(a["codes"])))}, a["answer"]):
            continue
        for p in a["answer"]["products"]:
            out.setdefault(a["codes"][p["id"]], p)
    return out


def join_groups(group: dict[str, int], answers: list[dict], ps: dict[str, dict]) -> set[str]:
    """Adds to [group] the products each request asked about (its "fresh"), and returns those that were judged. Only they
    move: a product that had a group keeps it, and two groups are never joined."""
    judged: set[str] = set()
    nxt = max(group.values(), default=-1) + 1
    for a in answers:
        if a["kind"] != "groups" or trial.problems({"kind": "groups", "ids": list(range(len(a["codes"])))}, a["answer"]):
            continue
        fresh = set(a["fresh"]) - judged
        judged |= fresh
        for g in a["answer"]["groups"]:
            parts: dict[frozenset, list[str]] = {}
            for i in g["ids"]:
                if (p := ps.get(a["codes"][i])) is not None:
                    parts.setdefault(full.kashrut(p), []).append(p["code"])
            for codes in parts.values():
                new = [c for c in codes if c in fresh and c not in group]
                if not new or len(codes) < 2:
                    continue
                have = Counter(group[c] for c in codes if c in group)
                if have:
                    to = have.most_common(1)[0][0]
                else:
                    to, nxt = nxt, nxt + 1
                    new = codes
                group.update((c, to) for c in new)
    return judged


def request(kind: str, ps: list[dict], fresh: list[str], system: str, schema: dict, effort: str) -> dict:
    codes = [p["code"] for p in ps]
    key = hashlib.sha256(json.dumps([kind, codes, fresh]).encode()).hexdigest()[:16]
    return {"key": f"{kind}-{key}", "kind": kind, "codes": codes, "fresh": fresh, "system": system,
            "user": trial.rows(ps, list(range(len(ps)))), "schema": schema, "effort": effort}


def clean_requests(ps: list[dict], categories: list[dict]) -> list[dict]:
    system = trial.CLEAN.format(categories=", ".join(f"{c['id']} ({c['name']})" for c in categories))
    schema = trial.clean_schema([c["id"] for c in categories])
    return [request("clean", b, [p["code"] for p in b], system, schema, "low")
            for b in (ps[i:i + trial.BATCH] for i in range(0, len(ps), trial.BATCH))]


def group_requests(fresh: list[dict], ps: dict[str, dict], types: dict[str, str]) -> list[dict]:
    """New products next to what they could replace. Kinds of one category share a request, as in the big run."""
    kinds: dict[tuple, list[dict]] = {}
    for p in ps.values():
        if (k := kind_of(p, types)) is not None:
            kinds.setdefault(k, []).append(p)
    new = {p["code"] for p in fresh}
    out: list[list[dict]] = []
    last = None
    for k in sorted({k for p in fresh if (k := kind_of(p, types)) is not None}):
        mine = [p for p in kinds[k] if p["code"] in new][:full.GROUP_BATCH // 2]
        words = {w for p in mine for w in f"{types[p['code']]} {p['name']}".split()}
        # the nearest names first, for a kind with more than fits
        others = sorted((p for p in kinds[k] if p["code"] not in new),
                        key=lambda p: (-len(words & set(f"{types[p['code']]} {p['name']}".split())), p["code"]))
        batch = mine + others[:NEAREST]
        if len(batch) < 2:
            continue
        if k[0] == last and len(out[-1]) + len(batch) <= full.GROUP_BATCH:
            out[-1] += batch
        else:
            out.append(batch)
        last = k[0]
    return [request("groups", b, [p["code"] for p in b if p["code"] in new], trial.GROUPS, trial.GROUPS_SCHEMA, "medium")
            for b in out]


def build(base: dict, types: dict[str, str], ps: dict[str, dict], answers: list[dict],
          categories: list[dict]) -> tuple[dict, list[dict]]:
    """(products.json, the requests still to send). ps: the store's products by barcode, as sample.item gives them."""
    have = {r[0] for r in base["rows"]}
    added = {c: a for c, a in names_from(answers).items() if c not in have}
    types = {**types, **{c: a["type"].strip() for c, a in added.items()}}
    group = {r[0]: r[3] for r in base["rows"] if r[3] is not None}
    judged = join_groups(group, answers, ps)
    rows = [r[:3] for r in base["rows"]] + [[c, full.shown_name(a), a["brand"]] for c, a in added.items()]
    data = {**base, "rows": sorted(([*r, group.get(r[0])] for r in rows), key=lambda r: r[0])}
    unnamed = [p for c, p in sorted(ps.items()) if c not in have and c not in added]
    # not the unsure ones: "מיונז אמיתי לחיץ ליי" is light mayonnaise, and was put with the regular
    fresh = [ps[c] for c, a in sorted(added.items()) if c in ps and c not in judged and not a["unsure"]]
    return data, clean_requests(unnamed, categories) + group_requests(fresh, ps, types)


def publish(out: Path, live: list[str], fetch) -> None:
    """Writes products.json and tidy-requests.json. Tidy names are an extra: whatever goes wrong, the prices still go out,
    with the names of the last published file, or else of the big run."""
    own = (HERE / "data" / "products.json").read_text(encoding="utf-8")
    base = json.loads(own)
    requests: list[dict] = []
    try:
        answers = json.loads(fetch(ANSWERS))["answers"]
        types = json.loads((HERE / "data" / "product_types.json").read_text(encoding="utf-8"))
        cats = json.loads((HERE / "data" / "categories.json").read_text(encoding="utf-8"))
        catalog = json.loads((out / "catalog" / f"{STORE}.json").read_text(encoding="utf-8"))
        ix = {c: i for i, c in enumerate(catalog["cols"])}
        ps = {p["code"]: p for p in (smp.item(ix, r, None) for r in catalog["rows"])}
        data, requests = build(base, types, ps, answers, cats["categories"] if isinstance(cats, dict) else cats)
        text = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
        print(f"tidy names: {len(data['rows']) - len(base['rows'])} added since the big run, {len(requests)} requests waiting")
    except Exception as e:  # noqa: BLE001
        print(f"tidy names: new ones not added ({e!r})")
        text = own
        for url in live:
            try:
                last = json.loads(fetch(f"{url.rstrip('/')}/products.json"))
                if last["cols"] == base["cols"] and len(last["rows"]) >= len(base["rows"]):
                    text = json.dumps(last, ensure_ascii=False, separators=(",", ":"))
                    break
            except Exception as e2:  # noqa: BLE001
                print(f"  no products.json at {url} ({e2!r})")
    (out / "products.json").write_text(text, encoding="utf-8")
    (out / "tidy-requests.json").write_text(json.dumps({"requests": requests}, ensure_ascii=False), encoding="utf-8")
