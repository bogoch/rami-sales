import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/aisle_order.dart';
import 'package:rami_sales/alternatives.dart' show otherDepartment;
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/budget_chart.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/list_match.dart';
import 'package:rami_sales/quick_add.dart';
import 'package:rami_sales/scan_gate.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/screens/scan_screen.dart';
import 'package:rami_sales/screens/store_mode_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Scanning one product after another with the camera open.
class FakeScanner implements ScanSource {
  final _codes = StreamController<String>.broadcast(sync: true);
  bool closed = false;
  void show(String code) => _codes.add(code);
  @override
  Stream<String> get codes => _codes.stream;
  @override
  Widget view(BuildContext context, Alignment frame) => const ColoredBox(color: Colors.black);
  @override
  void toggleTorch() {}
  @override
  void dispose() {
    closed = true;
    _codes.close();
  }
}

Product _p(String code, String name, {String cat = 'dairy', String maker = '', double price = 7}) =>
    Product(code, name, maker, price, 'l', price, [cat], null);

const milkCode = '7290000000017', chocCode = '7290000000024', tomCode = '7290000000031', otherMilk = '7290000000048';
final catalog = Catalog([
  _p(milkCode, 'חלב תנובה 3%'),
  _p(otherMilk, 'חלב טרה 3%', price: 6.5),
  _p(chocCode, 'שוקולד חלב', cat: 'sweets'),
  _p(tomCode, 'עגבניה', cat: 'veg'),
]);

