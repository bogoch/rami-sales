import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _code = 'abcdefgh2345';

/// The household document with its list as raw text, so a test can put anything in it.
class _Server {
  String? data = '[]'; // null = a document without a list
  int version = 1;
  int writes = 0;
  bool offline = false;
  bool loseNextWriteResponse = false;

  List get rows => jsonDecode(data!) as List;
  Map<String, dynamic> row(String id) =>
      rows.singleWhere((r) => r is Map && r['id'] == id) as Map<String, dynamic>;

  void put(String d) {
    data = d;
    version++;
  }

  Future<http.Response> handle(http.Request req) async {
    if (offline) throw http.ClientException('no reception');
    if (req.method == 'GET') {
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'fields': {
              if (data != null) 'data': {'stringValue': data}
            },
            'updateTime': 'v$version',
          })),
          200);
    }
    if (req.url.queryParameters['currentDocument.updateTime'] != 'v$version') return http.Response('{}', 400);
    put((jsonDecode(req.body) as Map)['fields']['data']['stringValue'] as String);
    writes++;
    if (loseNextWriteResponse) {
      loseNextWriteResponse = false;
      throw http.ClientException('connection lost');
    }
    return http.Response(jsonEncode({'updateTime': 'v$version'}), 200);
  }
}

Map<String, dynamic> _row(String id, [Map<String, dynamic> more = const {}]) =>
    {'id': id, 'name': 'מוצר $id', 'code': id, 'qty': 1, 'done': false, 'by': '', 'ts': 1000, 'added': 1000, ...more};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;

  setUp(() {
    server = _Server();
    SharedPreferences.setMockInitialValues({'household': _code});
  });

  void onServer(String name, Future<void> Function() body) =>
      test(name, () => http.runWithClient(body, () => MockClient(server.handle)));

  Future<ShoppingList> open() async {
    final sl = ShoppingList();
    await sl.load();
    await sl.pull();
    return sl;
  }

  Future<String?> stored(String key) async => (await SharedPreferences.getInstance()).getString(key);
  List<String> ids(ShoppingList sl) => [for (final i in sl.items) i.id];

  group('rows this version cannot read', () {
    onServer('do not stop the sync, and are written back as they came', () async {
      final odd = [
        {..._row('n'), 'name': 5, 'future': {'a': [1, 2]}},
        'text',
        null,
        {'id': 'x'},
      ];
      server.put(jsonEncode([odd[0], _row('m'), ...odd.skip(1)]));
      final sl = await open();
      expect(sl.syncError, isNull);
      expect(ids(sl), ['m']);
      expect(server.writes, 0);

      await sl.toggleDone('m');
      await sl.pull();
      await sl.addItem('לחם', code: '9');
      await sl.pull();
      expect(sl.syncError, isNull);
      expect(server.row('m')['done'], isTrue);
      for (final o in odd) {
        expect(server.rows.where((r) => jsonEncode(r) == jsonEncode(o)), hasLength(1));
      }
      expect(server.rows, hasLength(6));

      final w = server.writes;
      await sl.pull();
      await (await open()).pull();
      expect(server.writes, w);
    });

    onServer('a lost answer is still recognised', () async {
      server.put(jsonEncode([{'id': 'x'}, _row('m')]));
      final sl = await open();
      server.loseNextWriteResponse = true;
      await sl.toggleDone('m');
      await sl.pull();
      await sl.toggleDone('m');
      await sl.pull();
      expect(server.row('m')['done'], isFalse);
      expect(server.rows, hasLength(2));
    });

    onServer('joining again does not add a second copy of one', () async {
      SharedPreferences.setMockInitialValues({'shoppingList': jsonEncode([_row('m'), _row('b')])});
      server.put(jsonEncode([_row('m', {'qty': '3 packs'})]));
      final sl = ShoppingList();
      await sl.load();
      await sl.joinHousehold(_code);
      await sl.pull();
      sl.stopPolling();
      expect(server.rows.map((r) => r['id']), unorderedEquals(['m', 'b']));
      expect(server.row('m')['qty'], '3 packs');
    });

    onServer('a list that is not a list never counts as empty', () async {
      server.put(jsonEncode([_row('m')]));
      final sl = await open();
      for (final bad in ['{}', '5', 'null', '[{"id":', '', null]) {
        server.data = bad;
        server.version++;
        final w = server.writes;
        await sl.toggleDone('m');
        await sl.pull();
        expect(ids(sl), ['m'], reason: '$bad');
        expect(server.writes, w);
        expect(server.data, bad);
        expect(sl.syncError, allOf(isNotNull, isNot(contains('אין חיבור'))));
      }
      server.put(jsonEncode([_row('m')]));
      await sl.toggleDone('m');
      await sl.pull();
      expect(sl.syncError, isNull);
    });
  });

  group('odd values', () {
    ListItem read(Map<String, dynamic> more) => ListItem.fromJson(_row('m', more));

    test('are brought into range', () {
      expect([for (final q in [-3, 0, 2, 5000, 1e999]) read({'qty': q}).qty], [1, 1, 2, 999, 999]);
      expect([for (final k in [-1, 0, 0.25, 1e999, 1e9]) read({'kg': k}).kg], [null, null, 0.25, null, 999]);
      for (final t in [9000000000000000000, -5, 1e999]) {
        final i = read({'ts': t, 'added': t});
        expect(DateTime.fromMillisecondsSinceEpoch(i.added).year, lessThan(2101));
        expect(i.ts, 0);
      }
      expect(read({'name': 'א' * 5000}).name, hasLength(200));
      expect(read({'name': '🥛' * 5000}).name.runes, hasLength(200));
      expect(read({'note': 'א' * 5000}).note, hasLength(300));
      expect(read({'by': 'א' * 5000}).by, hasLength(40));
      expect(read({'name': '\u202eחלב\u2066 3%\u200f'}).name, 'חלב 3%');
    });

    test('set on this phone are saved as they will be read', () {
      final i = ListItem(id: 'a', name: '\u202b${'x' * 900}', qty: 5000, kg: double.infinity, note: '\u200f');
      final once = jsonEncode(i.toJson());
      expect(jsonEncode(ListItem.fromJson(jsonDecode(once) as Map<String, dynamic>).toJson()), once);
    });

    onServer('from another phone are saved, and cause no writes back and forth', () async {
      server.put('[{"id":"m","name":"\u202eחלב","code":"1","qty":-4,"done":false,"by":"","ts":9000000000000000000,'
          '"added":1e999,"kg":1e999,"future":1e999},{"id":"n","name":7,"kg":1e999},${jsonEncode(_row('b'))}]');
      final a = await open();
      expect(a.syncError, isNull);
      SharedPreferences.setMockInitialValues({'household': _code});
      final b = await open();
      for (var i = 0; i < 3; i++) {
        await a.pull();
        await b.pull();
      }
      expect(server.writes, 0); // reading an odd row is not a change

      await a.addItem('לחם', code: '9');
      await a.pull();
      expect(a.syncError, isNull);
      expect(server.writes, 1);
      for (var i = 0; i < 3; i++) {
        await b.pull();
        await a.pull();
      }
      expect(server.writes, 1);
      expect(ids(b), ids(a));
      expect(jsonDecode((await stored('shoppingList'))!), hasLength(3));
      expect(server.rows, hasLength(4));
    });

    onServer('already saved on the phone by an earlier version are not a change', () async {
      final raw = jsonEncode([_row('m', {'added': 9000000000000000000, 'ts': -1, 'qty': -2})]);
      SharedPreferences.setMockInitialValues({'household': _code, 'shoppingList': raw, 'listBase': raw});
      server.put(raw);
      await open();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await open();
      expect(server.writes, 0);
    });

    onServer('a quantity past the limit settles in one write', () async {
      server.put(jsonEncode([_row('m')]));
      final sl = await open();
      await sl.setQty('m', 5000);
      await sl.pull();
      await sl.pull();
      expect(server.writes, 1);
      expect(server.row('m')['qty'], 999);
      expect(sl.items.single.qty, 999);
    });

    test('a name with direction marks is found again', () async {
      SharedPreferences.setMockInitialValues({});
      final sl = ShoppingList();
      await sl.load();
      await sl.addItem('\u200fחלב');
      await sl.addItem('\u200fחלב');
      expect(sl.items.single.qty, 2);
      expect(sl.isOpen('\u200fחלב', null), isTrue);
    });
  });

  group('fields from a newer version', () {
    final more = {'doneBy': 'דנה', 'tags': ['a', {'b': 1}]};

    test('ordinary rows are stored exactly as before', () {
      for (final raw in [
        '{"id":"a","name":"חלב 3% \\"תנובה\\"","code":"729","qty":2,"done":true,"by":"דנה","ts":1766300000000,"note":"בלי סוכר","kg":0.5,"added":1766200000000}',
        '{"id":"b","name":"לחם","code":null,"qty":1,"done":false,"by":"","ts":1766300000000,"added":1766300000000}',
      ]) {
        expect(jsonEncode(ListItem.fromJson(jsonDecode(raw) as Map<String, dynamic>).toJson()), raw);
      }
    });

    onServer('are kept on the phone and in the household', () async {
      server.put(jsonEncode([_row('m', more), _row('b')]));
      var sl = await open();
      await sl.toggleDone('m');
      await sl.pull();
      sl = await open();
      await sl.setQty('m', 3);
      await sl.pull();
      for (final raw in [server.data!, (await stored('shoppingList'))!, (await stored('listBase'))!]) {
        final m = (jsonDecode(raw) as List).firstWhere((r) => r['id'] == 'm') as Map;
        expect(m, allOf(containsPair('doneBy', 'דנה'), containsPair('qty', 3), containsPair('done', true)));
        expect(m['tags'], more['tags']);
      }
    });

    onServer('changed or removed by the other phone meanwhile: theirs win', () async {
      server.put(jsonEncode([_row('m', {...more, 'old': 1})]));
      final sl = await open();
      server.offline = true;
      await sl.setQty('m', 3);
      server.put(jsonEncode([_row('m', {'doneBy': 'יוסי', 'tags': ['z']})]));
      server.offline = false;
      final again = await open(); // the maps are read again from the phone
      expect(server.row('m'), _row('m', {'qty': 3, 'doneBy': 'יוסי', 'tags': ['z']}));
      expect(again.items.single.extra.keys, unorderedEquals(['doneBy', 'tags']));
    });

    test('survive when one product was added on two phones', () {
      ListItem i(String id, Map<String, dynamic> m) => ListItem.fromJson(_row(id, {'code': '1', ...m}));
      final out = mergeLists([], [i('a', {'x': 1})], [i('b', {'y': 2})]);
      expect(out.single.extra, {'x': 1, 'y': 2});
    });
  });

  group('a stored list that cannot be fully read', () {
    final all = [_row('m'), _row('b'), _row('e')];
    final broken = {
      'cut': '[{"id":',
      'missing': null,
      'one bad row': jsonEncode([_row('m', {'qty': 4}), {'id': 'b'}, _row('e')]),
    };
    for (final b in broken.entries) {
      onServer('(${b.key}) deletes nothing for the family', () async {
        SharedPreferences.setMockInitialValues({
          'household': _code,
          'listBase': jsonEncode(all),
          if (b.value != null) 'shoppingList': b.value!,
        });
        server.put(jsonEncode(all));
        server.offline = true;
        var sl = await open();
        await sl.addItem('לחם', code: '9');
        sl = await open(); // closed and reopened: now the stored list is readable, and short
        server.offline = false;
        await sl.pull();
        expect(server.rows.map((r) => r['code']), unorderedEquals(['m', 'b', 'e', '9']));
        expect(sl.items, hasLength(4));
        if (b.key == 'one bad row') expect(server.row('m')['qty'], 4); // what could be read is still sent
      });
    }
  });
}
