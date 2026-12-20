import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'alternatives.dart';
import 'safe_load.dart';

/// Stored key: the last trips' department walks, as a JSON list of lists of department names.
const aisleTripsKey = 'aisleTrips';

/// How many recent trips the learned order looks at.
const maxAisleTrips = 5;

/// A trip that visited fewer departments says little about the route.
const minTripDepartments = 3;

/// Trips needed before the learned order replaces the default.
const minTripsToLearn = 2;

/// Store-mode visits this close together are one trip (left store mode and came back).
const tripMergeWindow = Duration(hours: 3);

/// Stored key: when store mode last recorded a walk (ms since epoch).
const aisleTripAtKey = 'aisleTripAt';

/// The known departments of [tickedDepartments] in the order each was first ticked, once each.
List<String> walkOf(Iterable<String> tickedDepartments) {
  final out = <String>[];
  for (final d in tickedDepartments) {
    if (departmentOrder.contains(d) && !out.contains(d)) out.add(d);
  }
  return out;
}

/// Like [walkOf], but empty when the trip visited fewer than [minTripDepartments] (too little to learn from).
List<String> tripWalk(Iterable<String> tickedDepartments) {
  final out = walkOf(tickedDepartments);
  return out.length >= minTripDepartments ? out : const [];
}

/// [trips] after one store-mode visit with [ticks] (departments in tick order).
/// [merge]: the visit continues the last trip (it ended less than [tripMergeWindow] ago), so its departments
/// are appended to it. Otherwise the visit is a new trip; a last trip too short to learn from is replaced,
/// since nothing can join it anymore. Keeps the last [maxAisleTrips]. A visit with no known department
/// changes nothing.
List<List<String>> addTripWalk(List<List<String>> trips, Iterable<String> ticks, {bool merge = false}) {
  final walk = walkOf(ticks);
  if (walk.isEmpty) return trips;
  final out = [...trips];
  if (merge && out.isNotEmpty) {
    out.last = walkOf([...out.last, ...walk]);
    return out;
  }
  if (out.isNotEmpty && tripWalk(out.last).isEmpty) out.removeLast();
  out.add(walk);
  return out.length > maxAisleTrips ? out.sublist(out.length - maxAisleTrips) : out;
}

/// The family's walking order learned from [trips], or null with fewer than [minTripsToLearn] usable trips.
///
/// Each department scores its average position across the trips it appears in, normalized to 0..1
/// (first ticked = 0, last = 1). A department never seen keeps its place in [departmentOrder], scored by
/// that place on the same 0..1 scale. Ties go to the default order. The result always holds exactly the
/// departments of [departmentOrder].
List<String>? learnedDepartmentOrder(List<List<String>> trips) {
  final usable = [for (final t in trips) if (tripWalk(t).isNotEmpty) tripWalk(t)];
  if (usable.length < minTripsToLearn) return null;
  final sum = <String, double>{}, count = <String, int>{};
  for (final t in usable) {
    for (var i = 0; i < t.length; i++) {
      sum[t[i]] = (sum[t[i]] ?? 0) + i / (t.length - 1);
      count[t[i]] = (count[t[i]] ?? 0) + 1;
    }
  }
  final n = departmentOrder.length;
  double score(String d) =>
      count.containsKey(d) ? sum[d]! / count[d]! : departmentOrder.indexOf(d) / (n - 1);
  final out = [...departmentOrder];
  out.sort((a, b) {
    final r = score(a).compareTo(score(b));
    return r != 0 ? r : departmentOrder.indexOf(a).compareTo(departmentOrder.indexOf(b));
  });
  return out;
}

/// Parses the stored trips, skipping anything that isn't a list of strings. Throws on text that isn't JSON.
List<List<String>> decodeAisleTrips(String raw) => [
      for (final t in jsonDecode(raw) as List)
        if (t is List) [for (final d in t) if (d is String) d],
    ];

// ---- Per-product walk: departments in a real store aren't always laid out sensibly, so store mode can also
// learn where each product sits on the family's route (the order its rows get ticked, trip after trip).

/// Stored key: the last trips' product walks, as JSON `[[[key, department], ...], ...]`.
const aisleItemTripsKey = 'aisleItemTrips';

/// Stored key: store mode orders rows by learned product order (true, the default) or by department only.
const aisleByProductKey = 'aisleByProduct';

/// Products show up less often than departments, so more trips are kept.
const maxItemTrips = 8;

