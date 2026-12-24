"""Pick the ~300 products of the trial from a published catalog. Deterministic: same catalog, same sample.

usage: python pipeline/ai/sample.py catalog.json pipeline/ai/sample.json
"""
import json
import random
import re
import sys

# first word of the name -> products to take. Everyday kinds where a wrong swap is easy (gluten free, fat %, flavour)
KINDS = {k: 12 for k in ("פסטה", "חלב", "קפה", "טחינה", "קטשופ", "שמן", "גבינה", "יוגורט", "אורז", "טונה", "קמח",
                         "נייר", "חומוס", "במבה", "שמנת")}
RANDOM = 120


def kind(name: str) -> str:
    return re.sub(r"[^\u0590-\u05FFa-zA-Z]", "", name.split()[0]) if name.split() else ""


def item(ix: dict, r: list, cluster: str | None) -> dict:
    g = lambda c: r[ix[c]]  # noqa: E731
    size = round(g("price") / g("perUnit"), 3) if g("perUnit") and not g("w") else None
    return {"code": g("code"), "name": g("name"), "maker": None if g("manuf") == "לא ידוע" else g("manuf"),
            "unit": g("unit"), "size": size, "weighed": bool(g("w")), "cats": g("cats") or [], "cluster": cluster}


def pick(catalog: dict, seed: int = 23) -> list[dict]:
    ix = {c: i for i, c in enumerate(catalog["cols"])}
    rows = sorted(catalog["rows"], key=lambda r: r[ix["code"]])
    rnd = random.Random(seed)

    out, seen = [], set()
    for k, n in KINDS.items():
        have = [r for r in rows if kind(r[ix["name"]]) == k]
        for r in rnd.sample(have, min(n, len(have))):
            out.append(item(ix, r, k))
            seen.add(r[ix["code"]])
    for r in rnd.sample([r for r in rows if r[ix["code"]] not in seen], RANDOM):
        out.append(item(ix, r, None))
    return out


if __name__ == "__main__":
    sample = pick(json.load(open(sys.argv[1], encoding="utf-8")))
    with open(sys.argv[2], "w", encoding="utf-8") as f:
        f.write("[\n" + ",\n".join(json.dumps(s, ensure_ascii=False) for s in sample) + "\n]\n")
    print(len(sample), "products")
