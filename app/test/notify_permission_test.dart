import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/backup.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/notify_permission.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/screens/settings_screen.dart';
import 'package:rami_sales/screens/watch_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/updater.dart';
import 'package:rami_sales/watch.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A phone's answer to notifications: allowed or not, and what the person does when the dialog comes up.
class _Phone {
  bool? allowed;
  bool dialogShows; // false: refused for good, Android answers by itself
  bool saysYes;
  int requests = 0, settingsOpened = 0;
  _Phone({this.allowed = false, this.dialogShows = true, this.saysYes = true});

  NotifyPermission get perm => NotifyPermission(
        allowed: () async => allowed,
        request: () async {
          requests++;
          if (allowed == true || !dialogShows) return allowed ?? false;
          await Future<void>.delayed(const Duration(seconds: 2));
          return allowed = saysYes;
        },
        openSettings: () async => settingsOpened++,
      );
}

const _summaryBlocked = 'אין אישור להתראות בטלפון, אז הסיכום לא יגיע.';
const _watchBlocked = 'אין אישור להתראות בטלפון, אז הן לא יגיעו.';
const _offer = 'להזכיר לכם לפני הקנייה?';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Settings settings;
  final api = Api(); // flutter_test answers every request with 400

  Future<void> start(WidgetTester t, _Phone phone, Map<String, Object> prefs, {double text = 1}) async {
    SharedPreferences.setMockInitialValues(prefs);
    t.view.physicalSize = Size(390, text > 1 ? 1600 : 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    NotifyPermission.instance = phone.perm;
    settings = Settings();
    await settings.load();
    await Watchlist.instance.load();
    await ShoppingList.instance.load();
  }

  Future<void> show(WidgetTester t, Widget screen, {double text = 1}) async {
    await t.pumpWidget(MaterialApp(
      locale: const Locale('he'),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
        child: Directionality(textDirection: TextDirection.rtl, child: child!),
      ),
      home: screen,
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
  }

  Future<void> openSettings(WidgetTester t, _Phone phone, [Map<String, Object> prefs = const {}]) async {
    await start(t, phone, prefs);
    await show(t, SettingsScreen(settings: settings, api: api, categories: const [], updater: Updater()));
    await t.scrollUntilVisible(find.text('העתקת גיבוי'), 300, scrollable: find.byType(Scrollable).first);
    await t.pump(const Duration(milliseconds: 100));
  }

  String rows(int n) => jsonEncode([
        for (var i = 0; i < n; i++) {'id': 'r$i', 'name': 'מוצר $i', 'qty': 1, 'done': false, 'by': '', 'ts': i, 'added': i},
      ]);
  final before = DateTime.now().subtract(const Duration(days: 2)).toIso8601String();
  Map<String, Object> usedList([Map<String, Object> more = const {}]) =>
      {'shoppingList': rows(3), notifyListSinceKey: before, ...more};

  Future<void> openList(WidgetTester t, _Phone phone, Map<String, Object> prefs, {double text = 1}) async {
    await start(t, phone, prefs, text: text);
    await show(t, ListScreen(settings: settings, api: api, file: null), text: text);
  }

  Future<void> answer(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    await t.pump();
  }

  group('settings', () {
    testWidgets('allowed, or not known: no line', (t) async {
      await openSettings(t, _Phone(allowed: true));
      expect(find.text(_summaryBlocked), findsNothing);
      await openSettings(t, _Phone(allowed: null));
      expect(find.text(_summaryBlocked), findsNothing);
    });

    testWidgets('blocked and never asked: the button asks, and yes removes the line', (t) async {
      final phone = _Phone();
      await openSettings(t, phone);
      expect(find.text(_summaryBlocked), findsOneWidget);
      await t.tap(find.text('לאשר התראות'));
      await answer(t);
      expect((phone.requests, phone.settingsOpened), (1, 0));
      expect(find.text(_summaryBlocked), findsNothing);
    });

    testWidgets('a no in the dialog is respected; from then on the button opens the phone settings', (t) async {
      final phone = _Phone(saysYes: false);
      await openSettings(t, phone);
      await t.tap(find.text('לאשר התראות'));
      await answer(t);
      expect(phone.settingsOpened, 0);
      await t.tap(find.text('להגדרות הטלפון'));
      await answer(t);
      expect((phone.requests, phone.settingsOpened), (1, 1));
    });

    testWidgets('refused for good before we kept track: the first tap already opens the phone settings', (t) async {
      final phone = _Phone(dialogShows: false);
      await openSettings(t, phone);
      await t.tap(find.text('לאשר התראות'));
      await answer(t);
      expect((phone.requests, phone.settingsOpened), (1, 1));
    });

    testWidgets('allowed in the phone settings: the line is gone on return', (t) async {
      final phone = _Phone();
      await openSettings(t, phone, {notifyAskedKey: true});
      phone.allowed = true;
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await answer(t);
      expect(find.text(_summaryBlocked), findsNothing);
    });

    testWidgets('turning the reminder on asks; off says nothing about the phone', (t) async {
      final phone = _Phone();
      await openSettings(t, phone, {'weeklySummary': false});
      expect(find.text(_summaryBlocked), findsNothing);
      await t.tap(find.text('סיכום ביום חמישי'));
      await answer(t);
      expect(phone.requests, 1);
      expect((await SharedPreferences.getInstance()).getBool('weeklySummary'), true);
      await t.tap(find.text('סיכום ביום חמישי'));
      await answer(t);
      expect(phone.requests, 1);
    });

    testWidgets('large text fits', (t) async {
      await start(t, _Phone(), {}, text: 2);
      await show(t, const Scaffold(body: NotifyBlockedLine(_summaryBlocked)), text: 2);
      expect(find.text(_summaryBlocked), findsOneWidget);
      expect(t.takeException(), isNull);
      expect(t.getSize(find.widgetWithText(TextButton, 'לאשר התראות')).height, greaterThanOrEqualTo(48));
    });
  });

  testWidgets('the watch tab says it too, unless its alerts are off', (t) async {
    await start(t, _Phone(), {});
    await show(t, WatchScreen(settings: settings, file: null, categories: const []));
    expect(find.text(_watchBlocked), findsOneWidget);
    await start(t, _Phone(), {'notifyMode': NotifyMode.off.index});
    await show(t, WatchScreen(key: UniqueKey(), settings: settings, file: null, categories: const []));
    expect(find.text(_watchBlocked), findsNothing);
  });

  group('the offer on the list', () {
    testWidgets('not on the first day, and never a second time', (t) async {
      final phone = _Phone();
      await openList(t, phone, {'shoppingList': rows(3)});
      expect(find.text(_offer), findsNothing);
      final p = await SharedPreferences.getInstance();
      expect(p.getString(notifyListSinceKey), isNotNull);

      await p.setString(notifyListSinceKey, before);
      await show(t, ListScreen(key: UniqueKey(), settings: settings, api: api, file: null));
      expect(find.text(_offer), findsOneWidget);
      expect(phone.requests, 0, reason: 'the system dialog waits for a yes');

      await show(t, ListScreen(key: UniqueKey(), settings: settings, api: api, file: null));
      expect(find.text(_offer), findsNothing);
    });

    testWidgets('yes asks the phone', (t) async {
      final phone = _Phone();
      await openList(t, phone, usedList());
      await t.tap(find.text('כן, להזכיר'));
      await answer(t);
      expect((phone.requests, phone.allowed), (1, true));
      expect(find.text(_offer), findsNothing);
    });

    testWidgets('yes when the phone shows no dialog opens its settings', (t) async {
      final phone = _Phone(dialogShows: false);
      await openList(t, phone, usedList());
      await t.tap(find.text('כן, להזכיר'));
      await answer(t);
      expect((phone.requests, phone.settingsOpened), (1, 1));
    });

    testWidgets('no closes it without a system dialog', (t) async {
      final phone = _Phone();
      await openList(t, phone, usedList());
      await t.tap(find.text('לא, תודה'));
      await answer(t);
      expect(phone.requests, 0);
      expect(find.text(_offer), findsNothing);
    });

    final quiet = <String, (_Phone, Map<String, Object>)>{
      'already allowed': (_Phone(allowed: true), usedList()),
      'not known': (_Phone(allowed: null), usedList()),
      'asked before': (_Phone(), usedList({notifyAskedKey: true})),
      'follows a word, so was asked before the flag': (
        _Phone(),
        usedList({
          'watchlist': jsonEncode([const WatchItem('text', 'קפה', 'קפה').toJson()])
        })
      ),
      'summary off': (_Phone(), usedList({'weeklySummary': false})),
      'alerts off': (_Phone(), usedList({'notifyMode': NotifyMode.off.index})),
      'empty list': (_Phone(), usedList({'shoppingList': '[]'})),
    };
    quiet.forEach((name, c) => testWidgets('nothing when: $name', (t) async {
          await openList(t, c.$1, c.$2);
          expect(find.text(_offer), findsNothing);
          expect((await SharedPreferences.getInstance()).getBool(notifyOfferedKey), isNull);
        }));

    testWidgets('large text fits', (t) async {
      await openList(t, _Phone(), usedList(), text: 2);
      expect(find.text(_offer), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  test('the flags stay out of backups, so a new phone can ask', () async {
    SharedPreferences.setMockInitialValues(
        {notifyAskedKey: true, notifyOfferedKey: true, notifyListSinceKey: before, 'weeklySummary': true});
    expect(decodeBackup(await exportBackup()).keys, ['weeklySummary']);
  });
}
