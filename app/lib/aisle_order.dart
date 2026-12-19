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

/// The departments of one store-mode trip in the order each was first ticked, keeping only known
/// departments. Empty when the trip visited fewer than [minTripDepartments].
List<String> tripWalk(Iterable<String> tickedDepartments) {
  final out = <String>[];
  for (final d in tickedDepartments) {
    if (departmentOrder.contains(d) && !out.contains(d)) out.add(d);
  }
  return out.length >= minTripDepartments ? out : const [];
}

/// [trips] with [walk] added at the end, keeping the last [maxAisleTrips]. An empty walk changes nothing.
List<List<String>> addTripWalk(List<List<String>> trips, List<String> walk) {
  if (walk.isEmpty) return trips;
  final out = [...trips, walk];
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
    _apply();
  }

  void _apply() => departmentOrderInUse = learned ?? departmentOrder;

  /// Records one store-mode trip ([tickedDepartments] in tick order). Short trips are ignored.
  Future<void> recordTrip(Iterable<String> tickedDepartments) async {
    final next = addTripWalk(trips, tripWalk(tickedDepartments));
    if (identical(next, trips)) return;
    trips = next;
    _apply();
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setString(aisleTripsKey, jsonEncode(trips));
  }

  /// Back to the default order; learning starts over.
  Future<void> reset() async {
    trips = [];
    _apply();
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).remove(aisleTripsKey);
  }
}
