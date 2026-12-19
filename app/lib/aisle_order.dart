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

/// The department order learned from store mode, kept on the phone.
class AisleOrder extends ChangeNotifier {
  AisleOrder._();
  static final instance = AisleOrder._();

  SharedPreferences? _p;
  List<List<String>> trips = [];

  /// The learned order, or null while the default applies.
  List<String>? get learned => learnedDepartmentOrder(trips);
  bool get isLearned => learned != null;

  /// Trips the learned order is built from.
  int get tripCount => trips.where((t) => tripWalk(t).isNotEmpty).length;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    final raw = loadOr(aisleTripsKey, null, () => _p!.getString(aisleTripsKey));
    trips = raw == null ? [] : loadOr(aisleTripsKey, <List<String>>[], () => decodeAisleTrips(raw));
    final ms = loadOr(aisleTripAtKey, null, () => _p!.getInt(aisleTripAtKey));
    lastAt = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    _apply();
  }

  void _apply() => departmentOrderInUse = learned ?? departmentOrder;

  /// When the last walk was recorded, or null.
  DateTime? lastAt;

  /// Records one store-mode visit ([tickedDepartments] in tick order). A visit within [tripMergeWindow] of
  /// the last one joins it; trips with fewer than [minTripDepartments] are kept but not learned from.
  Future<void> recordTrip(Iterable<String> tickedDepartments, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    final merge = lastAt != null && at.difference(lastAt!) < tripMergeWindow && !at.isBefore(lastAt!);
    final next = addTripWalk(trips, tickedDepartments, merge: merge);
    if (identical(next, trips)) return;
    trips = next;
    lastAt = at;
    _apply();
    notifyListeners();
    final p = _p ??= await SharedPreferences.getInstance();
    await p.setString(aisleTripsKey, jsonEncode(trips));
    await p.setInt(aisleTripAtKey, at.millisecondsSinceEpoch);
  }

  /// What [restore] needs to undo a [reset].
  (List<List<String>>, DateTime?) snapshot() => ([for (final t in trips) [...t]], lastAt);

  /// Back to the default order; learning starts over.
  Future<void> reset() => restore(([], null));

  /// Puts back a [snapshot].
  Future<void> restore((List<List<String>>, DateTime?) s) async {
    trips = s.$1;
    lastAt = s.$2;
    _apply();
    notifyListeners();
    final p = _p ??= await SharedPreferences.getInstance();
    if (trips.isEmpty) {
      await p.remove(aisleTripsKey);
    } else {
      await p.setString(aisleTripsKey, jsonEncode(trips));
    }
    if (lastAt == null) {
      await p.remove(aisleTripAtKey);
    } else {
      await p.setInt(aisleTripAtKey, lastAt!.millisecondsSinceEpoch);
    }
  }
}
