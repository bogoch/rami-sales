import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _code = 'abcdefgh2345';

/// The household document behind a connection that can hang: requests wait for [hold], then fail or go through.
class _Server {
  List<Map<String, dynamic>> rows = [];
  int version = 1;
  Completer<void>? hold;
  bool offline = false;

  Future<http.Response> handle(http.Request req) async {
    await hold?.future;
    if (offline) throw http.ClientException('no reception');
    if (req.method == 'GET') {
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'fields': {
              'data': {'stringValue': jsonEncode(rows)}
            },
            'updateTime': 'v$version',
          })),
          200);
    }
    if (req.url.queryParameters['currentDocument.updateTime'] != 'v$version') return http.Response('{}', 400);
    final data = (jsonDecode(req.body) as Map)['fields']['data']['stringValue'] as String;
    rows = (jsonDecode(data) as List).cast<Map<String, dynamic>>();
    version++;
    return http.Response(jsonEncode({'updateTime': 'v$version'}), 200);
  }
}

Map<String, dynamic> _row(String id, {int qty = 1, bool done = false}) =>
    {'id': id, 'name': 'מוצר $id', 'code': id, 'qty': qty, 'done': done, 'by': '', 'ts': 1000, 'added': 1000};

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

  Future<List> stored() async =>
      jsonDecode((await SharedPreferences.getInstance()).getString('shoppingList')!) as List;

  onServer('every change is done once it is saved on the phone, while the network hangs', () async {
    server.rows = [_row('1'), _row('2', done: true), _row('3')];
    final sl = await open();
    server.hold = Completer();
    Future<void> quick(Future<void> f) => f.timeout(const Duration(seconds: 1));

    await quick(sl.addItem('לחם', code: '9'));
    await quick(sl.setDone('1', true));
    final cleared = await sl.removeDone(['1', '2']).timeout(const Duration(seconds: 1));
    expect(cleared, hasLength(2));
    await quick(sl.setQty('3', 4));
    await quick(sl.restore(cleared.last));
    await quick(sl.addItems([(name: 'קפה', code: '8', qty: 1)]));
    expect((await stored()).map((r) => r['code']), ['3', '9', '2', '8']);

    server.hold!.complete();
    server.hold = null;
    await sl.pull();
    expect(server.rows.map((r) => r['code']), unorderedEquals(['3', '9', '2', '8']));
    expect(server.rows.singleWhere((r) => r['code'] == '3')['qty'], 4);
    expect(sl.syncError, isNull);
  });

  onServer('a change that could not be sent says so through syncError', () async {
    final sl = await open();
    server.offline = true;
    await sl.addItem('לחם', code: '9'); // an error escaping the sync behind it would fail this test
    await sl.pull();
    expect(sl.syncError, isNotNull);
    expect(await stored(), hasLength(1));
  });

  onServer('changes in quick succession reach the family as they ended up', () async {
    server.rows = [_row('1')];
    final sl = await open();
    await Future.wait([
      for (var q = 2; q <= 6; q++) sl.setQty('1', q),
      sl.setDone('1', true),
      sl.setDone('1', false),
      sl.addItem('לחם', code: '9'),
    ]);
    expect((await stored()).first, allOf(containsPair('qty', 6), containsPair('done', false)));
    await sl.pull();
    expect(server.rows.map((r) => (r['code'], r['qty'], r['done'])), [('1', 6, false), ('9', 1, false)]);
    expect(jsonEncode(await stored()), jsonEncode(server.rows));
  });

  onServer('polling tells the screens only about a real change', () async {
    server.rows = [_row('1')];
    final sl = await open();
    var told = 0;
    sl.addListener(() => told++);
    final before = sl.lastSync;
    for (var i = 0; i < 5; i++) {
      await sl.pull();
    }
    expect(told, 0);
    expect(sl.lastSync!.isBefore(before!), isFalse);

    server.version++; // written again with nothing different
    await sl.pull();
    expect(told, 0);

    server.rows.add(_row('2'));
    server.version++;
    await sl.pull();
    expect(told, 1);
    expect(sl.items, hasLength(2));

    server.offline = true;
    for (var i = 0; i < 5; i++) {
      await sl.pull();
    }
    final offline = told;
    expect(offline, 3); // the error, then the strip after the second failed poll; nothing on the ones after
    server.offline = false;
    await sl.pull();
    await sl.pull();
    expect(told, offline + 1);
  });
}
