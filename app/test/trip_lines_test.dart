import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/backup.dart';
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final at = DateTime(2026, 12, 19, 10);

  test('Trip JSON keeps its lines, and old trips without lines still read', () {
    final old = Trip(at, 85, 4, 12).toJson();
    expect(old.containsKey('items'), isFalse); // old shape unchanged
    expect(Trip.fromJson(old).lines, isEmpty);

    final t = Trip(at, 85, 4, 3, paid: 90, lines: const [
      TripLine('חלב 3%', code: '729000001', qty: 2, cost: 13.8),
      TripLine('עגבניות', code: '729000002', kg: 1.2, cost: 9.48),
      TripLine('לחם שיפון'),
    ]);
    final back = Trip.fromJson(jsonDecode(jsonEncode(t.toJson())) as Map<String, dynamic>);
    expect(back.lines, hasLength(3));
    expect(back.lines[0].qty, 2);
    expect(back.lines[0].cost, 13.8);
    expect(back.lines[1].kg, 1.2);
    expect(back.lines[2].code, isNull);
    expect(back.lines[2].cost, isNull);
    expect(back.paid, 90);
    // setting the paid amount keeps the lines
    expect(back.withPaid(100).lines, hasLength(3));
    // compact: defaults are left out
    expect((t.toJson()['items'] as List)[2], {'n': 'לחם שיפון'});
  });

  test('lines are capped and unreadable lines are skipped, not fatal', () {
    final many = Trip(at, 1, 0, 120, lines: [for (var i = 0; i < 120; i++) TripLine('פריט $i')]);
    expect((many.toJson()['items'] as List), hasLength(Trip.maxLines));
    final j = Trip(at, 85, 0, 3).toJson()
      ..['items'] = [
        {'n': 'חלב'},
        {'c': '123'}, // no name
        'junk',
        {'n': 'ביצים', 'q': 'x', 'kg': -1},
      ];
    final t = Trip.fromJson(j);
    expect(t.lines.map((l) => l.name), ['חלב', 'ביצים']);
    expect(t.lines[1].qty, 1);
    expect(t.lines[1].kg, isNull);
    expect(Trip.fromJson(Trip(at, 85, 0, 3).toJson()..['items'] = 'nope').lines, isEmpty);
  });

  test('backup accepts trips with lines', () {
    final trips = jsonEncode([
      Trip(at, 85, 0, 3).toJson(),
      Trip(at, 85, 0, 3, lines: const [TripLine('חלב', code: '1', qty: 2)]).toJson(),
    ]);
    final v = decodeBackup(encodeBackup({'trips': trips}, at));
    expect(v['trips'], trips);
    expect(Trip.fromJson((jsonDecode(v['trips'] as String) as List)[1] as Map<String, dynamic>).lines.single.qty, 2);
  });

  test('adding a past trip merges with the list without doubling', () async {
    SharedPreferences.setMockInitialValues({});
    final sl = ShoppingList();
    await sl.load();
    await sl.addItem('חלב 3%', code: '1', qty: 1);
    await sl.addItem('לחם');
    await sl.addItem('שמנת', code: '9');
    await sl.toggleDone(sl.items.firstWhere((i) => i.code == '9').id); // in the cart: "we have it"

    final ids = await sl.addTripLines(const [
      TripLine('חלב 3%', code: '1', qty: 3), // already open: left as is
      TripLine('לחם'), // free text already open
      TripLine('שמנת', code: '9', qty: 2), // ticked in the cart: not added
      TripLine('עגבניות', code: '2', kg: 1.5),
      TripLine('עגבניות', code: '2', kg: 1.5), // twice in the trip: once
      TripLine('גבינה', code: '3', qty: 2),
    ]);
    expect(ids, hasLength(2));
    final open = sl.items.where((i) => !i.done).toList();
    expect(open.firstWhere((i) => i.code == '1').qty, 1);
    expect(open.where((i) => i.name == 'לחם'), hasLength(1));
    expect(open.firstWhere((i) => i.code == '2').kg, 1.5);
    expect(open.firstWhere((i) => i.code == '3').qty, 2);
    expect(open, hasLength(4));
    expect(sl.items.where((i) => i.code == '9'), hasLength(1));
    // a second tap adds nothing
    expect(await sl.addTripLines(const [TripLine('גבינה', code: '3')]), isEmpty);
    // undo removes exactly the rows that were added
    await sl.removeAll(ids);
    expect(sl.items.where((i) => !i.done).map((i) => i.name), unorderedEquals(['חלב 3%', 'לחם']));
  });

  test('a name with invisible direction marks is the same product', () async {
    SharedPreferences.setMockInitialValues({});
    final sl = ShoppingList();
    await sl.load();
    await sl.addItem('\u200fלחם');
    expect(tripLinesToAdd(sl.items, const [TripLine('\u200fלחם'), TripLine('לחם\u200e')]), isEmpty);
    expect(await sl.addTripLines(const [TripLine('\u202bגבינה'), TripLine('גבינה')]), hasLength(1));
    expect(sl.isOpen('גבינה', null), isTrue);
  });

  test('lastWithLines picks the newest trip that kept its lines', () {
    final b = Budget()
      ..trips = [
        Trip(DateTime(2026, 12, 1), 10, 0, 1, lines: const [TripLine('א')]),
        Trip(DateTime(2026, 12, 10), 10, 0, 1, lines: const [TripLine('ב')]),
        Trip(DateTime(2026, 12, 15), 10, 0, 1), // older app version: no lines
      ];
    expect(b.lastWithLines!.lines.single.name, 'ב');
    expect(Budget().lastWithLines, isNull);
  });

  test('only the newest 30 trips keep their lines when saved', () async {
    SharedPreferences.setMockInitialValues({});
    final b = Budget();
    await b.load();
    final now = DateTime.now();
    for (var i = 0; i < 35; i++) {
      await b.addTrip(Trip(now.subtract(Duration(days: i)), 10.0 + i, 1, 2,
          paid: i == 34 ? 50 : null, lines: [TripLine('פריט $i')]));
    }
    final p = await SharedPreferences.getInstance();
    final saved = [for (final j in jsonDecode(p.getString('trips')!) as List) Trip.fromJson(j as Map<String, dynamic>)];
    expect(saved, hasLength(35));
    saved.sort((a, c) => c.at.compareTo(a.at));
    expect(saved.take(30).every((t) => t.lines.isNotEmpty), isTrue);
    expect(saved.skip(30).every((t) => t.lines.isEmpty), isTrue);
    // the totals of the older ones are kept
    expect(saved.last.total, 44);
    expect(saved.last.items, 2);
    expect(saved.last.paid, 50);
    expect(b.lastWithLines!.lines.single.name, 'פריט 0');
  });
}
