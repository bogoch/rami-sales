import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/app_state.dart';
import 'package:rami_sales/backup.dart';
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/recipes.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/watch.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('round trip keeps types and skips per-install keys', () {
    final text = encodeBackup({
      'minPct': 35.0,
      'sort': 2,
      'swipeTipShown': true,
      'storeId': '23',
      'hiddenTags': ['club', 'insurance'],
      'watchlist': '[{"type":"text","value":"חלב","label":"חלב"}]',
      'notifiedDeals': '{"x":"y"}',
      'boughtThisTrip': '{"1":null}',
    }, DateTime(2026, 12, 19));
    final v = decodeBackup('גיבוי:\n$text\n');
    expect(v['minPct'], 35.0);
    expect(v['minPct'], isA<double>());
    expect(v['sort'], 2);
    expect(v['sort'], isA<int>());
    expect(v['swipeTipShown'], true);
    expect(v['storeId'], '23');
    expect(v['hiddenTags'], ['club', 'insurance']);
    expect(v.containsKey('notifiedDeals'), isFalse);
    expect(v.containsKey('boughtThisTrip'), isFalse);
    expect(backupSummary(v), contains('1 מעקבים'));
  });

  test('rejects text that is not a backup', () {
    expect(() => decodeBackup('שלום'), throwsFormatException);
    expect(() => decodeBackup('{"a":1}'), throwsFormatException);
    expect(() => decodeBackup('{"app":"rami-sales-backup","prefs":{'), throwsFormatException);
  });

  String backupWith(Map<String, Object> prefs) => jsonEncode({'app': 'rami-sales-backup', 'v': 1, 'prefs': prefs});

  test('a known key with the wrong type or unreadable JSON rejects the whole backup', () {
    final ok = {'storeId': {'t': 's', 'v': '23'}};
    expect(() => decodeBackup(backupWith({...ok, 'trips': {'t': 's', 'v': '[{"at":1'}})), throwsFormatException);
    expect(() => decodeBackup(backupWith({...ok, 'trips': {'t': 'i', 'v': 3}})), throwsFormatException);
    expect(() => decodeBackup(backupWith({...ok, 'minPct': {'t': 's', 'v': 'x'}})), throwsFormatException);
    expect(() => decodeBackup(backupWith({...ok, 'shoppingList': {'t': 's', 'v': '[{"name":"חלב"}]'}})),
        throwsFormatException); // no id
    expect(() => decodeBackup(backupWith({...ok, 'sort': {'t': 'd', 'v': 1.5}})), throwsFormatException);
    // web backups tag whole doubles as ints, and that is fine
    final v = decodeBackup(backupWith({...ok, 'minPct': {'t': 'i', 'v': 35}}));
    expect(v['minPct'], isA<double>());
    // trips with and without a paid amount both pass
    final trips = jsonEncode([Trip(DateTime(2026, 12, 1), 85, 0, 3).toJson(), Trip(DateTime(2026, 12, 2), 85, 0, 3, paid: 600).toJson()]);
    expect(decodeBackup(backupWith({...ok, 'trips': {'t': 's', 'v': trips}}))['trips'], trips);
    // unknown keys are still copied
    expect(decodeBackup(backupWith({...ok, 'someNewKey': {'t': 'b', 'v': true}}))['someNewKey'], true);
  });

  test('household code is neither exported nor imported', () {
    final text = encodeBackup({'storeId': '23', 'household': 'abcdefgh2345'}, DateTime(2026, 12, 19));
    expect(text, isNot(contains('abcdefgh2345')));
    expect(text, isNot(contains('household')));
    final old = backupWith({
      'storeId': {'t': 's', 'v': '23'},
      'household': {'t': 's', 'v': 'abcdefgh2345'},
    });
    final v = decodeBackup(old);
    expect(v.containsKey('household'), isFalse);
    expect(backupSummary(v), isNot(contains('משותפת')));
  });

  test('restore reloads budget and recipes, so finishing a trip keeps the restored trips', () async {
    SharedPreferences.setMockInitialValues({
      'trips': jsonEncode([Trip(DateTime.now(), 50, 0, 3).toJson()]),
      'household': 'abcdefgh2345',
    });
    final settings = Settings();
    await loadAll(settings);
    expect(Budget.instance.trips, hasLength(1));

    final now = DateTime.now();
    final text = encodeBackup({
      'trips': jsonEncode([Trip(now, 300, 20, 12).toJson(), Trip(now, 150, 5, 6).toJson()]),
      'monthlyBudget': 2500.0,
      'recipes': jsonEncode([Recipe('r1', 'שקשוקה', [const Ingredient('ביצים', qty: 6)]).toJson()]),
    }, now);
    await restoreBackup(decodeBackup(text), settings);

    expect(Budget.instance.trips, hasLength(2));
    expect(Recipes.instance.items.single.name, 'שקשוקה');
    // "סיימתי": a new trip is saved on top of the in-memory state
    await Budget.instance.addTrip(Trip(now, 80, 0, 2));
    final p = await SharedPreferences.getInstance();
    expect(jsonDecode(p.getString('trips')!) as List, hasLength(3));
    expect(p.getDouble('monthlyBudget'), 2500.0);
    expect(Budget.instance.monthly, 2500.0);
    // the household on this phone stays as it was
    expect(p.getString('household'), 'abcdefgh2345');
  });

  test('a corrupt stored value falls back for that value only and the others still load', () async {
    final now = DateTime.now();
    SharedPreferences.setMockInitialValues({
      'trips': '[{"at":', // cut
      'monthlyBudget': 'not a number', // wrong type
      'recipes': jsonEncode([Recipe('r1', 'פסטה', const []).toJson(), {'broken': true}]),
      'shoppingList': jsonEncode([ListItem(id: 'a', name: 'חלב').toJson()]),
      'watchlist': 7, // wrong type
      'minPct': 42.0,
      'storeName': ['wrong'],
      'boughtCounts': '{"x": 1, "name:לחם": {"name": "לחם"}}',
    });
    final settings = Settings();
    await loadAll(settings);
    expect(Budget.instance.trips, isEmpty);
    expect(Budget.instance.monthly, isNull);
    expect(Recipes.instance.items.single.name, 'פסטה');
    expect(ShoppingList.instance.items.single.name, 'חלב');
    expect(ShoppingList.instance.bought.keys, ['name:לחם']);
    expect(Watchlist.instance.items, isEmpty);
    expect(settings.minPct, 42.0);
    expect(settings.storeName, 'גוש עציון');
    // nothing was wiped: the corrupt values are still there until the user's next change
    final p = await SharedPreferences.getInstance();
    expect(p.getString('trips'), '[{"at":');
    await Budget.instance.addTrip(Trip(now, 10, 0, 1));
    expect(jsonDecode(p.getString('trips')!) as List, hasLength(1));
  });

  test('household codes must look like generated ones', () async {
    expect(isHouseholdCode('abcdefgh2345'), isTrue);
    expect(normalizeHouseholdCode(' ABCD efgh 2345 '), 'abcdefgh2345');
    for (final bad in ['x/../../other/doc', 'abc', 'abcdefgh23456', 'abcdefgh234l', 'abcdefgh2340', 'abcdefgh234?', '']) {
      expect(normalizeHouseholdCode(bad), isNull, reason: bad);
    }
    SharedPreferences.setMockInitialValues({'household': 'x/../../other/doc'});
    await ShoppingList.instance.load();
    expect(ShoppingList.instance.household, isNull); // a stored bad code never reaches a URL
    expect(() => ShoppingList.instance.joinHousehold('x/../../other/doc'), throwsA(isA<String>()));
  });
}
