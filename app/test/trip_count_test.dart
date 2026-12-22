import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ShoppingList> fresh() async {
    final sl = ShoppingList();
    await sl.load();
    return sl;
  }

  int count(ShoppingList sl, String code) => sl.bought[code]?.count ?? 0;
  String idOf(ShoppingList sl, String code, {bool done = false}) =>
      sl.items.firstWhere((i) => i.code == code && i.done == done).id;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('tick, untick, tick counts the product once', () async {
    final sl = await fresh();
    await sl.addItem('חלב', code: '1');
    final id = idOf(sl, '1');
    await sl.toggleDone(id);
    expect(count(sl, '1'), 1);
    await sl.toggleDone(id);
    expect(count(sl, '1'), 0, reason: 'a mis-tap that was unticked is taken back');
    expect(sl.bought.containsKey('1'), isFalse);
    await sl.toggleDone(id);
    await sl.toggleDone(id);
    await sl.toggleDone(id);
    expect(count(sl, '1'), 1);
  });

  test('setDone says the wanted state: repeating it changes and counts nothing', () async {
    final sl = await fresh();
    await sl.addItem('חלב', code: '1');
    final id = idOf(sl, '1');
    await sl.setDone(id, false);
    expect(count(sl, '1'), 0);
    await sl.setDone(id, true);
    await sl.setDone(id, true);
    expect(sl.items.single.done, isTrue);
    expect(count(sl, '1'), 1);
    await sl.setDone(id, false);
    await sl.setDone(id, false);
    expect(sl.items.single.done, isFalse);
    expect(count(sl, '1'), 0);
  });

  test('counts saved under a name with direction marks go on under the clean name', () async {
    SharedPreferences.setMockInitialValues({
      'boughtCounts': jsonEncode({
        'name:\u200fלחם': {'name': '\u200fלחם', 'code': null, 'n': 5},
        'name:לחם': {'name': 'לחם', 'code': null, 'n': 2},
        'name:\u200fחלה': {'name': '\u200fחלה', 'code': null, 'n': 1},
        '1': {'name': 'חלב', 'code': '1', 'n': 3},
      }),
    });
    final sl = await fresh();
    expect(sl.bought.map((k, v) => MapEntry(k, v.count)), {'name:לחם': 5, 'name:חלה': 1, '1': 3});
    await sl.addItem('לחם');
    await sl.toggleDone(sl.items.single.id);
    expect(sl.bought['name:לחם']!.count, 6);
  });

  test('untick restores the earlier purchase history', () async {
    final last = DateTime.now().subtract(const Duration(days: 10)).millisecondsSinceEpoch;
    SharedPreferences.setMockInitialValues({
      'boughtCounts': '{"1":{"name":"חלב","code":"1","n":4,"l":$last,"g":7.0}}',
    });
    final sl = await fresh();
    await sl.addItem('חלב', code: '1');
    final id = idOf(sl, '1');
    await sl.toggleDone(id);
    expect(count(sl, '1'), 5);
    await sl.toggleDone(id);
    expect(count(sl, '1'), 4);
    expect(sl.bought['1']!.last, last);
    expect(sl.bought['1']!.gap, 7.0);
  });

  test('two rows of the same product in one trip count once', () async {
    final sl = await fresh();
    await sl.addItem('חלב', code: '1');
    await sl.toggleDone(idOf(sl, '1'));
    await sl.addItem('חלב', code: '1'); // a new open row, the first is already in the cart
    await sl.toggleDone(idOf(sl, '1'));
    expect(count(sl, '1'), 1);
    // unticking one of them keeps the count: the other is still in the cart
    await sl.toggleDone(sl.items.firstWhere((i) => i.code == '1').id);
    expect(count(sl, '1'), 1);
  });

  test('the next trip counts again', () async {
    final sl = await fresh();
    await sl.addItem('חלב', code: '1');
    await sl.toggleDone(idOf(sl, '1'));
    await sl.clearDone(); // "סיימתי"
    await sl.addItem('חלב', code: '1');
    await sl.toggleDone(idOf(sl, '1'));
    expect(count(sl, '1'), 2);
  });

  test('a restart mid-trip does not count again', () async {
    var sl = await fresh();
    await sl.addItem('חלב', code: '1');
    await sl.addItem('לחם');
    await sl.toggleDone(idOf(sl, '1'));
    await sl.toggleDone(sl.items.firstWhere((i) => i.code == null).id);
    expect(count(sl, '1'), 1);
    expect(sl.bought['name:לחם']!.count, 1);

    sl = await fresh(); // app restarted
    final id = idOf(sl, '1', done: true);
    await sl.toggleDone(id);
    expect(count(sl, '1'), 0, reason: 'still the same trip, so the untick is taken back');
    await sl.toggleDone(id);
    expect(count(sl, '1'), 1);

    sl = await fresh();
    await sl.addItem('לחם'); // another row of bread after the restart
    await sl.toggleDone(sl.items.firstWhere((i) => i.code == null && !i.done).id);
    expect(sl.bought['name:לחם']!.count, 1);
  });

  test('undoing "finished" does not count the cart again', () async {
    final sl = await fresh();
    await sl.addItem('חלב', code: '1');
    await sl.toggleDone(idOf(sl, '1'));
    final copy = ListItem.fromJson(sl.items.first.toJson());
    await sl.clearDone();
    await sl.restore(copy); // "בטל" on the trip snackbar
    await sl.toggleDone(copy.id);
    await sl.toggleDone(copy.id);
    expect(count(sl, '1'), 1);
  });

  test('items checked off before this was kept never lose a count', () async {
    SharedPreferences.setMockInitialValues({
      'shoppingList': '[{"id":"a","name":"חלב","code":"1","qty":1,"done":true,"by":"","ts":1}]',
      'boughtCounts': '{"1":{"name":"חלב","code":"1","n":3}}',
    });
    final sl = await fresh();
    await sl.toggleDone('a');
    expect(count(sl, '1'), 3, reason: 'no way to know its tick was counted here, so keep it');
  });

  test('an item checked off on another phone keeps this phone\'s count when unticked here', () async {
    SharedPreferences.setMockInitialValues({'boughtCounts': '{"1":{"name":"חלב","code":"1","n":3}}'});
    final sl = await fresh();
    await sl.addItem('חלב', code: '1');
    // the partner checks it off: the synced list replaces ours (as pull() does) and is saved
    final remote = ListItem.fromJson(sl.items.first.toJson())..done = true;
    sl.items = [remote];
    await sl.setNote(remote.id, ''); // any change saves the list
    await sl.toggleDone(remote.id);
    expect(count(sl, '1'), 3);
  });

  Future<void> ageTrip(Duration by) async {
    final p = await SharedPreferences.getInstance();
    final j = jsonDecode(p.getString('boughtThisTrip')!) as Map<String, dynamic>;
    for (final e in j.values) {
      (e as Map<String, dynamic>)['t'] = (e['t'] as int) - by.inMilliseconds;
    }
    await p.setString('boughtThisTrip', jsonEncode(j));
  }

  test('a row left checked off from last trip does not swallow this trip\'s purchase', () async {
    var sl = await fresh();
    await sl.addItem('חלב', code: '1');
    final old = idOf(sl, '1');
    await sl.toggleDone(old);
    await ageTrip(const Duration(hours: 13));
    sl = await fresh();
    await sl.addItem('חלב', code: '1');
    await sl.toggleDone(idOf(sl, '1'));
    expect(count(sl, '1'), 2);
    await sl.toggleDone(old);
    expect(count(sl, '1'), 2, reason: 'last week\'s milk was bought');
  });

  test('unticking last trip\'s row to reuse it keeps last trip\'s purchase', () async {
    var sl = await fresh();
    await sl.addItem('חלב', code: '1');
    final id = idOf(sl, '1');
    await sl.toggleDone(id);
    await ageTrip(const Duration(hours: 13));
    sl = await fresh();
    await sl.toggleDone(id);
    expect(count(sl, '1'), 1);
    await sl.toggleDone(id);
    expect(count(sl, '1'), 2, reason: 'a new trip');
  });
}
