import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'; // ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoPhotos extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(String url, {String? key, Map<String, String>? headers, bool withProgress = false}) =>
      const Stream.empty();
}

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

  // no product photos in tests (they need a cache folder)
  CachedNetworkImageProvider.defaultCacheManager = _NoPhotos();

  testWidgets('large text on a narrow phone: one short line under the sum', (t) => http.runWithClient(() async {
        SharedPreferences.setMockInitialValues({});
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(480, 844); // still narrow for ×2 text, and room for the test font's wide letters;
        addTearDown(t.view.reset);
        final settings = Settings();
        await settings.load();
        await ShoppingList.instance.load();
        await ShoppingList.instance.addItem('חלב', code: '1');
        await ShoppingList.instance.addItem('נרות');
        await t.runAsync(() => Api().catalog(settings.storeId));
        for (final (scale, short) in [(1.0, false), (2.0, true)]) {
          await t.pumpWidget(MaterialApp(
              builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
              home: Directionality(
                  textDirection: TextDirection.rtl, child: ListScreen(settings: settings, api: Api(), file: null))));
          for (var k = 0; k < 5; k++) {
            await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
            await t.pump(const Duration(milliseconds: 100));
          }
          expect(find.text('2 פריטים · אחד בלי מחיר'), short ? findsOneWidget : findsNothing);
          expect(find.text('אחד בלי מחיר'), short ? findsNothing : findsOneWidget);
        }
        await t.pumpWidget(const SizedBox());
      }, () => MockClient((req) async => req.url.path.contains('/catalog/')
          ? http.Response.bytes(
              utf8.encode(jsonEncode({
                'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'promoId', 'w'],
                'rows': [
                  ['1', 'חלב', '', 7.2, null, null, [], null, 0]
                ],
              })),
              200)
          : http.Response('', 404))));

  testWidgets('reduced motion: at once', (t) async {
    await t.pumpWidget(app(10, reduced: true));
    await t.pumpWidget(app(42.7, reduced: true));
    expect(find.text('הערכה: ₪42.70'), findsOneWidget);
  });
}
