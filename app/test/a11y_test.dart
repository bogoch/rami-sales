import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/app_state.dart';
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/main.dart';
import 'package:rami_sales/product_image.dart';
import 'package:rami_sales/screens/scan_screen.dart';
import 'package:rami_sales/screens/receipt_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/updater.dart';
import 'package:rami_sales/weekly_deck.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Older eyes and screen readers: every screen with large system text on a narrow phone, and Flutter's
/// accessibility guidelines (tap targets, labels, contrast) in light and dark.

/// The default test font draws every letter as a square, about twice as wide as real Hebrew. DejaVu (on the CI
/// machine) or Arial (on Windows) is close to the phone's font, a little wider.
final _fontFiles = [
  ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'],
  [r'C:\Windows\Fonts\arial.ttf', r'C:\Windows\Fonts\arialbd.ttf'],
].where((f) => f.every((p) => File(p).existsSync())).firstOrNull;

const _long = 'גבינה לבנה 5% בטעם טבעי משק משפחתי במיוחד לכל המשפחה 750 גרם';
const _now = '2026-12-22T06:00:00Z';

/// When the first deal ends: always ahead, since a deal that is over isn't shown.
final _soon = DateTime.now().add(const Duration(days: 1)).toIso8601String();

Map<String, dynamic> _deal(String id, String desc,
        {int pct = 26, double buy = 1, List<String> tags = const [], String? end, double regular = 24.9}) =>
    {
      'id': id,
      'desc': desc,
      'pct': pct,
      'save': regular * pct / 100,
      'buyQty': buy,
      'cats': ['dairy'],
      'tags': tags,
      if (end != null) 'end': end,
      'items': [
        for (var k = 0; k < 2; k++)
          {
            'code': '$id$k',
            'name': k == 0 ? _long : 'קוטג 3%',
            'regular': regular,
            'promo': regular * (100 - pct) / 100,
            'pct': pct,
            'save': regular * pct / 100,
            'unit': 'kg',
            'regPU': regular * 2,
            'promoPU': regular * (100 - pct) / 50,
          }
      ],
    };

final _files = <String, Object>{
  'deals/23.json': {
    'store': '23',
    'generated': _now,
    'deals': [
      _deal('a', _long, pct: 62, end: _soon, tags: ['club', 'minBasket'], regular: 129.9),
      _deal('b', 'קפה נמס 2 ב-30', buy: 2, pct: 45),
      _deal('c', 'שמפו ומרכך', pct: 51, tags: ['coupon']),
      _deal('d', 'אורז בסמטי', pct: 38),
      _deal('g', 'מתנה בקניית סל', tags: ['complex', 'gift']),
    ],
  },
  'categories.json': {
    'categories': [
      {'id': 'dairy', 'name': 'חלב וגבינות', 'group': 'מוצרי חלב וביצים'},
      {'id': 'cleaning', 'name': 'ניקיון', 'group': 'בית וטיפוח'},
    ]
  },
  'catalog/23.json': {
    'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'promoId', 'w', 'shrink'],
    'rows': [
      ['a0', _long, 'המחלבה הגדולה של העמק', 129.9, 'kg', 173.2, ['dairy'], 'a', 0, [900, 750, 20, '2026-12-01']],
      ['b0', 'קפה נמס', 'עלית', 24.9, 'kg', 124.5, ['dairy'], 'b', 0, null],
      ['c0', 'שמפו ומרכך לשיער יבש ופגום', '', 24.9, 'l', 33.2, ['cleaning'], 'c', 0, null],
      ['w0', 'עגבניות שרי', '', 12.9, 'kg', 12.9, ['dairy'], null, 1, null],
      ['z0', 'גבינה לבנה 5% פשוטה', 'טרה', 5.9, 'kg', 23.6, ['dairy'], null, 0, null],
      ['7290000000024', '$_long וגם שמנת', 'טרה', 9.9, 'kg', 23.6, ['dairy'], null, 0, null],
      ['7290000000017', 'מגבת מטבח', '', 5.9, null, null, ['cleaning'], null, 0, null],
    ],
  },
  'history/23.json': {
    'days': [for (var d = 1; d <= 20; d++) '2026-12-${'$d'.padLeft(2, '0')}'],
    'cols': ['code', 'regular', 'deal'],
    'rows': [
      ['a0', [[0, 139.9], [10, 129.9]], [[12, 49.4]]],
      // moved in the last week, for "מה זז השבוע"
      ['b0', [[0, 29.9], [16, 24.9]], []],
      ['w0', [[0, 9.9], [17, 12.9]], []],
      ['z0', [[0, 4.9], [18, 5.9]], []],
    ],
  },
};

