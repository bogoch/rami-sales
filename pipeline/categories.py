"""Keyword-based product categorization (the transparency files have no categories).

Every product gets at most one category. Hebrew product names lead with what the product
is ("לחם פרו", "גבינה לבנה", "מקרוני עם גבינה"), so the keyword that appears first in the
name wins, and words after "עם" / "בטעם" / "בניחוח" don't count at all.
"""
from __future__ import annotations

import json
import re
from functools import lru_cache
from pathlib import Path

DATA = Path(__file__).parent / "data" / "categories.json"
PREFIX = "[הובלמשכ]"
# Words after these describe a flavour, scent or filling, not what the product is.
MODIFIER_RE = re.compile(r"\s(?:עמ|בטעמ|טעמ|בניחוח|ניחוח|בתוספת|במילוי|בציפוי|בסגנונ|בתוכ)\s")  # final letters already folded


# Final letters become regular ones in both names and keywords, so "שלגון" also finds "שלגונים".
FINALS = str.maketrans("ךםןףץ", "כמנפצ")


def _term_re(term: str) -> str:
    return rf"(?:^|[\s/\-(\"'.,])(?:{PREFIX})?({re.escape(term.translate(FINALS))})"


def _alt(terms: list[str]) -> re.Pattern | None:
    # longest first, so "פילה בקר" beats "פילה" when both start at the same place
    terms = sorted(set(terms), key=len, reverse=True)
    return re.compile("|".join(_term_re(t) for t in terms)) if terms else None


def load(path: Path = DATA) -> list[dict]:
    cats = json.loads(path.read_text(encoding="utf-8"))["categories"]
    for c in cats:
        c["_inc"] = _alt(c["include"])
        starts = c.get("includeStart", [])
        c["_start"] = re.compile("|".join(rf"^ ({re.escape(t.translate(FINALS))})" for t in starts)) if starts else None
        c["_exc"] = _alt(c["exclude"])
    return cats


def normalize(name: str) -> str:
    name = name.replace("״", '"').replace("׳", "'").replace("*מבצע*", " ")
    return " " + " ".join(name.translate(FINALS).split()) + " "


class Categorizer:
    def __init__(self, path: Path = DATA) -> None:
        self.cats = load(path)

    def _first_hit(self, c: dict, text: str) -> tuple[int, int] | None:
        """(position, -length) of the category's earliest keyword, or None."""
        best = None
        for rx in (c["_start"], c["_inc"]):
            if rx is None:
                continue
            m = rx.search(text)
            if m:
                g = next(i for i in range(1, (m.lastindex or 0) + 1) if m.group(i) is not None)
                key = (m.start(g), -len(m.group(g)))
                if best is None or key < best:
                    best = key
        return best

    @lru_cache(maxsize=200_000)
    def __call__(self, name: str) -> tuple[str, ...]:
        text = normalize(name)
        mod = MODIFIER_RE.search(text)
        cut = mod.start() if mod else len(text)
        hits = []
        for i, c in enumerate(self.cats):
            hit = self._first_hit(c, text)
            if hit is None:
                continue
            if c["_exc"] is not None and c["_exc"].search(text):
                continue
            if hit[0] >= cut:
                continue  # "מקרוני עם גבינה" is not cheese
            hits.append((hit[0], hit[1], i, c["id"]))
        if not hits:
            return ()
        return (min(hits)[3],)

    def public(self) -> list[dict]:
        return [{"id": c["id"], "name": c["name"], "group": c["group"]} for c in self.cats]
