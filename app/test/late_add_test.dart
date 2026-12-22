import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/shopping.dart';

/// More of a product was asked for on one phone while another one bought it or took it off the list.

ListItem _i(String id, {String? code = 'c', int qty = 1, bool done = false, double? kg, int ts = 1000, String note = ''}) =>
    ListItem(id: id, name: 'חלב', code: code, qty: qty, done: done, kg: kg, ts: ts, added: 1000, note: note);

List<ListItem> _copy(List<ListItem> l) =>
    [for (final i in l) ListItem.fromJson(jsonDecode(jsonEncode(i.toJson())) as Map<String, dynamic>)];
String _json(List<ListItem> l) => jsonEncode(l);

/// "qty" of each row, with ✓ when it is in the cart.
List<String> _show(List<ListItem> l) => [for (final i in l) '${i.kg ?? i.qty}${i.done ? '✓' : ''}'];

/// Merges, and checks that sending the same change again (its answer was lost) changes nothing.
List<ListItem> _merge(List<ListItem> base, List<ListItem> local, List<ListItem> remote) {
  final once = mergeLists(base, local, remote);
  expect(_json(mergeLists(base, local, _copy(once))), _json(once), reason: 'repeating the merge');
  expect({for (final i in once) i.id}, hasLength(once.length), reason: 'ids are unique');
  return once;
}

void main() {
  final base = [_i('m')];

  group('added here', () {
    final local = [_i('m', qty: 2, ts: 5000)];

    test('and bought there: what is still needed is an open row', () {
      final out = _merge(base, local, [_i('m', done: true, ts: 3000)]);
      expect(_show(out), ['1✓', '1']);
      expect(out.last.code, 'c');
    });

    test('and bought and cleared there', () => expect(_show(_merge(base, local, [])), ['1']));

    test('bought there with the same or a larger quantity: nothing more is needed', () {
      expect(_show(_merge(base, local, [_i('m', qty: 2, done: true)])), ['2✓']);
    });

    test('and added there again as a new row: one open row, as for any product added by two people', () {
      expect(_show(_merge(base, [_i('m', qty: 3, ts: 5000)], [_i('m', done: true), _i('n')])), ['1✓', '2']);
    });

    test('and ticked here too: it was all bought', () {
      expect(_show(_merge(base, [_i('m', qty: 2, done: true)], [_i('m', done: true)])), ['2✓']);
    });

    test('the partner changed or bought the extra row since: a repeat leaves it', () {
      final once = mergeLists(base, local, [_i('m', done: true)]);
      for (final change in <void Function(ListItem)>[(i) => i.qty = 5, (i) => i.done = true]) {
        final now = _copy(once);
        change(now.last);
        expect(_json(mergeLists(base, local, now)), _json(now));
      }
    });

    test('a note goes with it', () {
      final out = _merge(base, [_i('m', qty: 2, note: '3%')], [_i('m', done: true)]);
      expect(out.last.note, '3%');
    });
  });

  test('a row nobody asked more of is gone when removed there', () {
    expect(_merge(base, _copy(base), []), isEmpty);
    expect(_merge(base, [_i('m', note: 'x')], []), isEmpty);
    expect(_merge([_i('m', qty: 3)], [_i('m', qty: 2)], []), isEmpty);
    expect(_merge([_i('m', done: true)], [_i('m', done: true, qty: 2)], []), isEmpty);
  });

  group('added there, and it got there first', () {
    final remote = [_i('m', qty: 3, ts: 5000)];

    test('bought here', () => expect(_show(_merge(base, [_i('m', done: true)], remote)), ['1✓', '2']));
    test('bought and cleared here', () => expect(_show(_merge(base, [], remote)), ['2']));
    test('more was bought here too', () => expect(_show(_merge(base, [_i('m', qty: 3, done: true)], remote)), ['3✓']));

    test('the phone that added it did not hear back, and sends again: no second row', () {
      for (final buyer in [<ListItem>[_i('m', done: true)], <ListItem>[]]) {
        final after = mergeLists(base, buyer, remote);
        expect(_json(mergeLists(base, remote, _copy(after))), _json(after));
      }
    });
  });

  test('two phones each added one, a third bought the row: one open row', () {
    final bought = [_i('m', done: true)];
    final a = _merge(base, [_i('m', qty: 2, ts: 5000)], bought);
    final b = _merge(base, [_i('m', qty: 3, ts: 6000)], a);
    expect(_show(b), ['1✓', '2']);
  });

  test('added again after the first extra was bought: it is needed again', () {
    final a = mergeLists(base, [_i('m', qty: 2, ts: 5000)], [_i('m', done: true)]);
    a.last.done = true;
    expect(_show(_merge(base, [_i('m', qty: 2, ts: 6000)], a)), ['1✓', '1✓', '1']);
  });

  test('two people raise the same row: the larger one, whoever syncs last', () {
    final (two, four) = ([_i('m', qty: 2)], [_i('m', qty: 4)]);
    expect(_show(_merge(base, two, four)), ['4']);
    expect(_show(_merge(base, four, two)), ['4']);
  });

  test('by weight: the missing weight', () {
    final kg = [_i('m', kg: 1)];
    expect(_show(_merge(kg, [_i('m', kg: 1.3)], [_i('m', kg: 1, done: true)])), ['1.0✓', '0.3']);
    expect(_show(_merge(kg, [_i('m', kg: 1.3)], [])), ['0.3']);
    expect(_show(_merge(kg, [_i('m', kg: 1, done: true)], [_i('m', kg: 1.5)])), ['1.0✓', '0.5']);
    // added from a deal on another tab: that raises the count, not the weight
    expect(_show(_merge(kg, [_i('m', kg: 1, qty: 2)], [])), ['1']);
  });

  test('a row added here, its answer lost, then raised here and bought there', () {
    expect(_show(_merge([], [_i('m', qty: 3, ts: 2000)], [_i('m', done: true, ts: 3000)])), ['1✓', '2']);
  });

  test('a row added here, its answer lost, then raised there', () {
    final theirs = [_i('m', qty: 2, ts: 3000)];
    expect(_show(_merge([], [_i('m', ts: 4000)], theirs)), ['2']);
    expect(_show(_merge([], [_i('m', ts: 4000, done: true)], theirs)), ['1✓', '1']);
  });

  test('added while a write was on its way: on top of what that write already moved to an open row', () {
    final sent = [_i('m', qty: 2, ts: 5000)];
    final merged = mergeLists(base, sent, [_i('m', done: true)]);
    final out = mergeLists(sent, [_i('m', qty: 3, ts: 6000)], merged, onTop: true);
    expect(_show(out), ['1✓', '2']);
  });
}
