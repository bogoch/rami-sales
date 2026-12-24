import 'catalog.dart';
import 'models.dart';
import 'tidy.dart';
import 'watch.dart';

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

/// The real words of a name, numbers and stray letters dropped: "קפה נמס 200 גרם" → [קפה, נמס, גרם].
List<String> _nameWords(String name) => [
      for (final raw in name.toLowerCase().split(RegExp(r'\s+')))
        if (raw.replaceAll(_nonWord, '') case final w when w.length >= 2) w,
    ];

/// Size and pack words that say nothing about what the product is.
const _sizeWords = {'גרם', 'גר', 'גרמ', 'קג', 'קילו', 'ליטר', 'ליט', 'מל', 'יח', 'יחידות', 'במשקל', 'מארז', 'ארוז'};

final _typesByKind = Expando<Map<String, Set<String>>>();

/// For each kind, the words that split it into types that don't replace each other: קפה → נמס / טורקי / מגורען,
/// שמן → זית / קנולה / שומשום, טונה → במים / בשמן. A type word follows the kind in products of at least two
/// known manufacturers, or comes right after it in at least two products ("שמן שומשום"). Brands ("עלית",
/// "תנובה", any word of a manufacturer's name) never count as a type.
Map<String, Set<String>> _kindTypes(Catalog c) => _typesByKind[c] ??= () {
      final brandWords = <String>{for (final p in c.products) ..._nameWords(p.manuf)};
      final out = <String, Set<String>>{};
      _kindIndex(c).forEach((kind, products) {
        final makers = <String, Set<String>>{};
        final second = <String, int>{};
        for (final p in products) {
          final all = _nameWords(p.name);
          final words = all.skip(1).where((w) => !_sizeWords.contains(w) && !brandWords.contains(w)).toList();
          if (all.length > 1 && words.isNotEmpty && words.first == all[1]) second[all[1]] = (second[all[1]] ?? 0) + 1;
          final m = p.manuf.trim();
          if (m.isEmpty || m == 'לא ידוע') continue;
          for (final w in words) {
            (makers[w] ??= {}).add(m);
          }
        }
        final types = {
          for (final e in makers.entries)
            if (e.value.length >= 2) e.key,
          for (final e in second.entries)
            if (e.value >= 2) e.key,
        };
        if (types.isNotEmpty) out[kind] = types;
      });
      return out;
    }();

/// Up to [limit] products of the same kind that are at least [minPct]% cheaper per kg / litre / unit today.
///
/// "Same kind" = same first word and same unit, plus a shared category when the product has one
/// (so "חלב שקדים" is not offered instead of cow's milk). Without a category the first two words must match.
/// When the kind comes in types ([_kindTypes]), both names must share a type word or both have none, so
/// instant coffee is never "replaced" by Turkish or black coffee. Products of the same group in products.json count
/// whatever their names, and come first.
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
  final group = {...tidyProducts.standIns(p.code)};
  if (base == null || !base.isFinite || base <= 0 || (kind == null && group.isEmpty)) return const [];
  final cats = p.cats.toSet();
  String two(String n) => n.split(RegExp(r'\s+')).take(2).join(' ');
  final types = _kindTypes(catalog)[kind] ?? const <String>{};
  Set<String> typeOf(Product x) => types.isEmpty ? const {} : _nameWords(x.name).skip(1).where(types.contains).toSet();
  final mine = typeOf(p);
  final out = <Alternative>[];
  for (final q in {
    for (final code in group)
      if (catalog.byCode[code] case final q?) q,
    ...?_kindIndex(catalog)[kind],
  }) {
    if (q.code == p.code || q.unit != p.unit) continue;
    final known = group.contains(q.code);
    if (!known && (cats.isNotEmpty ? !q.cats.any(cats.contains) : (q.cats.isNotEmpty || two(q.name) != two(p.name)))) continue;
    final theirs = typeOf(q);
    if (!known && (mine.isNotEmpty || theirs.isNotEmpty) && !mine.any(theirs.contains)) continue;
    final pu = effectivePerUnit(q, dealsById, skipTags: skipTags);
    if (pu == null || !pu.isFinite || pu <= 0) continue;
    final pct = (1 - pu / base) * 100;
    if (pct >= minPct) out.add(Alternative(q, pu, pct));
  }
  out.sort((a, b) {
    final known = (group.contains(b.product.code) ? 1 : 0) - (group.contains(a.product.code) ? 1 : 0);
    return known != 0 ? known : a.perUnit.compareTo(b.perUnit);
  });
  return out.take(limit).toList();
}

/// Sold the same way (packed or by weight), and a pack of half to twice the size.
bool _similarPack(Product p, Product q) {
  double size(Product x) => x.price / x.perUnit!; // only products with a price per unit are compared
  if (q.weighted != p.weighted) return false;
  final r = p.weighted ? 1 : size(q) / size(p);
  return r >= 0.5 && r <= 2;
}

