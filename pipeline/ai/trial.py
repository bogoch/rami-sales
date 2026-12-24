"""Trial: tidy product data and find real substitutes, the same products on two models.

The API key lives only in the claude-gateway Worker, which only Workers of the same Cloudflare account can call. So:
1. python pipeline/ai/trial.py tasks             writes tasks.json next to this file (commit and push it)
2. deploy worker.js: it sends every task once through the gateway and keeps the answers in its D1 table
3. python pipeline/ai/trial.py check rows.json   checks the exported rows of that table
The measured cost is in the gateway's own log, under the app "rami-sales".
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).parent
MODELS = ("haiku", "sonnet")
BATCH = 15  # answers stay well inside the gateway's 120 second limit

CLEAN = """You tidy product records from an Israeli supermarket's price file. Write all values in Hebrew, except brand names normally written in Latin letters.

The file cuts names at about 20 characters, so the last word is often only a beginning. Its maker column may hold an importer or a factory instead of the brand, and is null when unknown. `size` was computed from the price, in kg, l or units; 1.0 unit often means only "one pack".

For each product return:
- name: a natural, readable product name without the size. Complete a cut word only when there is one plausible ending; otherwise drop the cut part. Never add a flavour, ingredient, percentage or claim that the name doesn't show.
- brand: the consumer brand, or null when neither the name nor the maker tells it.
- type: the kind of product in one to three words, without brand, flavour or size (פסטה, חלב, קפה נמס).
- category: the best id from the list, or null when none fits.
- size: what is printed on the pack, such as "500 גרם" or "4 × 112 גרם", when the name or `size` shows it; otherwise null.
- unsure: true when a cut word hides something that matters (a flavour, "ללא ...", what the product is).

The chain's own brand is רמי לוי; at the end of a name it is often cut ("רמי", "רמי ל").

Never state anything about kashrut unless the name does. Return every id once, in the same order.

Categories: {categories}"""

GROUPS = """These products of one Israeli supermarket are of a few similar kinds. Group those that really replace each other: a family that has one on its shopping list would accept the other without feeling it got a different product.

Another brand is fine. Another pack size is fine. These are different products: another flavour, another type or grain, another fat percentage, gluten free, lactose free, sugar free or light against regular, goat or sheep against cow, plant based against dairy, in water against in oil, flavoured or enriched against plain, dry against ready to eat, instant against ground.

The file cuts names at about 20 characters. When the missing part could make it a different product, leave the product out.

Return only groups of two or more, as lists of ids, and a short Hebrew label for each. A product is in at most one group. A wrong group is worse than a missing one, and it is fine to return none."""


def obj(**props) -> dict:
    return {"type": "object", "properties": props, "required": list(props), "additionalProperties": False}


def maybe(schema: dict) -> dict:
    return {"anyOf": [schema, {"type": "null"}]}


STR = {"type": "string"}
INT = {"type": "integer"}


def clean_schema(cat_ids: list[str]) -> dict:
    return obj(products={"type": "array", "items": obj(
        id=INT, name=STR, brand=maybe(STR), type=STR, category=maybe({"type": "string", "enum": cat_ids}),
        size=maybe(STR), unsure={"type": "boolean"})})


GROUPS_SCHEMA = obj(groups={"type": "array", "items": obj(label=STR, ids={"type": "array", "items": INT})})


def fix_name(name: str) -> str:
    """The file glues the chain's brand into one word, which the trial's models read as "מילוי"."""
    return re.sub(r"(?<![\u0590-\u05FF])רמיל(?:ו|וי)?(?![\u0590-\u05FF])", "רמי לוי", name)


def rows(sample: list[dict], ids: list[int]) -> str:
    return "\n".join(json.dumps({"id": i, "name": fix_name(sample[i]["name"]),
                                 **{k: sample[i][k] for k in ("maker", "size", "unit")}},
                                ensure_ascii=False) for i in ids)


def tasks(sample: list[dict], categories: list[dict]) -> list[dict]:
    """The requests, the same for every model. ids are positions in the sample."""
    out = []
    system = CLEAN.format(categories=", ".join(f"{c['id']} ({c['name']})" for c in categories))
    schema = clean_schema([c["id"] for c in categories])
    for start in range(0, len(sample), BATCH):
        ids = list(range(start, min(start + BATCH, len(sample))))
        out.append({"key": f"clean-{start:03d}", "kind": "clean", "ids": ids, "system": system, "user": rows(sample, ids),
                    "schema": schema, "effort": "low"})
    clusters: dict[str, list[int]] = {}
    for i, p in enumerate(sample):
        if p["cluster"]:
            clusters.setdefault(p["cluster"], []).append(i)
    for name, ids in clusters.items():
        out.append({"key": f"groups-{name}", "kind": "groups", "ids": ids, "system": GROUPS, "user": rows(sample, ids),
                    "schema": GROUPS_SCHEMA, "effort": "medium"})
    return out


def problems(task: dict, data: dict) -> list[str]:
    """What the schema can't promise: every id answered once, no foreign ids, no product in two groups."""
    want = task["ids"]
    if task["kind"] == "clean":
        got = [p["id"] for p in data["products"]]
        return [] if sorted(got) == want else [f"ids differ: missing {sorted(set(want) - set(got))}, got {len(got)}"]
    flat = [i for g in data["groups"] for i in g["ids"]]
    out = []
    if set(flat) - set(want):
        out.append(f"foreign ids {sorted(set(flat) - set(want))}")
    if len(flat) != len(set(flat)):
        out.append("a product is in two groups")
    if any(len(set(g["ids"])) < 2 for g in data["groups"]):
        out.append("a group of one")
    return out


def added_words(before: str, after: str) -> list[str]:
    """Words of the tidy name that the file's name doesn't contain, for reading by eye. A completed cut word counts."""
    words = lambda s: re.findall(r"[\u0590-\u05FFa-z]+", re.sub("['\"`׳״’]", "", s.lower()))  # noqa: E731
    had = set(words(before))
    return [w for w in words(after) if w not in had]


def check(rows: list[dict], sample: list[dict], ts: list[dict]) -> dict:
    """rows: the Worker's table, {key: "<model>/<task key>", answer: JSON text}. Counts per model, and what is wrong."""
    by_key = {t["key"]: t for t in ts}
    out: dict[str, dict] = {m: {"answered": 0, "failed": [], "problems": []} for m in MODELS}
    for r in rows:
        model, key = r["key"].split("/", 1)
        answer = json.loads(r["answer"]) if r["answer"] else {"ok": False, "error": "no answer yet"}
        if not answer["ok"]:
            out[model]["failed"].append((key, answer.get("error"), answer.get("detail")))
            continue
        out[model]["answered"] += 1
        out[model]["problems"] += [(key, p) for p in problems(by_key[key], answer["json"])]
    return out


def load() -> tuple[list[dict], list[dict]]:
    sample = json.loads((HERE / "sample.json").read_text(encoding="utf-8"))
    cats = json.loads((HERE.parent / "data" / "categories.json").read_text(encoding="utf-8"))
    return sample, tasks(sample, cats["categories"] if isinstance(cats, dict) else cats)


def main() -> None:
    sample, ts = load()
    if sys.argv[1] == "tasks":
        (HERE / "tasks.json").write_text(json.dumps(ts, ensure_ascii=False, indent=1), encoding="utf-8")
        print(len(ts), "tasks per model,", sum(len(t["system"] + t["user"]) for t in ts), "characters")
    else:
        rows = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
        print(json.dumps(check(rows, sample, ts), ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
