import json, sys, tempfile
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parents[1]))
import build
from categories import Categorizer

PRICES = """<?xml version="1.0" encoding="utf-8"?><Root><Items>
<Item><ItemCode>1</ItemCode><ItemName>חלב תנובה 3% שומן 1 ליטר</ItemName><ManufactureName>תנובה</ManufactureName><ManufactureItemDescription>חלב תנובה 3% שומן 1 ליטר</ManufactureItemDescription><Quantity>1.00</Quantity><UnitOfMeasure>ליטר</UnitOfMeasure><bIsWeighted>0</bIsWeighted><ItemPrice>7.20</ItemPrice></Item>
<Item><ItemCode>2</ItemCode><ItemName>גולון עוגיות ללא סוכר</ItemName><Quantity>210</Quantity><UnitOfMeasure>100 גרם</UnitOfMeasure><bIsWeighted>0</bIsWeighted><ItemPrice>17.90</ItemPrice></Item>
<Item><ItemCode>3</ItemCode><ItemName>מלפפון</ItemName><Quantity>1</Quantity><UnitOfMeasure>קילוגרם</UnitOfMeasure><bIsWeighted>1</bIsWeighted><ItemPrice>6.90</ItemPrice></Item>
<Item><ItemCode>4</ItemCode><ItemName>כיסא ים פסים</ItemName><Quantity>1</Quantity><UnitOfMeasure>יחידות</UnitOfMeasure><bIsWeighted>0</bIsWeighted><ItemPrice>19.90</ItemPrice></Item>
<Item><ItemCode>5</ItemCode><ItemName>שמיר רמי לוי</ItemName><Quantity>1</Quantity><UnitOfMeasure>יחידות</UnitOfMeasure><bIsWeighted>0</bIsWeighted><ItemPrice>4.90</ItemPrice></Item>
<Item><ItemCode>6</ItemCode><ItemName>חומוס רמי לוי 1 ק"ג</ItemName><Quantity>1000</Quantity><UnitOfMeasure>100 גרם</UnitOfMeasure><bIsWeighted>0</bIsWeighted><ItemPrice>10.90</ItemPrice></Item>
</Items></Root>"""

def promo(pid, desc, items, club="0", coupon="0", limit="", gmin="0.00", start="2026-10-01"):
    its = "".join(f"<PromotionItem><ItemCode>{c}</ItemCode><RewardType>{rt}</RewardType><MinQty>{mq}</MinQty><DiscountRate>{dr}</DiscountRate><DiscountedPrice>{dp}</DiscountedPrice><bIsWeighted>0</bIsWeighted></PromotionItem>" for c, rt, mq, dp, dr in items)
    return f"""<Promotion><PromotionID>{pid}</PromotionID><PromotionDescription>{desc}</PromotionDescription><PromotionStartDateTime>{start}T00:00:00.000</PromotionStartDateTime><PromotionEndDateTime>2026-10-31T23:59:00.000</PromotionEndDateTime><RedemptionLimit>{limit}</RedemptionLimit><ClubID>{club}</ClubID><AdditionalIsCoupon>{coupon}</AdditionalIsCoupon><Remarks/><Groups><Group><GroupID>1</GroupID><MinPurchaseAmount>{gmin}</MinPurchaseAmount><PromotionItems>{its}</PromotionItems></Group></Groups></Promotion>"""

PROMOS = "<Root><Promotions>" + "".join([
    promo("A", "קופון חלב תנובה קרטון 1לי ב1שח", [("1", "3", "1", "1.00", "86.11")], coupon="1"),
    promo("B", "גולון טווינס השני בחצי", [("2", "2", "2", "8.95", "50")]),
    promo("C", "מלפפון ב3.9 מוגבל ל3", [("3", "3", "0.010", "3.90", "43.48")]),
    promo("D", "פטרוזליה/שמיר 3ב15", [("4", "10", "3", "15", "15.25"), ("5", "10", "3", "15", "-2")]),
    promo("E", "חומוס ב10.50", [("6", "3", "1", "10.50", "3.67")]),
    promo("F", "טחינה מצטרפים", [("1", "3", "1", "5.90", "18.06")], club="(1=מועדון חברתי)", gmin="75.00"),
    promo("G", "חומוס בשבוע הבא ב5", [("6", "3", "1", "5.00", "54.13")], start="2026-10-20"),
]) + "</Promotions></Root>"

DELTA_PROMO = "<Root><Promotions>" + promo("E", "חומוס ב5.90", [("6", "3", "1", "5.90", "45.87")]) + "</Promotions></Root>"
DELTA_PRICE = """<Root><Items><Item><ItemCode>5</ItemCode><ItemName>שמיר רמי לוי</ItemName><Quantity>1</Quantity><UnitOfMeasure>יחידות</UnitOfMeasure><bIsWeighted>0</bIsWeighted><ItemPrice>5.50</ItemPrice></Item></Items></Root>"""

PRICES_SHRUNK = PRICES.replace("<Quantity>210</Quantity>", "<Quantity>190</Quantity>")
PRICES_NEW = PRICES.replace("</Items>", "<Item><ItemCode>7</ItemCode><ItemName>במבה חדשה</ItemName><Quantity>1</Quantity><UnitOfMeasure>יחידות</UnitOfMeasure><bIsWeighted>0</bIsWeighted><ItemPrice>5.00</ItemPrice></Item></Items>")

class FakeDL:
    def get(self, name):
        return {"p": PRICES, "p2": PRICES_NEW, "p3": PRICES_SHRUNK, "q": PROMOS, "dq": DELTA_PROMO, "dp": DELTA_PRICE}[name].encode()

