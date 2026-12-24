import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent / "ai"))
import full  # noqa: E402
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


def test_fix_name():
    assert trial.fix_name("קטשופ 750גר רמילוי") == "קטשופ 750גר רמי לוי"
    assert trial.fix_name("אורז פרסי 1קג רמילו") == "אורז פרסי 1קג רמי לוי"
    assert trial.fix_name("קרמילו שוקולד") == "קרמילו שוקולד"


def test_full_run_sql_loads_and_covers_every_product():
    import sqlite3

    import full
    cat = {"cols": ["code", "name", "manuf", "price", "unit", "perUnit", "cats", "w"],
           "rows": [[str(i), f"חלב ג'וי {i}", "לא ידוע", 5.0, "l", 5.0, ["milk"] if i < 40 else [], 0] for i in range(50)]}
    ps = full.products(cat)
    ts = trial.tasks(ps, [{"id": "milk", "name": "חלב"}])
    db = sqlite3.connect(":memory:")
    db.executescript("CREATE TABLE prompts (kind PRIMARY KEY, system, schema, effort);"
                     "CREATE TABLE jobs (key PRIMARY KEY, kind, user, go);" + full.sql(ts, full.first_of_each(ps, ts)))
    users = [u for (u,) in db.execute("SELECT user FROM jobs ORDER BY key")]
    assert [json.loads(line)["id"] for u in users for line in u.splitlines()] == list(range(50))
    assert db.execute("SELECT SUM(go) FROM jobs").fetchone() == (2,)


def test_group_batches_keep_a_kind_together_and_skip_what_nobody_swaps():
    ps, cleaned = [], {}
    def add(cat, kind, n):
        for _ in range(n):
            cleaned[len(ps)] = {"type": kind, "name": "x"}
            ps.append({"cats": [cat] if cat else []})
    add("milk", "חלב", 3)
    add("milk", "חלב עמיד", 2)
    add("milk", "שוקו", 1)  # alone: nothing to replace it with
    add("milk", "שמנת", 2)
    add("baby", "חיתולים", 5)
    add(None, "חלב", 4)
    add("oil", "שמן", full.GROUP_BATCH + 1)
    got = full.group_batches(ps, cleaned)
    assert got[0] == [0, 1, 2, 3, 4, 6, 7]
    assert len(got) == 3 and sum(map(len, got[1:])) == full.GROUP_BATCH + 1


def test_swap_groups_never_mix_supervision():
    names = ["כנפיים עוף טרי", "כנפיים עוף טרי כשר", "כנפיים טרי ארוז מחפו", "כנפיים עוף מהדרין", "כנפיים ארוז מהדרי"]
    ps = [{"name": n, "maker": None, "cats": ["chicken"]} for n in names]
    assert full.swap_groups(ps, [{"label": "כנפיים", "ids": [0, 1, 2, 3, 4]}]) == [[0, 1], [3, 4]]
    assert full.kashrut({"name": "בשר טחון חלק", "maker": None, "cats": ["beef"]}) == {"חלק"}
    assert full.kashrut({"name": "חרדל דיז'ון חלק", "maker": None, "cats": ["sauces_spices"]}) == frozenset()


def test_published_names_keep_the_files_own_when_unsure():
    p = {"code": "2", "name": "חלב", "maker": None, "cats": []}
    c = {"name": "חלב טרה 3%", "brand": "טרה", "size": "1 ליטר", "unsure": False}
    got = full.published([p, {**p, "code": "1"}], [c, {**c, "unsure": True}], [[0, 1]])
    assert got["rows"] == [["1", None, "טרה", 0], ["2", "חלב טרה 3%, 1 ליטר", "טרה", 0]]


def test_the_published_file_is_whole():
    data = json.loads((Path(full.__file__).parent.parent / "data" / "products.json").read_text(encoding="utf-8"))
    assert data["cols"] == ["code", "name", "brand", "group"] and len(data["rows"]) > 10000
    assert len({r[0] for r in data["rows"]}) == len(data["rows"])