/// A trip that ticked fewer products says little about the route.
const minTripItems = 3;

/// One ticked row: which product, and its department (for products never seen before on the route).
typedef ItemStop = (String key, String dept);

/// Identifies a product across trips: its barcode (leading zeros dropped) or, for a free-text row, its name.
String productKey(String? code, String name) {
  final c = code?.replaceFirst(RegExp(r'^0+'), '') ?? '';
  return c.isNotEmpty ? 'c:$c' : 'n:${name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase()}';
}

/// [stops] in tick order, each product once (its first tick).
List<ItemStop> itemWalkOf(Iterable<ItemStop> stops) {
  final seen = <String>{}, out = <ItemStop>[];
  for (final s in stops) {
    if (seen.add(s.$1)) out.add(s);
  }
  return out;
}

/// [trips] after one visit, with the same merge and replace rules as [addTripWalk]. Keeps the last [maxItemTrips].
List<List<ItemStop>> addItemWalk(List<List<ItemStop>> trips, Iterable<ItemStop> stops, {bool merge = false}) {
  final walk = itemWalkOf(stops);
  if (walk.isEmpty) return trips;
  final out = [...trips];
  if (merge && out.isNotEmpty) {
    out.last = itemWalkOf([...out.last, ...walk]);
    return out;
  }
  if (out.isNotEmpty && out.last.length < minTripItems) out.removeLast();
  out.add(walk);
  return out.length > maxItemTrips ? out.sublist(out.length - maxItemTrips) : out;
}

/// Where things sit on the route, learned from product walks: each product's and each department's average
/// position (0 = first ticked, 1 = last) over the trips it was ticked in. Trips shorter than [minTripItems]
/// are skipped.
class ItemRoute {
  final Map<String, double> product, department;
  const ItemRoute(this.product, this.department);

  factory ItemRoute.learn(List<List<ItemStop>> trips) {
    final ps = <String, double>{}, pc = <String, int>{}, ds = <String, double>{}, dc = <String, int>{};
    for (final t in trips) {
      if (t.length < minTripItems) continue;
      for (var i = 0; i < t.length; i++) {
        final x = i / (t.length - 1);
        final (k, d) = t[i];
        ps[k] = (ps[k] ?? 0) + x;
        pc[k] = (pc[k] ?? 0) + 1;
        ds[d] = (ds[d] ?? 0) + x;
        dc[d] = (dc[d] ?? 0) + 1;
      }
    }
    return ItemRoute({for (final k in ps.keys) k: ps[k]! / pc[k]!}, {for (final d in ds.keys) d: ds[d]! / dc[d]!});
  }

  bool get isEmpty => product.isEmpty;

  /// Where a row goes, 0..1: the product's own place once seen; else where its department's products were;
  /// else its department's place in the department order ("אחר" last).
  double score(String key, String dept) =>
      product[key] ?? department[dept] ?? departmentRank(dept) / departmentOrder.length;
}

/// [items] in store order. [byProduct]: by the learned [route], ties by department then list order;
/// otherwise by department, ties by list order.
List<T> storeOrder<T>(List<T> items,
    {required String Function(T) dept,
    required String Function(T) key,
    required bool byProduct,
    ItemRoute route = const ItemRoute({}, {})}) {
  final at = {for (var k = 0; k < items.length; k++) items[k]: k};
  final out = [...items];
  out.sort((a, b) {
    if (byProduct) {
      final r = route.score(key(a), dept(a)).compareTo(route.score(key(b), dept(b)));
      if (r != 0) return r;
    }
    final r = departmentRank(dept(a)).compareTo(departmentRank(dept(b)));
    return r != 0 ? r : at[a]!.compareTo(at[b]!);
  });
  return out;
}

/// Parses stored product walks, skipping malformed entries. Throws on text that isn't JSON.
List<List<ItemStop>> decodeItemTrips(String raw) => [
      for (final t in jsonDecode(raw) as List)
        if (t is List)
          [
            for (final s in t)
              if (s is List && s.length == 2 && s[0] is String && s[1] is String) (s[0] as String, s[1] as String),
          ],
    ];

String encodeItemTrips(List<List<ItemStop>> trips) => jsonEncode([
      for (final t in trips) [for (final (k, d) in t) [k, d]],
    ]);

/// The department order learned from store mode, kept on the phone.
class AisleOrder extends ChangeNotifier {
  AisleOrder._();
  static final instance = AisleOrder._();