ListItem item(String id, String name, {String? code}) => ListItem(id: id, name: name, code: code);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ShoppingList sl() => ShoppingList.instance;
  late FakeScanner cam;
  var now = Duration.zero;

  setUp(() {
    // product photos never arrive, so their tiles stay
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) => Completer<Object?>().future);
    final before = openScanSource;
    openScanSource = () => cam = FakeScanner();
    addTearDown(() => openScanSource = before);
    now = Duration.zero;
  });

  Future<void> list(List<ListItem> rows) async {
    SharedPreferences.setMockInitialValues({
      'shoppingList': jsonEncode([for (final r in rows) r.toJson()])
    });
    await AisleOrder.instance.load();
    await sl().load();
  }

  group('gate', () {
    Duration ms(int n) => Duration(milliseconds: n);
    test('in view: once, however long it stays', () {
      final g = ScanGate();
      expect(g.see('123456', ms(0)), isTrue);
      for (var t = 250; t < 10000; t += 250) {
        expect(g.see('123456', ms(t)), isFalse);
      }
      expect(g.see('123456', ms(11200)), isFalse); // 1.45s after the last sighting
      expect(g.see('123456', ms(12700)), isTrue);
    });

    test('another product at once; going back and forth does not repeat', () {
      final g = ScanGate();
      expect([for (final (c, t) in [('111111', 0), ('222222', 50), ('111111', 300), ('222222', 550)]) g.see(c, ms(t))],
          [true, true, false, false]);
    });

    test('the same pack read with a leading zero', () {
      final g = ScanGate();
      expect(g.see('049000000443', ms(0)), isTrue);
      expect(g.see('0049000000443', ms(250)), isFalse);
    });

    test('of two in the picture, the one in the middle; only product codes count', () {
      const far = [Offset(0, 0), Offset(10, 10)], near = [Offset(45, 45), Offset(60, 55)];
      expect(aimedAt([(code: '111111', corners: far), (code: '222222', corners: near)], const Offset(50, 50)), '222222');
      expect(aimedAt([(code: '111111', corners: const []), (code: '222222', corners: near)], const Offset(50, 50)), '111111');
      expect(aimedAt([(code: 'http://x', corners: near)], const Offset(50, 50)), isNull);
    });
  });

  test('the aim is the drawn frame, in a picture cut to fill the screen', () {
    const view = Size(400, 800), frame = Alignment(0, -0.6);
    final at = frameCentre(view, frame);
    expect(at, const Offset(200, 205));
    // 480×640 fills it at ×1.25: 80 are cut on each side, nothing at the ends
    expect(inPicture(at, view: view, picture: const Size(480, 640)), const Offset(240, 164));
    // a wide view: cut at the ends instead
    expect(inPicture(const Offset(200, 0), view: const Size(400, 100), picture: const Size(200, 200)),
        const Offset(100, 75));
    expect(inPicture(at, view: view, picture: Size.zero), isNull);
    // one pack in the frame, one in the middle of the screen
    List<Offset> around(double y) => [Offset(230, y - 10), Offset(250, y + 10)];
    expect(
        aimedAt([(code: '111111', corners: around(320)), (code: '222222', corners: around(170))],
            inPicture(at, view: view, picture: const Size(480, 640))),
        '222222');
  });

  test('two written at the same moment each get their own row', () async {
    await list([]);
    final both = await Future.wait([addOne('לחם'), addOne('סוללות')]);
    expect([for (final a in both) a.row?.name], ['לחם', 'סוללות']);
    await both.first.undo();
    expect(sl().items.single.name, 'סוללות');
  });

  group('the row a product means', () {
    ListItem? means(String code, List<ListItem> open) => rowMeaning(catalog.byCode[code]!, open, catalog);
    test('written "חלב" is a carton of milk, not milk chocolate', () {
      final rows = [item('a', 'חלב'), item('b', 'לחם')];
      expect(means(milkCode, rows)?.id, 'a');
      expect(means(chocCode, rows), isNull);
      expect(means(tomCode, rows), isNull);
    });
    test('the plural means the product too', () => expect(means(tomCode, [item('a', 'עגבניות')])?.id, 'a'));
    test('two rows could be it: no guess', () {
      expect(means(milkCode, [item('a', 'חלב'), item('b', 'חלב 3%')]), isNull);
    });
    test('another make of the same thing, after the written rows', () {
      expect(means(milkCode, [item('a', 'חלב טרה 3%', code: otherMilk)])?.id, 'a');
      expect(means(milkCode, [item('a', 'חלב טרה 3%', code: otherMilk), item('b', 'חלב')])?.id, 'b');
      expect(means(milkCode, [item('a', 'שוקולד חלב', code: chocCode)]), isNull);
    });
  });

  group('scanner', () {
    Future<void> open(WidgetTester t, Future<QuickResult> Function(String) onCode) async {
      await t.pumpWidget(MaterialApp(
          home: ScanManyScreen(onCode: onCode, countText: (n) => 'נוספו $n', clock: () => now)));
    }

    late ListScans scans;
    setUp(() => scans = ListScans());
    Future<QuickResult> toList(String c) => scanToList(catalog.scanned(c)!, scans: scans, price: '₪7');
    Future<void> settle(WidgetTester t) async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }

    testWidgets('two at once are both added in order; a repeat on purpose follows the list', (t) async {
      await list([]);
      await open(t, toList);
      cam.show(milkCode);
      cam.show(tomCode);
      cam.show(milkCode); // still in view
      await settle(t);
      expect([for (final i in sl().items) (i.code, i.qty)], [(milkCode, 1), (tomCode, 1)]);
      expect(find.text('נוספו 2'), findsOneWidget);
      expect(find.text('עגבניה'), findsOneWidget); // the newest card
      now = const Duration(seconds: 3);
      cam.show(milkCode);
      await settle(t);
      expect(sl().items.first.qty, 2);
      expect(find.textContaining('כבר ברשימה, עכשיו'), findsOneWidget);
      await t.tap(find.text('בטל'));
      await settle(t);
      expect(sl().items.first.qty, 1);
      expect(find.text('נוספו 2'), findsOneWidget);
    });

    testWidgets('a misread keeps the last card and its undo; the next product replaces both', (t) async {
      await list([]);
      await open(
          t,
          (c) async => catalog.scanned(c) == null
              ? const QuickResult(name: 'המוצר לא נמצא', status: '', tone: QuickTone.miss)
              : await toList(c));
      cam.show(milkCode);
      cam.show('999999');
      cam.show('888888');
      await settle(t);
      expect(find.text('המוצר לא נמצא'), findsOneWidget);
      await t.tap(find.text('בטל'));
      await settle(t);
      expect(sl().items, isEmpty);
      cam.show(tomCode);
      await settle(t);
      expect(find.byType(QuickCard), findsOneWidget);
    });

    testWidgets('undo of a new row removes it, and "סיימתי" closes the camera', (t) async {
      await list([]);
      await open(t, toList);
      cam.show(milkCode);
      await settle(t);
      await t.tap(find.text('בטל'));
      await settle(t);
      expect(sl().items, isEmpty);
      expect(find.textContaining('נוספו'), findsNothing);
      await t.pumpWidget(const SizedBox());
      expect(cam.closed, isTrue);
    });

    testWidgets('one that fails does not stop the next', (t) async {
      await list([]);
      await open(t, (c) async => c == milkCode ? throw StateError('x') : toList(c));
      cam.show(milkCode);
      cam.show(tomCode);
      await settle(t);
      expect(t.takeException(), isStateError);
      expect(sl().items.single.code, tomCode);
    });
  });

  group('from the list', () {
    final nav = GlobalKey<NavigatorState>();
    Future<void> settle(WidgetTester t) async {
      for (var k = 0; k < 4; k++) {
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> open(WidgetTester t) async {
      // the prices, kept in memory before the screen asks for them
      forgetPrices();
      addTearDown(forgetPrices);
      final messenger = t.binding.defaultBinaryMessenger;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(paths, null);
      final settings = Settings();
      await t.runAsync(() => http.runWithClient(
          () => Api().catalog(settings.storeId),
          () => MockClient((_) async => http.Response.bytes(
              utf8.encode(jsonEncode({
                'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'promoId'],
                'rows': [
                  for (final p in catalog.products) [p.code, p.name, '', p.price, 'l', p.price, p.cats, null]
                ],
              })),
              200))));
      messenger.setMockMethodCallHandler(paths, (_) => Completer<Object?>().future);
      await t.pumpWidget(MaterialApp(navigatorKey: nav, home: ListScreen(settings: settings, api: Api(), file: null)));
      for (var k = 0; k < 5; k++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump();
      }
      await settle(t);
    }

    testWidgets('a repeat changes nothing without a tap', (t) async {
      await list([item('a', 'חלב תנובה 3%', code: milkCode)]);
      await open(t);
      await t.tap(find.byTooltip('סריקת ברקוד'));
      await settle(t);
      cam.show(milkCode); // was on the list before: one more, as always
      await settle(t);
      expect(sl().items.single.qty, 2);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1600))); // out of view
      cam.show(milkCode);
      await settle(t);
      expect(sl().items.single.qty, 2);
      expect(find.textContaining('כבר ברשימה, \u2066×2\u2069'), findsOneWidget);
      expect(find.text('בטל'), findsOneWidget); // of the first one
      await t.tap(find.text('עוד אחד'));
      await settle(t);
      expect(sl().items.single.qty, 3);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('the app icon shortcut with the camera open: it opens again, once the old one is closed', (t) async {
      await list([]);
      await open(t);
      await t.tap(find.byTooltip('סריקת ברקוד').first);
      await settle(t);
      final first = cam;
      nav.currentState!.popUntil((r) => r.isFirst);
      listScanRequested.value = true;
      await settle(t);
      await settle(t);
      expect(first.closed, isTrue);
      expect(identical(cam, first), isFalse);
      expect(find.byType(ScanManyScreen), findsOneWidget);
      expect(listScanRequested.value, isFalse);
      await t.tap(find.text('סיימתי'));
      await settle(t);
      expect(find.byType(ScanManyScreen), findsNothing);
    });

    testWidgets('a product bought a lot opens instead of the budget, not over it', (t) async {
      await list([]);
      await open(t);
      final now = DateTime.now();
      Budget.instance.trips = [
        for (var k = 0; k < 2; k++)
          Trip(now.subtract(Duration(seconds: k)), 20, 0, 1,
              lines: const [TripLine('חלב תנובה 3%', code: milkCode, qty: 2, cost: 14)])
      ];
      addTearDown(() => Budget.instance.trips = []);
      t.view.physicalSize = const Size(1200, 4800);
      addTearDown(t.view.reset);
      await t.tap(find.byTooltip('עוד'));
      await settle(t);
      await t.tap(find.text('תקציב והוצאות'));
      await settle(t);
      await t.tap(find.descendant(of: find.byType(TopBought), matching: find.text('חלב תנובה 3%')));
      await settle(t);
      expect(find.byType(TopBought), findsNothing);
      await t.tap(find.text('לרשימת הקניות'));
      await settle(t);
      expect(sl().items.single.code, milkCode);
      expect(find.byType(BottomSheet), findsNothing);
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('a keyboard that was put away stays away after another screen', (t) async {
      await list([]);
      await open(t);
      addTearDown(t.view.reset);
      await t.tap(find.byType(TextField));
      t.view.viewInsets = const FakeViewPadding(bottom: 600);
      await t.pump();
      await t.enterText(find.byType(TextField), 'לחם');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await settle(t);
      final focus = t.widget<TextField>(find.byType(TextField)).focusNode!;
      expect(focus.hasFocus, isTrue);
      t.view.viewInsets = FakeViewPadding.zero; // back
      await settle(t);
      expect(focus.hasFocus, isFalse);
      nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
      await settle(t);
      nav.currentState!.pop();
      await settle(t);
      expect(focus.hasFocus, isFalse);
      expect(t.testTextInput.isVisible, isFalse);
    });
  });

  group('in store mode', () {
    Future<void> open(WidgetTester t) async {
      await t.pumpWidget(MaterialApp(
        home: StoreModeScreen(
          department: (_) => otherDepartment,
          priceText: (_) => null,
          onDeal: (_) => false,
          lookup: catalog.scanned,
          productPrice: (_) => '₪7',
          meaning: (p, open) => rowMeaning(p, open, catalog),
        ),
      ));
      await t.pump();
      await t.tap(find.text('סריקה'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
    }

    Future<void> settle(WidgetTester t) async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }

    List<(String, bool)> rows() => [for (final i in sl().items) (i.name, i.done)];

    testWidgets('on the list: ticked; again: in the cart already', (t) async {
      await list([item('a', 'חלב תנובה 3%', code: milkCode), item('b', 'לחם')]);
      await open(t);
      cam.show(milkCode);
      await settle(t);
      expect(rows(), [('חלב תנובה 3%', true), ('לחם', false)]);
      expect(find.textContaining('סומן, 1 מתוך 2'), findsOneWidget);
      await t.tap(find.text('בטל'));
      await settle(t);
      expect(rows().first.$2, isFalse);
    });

    testWidgets('not on the list: nothing until the tap, and the next scan does not lose the question', (t) async {
      await list([item('b', 'לחם'), item('m', 'חלב תנובה 3%', code: milkCode)]);
      await open(t);
      cam.show(tomCode);
      await settle(t);
      expect(sl().items, hasLength(2));
      cam.show(milkCode);
      await settle(t);
      await t.tap(find.text('הוסף וסמן'));
      await settle(t);
      expect(rows(), [('לחם', false), ('חלב תנובה 3%', true), ('עגבניה', true)]);
      expect(find.textContaining('נוסף לרשימה וסומן'), findsOneWidget);
      expect(find.text('סומנו 2'), findsOneWidget);
    });

    testWidgets('"כן" makes the written row that product and ticks it; undo gives back the row as it was', (t) async {
      await list([ListItem(id: 'a', name: 'חלב', qty: 2, note: 'בקרטון')]);
      await open(t);
      cam.show(milkCode);
      await settle(t);
      expect(find.textContaining('זה ה״חלב״ שברשימה?'), findsOneWidget);
      await t.tap(find.text('כן, לסמן'));
      await settle(t);
      (String, String, String?, int, String, bool) row() {
        final i = sl().items.single;
        return (i.id, i.name, i.code, i.qty, i.note, i.done);
      }

      expect(row(), ('a', 'חלב תנובה 3%', milkCode, 2, 'בקרטון', true));
      expect(find.text('זה ה״חלב״ מהרשימה'), findsOneWidget);
      await t.tap(find.text('בטל'));
      await settle(t);
      expect(row(), ('a', 'חלב', null, 2, 'בקרטון', false));
    });

    testWidgets('another make of it becomes the one that was bought', (t) async {
      await list([item('a', 'חלב טרה 3%', code: otherMilk)]);
      await open(t);
      cam.show(milkCode);
      await settle(t);
      await t.tap(find.text('כן, לסמן'));
      await settle(t);
      expect((sl().items.single.code, sl().items.single.done), (milkCode, true));
    });

    testWidgets('a second pack of what is in the cart: with a tap', (t) async {
      await list([item('a', 'חלב תנובה 3%', code: milkCode)]);
      await open(t);
      cam.show(milkCode);
      await settle(t);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1600))); // out of view
      cam.show(milkCode);
      await settle(t);
      expect(rows(), hasLength(1));
      await t.tap(find.text('עוד אחד'));
      await settle(t);
      expect(rows(), [('חלב תנובה 3%', true), ('חלב תנובה 3%', true)]);
    });

    testWidgets('or it is a new product', (t) async {
      await list([item('a', 'חלב')]);
      await open(t);
      cam.show(milkCode);
      await settle(t);
      await t.tap(find.text('מוצר חדש: הוסף וסמן'));
      await settle(t);
      expect(rows(), [('חלב', false), ('חלב תנובה 3%', true)]);
      await t.tap(find.text('בטל'));
      await settle(t);
      expect(rows(), [('חלב', false)]);
    });
  });
}
