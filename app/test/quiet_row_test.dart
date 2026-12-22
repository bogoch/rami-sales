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

/// A row shows its price and one more thing; the rest opens on a tap, and only the circle ticks.
Map<String, dynamic> _deal(String id, String code, String name, double regular, double promo,
        {double buy = 1, List<String> tags = const [], int? limit, double? minBasket}) =>
    {
      'id': id, 'desc': name, 'pct': 40, 'save': regular - promo, 'buyQty': buy, 'tags': tags,
      if (limit != null) 'limit': limit,
      if (minBasket != null) 'minBasket': minBasket,
      'items': [
        {'code': code, 'name': name, 'regular': regular, 'promo': promo, 'pct': 40, 'save': regular - promo}
      ],
    };

const _rows = [
  ['1', 'חלב', '', 7.0, null, null, <String>[], null, 0],
  ['2', 'במבה', '', 10.0, null, null, <String>[], 'multi', 0],
  ['3', 'קפה', '', 20.0, null, null, <String>[], 'club', 0],
  ['4', 'שמן', '', 10.0, null, null, <String>[], 'limit', 0],
  ['5', 'אורז', '', 10.0, null, null, <String>[], 'basket', 0],
  ['6', 'עגבניות', '', 8.0, 'kg', null, <String>[], null, 1],
];

class _NoPhotos extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(String url, {String? key, Map<String, String>? headers, bool withProgress = false}) =>
      const Stream.empty();
}

void main() {
  CachedNetworkImageProvider.defaultCacheManager = _NoPhotos();
  final sl = ShoppingList.instance;

  Future<void> settle(WidgetTester t) async {
    for (var k = 0; k < 8; k++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  void screen(String name, List<(String, int)> items, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, (t) => http.runWithClient(() async {
            t.view
              ..physicalSize = const Size(390, 1600)
              ..devicePixelRatio = 1;
            addTearDown(t.view.reset);
            SharedPreferences.setMockInitialValues({});
            final settings = Settings();
            await settings.load();
            await sl.load();
            for (final (code, qty) in items) {
              await sl.addItem(_rows.firstWhere((r) => r[0] == code)[1]! as String, code: code, qty: qty);
            }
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
                            _deal('multi', '2', 'במבה', 10, 5, buy: 3),
                            _deal('club', '3', 'קפה', 20, 12, tags: ['club']),
                            _deal('limit', '4', 'שמן', 10, 6, limit: 2),
                            _deal('basket', '5', 'אורז', 10, 6, tags: ['minBasket'], minBasket: 100),
                          ]
                        })))));
            await settle(t);
            await body(t);
            await t.pumpWidget(const SizedBox());
          }, () => MockClient((req) async => req.url.path.contains('/catalog/')
              ? http.Response.bytes(
                  utf8.encode(jsonEncode({
                    'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'promoId', 'w'],
                    'rows': _rows,
                  })),
                  200)
              : http.Response('', 404))));

  Finder line(String s) => find.text(s, findRichText: true);

  screen('the circle ticks; the rest of the row opens the item and does not tick', [('1', 2), ('2', 1)], (t) async {
    await t.tap(find.text('חלב'));
    await settle(t);
    expect(sl.items.first.done, isFalse);
    expect(find.byTooltip('עוד אחד'), findsOneWidget);
    await t.tap(find.byTooltip('עוד אחד'));
    await settle(t);
    expect(sl.items.first.qty, 3);
    await t.tapAt(const Offset(195, 20)); // outside: the sheet closes
    await settle(t);
    expect(find.text('×3'), findsOneWidget);
    await t.tap(find.byKey(ValueKey('tick-${sl.items.first.id}')));
    await settle(t);
    expect(sl.items.first.done, isTrue);
  });

  screen('deleting from the sheet closes it and can be undone', [('1', 1), ('2', 1)], (t) async {
    await t.tap(find.text('חלב'));
    await settle(t);
    await t.tap(find.text('מחיקה'));
    await settle(t);
    expect(sl.items.single.name, 'במבה');
    expect(find.text('מחיקה'), findsNothing);
    await t.tap(find.text('בטל'));
    await settle(t);
    expect(sl.items.length, 2);
  });

  screen('an unfinished deal is offered on the row and completed in the sheet', [('2', 1)], (t) async {
    expect(line('₪10 · עוד 2 ומקבלים 3\u00A0ב־₪15'), findsOneWidget);
    await t.tap(find.text('במבה'));
    await settle(t);
    await t.tap(find.text('להוסיף 2 ולקבל 3\u00A0ב־₪15'));
    await settle(t);
    expect(sl.items.single.qty, 3);
    expect(find.textContaining('להוסיף'), findsNothing);
  });

  screen('what a price depends on is always written', [('3', 1), ('4', 5), ('5', 1)], (t) async {
    expect(line('₪12 לחברי מועדון · במבצע'), findsOneWidget);
    expect(find.textContaining('המבצע עד 2 יח׳, השאר במחיר מלא', findRichText: true), findsOneWidget);
    expect(line('₪6 בקנייה מעל ₪100 · במבצע'), findsOneWidget);
  });

  screen('a note stays on the row; weight is always shown, one unit is not', [('1', 1), ('6', 1)], (t) async {
    await sl.setNote(sl.items.first.id, 'רק 3%');
    await settle(t);
    expect(find.text('רק 3%'), findsOneWidget);
    expect(find.text('×1'), findsNothing);
    expect(find.text('1 ק״ג'), findsOneWidget);
  });

  screen('the partner takes the item while its sheet is open: the controls go, nothing breaks', [('1', 1), ('2', 1)],
      (t) async {
    await t.tap(find.text('חלב'));
    await settle(t);
    await sl.remove(sl.items.first.id);
    await settle(t);
    expect(find.text('מחיקה'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
