import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/aisle_order.dart';
import 'package:rami_sales/alternatives.dart';
import 'package:rami_sales/backup.dart';
import 'package:shared_preferences/shared_preferences.dart';

const veg = 'פירות וירקות', bread = 'לחם ומאפים', dairy = 'מוצרי חלב וביצים', meat = 'בשר ודגים';
const pantry = 'מזווה', snacks = 'חטיפים ומתוקים', drinks = 'שתייה', frozen = 'קפואים', home = 'בית וטיפוח';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => departmentOrderInUse = departmentOrder);

  group('tripWalk', () {
    test('keeps the order departments were first ticked, once each', () {
      expect(tripWalk([dairy, dairy, veg, dairy, frozen, veg]), [dairy, veg, frozen]);
    });
    test('skips unknown departments', () {
      expect(tripWalk([otherDepartment, dairy, 'משהו', veg, otherDepartment, frozen]), [dairy, veg, frozen]);
    });
    test('a trip with fewer than 3 departments is ignored', () {
      expect(tripWalk([dairy, veg, otherDepartment, dairy]), isEmpty);
      expect(tripWalk(const []), isEmpty);
    });
  });

  group('addTripWalk', () {
    test('keeps the last 5 trips', () {
      var trips = <List<String>>[];
      for (var k = 0; k < 7; k++) {
        trips = addTripWalk(trips, [veg, dairy, k.isEven ? frozen : meat]);
      }
      expect(trips.length, maxAisleTrips);
      expect(trips.last, [veg, dairy, frozen]);
    });
    test('an empty walk changes nothing', () {
      final trips = [
        [veg, dairy, frozen]
      ];
      expect(identical(addTripWalk(trips, const []), trips), isTrue);
    });
  });

  group('learnedDepartmentOrder', () {
    test('needs at least 2 usable trips', () {
      expect(learnedDepartmentOrder(const []), isNull);
      expect(
          learnedDepartmentOrder([
            [frozen, dairy, veg]
          ]),
          isNull);
      expect(
          learnedDepartmentOrder([
            [frozen, dairy, veg],
            [dairy, veg], // too short, doesn't count
          ]),
          isNull);
    });

    test('follows the family walk and always holds every department once', () {
      final o = learnedDepartmentOrder([
        [frozen, dairy, drinks, veg],
        [frozen, drinks, dairy, veg],
      ])!;
      expect(o.toSet(), departmentOrder.toSet());
      expect(o.length, departmentOrder.length);
      expect(o.indexOf(frozen) < o.indexOf(dairy), isTrue);
      expect(o.indexOf(dairy) < o.indexOf(veg), isTrue);
      expect(o.indexOf(drinks) < o.indexOf(veg), isTrue);
      expect(o.first, frozen); // average position 0
      expect(o.last == veg || o.last == home, isTrue);
    });

    test('averages positions across trips', () {
      // bread: 0 and 1 → 0.5; dairy: 0.5 and 0.5 → 0.5 (tie → default order: bread first); meat: 1 and 0 → 0.5
      final o = learnedDepartmentOrder([
        [bread, dairy, meat],
        [meat, dairy, bread],
      ])!;
      expect(o.indexOf(bread) < o.indexOf(dairy), isTrue);
      expect(o.indexOf(dairy) < o.indexOf(meat), isTrue);
    });

    test('unseen departments keep their default relative order', () {
      final o = learnedDepartmentOrder([
        [home, frozen, veg],
        [home, frozen, veg],
      ])!;
      final unseen = o.where((d) => ![home, frozen, veg].contains(d)).toList();
      expect(unseen, [bread, dairy, meat, pantry, snacks, drinks]);
      expect(o.first, home);
    });
  });

  group('departmentRank', () {
    test('uses the learned order when set, and the default otherwise', () {
      expect(departmentRank(veg) < departmentRank(frozen), isTrue);
      departmentOrderInUse = learnedDepartmentOrder([
        [frozen, dairy, veg],
        [frozen, dairy, veg],
      ])!;
      expect(departmentRank(frozen) < departmentRank(veg), isTrue);
      expect(departmentRank(otherDepartment), departmentOrder.length);
    });
  });

  group('AisleOrder', () {
    final t0 = DateTime(2026, 12, 18, 10);

    test('records trips, learns after the second, and reset goes back to default', () async {
      SharedPreferences.setMockInitialValues({});
      final a = AisleOrder.instance;
      await a.load();
      expect(a.isLearned, isFalse);
      await a.recordTrip([frozen, otherDepartment, dairy, veg], now: t0);
      expect(a.tripCount, 1);
      expect(departmentRank(veg) < departmentRank(frozen), isTrue);
      await a.recordTrip([frozen, dairy, veg], now: t0.add(const Duration(days: 3)));
      expect(a.isLearned, isTrue);
      expect(departmentRank(frozen) < departmentRank(veg), isTrue);

      await a.load(); // survives a restart
      expect(a.tripCount, 2);
      expect(a.lastAt, t0.add(const Duration(days: 3)));
      expect(departmentRank(frozen) < departmentRank(veg), isTrue);

      final before = a.snapshot();
      await a.reset();
      expect(a.isLearned, isFalse);
      expect(departmentRank(veg) < departmentRank(frozen), isTrue);
      final p = await SharedPreferences.getInstance();
      expect(p.containsKey(aisleTripsKey), isFalse);
      expect(p.containsKey(aisleTripAtKey), isFalse);

      await a.restore(before); // the snackbar's undo
      expect(a.tripCount, 2);
      expect(departmentRank(frozen) < departmentRank(veg), isTrue);
      await a.load();
      expect(a.tripCount, 2);
    });

    test('two visits an hour apart are one trip, even if the first was short', () async {
      SharedPreferences.setMockInitialValues({});
      final a = AisleOrder.instance;
      await a.load();
      await a.recordTrip([veg, dairy], now: t0);
      expect(a.trips, [
        [veg, dairy]
      ]);
      expect(a.tripCount, 0); // too short to learn from yet
      await a.recordTrip([dairy, frozen, drinks], now: t0.add(const Duration(hours: 1)));
      expect(a.trips, [
        [veg, dairy, frozen, drinks]
      ]);
      expect(a.tripCount, 1);
    });

    test('visits 4 hours apart stay separate; a dead short trip is replaced', () async {
      SharedPreferences.setMockInitialValues({});
      final a = AisleOrder.instance;
      await a.load();
      await a.recordTrip([veg, dairy, meat], now: t0);
      await a.recordTrip([frozen, drinks, home], now: t0.add(const Duration(hours: 4)));
      expect(a.trips.length, 2);
      await a.recordTrip([bread], now: t0.add(const Duration(days: 2)));
      await a.recordTrip([pantry, snacks], now: t0.add(const Duration(days: 4))); // replaces [bread]
      expect(a.trips.length, 3);
      expect(a.trips.last, [pantry, snacks]);
      expect(a.tripCount, 2);
    });

    test('a broken stored value loads as no trips', () async {
      SharedPreferences.setMockInitialValues({aisleTripsKey: 'not json'});
      await AisleOrder.instance.load();
      expect(AisleOrder.instance.trips, isEmpty);
      expect(departmentOrderInUse, departmentOrder);
    });
  });

  group('backup', () {
    test('learned trips round-trip', () {
      final trips = jsonEncode([
        [frozen, dairy, veg]
      ]);
      final v = decodeBackup(encodeBackup({aisleTripsKey: trips, 'storeId': '23'}, DateTime(2026, 12, 19)));
      expect(v[aisleTripsKey], trips);
    });
    test('a bad value rejects the backup instead of crashing later', () {
      for (final bad in ['{"a":1}', '[[1,2]]', 'nope', '[3]']) {
        final text = encodeBackup({aisleTripsKey: bad, 'storeId': '23'}, DateTime(2026, 12, 19));
        expect(() => decodeBackup(text), throwsFormatException, reason: bad);
      }
    });
  });

  group('product order', () {
    test('productKey: barcode without leading zeros, else the trimmed name', () {
      expect(productKey('0729000', 'x'), 'c:729000');
      expect(productKey(null, '  חלב  3%  '), 'n:חלב 3%');
      expect(productKey('', 'Milk'), 'n:milk');
    });

    test('a product learned in one department sorts by where it was picked, not by department', () {
      // in this store the eggs sit by the bread, at the entrance, though dairy is at the far end
      final trips = [
        [('eggs', dairy), ('bread', bread), ('tomato', veg), ('milk', dairy)],
        [('eggs', dairy), ('tomato', veg), ('milk', dairy)],
      ];
      final route = ItemRoute.learn(trips);
      final items = ['milk', 'tomato', 'eggs', 'yogurt', 'soap'];
      final dept = {'milk': dairy, 'tomato': veg, 'eggs': dairy, 'yogurt': dairy, 'soap': home};
      final order = storeOrder(items, dept: (i) => dept[i]!, key: (i) => i, byProduct: true, route: route);
      expect(order.first, 'eggs');
      expect(order.indexOf('tomato') < order.indexOf('milk'), isTrue);
      // yogurt was never ticked: it goes where dairy products were (between eggs and milk), not dairy's default
      expect(route.score('yogurt', dairy), 0.5);
      expect(order.indexOf('yogurt') > order.indexOf('eggs') && order.indexOf('yogurt') < order.indexOf('milk'), isTrue);
      expect(order.last, 'milk'); // always ticked last; soap (never ticked) takes home goods' default place, 8/9

      final byDept = storeOrder(items, dept: (i) => dept[i]!, key: (i) => i, byProduct: false, route: route);
      expect(byDept.indexOf('tomato') < byDept.indexOf('eggs'), isTrue); // default department order
      expect(byDept.sublist(1, 4), ['milk', 'eggs', 'yogurt']); // ties keep list order
    });

    test('nothing learned: product mode falls back to the department order', () {
      final items = ['soap', 'milk', 'tomato'];
      final dept = {'milk': dairy, 'tomato': veg, 'soap': home};
      final a = storeOrder(items, dept: (i) => dept[i]!, key: (i) => i, byProduct: true);
      final b = storeOrder(items, dept: (i) => dept[i]!, key: (i) => i, byProduct: false);
      expect(a, b);
    });

    test('short trips are skipped, visits merge, and only the last trips are kept', () {
      var t = addItemWalk([], [('a', veg), ('b', veg)]);
      expect(ItemRoute.learn(t).isEmpty, isTrue);
      t = addItemWalk(t, [('c', dairy), ('a', veg)], merge: true); // 'a' again: first tick counts
      expect(t, [
        [('a', veg), ('b', veg), ('c', dairy)]
      ]);
      expect(ItemRoute.learn(t).product['c'], 1.0);
      for (var k = 0; k < maxItemTrips + 2; k++) {
        t = addItemWalk(t, [('x$k', veg), ('y', veg), ('z', veg)]);
      }
      expect(t.length, maxItemTrips);
    });

    test('stored walks round-trip and malformed entries are skipped', () {
      final t = [
        [('c:1', dairy), ('n:חלב', dairy)]
      ];
      expect(decodeItemTrips(encodeItemTrips(t)), t);
      expect(decodeItemTrips('[[["a","b"],["bad"],[1,2]],"x"]'), [
        [('a', 'b')]
      ]);
    });

    test('AisleOrder records products, keeps the mode, and reset clears them', () async {
      SharedPreferences.setMockInitialValues({});
      final a = AisleOrder.instance;
      await a.load();
      expect(a.byProduct, isTrue);
      await a.recordTrip([veg, dairy, frozen],
          items: [('t', veg), ('m', dairy), ('f', frozen)], now: DateTime(2026, 12, 20, 10));
      expect(a.itemTripCount, 1);
      await a.setByProduct(false);
      await a.load();
      expect(a.byProduct, isFalse);
      expect(a.itemTrips.single.length, 3);
      expect(a.route.product['f'], 1.0);
      final before = a.snapshot();
      await a.reset();
      expect(a.itemTrips, isEmpty);
      expect((await SharedPreferences.getInstance()).containsKey(aisleItemTripsKey), isFalse);
      await a.restore(before);
      await a.load();
      expect(a.itemTripCount, 1);
    });

    test('a broken stored product walk loads as none', () async {
      SharedPreferences.setMockInitialValues({aisleItemTripsKey: 'nope', aisleByProductKey: 'x'});
      await AisleOrder.instance.load();
      expect(AisleOrder.instance.itemTrips, isEmpty);
      expect(AisleOrder.instance.byProduct, isTrue);
    });
  });
}
