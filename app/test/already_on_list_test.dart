import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/already_on_list.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/screens/deals_screen.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/ui.dart';
import 'package:rami_sales/updater.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Adding what is already open on the list: it grows, says so, and can be taken back.
Map<String, dynamic> _row(String id, {String? code, int qty = 1, double? kg, bool done = false}) => {
      'id': id, 'name': 'חלב', 'code': code, 'qty': qty, 'done': done, 'by': 'אמא', 'ts': 1000, 'added': 1000, //
      if (kg != null) 'kg': kg,
    };

/// One deal, on a product priced per kilo: loose tomatoes, or a pack of one kilo. Only the catalog tells.
class _DealApi extends Api {
  @override
  Future<Loaded<DealsFile>> deals(String storeId) async => Loaded(DealsFile.fromJson({
        'store': storeId,
        'generated': DateTime.now().subtract(const Duration(hours: 1)).toIso8601String(),
        'deals': [
          {
            'id': 'd', 'desc': 'חלב', 'pct': 50, 'save': 5, //
            'items': [
              {'code': '1', 'name': 'חלב', 'regular': 10, 'promo': 5, 'pct': 50, 'save': 5, 'unit': 'kg', 'regPU': 10}
            ],
          }
        ],
      }));
  @override
  Future<List<ProductCategory>> categories() async => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ShoppingList sl() => ShoppingList.instance;
  late List<Map<String, dynamic>> rows; // the household document
  late int version;