Map<String, dynamic> _row(String id, String name,
        {String? code, int qty = 1, bool done = false, String by = 'סבתא רחל', String note = '', double? kg}) =>
    {
      'id': id, 'name': name, 'code': code, 'qty': qty, 'done': done, 'by': by, 'ts': 1000, 'added': 1000,
      if (note.isNotEmpty) 'note': note,
      if (kg != null) 'kg': kg,
    };

final _list = [
  _row('1', _long, code: 'a0', qty: 12, note: 'רק אם יש תאריך ארוך, ולא את הדל שומן'),
  _row('2', 'קפה נמס', code: 'b0'),
  _row('3', 'גבינה'),
  _row('4', 'עגבניות שרי', code: 'w0', kg: 1.5),
  _row('5', 'שמפו ומרכך לשיער יבש ופגום', code: 'c0', done: true),
];

final _prefs = <String, Object>{
  'insuranceDefaultApplied': true,
  'newMemberDefaultApplied': true,
  'swipeTipShown': true,
  'minPct': 20.0,
  'clubNumber': '0501234567',
  'shoppingList': jsonEncode(_list),
  'watchlist': jsonEncode([
    {'type': 'product', 'value': 'a0', 'label': _long},
    {'type': 'cat', 'value': 'dairy', 'label': 'חלב וגבינות'},
  ]),
  'trips': jsonEncode([
    // a month earlier, so the budget sheet compares months
    {'at': DateTime(2026, 11, 18).millisecondsSinceEpoch, 'total': 2980.4, 'saved': 120, 'n': 3},
    {
      'at': DateTime(2026, 12, 18).millisecondsSinceEpoch, 'total': 1234.5, 'saved': 210.3, 'n': 1, 'paid': 1301.2,
      'items': [
        {'n': _long, 'c': 'a0', 'q': 3, 'p': 148.2}
      ]
    }
  ]),
  'monthlyBudget': 3000.0,
  'recipes': jsonEncode([
    {
      'id': 'r1', 'name': 'פשטידת גבינות של סבתא לשישי בערב',
      'items': [
        {'name': 'גבינה', 'qty': 2},
        {'name': 'קפה נמס', 'code': 'b0', 'qty': 1}
      ]
    }
  ]),
};

/// A camera that sees what the test shows it.
final _camera = StreamController<String>.broadcast();

class _TestCamera implements ScanSource {
  @override
  Stream<String> get codes => _camera.stream;
  @override
  Widget view(BuildContext context, Alignment frame) => const ColoredBox(color: Colors.black);
  @override
  void toggleTorch() {}
  @override
  void dispose() {}
}

Future<http.Response> _server(http.Request req) async {
  final path = req.url.path.replaceFirst('/rami-sales/', '');
  if (_files[path] case final f?) return http.Response.bytes(utf8.encode(jsonEncode(f)), 200);
  if (path.contains('/households/')) {
    final data = jsonEncode({'fields': {'data': {'stringValue': jsonEncode(_list)}}, 'updateTime': 'v1'});
    return http.Response.bytes(utf8.encode(data), 200);
  }
  return http.Response('', 404);
}

