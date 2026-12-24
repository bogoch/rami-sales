import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent))
import tidy_new  # noqa: E402

CATS = [{"id": "coffee_tea", "name": "קפה ותה"}]
COLS = ["code", "name", "brand", "group"]


def item(code, name, cat="coffee_tea", maker=None):
    return {"code": code, "name": name, "maker": maker, "unit": "kg", "size": 0.2, "weighed": False, "cats": [cat], "cluster": None}


BASE = {"schema": 1, "cols": COLS, "rows": [["1", "קפה נמס עלית", "עלית", 5], ["2", "קפה נמס טסטרס", "טסטרס", 5], ["3", "תה ירוק", None, None]]}
TYPES = {"1": "קפה נמס", "2": "קפה נמס", "3": "תה"}
PS = {p["code"]: p for p in (item("1", "קפה נמס עלית 200"), item("2", "קפה נמס טסטרס"), item("3", "תה ירוק"), item("9", "קפה נמס רד מאג 20"))}


def tidy(i, name="קפה נמס רד מאג", unsure=False):
    return {"id": i, "name": name, "brand": "רד מאג", "type": "קפה נמס", "category": None, "size": "200 גרם", "unsure": unsure}


CLEAN = {"kind": "clean", "codes": ["9"], "fresh": ["9"], "answer": {"products": [tidy(0)]}}


def run(answers, ps=PS):
    data, requests = tidy_new.build(BASE, TYPES, ps, answers, CATS)
    return {r[0]: r for r in data["rows"]}, requests


def test_a_new_product_is_named_and_then_grouped():
    rows, reqs = run([])
    assert "9" not in rows
    assert [(r["kind"], r["codes"]) for r in reqs] == [("clean", ["9"])]
    assert run([])[1][0]["key"] == reqs[0]["key"]  # the same request is never paid for twice

    rows, reqs = run([CLEAN])
    assert rows["9"] == ["9", "קפה נמס רד מאג, 200 גרם", "רד מאג", None]
    assert [r["kind"] for r in reqs] == ["groups"]
    assert reqs[0]["fresh"] == ["9"] and set(reqs[0]["codes"]) == {"9", "1", "2"}  # tea is another kind

    answer = {"kind": "groups", "codes": reqs[0]["codes"], "fresh": ["9"], "answer": {"groups": [{"label": "x", "ids": [0, 1]}]}}
    rows, reqs = run([CLEAN, answer])
    assert rows["9"][3] == 5 and rows["1"][3] == rows["2"][3] == 5
    assert reqs == []


def test_no_group_is_an_answer_too():
    rows, reqs = run([CLEAN, {"kind": "groups", "codes": ["9", "1"], "fresh": ["9"], "answer": {"groups": []}}])
    assert rows["9"][3] is None and reqs == []


def test_a_bad_answer_changes_nothing():
    for bad in ([], [tidy(0), tidy(0)], [tidy(4)]):
        rows, reqs = run([{**CLEAN, "answer": {"products": bad}}])
        assert "9" not in rows and [r["kind"] for r in reqs] == ["clean"]
    rows, _ = run([CLEAN, {"kind": "groups", "codes": ["9", "1"], "fresh": ["9"], "answer": {"groups": [{"label": "", "ids": [0, 7]}]}}])
    assert rows["9"][3] is None


def test_supervision_is_not_mixed_and_old_groups_stay():
    ps = {**PS, "9": item("9", "קפה נמס מהדרין")}
    joined = {"kind": "groups", "codes": ["9", "1", "3"], "fresh": ["9"], "answer": {"groups": [{"label": "", "ids": [0, 1, 2]}]}}
    rows, _ = run([CLEAN, joined], ps)
    assert rows["9"][3] is None
    rows, _ = run([CLEAN, joined])
    assert rows["9"][3] == 5 and rows["3"][3] is None  # only the new one moves


def test_unsure_keeps_the_files_name_and_has_no_group():
    rows, reqs = run([{**CLEAN, "answer": {"products": [tidy(0, unsure=True)]}}])
    assert reqs == []  # nor is it matched with others
    assert rows["9"][1] is None and rows["9"][2] == "רד מאג"


def test_publish_never_loses_names(tmp_path):
    own = json.loads((tidy_new.HERE / "data" / "products.json").read_text(encoding="utf-8"))
    types = json.loads((tidy_new.HERE / "data" / "product_types.json").read_text(encoding="utf-8"))
    assert {r[0] for r in own["rows"]} == set(types)
    live = {**own, "rows": own["rows"] + [["x", "חדש", None, None]]}

    def fetch(url):
        if url.endswith("/products.json"):
            return json.dumps(live).encode()
        raise OSError("down")

    tidy_new.publish(tmp_path, ["https://x/site"], fetch)
    assert json.loads((tmp_path / "products.json").read_text(encoding="utf-8")) == live
    assert json.loads((tmp_path / "tidy-requests.json").read_text(encoding="utf-8")) == {"requests": []}
    tidy_new.publish(tmp_path, [], fetch)
    assert json.loads((tmp_path / "products.json").read_text(encoding="utf-8")) == own
