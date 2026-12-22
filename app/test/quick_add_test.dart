import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/aisle_order.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/list_match.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/screens/store_mode_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Adding one product after another by typing: in store mode, and on the list.
final milk = Product('7290000000017', 'חלב תנובה 3%', '', 7, 'l', 7, const ['dairy'], null);
final gum = Product('7290000000024', 'מסטיק מנטה', '', 5, null, null, const ['sweets'], null);
final catalog = Catalog([milk, gum]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ShoppingList sl() => ShoppingList.instance;
  List<(String, int, bool)> rows() => [for (final i in sl().items) (i.name, i.qty, i.done)];

  setUp(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'), (_) => Completer<Object?>().future));

  Future<void> list(List<ListItem> items) async {
    SharedPreferences.setMockInitialValues({
      'shoppingList': jsonEncode([for (final r in items) r.toJson()])
    });
    await AisleOrder.instance.load();
    await sl().load();
  }

  Future<void> settle(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
  }

  bool keyboard(WidgetTester t) => t.testTextInput.isVisible;

  group('store mode', () {
    Future<void> open(WidgetTester t) async {
      await t.pumpWidget(MaterialApp(
        home: StoreModeScreen(
          department: (i) => i.name == gum.name ? 'חטיפים ומתוקים' : 'מוצרי חלב וביצים',
          priceText: (_) => null,
          onDeal: (_) => false,
          cost: (i) => i.code == gum.code ? 5 : 7,
          lookup: catalog.scanned,
          search: catalog.search,
          productPrice: (p) => '₪${p.price.round()}',
          meaning: (p, open) => rowMeaning(p, open, catalog),
        ),
      ));
      await t.pump();
      await t.tap(find.text('הוספה'));
      await settle(t);
    }

    Future<void> pick(WidgetTester t, String words, String product) async {
      await t.enterText(find.byType(TextField), words);
      await t.pump();
      await t.tap(find.widgetWithText(ListTile, product));
      await settle(t);
    }

    testWidgets('one tap puts it in the cart, and the field waits for the next', (t) async {
      await list([ListItem(id: 'b', name: 'לחם')]);
      await open(t);
      await pick(t, 'מסטיק', gum.name);
      expect(rows(), [('לחם', 1, false), (gum.name, 1, true)]);
      expect(find.text('בעגלה: ₪5'), findsOneWidget);
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      expect(keyboard(t), isTrue);
      await t.enterText(find.byType(TextField), 'סוללות');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await settle(t);
      expect(rows().last, ('סוללות', 1, true));
      expect(keyboard(t), isTrue);
      expect(find.text('בטל'), findsNWidgets(2)); // both can still be taken back
      await t.tap(find.text('בטל').first);
      await settle(t);
      expect(rows(), [('לחם', 1, false), (gum.name, 1, true)]);
      await t.testTextInput.receiveAction(TextInputAction.done); // nothing written
      await settle(t);
      expect(keyboard(t), isFalse);
    });

    testWidgets('"רק לרשימה" leaves it open in its place, and can be undone', (t) async {
      await list([ListItem(id: 'b', name: 'לחם')]);
      await open(t);
      await pick(t, 'מסטיק', gum.name);
      await t.tap(find.text('רק לרשימה'));
      await settle(t);
      expect(rows(), [('לחם', 1, false), (gum.name, 1, false)]);
      expect(find.text('חטיפים ומתוקים'), findsWidgets);
      await t.tap(find.text('בטל'));
      await settle(t);
      expect(rows(), [('לחם', 1, false)]);
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('what is on the list is ticked, not doubled; then one more on purpose', (t) async {
      await list([ListItem(id: 'g', name: gum.name, code: gum.code, qty: 2)]);
      await open(t);
      await pick(t, 'מסטיק', gum.name);
      expect(rows(), [(gum.name, 2, true)]);
      await pick(t, 'מסטיק', gum.name);
      expect(rows(), [(gum.name, 2, true)]);
      await t.tap(find.text('עוד אחד'));
      await settle(t);
      expect(rows(), [(gum.name, 2, true), (gum.name, 1, true)]);
    });

    testWidgets('a written row that means it is asked about', (t) async {
      await list([ListItem(id: 'm', name: 'חלב')]);
      await open(t);
      await pick(t, 'תנובה', milk.name);
      expect(rows(), [('חלב', 1, false)]);
      await t.tap(find.text('כן, לסמן'));
      await settle(t);
      expect(rows(), [(milk.name, 1, true)]);
    });

    for (final (width, scale) in [(320.0, 2.0), (320.0, 1.0), (390.0, 1.0)]) {
      testWidgets('the three buttons fit at $width ×$scale', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, 640);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearAllTestValues);
        await list([ListItem(id: 'a', name: 'לחם'), ListItem(id: 'b', name: 'מים', done: true)]);
        await t.pumpWidget(MaterialApp(
            home: StoreModeScreen(
                department: (_) => 'שונות', priceText: (_) => null, onDeal: (_) => false, onFinish: () {})));
        await t.pump();
        for (final s in ['סריקה', 'הוספה', 'סיימתי']) {
          expect(t.getSize(find.ancestor(of: find.text(s), matching: find.bySubtype<FilledButton>())).height,
              greaterThanOrEqualTo(56));
        }
        expect(t.takeException(), isNull);
      });
    }
  });

  testWidgets('list: Enter adds and the keyboard stays for the next; Enter on nothing closes it',
      (t) => http.runWithClient(() async {
            await list([]);
            await t.pumpWidget(MaterialApp(home: ListScreen(settings: Settings(), api: Api(), file: null)));
            await t.pump();
            for (final s in ['לחם', 'סוללות']) {
              await t.tap(find.byType(TextField));
              await t.enterText(find.byType(TextField), s);
              await t.testTextInput.receiveAction(TextInputAction.done);
              await settle(t);
              expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
              expect(keyboard(t), isTrue);
            }
            expect(rows(), [('לחם', 1, false), ('סוללות', 1, false)]);
            await t.testTextInput.receiveAction(TextInputAction.done);
            await settle(t);
            expect(keyboard(t), isFalse);
          }, () => MockClient((_) async => http.Response('', 404))));
}
