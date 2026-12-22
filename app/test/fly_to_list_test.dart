import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/fly_to_list.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart'; // ignore: depend_on_referenced_packages

/// A phone whose disk takes its time.
class _SlowStore extends InMemorySharedPreferencesStore {
  _SlowStore() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return super.setValue(valueType, key, value);
  }
}

/// The product that jumps to the list tab, and the badge that counts it in.
void main() {
  var count = 0, taps = 0, tab = 0;

  Widget app({bool reduced = false, double keyboard = 0}) => MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: reduced, viewInsets: EdgeInsets.only(bottom: keyboard)),
          child: child!,
        ),
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            resizeToAvoidBottomInset: false,
            body: Center(
              child: Builder(
                builder: (button) => TextButton(
                  onPressed: () {
                    taps++;
                    FlyToList.add(button,
                        already: false, from: FlyToList.rectOf(button), child: const Icon(Icons.egg, key: Key('tile')));
                    setState(() => count++);
                  },
                  child: const Text('add'),
                ),
              ),
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() => tab = i),
              destinations: [
                const NavigationDestination(icon: Icon(Icons.home), label: 'home'),
                NavigationDestination(
                  icon: ListBadge(key: FlyToList.target, count: () => count, icon: Icons.shopping_cart_outlined),
                  selectedIcon: ListBadge(key: FlyToList.target, count: () => count, icon: Icons.shopping_cart_rounded),
                  label: 'list',
                ),
              ],
            ),
          ),
        ),
      );

  setUp(() {
    count = 2;
    taps = tab = 0;
  });

  final tile = find.byKey(const Key('tile'));
  double badgeScale(WidgetTester t) => t
      .widget<Transform>(find.ancestor(of: find.byType(Badge), matching: find.byType(Transform)).first)
      .transform
      .getMaxScaleOnAxis();

  testWidgets('the badge counts the product only when its tile lands, then bumps', (t) async {
    await t.pumpWidget(app());
    await t.tap(find.text('add'));
    await t.pump();
    expect(tile, findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsNothing);
    await t.pump(kFlyDuration ~/ 2);
    expect(find.text('2'), findsOneWidget);
    await t.pump(kFlyDuration);
    await t.pump(const Duration(milliseconds: 60));
    expect(tile, findsNothing);
    expect(find.text('3'), findsOneWidget);
    expect(badgeScale(t), greaterThan(1.05));
    await t.pumpAndSettle();
    expect(badgeScale(t), 1);
    expect(find.text('2'), findsNothing);
  });

  testWidgets('quick taps fly separately, block nothing and leave nothing behind', (t) async {
    await t.pumpWidget(app());
    await t.tap(find.text('add'));
    await t.pump(const Duration(milliseconds: 30));
    await t.tap(find.text('add')); // under the first tile, which ignores the pointer
    await t.pump(const Duration(milliseconds: 30));
    expect(taps, 2);
    expect(tile, findsNWidgets(2));
    await t.pumpAndSettle();
    expect(tile, findsNothing);
    expect(find.text('4'), findsOneWidget);
    expect(FlyToList.inAir.value, 0);
  });

  testWidgets('the flight ends on the list tab, selected or not', (t) async {
    await t.pumpWidget(app());
    await t.tap(find.text('list'));
    await t.pumpAndSettle();
    await t.tap(find.text('add'));
    await t.pump();
    await t.pump(kFlyDuration - const Duration(milliseconds: 1));
    expect((t.getCenter(tile) - t.getCenter(find.byType(Badge))).distance, lessThan(3));
    await t.pumpAndSettle();
  });

  testWidgets('reduced motion: no flight, the count is there at once', (t) async {
    await t.pumpWidget(app(reduced: true));
    await t.tap(find.text('add'));
    await t.pump();
    expect(tile, findsNothing);
    expect(find.text('3'), findsOneWidget);
    expect(badgeScale(t), 1);
  });

  testWidgets('keyboard over the bottom bar: no flight', (t) async {
    await t.pumpWidget(app(keyboard: 250));
    await t.tap(find.text('add'));
    await t.pump();
    expect(tile, findsNothing);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('already on the list: a bump only', (t) async {
    await t.pumpWidget(app());
    FlyToList.add(t.element(find.text('add')), already: true, from: Rect.zero, child: const SizedBox(key: Key('tile')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(tile, findsNothing);
    expect(badgeScale(t), greaterThan(1.05));
    await t.pumpAndSettle();
  });

  testWidgets('torn down mid-flight: the count is given back', (t) async {
    await t.pumpWidget(app());
    await t.tap(find.text('add'));
    await t.pump(const Duration(milliseconds: 100));
    await t.pumpWidget(const SizedBox());
    await t.pump();
    expect(FlyToList.inAir.value, 0);
  });

  testWidgets('a slow save: the badge never dips, it stays until the landing', (t) async {
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesStorePlatform.instance = _SlowStore();
    final list = ShoppingList.instance;
    await list.load();
    list.items
      ..clear()
      ..add(ListItem(id: 'a', name: 'חלב', by: 'אמא'));
    await t.pumpWidget(MaterialApp(
      home: ListenableBuilder(
        listenable: list,
        builder: (context, _) => Scaffold(
          body: TextButton(
            onPressed: () {
              FlyToList.add(context, already: false, from: const Rect.fromLTWH(20, 20, 40, 40), child: const SizedBox());
              list.addItem('לחם');
            },
            child: const Text('add'),
          ),
          bottomNavigationBar: NavigationBar(destinations: [
            const NavigationDestination(icon: Icon(Icons.home), label: 'home'),
            NavigationDestination(
              icon: ListBadge(key: FlyToList.target, count: () => list.openCount, icon: Icons.shopping_cart_outlined),
              label: 'list',
            ),
          ]),
        ),
      ),
    ));
    await t.tap(find.text('add'));
    // before the save is done, after it, and still in the air
    for (var ms = 0; ms < 400; ms += 50) {
      await t.pump(Duration(milliseconds: ms == 0 ? 0 : 50));
      expect(find.text('1'), findsOneWidget, reason: '$ms ms');
      expect(find.text('2'), findsNothing, reason: '$ms ms');
    }
    await t.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
  });
}