class F:
    def __init__(self, n, ts="20261013000000"): self.name = n; self.ts = ts

def test_build():
    with tempfile.TemporaryDirectory() as d:
        out, hist = Path(d) / "site", Path(d) / "hist"
        from portal import RemoteFile
        files = [RemoteFile("dq", "promo", "23", "20261013120000", 1), RemoteFile("dp", "price", "23", "20261013120000", 1),
                 RemoteFile("old", "promo", "23", "20261012120000", 1), RemoteFile("other", "promo", "24", "20261013120000", 1)]
        r = build.process_store("23", F("p"), F("q"), FakeDL(), Categorizer(), out, hist, "20261013", "x", files)
        assert r["deltas"] == 2, r
        deals = {x["id"]: x for x in json.loads((out / "deals/23.json").read_text())["deals"]}
        assert deals["E"]["pct"] == 45.9, deals.get("E")  # updated intraday promo now qualifies
        assert deals["A"]["pct"] == 86.1 and "coupon" in deals["A"]["tags"], deals["A"]
        assert deals["B"]["pct"] == 25.0, deals["B"]
        assert deals["C"]["pct"] == 43.5 and deals["C"]["limit"] == 3, deals["C"]
        # chair mismatched with the herbs promo is complex; herbs item not computable either (pct ~ -2)... D herbs: 15/3=5 > 4.90 regular -> complex
        assert "D" not in deals or "complex" in deals["D"]["tags"], deals.get("D")
        assert {"club", "minBasket"} <= set(deals["F"]["tags"]) and deals["F"]["minBasket"] == 75.0, deals["F"]
        assert "G" not in deals, "promo that starts next week must not show today"
        assert "milk" in deals["A"]["cats"], deals["A"]["cats"]
        assert deals["A"]["items"][0]["regPU"] == 7.2 and deals["A"]["items"][0]["unit"] == "l"
        cat = json.loads((out / "catalog/23.json").read_text())
        rows = {row[0]: row for row in cat["rows"]}
        assert rows["6"][4] == "kg" and rows["6"][5] == 10.9, rows["6"]
        iw = cat["cols"].index("w")
        assert rows["3"][iw] == 1 and rows["1"][iw] == 0, "cucumber is sold by weight"
        assert rows["2"][5] == 85.24, rows["2"]
        assert rows["1"][8] == "A" or rows["1"][8] == "F"
        check_mcp_contract(out, "23")
        # price history: regular price change points, deal price only for plain deals (C, E), not coupon A / club F
        h = json.loads((out / "history/23.json").read_text())
        assert h["days"] == ["2026-10-13"] and h["dealSince"] == "2026-10-13", h["days"]
        hrows = {row[0]: row for row in h["rows"]}
        assert hrows["6"][1] == [[0, 10.9]] and hrows["6"][2] == [[0, 5.9]], hrows["6"]
        assert hrows["1"][2] == [], hrows["1"]  # only coupon / club deals
        # a second day: hummus back to regular price, the deal is gone -> null deal point
        r2 = build.process_store("23", F("p"), F("q"), FakeDL(), Categorizer(), out, hist, "20261014", "x", [])
        h = json.loads((out / "history/23.json").read_text())
        hrows = {row[0]: row for row in h["rows"]}
        assert h["days"] == ["2026-10-13", "2026-10-14"], h["days"]
        assert hrows["6"][2] == [[0, 5.9], [1, None]], hrows["6"]  # E without the delta is under 10%: no deal
        assert hrows["5"][1] == [[0, 5.5], [1, 4.9]], hrows["5"]  # the delta price on day 1 only
        print(r, r2)

def test_new_products():
    with tempfile.TemporaryDirectory() as d:
        out, hist = Path(d) / "site", Path(d) / "hist"
        def rows(day, price_file):
            build.process_store("23", F(price_file), F("q"), FakeDL(), Categorizer(), out, hist, day, "x", [])
            cat = json.loads((out / "catalog/23.json").read_text())
            i = cat["cols"].index("new")
            return {r[0]: r[i] for r in cat["rows"]}
        first = rows("20261013", "p")
        assert not any(first.values()), "first run must not mark the whole store as new"
        second = rows("20261014", "p2")
        assert second["7"] == "2026-10-14" and second["1"] is None, second
        later = rows("20261030", "p2")
        assert later["7"] is None, "no longer new after two weeks"
        check_mcp_contract(out, "23")

def test_shrinkflation():
    with tempfile.TemporaryDirectory() as d:
        out, hist = Path(d) / "site", Path(d) / "hist"
        def shrink(day, price_file):
            build.process_store("23", F(price_file), F("q"), FakeDL(), Categorizer(), out, hist, day, "x", [])
            cat = json.loads((out / "catalog/23.json").read_text())
            i = cat["cols"].index("shrink")
            return {r[0]: r[i] for r in cat["rows"]}
        shrink("20261013", "p")
        s = shrink("20261014", "p3")  # cookies 210 g -> 190 g at the same 17.90
        assert s["2"][:3] == [210, 190, 10.5] and s["1"] is None, s
        assert shrink("20261120", "p3")["2"] is None, "forgotten after 30 days"

# Fields that bogoch/yonatan-mcp (src/apps/rami.ts) reads. Adding fields is fine; renaming or removing breaks it.
MCP_DEAL = {"id", "desc", "pct", "save", "cats", "tags", "items"}
MCP_DEAL_ITEM = {"code", "name", "regular", "promo", "pct", "save"}
MCP_CATALOG_COLS = {"code", "name", "manuf", "price", "unit", "perUnit", "min30", "promoId"}
MCP_STORE = {"id", "name", "address", "city", "hasData", "deals"}

