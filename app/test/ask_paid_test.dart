import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/screens/budget_recipes.dart';

// _saveTrip finishes the trip only on a button result; a dismissed dialog (null) means cancel.
void main() {
  Future<Future<({double? paid})?>> show(WidgetTester t, {bool finishing = true, double? initial}) async {
    late Future<({double? paid})?> result;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () => result = askPaid(ctx, estimate: 100, finishing: finishing, initial: initial),
          child: const Text('go'),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    return result;
  }

  testWidgets('finishing: back returns null (cancel)', (t) async {
    final r = await show(t);
    expect(find.text('סיימתם קנייה'), findsOneWidget);
    await t.binding.handlePopRoute(); // Android back
    await t.pumpAndSettle();
    expect(find.text('סיימתם קנייה'), findsNothing);
    expect(await r, isNull);
  });

  testWidgets('finishing: popUntil first route (notification tap) returns null', (t) async {
    final r = await show(t);
    Navigator.of(t.element(find.text('סיימתם קנייה'))).popUntil((route) => route.isFirst);
    await t.pumpAndSettle();
    expect(await r, isNull);
  });

  testWidgets('finishing: skip returns a result with no amount', (t) async {
    final r = await show(t);
    await t.tap(find.text('בלי סכום'));
    await t.pumpAndSettle();
    final v = await r;
    expect(v, isNotNull);
    expect(v!.paid, isNull);
  });

  testWidgets('finishing: "not finished yet" returns null (cancel)', (t) async {
    final r = await show(t);
    await t.tap(find.text('עוד לא סיימנו'));
    await t.pumpAndSettle();
    expect(find.text('סיימתם קנייה'), findsNothing);
    expect(await r, isNull);
  });

  testWidgets('finishing: all three actions fit a small phone with large text and the keyboard open', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    t.view.viewInsets = const FakeViewPadding(bottom: 260);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await show(t);
    expect(t.takeException(), isNull);
    final rects = [
      for (final s in ['עוד לא סיימנו', 'בלי סכום', 'שמור'])
        t.getRect(find.ancestor(of: find.text(s), matching: find.bySubtype<ButtonStyleButton>()))
    ];
    for (final r in rects) {
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(320));
      expect(r.bottom, lessThanOrEqualTo(640 - 260));
      expect(rects.where((o) => o.overlaps(r)), hasLength(1));
    }
  });

  testWidgets('finishing: save returns the typed amount', (t) async {
    final r = await show(t);
    await t.enterText(find.byType(TextField), '123.5');
    await t.tap(find.text('שמור'));
    await t.pumpAndSettle();
    expect((await r)?.paid, 123.5);
  });

  testWidgets('editing a trip: back to estimate still returns (paid: null)', (t) async {
    final r = await show(t, finishing: false, initial: 90);
    await t.tap(find.text('לפי ההערכה'));
    await t.pumpAndSettle();
    final v = await r;
    expect(v, isNotNull);
    expect(v!.paid, isNull);
  });
}
