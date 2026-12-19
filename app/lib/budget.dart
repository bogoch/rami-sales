import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One finished shopping trip (saved when the cart items are cleared from the list).
class Trip {
  final DateTime at;
  final double total;
  final double saved;
  final int items;
  const Trip(this.at, this.total, this.saved, this.items);

  Map<String, dynamic> toJson() => {'at': at.millisecondsSinceEpoch, 'total': total, 'saved': saved, 'n': items};
  factory Trip.fromJson(Map<String, dynamic> j) => Trip(DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()),
      (j['total'] as num).toDouble(), (j['saved'] as num?)?.toDouble() ?? 0, (j['n'] as num?)?.toInt() ?? 0);
}

/// Round sums worth a small celebration when the total saved first passes them.
const savingMilestones = [100, 250, 500, 1000, 1500, 2000, 3000, 5000, 7500, 10000];

/// The milestone crossed when the total saved went from [before] to [after], if any.
int? crossedMilestone(double before, double after) {
  for (final m in savingMilestones.reversed) {
    if (before < m && after >= m) return m;
  }
  return null;
}

/// Monthly budget and the trips that count against it. Kept on this phone only.
class Budget extends ChangeNotifier {
  static final Budget instance = Budget();

  List<Trip> trips = [];
  double? monthly; // null = no budget set
  SharedPreferences? _p;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    final raw = _p!.getString('trips');
    trips = raw == null ? [] : (jsonDecode(raw) as List).map((e) => Trip.fromJson(e as Map<String, dynamic>)).toList();
    monthly = _p!.getDouble('monthlyBudget');
  }

  Future<void> _save() async {
    // a year of trips is plenty for monthly totals
    final cutoff = DateTime.now().subtract(const Duration(days: 400));
    trips.removeWhere((t) => t.at.isBefore(cutoff));
    await _p?.setString('trips', jsonEncode(trips.map((t) => t.toJson()).toList()));
    notifyListeners();
  }

  Future<void> addTrip(Trip t) async {
    trips.add(t);
    await _save();
  }

  Future<void> removeTrip(Trip t) async {
    trips.remove(t);
    await _save();
  }

  Future<void> setMonthly(double? v) async {
    monthly = v == null || v <= 0 ? null : v;
    if (monthly == null) {
      await _p?.remove('monthlyBudget');
    } else {
      await _p?.setDouble('monthlyBudget', monthly!);
    }
    notifyListeners();
  }

  List<Trip> inMonth(DateTime m) => trips.where((t) => t.at.year == m.year && t.at.month == m.month).toList()
    ..sort((a, b) => b.at.compareTo(a.at));

  double spent(DateTime m) => inMonth(m).fold(0, (a, t) => a + t.total);
  /// Everything saved on deals since the first saved trip.
  double get savedTotal => trips.fold(0, (a, t) => a + t.saved);

  double savedIn(DateTime m) => inMonth(m).fold(0, (a, t) => a + t.saved);
}
