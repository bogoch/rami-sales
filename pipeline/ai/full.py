"""The whole catalog through Sonnet: SQL for the Worker's D1 (see worker.js).

usage: python pipeline/ai/full.py clean catalog.json out-dir
Writes products.json (the snapshot that ids point into) and clean.sql. Phase 1 is a mix of everyday categories, to
check before the rest is let go (UPDATE tasks SET go = 1).
"""
import json
import sys
from pathlib import Path

import sample as smp
import trial

# What the family buys most first, so stopping early still leaves the useful part done
ORDER = ["milk", "eggs", "bread", "cheese", "yogurt", "butter", "vegetables", "fruit", "chicken", "beef", "fish", "deli",
         "rice_pasta", "oil", "canned", "sauces_spices", "flour_sugar", "cereal", "spreads", "coffee_tea", "soft_drinks",
         "snacks", "sweets", "cakes", "frozen_veg", "frozen_meals", "ice_cream", "cleaning", "plant_milk", "choco_milk"]
PHASE1_PER_CATEGORY = 2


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


if __name__ == "__main__":
    _, src, out = sys.argv[1], sys.argv[2], Path(sys.argv[3])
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