  Future<http.Response> handle(http.Request req) async {
    if (!req.url.path.contains('/households/')) return http.Response('', 404);
    if (req.method == 'GET') {
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'fields': {
              'data': {'stringValue': jsonEncode(rows)}
            },
            'updateTime': 'v$version',
          })),
          200);
    }
    if (req.url.queryParameters['currentDocument.updateTime'] != 'v$version') return http.Response('{}', 400);
    rows = (jsonDecode((jsonDecode(req.body) as Map)['fields']['data']['stringValue'] as String) as List)
        .cast<Map<String, dynamic>>();
    version++;
    return http.Response(jsonEncode({'updateTime': 'v$version'}), 200);
  }

  Future<void> start(List<Map<String, dynamic>> list, {bool shared = false}) async {
    rows = list;
    version = 1;
    SharedPreferences.setMockInitialValues(
        shared ? {'household': 'abcdefgh2345'} : {'shoppingList': jsonEncode(list)});
    await sl().load();
    if (shared) await sl().pull();
  }

  Future<void> partner(void Function() edit) async {
    await sl().pull();
    edit();
    version++;
    await sl().pull();
  }

  List<(String, num, bool)> now() => [for (final i in sl().items) (i.id, i.kg ?? i.qty, i.done)];
  void onServer(String name, Future<void> Function() body) =>
      test(name, () => http.runWithClient(body, () => MockClient(handle)));

  group('undo', () {
    test('a new row is not "already on the list"; an open one is, with its amount before', () async {
      await start([_row('a', code: '1', qty: 3), _row('b', code: '2', done: true)]);
      expect(await sl().addItem('לחם'), isNull);
      expect(await sl().addItem('חלב', code: '2'), isNull); // in the cart: this is another one
      final g = (await sl().addItem('חלב', code: '1', qty: 2))!;
      expect((g.qtyWas, g.qty), (3, 5));
      await sl().undoAdd(g);
      expect(sl().items.first.qty, 3);
      expect(sl().items, hasLength(4));
    });

    test('a weighed row grows by weight', () async {
      await start([_row('a', code: '1', kg: 0.5)]);
      final g = (await sl().addItem('חלב', code: '1'))!;
      expect(now(), [('a', 1.5, false)]);
      await sl().undoAdd(g);
      expect(now(), [('a', 0.5, false)]);
    });

    // [was] on the list, one more added here, then the partner sets [set]
    for (final (was, set, left) in [(1, 4, 3), (1, 2, 1), (1, 1, 1), (3, 2, 2), (3, 4, 3)]) {
      onServer('only what was added here goes: $was, the partner sets $set, undo leaves $left', () async {
        await start([_row('a', code: '1', qty: was)], shared: true);
        final g = (await sl().addItem('חלב', code: '1'))!;
        await partner(() => rows.single['qty'] = set);
        await sl().undoAdd(g);
        await sl().pull();
        expect(now(), [('a', left, false)]);
        expect(rows.single['qty'], left);
      });
    }

    for (final (was, set, left) in [(0.5, 3.0, 2.0), (0.5, 1.0, 0.5), (0.5, 0.25, 0.25), (null, 2.5, 1.5)]) {
      onServer('the same by weight: $was, the partner sets $set, undo leaves $left', () async {
        await start([_row('a', code: '1', kg: was)], shared: true);
        final g = (await sl().addItem('חלב', code: '1'))!;
        await partner(() => rows.single['kg'] = set);
        await sl().undoAdd(g);
        await sl().pull();
        expect(now(), [('a', left, false)]);
        expect(rows.single['kg'], left);
      });
    }

    onServer('both added the same product: only this part goes from the row they became', () async {
      await start([], shared: true);
      await sl().addItem('חלב', code: '1');
      final g = (await sl().addItem('חלב', code: '1'))!;
      await sl().pull();
      // the partner's own row took its place, with more on it
      await partner(() => rows = [_row('p', code: '1', qty: 5)]);
      await sl().undoAdd(g);
      await sl().pull();
      expect(now(), [('p', 4, false)]);
    });

    onServer('the partner bought it meanwhile: the purchase stays', () async {
      await start([_row('a', code: '1')], shared: true);
      final g = (await sl().addItem('חלב', code: '1'))!;
      await partner(() => rows.single['done'] = true);
      await sl().undoAdd(g);
      await sl().pull();
      expect(now(), [('a', 2, true)]);
    });

    onServer('bought before the partner saw the new amount: only what was added here goes', () async {
      for (final (asked, left) in [(1, 0), (3, 2)]) {
        await start([_row('a', code: '1')], shared: true);
        rows.single['done'] = true; // not here yet
        version++;
        if (asked > 1) sl().items.single.qty = asked; // asked for by hand, not sent yet
        final g = (await sl().addItem('חלב', code: '1'))!;
        await sl().pull();
        expect(sl().items.where((i) => !i.done).single.qty, asked);
        await sl().undoAdd(g);
        await sl().pull();
        expect(sl().items.where((i) => i.done).single.qty, 1);
        expect([for (final i in sl().items) if (!i.done) i.qty], [if (left > 0) left]);
      }
    });

    onServer('the partner swapped or deleted it: nothing comes back', () async {
      await start([_row('a', code: '1')], shared: true);
      var g = (await sl().addItem('חלב', code: '1'))!;
      await partner(() => rows.single
        ..['code'] = '9'
        ..['qty'] = 5);
      await sl().undoAdd(g);
      expect(now(), [('a', 5, false)]);
      g = (await sl().addItem('חלב', code: '9'))!;
      await partner(() => rows.clear());
      await sl().undoAdd(g);
      expect(now(), isEmpty);
    });
  });

  group('on the screen', () {
    Future<void> show(WidgetTester t) async {
      await t.pumpWidget(MaterialApp(
        home: Directionality(
            textDirection: TextDirection.rtl, child: ListScreen(settings: Settings(), api: Api(), file: null)),
      ));
      await t.pump();
    }

    Future<void> write(WidgetTester t, String text) async {
      await t.enterText(find.byType(TextField), text);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    }

    void onList(String name, Future<void> Function(WidgetTester t) body) =>
        testWidgets(name, (t) => http.runWithClient(() => body(t), () => MockClient(handle)));

    onList('says it was there and how much there is now, and undo takes back one add', (t) async {
      await start([_row('a')]);
      await show(t);
      await write(t, 'לחם');
      expect(find.byType(SnackBar), findsNothing);
      await write(t, 'חלב');
      expect(find.text('כבר ברשימה, עכשיו \u2066×2\u2069'), findsOneWidget);
      await write(t, 'חלב'); // on purpose: still just an add
      await t.pump(const Duration(seconds: 1));
      expect(find.text('כבר ברשימה, עכשיו \u2066×3\u2069'), findsOneWidget);
      await t.tap(find.text('בטל'));
      await t.pump(const Duration(seconds: 1));
      expect(sl().items.first.qty, 2);
    });
  });

  for (final (weighed, text) in [(true, '2 ק״ג'), (false, '\u2066×2\u2069')]) {
    testWidgets('from the deals: ${weighed ? 'sold by weight' : 'a pack of one kilo'}', (t) => http.runWithClient(() async {
          forgetPrices();
          addTearDown(forgetPrices);
          const paths = MethodChannel('plugins.flutter.io/path_provider'); // pictures are kept in files
          t.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, (_) => Completer<Object?>().future);
          addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, null));
          const icon = MethodChannel('plugins.flutter.io/quick_actions'); // the app icon's shortcuts
          t.binding.defaultBinaryMessenger.setMockMethodCallHandler(icon, (_) async => null);
          addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(icon, null));
          await start([_row('a', code: '1')]);
          final settings = Settings();
          await settings.load();
          t.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, null);
          await t.runAsync(() => Api().catalog(settings.storeId));
          t.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, (_) => Completer<Object?>().future);
          await t.pumpWidget(MaterialApp(home: DealsScreen(settings: settings, api: _DealApi(), updater: Updater())));
          await t.pump();
          await t.tap(find.text('מבצעים').last); // the app opens on the list
          for (var k = 0; k < 8; k++) {
            await t.pump(const Duration(milliseconds: 100));
          }
          t.widget<SwipeActions>(find.byType(SwipeActions).first).onEnd();
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await t.pump();
          await t.pump(const Duration(milliseconds: 500));
          expect(find.text('כבר ברשימה, עכשיו $text'), findsOneWidget);
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 10));
        }, () => MockClient((r) async => r.url.path.contains('/catalog/')
            ? http.Response.bytes(
                utf8.encode(jsonEncode({
                  'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'promoId', 'w'],
                  'rows': [
                    ['1', 'חלב', '', 10, 'kg', 10, [], null, weighed ? 1 : null]
                  ]
                })),
                200)
            : http.Response('', 404))));
  }

  testWidgets('weight is said as weight', (t) async {
    final key = GlobalKey<ScaffoldMessengerState>();
    await t.pumpWidget(MaterialApp(scaffoldMessengerKey: key, home: const Scaffold()));
    const g = (id: 'a', name: 'עגבניות', code: '1', qtyWas: 1, kgWas: null, qty: 2, kg: null);
    expect(sayAlreadyOnList(key.currentState!, null), isFalse);
    expect(sayAlreadyOnList(key.currentState!, g, weighted: true), isTrue);
    await t.pump();
    expect(find.text('כבר ברשימה, עכשיו 2 ק״ג'), findsOneWidget);
  });
}