def check_mcp_contract(out, sid):
    deals = json.loads((out / f"deals/{sid}.json").read_text())
    assert {"store", "generated", "deals"} <= set(deals)
    for d in deals["deals"]:
        assert MCP_DEAL <= set(d), set(d)
        for it in d["items"]:
            assert MCP_DEAL_ITEM <= set(it), set(it)
    cat = json.loads((out / f"catalog/{sid}.json").read_text())
    assert {"store", "generated", "cols", "rows"} <= set(cat)
    assert MCP_CATALOG_COLS <= set(cat["cols"]), cat["cols"]

def test_carry_over():
    live = {
        "stores.json": {"generated": "2026-12-19T03:30:00+02:00", "stores": [
            {"id": "23", "hasData": True, "deals": 5, "items": 9},
            {"id": "12", "hasData": True, "deals": 7, "items": 8, "updated": "2026-12-19T03:31:00+02:00"},
            {"id": "1", "hasData": True, "deals": 1, "items": 1},
            {"id": "99", "hasData": False}]},
        **{f"{k}/{sid}.json": {"store": sid} for k in build.CARRIED_FILES for sid in ("23", "12")},
        "deals/1.json": {"store": "1"}, "catalog/1.json": "BROKEN", "stats/1.json": {},
        "history/12.json": {"store": "12"},  # optional file: copied when the live site has it
    }
    def fetch(url, tries=3):
        key = url.split("/site/", 1)[1]
        if key not in live:
            raise OSError("404")
        v = live[key]
        return (v if isinstance(v, str) else json.dumps(v)).encode()
    with tempfile.TemporaryDirectory() as d:
        out = Path(d)
        carried = build.carry_over("https://x/site", out, skip={"23"}, fetch=fetch)
        assert set(carried) == {"12"}, carried  # 23 was rebuilt, 1 has a broken file, 99 has no data
        assert (out / "history/12.json").exists()
        assert carried["12"]["updated"] == "2026-12-19T03:31:00+02:00"
        assert json.loads((out / "catalog/12.json").read_text()) == {"store": "12"}
        assert not (out / "deals/23.json").exists()
    def down(url):
        raise OSError("site down")
    assert build.carry_over("https://x/site", Path(tempfile.mkdtemp()), set(), fetch=down) == {}

def test_list_retry():
    import portal
    calls = []
    def flaky():
        calls.append(1)
        if len(calls) < 3:
            raise OSError("Temporary failure in name resolution")
        return ["ok"]
    orig = portal._list_files
    portal._list_files = flaky
    try:
        assert portal.list_files(wait=0) == ["ok"] and len(calls) == 3
    finally:
        portal._list_files = orig

def test_main_keeps_other_stores():
    """A 3-hourly run builds the fixed stores and republishes the rest from the live site."""
    import portal
    from parse import Store
    files = [portal.RemoteFile("st", "stores", "0", "20261013000000", 1),
             portal.RemoteFile("p", "pricefull", "23", "20261013000000", 1),
             portal.RemoteFile("q", "promofull", "23", "20261013000000", 1),
             portal.RemoteFile("p", "pricefull", "12", "20261013000000", 1)]
    stores = [Store("23", "גוש עציון", "", "", "", "1"), Store("12", "ביתר עלית", "", "", "", "1"), Store("5", "רב מכר", "", "", "", "1")]
    live = {"stores.json": {"generated": "G0", "stores": [{"id": "5", "hasData": True, "deals": 3, "items": 4}]},
            **{f"{k}/5.json": {"store": "5"} for k in build.CARRIED_FILES}}
    saved = (portal.list_files, portal.Downloader, build.parse_stores, build.geocode.resolve, build._fetch, build.load_config)
    class DL:
        def get(self, name): return FakeDL().get(name) if name != "st" else b""
    portal.list_files = lambda: files
    portal.Downloader = DL
    build.parse_stores = lambda data: stores
    build.geocode.resolve = lambda ss: {}
    build._fetch = lambda url, tries=3: json.dumps(live[url.split("/live/", 1)[1]]).encode()
    build.load_config = lambda: {"stores": ["23", "12"]}
    argv = sys.argv
    try:
        with tempfile.TemporaryDirectory() as d:
            sys.argv = ["build", "--out", f"{d}/site", "--history", f"{d}/h", "--carry-from", "https://x/live/"]
            files.append(portal.RemoteFile("q", "promofull", "12", "20261013000000", 1))
            assert build.main() == 0
            st = json.loads(Path(f"{d}/site/stores.json").read_text())
            rows = {r["id"]: r for r in st["stores"]}
            assert st["fixedStores"] == ["23", "12"]
            assert rows["23"]["hasData"] and rows["23"]["fixed"] and rows["23"]["updated"] != "G0"
            assert rows["5"]["hasData"] and not rows["5"]["fixed"] and rows["5"]["updated"] == "G0" and rows["5"]["deals"] == 3
            for r in rows.values():
                assert MCP_STORE <= set(r), r
            assert json.loads(Path(f"{d}/site/catalog/5.json").read_text()) == {"store": "5"}
            check_mcp_contract(Path(f"{d}/site"), "12")
    finally:
        sys.argv = argv
        portal.list_files, portal.Downloader, build.parse_stores, build.geocode.resolve, build._fetch, build.load_config = saved

