import 'dart:math' as math;

import 'catalog.dart';
import 'models.dart';

/// Tags of deals that need something extra at the register (coupon, club, card, basket minimum...).
/// The price history and price-drop alerts only count deals anyone gets. Same list as the pipeline.
const conditionalTags = {'coupon', 'club', 'credit', 'insurance', 'minBasket', 'complex', 'gift'};

/// 30-day price history of one store (history/<store>.json), decoded per product on demand.
class PriceHistory {
  final List<DateTime> days;
  final DateTime? dealSince;
  final Map<String, List> _rows;
  PriceHistory(this.days, this.dealSince, this._rows);

  static PriceHistory fromJson(Map<String, dynamic> j) {
    final cols = List<String>.from(j['cols'] as List);
    final iCode = cols.indexOf('code');
    return PriceHistory(
      [for (final d in j['days'] as List) DateTime.parse(d as String)],
      DateTime.tryParse((j['dealSince'] ?? '') as String),
      {for (final r in j['rows'] as List) (r as List)[iCode] as String: r},
    );
  }

  ProductHistory? of(String code) {
    final r = _rows[code];
    if (r == null || days.isEmpty) return null;
    List<double?> expand(List points, {required bool holdNull}) {
      final out = List<double?>.filled(days.length, null);
      var k = 0;
      double? cur;
      var started = false;
      for (var d = 0; d < days.length; d++) {
        while (k < points.length && ((points[k] as List)[0] as num).toInt() <= d) {
          cur = ((points[k] as List)[1] as num?)?.toDouble();
          started = true;
          k++;
        }
        out[d] = started || holdNull ? cur : null;
      }
      return out;
    }

    final regular = expand(r[1] as List, holdNull: false);
    final deal = expand(r[2] as List, holdNull: true);
    final since = dealSince;
    final effective = [
      for (var d = 0; d < days.length; d++)
        () {
          final reg = regular[d];
          final dl = since != null && days[d].isBefore(since) ? null : deal[d];
          if (reg == null) return dl;
          return dl == null ? reg : math.min(reg, dl);
        }(),
    ];
    var from = 0; // deal prices are known from dealSince on; before that only regular prices
    if (since != null) {
      while (from < days.length && days[from].isBefore(since)) {
        from++;
      }
    }
    return ProductHistory(days, regular, effective, from, since);
  }
}

/// Daily prices of one product: regular, and what you actually paid that day (deal included).
class ProductHistory {
  final List<DateTime> days;
  final List<double?> regular;
  final List<double?> effective;

  /// First day whose deal price is known. "Lowest" claims only use days from here on, so a deal that ran
  /// before deal prices were recorded doesn't make today's deal look like a record.
  final int dealsFrom;

  /// The day the pipeline started recording deal prices (null = for the whole history).
  final DateTime? dealSince;
  const ProductHistory(this.days, this.regular, this.effective, [this.dealsFrom = 0, this.dealSince]);

  /// Days of deal prices a "lowest in 30 days" or "worth waiting" claim needs.
  static const fullWindowDays = 30;

  /// Days of deal prices still missing for a full 30-day picture on [today]; 0 once it is full.
  /// Regular prices go further back, so the chart itself can be longer than this window.
  int dealDaysMissing(DateTime today) {
    final since = dealSince;
    if (since == null) return 0;
    // the pipeline keeps the last 30 days including today, so the day deal prices started counts too
    return math.max(0, fullWindowDays - (calendarDays(since, today) + 1));
  }

  /// True when deal prices cover the full 30-day window on [today].
  bool dealWindowFull(DateTime today) => dealDaysMissing(today) == 0;

  /// "19.12": when deal prices started being recorded.
  String get dealSinceLabel => dealSince == null ? '' : '${dealSince!.day}.${dealSince!.month}';

  /// Quiet note under the chart while the deal window fills, else null.
  String? fillingNote(DateTime today) {
    final n = dealDaysMissing(today);
    if (n == 0) return null;
    final left = n == 1 ? 'עוד יום' : n == 2 ? 'עוד יומיים' : 'עוד $n ימים';
    return 'מחירי מבצע נאספים מ־$dealSinceLabel · $left לתמונה מלאה';
  }

  /// Name of the window the "lowest" claims cover: the full 30 days, or only since deal prices are known.
  String lowestLabel(DateTime today, {String full = 'הכי זול ב־30 יום'}) =>
      dealWindowFull(today) ? full : 'הכי זול מאז $dealSinceLabel';

  Iterable<double> get _known => effective.skip(dealsFrom).whereType<double>();

  /// Calendar days the chart covers, first known price to the last (a missed pipeline run leaves a gap
  /// in [days], so counting entries undercounts).
  int get chartDays {
    final first = effective.indexWhere((v) => v != null);
    final last = effective.lastIndexWhere((v) => v != null);
    if (first < 0) return 0;
    return calendarDays(days[first], days[last]) + 1;
  }

  /// Days that count for "lowest" (the history grows by one a day).
  int get knownDays => _known.length;

  double? get lowest => _known.isEmpty ? null : _known.reduce(math.min);
  double? get highest => _known.isEmpty ? null : _known.reduce(math.max);

