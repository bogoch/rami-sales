import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
    ['3', 'שמן', '', 8.9, null, null, [], 'c3', 0],
    ['4', 'קפה', '', 30, null, null, [], 'c4', 0],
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
    },
    {
      'id': 'c3', 'desc': 'שמן בקופון', 'pct': 44, 'save': 3.9, 'buyQty': 1, 'tags': ['coupon'],
      'items': [
        {'code': '3', 'name': 'שמן', 'regular': 8.9, 'promo': 5, 'pct': 44, 'save': 3.9}
      ],
    },
    {
      'id': 'p3', 'desc': 'שמן 2 ב-15', 'pct': 16, 'save': 1.4, 'buyQty': 2, 'tags': [],
      'items': [
        {'code': '3', 'name': 'שמן', 'regular': 8.9, 'promo': 7.5, 'pct': 16, 'save': 1.4}
      ],
    },
    {
      // the regular price was 20 this month: nothing is really saved
      'id': 'c4', 'desc': 'קפה בקופון', 'pct': 33, 'save': 10, 'buyQty': 1, 'tags': ['coupon'],
      'items': [
        {'code': '4', 'name': 'קפה', 'regular': 30, 'promo': 20, 'pct': 33, 'save': 10, 'min30': 20}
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

  Future<void> open(WidgetTester t, Map<String, Object> prefs, {String code = '1', int qty = 1, double textScale = 1}) async {
    final name = (_catalog['rows']! as List).firstWhere((r) => (r as List)[0] == code)[1] as String;
    SharedPreferences.setMockInitialValues(prefs);
    final settings = Settings();
    await settings.load();
    await ShoppingList.instance.load();
    await ShoppingList.instance.addItem(name, code: code);
    await ShoppingList.instance.setQty(ShoppingList.instance.items.single.id, qty);
    await t.runAsync(() => Api().catalog(settings.storeId));
    await t.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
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
          expect(text('קופון אחד לגזור'), findsNWidgets(shown)); // the banner follows the same choice
          expect(find.descendant(of: find.byKey(const ValueKey('total')), matching: find.text('₪7.20')), findsOneWidget);
          await t.pumpWidget(const SizedBox());
        }, () => MockClient(handle)));
  }

  for (final (hidden, shown) in [
    (<String>[], 1),
    (['inflated'], 0),
  ]) {
    testWidgets('an inflated coupon deal, hidden types $hidden: shown $shown', (t) => http.runWithClient(() async {
          await open(t, {'hiddenTags': hidden}, code: '4');
          expect(text('₪20 עם קופון'), findsNWidgets(shown));
          expect(text('קופון אחד לגזור'), findsNWidgets(shown));
          await t.pumpWidget(const SizedBox());
        }, () => MockClient(handle)));
  }

  for (final (width, scale) in [(390.0, 1.3), (320.0, 1.6)]) {
    testWidgets('a deal and a coupon on one row at $width, text x$scale: nothing is cut', (t) => http.runWithClient(() async {
          t.view
            ..physicalSize = Size(width, 1600)
            ..devicePixelRatio = 1;
          addTearDown(t.view.reset);
          await open(t, {}, code: '3', textScale: scale);
          expect(text('₪5 עם קופון'), findsOneWidget);
          final row = find.byKey(ValueKey(ShoppingList.instance.items.single.id));
          final cut = t
              .renderObjectList<RenderParagraph>(find.descendant(of: row, matching: find.byType(RichText)))
              .where((p) => p.didExceedMaxLines)
              .map((p) => p.text.toPlainText());
          expect(cut, isEmpty);
          await t.pumpWidget(const SizedBox());
        }, () => MockClient(handle)));
  }
}