def test_looks_like_xml():
    import portal
    assert portal.looks_like_xml(b'<?xml version="1.0"?><Root/>')
    assert portal.looks_like_xml(b'\xef\xbb\xbf\r\n<Root/>')
    assert portal.looks_like_xml('<Root/>'.encode('utf-16'))
    assert not portal.looks_like_xml(b'')
    assert not portal.looks_like_xml(b'\x00\x13garbage<Root/>')

def test_file_names():
    import portal
    ok = "PriceFull7290058140886-001-023-20261219-001008.gz"
    assert portal.FILE_RE.match(ok)["store"] == "023"
    assert portal.FILE_RE.match("Stores7290058140886-000-20261219-050000.xml")
    assert portal.FILE_RE.match("Price7290058140886-001-023-202612190600")
    assert not portal.FILE_RE.match(ok + ".locked")

def test_no_promo_file_fails():
    with tempfile.TemporaryDirectory() as d:
        try:
            build.process_store("23", F("p"), None, FakeDL(), Categorizer(), Path(d) / "s", Path(d) / "h", "20261013", "x")
        except RuntimeError as e:
            assert "PromoFull" in str(e)
        else:
            raise AssertionError("expected failure")
        assert not (Path(d) / "s" / "deals").exists() and not (Path(d) / "h").exists()

def test_carry_from_local_folder():
    with tempfile.TemporaryDirectory() as d:
        prev = Path(d) / "prev"
        (prev / "deals").mkdir(parents=True)
        (prev / "stores.json").write_text(json.dumps({"generated": "G", "stores": [{"id": "23", "hasData": True, "deals": 9}]}))
        for k in build.CARRIED_FILES:
            (prev / k).mkdir(exist_ok=True)
            (prev / k / "23.json").write_text('{"store":"23"}')
        carried = build.carry_over(str(prev), Path(d) / "out", set())
        assert carried["23"]["deals"] == 9 and (Path(d) / "out/deals/23.json").exists()

def test_config():
    cfg = build.load_config()
    assert "23" in cfg["stores"] and "all" not in cfg["stores"], cfg

def test_categories():
    c = Categorizer()
    assert "milk" in c("חלב תנובה 3% שומן 1 ליטר")
    assert "milk" not in c("שוקו יטבתה")
    assert "choco_milk" in c("שוקו פקק ספורט יטבתה")
    assert "plant_milk" in c("משקה שקדים אלפרו ללא סוכר")
    assert "milk" not in c("משקה שקדים אלפרו")
    assert "vegetables" in c("מלפפון")
    assert "fruit" not in c("מיץ תפוזים פריגת")
    assert "soft_drinks" in c("מיץ תפוזים פריגת")
    assert "cheese" in c("קוטג' תנובה 9% שומן")
    assert "eggs" in c("ביצים L 12 יח")
    assert "alcohol" in c("יין אמירים רזרב רוזה")
    assert "hygiene" in c("שמפו דאב חדש")
    assert "cleaning" in c("נייר טואלט לילי")
    # one product, one category: the word that comes first says what it is
    for name, want in [
        ("לחם פרו 500 גר", "bread"),
        ("פיתות 500גר פרו", "bread"),
        ("יוגטה גומי דובונים מ", "sweets"),
        ("חטיף חלבון גו טעם קר", "snacks"),
        ("אשכולית צהובה", "fruit"),
        ("מקרוני עם גבינה 156", "rice_pasta"),
        ("מאגדת שלגונים הקוסם", "ice_cream"),  # שלגון (final nun) still finds שלגונים
        ("בקרדי לבן 1 ליטר", "alcohol"),
        ("עגלת מגירות פלסטיק ל", "home_textile"),
        ("שניצל עוף טרי ארוז מ", "chicken"),
        ("שניצל דק מהצומח 564", "frozen_meals"),
        ("מעדן פרי תפוז 320 גר", "spreads"),
        ("קוטג' תנובה 5% שומן", "cheese"),
        ("*מבצע* נעם מוצרלה 23", "cheese"),
    ]:
        assert c(name) == (want,), (name, c(name))
    assert c("פרו מלבינה 75 מ") == ()  # better no category than yogurt
    assert c("חלב נטול לקטוז מועשר") == ("milk",)

def test_insurance_regex():
    from deals import INSURANCE_RE
    for d in ["קופון במבה מארז ב1שח-הטבת ביטוח רמילוי", "קופון עוגת הבית שוקולד ציפס ב1ש-הטבת ביט",
              "קופון שוקו יטבתה פקק ב1ש-הטבת ב"]:
        assert INSURANCE_RE.search(d), d
    for d in ["קופון חלב תנובה קרטון 1לי ב1שח", "שמן קנולה 1לי ב2.90-מצטרפים", "הטבת בשר טרי", "מארז שוקולד ב10ש-הטבת בית", "קופון ב5שח-הטבת"]:
        assert not INSURANCE_RE.search(d), d

def test_unit_basis_size_in_litres_under_ml_unit():
    from deals import unit_basis
    from parse import Item
    mk = lambda name, q, uom: Item("x", name, "", 49.4, q, uom, False, "")
    # Quantity in litres under a 100ml unit: the name confirms it
    assert unit_basis(mk("כביסכל ג'מבו ביו 2.7 לי", 2.7, "100 מיליליטר")) == ("l", 2.7)
    # tiny quantity the name doesn't explain: no per-unit rather than a wrong one
    assert unit_basis(mk("כביסכל ג'מבו ביו רוז", 2.7, "100 מיליליטר")) is None
    # normal grams / ml keep working
    assert unit_basis(mk("עוגיות", 210, "100 גרם")) == ("kg", 0.21)
    assert unit_basis(mk("רוטב סויה 290", 290, "100 מיליליטר")) == ("l", 0.29)
    assert unit_basis(mk("שמרים 11 גרם", 11, "100 גרם")) == ("kg", 0.011)


