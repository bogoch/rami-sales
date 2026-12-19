import 'catalog.dart';
import 'models.dart';

/// Price per kg / litre / unit today: the deal's unit price when the product is on a deal that counts.
double? effectivePerUnit(Product p, Map<String, Deal> dealsById, {Set<String> skipTags = const {}}) {
  if (p.perUnit == null || p.unit == null) return null;
  final ep = effectivePrice(p, dealsById, skipTags: skipTags);
  if (ep.item == null || p.price <= 0) return p.perUnit;
  return ep.item!.promoPU ?? p.perUnit! * ep.price / p.price;
}

/// A cheaper product of the same kind, compared by price per kg / litre / unit.
class Alternative {
  final Product product;
  final double perUnit; // effective, today
  final double pctCheaper; // vs. the original's effective per-unit price, 0-100
  const Alternative(this.product, this.perUnit, this.pctCheaper);
}

final _nonWord = RegExp(r'[^\u0590-\u05FFa-zA-Z]');

/// The word a product name starts with, which in Rami Levy's files is almost always the kind of product
/// ("חלב תנובה 3%", "במבה אסם 80 גרם"). Null for names that start with a number or a single letter.
String? kindWord(String name) {
  for (final raw in name.split(RegExp(r'\s+'))) {
    final w = raw.replaceAll(_nonWord, '');
    if (w.length >= 2) return w;
    if (raw.isNotEmpty) return null; // a number or a stray letter comes first: no reliable kind
  }
  return null;
}

final _byKind = Expando<Map<String, List<Product>>>();

Map<String, List<Product>> _kindIndex(Catalog c) => _byKind[c] ??= () {
      final m = <String, List<Product>>{};
      for (final p in c.products) {
        final k = kindWord(p.name);
        if (k != null && p.perUnit != null) (m[k] ??= []).add(p);
      }
      return m;
    }();

/// Up to [limit] products of the same kind that are at least [minPct]% cheaper per kg / litre / unit today.
///
/// "Same kind" = same first word and same unit, plus a shared category when the product has one
/// (so "חלב שקדים" is not offered instead of cow's milk). Without a category the first two words must match.
List<Alternative> cheaperAlternatives(
  Product p,
  Catalog catalog,
  Map<String, Deal> dealsById, {
  Set<String> skipTags = const {},
  int limit = 3,
  double minPct = 5,
}) {
  final base = effectivePerUnit(p, dealsById, skipTags: skipTags);
  final kind = kindWord(p.name);
  if (base == null || !base.isFinite || base <= 0 || kind == null) return const [];
  final cats = p.cats.toSet();
  String two(String n) => n.split(RegExp(r'\s+')).take(2).join(' ');
  final out = <Alternative>[];
  for (final q in _kindIndex(catalog)[kind] ?? const <Product>[]) {
    if (q.code == p.code || q.unit != p.unit) continue;
    if (cats.isNotEmpty ? !q.cats.any(cats.contains) : (q.cats.isNotEmpty || two(q.name) != two(p.name))) continue;
    final pu = effectivePerUnit(q, dealsById, skipTags: skipTags);
    if (pu == null || !pu.isFinite || pu <= 0) continue;
    final pct = (1 - pu / base) * 100;
    if (pct >= minPct) out.add(Alternative(q, pu, pct));
  }
  out.sort((a, b) => a.perUnit.compareTo(b.perUnit));
  return out.take(limit).toList();
}

/// Store departments in the order most people walk a Rami Levy branch; anything unknown goes last.
const departmentOrder = [
  'פירות וירקות',
  'לחם ומאפים',
  'מוצרי חלב וביצים',
  'בשר ודגים',
  'מזווה',
  'חטיפים ומתוקים',
  'שתייה',
  'קפואים',
  'בית וטיפוח',
];
const otherDepartment = 'אחר';

int departmentRank(String dept) {
  final i = departmentOrder.indexOf(dept);
  return i < 0 ? departmentOrder.length : i;
}

/// Deals that match free text the way the deals search does (every word appears), best first.
List<Deal> dealsMatchingText(String text, Iterable<Deal> deals, {Set<String> hiddenTags = const {}, int limit = 6}) {
  final words = text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.length >= 2).toList();
  if (words.isEmpty) return const [];
  final hits = deals
      .where((d) =>
          !d.isComplex &&
          !d.tags.any(hiddenTags.contains) &&
          !(hiddenTags.contains('inflated') && d.inflated) &&
          words.every(d.searchText.contains))
      .toList()
    ..sort((a, b) => b.pct.compareTo(a.pct));
  return hits.take(limit).toList();
}