/// Waits until the prices and their history are in, and [shows] is on screen, then lets the entrances and fades end.
/// The files are parsed in an isolate, in real time: how long that takes depends on the machine, so there is no
/// fixed wait (both are kept in memory, so asking here doesn't load them again).
Future<void> _settle(WidgetTester t, {String? shows}) async {
  final clock = Stopwatch()..start();
  var waiting = 2;
  for (final load in [Api().catalog('23'), Api().history('23')]) {
    load.then<void>((_) => waiting--, onError: (_) => waiting--);
  }
  while (waiting > 0 || (shows != null && find.text(shows).evaluate().isEmpty)) {
    if (clock.elapsed > const Duration(seconds: 30)) fail('never settled: ${shows ?? ''}, $waiting files on their way');
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await t.pump(const Duration(milliseconds: 50));
  }
  for (var i = 0; i < 3; i++) {
    await t.pump(const Duration(milliseconds: 400));
  }
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f.first);
  await _settle(t);
}

Future<void> _tab(WidgetTester t, String label) =>
    _tap(t, find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));

Future<void> _menu(WidgetTester t, String item) async {
  await _tap(t, find.byType(PopupMenuButton<String>));
  await t.tap(find.text(item).last); // the list's bottom bar has its own "אני בסופר"
  await _settle(t);
}

/// Text that shows the screen was really reached.
const _sign = {
  'deals': 'הכל', // the first category
  'deal sheet': 'מוצרים במבצע (2)',
  'prices': '7 מוצרים בסניף',
  'product sheet': 'מחיר רגיל',
  'price moves': 'התייקרו',
  'list': 'רשימת קניות',
  'store mode': 'סריקה',
  'store add sheet': 'בטל',
  'scanner': 'בטל',
  'store scanner': 'כן, לסמן',
  'scan list': 'מה נסרק עכשיו',
  'store scan list': 'מה נסרק עכשיו',
  'household sheet': 'קוד הבית:',
  'join a household': 'קיבלתם הודעה עם קוד?',
  'watch': 'אני עוקב אחרי',
  'deals filter': 'מה קודם',
  'settings': 'הסניפים שלי',
  'budget sheet': 'שנו תקציב',
  'recipes sheet': 'מתכון חדש',
  'weekly basket': 'לוקחים',
  'weekly basket summary': 'הסל מוכן',
  'trip sheet': 'לעדכן כמה שילמתם',
  'old receipt': 'שילמתם בקופה',
  'receipt': 'חסכתם',
};

/// A family that buys all of this regularly, with nothing on the list now, opens the deck of the week.
Future<void> _weeklyDeck(WidgetTester t) async {
  final sl = ShoppingList.instance;
  await sl.leaveHousehold();
  await _tab(t, 'רשימה');
  WeeklyDecks.instance.forget();
  final now = DateTime.now().millisecondsSinceEpoch;
  sl.bought = {
    for (final (code, name) in [('a0', _long), ('b0', 'קפה נמס'), ('w0', 'עגבניות שרי'), ('z0', 'גבינה'), (null, 'נרות יום הולדת')])
      Staple.keyOf(name, code): Staple(name, code, 5, now - 8 * Duration.millisecondsPerDay, 6),
  };
  await sl.removeAll([for (final i in sl.items) i.id]);
  await _settle(t);
  await t.ensureVisible(find.text('מתחילים'));
  await _tap(t, find.text('מתחילים'));
}

/// The same, for a screen that opens from another one.
Map<String, Future<void> Function(WidgetTester)> get _byName => _screens;

