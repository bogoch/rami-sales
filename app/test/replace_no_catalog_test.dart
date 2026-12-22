import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'; // ignore: depend_on_referenced_packages
import 'package:rami_sales/data.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _deals = {
  'store': '23',
  'generated': '2026-01-01T00:00:00Z',
  'deals': [
    {
      'id': 'd1', 'desc': 'עגבניות במבצע', 'pct': 50, 'save': 4, 'buyQty': 1, 'tags': [],
      'items': [
        {'code': '5', 'name': 'עגבניה', 'regular': 8, 'promo': 4, 'pct': 50, 'save': 4, 'unit': 'kg'}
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

  for (final (name, kg, amount) in [
    ('a row with a weight keeps it', 1.5, 2.5),
    ('a counted row stays a count', null, 2.0),
  ]) {
    testWidgets('no catalog, a free text turned into a product already on the list: $name',
        (t) => http.runWithClient(() async {
              SharedPreferences.setMockInitialValues({});
              final settings = Settings();
              await settings.load();
              final sl = ShoppingList.instance;
              await sl.load();
              await sl.addItem('עגבניה', code: '5');
              if (kg != null) await sl.setKg(sl.items.single.id, kg);
              await sl.addItem('עגבניות');
              await t.pumpWidget(MaterialApp(
                  home: Directionality(
                      textDirection: TextDirection.rtl,
                      child: ListScreen(settings: settings, api: Api(), file: DealsFile.fromJson(_deals)))));
              await t.pump(const Duration(milliseconds: 500));
              await t.longPress(find.text('עגבניות'));
              await t.pump();
              await t.pump(const Duration(milliseconds: 500));
              await t.tap(find.text('בחר'));
              await t.pump(const Duration(milliseconds: 500));
              expect(sl.items.single.kg, kg == null ? isNull : amount);
              expect(sl.items.single.amount, amount);
              await t.pumpWidget(const SizedBox());
            }, () => MockClient((_) async => http.Response('', 404))));
  }
}
