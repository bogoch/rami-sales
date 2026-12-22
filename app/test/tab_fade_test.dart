import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/ui.dart';

/// Changing tabs: a short fade-in of the new one, without losing what the tabs hold.
void main() {
  var tab = 0, taps = 0;
  late StateSetter set;

  Widget app({bool reduced = false}) => MaterialApp(
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reduced), child: child!),
        home: StatefulBuilder(builder: (context, setState) {
          set = setState;
          return Material(
            child: TabFade(
              index: tab,
              child: IndexedStack(index: tab, children: [
                const TextField(),
                Center(child: TextButton(onPressed: () => taps++, child: const Text('second'))),
              ]),
            ),
          );
        }),
      );

  double opacity(WidgetTester t) => t
      .widget<FadeTransition>(find.descendant(of: find.byType(TabFade), matching: find.byType(FadeTransition)).first)
      .opacity
      .value;

  setUp(() => tab = taps = 0);

  testWidgets('the new tab fades in, taps work at once, and the old tab keeps its state', (t) async {
    await t.pumpWidget(app());
    expect(opacity(t), 1); // nothing moves on first show
    await t.enterText(find.byType(TextField), 'חלב');
    set(() => tab = 1);
    await t.pump();
    expect(opacity(t), 0);
    await t.tap(find.text('second'), warnIfMissed: false);
    expect(taps, 1);
    await t.pump(kTabFade ~/ 2);
    expect(opacity(t), inExclusiveRange(0, 1));
    await t.pumpAndSettle();
    expect(opacity(t), 1);
    set(() => tab = 0);
    await t.pumpAndSettle();
    expect(find.text('חלב'), findsOneWidget);
  });

  testWidgets('reduced motion: at once', (t) async {
    await t.pumpWidget(app(reduced: true));
    set(() => tab = 1);
    await t.pump();
    expect(opacity(t), 1);
  });
}
