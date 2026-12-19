import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/alternatives.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/models.dart';

Product prod(String code, String name, double price, double? perUnit, {String unit = 'l', List<String> cats = const ['milk'], String? promo}) =>
    Product(code, name, '', price, unit, perUnit, cats, promo);

void main() {
  test('kindWord takes the first real word', () {
    expect(kindWord('חלב תנובה 3% 1 ליטר'), 'חלב');
    expect(kindWord('"במבה" אסם 80 גרם'), 'במבה');
    expect(kindWord('3 יוגורט'), isNull);
  });

  test('offers same-kind products that are cheaper per unit, best first', () {
    final milk = prod('1', 'חלב תנובה 3%', 7.0, 7.0);
    final cheap = prod('2', 'חלב טרה 3%', 6.0, 6.0);
    final cheaper = prod('3', 'חלב יטבתה 3% 2 ליטר', 11.0, 5.5);
    final almond = prod('4', 'חלב שקדים', 9.0, 4.0, cats: ['plant_milk']); // other category
    final kg = prod('5', 'חלב בקרטון', 3.0, 3.0, unit: 'kg'); // other unit
    final almostSame = prod('6', 'חלב מהדרין', 6.9, 6.9); // < 5% cheaper
    final c = Catalog([milk, cheap, cheaper, almond, kg, almostSame]);
    final alts = cheaperAlternatives(milk, c, const {});
    expect(alts.map((a) => a.product.code), ['3', '2']);
    expect(alts.first.pctCheaper, closeTo(21.4, 0.1));
  });

  test('uses the deal unit price, and skips deals with skipped tags', () {
    final a = prod('1', 'קפה עלית', 30, 150, unit: 'kg', cats: ['coffee']);
    final b = prod('2', 'קפה נמס', 30, 150, unit: 'kg', cats: ['coffee'], promo: 'p1');
    final deal = Deal.fromJson({
      'id': 'p1',
      'desc': 'קפה',
      'pct': 50,
      'save': 15,
      'tags': ['coupon'],
      'items': [
        {'code': '2', 'name': 'קפה נמס', 'regular': 30, 'promo': 15, 'pct': 50, 'save': 15, 'promoPU': 75},
      ],
    });
    final c = Catalog([a, b]);
    expect(cheaperAlternatives(a, c, {'p1': deal}).single.perUnit, 75);
    expect(cheaperAlternatives(a, c, {'p1': deal}, skipTags: {'coupon'}), isEmpty);
  });

  test('departments sort in store order with unknown last', () {
    expect(departmentRank('פירות וירקות') < departmentRank('קפואים'), isTrue);
    expect(departmentRank(otherDepartment), departmentOrder.length);
  });

  test('deals matching free text', () {
    Deal d(String id, String desc, double pct, [List<String> tags = const []]) => Deal.fromJson({
          'id': id,
          'desc': desc,
          'pct': pct,
          'save': 3,
          'tags': tags,
          'items': [
            {'code': id, 'name': desc, 'regular': 10, 'promo': 7, 'pct': pct, 'save': 3},
          ],
        });
    final deals = [d('a', 'חלב תנובה', 20), d('b', 'חלב טרה', 35), d('c', 'לחם', 40), d('d', 'חלב', 50, ['complex'])];
    expect(dealsMatchingText('חלב', deals).map((x) => x.id), ['b', 'a']);
  });

  test('free-text deals skip inflated ones when the user hides them', () {
    // regular went 7.2 -> 10 this month, promo 7: only ~3% under the month's low
    final inflated = Deal.fromJson({
      'id': 'x',
      'desc': 'חלב עמק',
      'pct': 30,
      'save': 3,
      'items': [
        {'code': 'x', 'name': 'חלב עמק', 'regular': 10, 'promo': 7, 'pct': 30, 'save': 3, 'min30': 7.2},
      ],
    });
    expect(inflated.inflated, isTrue);
    expect(dealsMatchingText('חלב', [inflated]).length, 1);
    expect(dealsMatchingText('חלב', [inflated], hiddenTags: {'inflated'}), isEmpty);
  });
}
