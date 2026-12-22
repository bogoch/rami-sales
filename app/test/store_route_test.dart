import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/aisle_order.dart';
import 'package:rami_sales/alternatives.dart';
import 'package:rami_sales/screens/store_mode_screen.dart';
import 'package:rami_sales/screens/store_route.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _dept = {
  'חלב': 'מוצרי חלב וביצים',
  'ביצים': 'מוצרי חלב וביצים',
  'לחם': 'לחם ומאפים',
};

Future<void> _open(WidgetTester t, {bool reduced = false, Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  await AisleOrder.instance.load();
  await ShoppingList.instance.load();
  for (final n in _dept.keys) {
    await ShoppingList.instance.addItem(n);
  }
  await t.pumpWidget(MaterialApp(
    builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: Directionality(textDirection: TextDirection.rtl, child: child!)),
    home: StoreModeScreen(department: (i) => _dept[i.name] ?? otherDepartment, priceText: (_) => null, onDeal: (_) => false),
  ));
  await t.pumpAndSettle();
}

String _line(WidgetTester t) => t
    .widgetList<RichText>(find.descendant(of: find.byType(StoreRouteBar), matching: find.byType(RichText)))
    .map((w) => w.text.toPlainText())
    .join();

Map<int, bool> _closed(WidgetTester t) {
  final all = t.widgetList<RouteSegment>(find.byType(RouteSegment)).toList();
  return {for (var i = 0; i < all.length; i++) i: all[i].complete};
}

void main() {
  test('one stop per department, where the route first reaches it', () {
    final stops = routeStops(['a1', 'b1', 'a2'], dept: (r) => r[0], done: (r) => r == 'a2');
    expect(stops, [(dept: 'a', done: 1, total: 2), (dept: 'b', done: 0, total: 1)]);
  });

  test('widths follow the counts, keep a minimum, and always fit', () {
    final w = routeWidths([1, 9], 300);
    expect(w[0], greaterThanOrEqualTo(kRouteMinSegment));
    expect(w[1], greaterThan(w[0] * 5));
    expect(w[0] + w[1] + kRouteGap, closeTo(300, 0.01));
    final many = routeWidths(List.filled(14, 3), 120); // not even the minimums fit
    expect(many.fold(0.0, (a, b) => a + b) + kRouteGap * 13, closeTo(120, 0.01));
    expect(routeWidths([], 300), isEmpty);
  });

  testWidgets('the line and headings follow the ticks, and rows and header stay put', (t) async {
    await _open(t);
    expect(_line(t), contains('הבא: לחם ומאפים · פריט אחד'));
    expect(find.text('0 מתוך 2'), findsOneWidget);
    final header = t.getSize(find.byType(AppBar)).height;
    final y = t.getTopLeft(find.text('ביצים')).dy;

    await t.tap(find.text('חלב'));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('1 מתוך 2'), findsOneWidget);
    expect(t.getTopLeft(find.text('ביצים')).dy, y); // still held in place
    expect(t.getSize(find.byType(AppBar)).height, header);
    await t.pump(const Duration(milliseconds: 600));

    await t.tap(find.text('לחם'));
    await t.pumpAndSettle(const Duration(seconds: 1));
    expect(_closed(t), {0: true, 1: false});
    expect(_line(t), contains('הבא: מוצרי חלב וביצים · פריט אחד'));

    await t.tap(find.text('ביצים'));
    await t.pumpAndSettle(const Duration(seconds: 1));
    expect(_closed(t), {0: true, 1: true});
    expect(_line(t), contains('עברתם את כל המסלול'));
    expect(t.getSize(find.byType(AppBar)).height, header);
    expect(find.byType(DrawnCheck), findsOneWidget);

    // the partner puts one back: the segment opens again
    ShoppingList.instance.setDone(ShoppingList.instance.items.firstWhere((i) => i.name == 'לחם').id, false);
    await t.pumpAndSettle();
    expect(_closed(t), {0: false, 1: true});
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('"next" counts only up to where the route leaves the department', (t) async {
    await _open(t, prefs: {
      aisleItemTripsKey: encodeItemTrips([
        [('n:חלב', 'מוצרי חלב וביצים'), ('n:לחם', 'לחם ומאפים'), ('n:ביצים', 'מוצרי חלב וביצים')]
      ]),
    });
    expect(find.byType(RouteSegment), findsNWidgets(2));
    expect(_line(t), contains('הבא: מוצרי חלב וביצים · פריט אחד'));
  });

  testWidgets('something not on the shelf leaves its department open', (t) async {
    await _open(t, reduced: true);
    await t.longPress(find.text('לחם'));
    await t.pumpAndSettle();
    expect(_closed(t), {0: false, 1: false});
    expect(_line(t), contains('הבא: מוצרי חלב וביצים · 2 פריטים'));
    await t.pumpAndSettle(const Duration(seconds: 5));
  });
}