def test_gift_promo_is_complex_not_n_for_price():
    # "buy 4 Aroma packs, get cups as a gift": the portal sends DiscountedPrice 21.90 + MinQty 4, but the till
    # charges 4 x 21.90 for the packs; it must not show as 4-for-21.90 (75% off).
    from deals import build_deals
    from parse import parse_prices, parse_promos
    prices = PRICES.replace("</Items>", "<Item><ItemCode>8</ItemCode><ItemName>קפסולות ארומה אמריקנו</ItemName><Quantity>1</Quantity><UnitOfMeasure>יחידות</UnitOfMeasure><bIsWeighted>0</bIsWeighted><ItemPrice>21.90</ItemPrice></Item></Items>")
    xml = "<Root><Promotions>" + promo("AR", "קנה 4 מארזי ארומה - קבל כוסות מתנה", [("8", "1", "4", "21.90", "0")], limit="1", gmin="87.60") \
        + promo("H", "חומוס 2ב10", [("6", "1", "2", "10.00", "0")]) \
        + promo("S", "חומוס קנה 2 קבל 1 מתנה", [("6", "1", "3", "21.80", "33.33")]) + "</Promotions></Root>"
    deals = {d["id"]: d for d in build_deals(parse_promos(xml.encode()), parse_prices(prices.encode()), lambda n: [], {}, "2026-10-13")}
    ar = deals["AR"]  # kept, under gifts & complex
    assert ar["pct"] == 0.0 and ar["save"] == 0.0, ar
    assert {"gift", "complex"} <= set(ar["tags"]), ar["tags"]
    it = ar["items"][0]
    assert it["complex"] is True and it["pct"] == 0.0 and it["promo"] == 21.9 and it["promoPU"] is None, it
    assert deals["H"]["pct"] == 54.1 and "complex" not in deals["H"]["tags"], deals["H"]  # plain N-for-price unchanged
    # same-product gift: 3 for the price of 2 is a real 33% off
    assert deals["S"]["pct"] == 33.3 and "complex" not in deals["S"]["tags"] and "gift" in deals["S"]["tags"], deals["S"]


def test_decompress_caps_size():
    import gzip as gz, io, zipfile
    import pytest
    import portal
    xml = b"<Root>" + b" " * 5000 + b"</Root>"
    assert portal.decompress(gz.compress(xml), limit=10_000) == xml
    bomb = gz.compress(b"\0" * 3_000_000)  # ~3 KB that inflates to 3 MB
    assert len(bomb) < 10_000
    with pytest.raises(portal.TooLarge):
        portal.decompress(bomb, limit=1_000_000)
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("x.xml", b"\0" * 3_000_000)
    with pytest.raises(portal.TooLarge):
        portal.decompress(buf.getvalue(), limit=1_000_000)
    assert portal.decompress(buf.getvalue(), limit=4_000_000)[:1] == b"\0"

    # the downloader gives up at once (no re-download) with an error the per-store handling catches
    class FakeFTP:
        calls = 0
        def retrbinary(self, cmd, cb):
            FakeFTP.calls += 1
            cb(bomb)
    old = portal.MAX_DECOMPRESSED
    portal.MAX_DECOMPRESSED = 1_000_000
    try:
        dl = portal.Downloader()
        dl._local.ftp = FakeFTP()
        with pytest.raises(RuntimeError, match="TooLarge"):
            dl.get("PriceFull7290058140886-001-023-20261013-001009.gz")
        assert FakeFTP.calls == 1
    finally:
        portal.MAX_DECOMPRESSED = old


def test_carry_over_skips_non_digit_ids():
    bad = ["../evil", "1/../2", "", "٣", 7, None, "12a"]
    live = {
        "stores.json": {"generated": "g", "stores": [{"id": "12", "hasData": True}, "junk"]
                        + [{"id": b, "hasData": True} for b in bad] + [{"hasData": True}]},
        **{f"{k}/12.json": {"store": "12"} for k in build.CARRIED_FILES},
    }
    asked = []
    def fetch(url, tries=3):
        key = url.split("/site/", 1)[1]
        asked.append(key)
        if key not in live:
            raise OSError("404")
        return json.dumps(live[key]).encode()
    with tempfile.TemporaryDirectory() as d:
        out = Path(d) / "site"
        carried = build.carry_over("https://x/site", out, skip=set(), fetch=fetch)
        assert set(carried) == {"12"}, carried
        assert all(k == "stores.json" or k.endswith("/12.json") for k in asked), asked
        assert sorted(p.name for p in Path(d).rglob("*.json")) == sorted(["12.json"] * len(build.CARRIED_FILES))

