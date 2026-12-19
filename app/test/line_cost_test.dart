import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/logic.dart';
import 'package:rami_sales/models.dart';

Deal _deal({double buy = 1, int? limit}) => Deal.fromJson({
      'id': '1',
      'desc': 'x',
      'pct': 50,
      'save': 5,
      'buyQty': buy,
      if (limit != null) 'limit': limit,
      'items': [
        {'code': 'c', 'name': 'n', 'regular': 10, 'promo': 5, 'pct': 50, 'save': 5}
      ],
    });

void main() {
  ({double price, Deal? deal, DealItem? item}) ep(Deal d) => (price: 5, deal: d, item: d.items.first);

  test('one unit of "2 for" pays full price, a pair gets the deal', () {
    final d = _deal(buy: 2);
    expect(lineCost(ep(d), 1).cost, 10);
    expect(lineCost(ep(d), 1).saved, 0);
    expect(lineCost(ep(d), 2).cost, 10);
    expect(lineCost(ep(d), 3).cost, 20);
  });

  test('units past the limit pay full price', () {
    final d = _deal(limit: 3);
    expect(dealUnits(d, 5), 3);
    expect(lineCost(ep(d), 5).cost, 3 * 5 + 2 * 10);
  });

  test('weight and no deal', () {
    final d = _deal(buy: 2);
    expect(lineCost(ep(d), 0.5, byWeight: true).cost, 2.5);
    expect(lineCost((price: 7, deal: null, item: null), 2).cost, 14);
  });

  test('"3 for 20" stays 20, not 20.01, and money groups thousands', () {
    final d = Deal.fromJson({
      'id': '1', 'desc': 'x', 'pct': 30, 'save': 3, 'buyQty': 3,
      'items': [
        {'code': 'c', 'name': 'n', 'regular': 9.9, 'promo': 6.67, 'pct': 30, 'save': 3}
      ],
    });
    expect(dealTotal(d), 20);
    expect(offerText(d), contains('20'));
    expect(offerText(d), isNot(contains('20.01')));
    expect(lineCost((price: 6.67, deal: d, item: d.items.first), 3).cost, 20);
    expect(money(12345.6), '12,345.60');
    expect(money(999), '999');
    expect(grouped(13091), '13,091');
    expect(grouped(950), '950');
  });

  test('one of each flavour of a "2 for" deal gets the deal together', () {
    final d = _deal(buy: 2);
    final c = lineCost(ep(d), 1, groupQty: 2);
    expect(c.cost, 5);
    expect(c.saved, 5);
    expect(lineCost(ep(d), 1, groupQty: 3).cost, closeTo(20 / 3, 0.001)); // basket: a pair for 10 + one at 10, shared by 3
  });

  test('4.99 x 2 stays 9.98', () {
    expect(snapDealTotal(4.99, 2), closeTo(9.98, 1e-9));
    expect(snapDealTotal(6.67, 3), 20);
  });
}
