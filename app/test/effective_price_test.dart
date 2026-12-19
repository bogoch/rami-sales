import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/models.dart';

// Shapes taken from branch 023 (deals/23.json, catalog/23.json, 2026-12-19).
Deal _deal(String id, String desc, double promo, {double buy = 1, List<String> tags = const [], String code = 'cow', double regular = 8.5}) =>
    Deal.fromJson({
      'id': id,
      'desc': desc,
      'pct': 20,
      'save': 1,
      'buyQty': buy,
      'tags': tags,
      'items': [
        {'code': code, 'name': 'n', 'regular': regular, 'promo': promo, 'pct': 20, 'save': 1}
      ],
    });

Product _product(String code, double price, String? promoId) =>
    Product(code, 'שוקולד פרה חלב מעולה', 'עלית', price, null, null, const [], promoId);

Map<String, Deal> _byId(List<Deal> ds) => {for (final d in ds) d.id: d};

void main() {
  // The catalog row points at the insurance coupon; the product is also on a plain "3 ב־20".
  final coupon = _deal('0001361953', 'קופון שוקולד פרה ב1שח-הטבת ביטוח רמילוי', 1, tags: ['coupon', 'insurance']);
  final threeFor20 = _deal('0001430816', 'טבלאות שוקולד פרה עלית 3ב20', 6.67, buy: 3);
  final cow = _product('cow', 8.5, coupon.id);
  final deals = _byId([coupon, threeFor20]);

  test('coupon in promoId, plain deal too: the list counts the plain deal', () {
    final ep = effectivePrice(cow, deals, skipTags: {'coupon', 'insurance'});
    expect(ep.deal?.id, threeFor20.id);
    expect(ep.price, 6.67);
    expect(lineCost(ep, 3).cost, 20); // three bars: ₪20, not 3 × 8.50
  });

  test('a deal with a hidden tag does not set the price on the prices screen', () {
    expect(effectivePrice(cow, deals, skipTags: {'insurance'}).price, 6.67); // not the ₪1 perk
    expect(effectivePrice(cow, deals).price, 1); // nothing hidden: the perk is the cheapest
  });

  test('two deals on one product: the cheaper one wins, whichever the catalog points to', () {
    final a = _deal('a', 'x', 7.5), b = _deal('b', 'y', 6.9);
    expect(effectivePrice(_product('cow', 8.5, 'a'), _byId([a, b])).deal?.id, 'b');
    expect(effectivePrice(_product('cow', 8.5, 'b'), _byId([b, a])).deal?.id, 'b');
  });

  test('equal prices keep the deal the catalog points to', () {
    final a = _deal('a', 'x', 7), b = _deal('b', 'y', 7);
    expect(effectivePrice(_product('cow', 8.5, 'b'), _byId([a, b])).deal?.id, 'b');
  });

  test('with a quantity, deals compare by what the line costs', () {
    // Bamba: "2 ב־22" (11 each) and, say, a plain 12. One bag: the plain deal; two bags: the pair.
    final pair = _deal('pair', '2ב22', 11, buy: 2, code: 'bamba', regular: 15.8);
    final plain = _deal('plain', 'במבה ב־12', 12, code: 'bamba', regular: 15.8);
    final bamba = _product('bamba', 15.8, 'pair');
    final ds = _byId([pair, plain]);
    expect(effectivePrice(bamba, ds).deal?.id, 'pair'); // per unit
    expect(effectivePrice(bamba, ds, qty: 1).deal?.id, 'plain');
    expect(effectivePrice(bamba, ds, qty: 2).deal?.id, 'pair');
  });

  test('complex deals and lines are ignored; no deal leaves the regular price', () {
    final complex = _deal('c', 'x', 2, tags: ['complex']);
    final ep = effectivePrice(_product('cow', 8.5, 'c'), _byId([complex]));
    expect(ep.deal, isNull);
    expect(ep.price, 8.5);
    expect(effectivePrice(_product('other', 4, null), deals).price, 4);
  });

  test('"any flavour" pair made of two barcodes beats a cheaper single deal on one of them', () {
    // "2 ב־22" on Bamba original and nougat; original alone is also ₪12. One of each on the list.
    final pair = Deal.fromJson({
      'id': 'pair',
      'desc': '2ב22',
      'pct': 30,
      'save': 4.8,
      'buyQty': 2,
      'items': [
        {'code': 'orig', 'name': 'n', 'regular': 15.8, 'promo': 11, 'pct': 30, 'save': 4.8},
        {'code': 'nougat', 'name': 'n', 'regular': 15.8, 'promo': 11, 'pct': 30, 'save': 4.8},
      ],
    });
    final plain = _deal('plain', 'במבה ב־12', 12, code: 'orig', regular: 15.8);
    final ds = _byId([pair, plain]);
    final list = {'orig': 1, 'nougat': 1};
    int group(Deal d) => d.items.map((it) => list[it.code] ?? 0).fold(0, (a, b) => a + b);
    final orig = effectivePrice(_product('orig', 15.8, 'pair'), ds, qty: 1, groupQty: group);
    final nougat = effectivePrice(_product('nougat', 15.8, 'pair'), ds, qty: 1, groupQty: group);
    expect(orig.deal?.id, 'pair');
    expect(nougat.deal?.id, 'pair');
    expect(lineCost(orig, 1, groupQty: 2).cost + lineCost(nougat, 1, groupQty: 2).cost, closeTo(22, 0.001));
    // without the other flavour on the list, the single deal is cheaper for one bag
    expect(effectivePrice(_product('orig', 15.8, 'pair'), ds, qty: 1, groupQty: (_) => 1).deal?.id, 'plain');
  });
}
