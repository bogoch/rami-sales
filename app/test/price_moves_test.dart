import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/history.dart';
import 'package:rami_sales/price_moves.dart';
import 'package:rami_sales/screens/price_moves_view.dart';

Product _p(String code, double price) => Product(code, 'מוצר $code', '', price, null, null, const [], null);

PriceHistory _h(Map<String, List<List<num>>> rows, {int days = 14}) => PriceHistory.fromJson({
      'days': [for (var d = 1; d <= days; d++) '2026-12-${'$d'.padLeft(2, '0')}'],
      'cols': ['code', 'regular', 'deal'],
      'rows': [
        for (final e in rows.entries) [e.key, e.value, []],
      ],
    });

/// How much of each price line is drawn (1 = all of it).
List<double> _lines(WidgetTester t) => [
      for (final c in t.widgetList<CustomPaint>(find.byType(CustomPaint)))
        if (c.painter.runtimeType.toString() == '_SparkPainter') (c.painter as dynamic).t.value as double,
    ];

void main() {
  test('only real shelf price moves of the last week, biggest first', () {
    final h = _h({
      'down': [[0, 10], [10, 8]], // 20% cheaper on 11.12
      'up': [[0, 10], [9, 11], [12, 15]], // 50% dearer, the current price since 13.12
      'old': [[0, 10], [5, 12]], // moved more than a week ago
      'back': [[0, 10], [9, 14], [11, 10]], // went and came back
      'small': [[0, 10], [10, 10.15]], // under 2%
      'agorot': [[0, 1], [10, 1.09]], // under 10 agorot
      'ten': [[0, 1], [10, 1.1]],
      'typo': [[0, 4.9], [10, 21.9]], // ×4.5
      'typoDown': [[0, 30], [10, 10]], // ÷3
      'new': [[10, 5], [12, 6]], // wasn't there a week ago
      'stale': [[0, 10], [10, 8]], // the catalog says something else
      'gone': [[0, 10], [10, 8]],
    });
    final cat = Catalog([
      _p('down', 8),
      _p('up', 15),
      _p('old', 12),
      _p('back', 10),
      _p('small', 10.15),
      _p('agorot', 1.09),
      _p('ten', 1.1),
      _p('typo', 21.9),
      _p('typoDown', 10),
      _p('new', 6),
      _p('stale', 9),
    ]);
    final r = priceMoves(h, cat);
    expect(r.moves.map((m) => m.product.code), ['up', 'down', 'ten']);
    expect(r.moves[0].from, 10);
    expect(r.moves[0].since, DateTime(2026, 12, 13));
    expect(r.moves[0].down, isFalse);
    expect(r.moves[1].pct, closeTo(20, 0.001));
    expect(r.suspicious, 2);
    expect(r.asOf, DateTime(2026, 12, 14));
  });

  test('under a week of history says so', () {
    final r = priceMoves(_h({'a': [[0, 10], [3, 8]]}, days: 7), Catalog([_p('a', 8)]));
    expect(r.asOf, isNull);
    expect(r.moves, isEmpty);
  });

  test('counts in plain Hebrew', () {
    expect(movedCount(1, down: true), 'מוצר אחד הוזל');
    expect(movedCount(36, down: true), '36 מוצרים הוזלו');
    expect(movedCount(28, down: false), '28 מוצרים התייקרו');
  });

  Widget view(List<PriceMove> moves, {bool reduced = false, Set<String>? drawn}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: const Size(390, 844), disableAnimations: reduced),
          child: Scaffold(
            body: PriceMovesView(
                moves: moves,
                asOf: DateTime.now(),
                suspicious: 1,
                filtered: false,
                dealsById: const {},
                skipTags: const {},
                drawn: drawn ?? {},
                onTap: (_) {}),
          ),
        ),
      );

  testWidgets('sentence, sections, and a line that draws itself once', (t) async {
    final r = priceMoves(
        _h({'a': [[0, 10], [10, 8]], 'b': [[0, 10], [10, 12]]}), Catalog([_p('a', 8), _p('b', 12)]));
    final drawn = <String>{};
    await t.pumpWidget(view(r.moves, drawn: drawn));
    expect(find.textContaining('מוצר אחד הוזל ואחד התייקר השבוע', findRichText: true), findsOneWidget);
    expect(find.text('הוזלו'), findsOneWidget);
    expect(find.text('התייקרו'), findsOneWidget);
    expect(find.textContaining('שינוי חריג אחד'), findsOneWidget);
    expect(_lines(t), [0, 0]);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(_lines(t), [1, 1]);
    expect(drawn, {'a', 'b'});
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(view(r.moves, drawn: drawn));
    expect(_lines(t), [1, 1]);
  });

  testWidgets('reduced motion: drawn at once', (t) async {
    final r = priceMoves(_h({'a': [[0, 10], [10, 8]]}), Catalog([_p('a', 8)]));
    await t.pumpWidget(view(r.moves, reduced: true));
    expect(_lines(t), [1]);
  });

  testWidgets('nothing moved', (t) async {
    await t.pumpWidget(view(const []));
    expect(find.text('המחירים לא זזו השבוע'), findsOneWidget);
  });
}
