import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/history.dart';

void main() {
  final h = PriceHistory.fromJson({
    'days': [for (var d = 1; d <= 10; d++) '2026-12-${d.toString().padLeft(2, '0')}'],
    'dealSince': '2026-12-03',
    'cols': ['code', 'regular', 'deal'],
    'rows': [
      ['1', [[0, 10.0], [5, 12.0]], [[2, null], [6, 8.0], [8, null]]],
      ['2', [[0, 5.0]], []],
      ['3', [[4, 7.0]], []], // new product: no price before day 4
    ],
  });

  test('expands change points into daily prices with deals', () {
    final p = h.of('1')!;
    expect(p.regular, [10, 10, 10, 10, 10, 12, 12, 12, 12, 12]);
    expect(p.effective, [10, 10, 10, 10, 10, 12, 8, 8, 12, 12]);
    expect(p.lowest, 8);
    expect(p.lowestDay, DateTime(2026, 12, 8));
    expect(p.isLowest(8), isTrue);
    expect(p.isLowest(9), isFalse);
  });

  test('a flat price is never called "the lowest"', () {
    final p = h.of('2')!;
    expect(p.lowest, 5);
    expect(p.isLowest(5), isFalse);
  });

  test('days before a product appeared are unknown', () {
    final p = h.of('3')!;
    expect(p.effective.take(4), everyElement(isNull));
    expect(p.knownDays, 6);
    expect(h.of('nope'), isNull);
  });
}
