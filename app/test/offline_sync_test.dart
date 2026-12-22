import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/backup.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _code = 'abcdefgh2345';

/// The household document, as the Firestore REST API serves it, with a reception switch.
class _Server {
  List<Map<String, dynamic>>? rows = []; // null = no document
  int version = 1;
  bool offline = false;
  bool loseNextWriteResponse = false; // the write arrives but the phone never hears back
  void Function()? beforeWrite; // runs once, just before the next write is handled
  int writes = 0;

  String get _time => 'v$version';

  /// A change made by another phone.
  void edit(void Function(List<Map<String, dynamic>> rows) f) {
    f(rows!);
    version++;
  }

  Map<String, dynamic> row(String code) => rows!.singleWhere((r) => r['code'] == code);

  Future<http.Response> handle(http.Request req) async {
    if (offline) throw http.ClientException('no reception');
    if (req.method == 'GET') {
      if (rows == null) return http.Response('{}', 404);
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'fields': {
              'data': {'stringValue': jsonEncode(rows)}
            },
            'updateTime': _time,
          })),
          200);
    }
    final hook = beforeWrite;
    beforeWrite = null;
    hook?.call();
    final q = req.url.queryParameters;
    final ok = rows == null
        ? q['currentDocument.exists'] == 'false'
        : q['currentDocument.updateTime'] == _time;
    if (!ok) return http.Response('{}', 400);
    final data = (jsonDecode(req.body) as Map)['fields']['data']['stringValue'] as String;
    rows = (jsonDecode(data) as List).cast<Map<String, dynamic>>();
    version++;
    writes++;
    if (loseNextWriteResponse) {
      loseNextWriteResponse = false;
      throw http.ClientException('connection lost');
    }
    return http.Response(jsonEncode({'updateTime': _time}), 200);
  }
}