def test_main_without_stores_file_uses_live_list():
    """Since 2026-12-20 the portal sometimes lists PriceFull/PromoFull files but no Stores file.
    The run then takes the store list from the last published stores.json instead of crashing."""
    import portal
    files = [portal.RemoteFile("p", "pricefull", "23", "20261013000000", 1),
             portal.RemoteFile("q", "promofull", "23", "20261013000000", 1)]
    live = {"stores.json": {"generated": "G0", "stores": [
                {"id": "23", "name": "גוש עציון", "address": "צומת", "city": "גוש עציון", "hasData": True, "deals": 1, "items": 2},
                {"id": "5", "name": "רב מכר", "address": "", "city": "", "hasData": True, "deals": 3, "items": 4},
                {"id": "../x", "name": "bad", "hasData": True}]},
            **{f"{k}/5.json": {"store": "5"} for k in build.CARRIED_FILES}}
    saved = (portal.list_files, portal.Downloader, build.geocode.resolve, build._fetch, build.load_config)
    portal.list_files = lambda: files
    portal.Downloader = FakeDL
    build.geocode.resolve = lambda ss: {}
    build._fetch = lambda url, tries=3: json.dumps(live[url.split("/live/", 1)[1]]).encode()
    build.load_config = lambda: {"stores": ["23"]}
    argv = sys.argv
    try:
        with tempfile.TemporaryDirectory() as d:
            sys.argv = ["build", "--out", f"{d}/site", "--history", f"{d}/h", "--carry-from", "https://x/live/"]
            assert build.main() == 0
            rows = {r["id"]: r for r in json.loads(Path(f"{d}/site/stores.json").read_text())["stores"]}
            assert set(rows) == {"23", "5"}
            assert rows["23"]["updated"] != "G0" and rows["23"]["name"] == "גוש עציון"
            assert rows["5"]["updated"] == "G0" and rows["5"]["deals"] == 3
            assert json.loads(Path(f"{d}/site/meta.json").read_text())["storesFile"] == "live stores.json"
            check_mcp_contract(Path(f"{d}/site"), "23")
    finally:
        sys.argv = argv
        portal.list_files, portal.Downloader, build.geocode.resolve, build._fetch, build.load_config = saved


def _strict(path):
    """Parse like the phones do: bare NaN/Infinity is not JSON."""
    def bad(c):
        raise ValueError(f"{c} in {path}")
    return json.loads(Path(path).read_text(encoding="utf-8"), parse_constant=bad)


def test_num_treats_impossible_numbers_as_missing():
    from parse import _num
    for bad in ("NaN", "nan", "inf", "-Infinity", "1e999", "-5", "x", ""):
        assert _num(bad) == 0.0 and _num(bad, 1.0) == 1.0, bad
    assert _num("1,234.50") == 1234.5 and _num("0", 1.0) == 0.0


def test_bad_numbers_do_not_spoil_the_store():
    prices, promos = PRICES, PROMOS
    for old, new in (("<ItemPrice>17.90<", "<ItemPrice>NaN<"), ("<ItemPrice>19.90<", "<ItemPrice>1e999<"),
                     ("<ItemPrice>4.90<", "<ItemPrice>-4.90<"), ("<Quantity>1000<", "<Quantity>inf<")):
        assert old in prices
        prices = prices.replace(old, new)
    for old, new in (("<DiscountedPrice>3.90<", "<DiscountedPrice>NaN<"), ("<DiscountRate>86.11<", "<DiscountRate>NaN<"),
                     ("<MinPurchaseAmount>75.00<", "<MinPurchaseAmount>inf<")):
        assert old in promos
        promos = promos.replace(old, new)
    class DL:
        def get(self, name): return {"p": prices, "q": promos}[name].encode()
    with tempfile.TemporaryDirectory() as d:
        out, hist = Path(d) / "site", Path(d) / "hist"
        build.process_store("23", F("p"), F("q"), DL(), Categorizer(), out, hist, "20261013", "x")
        for kind in ("deals", "catalog", "history", "stats"):
            _strict(out / kind / "23.json")
        rows = {r[0]: r for r in _strict(out / "catalog/23.json")["rows"]}
        assert set(rows) == {"1", "3", "6"}, rows  # no usable price = not listed
        assert rows["6"][3] == 10.9 and rows["6"][5] is None  # price kept, size unknown
        deals = {x["id"]: x for x in _strict(out / "deals/23.json")["deals"]}
        assert deals["A"]["pct"] == 86.1 and "C" not in deals, deals
        assert "NaN" not in json.dumps(build.load_history(hist / "23.json.gz"))


def test_dump_refuses_nan_and_keeps_the_file():
    import pytest
    with tempfile.TemporaryDirectory() as d:
        p = Path(d) / "x.json"
        build.dump(p, {"a": 1})
        for v in (float("nan"), float("inf")):
            with pytest.raises(ValueError):
                build.dump(p, {"a": v})
            with pytest.raises(ValueError):
                build.save_history(p, {"a": v})
        assert p.read_text() == '{"a":1}'


def test_old_history_with_nan_is_cleaned():
    """A history saved before NaN was refused must not fail the store for the next 30 days."""
    import gzip
    nan, inf = float("nan"), float("inf")
    old = {"prices": {"1": {"20261011": 7.0, "20261012": nan}, "gone": {"20261012": inf}}, "promos": {},
           "dealPrices": {"6": {"20261012": nan}}, "dealSince": "20261011",
           "size": {"6": {"q": inf, "u": "100 גרם"}, "1": {"q": 1.0, "u": "ליטר"}}}
    with tempfile.TemporaryDirectory() as d:
        out, hist = Path(d) / "site", Path(d) / "hist"
        hist.mkdir()
        (hist / "23.json.gz").write_bytes(gzip.compress(json.dumps(old).encode()))
        build.process_store("23", F("p"), F("q"), FakeDL(), Categorizer(), out, hist, "20261013", "x")
        rows = {r[0]: r for r in _strict(out / "catalog/23.json")["rows"]}
        assert rows["1"][7] == 7.0, rows["1"]  # the good days are kept
        h = build.load_history(hist / "23.json.gz")
        assert h["prices"]["1"] == {"20261011": 7.0, "20261013": 7.2} and "gone" not in h["prices"]
        assert h["size"]["6"]["q"] == 1000 and h["size"]["1"]["q"] == 1.0


