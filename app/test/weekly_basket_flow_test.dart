import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'; // ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/weekly_deck.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _rows = [
  ['1', 'חלב', '', 7.0, null, null, <String>[], null, 0],
  ['2', 'ביצים', '', 14.0, null, null, <String>[], null, 0],
  ['3', 'קפה', '', 20.0, null, null, <String>[], 'club', 0],
  ['4', 'לחם', '', 9.0, null, null, <String>[], null, 0],
];

class _NoPhotos extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(String url, {String? key, Map<String, String>? headers, bool withProgress = false}) =>
      const Stream.empty();
}

/// The whole way on the real list screen: an empty list, the offer, two taken, added, on the list, undone.
void main() {
  CachedNetworkImageProvider.defaultCacheManager = _NoPhotos();

  Future<void> settle(WidgetTester t) async {
    for (var k = 0; k < 10; k++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  testWidgets('empty list → the offer → take two → add → rows → undo', (t) => http.runWithClient(() async {
        t.view
          ..physicalSize = const Size(390, 844)
          ..devicePixelRatio = 1;
        addTearDown(t.view.reset);
        SharedPreferences.setMockInitialValues({});
        final sl = ShoppingList.instance, settings = Settings();
        await settings.load();
        await sl.load();
        await Budget.instance.load();
        WeeklyDecks.instance.forget();
        // the longest past its usual gap comes first: milk, eggs, coffee, bread
        sl.bought = {
          for (final (k, r) in _rows.indexed)
            '${r[0]}': Staple('${r[1]}', '${r[0]}', 5,
                DateTime.now().subtract(Duration(days: 14 - k)).millisecondsSinceEpoch, 7),
        };
        await t.runAsync(() => Api().catalog(settings.storeId));
        await t.pumpWidget(MaterialApp(
            home: Directionality(
                textDirection: TextDirection.rtl,
                child: ListScreen(
                    settings: settings,
                    api: Api(),
                    file: DealsFile.fromJson({
                      'store': '23',
                      'generated': '2026-01-01T00:00:00Z',
                      'deals': [
                        {
                          'id': 'club', 'desc': 'קפה', 'pct': 40, 'save': 8, 'buyQty': 1, 'tags': ['club'],
                          'items': [
                            {'code': '3', 'name': 'קפה', 'regular': 20, 'promo': 12, 'pct': 40, 'save': 8}
                          ],
                        },
                      ]
                    })))));
        await settle(t);
        final take = find.widgetWithText(FilledButton, 'לוקחים');

        expect(find.byType(FilledButton), findsOneWidget); // one main action on the empty list
        await t.tap(find.text('מתחילים'));
        await settle(t);
        await t.tap(take); // milk
        await settle(t);
        await t.tap(find.widgetWithText(FilledButton, 'לא עכשיו')); // eggs
        await settle(t);
        expect(find.text('לחברי מועדון · במבצע', findRichText: true), findsOneWidget);
        await t.tap(take); // coffee
        await settle(t);
        await t.tap(find.text('סיום'));
        await settle(t);
        expect(sl.items, isEmpty);
        expect(find.text('₪12 · לחברי מועדון · במבצע', findRichText: true), findsOneWidget);
        await t.tap(find.text('הוסיפו לרשימה'));
        await settle(t);

        expect(find.text('2 מוצרים נוספו לרשימה'), findsOneWidget);
        expect([for (final i in sl.items) find.byKey(ValueKey('tick-${i.id}')).evaluate().length], [1, 1]);
        expect(find.text('קפה'), findsWidgets);
        await t.tap(find.text('בטל'));
        await settle(t);
        expect(sl.items, isEmpty);
        expect(find.text('ממשיכים'), findsOneWidget); // the deck is back where they stopped
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 5));
      }, () => MockClient((req) async => req.url.path.contains('/catalog/')
          ? http.Response.bytes(
              utf8.encode(jsonEncode({
                'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'promoId', 'w'],
                'rows': _rows,
              })),
              200)
          : http.Response('', 404))));
}
