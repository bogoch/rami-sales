import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/screens/store_mode_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Two people on one list: what the partner does arrives through a poll in the middle of something here.

final _catalog = {
  'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'promoId'],
  'rows': [
    for (final c in ['1', '2', '3']) [c, 'מוצר $c', '', 10, null, null, [], null]
  ],
};

/// Free text, so no product images are loaded.
Map<String, dynamic> _row(String n, {bool done = false}) =>
    {'id': n, 'name': 'מוצר $n', 'code': null, 'qty': 1, 'done': done, 'by': '', 'ts': 1000, 'added': 1000};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ShoppingList sl() => ShoppingList.instance;
  late List<Map<String, dynamic>> rows; // the household document
  late int version;

  setUp(() {
    rows = [];
    version = 1;
    SharedPreferences.setMockInitialValues({'household': 'abcdefgh2345'});
  });

  Future<http.Response> handle(http.Request req) async {
    if (req.url.path.contains('/catalog/')) return http.Response.bytes(utf8.encode(jsonEncode(_catalog)), 200);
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

  void onServer(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, (t) => http.runWithClient(() => body(t), () => MockClient(handle)));

  /// The partner changes the list, and this phone's next poll brings it.
  Future<void> partner(void Function() edit) async {
    edit();
    version++;
    await sl().pull();
  }

  Map<String, dynamic> remote(String id) => rows.singleWhere((r) => r['id'] == id);
  bool done(String id) => sl().items.singleWhere((i) => i.id == id).done;
  Iterable<String> ids() => sl().items.map((i) => i.id);

  Future<void> start(WidgetTester t, List<Map<String, dynamic>> list, Widget home) async {
    rows = list;
    await sl().load();
    await sl().pull();
    await Budget.instance.load();
    await t.runAsync(() => Api().catalog(Settings().storeId)); // parsed in an isolate; the screen gets the kept copy
    await t.pumpWidget(MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: home)));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20))); // the kept copy arrives
    await t.pump();
    await t.pump();
  }

  Widget store() => StoreModeScreen(department: (_) => 'שונות', priceText: (_) => null, onDeal: (_) => false);
  Widget list() => ListScreen(settings: Settings(), api: Api(), file: null);
  void undo(WidgetTester t) => t.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();

  group('store mode', () {
    onServer('both tick the same row within the delay: it stays in the cart', (t) async {
      await start(t, [_row('1'), _row('2')], store());
      await t.tap(find.text('מוצר 1'));
      await t.pump(const Duration(milliseconds: 200));
      await partner(() => remote('1')['done'] = true);
      await t.pump(const Duration(milliseconds: 600));
      expect(done('1'), isTrue);
      expect(remote('1')['done'], isTrue);
      await t.pumpAndSettle(const Duration(seconds: 4));
    });

    onServer('leaving the screen within the delay keeps the row the partner ticked', (t) async {
      await start(t, [_row('1'), _row('2')], store());
      await t.tap(find.text('מוצר 1'));
      await t.pump(const Duration(milliseconds: 200));
      await partner(() => remote('1')['done'] = true);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      expect(done('1'), isTrue);
      expect(remote('1')['done'], isTrue);
    });

    onServer('undo of a tick the partner already undid leaves the row open', (t) async {
      await start(t, [_row('1'), _row('2')], store());
      await t.tap(find.text('מוצר 1'));
      await t.pump(const Duration(milliseconds: 600));
      await t.pump();
      expect(remote('1')['done'], isTrue);
      await partner(() => remote('1')['done'] = false);
      undo(t);
      await t.pump();
      expect(done('1'), isFalse);
      expect(remote('1')['done'], isFalse);
      await t.pumpAndSettle(const Duration(seconds: 4));
    });
  });

  group('"סיימתי"', () {
    // not pumpAndSettle: the list keeps an endless animation running
    Future<void> settle(WidgetTester t) async {
      for (var k = 0; k < 10; k++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> finish(WidgetTester t) async {
      await t.tap(find.byIcon(Icons.remove_done_rounded));
      await settle(t);
      expect(find.text('סיימתם קנייה'), findsOneWidget);
    }

    Future<void> pay(WidgetTester t) async {
      await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '50');
      await t.tap(find.text('שמור'));
      await settle(t);
    }

    onServer('what the partner ticks while the dialog is open stays on the list', (t) async {
      await start(t, [_row('1', done: true), _row('2'), _row('3')], list());
      await finish(t);
      await partner(() => remote('2')['done'] = true);
      await pay(t);
      expect(ids(), unorderedEquals(['2', '3']));
      expect(rows.map((r) => r['id']), unorderedEquals(['2', '3']));
      expect(done('2'), isTrue);
      expect(Budget.instance.trips.single.lines.map((l) => l.name), ['מוצר 1']);
      undo(t);
      await settle(t);
      expect(ids(), unorderedEquals(['1', '2', '3']));
      expect(Budget.instance.trips, isEmpty);
    });

    onServer('what the partner took back out of the cart stays on the list', (t) async {
      await start(t, [_row('1', done: true), _row('2', done: true)], list());
      await finish(t);
      await partner(() => remote('2')['done'] = false);
      await pay(t);
      expect(ids(), ['2']);
      expect(done('2'), isFalse);
    });

    onServer('both press finish: undo here does not bring back what the partner cleared', (t) async {
      await start(t, [_row('1', done: true), _row('2', done: true), _row('3')], list());
      await finish(t);
      await partner(() => rows.removeWhere((r) => r['id'] == '1' || r['id'] == '2'));
      await pay(t);
      expect(ids(), ['3']);
      expect(Budget.instance.trips, hasLength(1)); // the budget is kept per phone, so nothing is counted twice
      undo(t);
      await settle(t);
      expect(ids(), ['3']);
      expect(rows.map((r) => r['id']), ['3']);
      expect(Budget.instance.trips, isEmpty);
    });
  });
}
