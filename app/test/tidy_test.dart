import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/alternatives.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/safe_swap.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/tidy.dart';
import 'package:rami_sales/watch.dart';

Product _p(String code, String name, double price, {String maker = '', List<String> cats = const ['coffee_tea']}) =>
    Product(code, name, maker, price, 'kg', price * 5, cats, null);

void main() {
  tearDown(() => tidyProducts = TidyProducts.empty);

  void use(List<List<Object?>> rows) => tidyProducts = TidyProducts.fromJson({
        'cols': ['code', 'name', 'brand', 'group'],
        'rows': rows,
      });

  test('shows the tidy name and brand, and saves the price file\'s own', () {
    use([
      ['1', 'קפה טורקי עלית, 200 גרם', 'עלית', null],
      ['2', null, null, null],
    ]);
    final a = _p('1', 'קפה טורקי עלית 200 ג', 10, maker: 'שטראוס'), b = _p('2', 'קפה טורקי בטעם ה', 10, maker: 'זנלכל');
    expect((a.title, a.brand, a.name), ('קפה טורקי עלית, 200\u00A0גרם', 'עלית', 'קפה טורקי עלית 200 ג'));
    expect((b.title, b.brand), ('קפה טורקי בטעם ה', '')); // an importer isn't a brand
    final c = _p('3', 'חדש', 10, maker: 'אסם');
    expect((c.title, c.brand), ('חדש', 'אסם')); // not in the file yet
    final row = ListItem(id: 'x', name: a.name, code: '1');
    expect(row.title, a.title);
    expect(row.toJson().values, isNot(contains(a.title)));
    expect(ListItem(id: 'y', name: 'קפה').title, 'קפה');
    expect(const WatchItem('product', '1', 'x').title, a.title);
    expect(const WatchItem('text', '1', 'x').title, 'x');
  });

  test('search finds a word the price file cut, and still what it wrote', () {
    use([
      ['1', 'דגנים תפוחים בטעם שוקולד, 500 גרם', 'נסטלה', null],
    ]);
    final c = Catalog([_p('1', 'דגנים תפוחים בטעם שו', 20)]);
    for (final q in ['דגנים שוקולד', 'דגנים 500 גרם', 'נסטלה', 'בטעם שו']) {
      expect(c.search(q).map((p) => p.code), ['1'], reason: q);
    }
  });

  test('a group offers another make under another first word, only as "similar"', () {
    final a = _p('1', 'מיונז אמיתי 400', 20), b = _p('2', 'טומי מיונז צנצנת', 12), other = _p('3', 'טומי קטשופ', 10);
    final c = Catalog([a, b, other]);
    List<String> swaps(bool near) => [for (final q in safeSwaps(a, c, const {}, near: near)) q.code];
    expect(swaps(true), isEmpty);
    expect(cheaperAlternatives(a, c, const {}), isEmpty);
    use([
      ['1', null, null, 7],
      ['2', null, null, 7],
      ['3', null, null, 8],
      ['4', null, null, 7], // not sold in this branch
    ]);
    expect(swaps(false), isEmpty);
    expect(swaps(true), ['2']);
    expect(cheaperAlternatives(a, c, const {}).map((x) => x.product.code), ['2']);
  });
}