/// Barcodes of the products that are the same thing as [p] in another make, up to twice its price per unit.
Set<String> sameKind(Product p, Catalog catalog) => {
      for (final a in cheaperAlternatives(p, catalog, const {}, limit: catalog.products.length, minPct: -100))
        if (_similarPack(p, a.product)) a.product.code
    };

/// What to take instead of a product that isn't on the shelf: the best priced one of the same kind, also when it
/// costs a little more per kg / litre / unit. Sold the same way (packed or by weight), and a pack of half to twice
/// the size, since it takes the row's quantity. [skip]: barcodes that are on the list already or weren't there either.
Product? shelfAlternative(Product p, Catalog catalog, Map<String, Deal> dealsById,
    {Set<String> skipTags = const {}, Set<String> skip = const {}}) {
  return cheaperAlternatives(p, catalog, dealsById, skipTags: skipTags, limit: catalog.products.length, minPct: -30)
      .map((a) => a.product)
      .where((q) => !skip.contains(q.code) && _similarPack(p, q))
      .firstOrNull;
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

/// The order [departmentRank] uses: [departmentOrder], or the family's own walk once store mode has learned it
/// (always a reordering of [departmentOrder]; see aisle_order.dart).
List<String> departmentOrderInUse = departmentOrder;

int departmentRank(String dept) {
  final i = departmentOrderInUse.indexOf(dept);
  return i < 0 ? departmentOrder.length : i;
}

/// Words that come before the product kind in deal names ("קופון חלב תנובה", "מארז במבה", "קפסולות קפה").
const _leadIns = {
  'קופון',
  'מארז',
  'מארזי',
  'שלישייה',
  'שלישיית',
  'שלישיה',
  'רביעייה',
  'רביעיית',
  'זוג',
  'מגוון',
  'קפסולות'
};

final _wordSplit = RegExp(r'[^\u0590-\u05FFa-zA-Z]+');

/// The real words of a deal or product name, skipping numbers and lead-ins: "קופון חלב תנובה" → [חלב, תנובה].
Iterable<String> _realWords(String name) =>
    name.toLowerCase().split(_wordSplit).where((w) => w.length >= 2 && !_leadIns.contains(w));

/// Cuts and forms that come before the kind of product: "כנפיים עוף", "פילה סלמון", "נקניקיות עוף".
const _cutWords = {
  'חזה', 'כנפיים', 'שוקיים', 'ירכיים', 'כרעיים', 'כבד', 'לבבות', 'שניצל', 'שניצלונים', 'נקניקיות', 'נקניק', //
  'קציצות', 'פרוסות', 'נתחי', 'נתחוני', 'פילה', 'סטייק', 'קוביות', 'פרגיות', 'המבורגר',
};

/// How well a name fits [word]: 0 = starts with it, 1 = a cut of it ("חזה עוף"), null = neither.
int? _leadRank(String name, String word) {
  final w = _realWords(name).take(2).toList();
  if (w.isEmpty) return null;
  if (textWatchMatches(word, w[0])) return 0;
  if (w.length == 2 && _cutWords.contains(w[0]) && textWatchMatches(word, w[1])) return 1;
  return null;
}

/// Deals on a free-text list item ("חלב", "ביצים" typed or pasted), best first.
///
/// The item must match one name of the deal (its description or one product) in whole words, the way watch
/// alerts do ([textWatchMatches]): "חלב" doesn't hit חלבון, "שמן" doesn't hit "טונה בשמן". A one-word item also
/// needs that name to start with the word, so "חלב" gets "חלב תנובה 3%" and not "שוקולד חלב" or "ריבת חלב";
/// a cut of it ("כנפיים עוף", "פילה סלמון") also counts, ranked after.
/// Longer items ("גבינה צהובה") are specific enough on their own; names that start with them just come first.
List<Deal> dealsMatchingText(String text, Iterable<Deal> deals, {Set<String> hiddenTags = const {}, int limit = 6}) {
  final words = text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.length >= 2).toList();
  if (words.isEmpty) return const [];
  final query = words.join(' ');
  final strict = words.length == 1;
  final rankOf = <Deal, int>{};
  final hits = <Deal>[];
  for (final d in deals) {
    if (d.isComplex || d.tags.any(hiddenTags.contains) || (hiddenTags.contains('inflated') && d.inflated)) continue;
    if (!textWatchMatches(query, d.searchText)) continue; // cheap pre-check on the whole deal
    int? best;
    for (final n in [d.desc, ...d.items.map((e) => e.name)]) {
      if (!textWatchMatches(query, n.toLowerCase())) continue;
      final r = _leadRank(n, words.first) ?? 2;
      if (best == null || r < best) best = r;
      if (best == 0) break;
    }
    if (best == null || (strict && best == 2)) continue;
    rankOf[d] = best;
    hits.add(d);
  }
  hits.sort((a, b) {
    final r = rankOf[a]!.compareTo(rankOf[b]!);
    return r != 0 ? r : b.pct.compareTo(a.pct);
  });
  return hits.take(limit).toList();
}
