import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/aisle_order.dart';
import 'package:rami_sales/alternatives.dart';
import 'package:rami_sales/category_style.dart';
import 'package:rami_sales/product_image.dart';
import 'package:rami_sales/screens/store_mode_screen.dart';
import 'package:rami_sales/screens/store_photo.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // photos never arrive (no cache folder), like a shop with no reception
  setUpAll(() => TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'), (_) => Completer<Object?>().future));

  Future<void> open(WidgetTester t, {Size size = const Size(390, 844), double scale = 1}) async {
    SharedPreferences.setMockInitialValues({});
    await AisleOrder.instance.load();
    await ShoppingList.instance.load();
    await ShoppingList.instance.addItem('קוטג 5% בגביע', code: '729000');
    await ShoppingList.instance.addItem('נרות');
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: StoreModeScreen(department: (_) => otherDepartment, priceText: (_) => '₪5.90', onDeal: (_) => false),
    ));
    await t.pump(const Duration(milliseconds: 500));
  }

  final name = find.text('קוטג 5% בגביע');

  testWidgets('every row has a picture; a tap on it shows it large without ticking', (t) async {
    await open(t);
    expect(find.byType(StorePhoto), findsNWidgets(2));
    expect(find.byType(ProductImage), findsOneWidget); // free text has the category tile only
    expect(find.byType(CategoryTile), findsNWidgets(2)); // shown at once, photo or not

    await t.tap(find.byType(ProductImage));
    await t.pumpAndSettle();
    expect(name, findsNWidgets(2)); // the row and the large view
    expect(find.text('קוטג 5% בגביע בעגלה'), findsNothing);
    await t.tap(find.text('₪5.90').last);
    await t.pumpAndSettle();
    expect(name, findsOneWidget);
    expect(ShoppingList.instance.items.any((i) => i.done), isFalse);
  });

  testWidgets('a tap on the free-text picture, or the rest of a row, ticks it', (t) async {
    await open(t);
    await t.tap(find.byType(CategoryTile).last);
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(name);
    await t.pump(const Duration(milliseconds: 600));
    expect(ShoppingList.instance.items.every((i) => i.done), isTrue);
    await t.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('a long press on the picture still moves the row aside', (t) async {
    await open(t);
    await t.longPress(find.byType(ProductImage));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('לא היה על המדף ·'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 9));
  });

  testWidgets('large text on a narrow phone drops the pictures', (t) async {
    await open(t, size: const Size(320, 700), scale: 2);
    expect(find.byType(StorePhoto), findsNothing);
    expect(t.takeException(), isNull);
  });
}
