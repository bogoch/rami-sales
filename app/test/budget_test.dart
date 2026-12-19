import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/history.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('parsePaid reads comma decimals, thousands, ₪ and junk', () {
    expect(parsePaid('612,50'), 612.5);
    expect(parsePaid('612,5'), 612.5);
    expect(parsePaid('1,234.50'), 1234.5);
    expect(parsePaid('1,234'), 1234);
    expect(parsePaid('₪ 612'), 612);
    expect(parsePaid('612.5'), 612.5);
    expect(parsePaid(''), isNull);
    expect(parsePaid('abc'), isNull);
    expect(parsePaid('0'), isNull);
  });

  test('undo removes the trip by time even after its paid amount changed', () async {
    SharedPreferences.setMockInitialValues({});
    final b = Budget();
    await b.load();
    final t = Trip(DateTime.now(), 85, 0, 3);
    await b.addTrip(t);
    await b.setPaid(t, 600);
    await b.removeTripAt(t.at);
    expect(b.trips, isEmpty);
  });

  test('Trip JSON round trip with and without a paid amount', () {
    final at = DateTime(2026, 12, 19, 10);
    final plain = Trip(at, 85, 4, 12).toJson();
    expect(plain.containsKey('paid'), isFalse); // old shape unchanged
    final back = Trip.fromJson(plain);
    expect(back.paid, isNull);
    expect(back.spend, 85);
    final paid = Trip.fromJson(Trip(at, 85, 4, 12, paid: 612.5).toJson());
    expect(paid.paid, 612.5);
    expect(paid.total, 85);
    expect(paid.spend, 612.5);
    // an old saved trip (no "paid", no "saved"/"n") still reads
    expect(Trip.fromJson({'at': at.millisecondsSinceEpoch, 'total': 40}).spend, 40);
  });

  test('budget totals and forecast prefer what was paid at the till', () async {
    SharedPreferences.setMockInitialValues({});
    final b = Budget();
    await b.load();
    final now = DateTime.now();
    await b.addTrip(Trip(now, 85, 0, 12, paid: 600));
    await b.addTrip(Trip(now, 100, 0, 5));
    expect(b.spent(now), 700);
    final t = b.trips.last;
    await b.setPaid(t, 140);
    expect(b.spent(now), 740);
    expect(b.trips.last.paid, 140);
    await b.setPaid(b.trips.last, null); // back to the estimate
    expect(b.spent(now), 700);
    final p = await SharedPreferences.getInstance();
    expect(p.getString('trips'), contains('"paid":600'));

    final trips = [Trip(DateTime(2026, 12, 3), 50, 0, 10, paid: 300), Trip(DateTime(2026, 12, 9), 300, 0, 10)];
    expect(forecastMonth(trips, DateTime(2026, 12, 10)), closeTo(600 / 10 * 31, 0.01));
  });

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

  test('no "since you added it" price from before deal prices were recorded', () {
    final h = PriceHistory.fromJson({
      'cols': ['code', 'reg', 'deal'],
      'days': ['2026-12-17', '2026-12-18', '2026-12-19'],
      'dealSince': '2026-12-19',
      'rows': [
        ['a', [[0, 10.0]], [[2, 7.0]]],
      ],
    });
    final ph = h.of('a')!;
    // a deal may already have run on the 17th: its deal price is unknown, so no comparison
    expect(priceOn(ph, DateTime(2026, 12, 17, 20)), isNull);
    expect(priceOn(ph, DateTime(2026, 12, 19, 9)), 7);
  });
}
