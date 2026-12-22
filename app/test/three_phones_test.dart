import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Three phones on one list with bad reception, played at random. The seeds are fixed, so a failure can be repeated.

const _code = 'abcdefgh2345';

Map<String, dynamic> _row(String id, String code, {int qty = 1, bool done = false}) =>
    {'id': id, 'name': 'מוצר $code', 'code': code, 'qty': qty, 'done': done, 'by': '', 'ts': 1000, 'added': 1000};

class _Server {
  final Random rnd;
  List<Map<String, dynamic>> rows;
  int version = 1, writes = 0;
  double trouble = 0; // how often a request or its answer gets lost
  _Server(this.rnd, this.rows);

  Future<http.Response> handle(http.Request req, _Phone from) async {
    Future<void> wait() async {
      for (var k = rnd.nextInt(3); k > 0; k--) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    void maybeLost() {
      if (from.offline || rnd.nextDouble() < trouble) throw http.ClientException('no reception');
    }

    await wait();
    maybeLost();
    if (req.method == 'GET') {
      final body = jsonEncode({
        'fields': {
          'data': {'stringValue': jsonEncode(rows)}
        },
        'updateTime': 'v$version',
      });
      await wait();
      return http.Response.bytes(utf8.encode(body), 200);
    }
    if (req.url.queryParameters['currentDocument.updateTime'] != 'v$version') return http.Response('{}', 400);
    final data = (jsonDecode(req.body) as Map)['fields']['data']['stringValue'] as String;
    rows = (jsonDecode(data) as List).cast<Map<String, dynamic>>();
    final time = 'v${++version}';
    writes++;
    await wait();
    maybeLost(); // it landed, but the phone never hears
    return http.Response(jsonEncode({'updateTime': time}), 200);
  }
}

class _Phone {
  final _Server server;
  bool offline = false;
  late ShoppingList sl;
  late SharedPreferences _store; // each phone has its own copy of what is stored
  _Phone(this.server);

  Future<void> _open(Map<String, Object> stored) async {
    SharedPreferences.setMockInitialValues(stored);
    _store = await SharedPreferences.getInstance();
    sl = ShoppingList();
    await sl.load();
  }

  Future<void> start() => _open({'household': _code});

  /// The app was closed and opened again.
  Future<void> restart() => _open({for (final k in _store.getKeys()) k: _store.get(k)!});

  ListItem? first(String code, {bool done = false}) =>
      sl.items.where((i) => i.code == code && i.done == done).firstOrNull;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> play(int seed, List<Map<String, dynamic>> rows,
      Future<void> Function(Random rnd, _Server server, List<_Phone> phones) body) async {
    final rnd = Random(seed);
    final server = _Server(rnd, rows);
    final phones = [for (var k = 0; k < 3; k++) _Phone(server)];
    await body(rnd, server, phones);
  }

  /// Runs [f] as phone [p]: its requests go over its own connection.
  Future<T> on<T>(_Phone p, Future<T> Function() f) =>
      http.runWithClient(f, () => MockClient((req) => p.server.handle(req, p)));

  /// Reception is back for everyone: all phones end up with the family's list, and then nothing is written.
  Future<void> settle(_Server server, List<_Phone> phones, String why) async {
    server.trouble = 0;
    for (final p in phones) {
      p.offline = false;
    }
    for (var round = 0; round < 3; round++) {
      for (final p in phones) {
        await on(p, p.sl.pull); // joins one still running
        await on(p, p.sl.pull);
      }
    }
    final family = jsonEncode(server.rows);
    for (final p in phones) {
      expect(jsonEncode(p.sl.items), family, reason: why);
      expect(p.sl.syncError, isNull, reason: why);
    }
    expect({for (final r in server.rows) r['id']}, hasLength(server.rows.length), reason: '$why: ids are unique');
    final writes = server.writes;
    for (final p in phones) {
      await on(p, p.restart);
      await on(p, p.sl.pull);
    }
    expect(server.writes, writes, reason: '$why: nothing left to send');
    expect(jsonEncode(server.rows), family, reason: why);
  }

  test('anything at any moment: everyone ends up with the same list', () async {
    for (var seed = 0; seed < 25; seed++) {
      await play(seed, [_row('a', '1'), _row('b', '2', qty: 2), _row('c', '3', done: true)], (rnd, server, phones) async {
        for (final p in phones) {
          await on(p, p.start);
        }
        server.trouble = 0.25;
        for (var step = 0; step < 40; step++) {
          final p = phones[rnd.nextInt(3)];
          final code = '${1 + rnd.nextInt(4)}';
          final sl = p.sl;
          await on(p, () async {
            switch (rnd.nextInt(10)) {
              case 0:
                p.offline = !p.offline;
              case 1:
                await p.restart();
              case 2 || 3:
                await sl.addItem('מוצר $code', code: code, qty: 1 + rnd.nextInt(2));
              case 4 || 5:
                if (p.first(code) case final i?) await sl.setDone(i.id, true);
              case 6:
                if (p.first(code, done: true) case final i?) await sl.setDone(i.id, false);
              case 7:
                await sl.removeDone([for (final i in sl.items) i.id]);
              case 8:
                if (p.first(code) case final i?) await sl.setQty(i.id, rnd.nextInt(4));
              default:
                await sl.pull();
            }
          });
        }
        await settle(server, phones, 'seed $seed');
      });
    }
  });

