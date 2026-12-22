import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/screens/budget_recipes.dart';
import 'package:rami_sales/screens/receipt_screen.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The receipt at the end of a shop, and the same one from the trips history.
void main() {
  final at = DateTime(2026, 12, 22, 18, 5);
  Trip trip({double total = 100, double saved = 20.5, double? paid, int lines = 2, int? items}) =>
      Trip(at, total, saved, items ?? lines,
          paid: paid, lines: [for (var k = 0; k < lines; k++) TripLine('מוצר $k', cost: total / lines)]);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Budget.instance.load();
    await ShoppingList.instance.load();
  });

  late Future<bool> closed;
  var undone = 0;

  Future<void> open(WidgetTester t, Trip trip, {bool unsaved = false, bool reduced = false}) async {
    undone = 0;
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reduced), child: child!),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => closed = showNewReceipt(context,
                trip: trip, storeName: 'גוש עציון', onUndo: () => undone++, unsaved: unsaved),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 1));
  }

  double paperTop(WidgetTester t) => t.getTopLeft(find.text('הקבלה שלנו')).dy;

  testWidgets('prints itself: starts behind the bar and is all there within 1.8 seconds, also with 80 lines', (t) async {
    for (final lines in [1, 80]) {
      await open(t, trip(lines: lines));
      final bar = t.getRect(find.byType(SingleChildScrollView)).bottom;
      expect(paperTop(t), greaterThan(bar));
      await t.pump(const Duration(milliseconds: 600));
      expect(paperTop(t), lessThan(bar));
      expect(find.text('₪20.50'), findsNothing); // still counting
      await t.pump(const Duration(milliseconds: 1200));
      expect(t.hasRunningAnimations, isFalse);
      expect(find.text('₪20.50').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.text('סגירה'));
      await t.pumpAndSettle();
      expect(await closed, isFalse);
      expect(undone, 0);
    }
  });

  testWidgets('a long receipt scrolls back to its first line', (t) async {
    await open(t, trip(lines: 80, items: 84));
    await t.pumpAndSettle();
    expect(find.text('ועוד 4 פריטים'), findsOneWidget);
    expect(find.text('מוצר 0').hitTestable(), findsNothing);
    await t.drag(find.byType(SingleChildScrollView), const Offset(0, 9000));
    await t.pumpAndSettle();
    expect(find.text('מוצר 0').hitTestable(), findsOneWidget);
  });

  testWidgets('a touch on the paper skips to the end', (t) async {
    await open(t, trip());
    await t.pump(const Duration(milliseconds: 350));
    await t.tapAt(const Offset(195, 300));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(t.hasRunningAnimations, isFalse);
    expect(find.text('₪20.50'), findsOneWidget);
  });

  testWidgets('reduced motion: everything is there at once', (t) async {
    await open(t, trip(), reduced: true);
    expect(find.text('₪20.50'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 300)); // the page's own fade
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('the undo works while it prints', (t) async {
    await open(t, trip());
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('עוד לא סיימנו, להחזיר לעגלה'));
    await t.pumpAndSettle();
    expect(undone, 1);
    expect(await closed, isTrue);
    expect(find.byType(ReceiptScreen), findsNothing);
  });

  testWidgets('paid and estimate are both shown, each by its name', (t) async {
    await open(t, trip(paid: 112.3));
    await t.pumpAndSettle();
    expect(find.text('שילמתם בקופה'), findsOneWidget);
    expect(find.text('₪112.30'), findsOneWidget);
    expect(find.text('לפי המחירים באפליקציה'), findsOneWidget);
    expect(find.text('₪100'), findsOneWidget);
    expect(find.text('סה״כ בערך'), findsNothing);
    expect(find.text('במבצעים, לפי המחירים באפליקציה'), findsOneWidget);
  });

  testWidgets('no savings, no prices, no budget: no zeros', (t) async {
    final noPrices = Trip(at, 0, 0, 2, lines: const [TripLine('נרות'), TripLine('לחם', qty: 2)]);
    await open(t, noPrices, unsaved: true);
    await t.pumpAndSettle();
    expect(find.textContaining('₪'), findsNothing);
    expect(find.text('חסכתם'), findsNothing);
    expect(find.text('בלי מחיר'), findsNWidgets(2));
    await t.pumpWidget(const SizedBox());

    await open(t, Trip(at, 0, 0, 2, paid: 40, lines: noPrices.lines)); // the till's sum is all there is
    await t.pumpAndSettle();
    expect(find.text('₪40'), findsOneWidget);
    expect(find.text('לפי המחירים באפליקציה'), findsNothing);
    expect(find.text('חסכתם'), findsNothing);
  });

  testWidgets('the budget bar and the milestone stamp', (t) async {
    Budget.instance.trips = [Trip(at.subtract(const Duration(days: 3)), 300, 90, 5), trip()];
    Budget.instance.monthly = 1000;
    await open(t, trip());
    await t.pumpAndSettle();
    expect(find.text('נשארו ₪600 מתוך ₪1,000 החודש'), findsOneWidget);
    expect(find.byKey(const ValueKey('budget line')), findsNothing);
    // the track keeps the width of the paper, also when little of it is spent
    expect(t.getSize(find.byType(ClipRRect)).width, t.getSize(find.text('נשארו ₪600 מתוך ₪1,000 החודש')).width);
    expect(find.text('כל הכבוד! עברתם ₪100'), findsOneWidget);
    await t.pumpWidget(const SizedBox());

    Budget.instance.monthly = 350;
    await open(t, trip());
    await t.pumpAndSettle();
    expect(find.text('חריגה של ₪50 מתקציב של ₪350'), findsOneWidget);
    await t.pumpWidget(const SizedBox());

    // over it before this trip: the line shows where the budget ended
    Budget.instance.monthly = 200;
    await open(t, trip());
    await t.pumpAndSettle();
    final line = find.byKey(const ValueKey('budget line'));
    final bar = t.getRect(line);
    final mark = t.getCenter(find.descendant(of: line, matching: find.byType(Container)).last).dx;
    expect((bar.right - mark) / bar.width, moreOrLessEquals(0.5, epsilon: 0.02));
  });

  test('a milestone belongs to the trip that passed it', () {
    final a = Trip(DateTime(2026, 12, 1), 300, 90, 5), b = trip(), c = Trip(DateTime(2026, 12, 25), 100, 30, 2);
    expect([for (final x in [a, b, c]) milestoneOf(x, [c, a, b])], [null, 100, null]);
  });

  test('the WhatsApp text is short and says only what is known', () {
    expect(receiptText(trip(paid: 112.3), storeName: 'גוש עציון'),
        'קנינו ברמי לוי גוש עציון · 22.12\n2 פריטים, שילמנו ₪112.30\nחסכנו ₪20.50 במבצעים');
    expect(receiptText(trip(saved: 0, lines: 1)), 'קנינו ברמי לוי · 22.12\nפריט אחד, בערך ₪100');
    expect(receiptText(Trip(at, 0, 0, 3)), 'קנינו ברמי לוי · 22.12\n3 פריטים');
  });

  testWidgets('from the history: the same receipt, no undo, and the trip sheet keeps its actions', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    Budget.instance.trips = [trip(paid: 112.3)];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Directionality(
          textDirection: TextDirection.rtl,
          child: Builder(
              builder: (c) => TextButton(onPressed: () => showTripSheet(c, trip(paid: 112.3)), child: const Text('go'))),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('להוסיף את כל הקנייה לרשימה'), findsOneWidget);
    expect(find.text('לעדכן כמה שילמתם'), findsOneWidget);
    await t.tap(find.text('הקבלה שלנו'));
    await t.pumpAndSettle();
    expect(find.byType(ReceiptScreen), findsOneWidget);
    expect(find.text('₪20.50'), findsOneWidget);
    expect(find.textContaining('עוד לא סיימנו'), findsNothing);
    await t.tap(find.text('סגירה'));
    await t.pumpAndSettle();
    expect(find.byType(ReceiptScreen), findsNothing);
    expect(find.text('לעדכן כמה שילמתם'), findsOneWidget);
  });
}
