import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/screens/deal_card.dart';
import 'package:rami_sales/screens/list_screen.dart';

Deal _deal() => Deal.fromJson({
      'id': 'x',
      'desc': 'חלב',
      'pct': 30,
      'save': 3,
      'items': [
        {'code': '1', 'name': 'חלב', 'regular': 10, 'promo': 7, 'pct': 30, 'save': 3},
      ],
    });

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.linux]) {
    testWidgets('deal card add button: 36 to look at, 48 to tap (${platform.name})', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: platform),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: DealCard(deal: _deal(), dataDate: DateTime(2026, 12, 19), storeName: 's', onAdd: () {}),
          ),
        ),
      ));
      final button = find.byWidgetPredicate((w) => w is IconButton && w.tooltip == 'הוסף לרשימה');
      expect(button, findsOneWidget);
      final hit = tester.getSize(button);
      expect(hit.width, greaterThanOrEqualTo(48));
      expect(hit.height, greaterThanOrEqualTo(48));
      final visual = tester.getSize(find.descendant(of: button, matching: find.byType(Material)).first);
      expect(visual, const Size(36, 36));
    });
  }

  testWidgets('list stepper: same footprint as before, 48 to tap, taps reach the right button', (tester) async {
    var minus = 0, plus = 0;
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: StepperRow(
              value: const SizedBox(width: 20, height: 20),
              minus: IconButton(tooltip: 'פחות', icon: const Icon(Icons.remove), onPressed: () => minus++),
              plus: IconButton(tooltip: 'עוד', icon: const Icon(Icons.add), onPressed: () => plus++),
            ),
          ),
        ),
      ),
    ));
    final row = find.byType(StepperRow);
    expect(tester.getSize(row), const Size(40 + 20 + 40, 48));
    for (final t in ['פחות', 'עוד']) {
      expect(tester.getSize(find.byTooltip(t)), const Size(48, 48));
    }
    // RTL: minus is on the right. Tap its outer edge and a point past the old 40 slot.
    final r = tester.getRect(row);
    await tester.tapAt(Offset(r.right - 2, r.center.dy));
    await tester.tapAt(Offset(r.right - 44, r.center.dy));
    expect(minus, 2);
    await tester.tapAt(Offset(r.left + 2, r.center.dy));
    await tester.tapAt(Offset(r.left + 44, r.center.dy));
    expect(plus, 2);
  });
}
