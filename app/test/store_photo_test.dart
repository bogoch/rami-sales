import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file/local.dart'; // ignore: depend_on_referenced_packages
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'; // ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/aisle_order.dart';
import 'package:rami_sales/alternatives.dart';
import 'package:rami_sales/category_style.dart';
import 'package:rami_sales/product_image.dart';
import 'package:rami_sales/screens/store_mode_screen.dart';
import 'package:rami_sales/screens/store_photo.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The image cache: every photo is the file at [path], or none ever arrives.
class _Photos extends Fake implements CacheManager {
  final String? path;
  _Photos(this.path);

  @override
  Stream<FileResponse> getFileStream(String url, {String? key, Map<String, String>? headers, bool withProgress = false}) =>
      path == null
          ? const Stream.empty()
          : Stream.value(FileInfo(const LocalFileSystem().file(path), FileSource.Cache, DateTime(2100), url));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('photo');
    imageCache.clear();
    // no photo ever arrives, like a shop with no reception, unless a test says otherwise
    CachedNetworkImageProvider.defaultCacheManager = _Photos(null);
  });
  tearDown(() => dir.deleteSync(recursive: true));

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

  /// Opens with a photo that does arrive: it is read and decoded in real time.
  Future<void> openWithPhoto(WidgetTester t) async {
    final file = File('${dir.path}/p.png')..writeAsBytesSync(png);
    CachedNetworkImageProvider.defaultCacheManager = _Photos(file.path);
    await open(t);
    for (var i = 0; i < 200 && find.byType(RawImage).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle(); // the tile has faded out
  }

  final name = find.text('קוטג 5% בגביע');
  bool ticked() => ShoppingList.instance.items.firstWhere((i) => i.code == '729000').done;

  testWidgets('a tap on a photo shows it large without ticking', (t) async {
    await openWithPhoto(t);
    await t.tap(find.byType(ProductImage));
    await t.pumpAndSettle();
    expect(name, findsNWidgets(2)); // the row and the large view
    await t.tap(find.text('₪5.90').last);
    await t.pumpAndSettle();
    expect(name, findsOneWidget);
    expect(ticked(), isFalse);
  });

  testWidgets('a tap on the photo of a just ticked row takes the tick back', (t) async {
    await openWithPhoto(t);
    await t.tap(name);
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byType(ProductImage));
    await t.pump(const Duration(seconds: 1));
    expect(name, findsOneWidget);
    expect(ticked(), isFalse);
    await t.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('with no photo there is the tile, at once, and a tap on it ticks', (t) async {
    await open(t);
    expect(find.byType(StorePhoto), findsNWidgets(2));
    expect(find.byType(ProductImage), findsOneWidget); // free text has the category tile only
    expect(find.byType(CategoryTile), findsNWidgets(2));

    await t.tap(find.byType(ProductImage));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(Dialog), findsNothing);
    expect(ticked(), isTrue);
    await t.tap(find.byType(CategoryTile).first); // the free-text row's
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
