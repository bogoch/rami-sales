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
import 'package:rami_sales/scan_gate.dart';
import 'package:rami_sales/screens/scan_screen.dart';
import 'package:rami_sales/screens/store_mode_screen.dart';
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
  Widget view(BuildContext context) => const ColoredBox(color: Colors.black);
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
      expect(aimedAt([(code: '111111', corners: far), (code: '222222', corners: near)], const Size(100, 100)), '222222');
      expect(aimedAt([(code: '111111', corners: const []), (code: '222222', corners: near)], const Size(100, 100)), '111111');
      expect(aimedAt([(code: 'http://x', corners: near)], const Size(100, 100)), isNull);
    });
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

    Future<QuickResult> toList(String c) => scanToList(catalog.scanned(c)!, price: '₪7');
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

    testWidgets('"כן" ticks the written row and leaves it as it was', (t) async {
      await list([item('a', 'חלב')]);
      await open(t);
      cam.show(milkCode);
      await settle(t);
      expect(find.textContaining('זה ה״חלב״ שברשימה?'), findsOneWidget);
      await t.tap(find.text('כן, לסמן'));
      await settle(t);
      final row = sl().items.single;
      expect((row.id, row.name, row.code, row.qty, row.done), ('a', 'חלב', null, 1, true));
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
