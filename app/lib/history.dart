import 'dart:math' as math;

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
    return ProductHistory(days, regular, effective);
  }
}

/// Daily prices of one product: regular, and what you actually paid that day (deal included).
class ProductHistory {
  final List<DateTime> days;
  final List<double?> regular;
  final List<double?> effective;
  const ProductHistory(this.days, this.regular, this.effective);

  Iterable<double> get _known => effective.whereType<double>();

  /// Days with a known price (the history grows by one a day).
  int get knownDays => _known.length;

  double? get lowest => _known.isEmpty ? null : _known.reduce(math.min);
  double? get highest => _known.isEmpty ? null : _known.reduce(math.max);

  /// The (last) day the lowest price was seen.
  DateTime? get lowestDay {
    final lo = lowest;
    if (lo == null) return null;
    for (var d = days.length - 1; d >= 0; d--) {
      if (effective[d] != null && (effective[d]! - lo).abs() < 0.005) return days[d];
    }
    return null;
  }

  /// True when [now] is the lowest price of the window and the price did move (so the claim means something).
  bool isLowest(double now) {
    final lo = lowest, hi = highest;
    if (lo == null || hi == null || knownDays < 7 || hi - lo < 0.05) return false;
    return now <= lo + 0.005;
  }
}
