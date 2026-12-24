"""The whole catalog through Sonnet: SQL for the Worker's D1 (see worker.js).

usage: python pipeline/ai/full.py clean catalog.json out-dir
       python pipeline/ai/full.py groups answers.sql out-dir
clean writes products.json (the snapshot that ids point into) and clean.sql. Phase 1 is a mix of everyday categories, to
check before the rest is let go (UPDATE jobs SET go = 1). groups reads an export of the answered jobs and writes
cleaned.json and groups.sql: look-alikes by our category and the first word of the tidy type.
"""
import json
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


if __name__ == "__main__":
    {"clean": clean_main, "groups": groups_main}[sys.argv[1]](sys.argv[2], Path(sys.argv[3]))