  /// The (last) day the lowest price was seen.
  DateTime? get lowestDay {
    final lo = lowest;
    if (lo == null) return null;
    for (var d = days.length - 1; d >= dealsFrom; d--) {
      if (effective[d] != null && (effective[d]! - lo).abs() < 0.005) return days[d];
    }
    return null;
  }

  /// Stretches of days the product was cheaper than its regular price (deal days), oldest first.
  List<({int from, int to, double price})> get dealRuns {
    final out = <({int from, int to, double price})>[];
    int? start;
    var lowest = double.infinity;
    for (var d = dealsFrom; d <= days.length; d++) {
      final onDeal = d < days.length &&
          effective[d] != null &&
          regular[d] != null &&
          effective[d]! < regular[d]! - 0.005;
      if (onDeal) {
        start ??= d;
        if (effective[d]! < lowest) lowest = effective[d]!;
      } else if (start != null) {
        out.add((from: start, to: d - 1, price: lowest));
        start = null;
        lowest = double.infinity;
      }
    }
    return out;
  }

  /// "Worth waiting?": when the product isn't on deal today but was recently, a short hint; null otherwise.
  String? waitHint({required bool onDealNow, DateTime? today}) {
    if (onDealNow || days.isEmpty) return null;
    final runs = dealRuns;
    if (runs.isEmpty) return null;
    final last = runs.last;
    final t = today ?? DateTime.now();
    final ago = calendarDays(days[last.to], t);
    if (ago <= 0) return null;
    final when = ago == 1 ? 'אתמול' : 'לפני $ago ימים';
    if (!dealWindowFull(t)) {
      // too few days of deal prices to say how often it comes back, or to advise waiting
      final times = switch (runs.length) {
        1 => '',
        2 => ' (פעמיים מאז $dealSinceLabel)',
        final n => ' ($n פעמים מאז $dealSinceLabel)',
      };
      return 'היה במבצע $when ב־₪${_m(last.price)}$times. ייתכן שהמבצע יחזור.';
    }
    if (runs.length >= 2) {
      final gaps = [for (var k = 1; k < runs.length; k++) calendarDays(days[runs[k - 1].from], days[runs[k].from])];
      final every = (gaps.reduce((a, b) => a + b) / gaps.length).round();
      return 'היה במבצע $when ב־₪${_m(last.price)}, ובערך כל $every ימים. אם זה לא דחוף, כדאי לחכות.';
    }
    return 'היה במבצע $when ב־₪${_m(last.price)}. ייתכן שהמבצע יחזור.';
  }

  static String _m(double v) {
    final s = v.toStringAsFixed(2);
    return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
  }

  /// True when [now] is the lowest price of the window and the price did move (so the claim means something).
  bool isLowest(double now) {
    final lo = lowest, hi = highest;
    if (lo == null || hi == null || knownDays < 7 || hi - lo < 0.05) return false;
    return now <= lo + 0.005;
  }
}

/// Today's price as the history counts it: the cheapest deal anyone gets at the register (no coupon, club,
/// card, perk or basket minimum, plus anything in [skipTags]), else the regular price.
/// Looks at every deal on the product, not only the one the catalog row points to.
({double price, Deal? deal}) plainPrice(Product p, Map<String, Deal> dealsById, {Set<String> skipTags = const {}}) {
  var best = p.price;
  Deal? bestDeal;
  for (final e in dealsFor(p.code, dealsById)) {
    if (e.item.complex || e.deal.tags.any(conditionalTags.contains) || e.deal.tags.any(skipTags.contains)) continue;
    if (e.item.promo < best - 0.001) {
      best = e.item.promo;
      bestDeal = e.deal;
    }
  }
  return (price: best, deal: bestDeal);
}

/// "Our basket": how the regular prices of what this family buys moved over the history window,
/// each product weighted by how often it is bought. Null with fewer than 3 products to compare.
({double pct, List<({String name, double pct})> up})? basketInflation(
    PriceHistory h, List<({String code, String name, int weight})> products) {
  var before = 0.0, now = 0.0, used = 0;
  final moves = <({String name, double pct})>[];
  for (final p in products) {
    final ph = h.of(p.code);
    if (ph == null) continue;
    final known = ph.regular.whereType<double>().toList();
    if (known.length < 2 || known.first <= 0) continue;
    used++;
    before += known.first * p.weight;
    now += known.last * p.weight;
    final pct = (known.last / known.first - 1) * 100;
    if (pct.abs() >= 0.5) moves.add((name: p.name, pct: pct));
  }
  if (used < 3 || before <= 0) return null;
  moves.sort((a, b) => b.pct.compareTo(a.pct));
  return (pct: (now / before - 1) * 100, up: moves.where((m) => m.pct > 0).take(3).toList());
}

/// What the product cost (deal included) on the day of [t], or null when that day isn't in the history,
/// or falls before deal prices were recorded (a deal may have run then, so "it got cheaper" would be a guess).
double? priceOn(ProductHistory h, DateTime t) {
  final day = DateTime(t.year, t.month, t.day);
  final since = h.dealSince;
  if (since != null && day.isBefore(DateTime(since.year, since.month, since.day))) return null;
  double? out;
  for (var d = 0; d < h.days.length; d++) {
    if (h.days[d].isAfter(day)) break;
    out = h.effective[d] ?? out;
  }
  return h.days.isEmpty || h.days.first.isAfter(day) ? null : out;
}