def test_unwritable_store_is_carried_and_others_are_built():
    """A number that still gets through (here: overflow in a sum) fails that store only, and it keeps its last files."""
    import portal
    from parse import Store
    huge = PRICES.replace("<Quantity>210<", "<Quantity>10<").replace("<ItemPrice>17.90<", "<ItemPrice>1e308<")
    files = [portal.RemoteFile(n, k, sid, "20261013000000", 1) for sid, n in (("23", "p"), ("12", "huge"))
             for n, k in ((n, "pricefull"), ("q", "promofull"))]
    files.append(portal.RemoteFile("st", "stores", "0", "20261013000000", 1))
    bad_live = '{"rows":[NaN]}'  # published before NaN was refused
    live = {"stores.json": '{"generated":"G0","stores":[{"id":"12","hasData":true,"deals":3,"items":4},'
                           '{"id":"5","hasData":true,"deals":3,"items":4},{"id":"6","hasData":true,"deals":NaN,"items":4}]}',
            **{f"{k}/{s}.json": '{"store":"last"}' for k in build.CARRIED_FILES for s in ("12", "5", "6")}}
    live["catalog/5.json"] = bad_live
    class DL:
        def get(self, name): return b"" if name == "st" else huge.encode() if name == "huge" else FakeDL().get(name)
    saved = (portal.list_files, portal.Downloader, build.parse_stores, build.geocode.resolve, build._fetch, build.load_config)
    portal.list_files = lambda: files
    portal.Downloader = DL
    build.parse_stores = lambda data: [Store(s, "x", "", "", "", "1") for s in ("23", "12", "5", "6")]
    build.geocode.resolve = lambda ss: {"23": {"lat": float("nan"), "lon": 35.0, "src": "geocode"}}
    build._fetch = lambda url, tries=3: live[url.split("/live/", 1)[1]].encode()
    build.load_config = lambda: {"stores": ["23", "12"]}
    argv = sys.argv
    try:
        with tempfile.TemporaryDirectory() as d:
            sys.argv = ["build", "--out", f"{d}/site", "--history", f"{d}/h", "--carry-from", "https://x/live/"]
            assert build.main() == 0
            for p in Path(f"{d}/site").rglob("*.json"):
                _strict(p)
            rows = {r["id"]: r for r in _strict(f"{d}/site/stores.json")["stores"]}
            assert rows["23"]["updated"] != "G0" and rows["23"]["items"] == 6 and rows["23"]["lat"] is None
            assert rows["12"]["updated"] == "G0" and rows["12"]["hasData"]
            assert _strict(f"{d}/site/catalog/12.json") == {"store": "last"}
            assert not Path(f"{d}/h/12.json.gz").exists(), "a failed store must not leave its bad price in the history"
            assert not rows["5"]["hasData"] and not Path(f"{d}/site/catalog/5.json").exists()
            assert rows["6"]["hasData"] and rows["6"]["deals"] is None
            assert _strict(f"{d}/site/meta.json")["storesFailed"] == ["12"]
    finally:
        sys.argv = argv
        portal.list_files, portal.Downloader, build.parse_stores, build.geocode.resolve, build._fetch, build.load_config = saved


def test_download_caps_raw_size():
    import pytest
    import portal
    xml = b"<Root>" + b" " * 900 + b"</Root>"
    class FakeFTP:
        sent = closed = 0
        def __init__(self, body): self.body = body
        def retrbinary(self, cmd, cb):
            for i in range(0, len(self.body), 100):
                self.sent += 1
                cb(self.body[i:i + 100])
        def close(self): self.closed += 1
    old = portal.MAX_DOWNLOAD
    portal.MAX_DOWNLOAD = 1_000
    try:
        dl = portal.Downloader()
        dl._local.ftp = ok = FakeFTP(xml)
        assert dl.get("a") == xml and not ok.closed and dl._local.ftp is ok  # under the cap: connection is reused
        dl._local.ftp = big = FakeFTP(b"<" + b" " * 100_000)
        with pytest.raises(RuntimeError, match="TooLarge"):
            dl.get("b")
        assert big.sent == 11, "stops at the cap, no second download"
        # half a transfer is still pending on that connection: the next file needs a new one
        assert big.closed == 1 and dl._local.ftp is None
    finally:
        portal.MAX_DOWNLOAD = old


def _guard_store(d):
    """A store built once from `n` products and promotions, and a function that builds it again from other counts."""
    def run(day, n_items, n_promos, files=(), promo_end="2026-10-31"):
        item = '<Item><ItemCode>{0}</ItemCode><ItemName>מוצר {0}</ItemName><ItemPrice>10</ItemPrice></Item>'
        data = {
            "p": "<Root><Items>" + "".join(item.format(i) for i in range(n_items)) + "</Items></Root>",
            "q": "<Root><Promotions>" + "".join(promo(f"P{i}", "ב5", [(str(i), "3", "1", "5", "50")])
                                                for i in range(n_promos)).replace("2026-10-31", promo_end)
                 + "</Promotions></Root>",
            "dq": "<Root><Promotions>" + "".join(promo(f"P{i}", "ב5", [(str(i), "3", "1", "5", "50")])
                                                 for i in range(150)) + "</Promotions></Root>",
        }
        class DL:
            def get(self, name): return data[name].encode()
        return build.process_store("23", F("p"), F("q"), DL(), Categorizer(), Path(d) / "s", Path(d) / "h", day, "x", files)
    return run


