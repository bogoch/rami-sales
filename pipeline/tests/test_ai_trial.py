import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent / "ai"))
import trial  # noqa: E402

SAMPLE = json.loads((trial.HERE / "sample.json").read_text(encoding="utf-8"))
TASKS = trial.tasks(SAMPLE, [{"id": "milk", "name": "חלב"}])


def test_every_product_is_cleaned_once_and_clusters_are_grouped():
    assert len(SAMPLE) == 300 and len({p["code"] for p in SAMPLE}) == 300
    assert sorted(i for t in TASKS if t["kind"] == "clean" for i in t["ids"]) == list(range(300))
    assert sum(t["kind"] == "groups" for t in TASKS) == 15


def test_problems():
    clean = {"kind": "clean", "ids": [0, 1]}
    assert trial.problems(clean, {"products": [{"id": 0}, {"id": 1}]}) == []
    assert trial.problems(clean, {"products": [{"id": 0}, {"id": 0}]})
    groups = {"kind": "groups", "ids": [0, 1, 2]}
    assert trial.problems(groups, {"groups": [{"ids": [0, 1]}]}) == []
    for bad in ([[0, 9]], [[0, 1], [1, 2]], [[2]], [[2, 2]]):
        assert trial.problems(groups, {"groups": [{"ids": g} for g in bad]})


def test_check_reads_the_workers_rows():
    task = next(t for t in TASKS if t["kind"] == "groups")
    row = lambda model, a: {"key": f"{model}/{task['key']}", "answer": json.dumps(a) if a else None}  # noqa: E731
    good, bad = {"ok": True, "json": {"groups": []}}, {"ok": False, "error": "incomplete", "detail": "max_tokens"}
    r = trial.check([row("haiku", good), row("sonnet", bad), row("sonnet", None)], SAMPLE, TASKS)
    assert r["haiku"] == {"answered": 1, "failed": [], "problems": []}
    assert [f[1] for f in r["sonnet"]["failed"]] == ["incomplete", "no answer yet"]


def test_added_words():
    assert trial.added_words("קטשופ היינץ חריף 460", "קטשופ חריף היינץ") == []
    assert trial.added_words("פסטה ריגטוני ללא גלו", "פסטה ריגטוני ללא גלוטן") == ["גלוטן"]