/// Screen name → how to get there from the first screen.
final _screens = <String, Future<void> Function(WidgetTester)>{
  'deals': (t) => _tab(t, 'מבצעים'),
  'deal sheet': (t) async {
    await _tab(t, 'מבצעים');
    await _tap(t, find.text(_long)); // the first of the big cards at the top
  },
  'prices': (t) async {
    await _tab(t, 'מחירים');
    await t.enterText(find.byType(TextField).last, 'גבינה');
    await _settle(t);
  },
  'product sheet': (t) async {
    await _tab(t, 'מחירים');
    await t.enterText(find.byType(TextField).last, 'גבינה');
    await _settle(t);
    await _tap(t, find.text(_long));
  },
  'price moves': (t) async {
    await _tab(t, 'מחירים');
    await _tap(t, find.text('מה זז השבוע'));
  },
  'list': (t) => _tab(t, 'רשימה'),
  'store mode': (t) async {
    await _tab(t, 'רשימה');
    await _menu(t, 'אני בסופר');
  },
  'store add sheet': (t) async {
    await _tab(t, 'רשימה');
    await _menu(t, 'אני בסופר');
    await _tap(t, find.text('הוספה'));
    await t.enterText(find.byType(TextField).last, 'קפה');
    await _settle(t);
    await _tap(t, find.text('הוסף "קפה"'));
  },
  'scanner': (t) async {
    await _tab(t, 'רשימה');
    await _tap(t, find.byTooltip('סריקת ברקוד'));
    for (final code in ['7290000000017', '7290000000024']) {
      _camera.add(code);
      await _settle(t);
    }
    _camera.add('7290000000017');
    await _settle(t);
  },
  'store scanner': (t) async {
    await _tab(t, 'רשימה');
    await _menu(t, 'אני בסופר');
    await _tap(t, find.text('סריקה'));
    _camera.add('7290000000024');
    await _settle(t);
    _camera.add('7290000000017');
    await _settle(t);
  },
  'scan list': (t) async {
    await _byName['scanner']!(t);
    _camera.add('99999999');
    await _settle(t);
    _camera.add('7290000000017');
    await _settle(t);
    await _tap(t, find.text('נוספו 2'));
  },
  'store scan list': (t) async {
    await _byName['store scanner']!(t);
    await _tap(t, find.textContaining('לתשובה'));
  },
  'household sheet': (t) async {
    await _tab(t, 'רשימה');
    await _tap(t, find.byTooltip('שיתוף עם הבית'));
  },
  'join a household': (t) async {
    await ShoppingList.instance.leaveHousehold();
    await _tab(t, 'רשימה');
    await _tap(t, find.byTooltip('שיתוף עם הבית'));
  },
  'watch': (t) async {
    await _tab(t, 'מחירים');
    await _tap(t, find.text('מעקב'));
  },
  'deals filter': (t) async {
    await _tab(t, 'מבצעים');
    await _tap(t, find.byTooltip('סינון ומיון'));
  },
  'settings': (t) async {
    await _tab(t, 'מבצעים');
    await _tap(t, find.byTooltip('סינון ומיון'));
    await _tap(t, find.text('כל ההגדרות'));
  },
  'budget sheet': (t) async {
    await _tab(t, 'רשימה');
    await _menu(t, 'תקציב והוצאות');
  },
  'recipes sheet': (t) async {
    await _tab(t, 'רשימה');
    await _menu(t, 'מתכונים');
  },
  'weekly basket': _weeklyDeck,
  'weekly basket summary': (t) async {
    await _weeklyDeck(t);
    for (var i = 0; i < 5; i++) {
      await _tap(t, find.widgetWithText(FilledButton, 'לוקחים'));
    }
  },
  'trip sheet': _openTrip,
  'old receipt': (t) async {
    await _openTrip(t);
    await _tap(t, find.text('הקבלה שלנו'));
  },
  // every part of it at once: a long name, a line without a price, both sums, the stamp and the budget
  'receipt': (t) async {
    final trip = Trip(DateTime.now(), 1234.5, 310.4, 3, paid: 1301.2, lines: const [
      TripLine(_long, code: 'a0', qty: 12, cost: 1148.2),
      TripLine('עגבניות שרי', code: 'w0', kg: 1.5, cost: 86.3),
      TripLine('נרות יום הולדת'),
    ]);
    await Budget.instance.addTrip(trip);
    unawaited(
        showNewReceipt(t.element(find.byType(NavigationBar)), trip: trip, storeName: 'גוש עציון', onUndo: () {}));
  },
};

Future<void> _openTrip(WidgetTester t) async {
  await _tab(t, 'רשימה');
  await _menu(t, 'תקציב והוצאות');
  final trip = find.textContaining('· פריט אחד');
  await t.scrollUntilVisible(trip, 200, scrollable: find.byType(Scrollable).last);
  await _settle(t);
  await _tap(t, trip);
}

