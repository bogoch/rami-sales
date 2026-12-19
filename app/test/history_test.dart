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

  test('worth waiting: recent deal runs and how often they come back', () {
    final w = PriceHistory.fromJson({
      'days': [for (var d = 1; d <= 20; d++) '2026-12-${d.toString().padLeft(2, '0')}'],
      'dealSince': '2026-12-01',
      'cols': ['code', 'regular', 'deal'],
      'rows': [
        ['1', [[0, 10.0]], [[0, null], [2, 7.0], [4, null], [10, 7.5], [12, null]]],
      ],
    }).of('1')!;
    expect(w.dealRuns.map((r) => (r.from, r.to, r.price)), [(2, 3, 7.0), (10, 11, 7.5)]);
    // 19 days of deal prices: say what happened, but no "every N days, worth waiting" verdict yet
    final short = w.waitHint(onDealNow: false, today: DateTime(2026, 12, 20))!;
    expect(short, contains('לפני 8 ימים'));
    expect(short, contains('פעמיים מאז 1.12'));
    expect(short, isNot(contains('כל 8 ימים')));
    expect(short, isNot(contains('כדאי לחכות')));
    expect(w.waitHint(onDealNow: false, today: DateTime(2026, 12, 13)), contains('אתמול'));
    // once deal prices cover 30 days the verdict is allowed
    final full = ProductHistory(w.days, w.regular, w.effective, 0, DateTime(2026, 11, 1));
    expect(full.waitHint(onDealNow: false, today: DateTime(2026, 12, 20)), contains('כל 8 ימים'));
    expect(full.waitHint(onDealNow: false, today: DateTime(2026, 12, 20)), contains('כדאי לחכות'));
    expect(w.waitHint(onDealNow: true), isNull);
  });

  test('chart span counts calendar days, not entries, when a run was missed', () {
    final h = ProductHistory([DateTime(2026, 11, 20), DateTime(2026, 12, 19)], [4.6, 5.2], [4.6, 5.2]);
    expect(h.chartDays, 30);
    expect(const ProductHistory([], [], []).chartDays, 0);
  });

  group('deal-price window while it fills', () {
    final today = DateTime(2026, 12, 19);
    ProductHistory since(DateTime? d) => ProductHistory([today], [5.0], [4.0], 0, d);

    test('deal prices since today', () {
      final p = since(today);
      expect(p.dealDaysMissing(today), 29);
      expect(p.dealWindowFull(today), isFalse);
      expect(p.fillingNote(today), 'מחירי מבצע נאספים מ־19.12 · עוד 29 ימים לתמונה מלאה');
      expect(p.lowestLabel(today), 'הכי זול מאז 19.12');
    });

    test('deal prices since 10 days ago', () {
      final p = since(DateTime(2026, 12, 9));
      expect(p.dealDaysMissing(today), 19);
      expect(p.fillingNote(today), 'מחירי מבצע נאספים מ־9.12 · עוד 19 ימים לתמונה מלאה');
      expect(p.lowestLabel(today), 'הכי זול מאז 9.12');
    });

    test('deal prices since 40 days ago: full window, no note', () {
      final p = since(DateTime(2026, 11, 9));
      expect(p.dealDaysMissing(today), 0);
      expect(p.dealWindowFull(today), isTrue);
      expect(p.fillingNote(today), isNull);
      expect(p.lowestLabel(today), 'הכי זול ב־30 יום');
      expect(p.lowestLabel(today, full: 'הכי זול בתקופה'), 'הכי זול בתקופה');
    });

    test('one and two days left read naturally; no dealSince means full', () {
      expect(since(DateTime(2026, 11, 21)).fillingNote(today), endsWith('עוד יום לתמונה מלאה'));
      expect(since(DateTime(2026, 11, 22)).fillingNote(today), endsWith('עוד יומיים לתמונה מלאה'));
      expect(since(null).fillingNote(today), isNull);
      expect(since(null).lowestLabel(today), 'הכי זול ב־30 יום');
    });

    test('boundary: deal prices since 20.11 fill the 30 days up to 19.12', () {
      final p = since(DateTime(2026, 11, 20));
      expect(p.dealDaysMissing(today), 0);
      expect(p.fillingNote(today), isNull);
    });

    test('fromJson passes dealSince through', () {
      expect(h.of('1')!.dealSince, DateTime(2026, 12, 3));
    });
  });
}
