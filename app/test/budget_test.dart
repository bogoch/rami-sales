import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/history.dart';

void main() {
  test('forecast: this month pace after a week, nothing before', () {
    final trips = [Trip(DateTime(2026, 12, 3), 300, 0, 10), Trip(DateTime(2026, 12, 9), 300, 0, 10)];
    expect(forecastMonth(trips, DateTime(2026, 12, 5)), isNull);
    expect(forecastMonth(trips, DateTime(2026, 12, 10)), closeTo(600 / 10 * 31, 0.01));
  });

  test('forecast: with history, the usual daily spend fills the days left', () {
    final trips = [
      for (var d = 0; d < 8; d++) Trip(DateTime(2026, 10, 20).add(Duration(days: 7 * d)), 350, 0, 10),
    ];
    final f = forecastMonth(trips, DateTime(2026, 12, 10, 12))!;
    expect(f, greaterThan(500));
    expect(f, lessThan(2500));
  });

  test('basket inflation weights by how often a product is bought', () {
    final h = PriceHistory.fromJson({
      'cols': ['code', 'reg', 'deal'],
      'days': ['2026-11-20', '2026-12-19'],
      'rows': [
        ['a', [[0, 10.0], [1, 11.0]], []],
        ['b', [[0, 5.0]], []],
        ['c', [[0, 20.0]], []],
      ],
    });
    final r = basketInflation(h, [
      (code: 'a', name: 'A', weight: 5),
      (code: 'b', name: 'B', weight: 1),
      (code: 'c', name: 'C', weight: 1),
    ])!;
    expect(r.pct, closeTo((55 + 5 + 20) / (50 + 5 + 20) * 100 - 100, 0.01));
    expect(r.up.first.name, 'A');
  });

  test('price on the day an item was added', () {
    final h = PriceHistory.fromJson({
      'cols': ['code', 'reg', 'deal'],
      'days': ['2026-12-17', '2026-12-18', '2026-12-19'],
      'rows': [
        ['a', [[0, 10.0]], [[1, 7.0], [2, null]]],
      ],
    });
    final ph = h.of('a')!;
    expect(priceOn(ph, DateTime(2026, 12, 17, 20)), 10);
    expect(priceOn(ph, DateTime(2026, 12, 18, 9)), 7);
    expect(priceOn(ph, DateTime(2026, 12, 1)), isNull);
  });
}
