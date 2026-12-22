import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/background.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _code = 'abcdefgh2345';
final _thursday = DateTime(2026, 12, 24, 11);
final _wednesday = DateTime(2026, 12, 23, 11);

Map<String, dynamic> _row(String code, {int qty = 1, bool done = false}) =>
    {'id': 'r$code', 'name': 'מוצר $code', 'code': code, 'qty': qty, 'done': done, 'by': '', 'ts': 1000, 'added': 1000};

/// A deal on product [code], running until [end].
Map<String, dynamic> _deal(String code, String end) => {
      'id': 'd$code',
      'desc': 'מבצע $code',
      'pct': 40,
      'save': 4,
      'end': end,
      'items': [
        {'code': code, 'name': 'מוצר $code', 'regular': 10, 'promo': 6, 'pct': 40, 'save': 4},
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> listRequests; // everything sent to the shared list
  late Object? shared; // its rows; a String is served as it is, null = no reception
  late List<Map<String, dynamic>> deals;
  late DateTime now;
  late void Function() onListRequest; // runs when the shared list is asked for
  final shown = <Map<Object?, Object?>>[];

  setUp(() {
    listRequests = [];
    shared = <Object>[];
    deals = [];
    now = _wednesday;
    onListRequest = () {};
    shown.clear();
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'), (call) async {
      if (call.method == 'show') shown.add(call.arguments as Map<Object?, Object?>);
      return null;
    });
  });

  Future<http.Response> handle(http.Request req) async {
    http.Response json(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
    if (req.url.host != 'firestore.googleapis.com') {
      return json({'store': '23', 'generated': now.toIso8601String(), 'deals': deals});
    }
    listRequests.add(req);
    onListRequest();
    final s = shared;
    if (s == null) throw http.ClientException('no reception');
    return json({
      'fields': {
        'data': {'stringValue': s is String ? s : jsonEncode(s)}
      },
      'updateTime': 'v1',
    });
  }

  /// What is stored on the phone: the list, and the copy last synced (null = none).
  Future<SharedPreferences> phone(List<Map<String, dynamic>> list,
      {List<Map<String, dynamic>>? base, bool household = true}) async {
    SharedPreferences.setMockInitialValues({
      'shoppingList': jsonEncode(list),
      if (household) 'household': _code,
      if (base != null) 'listBase': jsonEncode(base),
    });
    return SharedPreferences.getInstance();
  }

  Future<T> online<T>(Future<T> Function() body) => http.runWithClient(body, () => MockClient(handle));

  /// "code×qty" of the open rows.
  Future<List<String>> latest(SharedPreferences p) async =>
      [for (final i in await online(() => latestList(p))) if (!i.done) '${i.code}×${i.qty}'];

  group('the list a reminder is built from', () {
    test('what the partner bought is gone, what they added is there', () async {
      final p = await phone([_row('1'), _row('2')], base: [_row('1'), _row('2')]);
      shared = [_row('1', done: true), _row('2'), _row('3')];
      expect(await latest(p), ['2×1', '3×1']);
      shared = [_row('2')]; // the trip is finished, the cart was cleared
      expect(await latest(p), ['2×1']);
    });

    test('changes waiting on this phone count too', () async {
      final p = await phone([_row('1', done: true), _row('2', qty: 3), _row('4')],
          base: [_row('1'), _row('2'), _row('5')]);
      shared = [_row('1'), _row('2'), _row('3'), _row('5')];
      expect(await latest(p), ['2×3', '3×1', '4×1']);
    });

    test('no synced copy: the family list', () async {
      final p = await phone([_row('1')]);
      shared = [_row('2')];
      expect(await latest(p), ['2×1']);
    });

    test('a stored list that cannot be read: the family list', () async {
      final p = await phone([], base: [_row('1')]);
      await p.setString('shoppingList', '[{"id":');
      shared = [_row('1')];
      expect(await latest(p), ['1×1']);
    });

    test('no reception, a broken document or no document: the stored list, after one try', () async {
      final p = await phone([_row('1')], base: [_row('1')]);
      for (final s in [null, '[{"id":', '{"a":1}']) {
        shared = s;
        listRequests.clear();
        expect(await latest(p), ['1×1']);
        expect(listRequests, hasLength(1));
      }
      final missing = await http.runWithClient(() => latestList(p), () => MockClient((_) async => http.Response('{}', 404)));
      expect(missing.single.code, '1');
    });

    test('a row of ours that the family list has in a form we cannot read is left out', () async {
      final p = await phone([_row('1'), _row('2')], base: [_row('2')]);
      shared = [{'id': 'r1', 'name': 7}, _row('2')];
      expect(await latest(p), ['2×1']);
    });

    test('not shared: no request', () async {
      final p = await phone([_row('1')], household: false);
      expect(await latest(p), ['1×1']);
      expect(listRequests, isEmpty);
    });
  });

  group('the background check', () {
    Future<void> check() => online(() => runWatchCheck(now: now));

    test('ends tomorrow: names what the partner added, not what they bought', () async {
      await phone([_row('1')], base: [_row('1')]);
      shared = [_row('1', done: true), _row('3')];
      deals = [_deal('1', '2026-12-24'), _deal('3', '2026-12-24')];
      await check();
      expect(shown.single['title'], 'המבצע על מוצר 3 נגמר מחר');
    });

    test('everything was bought: no notification', () async {
      final p = await phone([_row('1')], base: [_row('1')]);
      for (final s in [<Object>[], [_row('1', done: true)]]) {
        shared = s;
        for (final day in [_wednesday, _thursday]) {
          now = day;
          deals = [_deal('1', '2026-12-${day.day + 1}')];
          await p.remove('lastWeeklySummary');
          await check();
        }
      }
      expect(listRequests, hasLength(4));
      expect(shown, isEmpty);
    });

    test('Thursday: both reminders from one read, and nothing of the list is written', () async {
      final p = await phone([_row('1')], base: [_row('1')]);
      final before = [p.getString('shoppingList'), p.getString('listBase')];
      now = _thursday;
      shared = [_row('1', done: true), _row('3'), _row('4')];
      deals = [_deal('1', '2026-12-25'), _deal('3', '2026-12-25'), _deal('4', '2026-12-30')];
      await check();
      expect(shown.map((n) => n['title']),
          ['המבצע על מוצר 3 נגמר מחר', startsWith('2 פריטים מהרשימה במבצע')]);
      expect(listRequests.map((r) => r.method), ['GET']);
      await p.reload();
      expect([p.getString('shoppingList'), p.getString('listBase')], before);
    });

    test('Thursday: what the partner already took is not suggested as something they usually buy', () async {
      final p = await phone([_row('1')], base: [_row('1')]);
      await p.setString('boughtCounts', jsonEncode({
        for (final c in ['1', '6']) c: {'name': 'מוצר $c', 'code': c, 'n': 5}
      }));
      now = _thursday;
      shared = [_row('1', done: true)];
      deals = [_deal('1', '2026-12-30'), _deal('6', '2026-12-30')];
      await check();
      expect(shown.single['title'], 'מוצר אחד שאתם קונים במבצע השבוע');
      expect(shown.single['body'], allOf(contains('מוצר 6'), isNot(contains('מוצר 1'))));
    });

    test('watched deals already shown are remembered before waiting for the shared list', () async {
      final p = await phone([_row('1')], base: [_row('1')]);
      await p.setString('watchlist', jsonEncode([
        {'type': 'product', 'value': '1', 'label': 'מוצר 1'}
      ]));
      deals = [_deal('1', '2026-12-24')];
      final saved = <String?>[];
      onListRequest = () => saved.addAll([p.getString('notifiedDeals'), p.getString('endingNotified')]);
      await check();
      expect(shown.map((n) => n['id']), containsAll([1, 2]));
      expect(saved, [contains('d1'), contains('d1')]);
    });

    test('nothing to remind about: the shared list is not read', () async {
      await phone([_row('1')], base: [_row('1')]);
      deals = [_deal('1', '2026-12-30')];
      await check();
      expect(listRequests, isEmpty);
      expect(shown, isEmpty);
    });

    test('no reception for the shared list: the stored list, as before', () async {
      await phone([_row('1')], base: [_row('1')]);
      shared = null;
      deals = [_deal('1', '2026-12-24')];
      await check();
      expect(shown.single['title'], 'המבצע על מוצר 1 נגמר מחר');
    });
  });
}
