import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog.dart';
import 'logic.dart';
import 'models.dart';
import 'settings.dart';

/// A long local memory of the best price seen for the products this family buys or follows.
/// The published history covers only 30 days (deal prices even less), so "is this a good price?" for a
/// product bought every month needs a memory of its own. Kept on this phone, for one store.
class BestSeen {
  final double price; // per unit, or per kg for weighed products (as the catalog's price)
  final DateTime day; // the latest day it was at [price]
  final DateTime since; // the first day this product was seen at all
  final DateTime last; // the latest day it was seen at any price (the cap drops the oldest)
  final double high; // the highest price seen: a "best since" claim means nothing if the price never moved
  const BestSeen(this.price, this.day, this.since, this.last, [double? high]) : high = high ?? price;

  Map<String, dynamic> toJson() => {'p': price, 'd': _ymd(day), 's': _ymd(since), 'l': _ymd(last), 'h': high};

  factory BestSeen.fromJson(Map<String, dynamic> j) {
    final p = (j['p'] as num).toDouble();
    if (!(p > 0)) throw const FormatException('bad price');
    DateTime day(String k) => DateTime.parse(j[k] as String);
    final h = (j['h'] as num?)?.toDouble(); // older entries have none: counted as never moved
    if (h != null && !(h > 0)) throw const FormatException('bad high');
    return BestSeen(p, day('d'), day('s'), day('l'), h == null || h < p ? p : h);
  }
}

const bestSeenKey = 'bestSeen';

/// Products remembered at most; the ones not seen for longest are dropped first.
const bestSeenCap = 300;

/// A "since" claim needs this many days of memory; a few days of data say nothing about records.
const bestSeenMinDays = 14;

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// [old] with today's [observed] prices (barcode → price) folded in, seen on [day].
/// A lower price replaces the best and its day; the same price moves the day forward (the latest time it was that
/// cheap); a higher one only marks the product as still seen. Past [cap] products, the least recently seen go.
@visibleForTesting
Map<String, BestSeen> updateBestSeen(
    Map<String, BestSeen> old, Map<String, double> observed, DateTime day,
    {int cap = bestSeenCap}) {
  final d = _day(day);
  final out = Map<String, BestSeen>.of(old);
  observed.forEach((code, price) {
    if (!(price > 0)) return;
    final b = out[code];
    if (b == null) {
      out[code] = BestSeen(price, d, d, d, price);
      return;
    }
    if (d.isBefore(b.last)) return; // an older saved file: memory only moves forward
    final high = price > b.high ? price : b.high;
    if (price < b.price - 0.005) {
      out[code] = BestSeen(price, d, b.since, d, high);
    } else if (price < b.price + 0.005) {
      out[code] = BestSeen(b.price, d, b.since, d, high);
    } else {
      out[code] = BestSeen(b.price, b.day, b.since, d, high);
    }
  });
  if (out.length > cap) {
    final byAge = out.entries.toList()..sort((a, b) => a.value.last.compareTo(b.value.last));
    for (final e in byAge.take(out.length - cap)) {
      out.remove(e.key);
    }
  }
  return out;
}

/// Today's price of each of [codes] that is on a deal: the same price [effectivePrice] gives (the cheapest usable
/// deal, skipping complex ones and [skipTags]), or the regular price when every deal on it is skipped.
/// Products not on any deal aren't in the deals file, so they aren't priced here.
Map<String, double> dealPricesFor(Set<String> codes, Map<String, Deal> dealsById, {Set<String> skipTags = const {}}) {
  final out = <String, double>{};
  for (final code in codes) {
    double? best;
    for (final e in dealsFor(code, dealsById)) {
      final it = e.item;
      final usable = !e.deal.isComplex && !it.complex && !e.deal.tags.any(skipTags.contains);
      final p = usable ? it.promo : it.regular;
      if (p > 0 && (best == null || p < best)) best = p;
    }
    if (best != null) out[code] = best;
  }
  return out;
}

/// The quiet grey line for a product priced [current] today, or null when there's nothing honest to say.
/// Dearer than the best: when and how cheap it was. As cheap as the best: only after [bestSeenMinDays] of memory,
/// and only when it was seen dearer (a price that never moved has no "best").
/// Prices of weighed products ([perKg]) are per kg, like the catalog's.
String? bestSeenText(BestSeen? b, double current, DateTime today, {bool perKg = false}) {
  if (b == null || !(current > 0)) return null;
  final t = _day(today);
  String dm(DateTime d) => '${d.day}.${d.month}';
  final kg = perKg ? ' לק״ג' : '';
  if (current > b.price + 0.005) {
    if (!b.day.isBefore(t)) return null; // seen cheaper earlier today: nothing to remember yet
    return 'הכי זול שראינו: ₪${_m(b.price)}$kg ב־${dm(b.day)}';
  }
  if (t.difference(b.since).inDays < bestSeenMinDays) return null;
  if (!(b.high > current + 0.005)) return null; // the price never moved: "best" says nothing
  return 'המחיר הכי טוב שראינו מאז ${dm(b.since)}';
}

String _m(double v) {
  final s = v.toStringAsFixed(2);
  return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
}