/// Android 14+ enlarges big letters less than small ones: its table for the largest setting (×2.0).
class _AndroidLargest extends TextScaler {
  const _AndroidLargest();
  static const _from = [0.0, 8.0, 10.0, 12.0, 14.0, 18.0, 20.0, 24.0, 30.0, 100.0];
  static const _to = [0.0, 16.0, 20.0, 24.0, 26.0, 30.0, 34.0, 36.0, 38.0, 100.0];

  @override
  double scale(double fontSize) {
    for (var i = 1; i < _from.length; i++) {
      if (fontSize > _from[i]) continue;
      return _to[i - 1] + (fontSize - _from[i - 1]) * (_to[i] - _to[i - 1]) / (_from[i] - _from[i - 1]);
    }
    return fontSize;
  }

  // not exactly 2: MediaQuery compares only this number, and would miss the change from plain ×2.0
  @override
  double get textScaleFactor => 1.999;
}

/// Set by a test to use a scaler of its own instead of the plain ×n one.
final _scaler = ValueNotifier<TextScaler?>(null);

/// A short figure broken over two lines ("−26" / "%") doesn't overflow, but can't be read.
void _brokenFigures(String where, Set<String> problems) {
  for (final e in find.byType(RichText).evaluate()) {
    final text = (e.widget as RichText).text.toPlainText();
    final box = e.renderObject;
    if (box is! RenderParagraph || !RegExp(r'^[−+₪×\d.,%]+$').hasMatch(text)) continue;
    final boxes = box.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: text.length));
    final lines = boxes.map((b) => b.top.round()).toSet().length;
    if (lines > 1) problems.add('$where: "$text" is broken into $lines lines');
  }
}

