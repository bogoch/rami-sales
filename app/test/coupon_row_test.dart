import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'; // ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A coupon price is named on the row, and never counted in it.
final _catalog = {
  'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'promoId', 'w'],
  'rows': [
    ['1', 'חלב', '', 7.2, null, null, [], 'c1', 0],
    ['2', 'גבינה', '', 60, 'kg', null, [], 'c2', 1],
  ],
};
final _deals = {
  'store': '23',
  'generated': '2026-01-01T00:00:00Z',
  'deals': [
    {
      'id': 'c1', 'desc': 'חלב בקופון', 'pct': 86, 'save': 6.2, 'buyQty': 1, 'tags': ['coupon'],
      'items': [
        {'code': '1', 'name': 'חלב', 'regular': 7.2, 'promo': 1, 'pct': 86, 'save': 6.2}
      ],
    },
    {
      'id': 'c2', 'desc': 'גבינה בקופון', 'pct': 50, 'save': 30, 'buyQty': 1, 'tags': ['coupon'],
      'items': [
        {'code': '2', 'name': 'גבינה', 'regular': 60, 'promo': 30, 'pct': 50, 'save': 30, 'unit': 'kg'}
      ],
    }
  ],
};

class _NoPhotos extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(String url, {String? key, Map<String, String>? headers, bool withProgress = false}) =>
      const Stream.empty();
}

void main() {
  // no product photos in tests (they need a cache folder): the category tile stays
  CachedNetworkImageProvider.defaultCacheManager = _NoPhotos();

  Future<http.Response> handle(http.Request req) async {
    final path = req.url.path;
    final body = path.contains('/catalog/') ? _catalog : null;
    return body == null ? http.Response('', 404) : http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  }

  Future<void> open(WidgetTester t, Map<String, Object> prefs, {String code = '1', int qty = 1}) async {
    SharedPreferences.setMockInitialValues(prefs);
    final settings = Settings();
    await settings.load();
    await ShoppingList.instance.load();
    await ShoppingList.instance.addItem(code == '1' ? 'חלב' : 'גבינה', code: code);
    await ShoppingList.instance.setQty(ShoppingList.instance.items.single.id, qty);
    await t.runAsync(() => Api().catalog(settings.storeId));
    await t.pumpWidget(MaterialApp(
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: ListScreen(settings: settings, api: Api(), file: DealsFile.fromJson(_deals)))));
    for (var k = 0; k < 5; k++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Finder text(String s) => find.textContaining(s, findRichText: true);

  for (final (name, code, qty, line) in [
    ('two of them: the coupon price is per unit', '1', 2, '₪1 ליחידה עם קופון'),
    ('sold by weight: the coupon price is per kg', '2', 1, '₪30 לק״ג עם קופון'),
  ]) {
    testWidgets(name, (t) => http.runWithClient(() async {
          await open(t, {}, code: code, qty: qty);
          expect(text(line), findsOneWidget);
          await t.pumpWidget(const SizedBox());
        }, () => MockClient(handle)));
  }

  for (final (name, hidden, shown) in [
    ('a coupon price is on the row, and the total ignores it', <String, Object>{}, 1),
    ('coupons hidden: nothing on the row', {'hiddenTags': ['coupon']}, 0),
    ('this deal hidden: nothing on the row', {'hiddenDeals': ['c1']}, 0),
  ]) {
    testWidgets(name, (t) => http.runWithClient(() async {
          await open(t, hidden);
          expect(text('₪1 עם קופון'), findsNWidgets(shown));
          expect(text('לגזור לפני'), findsNWidgets(shown)); // the banner follows the same choice
          expect(find.textContaining('הערכה: ₪7.20', findRichText: true), findsOneWidget);
          await t.pumpWidget(const SizedBox());
        }, () => MockClient(handle)));
  }
}
