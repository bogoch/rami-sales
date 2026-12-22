import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/household_invite.dart';
import 'package:rami_sales/list_match.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/screens/household_sheet.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/screens/paste_sheet.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shared_text.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

Product _p(String code, String name, double price, String cat, {bool weighed = false}) =>
    Product(code, name, '', price, null, null, [cat], null, null, null, weighed);

final _catalog = Catalog([
  _p('m1', 'חלב 3% תנובה 1 ליטר', 7, 'milk'),
  _p('m2', 'חלב 1% טרה 1 ליטר', 6, 'milk'),
  _p('m3', 'חלב תנובה 3% קרטון', 8, 'milk'),
  _p('h1', 'חלבה וניל 500 גרם', 16, 'sweets'),
  _p('b1', 'לחם אחיד פרוס', 8, 'bread'),
  _p('b2', 'לחם מחמצת', 16, 'bread'),
  _p('e1', 'ביצים 12 גדול L', 14, 'eggs'),
  _p('e2', 'ביצים 30 גדול L', 35, 'eggs'),
  _p('t1', 'עגבניה', 5, 'veg', weighed: true),
  _p('t2', 'עגבניות שרי לובלו', 9, 'veg'),
]);

final _deals = {
  'd1': Deal.fromJson({
    'id': 'd1',
    'desc': 'חלב',
    'pct': 29,
    'save': 2,
    'items': [
      {'code': 'm1', 'name': 'חלב 3% תנובה', 'regular': 7, 'promo': 5, 'pct': 29, 'save': 2}
    ],
  })
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ShoppingList sl() => ShoppingList.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sharedListText.value = null;
    await sl().load();
  });

  group('which product a line means', () {
    ListMatcher m([Map<String, int> ours = const {}]) => ListMatcher(_catalog, _deals, ours: ours);

    test('a general word stays free text, with something to offer of the same kind', () {
      final r = m().match('חלב');
      expect(r.product, isNull);
      expect(r.suggestion?.code, 'm1');
      expect(r.kinds, {'m1', 'm2', 'm3'}); // not the halva
    });

    test('what the family buys is taken, the more often bought first', () {
      final r = m({'m2': 4, 'm3': 1, 'h1': 9}).match('חלב');
      expect(r.product?.code, 'm2');
      expect(r.usual, isTrue);
      // more words narrow it down
      expect(m({'m2': 4, 'm3': 1}).match('חלב 3%').product?.code, 'm3');
    });

    test('the only thing with that name needs no asking', () {
      expect(m().match('עגבניות').product?.code, 't1');
      expect(m().match('עגבניות שרי').product, isNull);
      expect(m().match('לחם מחמצת').product?.code, 'b2');
    });

    test('nothing alike: no suggestion', () {
      final r = m().match('מתנה לסבתא');
      expect(r.product ?? r.suggestion, isNull);
      expect(m().match('?!').suggestion, isNull);
    });

    test('words with nothing between them', () {
      expect(m().splitRun('חלב ביצים לחם מחמצת'), ['חלב', 'ביצים', 'לחם מחמצת']);
      expect(m().splitRun('חלב ביצים'), isNull); // two words could be a dish
      expect(m().splitRun('לחם אחיד פרוס'), isNull);
      expect(m().splitRun('חלב ביצים לסבתא'), isNull);
    });
  });

  group('adding to the list', () {
    NewLine line(String name, {String? code, int qty = 1, double? kg, String note = ''}) =>
        (name: name, code: code, qty: qty, kg: kg, note: note);

    test('an open row grows, and undo gives back exactly what was there', () async {
      await sl().addItem('לחם', qty: 2);
      await sl().addItem('עגבניה', code: 't1');
      final before = [for (final i in sl().items) (i.name, i.amount, i.note)];
      final added = sl().addLines([
        line('לחם', qty: 3, note: 'פרוס'),
        line('עגבניה', code: 't1', kg: 1.5),
        line('חלב', qty: 2, note: 'אם יש'),
      ]);
      expect([for (final i in sl().items) (i.name, i.amount, i.note)],
          [('לחם', 5.0, 'פרוס'), ('עגבניה', 2.5, ''), ('חלב', 2.0, 'אם יש')]);
      await sl().undoLines(added);
      expect([for (final i in sl().items) (i.name, i.amount, i.note)], before);
    });

    test('undo leaves what was ticked since: the cart says what was bought', () async {
      await sl().addItem('לחם');
      await sl().addItem('עגבניה', code: 't1');
      await sl().setKg(sl().items.last.id, 1);
      final added = sl().addLines([
        line('לחם', qty: 2, note: 'פרוס'),
        line('עגבניה', code: 't1', kg: 1.5),
        line('חלב', qty: 2),
        line('ביצים'),
      ]);
      for (final i in sl().items.take(3).toList()) {
        await sl().setDone(i.id, true);
      }
      await sl().undoLines(added);
      expect([for (final i in sl().items) (i.name, i.amount, i.note, i.done)],
          [('לחם', 3.0, 'פרוס', true), ('עגבניה', 2.5, '', true), ('חלב', 2.0, '', true)]);
    });

    test('a row that is already in the cart is left alone', () async {
      await sl().addItem('לחם');
      await sl().setDone(sl().items.single.id, true);
      sl().addLines([line('לחם')]);
      expect(sl().items.map((i) => i.done), [true, false]);
    });
  });

  group('the sheet', () {
    late List<LineAdded>? result;

    Future<void> open(WidgetTester t, String text, {Future<Catalog>? catalog, double scale = 1, Brightness? theme}) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      result = null;
      await t.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: theme ?? Brightness.light),
        builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
            child: Directionality(textDirection: TextDirection.rtl, child: child!)),
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              child: const Text('פתח'),
              onPressed: () async => result = await showModalBottomSheet(
                context: c,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => PasteSheet(
                    text: text, catalog: catalog ?? Future.value(_catalog), deals: ValueNotifier(_deals), skip: const {}),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('פתח'));
      await t.pumpAndSettle();
    }

    testWidgets('a message goes on the list in one tap', (t) async {
      await sl().addItem('חלב 1% טרה 1 ליטר', code: 'm2');
      await sl().setDone(sl().items.single.id, true); // bought once
      await sl().clearDone();
      await open(t, 'היי אמא, 2 חלב, ביצים (אם יש) וקילו וחצי עגבניות. תודה!');
      expect(find.text('חלב 1% טרה 1 ליטר'), findsOneWidget);
      expect(find.text('קניתם בעבר'), findsOneWidget);
      expect(find.text('1.5 ק״ג'), findsOneWidget);
      expect(find.text('כנראה לא לקנייה'), findsOneWidget);
      await t.tap(find.text('להוסיף 3 פריטים'));
      await t.pumpAndSettle();
      expect(result, hasLength(3));
      expect([for (final i in sl().items) (i.name, i.code, i.qty, i.kg, i.note)], [
        ('חלב 1% טרה 1 ליטר', 'm2', 2, null, ''),
        ('ביצים', null, 1, null, 'אם יש'),
        ('עגבניה', 't1', 1, 1.5, ''),
      ]);
    });

    testWidgets('dropping, counting and taking the suggestion are one tap each', (t) async {
      await open(t, 'חלב, לחם');
      expect(find.text('להוסיף 2 פריטים'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('להוסיף לחם').first);
      await t.pumpAndSettle();
      expect(find.text('להוסיף פריט אחד'), findsOneWidget);
      await t.tap(find.textContaining('אולי', findRichText: true));
      await t.pumpAndSettle();
      expect(find.text('חלב 3% תנובה 1 ליטר'), findsOneWidget);
      await t.tap(find.byTooltip('עוד'));
      await t.tap(find.byTooltip('עוד'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('פחות'));
      await t.pumpAndSettle();
      expect(find.text('הערכה: ₪10'), findsOneWidget); // on deal
      await t.tap(find.text('להוסיף פריט אחד'));
      await t.pumpAndSettle();
      expect([for (final i in sl().items) (i.code, i.qty)], [('m1', 2)]);
    });

    testWidgets('another product, or none, is chosen from the row', (t) async {
      await open(t, 'עגבניות');
      await t.tap(find.text('עגבניה'));
      await t.pumpAndSettle();
      await t.tap(find.text('עגבניות שרי לובלו'));
      await t.pumpAndSettle();
      expect(find.text('עגבניות שרי לובלו'), findsOneWidget);
      expect(find.text('1 ק״ג'), findsNothing); // not sold by weight
      await t.tap(find.text('עגבניות שרי לובלו'));
      await t.pumpAndSettle();
      await t.tap(find.text('רק "עגבניות"'));
      await t.pumpAndSettle();
      await t.tap(find.text('להוסיף פריט אחד'));
      await t.pumpAndSettle();
      expect((sl().items.single.name, sl().items.single.code), ('עגבניות', null));
    });

    testWidgets('what is already on the list is said and not ticked', (t) async {
      await sl().addItem('חלב תנובה 3% קרטון', code: 'm3');
      await open(t, 'חלב\nלחם');
      expect(find.text('כבר ברשימה: חלב תנובה 3% קרטון'), findsOneWidget);
      expect(find.text('להוסיף פריט אחד'), findsOneWidget);
      // the partner adds the bread meanwhile
      await sl().addItem('לחם');
      await t.pumpAndSettle();
      expect(find.text('לא סומן כלום'), findsOneWidget);
    });

    testWidgets('a line that looked like talk can still be added', (t) async {
      await open(t, 'שבת שלום\nחלב');
      await t.tap(find.text('שבת שלום'));
      await t.pumpAndSettle();
      expect(find.text('להוסיף 2 פריטים'), findsOneWidget);
    });

    testWidgets('while prices load, and when they never come, it still adds what was written', (t) async {
      final slow = Completer<Catalog>();
      await open(t, 'חלב x2', catalog: slow.future);
      expect(find.text('מחפש מחיר…'), findsOneWidget);
      slow.completeError('offline');
      await t.pumpAndSettle();
      expect(find.textContaining('אין כרגע מחירים'), findsOneWidget);
      await t.tap(find.text('להוסיף פריט אחד'));
      await t.pumpAndSettle();
      expect((sl().items.single.name, sl().items.single.qty), ('חלב', 2));
    });

    testWidgets('with nothing to read there is a box to write in, and going back to the text keeps the choices',
        (t) async {
      await open(t, '');
      await t.enterText(find.byType(TextField), 'חלב, לחם');
      await t.pump();
      await t.tap(find.text('המשך עם 2 פריטים'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('להוסיף לחם').first);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('עריכת הטקסט'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'חלב, לחם, ביצים');
      await t.pump();
      await t.tap(find.text('המשך עם 3 פריטים'));
      await t.pumpAndSettle();
      expect(find.text('להוסיף 2 פריטים'), findsOneWidget); // the bread is still dropped
    });

    testWidgets('going to the text and back while lines are still looked up splits a run of words once', (t) async {
      final slow = Completer<Catalog>();
      await open(t, '${[for (var i = 0; i < 12; i++) 'דבר$i'].join('\n')}\nחלב ביצים לחם מחמצת', catalog: slow.future);
      slow.complete(_catalog);
      await t.pump();
      await t.tap(find.byTooltip('עריכת הטקסט'));
      await t.pump();
      await t.tap(find.text('המשך עם 13 פריטים'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('להוסיף 15 פריטים'), findsOneWidget);
    });

    for (final theme in Brightness.values) {
      testWidgets('large text and long names fit (${theme.name})', (t) async {
        await open(t, 'היי אמא\n2 חלב 3% תנובה\nקילו עגבניות (${'בשלות ' * 20})\n${'מוצראחדארוךמאוד' * 4}\nלחם',
            scale: 2, theme: theme);
        expect(t.takeException(), isNull);
        await t.drag(find.byType(ListView), const Offset(0, -600));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('everything to tap is at least 48 high', (t) async {
      await open(t, 'חלב, 2 לחם, תודה');
      for (final e in find.byType(IconButton).evaluate()) {
        expect(e.size!.shortestSide, greaterThanOrEqualTo(48));
      }
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    });
  });

  group('shared from another app', () {
    const channel = MethodChannel('rami_sales/share');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? waiting;

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final t = waiting;
        waiting = null;
        return call.method == 'take' ? t : null;
      });
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });

    test('text that started the app, and text shared while it is open', () async {
      waiting = 'חלב';
      await listenForSharedText();
      expect(sharedListText.value, 'חלב');
      sharedListText.value = null;
      waiting = 'לחם';
      await messenger.handlePlatformMessage(
          channel.name, const StandardMethodCodec().encodeMethodCall(const MethodCall('shared')), (_) {});
      expect(sharedListText.value, 'לחם');
      sharedListText.value = null;
      await messenger.handlePlatformMessage(
          channel.name, const StandardMethodCodec().encodeMethodCall(const MethodCall('shared')), (_) {});
      expect(sharedListText.value, isNull); // already taken
    });
  });

  testWidgets('the list screen opens a shared message, and explains a share without text', (t) async {
    final client = MockClient((r) async => r.url.path.contains('/catalog/')
        ? http.Response.bytes(
            utf8.encode(jsonEncode({
              'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'promoId'],
              'rows': []
            })),
            200)
        : http.Response('', 404));
    await http.runWithClient(() async {
      sharedListText.value = 'במבה וביסלי'; // before the screen was built, as when the share starts the app
      await t.pumpWidget(MaterialApp(home: ListScreen(settings: Settings(), api: Api(), file: null)));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(sharedListText.value, isNull);
      expect(find.text('מה שכתוב בהודעה'), findsOneWidget);
      await t.tap(find.text('להוסיף 2 פריטים'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(sl().items.map((i) => i.name), ['במבה', 'ביסלי']);
      await t.tap(find.text('בטל'));
      await t.pump();
      expect(sl().items, isEmpty);
      await t.pump(const Duration(seconds: 1));
      sharedListText.value = '';
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('רק טקסט'), findsOneWidget);
    }, () => client);
  });

  group('an invite to the shared list, pasted as a list', () {
    const code = 'abcdefgh2345';
    final client = MockClient((r) async => http.Response('', 404));

    void onList(String name, String clip, Future<void> Function(WidgetTester t) body, {String? household}) =>
        testWidgets(name, (t) => http.runWithClient(() async {
              ShoppingList.debugCanShare = true;
              sl().household = household;
              addTearDown(() {
                ShoppingList.debugCanShare = null;
                sl().household = null;
              });
              t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
                  SystemChannels.platform, (c) async => c.method == 'Clipboard.getData' ? {'text': clip} : null);
              addTearDown(
                  () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
              await t.pumpWidget(MaterialApp(home: ListScreen(settings: Settings(), api: Api(), file: null)));
              await t.pump();
              await t.tap(find.text('הדבקה מוואטסאפ'));
              await t.pump();
              await t.pump(const Duration(seconds: 1));
              await body(t);
              expect(sl().items, isEmpty);
              sl().household = null;
            }, () => client));

    String joinText(WidgetTester t) => t
        .widget<TextField>(find.descendant(of: find.byType(HouseholdSheet), matching: find.byType(TextField)).first)
        .controller!
        .text;

    onList('the message opens the join sheet with its code', householdInvite(code), (t) async {
      expect(find.byType(PasteSheet), findsNothing);
      expect(joinText(t), code);
      expect(find.text('הצטרפות'), findsOneWidget);
    });

    onList('so does the code alone', code, (t) async => expect(joinText(t), code));

    onList('already in that household: only says so', householdInvite(code), household: code, (t) async {
      expect(find.byType(HouseholdSheet), findsNothing);
      expect(find.byType(PasteSheet), findsNothing);
      expect(find.text('אתם כבר ברשימה המשותפת הזאת'), findsOneWidget);
    });

    onList('written into the box of the paste sheet', '', (t) async {
      await t.enterText(find.descendant(of: find.byType(PasteSheet), matching: find.byType(TextField)), householdInvite(code));
      await t.pump();
      await t.tap(find.text('הצטרפות לרשימה המשותפת'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(PasteSheet), findsNothing);
      expect(joinText(t), code);
    });

    onList('a list with a word like a code stays a list', 'חלב\n$code', (t) async {
      expect(find.byType(HouseholdSheet), findsNothing);
      expect(find.text('מה שכתוב בהודעה'), findsOneWidget);
    });
  });
}
