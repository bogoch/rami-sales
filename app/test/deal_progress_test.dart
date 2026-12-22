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
import 'package:rami_sales/screens/deal_progress.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The slots of a "6 ב־₪20" deal: they follow the basket, any flavour counts, and nothing is claimed past the limit.
const _catalog = {
  'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'promoId', 'w'],
  'rows': [
    ['1', 'במבה', '', 4.5, null, null, <String>[], 'd', 0],
    ['2', 'ביסלי', '', 4.5, null, null, <String>[], 'd', 0],
  ],
};
final _deals = {
  'store': '23',
  'generated': '2026-01-01T00:00:00Z',
  'deals': [
    {
      'id': 'd', 'desc': '6 ב-20', 'pct': 26, 'save': 7, 'buyQty': 6, 'limit': 12, 'tags': <String>[],
      'items': [
        for (final c in ['1', '2']) {'code': c, 'name': c, 'regular': 4.5, 'promo': 20 / 6, 'pct': 26, 'save': 7}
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
  CachedNetworkImageProvider.defaultCacheManager = _NoPhotos();

  Future<http.Response> handle(http.Request req) async => req.url.path.contains('/catalog/')
      ? http.Response.bytes(utf8.encode(jsonEncode(_catalog)), 200)
      : http.Response('', 404);

  Future<void> settle(WidgetTester t) async {
    for (var k = 0; k < 8; k++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  void listTest(String name, List<(String, int)> rows, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (t) => http.runWithClient(() async {
          SharedPreferences.setMockInitialValues({});
          final settings = Settings();
          await settings.load();
          await ShoppingList.instance.load();
          for (final (code, qty) in rows) {
            await ShoppingList.instance.addItem(code == '1' ? 'במבה' : 'ביסלי', code: code, qty: qty);
          }
          await t.runAsync(() => Api().catalog(settings.storeId));
          await t.pumpWidget(MaterialApp(
              home: Directionality(
                  textDirection: TextDirection.rtl,
                  child: ListScreen(settings: settings, api: Api(), file: DealsFile.fromJson(_deals)))));
          await settle(t);
          await body(t);
          await t.pumpWidget(const SizedBox());
        }, () => MockClient(handle)));
  }

  Finder has(String s) => find.textContaining(s, findRichText: true);

  listTest('one of six: slots, a label that says so, and one tap completes it', [('1', 1)], (t) async {
    final semantics = t.ensureSemantics();
    final bar = t.widget<DealProgress>(find.byType(DealProgress));
    expect((bar.filled, bar.total), (1, 6));
    final cta = find.bySemanticsLabel(RegExp('הוסיפו 5 וקבלו .*יש 1 מתוך 6'));
    expect(cta, findsOneWidget);
    expect(t.getSize(cta).height, greaterThanOrEqualTo(48));
    semantics.dispose();
    await t.tap(has('הוסיפו 5'));
    await settle(t);
    expect(ShoppingList.instance.items.single.qty, 6);
    expect(has('קיבלתם 6'), findsOneWidget);
    expect(has('הוסיפו'), findsNothing);
  });

  listTest('+ fills a slot, and another flavour counts', [('1', 2), ('2', 3)], (t) async {
    expect(has('הוסיפו 1'), findsNWidgets(2));
    await t.tap(find.byTooltip('עוד אחד').first);
    await settle(t);
    expect(has('קיבלתם 6'), findsNWidgets(2));
  });

  listTest('already complete when the list opens: nothing extra on the row', [('1', 6)], (t) async {
    expect(has('קיבלתם'), findsNothing);
    expect(has('הוסיפו'), findsNothing);
  });

  listTest('past the limit nothing is claimed', [('1', 13)], (t) async {
    expect(find.byType(DealProgress), findsNothing);
    expect(has('המבצע עד 12'), findsOneWidget);
  });
}
