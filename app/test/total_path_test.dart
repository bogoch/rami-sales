import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/safe_swap.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/screens/total_sheet.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/swap_locks.dart';
import 'package:rami_sales/total_path.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Names, makers and prices as they are in the Gush Etzion file of 23.12.2026.
Product p(String code, String name, String manuf, double price, double perUnit, String cat, {String unit = 'kg', bool w = false}) =>
    Product(code, name, manuf, price, unit, perUnit, [cat], null, null, null, w);

final butter = p('b1', "חמאה פרזידנט 200 גר'", 'פרזידנט', 15.9, 79.5, 'butter');
final butter2 = p('b2', 'חמאה עלמה 200 גר', 'מלקפול, אלוורטוסקה', 9.9, 49.5, 'butter');
final coffee = p('c1', "קפה נמס ג'ייקובס 190", 'לא ידוע', 29.9, 157.4, 'coffee_tea');
final coffee2 = p('c2', 'קפה נמס 200 גרם עלית', 'עלית', 24.9, 124.5, 'coffee_tea');
final coffee3 = p('c3', 'קפה נמס 200 גרם רמי', 'לא ידוע', 19.8, 99, 'coffee_tea');
final ketchup = p('k1', 'קטשופ היינץ 700 גרם', 'ה.י. היינץ', 14.9, 21.3, 'sauces_spices');
final ketchup2 = p('k2', 'קטשופ 750גר רמילוי', 'לא ידוע', 8.9, 11.9, 'sauces_spices');
final all = [butter, butter2, coffee, coffee2, coffee3, ketchup, ketchup2];

Deal deal(String id, String code, double regular, double promo, {int buy = 1, List<String> tags = const []}) => Deal.fromJson({
      'id': id, 'desc': id, 'pct': 30, 'save': regular - promo, 'buyQty': buy, 'tags': tags, //
      'items': [
        {'code': code, 'name': id, 'regular': regular, 'promo': promo, 'pct': 30, 'save': regular - promo}
      ],
    });

PathLine line(Product x, [double n = 1]) => (id: 'row-${x.code}', p: x, amount: n, byWeight: false);

