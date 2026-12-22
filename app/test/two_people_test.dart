import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/aisle_order.dart';
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/not_on_shelf.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/screens/receipt_screen.dart';
import 'package:rami_sales/screens/store_mode_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/sync_strip.dart';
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
  var offline = false;
  String? broken; // the document holds this instead of a list

  setUp(() {
    rows = [];
    version = 1;
    offline = false;
    broken = null;
    AisleOrder.instance // no walk learned from the test before
      ..trips = []
      ..itemTrips = []
      ..lastAt = null;
    SharedPreferences.setMockInitialValues({'household': 'abcdefgh2345'});
  });

  Future<http.Response> handle(http.Request req) async {
    if (req.url.path.contains('/catalog/')) return http.Response.bytes(utf8.encode(jsonEncode(_catalog)), 200);
    if (!req.url.path.contains('/households/')) return http.Response('', 404);
    if (offline) throw http.ClientException('no reception');
    if (req.method == 'GET') {
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'fields': {
              'data': {'stringValue': broken ?? jsonEncode(rows)}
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
  void undoOnList(WidgetTester t) => t.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();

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

    onServer('the partner found a shelf empty: the message says so', (t) async {
      await start(t, [_row('1'), _row('2')], store());
      await partner(() => remote('1')['note'] = markNotOnShelf('', DateTime.now()));
      await t.pump();
      expect(find.text('לא היה על המדף: מוצר 1'), findsOneWidget);
      await t.pumpAndSettle(const Duration(seconds: 5));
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

    for (final leave in [false, true]) {
      onServer('a row added here becomes the partner\'s row within the delay: it is ticked${leave ? ', also when leaving' : ''}',
          (t) async {
        await start(t, [_row('1')], store());
        offline = true;
        await sl().addItem('מוצר 9', code: '9');
        await t.pump();
        await t.tap(find.text('מוצר 9'));
        await t.pump(const Duration(milliseconds: 200));
        offline = false;
        await partner(() => rows.add(_row('p')..addAll({'name': 'מוצר 9', 'code': '9'})));
        expect(ids(), unorderedEquals(['1', 'p']));
        if (leave) await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(milliseconds: 600));
        expect(done('p'), isTrue);
        expect(done('1'), isFalse);
        expect(remote('p')['done'], isTrue);
        if (leave) return;
        undoOnList(t);
        await t.pump();
        expect(done('p'), isFalse);
        await t.pumpAndSettle(const Duration(seconds: 4));
      });
    }

    onServer('undo of a tick the partner already undid leaves the row open', (t) async {
      await start(t, [_row('1'), _row('2')], store());
      await t.tap(find.text('מוצר 1'));
      await t.pump(const Duration(milliseconds: 600));
      await t.pump();
      expect(remote('1')['done'], isTrue);
      await partner(() => remote('1')['done'] = false);
      undoOnList(t);
      await t.pump();
      expect(done('1'), isFalse);
      expect(remote('1')['done'], isFalse);
      await t.pumpAndSettle(const Duration(seconds: 4));
    });
  });

  group('store mode tells what the partner did', () {
    Map<String, dynamic> by(String n) => _row(n)..['by'] = 'אמא';
    Finder snack(String text) => find.descendant(of: find.byType(SnackBar), matching: find.text(text));
    bool outlined(WidgetTester t, String name) {
      final box = t.widget<AnimatedContainer>(
          find.ancestor(of: find.text(name), matching: find.byType(AnimatedContainer)).first);
      return ((box.foregroundDecoration! as BoxDecoration).border! as Border).top.color != Colors.transparent;
    }

    Future<void> quiet(WidgetTester t) => t.pumpAndSettle(const Duration(seconds: 4));

    onServer('an added row is named and outlined for a moment', (t) async {
      await start(t, [_row('1')], store());
      expect(find.byType(SnackBar), findsNothing); // opening the list is not news
      await partner(() => rows.add(by('2')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(snack('נוסף לרשימה: מוצר 2 · אמא'), findsOneWidget);
      expect(outlined(t, 'מוצר 2'), isTrue);
      expect(outlined(t, 'מוצר 1'), isFalse);
      await t.pump(const Duration(seconds: 4));
      expect(outlined(t, 'מוצר 2'), isFalse);
      await quiet(t);
      await sl().pull(); // nothing new: nothing said
      await t.pump();
      expect(find.byType(SnackBar), findsNothing);
    });

    onServer('my own changes are never announced', (t) async {
      await start(t, [_row('1'), _row('2')], store());
      await sl().addItem('מוצר 3');
      await sl().setQty('2', 4);
      await sl().pull();
      await t.pump();
      expect(find.byType(SnackBar), findsNothing);
      expect(outlined(t, 'מוצר 3'), isFalse);
    });

    onServer('my undo stays on screen; the partner\'s news waits for it and is told once', (t) async {
      await start(t, [_row('1'), _row('2'), _row('3')], store());
      await t.tap(find.text('מוצר 1'));
      await t.pump(const Duration(milliseconds: 600));
      await partner(() => remote('2')['done'] = true);
      await partner(() => remote('3')['done'] = true);
      await t.pump(const Duration(milliseconds: 300));
      expect(snack('מוצר 1 בעגלה'), findsOneWidget);
      expect(find.byType(SnackBarAction), findsOneWidget);
      await t.pump(const Duration(seconds: 3));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(SnackBar), findsOneWidget);
      expect(snack('2 פריטים סומנו בטלפון אחר'), findsOneWidget);
      await quiet(t);
      expect(find.byType(SnackBar), findsNothing);
    });

    onServer('news waits for an undo the list screen is still showing', (t) async {
      await start(t, [_row('1'), _row('2')], store());
      final m = ScaffoldMessenger.of(t.element(find.byType(StoreModeScreen)));
      m.showSnackBar(SnackBar(
          persist: false,
          duration: const Duration(seconds: 4),
          content: const Text('נמחק'),
          action: SnackBarAction(label: 'בטל', onPressed: () {})));
      await t.pump(const Duration(milliseconds: 500));
      await partner(() => rows.add(by('3')));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
      expect(snack('נמחק'), findsOneWidget);
      for (var k = 0; k < 9; k++) {
        await t.pump(const Duration(milliseconds: 500));
      }
      expect(snack('נוסף לרשימה: מוצר 3 · אמא'), findsOneWidget);
      await quiet(t);
    });

    onServer('waiting news never delays the undo of my own tick', (t) async {
      await start(t, [_row('1'), _row('2')], store());
      await partner(() => rows.add(by('3')));
      await partner(() => rows.add(by('4')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.text('מוצר 1'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
      expect(snack('מוצר 1 בעגלה'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      await quiet(t);
      expect(find.byType(SnackBar), findsNothing);
    });

    onServer('opened without reception: the first list that arrives is not news, what comes after it is', (t) async {
      offline = true;
      await start(t, [_row('1')], store());
      offline = false;
      await partner(() => rows.add(by('2')));
      await t.pump();
      expect(find.text('מוצר 2'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await partner(() => rows.add(by('3')));
      await t.pump();
      expect(snack('נוסף לרשימה: מוצר 3 · אמא'), findsOneWidget);
      await quiet(t);
    });

    onServer('both ticked the same row: no second message about it', (t) async {
      await start(t, [_row('1'), _row('2')], store());
      await t.tap(find.text('מוצר 1'));
      await t.pump(const Duration(milliseconds: 200));
      await partner(() => remote('1')['done'] = true);
      for (var k = 0; k < 12; k++) {
        await t.pump(const Duration(milliseconds: 500));
        expect(find.textContaining('טלפון אחר'), findsNothing);
      }
    });

    onServer('the partner finishing the trip is one sentence', (t) async {
      await start(t, [for (var k = 1; k < 9; k++) _row('$k', done: k > 2)], store());
      await partner(() => rows.removeWhere((r) => r['id'] != '1'));
      await t.pump();
      expect(snack('הקנייה הסתיימה בטלפון אחר'), findsOneWidget);
      await partner(() => rows.clear());
      await t.pump();
      expect(find.text('הרשימה ריקה'), findsOneWidget);
      await quiet(t);
    });
  });

  group('no reception', () {
    onServer('one failed poll says nothing; the next one shows the strip, and a sync takes it away', (t) async {
      await start(t, [_row('1'), _row('2')], store());
      final strip = find.textContaining('הסימונים נשמרים ויישלחו כשתחזור');
      offline = true;
      await sl().setDone('1', true); // several ticks in one dead spot
      await sl().setDone('1', false);
      await sl().setDone('1', true);
      await t.pumpAndSettle();
      expect(strip, findsNothing);
      await sl().pull();
      await t.pumpAndSettle();
      expect(find.text('אין קליטה. הסימונים נשמרים ויישלחו כשתחזור'), findsOneWidget);
      offline = false;
      await sl().pull();
      await t.pumpAndSettle();
      expect(strip, findsNothing);
      expect(remote('1')['done'], isTrue);
      offline = true;
      await sl().pull(); // the count starts over
      await t.pumpAndSettle();
      expect(strip, findsNothing);
    });

    onServer('the list screen has the same strip', (t) async {
      await start(t, [_row('1')], list());
      offline = true;
      await sl().pull();
      await sl().pull();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(SyncStrip), findsOneWidget);
      expect(find.text('אין קליטה. השינויים נשמרים ויישלחו כשתחזור'), findsOneWidget);
    });

    onServer('a shared list that cannot be opened says what to do, not that it will come back', (t) async {
      await start(t, [_row('1')], store());
      broken = '{"new": "format"}';
      version++;
      await sl().pull();
      await sl().pull();
      await t.pumpAndSettle();
      expect(find.text('הרשימה המשותפת לא נפתחת, כדאי לבדוק אם יש עדכון לאפליקציה'), findsOneWidget);
      expect(find.textContaining('כשתחזור'), findsNothing);
      broken = null;
      offline = true; // the usual sentence is back for lost reception
      await sl().pull();
      await t.pumpAndSettle();
      expect(find.text('אין קליטה. הסימונים נשמרים ויישלחו כשתחזור'), findsOneWidget);
    });

    onServer('no strip when the list is not shared', (t) async {
      await start(t, [_row('1')], store());
      offline = true;
      await sl().pull();
      await sl().pull();
      await sl().leaveHousehold();
      await t.pumpAndSettle();
      expect(find.textContaining('אין קליטה'), findsNothing);
    });
  });

  group('the bar under the list', () {
    Widget shop({VoidCallback? onFinish}) => StoreModeScreen(
        department: (_) => 'שונות', priceText: (_) => null, onDeal: (_) => false, onFinish: onFinish ?? () {}, lookup: (_) => null);
    Finder button(String text) => find.ancestor(of: find.text(text), matching: find.bySubtype<FilledButton>());

    for (final (width, scale) in [(390.0, 1.0), (320.0, 1.6)]) {
      onServer('hides no row, and "סיימתי" is there from the first tick ($width, text $scale)', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, 700);
        t.view.padding = const FakeViewPadding(bottom: 24);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearAllTestValues);
        await start(t, [for (var k = 10; k < 30; k++) _row('$k')..['qty'] = 3], shop());
        expect(find.text('סיימתי'), findsNothing);
        await t.tap(find.text('מוצר 10'));
        await t.pump(const Duration(milliseconds: 100)); // still in its "leaving" moment
        for (final b in ['סריקה', 'סיימתי']) {
          final r = t.getRect(button(b));
          expect(r.height, greaterThanOrEqualTo(56));
          expect(r.bottom, lessThanOrEqualTo(700 - 24));
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(width));
        }
        await t.pumpAndSettle(const Duration(seconds: 4));
        await t.drag(find.byType(ListView), const Offset(0, -9000));
        await t.pumpAndSettle();
        final last = t.getRect(find.ancestor(of: find.text('מוצר 29'), matching: find.byType(AnimatedContainer)).first);
        expect(last.bottom, lessThanOrEqualTo(t.getRect(button('סריקה')).top));
        expect(t.takeException(), isNull);
      });
    }

    onServer('everything ticked: finishing is the only "סיימתי" on screen, and works', (t) async {
      var finished = 0;
      await start(t, [_row('1')], shop(onFinish: () => finished++));
      await t.tap(find.text('מוצר 1'));
      await t.pumpAndSettle(const Duration(seconds: 4));
      expect(find.text('הכל בעגלה'), findsOneWidget);
      expect(button('סיימתי'), findsOneWidget);
      await t.tap(button('סיימתי'));
      expect(finished, 1);
      await t.pump(const Duration(seconds: 1));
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
      await t.tap(find.text('סיימתי'));
      await settle(t);
      expect(find.text('סיימתם קנייה'), findsOneWidget);
    }

    /// The undo on the receipt.
    Future<void> undo(WidgetTester t) async {
      expect(find.byType(ReceiptScreen), findsOneWidget);
      await t.tap(find.text('עוד לא סיימנו, להחזיר לעגלה'));
      await settle(t);
      expect(find.byType(ReceiptScreen), findsNothing);
      expect(find.byType(SnackBar), findsNothing); // nothing left to undo
    }

    Future<void> pay(WidgetTester t) async {
      await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '50');
      await t.tap(find.text('שמור'));
      await settle(t);
    }

    onServer('the list has one button for it, beside "בעגלה", only when something is in the cart', (t) async {
      await start(t, [_row('1'), _row('2')], list());
      expect(find.text('סיימתי'), findsNothing);
      await t.tap(find.byKey(const ValueKey('tick-1')));
      await t.tap(find.byKey(const ValueKey('tick-2'))); // nothing left to pick: no store-mode button either
      await settle(t);
      final b = find.ancestor(of: find.text('סיימתי'), matching: find.bySubtype<FilledButton>());
      expect(b, findsOneWidget);
      expect(t.getSize(b).height, greaterThanOrEqualTo(48));
      expect((t.getCenter(b).dy - t.getCenter(find.textContaining('בעגלה · 2')).dy).abs(), lessThan(2));
      expect(find.byIcon(Icons.remove_done_rounded), findsNothing);
    });

    onServer('also from the menu, when the button is far down the list', (t) async {
      await start(t, [_row('1')], list());
      await t.tap(find.byTooltip('עוד'));
      await settle(t);
      expect(find.text('סיימתי'), findsNothing);
      await t.tapAt(const Offset(5, 500));
      await settle(t);
      await start(t, [_row('0', done: true), for (var k = 1; k < 30; k++) _row('$k')], list());
      expect(find.text('סיימתי'), findsNothing); // not built yet: below the open rows
      await t.tap(find.byTooltip('עוד'));
      await settle(t);
      await t.tap(find.text('סיימתי'));
      await settle(t);
      expect(find.text('סיימתם קנייה'), findsOneWidget);
    });

    onServer('its heading fits a narrow phone with large text', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      const paths = MethodChannel('plugins.flutter.io/path_provider'); // the product's picture is kept in a file
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, (_) => Completer<Object?>().future);
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, null));
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await start(t, [_row('1', done: true)..addAll({'name': 'מוצר 1', 'code': '1', 'qty': 99})], list());
      final head = t.getRect(find.textContaining('בעגלה · 1')), b = t.getRect(find.text('סיימתי'));
      expect(b.top, greaterThanOrEqualTo(head.bottom)); // on a line of its own, the sum keeps the width
      expect(b.left, greaterThanOrEqualTo(0));
      expect(t.takeException(), isNull);
    });

    onServer('what the partner ticks while the dialog is open stays on the list', (t) async {
      await start(t, [_row('1', done: true), _row('2'), _row('3')], list());
      await finish(t);
      await partner(() => remote('2')['done'] = true);
      await pay(t);
      expect(ids(), unorderedEquals(['2', '3']));
      expect(rows.map((r) => r['id']), unorderedEquals(['2', '3']));
      expect(done('2'), isTrue);
      expect(Budget.instance.trips.single.lines.map((l) => l.name), ['מוצר 1']);
      await undo(t);
      expect(ids(), unorderedEquals(['1', '2', '3']));
      expect(Budget.instance.trips, isEmpty);
    });

    group('from store mode', () {
      Future<void> finishInStore(WidgetTester t) async {
        await start(t, [_row('1', done: true), _row('2')], list());
        await t.tap(find.byTooltip('עוד'));
        await settle(t);
        await t.tap(find.text('אני בסופר'));
        await settle(t);
        expect(find.byType(StoreModeScreen), findsOneWidget);
        await t.tap(find.text('סיימתי'));
        await settle(t);
        expect(find.text('סיימתם קנייה'), findsOneWidget);
      }

      onServer('"not finished yet" goes back to store mode, and finishing still works from there', (t) async {
        await finishInStore(t);
        await t.tap(find.text('עוד לא סיימנו'));
        await settle(t);
        expect(find.byType(StoreModeScreen), findsOneWidget);
        expect(done('1'), isTrue);
        expect(Budget.instance.trips, isEmpty);
        await t.tap(find.text('מוצר 2'));
        await settle(t);
        await t.tap(find.text('סיימתי'));
        await settle(t);
        await pay(t);
        expect(Budget.instance.trips.single.lines.map((l) => l.name), ['מוצר 1', 'מוצר 2']);
        expect(ids(), isEmpty);
        expect(find.byType(StoreModeScreen, skipOffstage: false), findsNothing); // closed under the receipt
        await undo(t);
        expect(find.byType(StoreModeScreen), findsOneWidget); // where it was finished
        expect(ids(), unorderedEquals(['1', '2']));
        expect(done('1') && done('2'), isTrue);
      });

      onServer('a notification tap leaves both the question and store mode, and saves nothing', (t) async {
        await finishInStore(t);
        Navigator.of(t.element(find.text('סיימתם קנייה'))).popUntil((r) => r.isFirst);
        await settle(t);
        expect(find.byType(StoreModeScreen), findsNothing);
        expect(find.byType(ListScreen), findsOneWidget);
        expect(Budget.instance.trips, isEmpty);
        expect(done('1'), isTrue);
      });

      onServer('the undo is on screen at once, also when the partner changed things meanwhile', (t) async {
        await finishInStore(t);
        await partner(() => rows.add(_row('8')));
        await t.pump(const Duration(milliseconds: 100));
        await partner(() => rows.add(_row('9')));
        await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '50');
        await t.tap(find.text('שמור'));
        for (var k = 0; k < 5; k++) {
          await t.pump(const Duration(milliseconds: 100)); // the receipt is still printing
        }
        await undo(t);
        expect(ids(), unorderedEquals(['1', '2', '8', '9']));
        await t.pump(const Duration(seconds: 3)); // the outline of the new rows
      });
    });

    onServer('the partner\'s news, held back by my last tick, never covers the undo on the receipt', (t) async {
      await start(t, [_row('1'), _row('2')], list());
      await t.tap(find.byTooltip('עוד'));
      await settle(t);
      await t.tap(find.text('אני בסופר').last);
      await settle(t);
      await t.tap(find.text('מוצר 1'));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('מוצר 1 בעגלה'), findsOneWidget);
      await t.tap(find.text('סיימתי'));
      await t.pump(const Duration(milliseconds: 400));
      await partner(() => rows.add(_row('8')..['by'] = 'אמא')); // waits for the tick's message to go
      await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '50');
      await t.tap(find.text('שמור'));
      for (var k = 0; k < 25; k++) {
        await t.pump(const Duration(milliseconds: 100));
        if (find.byType(ReceiptScreen).evaluate().isNotEmpty) {
          expect(find.descendant(of: find.byType(ReceiptScreen), matching: find.byType(SnackBar)), findsNothing);
        }
      }
      await t.tap(find.text('עוד לא סיימנו, להחזיר לעגלה'));
      await settle(t);
      expect(find.byType(ReceiptScreen), findsNothing);
      expect(find.byType(StoreModeScreen), findsOneWidget); // back to the shopping, as it was
      expect(find.text('בעגלה · 1'), findsWidgets);
      expect(ids(), unorderedEquals(['1', '2', '8']));
      await t.pump(const Duration(seconds: 5));
    });

    onServer('closing the receipt keeps the trip, and the undo stays a moment longer', (t) async {
      await start(t, [_row('1', done: true), _row('2')], list());
      await finish(t);
      await pay(t);
      expect(find.byType(ReceiptScreen), findsOneWidget);
      await t.binding.handlePopRoute(); // Android back
      await settle(t);
      expect(find.byType(ReceiptScreen), findsNothing);
      expect(find.text('נשמרה קנייה של ₪50'), findsOneWidget);
      expect(Budget.instance.trips, hasLength(1));
      expect(ids(), ['2']);
      undoOnList(t);
      await settle(t);
      expect(ids(), unorderedEquals(['1', '2']));
      expect(done('1'), isTrue);
      expect(rows.map((r) => r['id']), unorderedEquals(['1', '2']));
      expect(Budget.instance.trips, isEmpty);
    });

    onServer('no prices and no sum: the cart is cleared, nothing is saved, and it can be undone', (t) async {
      await start(t, [_row('1', done: true)], list());
      await finish(t);
      await t.tap(find.text('בלי סכום'));
      await settle(t);
      await settle(t);
      expect(find.text('לא היה מחיר לפריטים, אז הקנייה לא נשמרה בתקציב'), findsOneWidget);
      expect(Budget.instance.trips, isEmpty);
      expect(ids(), isEmpty);
      await undo(t);
      expect(ids(), ['1']);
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
      await undo(t);
      expect(ids(), ['3']);
      expect(rows.map((r) => r['id']), ['3']);
      expect(Budget.instance.trips, isEmpty);
    });
  });
}
