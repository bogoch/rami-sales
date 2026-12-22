import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/budget_chart.dart';
import 'package:rami_sales/screens/budget_recipes.dart';
import 'package:rami_sales/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime(2026, 12, 22);

  test('months from a start, oldest first, with spent (paid wins), saved and trip counts', () {
    final s = monthSeries([
      Trip(DateTime(2026, 12, 3), 100, 10, 1),
      Trip(DateTime(2026, 12, 9), 200, 5, 1, paid: 250),
      Trip(DateTime(2026, 10, 1), 40, 0, 1),
      Trip(DateTime(2025, 12, 1), 999, 9, 1), // a year ago: not this December
    ], from: DateTime(2026, 10), now: now);
    expect(s.map((m) => m.month.month), [10, 11, 12]); // never past this month
    expect(s.last.spent, 350);
    expect(s.last.saved, 15);
    expect(s.last.trips, 2);
    expect(s.first.spent, 40);
    expect(s[1].trips, 0);
  });

  test('the window starts at the first trip, and moves only for a month outside it', () {
    DateTime start(List<Trip> t, DateTime? held, DateTime pick, [int count = 6]) =>
        windowStart(t, held: held, selected: pick, now: now, count: count);
    final oct = [Trip(DateTime(2026, 10, 20), 1, 0, 1)];
    expect(start(oct, null, DateTime(2026, 12)), DateTime(2026, 10));
    final old = [Trip(DateTime(2025, 11, 20), 1, 0, 1)];
    expect(start(old, null, DateTime(2026, 12)), DateTime(2026, 7));
    expect(start(old, DateTime(2026, 7), DateTime(2026, 3)), DateTime(2026, 3));
    // held while the pick is inside, also a newer month
    expect(start(old, DateTime(2026, 3), DateTime(2026, 8)), DateTime(2026, 3));
    expect(start(old, DateTime(2026, 3), DateTime(2026, 9)), DateTime(2026, 4));
    expect(start(old, null, DateTime(2026, 12), 5), DateTime(2026, 8));
    // across the year's turn
    expect(windowStart(old, held: null, selected: DateTime(2027, 1), now: DateTime(2027, 1, 5)), DateTime(2026, 8));
  });

  test('two months are needed to compare', () {
    final a = Trip(DateTime(2026, 12, 3), 1, 0, 1), b = Trip(DateTime(2026, 12, 9), 1, 0, 1);
    expect(hasTwoMonths([]), isFalse);
    expect(hasTwoMonths([a, b]), isFalse);
    expect(hasTwoMonths([a, Trip(DateTime(2025, 12, 3), 1, 0, 1)]), isTrue);
  });

  test('bought most: more than once only, weighed once per trip, at most five', () {
    Trip trip(List<TripLine> l) => Trip(now, 0, 0, l.length, lines: l);
    final top = topBought([
      trip(const [TripLine('חלב', code: 'm', qty: 2), TripLine('עגבניות', code: 't', kg: 1.5), TripLine('נרות')]),
      trip(const [TripLine('חלב', code: 'm', qty: 3), TripLine('עגבניות', code: 't', kg: 2), TripLine('נרות')]),
      trip(const [TripLine('א', code: 'a'), TripLine('ב', code: 'b', qty: 2), TripLine('ג', code: 'c', qty: 2)]),
      trip(const [TripLine('ד', code: 'd', qty: 2)]),
    ]);
    expect(top.length, 5);
    expect(top.take(3).map((b) => (b.name, b.count)), [('חלב', 5), ('עגבניות', 2), ('נרות', 2)]);
    expect(topBought([trip(const [TripLine('א', code: 'a'), TripLine('ב', code: 'b', kg: 1)])]), isEmpty);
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
    expect(find.bySemanticsLabel('${monthLabel(back(0))}: הוצאתם ₪3,000, חסכתם ₪20, מעל התקציב, עד היום'), findsOneWidget);
    expect(find.descendant(of: find.byType(MonthBars), matching: find.text('עד היום')), findsOneWidget);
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
    await open(t, [for (var i = 0; i < 6; i++) trip(back(i), 100)], width: 320);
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