void main() {
  group('safe swaps', () {
    List<String> of(Product a, List<Product> others, [Map<String, Deal> deals = const {}]) =>
        [for (final q in safeSwaps(a, Catalog([a, ...others, ...all.where((x) => x.code != a.code)]), deals)) q.code];

    test('the same product in another make, cheapest first', () {
      expect(of(butter, []), ['b2']);
      expect(of(coffee, []), ['c3', 'c2']);
      expect(of(ketchup, []), ['k2']);
    });

    test('never another product (each of these was offered by the ordinary alternatives)', () {
      Product x(String n, double price, double pu, String cat) => p('x', n, 'לא ידוע', price, pu, cat);
      Product y(String n, double price, double pu, String cat) => p('y', n, 'לא ידוע', price, pu, cat);
      expect(of(x('פסטה פנה ללא גלוטן 4', 9.8, 24.5, 'rice_pasta'), [y('פסטה פנה 500 גר wb', 6, 12, 'rice_pasta')]), isEmpty);
      expect(of(x('גבינה לבנה מחלב עיזי', 17.5, 70, 'cheese'), [y('גבינה לבנה תנובה 9%', 8, 32, 'cheese')]), isEmpty);
      expect(of(x('גלידה פרווה שוקולד ו', 28.9, 14.4, 'ice_cream'), [y('גלידה שוקולד 2 ליטר', 14.9, 8.3, 'ice_cream')]), isEmpty);
      expect(of(x('חלב תנובה 3% 1 ליטר', 7.2, 7.2, 'milk'), [y('חלב תנובה 1% 1 ליטר', 5.2, 5.2, 'milk')]), isEmpty);
      expect(of(x('המבורגר מזרחי 400 גר', 21.9, 54, 'beef'), [y('המבורגר 400 גרם', 13, 32, 'beef')]), isEmpty);
      expect(of(x('מטרנה שלב 1 700 גרם', 59.9, 85, 'baby'), [y('מטרנה שלב 1 700 גר', 50, 71, 'baby')]), isEmpty);
    });

    test('a name cut at the flavour hides it', () {
      expect(
          of(p('x', 'שוופס מוגז עדין בטעם', 'יפאורה', 6.9, 4.6, 'soft_drinks'),
              [p('y', 'שוופס מוגז עדין בטעם', 'יפאורה', 3.9, 2.6, 'soft_drinks')]),
          isEmpty);
    });

    test('eggs have no price per egg: only the same count', () {
      Product eggs(String c, String n, double price) => p(c, n, 'לא ידוע', price, price, 'eggs', unit: 'unit');
      expect(of(eggs('x', 'ביצים 30 יח גדול L', 35.5), [eggs('y', 'ביצים 12 יח גדול L', 14.5), eggs('z', 'ביצים 30יח גדול L', 33)]), ['z']);
    });

    test('a "buy 3" price is no price for one', () {
      final d = {'d': deal('d', 'k2', 8.9, 5, buy: 3)};
      final pricey = p('x', 'קטשופ 750גר', 'לא ידוע', 8.5, 11.9, 'sauces_spices');
      expect(of(pricey, [], d), isEmpty);
    });
  });

  group('stands in', () {
    List<String> near(Product a, List<Product> others) => [for (final q in safeSwaps(a, Catalog([a, ...others]), const {}, near: true)) q.code];
    Product x(String c, String n, double price, double pu, String cat) => p(c, n, 'לא ידוע', price, pu, cat);

    test('another shape of pasta, but not another diet or filling', () {
      final barilla = x('x', 'פסטה ברילה מקרוני בו', 7.9, 15.8, 'rice_pasta');
      expect(near(barilla, [x('y', 'פסטה צינורות אסם 500', 4.9, 9.8, 'rice_pasta')]), ['y']);
      expect(near(x('x', 'פסטה פוזילי ללא גלוט', 9.8, 24.5, 'rice_pasta'), [x('y', 'פסטה צינורות אסם 500', 7, 14, 'rice_pasta')]), isEmpty);
      expect(near(barilla, [x('y', 'פסטה רביולי גבינה', 4.9, 9.8, 'rice_pasta')]), isEmpty);
    });

    test('hummus says nothing: dry chickpeas and the spread share a name', () {
      expect(near(x('x', 'חומוס 50% טחינה 400', 12.9, 32.2, 'spreads'), [x('y', 'חומוס גדול 500ג רמי', 8, 16, 'spreads')]), isEmpty);
      final c = Catalog([x('x', 'חומוס גדול מיה 500 ג', 12.1, 24.2, 'spreads'), x('y', 'חומוס גדול 500ג רמי', 8, 16, 'spreads')]);
      expect(safeSwaps(c.products.first, c, const {}), isEmpty);
    });

    test('a smaller pack is not a saving', () {
      expect(near(x('x', 'דבש יד מרדכי 1 ק"ג', 39.8, 39.8, 'spreads'), [x('y', 'דבש 500 גרם', 15, 30, 'spreads')]), isEmpty);
    });

    test('comes after every swap for the same thing, and says so', () {
      final barilla = x('x', 'פסטה ברילה מקרוני בו', 27.9, 55.8, 'rice_pasta');
      final penne = x('y', 'פסטה צינורות אסם 500', 9.9, 19.8, 'rice_pasta');
      final path = totalPath([line(barilla), line(butter)], Catalog([...all, barilla, penne]), const {});
      expect(path.steps.map((s) => (s.to.code, s.near)), [('b2', false), ('y', true)]);
    });
  });

  group('the way down', () {
    final c = Catalog(all);
    test('always down, by money, and the sums are the basket\'s', () {
      final path = totalPath([line(butter), line(coffee), line(ketchup)], c, const {});
      expect(path.steps.map((s) => s.to.code), ['c3', 'b2', 'k2'].toList()); // 10.1, then 6 and 6 in list order
      expect(path.totals.map((t) => t.toStringAsFixed(1)), ['60.7', '50.6', '44.6', '38.6']);
      expect(path.at(0), 0);
      expect(path.at(3), 1);
      expect(path.nearest(0.05), 0);
      expect(path.nearest(0.9), 3);
      expect(path.costs[1], [15.9, 19.8, 14.9]);
    });

    test('what the family buys all the time goes last, a make they know is preferred', () {
      final path = totalPath([line(coffee), line(ketchup)], c, const {}, bought: {'c1': 9, 'c2': 1});
      expect(path.steps.map((s) => s.to.code), ['k2', 'c2']);
    });

    test('a locked product stays, and a product already on the list is not offered again', () {
      expect(totalPath([line(butter), line(ketchup)], c, const {}, locked: {'b1'}).steps.single.to.code, 'k2');
      expect(totalPath([line(coffee), line(coffee3)], c, const {}).steps.single.to.code, 'c2');
    });

    test('a coupon that beats the swap keeps the product', () {
      final d = {'d': deal('d', 'k1', 14.9, 1, tags: ['coupon'])};
      expect(totalPath([line(ketchup)], c, d, skipTags: {'coupon'}).steps, isEmpty);
    });

    test('nothing to swap: one sum, no division by zero', () {
      final path = totalPath([line(butter2)], c, const {});
      expect(path.totals, [9.9]);
      expect(path.at(0), 0);
    });
  });

  group('other packs of the same thing', () {
    Product milk(String c, String n, double price, double pu) => p(c, n, 'תנובה', price, pu, 'milk', unit: 'l');
    final two = milk('m2', 'חלב תנובה 3% שומן 2', 14.4, 7.2), one = milk('m1', 'חלב תנובה 3% שומן 1', 6.3, 6.3);
    List<(String, double)> of(Product a, double n, List<Product> others, [Map<String, Deal> deals = const {}]) =>
        [for (final o in otherPacks(a, n, Catalog([a, ...others]), deals)) (o.p.code, o.amount)];

    test('two cartons of a litre for one of two', () {
      expect(of(two, 1, [one]), [('m1', 2.0)]);
      expect(of(two, 2, [one]), [('m1', 4.0)]);
      final s = totalPath([line(two)], Catalog([two, one]), const {}).steps.single;
      expect((s.to.code, s.amount, s.near, s.saves.toStringAsFixed(2)), ('m1', 2.0, false, '1.80'));
    });

    test('one big for two small, never when a pack would be left over', () {
      final big = milk('m3', 'חלב תנובה 3% שומן 2', 11, 5.5);
      expect(of(one, 2, [big]), [('m3', 1.0)]);
      expect(of(one, 1, [big]), isEmpty);
      expect(of(one, 3, [big]), isEmpty);
    });

    test('not another milk, not another quantity, not for agorot', () {
      expect(of(two, 1, [milk('x', 'חלב תנובה 1% 1 לי', 6, 6)]), isEmpty);
      expect(of(milk('m15', 'חלב תנובה 3% שומן 1.', 10.8, 7.2), 1, [one]), isEmpty);
      expect(of(two, 1, [milk('x', 'חלב תנובה 3% שומן 1', 7, 7)]), isEmpty);
    });

    test('small bottles are not one big bottle, and nobody carries twelve bags', () {
      Product x(String c, String n, double price, double pu, String cat) => p(c, n, 'לא ידוע', price, pu, cat);
      expect(of(x('a', 'פפסי 500 מל', 3.8, 7.6, 'soft_drinks'), 3, [x('b', 'פפסי 1.5 ליטר', 6.2, 4.13, 'soft_drinks')]), isEmpty);
      expect(of(x('a', 'אבקת סוכר 1 קג', 30, 30, 'baking'), 1, [x('b', 'אבקת סוכר 100 גר', 1.8, 18, 'baking')]), isEmpty);
    });

    test('a deal on two small ones counts', () {
      final dear = milk('m4', 'חלב תנובה 3% שומן 1', 7.2, 7.2);
      expect(of(two, 1, [dear]), isEmpty);
      expect(of(two, 1, [dear], {'d': deal('d', 'm4', 7.2, 5, buy: 2)}), [('m4', 2.0)]);
    });
  });

  test('other packs change the count, and undo brings it back', () async {
    SharedPreferences.setMockInitialValues({});
    final sl = ShoppingList.instance;
    await sl.load();
    sl.items.clear();
    await sl.addItem('חלב 2 ליטר', code: 'm2');
    ListItem copy(ListItem i) => ListItem.fromJson(i.toJson());
    final before = copy(sl.items.single);
    await sl.replaceItems([(id: before.id, from: 'm2', name: 'חלב 1 ליטר', code: 'm1', weighted: false, qty: 2)]);
    expect((sl.items.single.code, sl.items.single.qty), ('m1', 2));
    await sl.undoReplaces([(before: before, after: copy(sl.items.single))]);
    expect((sl.items.single.code, sl.items.single.qty), ('m2', 1));
  });

  test('the line under the sum says how low it can go, when that is worth it', () {
    expect(totalHint(null, 100, 95), 'משוער');
    expect(totalHint(null, 100, 80.4), 'משוער · אפשר גם ₪80');
    expect(totalHint('אחד בלי מחיר', 100, 80), 'אחד בלי מחיר · אפשר גם ₪80');
    expect(totalHint('אחד בלי מחיר', 100, null), 'משוער · אחד בלי מחיר');
  });

  test('all the swaps go in as one change, and one undo brings everything back', () async {
    SharedPreferences.setMockInitialValues({});
    final sl = ShoppingList.instance;
    await sl.load();
    sl.items.clear();
    await sl.addItem(butter.name, code: 'b1', qty: 2);
    await sl.addItem(coffee.name, code: 'c1');
    ListItem copy(ListItem i) => ListItem.fromJson(i.toJson());
    final before = [for (final i in sl.items) copy(i)];
    await sl.replaceItems([
      (id: before[0].id, from: 'b1', name: butter2.name, code: 'b2', weighted: false, qty: null),
      (id: before[1].id, from: 'other', name: coffee2.name, code: 'c2', weighted: false, qty: null), // changed by the partner
    ]);
    expect(sl.items.map((i) => (i.code, i.qty)), [('b2', 2), ('c1', 1)]);
    await sl.undoReplaces([(before: before[0], after: copy(sl.items[0]))]);
    expect(sl.items.map((i) => i.toJson()..remove('ts')), before.map((i) => i.toJson()..remove('ts')));
  });

  for (final (scale, size) in [(1.0, const Size(390, 780)), (2.0, const Size(360, 640))]) {
    testWidgets('drag, lock and take, text ×$scale', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      List<({PathLine line, Product to, double amount})>? picked;
      await t.pumpWidget(MaterialApp(
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => Directionality(
                  textDirection: TextDirection.rtl,
                  child: TotalSheet(
                    locked: const {},
                    details: const [Text('3 פריטים')],
                    build: (locked) => totalPath([line(butter), line(coffee), line(ketchup)], Catalog(all), const {}, locked: locked),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('₪60.70'), findsOneWidget);
      final slider = find.byKey(const ValueKey('total-slider'));
      final box = t.getRect(slider);
      // right to left: today's sum is at the right end
      final g = await t.startGesture(Offset(box.right - 26, box.center.dy));
      await g.moveTo(Offset(box.left + 5, box.center.dy));
      await t.pumpAndSettle();
      expect(find.text('₪38.60'), findsOneWidget);
      await g.moveTo(Offset(box.right - 5, box.center.dy));
      await t.pumpAndSettle();
      expect(find.text('₪60.70'), findsOneWidget); // back the way it came
      await g.moveTo(Offset(box.left + 5, box.center.dy));
      await g.up();
      await t.pumpAndSettle();

      await t.ensureVisible(find.text(ketchup2.name));
      await t.tap(find.text(ketchup2.name));
      await t.pumpAndSettle();
      expect(find.text(ketchup.name), findsOneWidget);
      swapLocks.value = {};
      await loadSwapLocks();
      expect(swapLocks.value, {'k1'}); // kept on the phone
      expect(find.text('₪44.60'), findsOneWidget);
      await t.ensureVisible(find.text('להחליף 2 מוצרים'));
      await t.tap(find.text('להחליף 2 מוצרים'));
      await t.pumpAndSettle();
      expect(picked!.map((x) => (x.line.p.code, x.to.code)), [('c1', 'c3'), ('b1', 'b2')]);
      expect(t.takeException(), isNull);
    });
  }
}
