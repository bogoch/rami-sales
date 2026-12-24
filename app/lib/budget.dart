import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'safe_load.dart';
import 'tidy.dart';

/// One line of a finished trip: what was bought, so the trip can be put back on the list later.
class TripLine {
  final String name;
  final String? code;
  final int qty;
  /// Weight in kilos for products sold by weight (then [qty] is not used).
  final double? kg;
  /// What this line cost at the time (after deals), when the app knew its price.
  final double? cost;
  const TripLine(this.name, {this.code, this.qty = 1, this.kg, this.cost});

  /// The name to show; [name] is what is saved and compared.
  String get title => shownName(code, name);

  Map<String, dynamic> toJson() => {
        'n': name,
        if (code != null) 'c': code,
        if (qty != 1) 'q': qty,
        if (kg != null) 'kg': kg,
        if (cost != null) 'p': double.parse(cost!.toStringAsFixed(2)),
      };

  /// Null for a line that can't be read (no name), so one bad line doesn't lose the whole trip.
  static TripLine? tryParse(Object? j) {
    if (j is! Map) return null;
    final n = j['n'];
    if (n is! String || n.trim().isEmpty) return null;
    final c = j['c'], q = j['q'], kg = j['kg'], p = j['p'];
    return TripLine(n,
        code: c is String && c.isNotEmpty ? c : null,
        qty: q is num && q >= 1 ? q.toInt() : 1,
        kg: kg is num && kg > 0 ? kg.toDouble() : null,
        cost: p is num && p >= 0 ? p.toDouble() : null);
  }
}

/// One finished shopping trip (saved when the cart items are cleared from the list).
class Trip {
  /// A big monthly shop fits; beyond that the rest is dropped to keep saved trips small.
  static const maxLines = 80;

  final DateTime at;
  final double total;
  final double saved;
  final int items;
  /// What was actually paid at the till, when the user typed it. [total] is only the app's estimate
  /// (items without a price, like free text or pasted lines, are not in it).
  final double? paid;
  /// What was bought, line by line. Empty for trips saved before lines were kept.
  final List<TripLine> lines;
  const Trip(this.at, this.total, this.saved, this.items, {this.paid, this.lines = const []});

  /// What this trip counts against the budget: the paid amount when known, else the estimate.
  double get spend => paid ?? total;

  Trip withPaid(double? v) => Trip(at, total, saved, items, paid: v, lines: lines);
  Trip withoutLines() => Trip(at, total, saved, items, paid: paid);

  Map<String, dynamic> toJson() => {
        'at': at.millisecondsSinceEpoch,
        'total': total,
        'saved': saved,
        'n': items,
        if (paid != null) 'paid': paid,
        if (lines.isNotEmpty) 'items': [for (final l in lines.take(maxLines)) l.toJson()],
      };
  factory Trip.fromJson(Map<String, dynamic> j) {
    final raw = j['items'];
    return Trip(DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()), (j['total'] as num).toDouble(),
        (j['saved'] as num?)?.toDouble() ?? 0, (j['n'] as num?)?.toInt() ?? 0,
        paid: (j['paid'] as num?)?.toDouble(),
        lines: raw is List ? raw.take(maxLines).map(TripLine.tryParse).whereType<TripLine>().toList() : const []);
  }
}

/// How many of the newest trips keep their lines; older ones keep only their totals, so a year of trips stays small.
const keepLinesForTrips = 30;

/// [trips] (same order) with the lines dropped from all but the newest [keep].
List<Trip> trimTripLines(List<Trip> trips, {int keep = keepLinesForTrips}) {
  final withLines = trips.where((t) => t.lines.isNotEmpty).toList();
  if (withLines.length <= keep) return trips;
  withLines.sort((a, b) => b.at.compareTo(a.at));
  final drop = withLines.skip(keep).toSet();
  return [for (final t in trips) drop.contains(t) ? t.withoutLines() : t];
}

/// The amount typed in "how much did you pay", or null when empty, unreadable or not positive.
/// A comma before 1-2 final digits is a decimal point ("612,50" from a comma keypad); other commas group thousands.
double? parsePaid(String s) {
  var t = s.replaceAll(RegExp(r'[₪\s\u00A0]'), '');
  t = t.replaceFirstMapped(RegExp(r',(\d{1,2})$'), (m) => '.${m[1]}').replaceAll(',', '');
  final v = double.tryParse(t);
  return v == null || !v.isFinite || v <= 0 ? null : v;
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
    trips = decodeListOr('trips', loadOr('trips', null, () => _p!.getString('trips')), Trip.fromJson);
    monthly = loadOr('monthlyBudget', null, () => _p!.getDouble('monthlyBudget'));
  }

  Future<void> _save() async {
    // a year of trips is plenty for monthly totals
    final cutoff = DateTime.now().subtract(const Duration(days: 400));
    trips.removeWhere((t) => t.at.isBefore(cutoff));
    trips = trimTripLines(trips);
    await _p?.setString('trips', jsonEncode(trips.map((t) => t.toJson()).toList()));
    notifyListeners();
  }

  Future<void> addTrip(Trip t) async {
    trips.add(t);
    await _save();
  }

  /// Removes the trip saved at [at] (the object may have been replaced by [setPaid] since).
  Future<void> removeTripAt(DateTime at) async {
    trips.removeWhere((t) => t.at == at);
    await _save();
  }

  Future<void> removeTrip(Trip t) async {
    trips.remove(t);
    await _save();
  }

  /// Sets (or clears, with null) what was paid at the till for [t].
  Future<void> setPaid(Trip t, double? paid) async {
    final i = trips.indexOf(t);
    if (i < 0) return;
    trips[i] = t.withPaid(paid == null || paid <= 0 ? null : paid);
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

  double spent(DateTime m) => inMonth(m).fold(0, (a, t) => a + t.spend);
  /// Everything saved on deals since the first saved trip.
  double get savedTotal => trips.fold(0, (a, t) => a + t.saved);

  double savedIn(DateTime m) => inMonth(m).fold(0, (a, t) => a + t.saved);

  /// Where this month's spending is heading, or null while there is too little to go on.
  /// With a month of history it uses the usual daily spend of the last 8 weeks for the days left;
  /// otherwise this month's own pace, once a week has passed.
  double? forecast(DateTime now) => forecastMonth(trips, now);

  /// The newest trip that kept its lines, for "כמו בפעם הקודמת".
  Trip? get lastWithLines {
    Trip? best;
    for (final t in trips) {
      if (t.lines.isNotEmpty && (best == null || t.at.isAfter(best.at))) best = t;
    }
    return best;
  }
}

double? forecastMonth(List<Trip> trips, DateTime now) {
  final monthStart = DateTime(now.year, now.month);
  final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
  final daysLeft = daysInMonth - now.day;
  final spent = trips.where((t) => !t.at.isBefore(monthStart) && !t.at.isAfter(now)).fold(0.0, (a, t) => a + t.spend);
  if (trips.isEmpty) return null;
  final first = trips.map((t) => t.at).reduce((a, b) => a.isBefore(b) ? a : b);
  if (now.difference(first).inDays >= 28) {
    final from = now.subtract(const Duration(days: 56));
    final span = now.difference(first.isAfter(from) ? first : from).inHours / 24;
    final recent = trips.where((t) => t.at.isAfter(from) && !t.at.isAfter(now)).fold(0.0, (a, t) => a + t.spend);
    return spent + recent / span * daysLeft;
  }
  if (now.day < 8 || spent <= 0) return null;
  return spent / now.day * daysInMonth;
}