  test('no add is lost or doubled, whoever bought or removed the row meanwhile', () async {
    for (var seed = 0; seed < 60; seed++) {
      final setup = Random(seed);
      const codes = ['1', '2', '3'];
      final had = {for (final c in codes) c: setup.nextInt(3)}; // 0 = not on the list
      await play(seed, [for (final c in codes) if (had[c]! > 0) _row('r$c', c, qty: had[c]!)],
          (rnd, server, phones) async {
        for (final p in phones) {
          await on(p, p.start);
          await on(p, p.sl.pull);
          p.offline = true;
        }
        final asked = {for (final c in codes) c: 0}; // the most one phone added and didn't pick up
        final extra = {for (final c in codes) c: 0}; // the most one phone added and bought itself
        final bought = <String>{};
        for (final p in phones) {
          for (final c in codes) {
            final add = rnd.nextInt(3), take = rnd.nextInt(5);
            Future<void> buy() async {
              final i = p.first(c);
              if (i == null) return;
              if (take > 1) await p.sl.setDone(i.id, true);
              if (take > 2) await p.sl.remove(i.id);
              if (had[c]! > 0) bought.add(c);
            }

            Future<void> ask() async {
              if (add > 0) await p.sl.addItem('מוצר $c', code: c, qty: add);
            }

            await on(p, () async {
              final after = rnd.nextBool(); // the add comes after buying: a row of its own
              if (take < 2) {
                await ask();
                asked[c] = max(asked[c]!, add);
              } else if (after) {
                await buy();
                await ask();
                asked[c] = max(asked[c]!, add);
              } else {
                await ask();
                await buy();
                extra[c] = max(extra[c]!, add);
              }
            });
          }
        }
        // back in reception one by one, answers still get lost and apps closed
        server.trouble = 0.3;
        for (var step = 0; step < 12; step++) {
          final p = phones[rnd.nextInt(3)];
          p.offline = false;
          if (rnd.nextInt(4) == 0) await on(p, p.restart);
          final running = on(p, p.sl.pull);
          if (rnd.nextBool()) await running;
        }
        await settle(server, phones, 'seed $seed');
        for (final c in codes) {
          final open = server.rows.where((r) => r['code'] == c && r['done'] != true).fold(0, (n, r) => n + (r['qty'] as int));
          final why = 'seed $seed product $c: had ${had[c]}, asked ${asked[c]}, bought $bought: ${server.rows}';
          final before = bought.contains(c) ? 0 : had[c]!;
          expect(open, greaterThanOrEqualTo(before + max(0, asked[c]! - extra[c]!)), reason: 'lost, $why');
          expect(open, lessThanOrEqualTo(before + asked[c]!), reason: 'doubled, $why');
        }
      });
    }
  });

  test('sending the same change again changes nothing', () {
    for (var seed = 0; seed < 1500; seed++) {
      final rnd = Random(seed);
      ListItem change(ListItem i) => ListItem.fromJson({
            ...i.toJson(),
            if (rnd.nextBool()) 'qty': 1 + rnd.nextInt(4),
            if (rnd.nextInt(3) == 0) 'done': rnd.nextBool(),
            if (rnd.nextInt(4) == 0) 'kg': rnd.nextInt(3) / 2,
            'ts': 1000 + rnd.nextInt(5),
          });
      final base = [for (var k = 0; k < 4; k++) change(ListItem.fromJson(_row('r$k', '${k % 3}')))];
      List<ListItem> side(String name) => [
            for (final i in base)
              if (rnd.nextInt(4) > 0) change(i),
            for (var k = 0; k < 3; k++)
              if (rnd.nextInt(3) == 0) change(ListItem.fromJson(_row('$name$k', '$k'))),
          ];
      final local = side('l');
      final remote = [
        ...side('t'),
        // what was missing of a row bought meanwhile, already sent
        for (var k = 0; k < 4; k++)
          if (rnd.nextInt(3) == 0) change(ListItem.fromJson(_row('r$k-x', '${k % 3}'))),
      ];
      final once = mergeLists(base, local, remote);
      final again = mergeLists(base, local, [for (final i in once) ListItem.fromJson(i.toJson())]);
      expect(jsonEncode(again), jsonEncode(once), reason: 'seed $seed');
      expect({for (final i in once) i.id}, hasLength(once.length), reason: 'seed $seed');
    }
  });
}
