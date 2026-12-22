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
  'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'promoId'],
  'rows': [
    ['1', 'חלב', '', 7.2, null, null, [], 'c1'],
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

  for (final (name, hidden, shown) in [
    ('a coupon price is on the row, and the total ignores it', <String, Object>{}, 1),
    ('coupons hidden: nothing on the row', {'hiddenTags': ['coupon']}, 0),
    ('this deal hidden: nothing on the row', {'hiddenDeals': ['c1']}, 0),
  ]) {
    testWidgets(name, (t) => http.runWithClient(() async {
          SharedPreferences.setMockInitialValues(hidden);
          final settings = Settings();
          await settings.load();
          await ShoppingList.instance.load();
          await ShoppingList.instance.addItem('חלב', code: '1');
          await t.runAsync(() => Api().catalog(settings.storeId));
          await t.pumpWidget(MaterialApp(
              home: Directionality(
                  textDirection: TextDirection.rtl, child: ListScreen(settings: settings, api: Api(), file: DealsFile.fromJson(_deals)))));
          for (var k = 0; k < 5; k++) {
            await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
            await t.pump(const Duration(milliseconds: 100));
          }
          expect(find.textContaining('₪1 עם קופון', findRichText: true), findsNWidgets(shown));
          expect(find.textContaining('הערכה: ₪7.20', findRichText: true), findsOneWidget);
          await t.pumpWidget(const SizedBox());
        }, () => MockClient(handle)));
  }
}
