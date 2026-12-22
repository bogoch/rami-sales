import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/screens/deals_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/updater.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Api extends Api {
  @override
  Future<Loaded<DealsFile>> deals(String storeId) async =>
      Loaded(DealsFile.fromJson({'store': storeId, 'generated': DateTime.now().toIso8601String(), 'deals': []}));
  @override
  Future<List<ProductCategory>> categories() async => [];
}

void main() {
  testWidgets('a list change updates the badge and leaves the home-screen widget alone', (t) => http.runWithClient(() async {
        SharedPreferences.setMockInitialValues({});
        final writes = <String>[];
        final messenger = t.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(const MethodChannel('home_widget'), (c) async {
          writes.add(c.method);
          return true;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(const MethodChannel('home_widget'), null));
        await ShoppingList.instance.load();
        final settings = Settings();
        await settings.load();
        await t.pumpWidget(MaterialApp(home: DealsScreen(settings: settings, api: _Api(), updater: Updater())));
        // the widget is Android only; switched on after start so the app-icon shortcuts (a plugin) stay out of this
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          Future<void> settle() async {
            for (var i = 0; i < 5; i++) {
              await t.pump(const Duration(milliseconds: 100));
            }
          }

          await settle();
          writes.clear();
          await ShoppingList.instance.addItem('לחם', code: '9');
          await settle();
          expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsWidgets);
          expect(writes, isEmpty);

          settings.setThresholds(pct: 55);
          await settle();
          expect(writes, contains('updateWidget'));
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 10));
      }, () => MockClient((_) async => http.Response('', 404))));
}
