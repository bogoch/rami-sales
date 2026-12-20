import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/aisle_order.dart';
import 'package:rami_sales/alternatives.dart';
import 'package:rami_sales/screens/store_mode_screen.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => departmentOrderInUse = departmentOrder);

  Future<void> openStoreMode(WidgetTester t) async {
    SharedPreferences.setMockInitialValues({});
    await AisleOrder.instance.load();
    await ShoppingList.instance.load();
    await ShoppingList.instance.addItem('עגבניות');
    await ShoppingList.instance.addItem('חלב');
    final dept = {'עגבניות': 'פירות וירקות', 'חלב': 'מוצרי חלב וביצים'};
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          // something on screen listens to the learned order, like the list does
          body: ListenableBuilder(
            listenable: AisleOrder.instance,
            builder: (_, __) => Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => StoreModeScreen(
                    department: (i) => dept[i.name] ?? otherDepartment,
                    priceText: (_) => null,
                    onDeal: (_) => false,
                  ),
                )),
                child: Text('open ${AisleOrder.instance.trips.length}'),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open 0'));
    await t.pumpAndSettle();
  }

  testWidgets('leaving store mode records the walk without a build-time exception', (t) async {
    await openStoreMode(t);
    await t.tap(find.text('עגבניות'));
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(find.text('חלב'));
    await t.pump(const Duration(milliseconds: 600));
    Navigator.of(t.element(find.byType(StoreModeScreen))).pop();
    await t.pumpAndSettle(const Duration(seconds: 4));
    expect(t.takeException(), isNull);
    expect(AisleOrder.instance.trips, [
      ['פירות וירקות', 'מוצרי חלב וביצים']
    ]);
    expect(find.text('open 1'), findsOneWidget);
    expect(AisleOrder.instance.itemTrips, [
      [('n:עגבניות', 'פירות וירקות'), ('n:חלב', 'מוצרי חלב וביצים')]
    ]);
  });

  testWidgets('an undone tick is left out of the walk', (t) async {
    await openStoreMode(t);
    await t.tap(find.text('עגבניות'));
    await t.pump(const Duration(milliseconds: 600)); // in the cart now
    t.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed(); // the snackbar's "בטל"
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('חלב'));
    await t.pump(const Duration(milliseconds: 600));
    Navigator.of(t.element(find.byType(StoreModeScreen))).pop();
    await t.pumpAndSettle(const Duration(seconds: 4));
    expect(t.takeException(), isNull);
    expect(AisleOrder.instance.trips, [
      ['מוצרי חלב וביצים']
    ]);
  });

  testWidgets('product mode puts a product where it was picked last time', (t) async {
    SharedPreferences.setMockInitialValues({
      aisleItemTripsKey: encodeItemTrips([
        [('n:חלב', 'מוצרי חלב וביצים'), ('n:לחם', 'לחם ומאפים'), ('n:עגבניות', 'פירות וירקות')]
      ]),
    });
    await AisleOrder.instance.load();
    await ShoppingList.instance.load();
    await ShoppingList.instance.addItem('עגבניות');
    await ShoppingList.instance.addItem('חלב');
    final dept = {'עגבניות': 'פירות וירקות', 'חלב': 'מוצרי חלב וביצים'};
    await t.pumpWidget(MaterialApp(
      home: StoreModeScreen(
        department: (i) => dept[i.name] ?? otherDepartment,
        priceText: (_) => null,
        onDeal: (_) => false,
      ),
    ));
    await t.pump();
    double y(String s) => t.getTopLeft(find.text(s)).dy;
    expect(y('חלב') < y('עגבניות'), isTrue); // by department, vegetables would come first

    await AisleOrder.instance.setByProduct(false);
    await t.pumpWidget(MaterialApp(
      home: StoreModeScreen(
        key: UniqueKey(),
        department: (i) => dept[i.name] ?? otherDepartment,
        priceText: (_) => null,
        onDeal: (_) => false,
      ),
    ));
    await t.pump();
    expect(y('עגבניות') < y('חלב'), isTrue);
  });
}