def test_empty_or_tiny_file_keeps_the_last_good_data():
    import pytest
    from portal import RemoteFile
    delta = [RemoteFile("dq", "promo", "23", "20261014120000", 1)]
    for n_items, n_promos, files in ((0, 300, ()), (1, 300, ()), (140, 300, ()), (300, 0, ()), (300, 5, ()), (300, 0, delta)):
        with tempfile.TemporaryDirectory() as d:
            run = _guard_store(d)
            run("20261013", 300, 300)
            before = {p: p.read_bytes() for p in Path(d).rglob("*") if p.is_file()}
            for _ in range(2):  # the retry in main() must not get through either
                with pytest.raises(RuntimeError, match="keeping the last good data"):
                    run("20261014", n_items, n_promos, files)
            assert {p: p.read_bytes() for p in Path(d).rglob("*") if p.is_file()} == before
            run("20261015", 300, 300)
            deals = json.loads((Path(d) / "s/deals/23.json").read_text())["deals"]
            assert len(deals) == 300 and {x["firstSeen"] for x in deals} == {"2026-10-01"}, "not all new again"


def test_file_full_of_ended_promos_counts_as_empty():
    import pytest
    with tempfile.TemporaryDirectory() as d:
        run = _guard_store(d)
        run("20261013", 300, 300)
        with pytest.raises(RuntimeError, match="0 promotions"):
            run("20261014", 300, 300, promo_end="2026-10-12")


def test_plausible_files_still_go_through():
    for first, then in (((300, 300), (300, 25)),  # most promotions end on the same day
                        ((300, 300), (160, 300)),
                        ((300, 0), (300, 0)),     # like store 39, the online warehouse: never has promotions
                        ((8, 6), (2, 1))):        # a really small store
        with tempfile.TemporaryDirectory() as d:
            run = _guard_store(d)
            run("20261013", *first)
            r = run("20261014", *then)
            assert (r["items"], r["promos"]) == then, r


def test_new_store_without_products_fails():
    import pytest
    with tempfile.TemporaryDirectory() as d:
        with pytest.raises(RuntimeError, match="no products"):
            _guard_store(d)("20261013", 0, 5)


def test_lasting_drop_is_accepted_after_a_week():
    import pytest
    with tempfile.TemporaryDirectory() as d:
        run = _guard_store(d)
        run("20261013", 300, 300)
        for day in range(14, 20):
            with pytest.raises(RuntimeError, match="keeping the last good data"):
                run(f"202610{day}", 120, 5)
        assert run("20261020", 120, 5)["promos"] == 5
        assert run("20261021", 120, 5)["promos"] == 5  # and it is the new normal


def test_empty_store_is_carried_and_the_run_succeeds():
    import portal
    from parse import Store
    files = [portal.RemoteFile(n, k, sid, "20261013000000", 1) for sid, q in (("23", "q"), ("12", "empty"))
             for n, k in (("p", "pricefull"), (q, "promofull"))]
    files.append(portal.RemoteFile("st", "stores", "0", "20261013000000", 1))
    live = {"stores.json": '{"generated":"G0","stores":[{"id":"12","hasData":true,"deals":3,"items":4}]}',
            **{f"{k}/12.json": '{"store":"last"}' for k in build.CARRIED_FILES}}
    class DL:
        def get(self, name): return b"" if name == "st" else b"<Root/>" if name == "empty" else FakeDL().get(name)
    saved = (portal.list_files, portal.Downloader, build.parse_stores, build.geocode.resolve, build._fetch, build.load_config)
    portal.list_files = lambda: files
    portal.Downloader = DL
    build.parse_stores = lambda data: [Store(s, "x", "", "", "", "1") for s in ("23", "12")]
    build.geocode.resolve = lambda ss: {}
    build._fetch = lambda url, tries=3: live[url.split("/live/", 1)[1]].encode()
    build.load_config = lambda: {"stores": ["23", "12"]}
    argv = sys.argv
    try:
        with tempfile.TemporaryDirectory() as d:
            yesterday = (build.datetime.now(build.TZ) - build.timedelta(days=1)).strftime("%Y%m%d")
            hist = {"prices": {"1": {yesterday: 7.2}}, "promos": {"A": "2026-10-01"}}
            build.save_history(Path(f"{d}/h/12.json.gz"), hist)
            sys.argv = ["build", "--out", f"{d}/site", "--history", f"{d}/h", "--carry-from", "https://x/live/"]
            assert build.main() == 0
            rows = {r["id"]: r for r in _strict(f"{d}/site/stores.json")["stores"]}
            assert rows["12"]["updated"] == "G0" and rows["12"]["deals"] == 3 and rows["23"]["updated"] != "G0"
            assert _strict(f"{d}/site/deals/12.json") == {"store": "last"}
            assert _strict(f"{d}/site/meta.json")["storesFailed"] == ["12"]
            assert build.load_history(Path(f"{d}/h/12.json.gz")) == hist
    finally:
        sys.argv = argv
        portal.list_files, portal.Downloader, build.parse_stores, build.geocode.resolve, build._fetch, build.load_config = saved


if __name__ == "__main__":  # CI runs this file directly, without pytest: only tests that don't import it
    test_build(); test_new_products(); test_shrinkflation(); test_categories(); test_carry_over(); test_list_retry(); test_main_keeps_other_stores(); test_looks_like_xml(); test_file_names(); test_config(); test_insurance_regex()
    test_num_treats_impossible_numbers_as_missing(); test_plausible_files_still_go_through(); test_empty_store_is_carried_and_the_run_succeeds(); print("ok")
