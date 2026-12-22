import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/household_invite.dart';
import 'package:rami_sales/screens/household_sheet.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _code = 'abcdefgh2345';
const _words = 'supermarkets'; // 12 letters that could all be in a code
const _notFound = 'לא מצאתי קוד אחד ברור';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the code in pasted text', () {
    final found = {
      'alone': _code,
      'uppercase, spaces': '  ABCD efgh 2345 ',
      'the invite itself': householdInvite(_code),
      'the invite, windows lines': householdInvite(_code).replaceAll('\n', '\r\n'),
      'the invite, uppercase code': householdInvite(_code.toUpperCase()),
      'the invite as copied from a chat': '[21:30, 22.12.2026] אבא 972525552345+: ${householdInvite(_code)}\n[21:31] אמא: תודה!',
      'the invite sent twice': '${householdInvite(_code)}\n${householdInvite(_code)}',
      'after a colon': 'קוד הבית:$_code',
      'in a sentence': 'היי, הקוד הוא $_code, תצטרפו!',
      'full stop': 'הקוד: $_code.',
      'question mark': 'קיבלת את $_code?',
      'Hebrew quotes': 'הקוד ״$_code״ של הבית',
      'maqaf': 'הקוד־$_code',
      'hyphen after a Hebrew letter': 'ה-$_code',
      'glued to Hebrew': 'קוד$_codeשלנו',
      'brackets': '($_code) זה הקוד',
      'WhatsApp bold': 'הקוד: *$_code*',
      'WhatsApp italic': 'הקוד: _${_code}_',
      'direction marks': 'הקוד: \u2068$_code\u2069\u200f',
      'marks inside': '\u200eabcdefgh\u200e2345\u200f',
      'non-breaking spaces': 'הקוד:\u00a0$_code\u00a0תודה',
      'groups on their line': 'הקוד:\nabcd efgh 2345\nתודה',
      'groups after a label': 'הקוד: ABCD-EFGH-2345',
      'one space inside a sentence': 'היי, הקוד: abcdefgh 2345 תצטרפו',
      'one space on the next line': 'קוד הבית:\nabcde fgh2345\nתודה',
      'English label': 'Code:$_code',
      'English label, one space': 'the code is ABCDEFGH 2345, join us',
      'beside a link': 'https://example.com/$_words $_code',
      'beside a phone number': '+972525552345\n$_code',
    };
    found.forEach((name, text) => test(name, () => expect(householdCodeIn(text), _code)));

    test('letters only counts when it stands alone', () {
      expect(householdCodeIn(householdInvite('abcdefghjkmn')), 'abcdefghjkmn');
      expect(householdCodeIn('abcdefghjkmn'), 'abcdefghjkmn');
      expect(householdCodeIn('we like $_words a lot'), isNull);
    });

    final none = {
      'empty': '',
      'Hebrew only': 'שלום, מה הקוד?',
      'too short': 'הקוד: abcdefgh234',
      'too long': 'הקוד: abcdefgh23456',
      'letters codes never have': 'הקוד: abcdefgh0145',
      'two codes': '$_code\nmnpqrstu6789',
      'link path': 'ראו https://example.com/$_code',
      'link path without https': 'example.com/$_code/x',
      'link query': 'https://example.com/?id=$_code',
      'bare domain': 'היי $_code.com',
      'www': 'www.$_code',
      'email': 'היי $_code@example.com',
      'part of an id': 'id 550e8400-e29b-$_code',
      'a product and a number': 'קניתי samsung 23456 היום',
      'a product and a number on a line': 'רשימה\nsamsung 23456',
      'barcode': 'ברקוד: samsung 23456',
      'code in a link': 'https://example.com/code:$_code',
      'code parameter': 'https://example.com/?code=$_code',
      'a longer code in groups': 'קוד: abcdefgh 2345-678',
      'phone number': 'התקשרו 972525552345 עכשיו',
      'a path': 'x/../$_code',
      'the invite without its code': householdInvite(''),
    };
    none.forEach((name, text) => test('none: $name', () => expect(householdCodeIn(text), isNull)));
  });

  group('an invite pasted as a shopping list', () {
    for (final (name, text) in [
      ('the whole message', householdInvite(_code)),
      ('as copied from a chat', '[21:30, 22.12.2026] אבא: ${householdInvite(_code)}\n[21:31] אמא: תודה!'),
      ('only its end', 'קוד הבית:\n$_code'),
      ('with an old code of letters only', householdInvite(_words)),
      ('two invites', '${householdInvite(_code)}\n${householdInvite('zyxwvuts9876')}'),
      ('the code alone', ' $_code\n'),
      ('the code in groups', 'ABCD efgh 2345'),
      ('the code in bold', '*$_code*'),
      ('the code with a word', 'הקוד: $_code'),
      ('direction marks', '\u2068$_code\u2069'),
      ('in other words', 'היי!\nקוד הבית שלנו: $_code\nנתראה'),
      ('here is the code', 'הנה הקוד $_code'),
    ]) {
      test(name, () => expect(isHouseholdInvite(text), isTrue));
    }
    for (final (name, text) in [
      ('a list', 'חלב\n2 לחם\nביצים'),
      ('a list with a word of 12 letters', 'חלב\n$_words\nלחם'),
      ('a list with a model number', 'חלב\n$_code\nלחם'),
      ('one line with a model number', 'מסנן $_code'),
      ('one word of 12 letters', _words),
      ('a barcode', '729000123456'),
      ('a short English list that adds up to 12', 'pasta\n2 eggs\nx'),
      ('the same on one line', '3 eggs 2 bread'),
      ('talk about the code', 'לבקש מאבא את קוד הבית\nחלב'),
      ('talk about our code', 'קוד הבית שלנו השתנה\nחלב'),
      ('here is a list', 'הנה הרשימה: חלב $_code'),
      ('a door code', 'קוד הבית 2345, להביא חלב'),
      ('nothing', ''),
    ]) {
      test('not: $name', () => expect(isHouseholdInvite(text), isFalse));
    }
  });

  test('the invite holds the code on its own line and the download link', () {
    final lines = householdInvite(_code).split('\n');
    expect(lines, contains(_code));
    expect(lines, contains('https://github.com/bogoch/rami-sales/releases/latest/download/rami-sales.apk'));
  });

  test('errors are shown in Hebrew only', () {
    for (final e in [
      TimeoutException('x'),
      http.ClientException('Failed host lookup', Uri.parse('https://firestore.googleapis.com/$_code')),
      'HTTP 429',
      const FormatException('Unexpected character'),
    ]) {
      expect(householdError(e), 'אין חיבור. נסו שוב');
    }
    expect(householdError('לא מצאתי רשימה עם הקוד הזה'), 'לא מצאתי רשימה עם הקוד הזה');
  });

  group('sheet', () {
    late List<Map<String, dynamic>>? rows; // the family's document, null = none
    late bool offline;
    late int calls;
    Completer<void>? hold; // the answer waits for this

    Future<http.Response> server(http.Request req) async {
      calls++;
      await hold?.future;
      if (offline) throw http.ClientException('no reception', req.url);
      if (req.method == 'GET') {
        if (rows == null) return http.Response('{}', 404);
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'fields': {
                'data': {'stringValue': jsonEncode(rows)}
              },
              'updateTime': 'a',
            })),
            200);
      }
      final data = (jsonDecode(req.body) as Map)['fields']['data']['stringValue'] as String;
      rows = (jsonDecode(data) as List).cast<Map<String, dynamic>>();
      return http.Response('{"updateTime":"b"}', 200);
    }

    final sl = ShoppingList.instance;
    ListItem item(String name) => ListItem.fromJson(
        {'id': name, 'name': name, 'qty': 1, 'done': false, 'by': '', 'ts': 1, 'added': 1});

    void onSheet(String name, Future<void> Function(WidgetTester t) body,
            {String me = 'אמא', List<String> mine = const [], String? household, String? invite}) =>
        testWidgets(name, (t) => http.runWithClient(() async {
              rows = [item('חלב').toJson()];
              offline = false;
              calls = 0;
              hold = null;
              SharedPreferences.setMockInitialValues({'memberName': me});
              await sl.load();
              sl.items = [for (final m in mine) item(m)];
              sl.household = household;
              addTearDown(sl.stopPolling);
              await t.pumpWidget(MaterialApp(
                builder: (_, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
                home: Scaffold(
                  body: Builder(
                    builder: (c) => TextButton(onPressed: () => showHouseholdSheet(c, invite: invite), child: const Text('פתח')),
                  ),
                ),
              ));
              await t.tap(find.text('פתח'));
              await t.pumpAndSettle();
              await body(t);
              sl.stopPolling();
              sl.household = null;
            }, () => MockClient(server)));

    Future<void> tap(WidgetTester t, String text) async {
      await t.ensureVisible(find.text(text));
      await t.tap(find.text(text));
      await t.pumpAndSettle();
    }

    Future<void> join(WidgetTester t, [String? text]) async {
      await t.enterText(find.byType(TextField), text ?? householdInvite(_code));
      await tap(t, 'הצטרפות');
    }

    List<String> names() => [for (final i in sl.items) i.name];

    onSheet('joining with the whole message, empty list: no questions', (t) async {
      await join(t);
      expect(find.byType(AlertDialog), findsNothing);
      expect(sl.household, _code);
      expect(names(), ['חלב']);
      expect(find.byType(HouseholdSheet), findsNothing);
      expect(find.text('הצטרפתם לרשימה המשפחתית'), findsOneWidget);
    });

    onSheet('the paste button finds the code in the message', (t) async {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
          (c) async => c.method == 'Clipboard.getData' ? {'text': householdInvite(_code)} : null);
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await t.tap(find.byTooltip('הדבקה'));
      await t.pumpAndSettle();
      expect(find.text(_code), findsOneWidget);
    });

    onSheet('open items: add them', mine: ['לחם', 'ביצים'], (t) async {
      await join(t);
      expect(find.text('להוסיף גם את 2 הפריטים שברשימה שלך?'), findsOneWidget);
      expect(find.textContaining('יימחקו מהטלפון הזה'), findsOneWidget);
      await tap(t, 'להוסיף');
      expect(names(), ['חלב', 'לחם', 'ביצים']);
      expect(rows!.map((r) => r['name']), ['חלב', 'לחם', 'ביצים']);
    });

    onSheet("open items: start from the family's list", mine: ['לחם'], (t) async {
      await join(t);
      expect(find.text('להוסיף גם את הפריט שברשימה שלך?'), findsOneWidget);
      await tap(t, 'לא, למחוק');
      expect(names(), ['חלב']);
      expect(rows!.map((r) => r['name']), ['חלב']);
    });

    onSheet('open items: tapping outside changes nothing', mine: ['לחם'], (t) async {
      await join(t);
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      expect(sl.household, isNull);
      expect(names(), ['לחם']);
      expect(calls, 0);
    });

    onSheet('closing the sheet while joining keeps the screen under it', (t) async {
      hold = Completer();
      await t.enterText(find.byType(TextField), _code);
      await t.tap(find.text('הצטרפות'));
      await t.pump();
      Navigator.of(t.element(find.byType(HouseholdSheet))).pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 50)); // still sliding down
      hold!.complete();
      await t.pumpAndSettle();
      expect(find.text('פתח'), findsOneWidget);
      expect(find.text('הצטרפתם לרשימה המשפחתית'), findsOneWidget);
      expect(sl.household, _code);
    });

    onSheet('something added while joining is not dropped with the rest', mine: ['לחם'], (t) async {
      hold = Completer();
      await join(t);
      await t.tap(find.text('לא, למחוק'));
      await t.pump();
      await sl.addItem('קפה');
      hold!.complete();
      await t.pumpAndSettle();
      expect(names(), ['חלב', 'קפה']);
      expect(rows!.map((r) => r['name']), ['חלב', 'קפה']);
    });

    onSheet('a failed join keeps the list, and says so in Hebrew', mine: ['לחם'], (t) async {
      offline = true;
      await join(t);
      await tap(t, 'לא, למחוק');
      expect(find.text('אין חיבור. נסו שוב'), findsOneWidget);
      expect(find.textContaining(RegExp('Exception|firestore|reception')), findsNothing);
      expect(names(), ['לחם']);
      expect(sl.household, isNull);
    });

    onSheet('a code nobody has', (t) async {
      rows = null;
      await join(t);
      expect(find.text('לא מצאתי רשימה עם הקוד הזה'), findsOneWidget);
    });

    onSheet('text without a code never reaches the network', (t) async {
      await join(t, 'x/../../other/doc');
      expect(find.textContaining(_notFound), findsOneWidget);
      expect(calls, 0);
    });

    onSheet('asks for the name when missing', me: '', (t) async {
      await join(t);
      expect(find.text('איך קוראים לך?'), findsOneWidget);
      await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'דנה');
      await tap(t, 'המשך');
      expect(sl.me, 'דנה');
      expect(sl.household, _code);
    });

    onSheet('the name can be skipped; after creating, WhatsApp is the main action', me: '', (t) async {
      await tap(t, 'יצירת רשימה משותפת');
      await tap(t, 'דילוג');
      expect(isHouseholdCode(sl.household!), isTrue);
      expect(find.ancestor(of: find.text('שליחה בוואטסאפ'), matching: find.bySubtype<FilledButton>()), findsOneWidget);
      expect(find.text(sl.household!), findsOneWidget);
    });

    onSheet('an invite to another list: stops sharing first, then the code is ready to join with',
        household: 'zyxwvuts9876', invite: householdInvite(_code), (t) async {
      expect(find.textContaining('לרשימה אחרת'), findsOneWidget);
      await tap(t, 'הפסק לשתף בטלפון הזה');
      await tap(t, 'להפסיק לשתף');
      expect(sl.household, isNull);
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, _code);
      await tap(t, 'הצטרפות');
      expect(sl.household, _code);
    });

    onSheet('a name changed while sharing is saved', household: _code, (t) async {
      await t.enterText(find.byType(TextField), 'סבתא');
      await t.pump();
      expect(sl.me, 'סבתא');
      expect((await SharedPreferences.getInstance()).getString('memberName'), 'סבתא');
    });

    onSheet('copying the code says so', household: _code, (t) async {
      await tap(t, 'העתקה');
      expect(find.text('הועתק'), findsOneWidget);
    });

    onSheet('stop sharing asks first', household: _code, mine: ['לחם'], (t) async {
      await tap(t, 'הפסק לשתף בטלפון הזה');
      expect(find.textContaining('מטלפון אחר במשפחה'), findsOneWidget);
      await tap(t, 'ביטול');
      expect(sl.household, _code);
      await tap(t, 'הפסק לשתף בטלפון הזה');
      await tap(t, 'להפסיק לשתף');
      expect(sl.household, isNull);
      expect(names(), ['לחם']);
      expect(find.text('הצטרפות'), findsOneWidget);
    });
  });

  test('a new code always has a digit', () async {
    SharedPreferences.setMockInitialValues({});
    await http.runWithClient(() async {
      for (var i = 0; i < 300; i++) {
        final sl = ShoppingList();
        expect(await sl.createHousehold(), matches(RegExp('[0-9]')));
        sl.stopPolling();
      }
    }, () => MockClient((_) async => http.Response('{"updateTime":"a"}', 200)));
  });

  for (final (name, size, scale, keyboard) in [
    ('small phone', const Size(320, 480), 1.0, 0.0),
    ('large text', const Size(360, 640), 2.0, 0.0),
    ('open keyboard', const Size(360, 640), 1.0, 300.0),
  ]) {
    testWidgets('empty list fits and offers to join: $name', (t) => http.runWithClient(() async {
          SharedPreferences.setMockInitialValues({});
          ShoppingList.debugCanShare = true;
          addTearDown(() => ShoppingList.debugCanShare = null);
          await ShoppingList.instance.load();
          final settings = Settings();
          await settings.load();
          t.view
            ..physicalSize = size
            ..devicePixelRatio = 1
            ..viewInsets = FakeViewPadding(bottom: keyboard);
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.view.reset);
          addTearDown(t.platformDispatcher.clearAllTestValues);
          await t.pumpWidget(MaterialApp(
            builder: (_, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
            home: ListScreen(settings: settings, api: Api(), file: null),
          ));
          await t.pumpAndSettle();
          final button = find.text('להצטרף לרשימה של המשפחה');
          await t.ensureVisible(button);
          await t.pumpAndSettle();
          await t.tap(button);
          await t.pumpAndSettle();
          expect(find.byType(HouseholdSheet), findsOneWidget);
          expect(t.takeException(), isNull);
        }, () => MockClient((_) async => http.Response('{}', 404))));
  }
}