/// Reads the stored memory: (store, entries). Broken entries are skipped; a broken value reads as empty.
({String? store, Map<String, BestSeen> items}) decodeBestSeen(String? raw) {
  if (raw == null) return (store: null, items: {});
  try {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final out = <String, BestSeen>{};
    for (final e in (j['m'] as Map<String, dynamic>).entries) {
      try {
        out[e.key] = BestSeen.fromJson(e.value as Map<String, dynamic>);
      } catch (_) {}
    }
    return (store: j['s'] as String?, items: out);
  } catch (e) {
    debugPrint('stored "$bestSeenKey" unreadable: $e');
    return (store: null, items: {});
  }
}

String encodeBestSeen(String store, Map<String, BestSeen> items) =>
    jsonEncode({'s': store, 'm': items.map((k, v) => MapEntry(k, v.toJson()))});

/// Backup check: the stored text must read back whole.
void checkBestSeen(String raw) {
  final j = jsonDecode(raw) as Map<String, dynamic>;
  if (j['s'] is! String) throw const FormatException('no store');
  for (final v in (j['m'] as Map<String, dynamic>).values) {
    BestSeen.fromJson(v as Map<String, dynamic>);
  }
}

/// In-memory copy for the screens, kept in step with what [recordBestSeen] writes.
final ValueNotifier<({String? store, Map<String, BestSeen> items})> bestSeenMemory =
    ValueNotifier((store: null, items: const {}));

/// What the screens show for [code] in [store] at price [current]; null when there's nothing to say.
String? bestSeenLine(String store, String code, double current, {bool perKg = false, DateTime? today}) {
  final m = bestSeenMemory.value;
  if (m.store != store) return null;
  return bestSeenText(m.items[code], current, today ?? DateTime.now(), perKg: perKg);
}

/// The codes worth remembering: products the family has bought (with a barcode) and watched products.
/// Watched first, then the most bought, at most [limit] (the memory's cap, so it doesn't churn).
Set<String> bestSeenCodes(SharedPreferences prefs, {int limit = bestSeenCap}) {
  final watched = <String>[];
  try {
    final w = prefs.getString('watchlist');
    if (w != null) {
      for (final v in jsonDecode(w) as List) {
        final m = v as Map<String, dynamic>;
        if (m['type'] == 'product' && m['value'] is String) watched.add(m['value'] as String);
      }
    }
  } catch (_) {}
  final bought = <({String code, int n})>[];
  try {
    final b = prefs.getString('boughtCounts');
    if (b != null) {
      for (final v in (jsonDecode(b) as Map<String, dynamic>).values) {
        final m = v as Map<String, dynamic>;
        final code = m['code'];
        if (code is String && code.isNotEmpty) bought.add((code: code, n: (m['n'] as num?)?.toInt() ?? 0));
      }
    }
  } catch (_) {}
  return pickBestSeenCodes(watched, bought, limit: limit);
}

@visibleForTesting
Set<String> pickBestSeenCodes(List<String> watched, List<({String code, int n})> bought, {int limit = bestSeenCap}) {
  final out = <String>{};
  for (final c in watched) {
    if (out.length >= limit) return out;
    out.add(c);
  }
  final sorted = [...bought]..sort((a, b) => b.n.compareTo(a.n));
  for (final e in sorted) {
    if (out.length >= limit) break;
    out.add(e.code);
  }
  return out;
}

/// Folds [observed] prices for [store] into the stored memory. Another store's memory is kept as it is
/// (the family shops at one branch; a look at another one shouldn't wipe months of memory).
Future<void> recordBestSeen(
    SharedPreferences prefs, String store, Map<String, double> observed, DateTime day) async {
  if (observed.isEmpty) return;
  final cur = decodeBestSeen(prefs.getString(bestSeenKey));
  if (cur.store != null && cur.store != store && cur.items.isNotEmpty) return;
  final next = updateBestSeen(cur.items, observed, day);
  await prefs.setString(bestSeenKey, encodeBestSeen(store, next));
  bestSeenMemory.value = (store: store, items: next);
}

/// The store of the deals file on screen, for sheets that show a deal without knowing the store.
String? shownDealsStore;

/// The settings of the deals on screen, so the deal sheet skips deals with tags the user hid.
Settings? shownDealsSettings;

/// After the deals file loads: remember today's deal prices of the products this family buys or follows.
Future<void> recordBestSeenFromDeals(DealsFile file, Settings s) async {
  shownDealsStore = file.store;
  shownDealsSettings = s;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // the background check may have written since this isolate read the prefs
    final dealsById = liveDealsById(file.deals);
    await recordBestSeen(
        prefs, file.store, dealPricesFor(bestSeenCodes(prefs), dealsById, skipTags: s.hiddenTags), file.generated);
  } catch (e) {
    debugPrint('best seen: $e');
  }
}

/// Loads the stored memory into [bestSeenMemory] (startup, after a restore).
Future<void> loadBestSeen() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  bestSeenMemory.value = decodeBestSeen(prefs.getString(bestSeenKey));
}

/// From a catalog (background check): every remembered product's price today, deal or not.
Map<String, double> catalogPricesFor(Set<String> codes, Catalog catalog, Map<String, Deal> dealsById, Set<String> skipTags) {
  final out = <String, double>{};
  for (final code in codes) {
    final p = catalog.byCode[code];
    if (p == null) continue;
    out[code] = effectivePrice(p, dealsById, skipTags: skipTags).price;
  }
  return out;
}
