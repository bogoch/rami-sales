import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/list_changes.dart';
import 'package:rami_sales/not_on_shelf.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Two phones added the same product before seeing each other's row, and this one changes its row while the write
/// that makes them one is on its way.

const _code = 'abcdefgh2345';

Map<String, dynamic> _row(String id, {int qty = 1, bool done = false, String note = '', double? kg}) => {
      'id': id, 'name': 'חלב', 'code': '1', 'qty': qty, 'done': done, 'by': id, 'ts': 1000, //
      if (note.isNotEmpty) 'note': note, if (kg != null) 'kg': kg, 'added': 1000,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// [change] runs while the first write waits. [lost]: it lands, but the answer never arrives.
  /// Returns what both sides have in the end, as "qty" of open rows, "qty✓" of rows in the cart.
  Future<(ShoppingList, List<ListChanges>)> play(
      {List<Map<String, dynamic>> base = const [],
      required List<Map<String, dynamic>> mine,
      required List<Map<String, dynamic>> theirs,
      required Future<void> Function(ShoppingList sl) change,
      bool lost = false}) async {
    var rows = theirs;
    var version = 1, writes = 0;
    final writing = Completer<void>(), answer = Completer<void>();
    late ShoppingList sl;
    final news = <ListChanges>[];
    await http.runWithClient(() async {
      SharedPreferences.setMockInitialValues(
          {'household': _code, 'listBase': jsonEncode(base), 'shoppingList': jsonEncode(mine)});
      sl = ShoppingList()..fromOthers.listen(news.add);
      await sl.load();
      await writing.future;
      await change(sl);
      answer.complete();
      for (var k = 0; k < 3; k++) {
        await sl.pull();
      }
      expect(jsonEncode(sl.items), jsonEncode(rows), reason: 'both sides have the same list');
      expect({for (final i in sl.items) i.id}, hasLength(sl.items.length));
      final sent = writes;
      await sl.pull();
      expect(writes, sent, reason: 'nothing left to send');
    }, () => MockClient((req) async {
          if (req.method == 'GET') {
            final data = {'stringValue': jsonEncode(rows)};
            return http.Response.bytes(
                utf8.encode(jsonEncode({'fields': {'data': data}, 'updateTime': 'v$version'})), 200);
          }
          final first = writes++ == 0;
          if (first) {
            writing.complete();
            await answer.future;
          }
          rows = (jsonDecode(jsonDecode(req.body)['fields']['data']['stringValue'] as String) as List).cast();
          version++;
          if (first && lost) throw http.ClientException('no answer');
          return http.Response(jsonEncode({'updateTime': 'v$version'}), 200);
        }));
    return (sl, news);
  }

  List<String> amounts(ShoppingList sl) => [for (final i in sl.items) '${i.kg ?? i.qty}${i.done ? '✓' : ''}'];

  for (final lost in [false, true]) {
    group(lost ? 'the answer is lost' : 'the answer arrives', () {
      Future<(ShoppingList, List<ListChanges>)> joined(Future<void> Function(ShoppingList sl) change,
              {int mine = 1, int theirs = 1, String myNote = '', String note = ''}) =>
          play(
              mine: [_row('mine', qty: mine, note: myNote)],
              theirs: [_row('partner', qty: theirs, note: note)],
              change: change,
              lost: lost);

      test('a tick stays, and is not told as the partner finishing', () async {
        final (sl, news) = await joined((sl) => sl.setDone('mine', true));
        expect(amounts(sl), ['1✓']);
        expect(news.where((n) => !n.isEmpty), isEmpty);
      });

      test('a tick when the partner asked for more: only what is missing stays open', () async {
        final (sl, _) = await joined((sl) => sl.setDone('mine', true), theirs: 3);
        expect(amounts(sl), ['1✓', '2']);
      });

      test('a tick when more was asked for here', () async {
        final (sl, _) = await joined((sl) => sl.setDone('mine', true), mine: 3);
        expect(amounts(sl), ['3✓']);
      });

      test('a new quantity: still the larger of the two', () async {
        expect(amounts((await joined((sl) => sl.setQty('mine', 3))).$1), ['3']);
        expect(amounts((await joined((sl) => sl.setQty('mine', 3), theirs: 2)).$1), ['3']);
        expect(amounts((await joined((sl) => sl.setQty('mine', 1), mine: 3)).$1), ['1']);
        expect(amounts((await joined((sl) => sl.setQty('mine', 1), mine: 3, theirs: 2)).$1), ['2']);
      });

      test('a note is kept, and never replaces what the partner wrote', () async {
        expect((await joined((sl) => sl.setNote('mine', 'תנובה'))).$1.items.single.note, 'תנובה');
        expect((await joined((sl) => sl.setNote('mine', ''), myNote: '3%')).$1.items.single.note, '');
        expect((await joined((sl) => sl.setNote('mine', 'תנובה'), note: '1%')).$1.items.single.note, '1%');
      });

      test('a not-on-shelf mark is kept next to the partner\'s note', () async {
        final (sl, _) = await joined((sl) => sl.setNotOnShelf('mine', true), note: '1%');
        expect(isNotOnShelf(sl.items.single.note, DateTime.now()), isTrue);
        expect(clearNotOnShelf(sl.items.single.note), '1%');
      });

      test('a row removed here leaves exactly what the partner asked for', () async {
        final (sl, news) = await joined((sl) => sl.remove('mine'), mine: 3, theirs: 1, myNote: 'תנובה');
        expect(amounts(sl), ['1']);
        expect(sl.items.single.note, '');
        expect(news.where((n) => !n.isEmpty), isEmpty);
      });

      test('a replacement stays one row', () async {
        final (sl, _) = await joined((sl) => sl.replaceItem('mine', 'חלב אחר', '2', weighted: false));
        expect(sl.items.map((i) => (i.name, i.code, i.qty)), [('חלב אחר', '2', 1)]);
      });

      // the partner bought or removed the row while more was asked for here: what is missing is a row of its own
      Future<List<String>> more(Future<void> Function(ShoppingList sl) change,
              {List<Map<String, dynamic>> theirs = const [], double? had, double? want}) async =>
          amounts((await play(
                  base: [_row('a', kg: had)],
                  mine: [_row('a', qty: want == null ? 3 : 1, kg: want)],
                  theirs: theirs,
                  change: change,
                  lost: lost))
              .$1);

      test('more of a row the partner removed', () async {
        expect(await more((sl) => sl.setDone('a', true)), ['2✓']);
        expect(await more((sl) => sl.remove('a')), isEmpty);
        expect(await more((sl) => sl.setQty('a', 4)), ['3']);
        expect(await more((sl) => sl.setQty('a', 2)), ['1']);
        expect(await more((sl) => sl.setQty('a', 1)), isEmpty);
        expect(await more((sl) => sl.setNote('a', 'תנובה')), ['2']);
      });

      test('more of a row the partner bought', () async {
        final bought = [_row('a', done: true)];
        expect(await more((sl) => sl.setDone('a', true), theirs: bought), ['1✓', '2✓']);
        expect(await more((sl) => sl.remove('a'), theirs: bought), isEmpty);
        expect(await more((sl) => sl.setQty('a', 4), theirs: bought), ['1✓', '3']);
        expect(await more((sl) => sl.setQty('a', 1), theirs: bought), ['1✓']);
      });

      test('more again of a row the partner bought a part of', () async {
        // 4 were synced, the partner took 1 and the other 3 stay open; 6 are asked for here, so 5 are missing
        Future<List<String>> again(Future<void> Function(ShoppingList sl) change) async => amounts((await play(
                base: [_row('a', qty: 4)],
                mine: [_row('a', qty: 6)],
                theirs: [_row('a', done: true), _row('a-x-4', qty: 3)],
                change: change,
                lost: lost))
            .$1);
        expect(await again((sl) => sl.setNote('a', 'תנובה')), ['1✓', '5']);
        expect(await again((sl) => sl.setQty('a', 8)), ['1✓', '7']);
        expect(await again((sl) => sl.setQty('a', 5)), ['1✓', '4']);
        expect(await again((sl) => sl.setDone('a', true)), ['1✓', '5✓']);
        expect(await again((sl) => sl.remove('a')), isEmpty);
      });

      test('more of a weighed row the partner removed', () async {
        expect(await more((sl) => sl.setDone('a', true), had: 1, want: 1.5), ['0.5✓']);
        expect(await more((sl) => sl.setKg('a', 2), had: 1, want: 1.5), ['1.0']);
        expect(await more((sl) => sl.setKg('a', 1), had: 1, want: 1.5), isEmpty);
      });
    });
  }
}
