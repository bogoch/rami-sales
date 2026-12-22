import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/budget_chart.dart';
import 'package:rami_sales/screens/budget_recipes.dart';
import 'package:rami_sales/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime(2026, 12, 22);

  test('six months, oldest first, with spent (paid wins), saved and trip counts', () {
    final s = monthSeries([
      Trip(DateTime(2026, 12, 3), 100, 10, 1),
      Trip(DateTime(2026, 12, 9), 200, 5, 1, paid: 250),
      Trip(DateTime(2026, 10, 1), 40, 0, 1),
      Trip(DateTime(2025, 12, 1), 999, 9, 1), // a year ago: not this December
    ], selected: DateTime(2026, 12), now: now);
    expect(s.map((m) => m.month.month), [7, 8, 9, 10, 11, 12]);
    expect(s.last.spent, 350);
    expect(s.last.saved, 15);
    expect(s.last.trips, 2);
    expect(s[3].spent, 40);
    expect(s[4].trips, 0);
  });

  test('a month older than the window moves it back to start there', () {
    final s = monthSeries([], selected: DateTime(2026, 2), now: now);
    expect(s.first.month, DateTime(2026, 2));
    expect(s.last.month, DateTime(2026, 7));
    // across the year's turn
    expect(monthSeries([], selected: DateTime(2027, 1), now: DateTime(2027, 1, 5)).first.month, DateTime(2026, 8));
  });

  test('fewer columns keep the newest months, and the picked one', () {
    final s = monthSeries([], selected: DateTime(2026, 12), now: now);
    List<int> shown(DateTime pick) => [for (final m in fitting(s, pick, 5)) m.month.month];
    expect(shown(DateTime(2026, 12)), [8, 9, 10, 11, 12]);
    expect(shown(DateTime(2026, 7)), [7, 8, 9, 10, 11]);
    expect(fitting(s, DateTime(2026, 12), 7), s);
  });

  test('two months are needed to compare', () {
    final a = Trip(DateTime(2026, 12, 3), 1, 0, 1), b = Trip(DateTime(2026, 12, 9), 1, 0, 1);
    expect(hasTwoMonths([]), isFalse);
    expect(hasTwoMonths([a, b]), isFalse);
    expect(hasTwoMonths([a, Trip(DateTime(2025, 12, 3), 1, 0, 1)]), isTrue);
  });

  test('bought most: units, weighed once per trip, at most five', () {
    Trip trip(List<TripLine> l) => Trip(now, 0, 0, l.length, lines: l);
    final top = topBought([
      trip(const [TripLine('חלב', code: 'm', qty: 2), TripLine('עגבניות', code: 't', kg: 1.5), TripLine('נרות')]),
      trip(const [TripLine('חלב', code: 'm', qty: 3), TripLine('עגבניות', code: 't', kg: 2), TripLine('נרות')]),
      trip(const [TripLine('א', code: 'a'), TripLine('ב', code: 'b'), TripLine('ג', code: 'c')]),
    ]);
    expect(top.length, 5);
    expect(top.take(3).map((b) => (b.name, b.count)), [('חלב', 5), ('עגבניות', 2), ('נרות', 2)]);
    expect(topBought([Trip(now, 10, 0, 1)]), isEmpty);
  });

  Future<void> open(WidgetTester t, List<Trip> trips, {double? budget, double width = 390, double scale = 1, bool settle = true, bool reduced = false}) async {
    SharedPreferences.setMockInitialValues({});
    await Budget.instance.load();
    Budget.instance
      ..trips = trips
      ..monthly = budget;
    t.view.physicalSize = Size(width, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale), disableAnimations: reduced),
          child: Directionality(textDirection: TextDirection.rtl, child: child!)),
      home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(onPressed: () => showBudgetSheet(context), child: const Text('open')))),
    ));
    await t.tap(find.text('open'));
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump();
    }
  }

  // the sheet shows the real current month
  final today = DateTime.now();
  DateTime back(int months) => DateTime(today.year, today.month - months, 1, 12);
  Trip trip(DateTime at, double total) =>
      Trip(at, total, 20, 1, lines: const [TripLine('קוטג', code: 'x', qty: 2, cost: 10)]);
  String monthLabel(DateTime m) => '${monthNames[m.month - 1]} ${m.year}';

  testWidgets('tapping a month moves the sheet to it, newest on the left', (t) async {
    final s = t.ensureSemantics();
    await open(t, [trip(back(0), 3000), trip(back(1), 800)], budget: 2500);
    expect(find.byType(MonthBars), findsOneWidget);
    expect(find.byType(TopBought), findsOneWidget);
    final newest = find.descendant(of: find.byType(MonthBars), matching: find.text(monthNames[back(0).month - 1]));
    final older = find.descendant(of: find.byType(MonthBars), matching: find.text(monthNames[back(1).month - 1]));
    expect(t.getCenter(newest).dx, lessThan(t.getCenter(older).dx));
    expect(find.bySemanticsLabel('${monthLabel(back(0))}: הוצאתם ₪3,000, חסכתם ₪20, מעל התקציב'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('${monthLabel(back(1))}: הוצאתם ₪800, חסכתם ₪20'));
    await t.pumpAndSettle();
    expect(find.text(monthLabel(back(1))), findsOneWidget); // the sheet's title
    expect(find.text('נשארו ₪1,700 מתוך ₪2,500'), findsOneWidget);
    s.dispose();
  });

  testWidgets('the bars grow when the sheet opens, and are whole at once with reduced motion', (t) async {
    double tallest() => [
          for (final e in find
              .descendant(of: find.byType(MonthBars), matching: find.byType(Container))
              .evaluate())
            if ((e.widget as Container).decoration != null) t.getSize(find.byWidget(e.widget)).height
        ].reduce((a, b) => a > b ? a : b);
    final trips = [trip(back(0), 3000), trip(back(1), 800)];
    await open(t, trips, settle: false);
    await t.pump(const Duration(milliseconds: 100));
    final early = tallest();
    await t.pumpAndSettle();
    expect(early, lessThan(tallest() * 0.9));
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    await open(t, trips, settle: false, reduced: true);
    final first = tallest();
    await t.pumpAndSettle();
    expect(first, tallest());
  });

  testWidgets('one month of trips: no months chart; no budget: no bar; no trips: neither', (t) async {
    await open(t, [trip(back(0), 100)]);
    expect(find.byType(MonthBars), findsNothing);
    expect(find.byType(BudgetBar), findsNothing);
    expect(find.byType(TopBought), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    await open(t, [], budget: 2000);
    expect(find.byType(BudgetBar), findsOneWidget);
    expect(find.byType(TopBought), findsNothing);
    expect(find.byType(MonthBars), findsNothing);
  });

  testWidgets('a narrow phone shows five columns, each wide enough to tap', (t) async {
    await open(t, [trip(back(0), 100), trip(back(1), 200)], width: 320);
    final names = find.descendant(of: find.byType(MonthBars), matching: find.byType(Pressable));
    expect(names, findsNWidgets(5));
    expect(t.getSize(names.first).width, greaterThanOrEqualTo(48));
  });

  testWidgets('large text on a narrow phone: rows, nothing overflows', (t) async {
    await open(t, [trip(back(0), 3000), trip(back(1), 12345)], budget: 2500, width: 320, scale: 2);
    await t.scrollUntilVisible(find.text('קנינו הכי הרבה'), 200, scrollable: find.byType(Scrollable).last);
    expect(t.takeException(), isNull);
  });
}
