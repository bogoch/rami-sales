import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/models.dart';

Deal _deal(String id, double promo, List<String> codes, {double buy = 1, double regular = 8}) => Deal.fromJson({
      'id': id, 'desc': 'd$id', 'pct': 20, 'save': 1, 'buyQty': buy, 'tags': [],
      'items': [for (final c in codes) {'code': c, 'name': c, 'regular': regular, 'promo': promo, 'pct': 20, 'save': 1}],
    });
Product _p(String code) => Product(code, code, 'm', 8, null, null, const [], null);

double _total(List<BasketPrice> b) => b.fold(0.0, (s, x) => s + x.cost);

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
}