/// Walks the top-most vertical list to its end, so rows below the fold are laid out too.
Future<void> _scrollThrough(WidgetTester t, void Function() check) async {
  check();
  final lists = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).hitTestable();
  if (lists.evaluate().isEmpty) return;
  final state = t.state<ScrollableState>(lists.last);
  // not a text field's own little scroller
  if (state.context.findAncestorWidgetOfExactType<EditableText>() != null) return;
  final pos = state.position;
  for (var i = 0; i < 25 && pos.pixels < pos.maxScrollExtent; i++) {
    pos.jumpTo((pos.pixels + 500).clamp(0, pos.maxScrollExtent));
    await t.pump();
    check();
  }
  pos.jumpTo(0);
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(() async {
    openScanSource = _TestCamera.new;
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/quick_actions'), (_) async => null);
    // no cache folder for the data files; product photos never arrive, so their tiles stay
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'),
        (c) => c.method == 'getTemporaryDirectory' ? Completer<Object?>().future : Future.value());
  });

  void screenTest(String title,
          {required String screen, required Future<void> Function(WidgetTester) checks}) =>
      testWidgets(title, (t) => http.runWithClient(() async {
            SharedPreferences.setMockInitialValues({..._prefs, 'household': 'abcdefgh2345', 'memberName': 'אמא'});
            t.view.devicePixelRatio = 1;
            t.view.physicalSize = const Size(390, 844);
            t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
            addTearDown(() => _scaler.value = null);
            addTearDown(t.view.reset);
            addTearDown(t.platformDispatcher.clearAllTestValues);
            final settings = Settings();
            ShoppingList.debugCanShare = true;
            await loadAll(settings);
            forgetPrices();
            await t.pumpWidget(ValueListenableBuilder(
              valueListenable: _scaler,
              builder: (context, scaler, app) =>
                  MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: scaler), child: app!),
              child: RamiSalesApp(settings: settings, api: Api(), updater: Updater()),
            ));
            await _settle(t, shows: _sign['list']); // the app opens on the list
            await _screens[screen]!(t);
            await _settle(t, shows: _sign[screen]);
            await checks(t);
            await t.pumpWidget(const SizedBox());
            ShoppingList.instance.stopPolling();
            await t.pump(const Duration(seconds: 10)); // snack bars and delayed entrances
          }, () => MockClient(_server)));

  // the image cache looks for its folder once, on the first picture, and there is none in a test
  testWidgets('warm up the image cache', (t) async {
    // that first failure happens in this zone, and only here
    await runZonedGuarded(() async {
      await t.pumpWidget(const MaterialApp(home: ProductImage(code: '0', size: 8, fallback: SizedBox())));
      await _settle(t);
    }, (_, __) {});
  });

  // with the test font: its solid letters give the exact colours (real thin letters blur into the background)
  for (final name in _screens.keys) {
    screenTest('$name: contrast, light and dark', screen: name, checks: (t) async {
      final semantics = t.ensureSemantics();
      await expectLater(t, meetsGuideline(textContrastGuideline));
      t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await _settle(t); // the theme cross-fades
      await expectLater(t, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  }

  group('with real letters', skip: _fontFiles == null ? 'needs a Hebrew font (DejaVu or Arial)' : null, () {
    setUpAll(() async {
    if (_fontFiles case final files?) {
      for (final family in ['Roboto', 'FlutterTest']) {
        final loader = FontLoader(family);
        for (final f in files) {
          loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
        }
        await loader.load();
      }
    }
    });

    for (final name in _screens.keys) {
      screenTest('$name: tap targets, labels and large text', screen: name, checks: (t) async {
        final semantics = t.ensureSemantics();
        final problems = <String>[];
        for (final g in [androidTapTargetGuideline, labeledTapTargetGuideline]) {
          final r = await g.evaluate(t);
          if (!r.passed) problems.addAll(r.reason!.split('SemanticsNode#').where((p) => p.trim().isNotEmpty));
        }
        semantics.dispose();
        expect(problems, isEmpty, reason: problems.join('\n'));

        // then large system text on a narrow phone: nothing spills or breaks
        final spills = <String>{};
        var where = '';
        final before = FlutterError.onError;
        FlutterError.onError = (d) {
          final at = RegExp(r'file://\S+/lib/(\S+)').firstMatch(d.toString())?.group(1);
          spills.add('$where: ${d.exceptionAsString().split('\n').first} $at');
        };
        for (final width in [320.0, 360.0, 390.0]) {
          for (final scale in [1.0, 1.15, 1.3, 1.6, 2.0, null]) {
            where = '${width.round()}px ${scale == null ? 'Android 14 largest' : '×$scale'}';
            _scaler.value = scale == null ? const _AndroidLargest() : null;
            t.view.physicalSize = Size(width, width == 320 ? 640 : 844);
            t.platformDispatcher.textScaleFactorTestValue = scale ?? 2;
            await t.pump();
            await t.pump(const Duration(milliseconds: 500));
            if (scale == null) {
              expect(MediaQuery.textScalerOf(t.element(find.byType(Navigator).first)), isA<_AndroidLargest>());
            }
            await _scrollThrough(t, () => _brokenFigures(where, spills));
          }
        }
        FlutterError.onError = before;
        expect(spills, isEmpty, reason: spills.join('\n'));
      });
    }

    screenTest('list: the total is read whole', screen: 'list', checks: (t) async {
      final cut = <String>[];
      for (final width in [320.0, 360.0, 390.0]) {
        for (final scale in [1.0, 1.15, 1.3, 1.6, 2.0]) {
          t.view.physicalSize = Size(width, 844);
          t.platformDispatcher.textScaleFactorTestValue = scale;
          await t.pump();
          await t.pump(const Duration(milliseconds: 500));
          final head = find.descendant(of: find.byKey(const ValueKey('total')), matching: find.textContaining(RegExp(r'^₪[\d.,]+$')));
          expect(head, findsOneWidget);
          final text = t.renderObject<RenderParagraph>(find.descendant(of: head, matching: find.byType(RichText)));
          final need = text.getMaxIntrinsicWidth(double.infinity);
          final at = t.getRect(head);
          if (text.size.width < need - 0.5 || at.left < 0 || at.right > width) {
            cut.add('${width.round()}px ×$scale: ${text.size.width.round()} of ${need.round()}');
          }
        }
      }
      expect(cut, isEmpty, reason: cut.join('\n'));
    });
  });
}
