import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/models.dart';

Deal _deal(String id, double promo, List<String> codes, {double buy = 1, double regular = 8, int? limit}) =>
    Deal.fromJson({
      'id': id, 'desc': 'd$id', 'pct': 20, 'save': 1, 'buyQty': buy, 'tags': [], if (limit != null) 'limit': limit,
      'items': [for (final c in codes) {'code': c, 'name': c, 'regular': regular, 'promo': promo, 'pct': 20, 'save': 1}],
    });
Product _p(String code) => Product(code, code, 'm', 8, null, null, const [], null);

double _total(List<BasketPrice> b) => b.fold(0.0, (s, x) => s + x.cost);

typedef _Line = ({Product p, double amount, bool byWeight});

/// The list's pricing before priceBasket: pick counting every covered line, cost counting only lines that picked it.
double _oldTotal(List<_Line> lines, Map<String, Deal> ds) {
  final eps = [
    for (final l in lines)
      effectivePrice(l.p, ds, qty: l.amount, groupQty: (d) {
        final codes = {for (final it in d.items) it.code};
        return lines.where((x) => codes.contains(x.p.code)).fold(0, (s, x) => s + x.amount.round());
      }),
  ];
  var t = 0.0;
  for (var k = 0; k < lines.length; k++) {
    final d = eps[k].deal;
    int? g;
    if (d != null && d.buyQty > 1) {
      g = 0;
      for (var j = 0; j < lines.length; j++) {
        if (eps[j].deal?.id == d.id) g = g! + lines[j].amount.round();
      }
    }
    t += lineCost(eps[k], lines[k].amount, groupQty: g).cost;
  }
  return t;
}

void main() {
  test('product on two deals is never charged full price: X takes its own deal when the pair breaks', () {
    // X: A "2 ב־10 any flavour" {X,Y} or B "X ב־6"; Y: A or C "Y ב־4"; regular 8
    final ds = {
      for (final d in [
        _deal('A', 5, ['x', 'y'], buy: 2),
        _deal('B', 6, ['x']),
        _deal('C', 4, ['y']),
      ])
        d.id: d
    };
    final b = priceBasket([(p: _p('x'), amount: 1, byWeight: false), (p: _p('y'), amount: 1, byWeight: false)], ds);
    expect(b[0].ep.deal?.id, 'B');
    expect(b[0].cost, closeTo(6, 0.001));
    expect(b[1].ep.deal?.id, 'C');
    expect(b[1].cost, closeTo(4, 0.001));
    expect(_total(b), closeTo(10, 0.001));
  });

  test('plain "any flavour" pair is still priced as a group', () {
    final ds = {'A': _deal('A', 5, ['x', 'y'], buy: 2)};
    final b = priceBasket([(p: _p('x'), amount: 1, byWeight: false), (p: _p('y'), amount: 1, byWeight: false)], ds);
    expect(b.every((x) => x.ep.deal?.id == 'A' && x.group == 2), isTrue);
    expect(_total(b), closeTo(10, 0.001));
  });

  test('a lone unit of a buy-2 deal still pays full price when it is the only deal', () {
    final ds = {'A': _deal('A', 5, ['x', 'y'], buy: 2)};
    final b = priceBasket([(p: _p('x'), amount: 1, byWeight: false)], ds);
    expect(b.single.ep.deal?.id, 'A');
    expect(b.single.cost, closeTo(8, 0.001));
  });

  test('product with one simple deal is unchanged', () {
    final ds = {'B': _deal('B', 6, ['x'])};
    final b = priceBasket([(p: _p('x'), amount: 3, byWeight: false)], ds);
    final ep = effectivePrice(_p('x'), ds, qty: 3);
    expect(b.single.ep.deal?.id, ep.deal?.id);
    expect(b.single.cost, closeTo(lineCost(ep, 3).cost, 0.001));
    expect(b.single.group, isNull);
  });

  test('leaving a group is judged on the whole basket (limits, partners left behind)', () {
    final ds = {
      'D0': _deal('D0', 5, ['a', 'b'], buy: 2),
      'D1': _deal('D1', 3.3, ['e', 'a', 'b'], buy: 2, limit: 3),
    };
    final lines = <_Line>[
      (p: _p('b'), amount: 3, byWeight: false),
      (p: _p('e'), amount: 3, byWeight: false),
      (p: _p('a'), amount: 3, byWeight: false),
    ];
    expect(_total(priceBasket(lines, ds)), closeTo(44.6, 0.001));
    expect(_oldTotal(lines, ds), closeTo(44.6, 0.001));
  });

  test('random baskets never cost more than the old pricing', () {
    final r = Random(31);
    const codes = ['a', 'b', 'c', 'd', 'e'];
    for (var n = 0; n < 3000; n++) {
      final ds = <String, Deal>{};
      for (var k = 0; k < 1 + r.nextInt(4); k++) {
        final items = [for (final c in codes) if (r.nextDouble() < 0.4) c];
        if (items.isEmpty) continue;
        final buy = 1 + r.nextInt(3);
        ds['D$k'] = _deal('D$k', 2 + r.nextInt(12) / 2, items,
            buy: buy.toDouble(), limit: r.nextDouble() < 0.3 ? 1 + r.nextInt(4) : null);
      }
      final lines = <_Line>[
        for (final c in codes)
          if (r.nextDouble() < 0.6) (p: _p(c), amount: (1 + r.nextInt(3)).toDouble(), byWeight: false),
      ];
      expect(_total(priceBasket(lines, ds)), lessThanOrEqualTo(_oldTotal(lines, ds) + 0.001), reason: 'basket $n');
    }
  });
}
