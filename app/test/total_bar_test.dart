import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/ui.dart';

void main() {
  Widget app(double v, {bool reduced = false}) => MaterialApp(
      home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: RollingNis(v, prefix: 'הערכה: ', style: const TextStyle(fontSize: 20))));

  testWidgets('the sum rolls to its new value, screen readers get the final one at once', (t) async {
    await t.pumpWidget(app(10));
    expect(find.text('הערכה: ₪10'), findsOneWidget);
    await t.pumpWidget(app(42.7));
    await t.pump(const Duration(milliseconds: 100));
    final mid = t.widget<Text>(find.byType(Text));
    expect(mid.data, isNot('הערכה: ₪42.70'));
    expect(mid.data, matches(r'^הערכה: ₪\d+\.\d\d$'));
    expect(mid.semanticsLabel, 'הערכה: ₪42.70');
    await t.pumpAndSettle();
    expect(find.text('הערכה: ₪42.70'), findsOneWidget);
  });

  testWidgets('reduced motion: at once', (t) async {
    await t.pumpWidget(app(10, reduced: true));
    await t.pumpWidget(app(42.7, reduced: true));
    expect(find.text('הערכה: ₪42.70'), findsOneWidget);
  });
}
