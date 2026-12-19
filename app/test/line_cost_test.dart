import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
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
}
