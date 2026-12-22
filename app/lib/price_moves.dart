import 'catalog.dart';
import 'history.dart';
import 'models.dart';

/// One product whose regular (shelf) price is different from what it was a week ago.
class PriceMove {
  final Product product;
  final double from;

  /// The first day of the current price.
  final DateTime since;

  /// Regular price per history day (null before the product appeared), for the little line.
  final List<double?> series;
  final List<DateTime> days;
  const PriceMove(this.product, this.from, this.since, this.series, this.days);

  double get to => product.price;
  bool get down => to < from;
  double get pct => (to - from).abs() / from * 100;
}

class PriceMoves {
  /// Biggest change first.
  final List<PriceMove> moves;

  /// Jumps too big to believe (×3 or more either way), left out: most likely a typo in the price file.
  final int suspicious;

  /// The last day of the history; null when it doesn't go a week back yet.
  final DateTime? asOf;
  const PriceMoves(this.moves, this.suspicious, this.asOf);
}

const movesDays = 7;
const _minPct = 2.0;
const _minShekels = 0.095; // ten agorot, with room for how doubles subtract
const _unbelievable = 3.0;

/// What moved in the week up to the history's last day: today's price against the one a week earlier, so a price
/// that went and came back doesn't count. Only products in [cat] whose history agrees with the catalog's price
/// (a copy of one file older than the other would show a change the product sheet doesn't).
PriceMoves priceMoves(PriceHistory h, Catalog cat) {
  var base = -1; // the last day that is at least a week before the newest one
  for (var d = 0; d < h.days.length; d++) {
    if (calendarDays(h.days[d], h.days.last) >= movesDays) base = d;
  }
  if (base < 0) return const PriceMoves([], 0, null);
  final out = <PriceMove>[];
  var suspicious = 0;
  for (final p in cat.products) {
    final series = h.of(p.code)?.regular;
    if (series == null) continue;
    final before = series[base], now = series.last;
    if (before == null || now == null || before <= 0 || p.price <= 0 || (now - p.price).abs() > 0.005) continue;
    final diff = (p.price - before).abs();
    if (diff < _minShekels || diff / before * 100 < _minPct) continue;
    if (p.price >= before * _unbelievable || before >= p.price * _unbelievable) {
      suspicious++;
      continue;
    }
    var i = series.length - 1;
    while (i > 0 && series[i - 1] == now) {
      i--;
    }
    out.add(PriceMove(p, before, h.days[i], series, h.days));
  }
  out.sort((a, b) {
    final c = b.pct.compareTo(a.pct);
    return c != 0 ? c : a.product.name.compareTo(b.product.name);
  });
  return PriceMoves(out, suspicious, h.days.last);
}

/// "3 מוצרים הוזלו" / "מוצר אחד התייקר".
String movedCount(int n, {required bool down}) => n == 1
    ? 'מוצר אחד ${down ? 'הוזל' : 'התייקר'}'
    : '$n מוצרים ${down ? 'הוזלו' : 'התייקרו'}';
