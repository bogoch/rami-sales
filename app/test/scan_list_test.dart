import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/aisle_order.dart';
import 'package:rami_sales/alternatives.dart' show otherDepartment;
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/list_match.dart';
import 'package:rami_sales/quick_add.dart';
import 'package:rami_sales/screens/scan_list.dart';
import 'package:rami_sales/screens/scan_screen.dart';
import 'package:rami_sales/screens/store_mode_screen.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The list of everything scanned since the camera opened.
class _Camera implements ScanSource {
  final _codes = StreamController<String>.broadcast(sync: true);
  void show(String code) => _codes.add(code);
  @override
  Stream<String> get codes => _codes.stream;
  @override
  Widget view(BuildContext context, Alignment frame) => const ColoredBox(color: Colors.black);
  @override
  void toggleTorch() {}
  @override
  void dispose() => _codes.close();
}

Product _p(String code, String name, {String cat = 'dairy', double price = 7}) =>
    Product(code, name, '', price, 'l', price, [cat], null);

const milk = '7290000000017', choc = '7290000000024', tom = '7290000000031';
final catalog = Catalog([
  _p(milk, 'חלב תנובה 3%'),
  _p(choc, 'שוקולד חלב', cat: 'sweets', price: 5),
  _p(tom, 'עגבניה', cat: 'veg', price: 3),
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ShoppingList sl() => ShoppingList.instance;
  late _Camera cam;
  var now = Duration.zero;

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) => Completer<Object?>().future);
    final before = openScanSource;
    openScanSource = () => cam = _Camera();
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

  List<double?> costs(List<ScanLine> lines) =>
      [for (final l in lines) (l.kg ?? l.qty) * catalog.byCode[l.code]!.price];

  group('undo of the list scanner', () {
    late ListScans scans;
    setUp(() => scans = ListScans());
    Future<QuickResult> scan(String code) => scanToList(catalog.byCode[code]!, scans: scans);
    Future<QuickResult> undo(QuickResult r) => r.actions.firstWhere((a) => a.undo).run();

    test('the first of three, then the others: whatever the order, each takes one', () async {
      await list([ListItem(id: 'a', name: 'חלב תנובה 3%', code: milk, qty: 2)]);
      final all = [for (var k = 0; k < 3; k++) await scan(milk)];
      expect(sl().items.single.qty, 5);
      for (final (r, left) in [(all[0], 4), (all[2], 3), (all[1], 2)]) {
        expect((await undo(r)).status, 'בוטל');
        expect(sl().items.single.qty, left);
      }
    });

    test('a new row goes with the last of its scans', () async {
      await list([]);
      final first = await scan(milk), second = await scan(milk);
      await undo(first);
      expect(sl().items.single.qty, 1);
      await undo(second);
      expect(sl().items, isEmpty);
    });

    test('what the partner asked for or bought meanwhile stays', () async {
      await list([]);
      final first = await scan(milk);
      await sl().setQty(sl().items.single.id, 4); // three more, from the other phone
      await undo(first);
      expect(sl().items.single.qty, 3);
      final again = await scan(tom);
      await sl().setDone(sl().items.last.id, true);
      expect((await undo(again)).status, 'הרשימה השתנתה בינתיים');
      expect(sl().items.last.done, isTrue);
    });
  });

  Future<void> settle(WidgetTester t) async {
    for (var k = 0; k < 4; k++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Finder inList(String text) => find.descendant(of: find.byType(ScanList), matching: find.textContaining(text));

  group('on the screen', () {
    late ListScans scans;
    final nav = GlobalKey<NavigatorState>();
    Future<void> open(WidgetTester t) async {
      scans = ListScans();
      await t.pumpWidget(MaterialApp(navigatorKey: nav, home: const Scaffold()));
      nav.currentState!.push(MaterialPageRoute<void>(
          builder: (_) => ScanManyScreen(
              costs: costs,
              countText: (n) => 'נוספו $n',
              clock: () => now += const Duration(seconds: 2),
              onCode: (c) async {
                final p = catalog.scanned(c);
                if (p == null) return const QuickResult(name: 'המוצר לא נמצא', status: '', tone: QuickTone.miss);
                return scans.has(p) ? scannedAgain(p, scans: scans) : scanToList(p, scans: scans);
              })));
      await settle(t);
    }

    Future<void> show(WidgetTester t, List<String> codes) async {
      for (final c in codes) {
        cam.show(c);
        await settle(t);
      }
    }

    testWidgets('a row per product, newest first, with the sum; the camera goes on', (t) async {
      await list([]);
      await open(t);
      expect(find.byIcon(Icons.expand_less_rounded), findsNothing); // nothing to show yet
      await show(t, [milk, tom, '99999999']);
      await t.tap(find.text('נוספו 2'));
      await settle(t);
      expect(inList('₪10'), findsOneWidget);
      expect(inList('99999999'), findsOneWidget);
      double y(String s) => t.getTopLeft(inList(s)).dy;
      expect(y('המוצר לא נמצא') < y('עגבניה') && y('עגבניה') < y('חלב'), isTrue);
      await show(t, [choc]);
      expect(find.text('נוספו 3'), findsOneWidget);
      expect(y('שוקולד') < y('המוצר לא נמצא'), isTrue);
      await show(t, [milk]); // again: one more only with a tap
      expect(sl().items.first.qty, 1);
      await t.tap(find.text('עוד אחד'));
      await settle(t);
      expect(sl().items.first.qty, 2);
      expect(inList('₪14'), findsOneWidget);
      expect(inList('\u2066×2\u2069'), findsOneWidget);
      expect(find.text('נוספו 4'), findsOneWidget);
      // both packs go, the rest stays
      await t.tap(find.descendant(
          of: find.ancestor(of: inList('חלב תנובה'), matching: find.byType(Row)).first, matching: find.text('בטל')));
      await settle(t);
      expect([for (final i in sl().items) i.code], [tom, choc]);
      expect(find.text('נוספו 2'), findsOneWidget);
      expect(inList('בוטל'), findsOneWidget);
      expect(inList('₪8'), findsOneWidget);
    });

    testWidgets('a scan that moves the rows under the finger: that tap undoes nothing', (t) async {
      // short enough for two rows to fill the list: a third pushes them down
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(400, 400);
      addTearDown(t.view.reset);
      await list([]);
      await open(t);
      await show(t, [milk, tom]);
      await t.tap(find.text('נוספו 2'));
      await settle(t);
      final aim = t.getCenter(inList('בטל').first); // the tomato's
      cam.show(choc);
      await t.pump();
      await t.pump();
      expect(inList('שוקולד חלב'), findsOneWidget);
      await t.tapAt(aim); // by now the chocolate's
      await settle(t);
      expect(sl().items, hasLength(3));
      await t.pump(const Duration(milliseconds: 400));
      await t.tapAt(aim);
      await settle(t);
      expect([for (final i in sl().items) i.code], unorderedEquals([milk, tom]));
    });

    testWidgets('back, the button and a pull down close the list and not the camera', (t) async {
      await list([]);
      await open(t);
      await show(t, [milk, tom]);
      for (final close in [
        () => t.binding.handlePopRoute(),
        () => t.tap(find.text('נוספו 2')),
        () => t.fling(find.text('מה נסרק עכשיו'), const Offset(0, 200), 1000),
        () => t.drag(inList('עגבניה'), const Offset(0, 200)),
      ]) {
        await t.tap(find.text('נוספו 2'));
        await settle(t);
        expect(find.byType(ScanList), findsOneWidget);
        expect(find.byType(QuickCard), findsNothing);
        await close();
        await settle(t);
        expect(find.byType(ScanList), findsNothing);
        expect(find.byType(QuickCard), findsOneWidget);
      }
      await t.binding.handlePopRoute();
      await settle(t);
      expect(find.byType(ScanManyScreen), findsNothing);
    });

    testWidgets('"סיימתי" and the X close the camera with the list open', (t) async {
      for (final close in [find.text('סיימתי'), find.byType(CloseButton)]) {
        await list([]);
        await open(t);
        await show(t, [milk]);
        await t.tap(find.text('נוספו 1'));
        await settle(t);
        await t.tap(close);
        await settle(t);
        expect(find.byType(ScanManyScreen), findsNothing);
      }
    });
  });

  testWidgets('store mode: a question waits in the list and is answered there', (t) async {
    await list([
      ListItem(id: 'a', name: 'חלב'),
      ListItem(id: 'c', name: 'שוקולד חלב', code: choc, qty: 2),
    ]);
    await t.pumpWidget(MaterialApp(
      home: StoreModeScreen(
        department: (_) => otherDepartment,
        priceText: (_) => null,
        onDeal: (_) => false,
        lookup: catalog.scanned,
        productPrice: (_) => '₪7',
        costs: costs,
        meaning: (p, open) => rowMeaning(p, open, catalog),
      ),
    ));
    await t.pump();
    await t.tap(find.text('סריקה'));
    await settle(t);
    for (final c in [milk, choc]) {
      cam.show(c);
      await settle(t);
    }
    expect(find.text('אחד מחכה לתשובה'), findsOneWidget);
    await t.tap(find.text('סומן אחד'));
    await settle(t);
    expect(inList('זה ה״חלב״ שברשימה?'), findsOneWidget);
    expect(inList('\u2066×2\u2069 · ₪10 · סומן'), findsOneWidget);
    await t.tap(find.text('כן, לסמן'));
    await settle(t);
    expect(find.text('אחד מחכה לתשובה'), findsNothing);
    expect(find.text('סומנו 2'), findsOneWidget);
    expect([for (final i in sl().items) i.done], [true, true]);
    await t.tap(inList('בטל').last); // the milk, scanned first
    await settle(t);
    expect([for (final i in sl().items) (i.name, i.code, i.done)], [('חלב', null, false), ('שוקולד חלב', choc, true)]);
    expect(find.text('סומן אחד'), findsOneWidget);
  });
}