Map<String, dynamic> _row(String id, String code, {int qty = 1, bool done = false}) =>
    {'id': id, 'name': 'מוצר $code', 'code': code, 'qty': qty, 'done': done, 'by': '', 'ts': 1000, 'added': 1000};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;

  setUp(() {
    server = _Server();
    SharedPreferences.setMockInitialValues({'household': _code});
  });

  void onServer(String name, Future<void> Function() body) =>
      test(name, () => http.runWithClient(body, () => MockClient(server.handle)));

  /// Opens the app: a new list from what is stored on the phone, synced once.
  Future<ShoppingList> open() async {
    final sl = ShoppingList();
    await sl.load();
    await sl.pull();
    return sl;
  }

  ListItem item(ShoppingList sl, String code) => sl.items.singleWhere((i) => i.code == code);

  onServer('changes made offline survive closing the app, and reach the family', () async {
    server.edit((r) => r.addAll([_row('m', '1'), _row('b', '2'), _row('e', '3')]));
    var sl = await open();
    server.offline = true;
    await sl.toggleDone('m');
    await sl.remove('b');
    await sl.setQty('e', 4);
    await sl.addItem('גבינה', code: '9');

    // shown on the phone right away
    expect(item(sl, '1').done, isTrue);
    expect(item(sl, '9').qty, 1);

    sl = await open(); // closed and reopened, still no reception
    expect(item(sl, '1').done, isTrue);
    expect(sl.syncError, isNotNull);

    server.offline = false;
    sl = await open(); // closed again; reception is back
    for (final done in [item(sl, '1').done, server.row('1')['done']]) {
      expect(done, isTrue);
    }
    expect(sl.items.map((i) => i.code), unorderedEquals(['1', '3', '9']));
    expect(server.rows!.map((r) => r['code']), unorderedEquals(['1', '3', '9']));
    expect(server.row('3')['qty'], 4);
    expect(sl.syncError, isNull);
  });

  onServer('a product added offline and then ticked offline arrives ticked', () async {
    final sl = await open();
    server.offline = true;
    await sl.addItem('חלב', code: '1');
    await sl.toggleDone(item(sl, '1').id);
    server.offline = false;
    await sl.pull();
    expect(server.row('1')['done'], isTrue);
    expect(item(sl, '1').done, isTrue);
  });

  onServer('what others changed meanwhile is kept', () async {
    server.edit((r) => r.addAll([_row('m', '1'), _row('b', '2')]));
    var sl = await open();
    server.offline = true;
    await sl.toggleDone('m');
    server.edit((r) {
      r[0]['note'] = '3%'; // same row, another field
      r.removeAt(1);
      r.add(_row('x', '7'));
    });
    server.offline = false;
    sl = await open();
    expect(server.row('1'), containsPair('note', '3%'));
    expect(server.row('1')['done'], isTrue);
    expect(server.rows!.map((r) => r['code']), ['1', '7']);
    expect(sl.items.map((i) => i.code), ['1', '7']);
  });

  onServer('more was asked for there while the row was bought here without reception: the rest is still open', () async {
    server.edit((r) => r.add(_row('m', '1')));
    var sl = await open();
    server.offline = true;
    await sl.toggleDone('m');
    server.edit((r) => r[0]['qty'] = 5);
    server.offline = false;
    sl = await open();
    expect(server.rows!.map((r) => (r['qty'], r['done'])), [(1, true), (4, false)]);
    expect(sl.items, hasLength(2));
  });

  onServer('the same product ticked by two people stays ticked', () async {
    server.edit((r) => r.add(_row('m', '1')));
    final sl = await open();
    server.offline = true;
    await sl.toggleDone('m');
    server.edit((r) => r[0]['done'] = true);
    server.offline = false;
    await sl.pull();
    expect(server.row('1')['done'], isTrue);
  });

  onServer('the same product added by two people is one row', () async {
    final sl = await open();
    server.offline = true;
    await sl.addItem('מוצר 1', code: '1', qty: 2);
    server.edit((r) => r.add(_row('x', '1')));
    server.offline = false;
    await sl.pull();
    expect(server.row('1')['qty'], 2);
    expect(sl.items, hasLength(1));
  });

  onServer('a write whose answer was lost is not applied twice', () async {
    server.edit((r) => r.add(_row('m', '1')));
    final sl = await open();
    server.loseNextWriteResponse = true;
    await sl.addItem('מוצר 1', code: '1');
    await sl.pull();
    await sl.pull();
    expect(server.row('1')['qty'], 2);
    server.loseNextWriteResponse = true;
    await sl.addItem('לחם', code: '2');
    await sl.pull();
    await sl.pull();
    expect(server.rows, hasLength(2));
    expect(sl.items, hasLength(2));
  });

  onServer('a change made while another is being sent is sent too', () async {
    server.edit((r) => r.addAll([_row('m', '1'), _row('b', '2')]));
    final sl = await open();
    server.beforeWrite = () => sl.toggleDone('b');
    await sl.toggleDone('m');
    await sl.pull();
    expect(server.rows!.map((r) => r['done']), [true, true]);
    expect(sl.items.map((i) => i.done), [true, true]);
  });

  onServer('two phones writing at the same moment both land', () async {
    server.edit((r) => r.add(_row('m', '1')));
    final sl = await open();
    server.beforeWrite = () => server.edit((r) => r.add(_row('x', '7')));
    await sl.toggleDone('m');
    await sl.pull();
    expect(server.rows!.map((r) => r['code']), ['1', '7']);
    expect(server.row('1')['done'], isTrue);
  });

  onServer('nothing changed here: the family list is shown and nothing is written', () async {
    server.edit((r) => r.add(_row('m', '1')));
    var sl = await open();
    server.edit((r) => r.add(_row('b', '2')));
    sl = await open();
    expect(sl.items, hasLength(2));
    expect(server.writes, 0);
  });

  onServer('restoring a backup does not roll back the family list', () async {
    server.edit((r) => r.addAll([_row('m', '1'), _row('b', '2')]));
    final sl = ShoppingList.instance;
    await sl.load();
    await sl.pull();
    final settings = Settings();
    await restoreBackup({
      'shoppingList': jsonEncode([_row('old', '8')])
    }, settings);
    await sl.pull();
    expect(server.rows!.map((r) => r['code']), ['1', '2']);
    expect(sl.items.map((i) => i.code), ['1', '2']);
  });

  onServer('a household without a document gets the whole list back', () async {
    server.edit((r) => r.addAll([_row('m', '1'), _row('b', '2')]));
    final sl = await open();
    server.rows = null;
    await sl.toggleDone('m');
    await sl.pull();
    expect(server.rows, hasLength(2));
    expect(sl.items, hasLength(2));
  });

  onServer('leaving the household keeps the list and forgets the sync state', () async {
    server.edit((r) => r.add(_row('m', '1')));
    final sl = await open();
    server.offline = true;
    await sl.toggleDone('m');
    await sl.leaveHousehold();
    expect(item(sl, '1').done, isTrue);
    final p = await SharedPreferences.getInstance();
    expect(p.containsKey('listBase'), isFalse);
  });

  onServer('no stored sync copy: an old list on this phone never rolls back the family list', () async {
    for (final base in [null, '[{"id":', '[{"bad":1}]']) {
      SharedPreferences.setMockInitialValues({
        'household': _code,
        'shoppingList': jsonEncode([_row('m', '1'), _row('b', '2')]),
        if (base != null) 'listBase': base,
      });
      server.rows = [_row('m', '1', qty: 5)];
      final sl = await open();
      expect(server.writes, 0);
      expect(item(sl, '1').qty, 5);
      expect(sl.items, hasLength(1));
    }
  });

  onServer('undo after a write whose answer was lost', () async {
    server.edit((r) => r.addAll([_row('m', '1', done: true), _row('b', '2', done: true), _row('e', '3')]));
    final sl = await open();
    final cart = sl.items.where((i) => i.done).toList();
    server.loseNextWriteResponse = true;
    await sl.clearDone();
    await sl.pull();
    expect(server.rows, hasLength(1));
    server.offline = true; // the undo itself has no reception either
    for (final i in cart) {
      await sl.restore(i);
    }
    server.offline = false;
    await sl.pull();
    expect(server.rows, hasLength(3));
    expect(sl.items, hasLength(3));

    server.loseNextWriteResponse = true;
    await sl.toggleDone('e');
    await sl.pull();
    await sl.toggleDone('e');
    await sl.pull();
    expect(server.row('3')['done'], isFalse);
    expect(item(sl, '3').done, isFalse);
  });

  onServer('leaving and joining again takes the family list', () async {
    server.edit((r) => r.add(_row('m', '1')));
    final sl = await open();
    await sl.leaveHousehold();
    server.edit((r) => r[0]['qty'] = 5);
    await sl.joinHousehold(_code);
    sl.stopPolling();
    expect(server.row('1')['qty'], 5);
    expect(item(sl, '1').qty, 5);
  });

  onServer('leaving while a change is being sent stays left', () async {
    server.edit((r) => r.addAll([_row('m', '1'), _row('b', '2')]));
    final sl = await open();
    server.beforeWrite = () {
      server.edit((r) => r.removeAt(1));
      sl.leaveHousehold();
    };
    await sl.toggleDone('m');
    await sl.pull();
    expect(sl.household, isNull);
    expect(sl.items, hasLength(2));
    expect((await SharedPreferences.getInstance()).containsKey('listBase'), isFalse);
  });

  onServer('a list replaced while a change is being sent does not reach the family', () async {
    server.edit((r) => r.addAll([_row('m', '1'), _row('b', '2')]));
    final sl = await open();
    Future<void>? reload;
    server.beforeWrite = () {
      reload = () async {
        final p = await SharedPreferences.getInstance();
        for (final k in ['shoppingList', 'listBase']) {
          await p.setString(k, jsonEncode([_row('old', '8')]));
        }
        await sl.load();
      }();
    };
    await sl.toggleDone('m');
    await sl.pull();
    await reload;
    await sl.pull();
    expect(server.rows!.map((r) => r['code']), ['1', '2']);
    expect(sl.items.map((i) => i.code), ['1', '2']);
  });

  onServer('joining adds my list to the family list', () async {
    SharedPreferences.setMockInitialValues({});
    server.edit((r) => r.add(_row('m', '1')));
    final sl = ShoppingList();
    await sl.load();
    await sl.addItem('לחם', code: '2');
    await sl.joinHousehold(_code);
    await sl.pull();
    sl.stopPolling();
    expect(server.rows!.map((r) => r['code']), ['1', '2']);
    expect(sl.items, hasLength(2));
  });
}