  SharedPreferences? _p;
  List<List<String>> trips = [];

  /// Product walks, for ordering store mode by product.
  List<List<ItemStop>> itemTrips = [];

  /// Store mode orders by learned product order (default) or by department only. Set in settings.
  bool byProduct = true;

  /// Where each product sits on the route, from [itemTrips].
  ItemRoute get route => ItemRoute.learn(itemTrips);

  /// Trips the product order is built from.
  int get itemTripCount => itemTrips.where((t) => t.length >= minTripItems).length;

  Future<void> setByProduct(bool v) async {
    if (v == byProduct) return;
    byProduct = v;
    notifyListeners();
    final p = _p ??= await SharedPreferences.getInstance();
    await p.setBool(aisleByProductKey, v);
  }

  /// The learned order, or null while the default applies.
  List<String>? get learned => learnedDepartmentOrder(trips);
  bool get isLearned => learned != null;

  /// Trips the learned order is built from.
  int get tripCount => trips.where((t) => tripWalk(t).isNotEmpty).length;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    final raw = loadOr(aisleTripsKey, null, () => _p!.getString(aisleTripsKey));
    trips = raw == null ? [] : loadOr(aisleTripsKey, <List<String>>[], () => decodeAisleTrips(raw));
    final rawItems = loadOr(aisleItemTripsKey, null, () => _p!.getString(aisleItemTripsKey));
    itemTrips =
        rawItems == null ? [] : loadOr(aisleItemTripsKey, <List<ItemStop>>[], () => decodeItemTrips(rawItems));
    byProduct = loadOr(aisleByProductKey, null, () => _p!.getBool(aisleByProductKey)) ?? true;
    final ms = loadOr(aisleTripAtKey, null, () => _p!.getInt(aisleTripAtKey));
    lastAt = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    _apply();
  }

  void _apply() => departmentOrderInUse = learned ?? departmentOrder;

  /// When the last walk was recorded, or null.
  DateTime? lastAt;

  /// Records one store-mode visit ([tickedDepartments] in tick order, and the same ticks as [items] with
  /// their product). A visit within [tripMergeWindow] of the last one joins it; trips too short are kept
  /// but not learned from.
  Future<void> recordTrip(Iterable<String> tickedDepartments, {Iterable<ItemStop> items = const [], DateTime? now}) async {
    final at = now ?? DateTime.now();
    final merge = lastAt != null && at.difference(lastAt!) < tripMergeWindow && !at.isBefore(lastAt!);
    final next = addTripWalk(trips, tickedDepartments, merge: merge);
    final nextItems = addItemWalk(itemTrips, items, merge: merge);
    if (identical(next, trips) && identical(nextItems, itemTrips)) return;
    trips = next;
    itemTrips = nextItems;
    lastAt = at;
    _apply();
    notifyListeners();
    final p = _p ??= await SharedPreferences.getInstance();
    await p.setString(aisleTripsKey, jsonEncode(trips));
    if (itemTrips.isNotEmpty) await p.setString(aisleItemTripsKey, encodeItemTrips(itemTrips));
    await p.setInt(aisleTripAtKey, at.millisecondsSinceEpoch);
  }

  /// What [restore] needs to undo a [reset].
  (List<List<String>>, DateTime?, List<List<ItemStop>>) snapshot() =>
      ([for (final t in trips) [...t]], lastAt, [for (final t in itemTrips) [...t]]);

  /// Back to the default order; learning starts over (departments and products).
  Future<void> reset() => restore(([], null, []));

  /// Puts back a [snapshot].
  Future<void> restore((List<List<String>>, DateTime?, List<List<ItemStop>>) s) async {
    trips = s.$1;
    lastAt = s.$2;
    itemTrips = s.$3;
    _apply();
    notifyListeners();
    final p = _p ??= await SharedPreferences.getInstance();
    if (trips.isEmpty) {
      await p.remove(aisleTripsKey);
    } else {
      await p.setString(aisleTripsKey, jsonEncode(trips));
    }
    if (itemTrips.isEmpty) {
      await p.remove(aisleItemTripsKey);
    } else {
      await p.setString(aisleItemTripsKey, encodeItemTrips(itemTrips));
    }
    if (lastAt == null) {
      await p.remove(aisleTripAtKey);
    } else {
      await p.setInt(aisleTripAtKey, lastAt!.millisecondsSinceEpoch);
    }
  }
}
