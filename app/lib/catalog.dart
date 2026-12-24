import 'models.dart';
import 'search_rank.dart';
import 'tidy.dart';

/// One product in the store catalog (compact rows from catalog/<store>.json).
class Product {
  final String code;
  final String name;
  final String manuf;

  /// The maker column, which may be a factory or an importer: the price files write "לא ידוע" where they have none.
  String get maker => manuf.trim() == 'לא ידוע' ? '' : manuf;

  /// The name and the brand to show. [name] stays the price file's own: it is what is saved, and what rules read.
  String get title => shownName(code, name);
  String get brand => switch (tidyProducts.byCode[code]) { null => maker, final t => t.brand ?? '' };
  final double price;
  final String? unit;
  final double? perUnit;
  final List<String> cats;
  final String? promoId;
  final double? min30; // lowest regular price in the last 30 days, when lower than today's
  final String? newSince; // "2026-12-17": first seen in this store in the last two weeks
  final bool weighted; // sold by weight: price is per kg
  /// Pack got smaller in the last 30 days at about the same price: (before, now, % dearer per unit, date).
  final ({double from, double to, double pct, String at})? shrink;
  late final String searchText = plainText('$name $manuf $code'); // code: search by barcode too
  late final List<String> nameWords = wordsOf(name);

  /// The tidy name has words that the price file cuts, and the brand; null when there is none. Read only when the
  /// file's own name doesn't have what was typed, so it adds results and doesn't reorder the rest.
  late final ({String text, List<String> words})? tidy =
      title == name ? null : (text: plainText('$title $brand $manuf'), words: wordsOf(title));
  late final List<String> makerWords = wordsOf(manuf);

  Product(this.code, this.name, this.manuf, this.price, this.unit, this.perUnit, this.cats, this.promoId,
      [this.min30, this.newSince, this.weighted = false, this.shrink]);
}

class Catalog {
  final List<Product> products;
  final Map<String, Product> byCode;
  final DateTime? generated; // when the file was built; the store's deals file carries the same time
  Catalog(this.products, {this.generated}) : byCode = {for (final p in products) p.code: p};

  /// A scanned barcode: exact first, then the same number with or without leading zeros
  /// (a 12-digit UPC-A on the pack is the 13-digit EAN "0…" in the price files, and the other way round).
  Product? scanned(String code) {
    final hit = byCode[code];
    if (hit != null) return hit;
    final bare = code.replaceFirst(RegExp(r'^0+'), '');
    if (bare.isEmpty) return null;
    for (final c in [bare, bare.padLeft(12, '0'), bare.padLeft(13, '0'), bare.padLeft(14, '0')]) {
      final p = byCode[c];
      if (p != null) return p;
    }
    return null;
  }

  static Catalog fromJson(Map<String, dynamic> j) {
    final cols = List<String>.from(j['cols'] as List);
    int ix(String c) => cols.indexOf(c);
    final iCode = ix('code'), iName = ix('name'), iManuf = ix('manuf'), iPrice = ix('price');
    final iUnit = ix('unit'), iPU = ix('perUnit'), iCats = ix('cats'), iPromo = ix('promoId');
    final iMin30 = ix('min30'), iNew = ix('new'), iW = ix('w'), iShrink = ix('shrink');
    final out = <Product>[];
    for (final r in (j['rows'] as List)) {
      final row = r as List;
      out.add(Product(
        row[iCode] as String,
        row[iName] as String,
        (row[iManuf] ?? '') as String,
        (row[iPrice] as num).toDouble(),
        row[iUnit] as String?,
        (row[iPU] as num?)?.toDouble(),
        List<String>.from((row[iCats] ?? const []) as List),
        row[iPromo] as String?,
        iMin30 < 0 ? null : (row[iMin30] as num?)?.toDouble(),
        iNew < 0 || row.length <= iNew ? null : row[iNew] as String?,
        iW >= 0 && row.length > iW && row[iW] == 1,
        iShrink < 0 || row.length <= iShrink || row[iShrink] is! List ? null : _shrink(row[iShrink] as List),
      ));
    }
    return Catalog(out, generated: DateTime.tryParse('${j['generated']}')?.toLocal());
  }

  static ({double from, double to, double pct, String at})? _shrink(List s) {
    if (s.length < 4 || s[0] is! num || s[1] is! num || s[2] is! num) return null;
    return (from: (s[0] as num).toDouble(), to: (s[1] as num).toDouble(), pct: (s[2] as num).toDouble(), at: '${s[3]}');
  }

  /// Products that arrived in the store in the last two weeks, newest first.
  late final List<Product> newProducts = products.where((p) => p.newSince != null).toList()
    ..sort((a, b) => b.newSince!.compareTo(a.newSince!));

  /// Screens call [search] from build(), so the same query runs on every rebuild (list polling, typing in
  /// another field). Recent results are kept; the catalog itself never changes after loading.
  final _searchCache = <String, List<Product>>{};

  /// Products matching every word of [q], the likeliest meaning first (see [SearchQuery]).
  /// [bought]: barcodes this family has bought, put first among equally good matches.
  /// With [dealsById] (live deals), "on promotion" means a deal [effectivePrice] would use, skipping
  /// [skipTags]; without it, the catalog row's promoId, which can point to a deal that ended or is hidden.
  List<Product> search(String q,
      {int limit = 8, bool onPromoOnly = false, Map<String, Deal>? dealsById, Set<String> skipTags = const {}, Set<String> bought = const {}}) {
    // a refreshed deals file is a new map, so old results don't come back for it
    final dealsKey = dealsById == null ? '' : '${identityHashCode(dealsById)}:${(skipTags.toList()..sort()).join(',')}';
    final key = '$limit|$onPromoOnly|$dealsKey|${Object.hashAllUnordered(bought)}|$q';
    final cached = _searchCache.remove(key);
    if (cached != null) return _searchCache[key] = cached; // re-insert: most recent last
    final bool Function(Product) onPromo = dealsById == null
        ? (p) => p.promoId != null
        : (p) => effectivePrice(p, dealsById, skipTags: skipTags).deal != null;
    final r = _search(q, limit, onPromoOnly, onPromo, bought);
    if (_searchCache.length >= 40) _searchCache.remove(_searchCache.keys.first);
    return _searchCache[key] = r;
  }

  List<Product> _search(
      String q, int limit, bool onPromoOnly, bool Function(Product) onPromo, Set<String> bought) {
    final query = SearchQuery(q);
    if (query.isEmpty) return const [];
    // ranked before the promo filter: what the words mean doesn't depend on what is on sale
    final ranked = query.rank(products.where(query.matches).toList(), onPromo: onPromo, bought: bought);
    return (onPromoOnly ? ranked.where(onPromo) : ranked).take(limit).toList();
  }
}

/// How many of [qty] units get the deal price: "2 ב־10" only counts full pairs, and units past the deal's limit
/// pay the regular price. A limit smaller than the pack size counts packs ("limit 1" on "buy 4").
int dealUnits(Deal deal, int qty) {
  final buy = deal.buyQty.round() < 1 ? 1 : deal.buyQty.round();
  var units = (qty ~/ buy) * buy;
  final lim = deal.limit;
  if (lim != null && lim > 0) {
    final cap = lim < buy ? lim * buy : (lim ~/ buy) * buy;
    if (units > cap) units = cap;
  }
  return units;
}

/// What a list line really costs at the till, and how much of that is saved by the deal.
/// [groupQty] is how many units of the same deal are in the basket altogether ("2 ב־10, any flavour": one of
/// each flavour still gets the deal); the deal units are shared between the lines in proportion.
({double cost, double saved}) lineCost(({double price, Deal? deal, DealItem? item}) ep, double amount,
    {bool byWeight = false, int? groupQty}) {
  final it = ep.item, d = ep.deal;
  if (it == null || d == null) return (cost: ep.price * amount, saved: 0);
  if (byWeight) return (cost: it.promo * amount, saved: (it.regular - it.promo) * amount);
  final n = amount.round();
  final g = groupQty == null || groupQty < n ? n : groupQty;
  if (g <= 0) return (cost: 0, saved: 0);
  final buy = d.buyQty.round() < 1 ? 1 : d.buyQty.round();
  final share = n / g;
  final u = dealUnits(d, g) * share; // this line's part of the deal units
  final dealCost = d.buyQty > 1 ? u / buy * snapDealTotal(it.promo, d.buyQty) : u * it.promo;
  return (cost: dealCost + (n - u) * it.regular, saved: u * it.regular - dealCost);
}

final _dealIndex = Expando<Map<String, List<({Deal deal, DealItem item})>>>();

/// Every deal line per barcode, built once per deals map.
List<({Deal deal, DealItem item})> dealsFor(String code, Map<String, Deal> dealsById) {
  final index = _dealIndex[dealsById] ??= () {
    final m = <String, List<({Deal deal, DealItem item})>>{};
    for (final d in dealsById.values) {
      for (final it in d.items) {
        (m[it.code] ??= []).add((deal: d, item: it));
      }
    }
    return m;
  }();
  return index[code] ?? const [];
}

/// Today's price of [p]: the best deal it is on, else the regular price.
/// Looks at every deal on the barcode, not only the one the catalog row points to (the pipeline keeps just the
/// first). Deals carrying any of [skipTags] (e.g. coupons that need clipping, perks the user hid) don't count.
/// Deals are compared by unit price; with [qty] they are compared by what [qty] units really cost
/// ("2 ב־22" doesn't help a single unit when another deal sells it at 12), unit price breaking ties.
/// [groupQty] says how many units in the basket a deal covers altogether ("any flavour"), so a pair made of
/// two flavours still counts.
({double price, Deal? deal, DealItem? item}) effectivePrice(Product p, Map<String, Deal> dealsById,
    {Set<String> skipTags = const {}, double? qty, int Function(Deal d)? groupQty}) {
  ({double price, Deal? deal, DealItem? item})? best;
  double? bestCost;
  for (final e in dealsFor(p.code, dealsById)) {
    final d = e.deal, it = e.item;
    if (d.isComplex || it.complex || d.tags.any(skipTags.contains)) continue;
    final cand = (price: it.promo, deal: d, item: it);
    final cost = qty == null ? it.promo : lineCost(cand, qty, groupQty: groupQty?.call(d)).cost;
    if (best == null ||
        cost < bestCost! - 0.001 ||
        (cost < bestCost + 0.001 &&
            (it.promo < best.price - 0.001 || (it.promo < best.price + 0.001 && d.id == p.promoId)))) {
      best = cand;
      bestCost = cost;
    }
  }
  return best ?? (price: p.price, deal: null, item: null);
}

/// One priced line of a basket: the deal it takes, what it costs and saves, and for a "buy N" deal how many units
/// of that deal the whole basket holds ([group], null when the deal isn't counted as a group).
typedef BasketPrice = ({({double price, Deal? deal, DealItem? item}) ep, double cost, double saved, int? group});

/// Prices every line of a basket so the deal each line takes and the group count it is charged by agree.
/// [lines] are (product, amount, sold by weight). Each line first picks its deal counting every line the deal covers
/// ("2 ב־10, any flavour"); then the groups are counted from what the lines actually picked, and a line whose group
/// deal no longer pays on that count (its partner took another deal) moves to its best price on its own, but only
/// when that lowers the whole basket's total. Repeats until nothing changes, so the total is never above the first
/// pick's (the old list behaviour).
List<BasketPrice> priceBasket(List<({Product p, double amount, bool byWeight})> lines, Map<String, Deal> dealsById,
    {Set<String> skipTags = const {}}) {
  bool grouped(({Product p, double amount, bool byWeight}) l, Deal? d) => !l.byWeight && d != null && d.buyQty > 1;
  int units(({Product p, double amount, bool byWeight}) l) => l.byWeight ? 0 : l.amount.round();
  // optimistic first pick: a deal's group is every unit in the basket it covers
  final eps = [
    for (final l in lines)
      effectivePrice(l.p, dealsById, skipTags: skipTags, qty: l.byWeight ? null : l.amount, groupQty: (d) {
        final codes = {for (final it in d.items) it.code};
        var n = 0;
        for (final x in lines) {
          if (codes.contains(x.p.code)) n += units(x);
        }
        return n;
      }),
  ];
  Map<String, int> groups() {
    final g = <String, int>{};
    for (var k = 0; k < lines.length; k++) {
      final d = eps[k].deal;
      if (grouped(lines[k], d)) g[d!.id] = (g[d.id] ?? 0) + units(lines[k]);
    }
    return g;
  }

  var g = groups();
  // what the whole basket costs with the current picks (groups recounted from them)
  double total() {
    g = groups();
    var t = 0.0;
    for (var k = 0; k < lines.length; k++) {
      final l = lines[k], ep = eps[k];
      t += lineCost(ep, l.amount, byWeight: l.byWeight, groupQty: grouped(l, ep.deal) ? g[ep.deal!.id] : null).cost;
    }
    return t;
  }

  var cur = total();
  for (var round = 0; round < 6; round++) {
    var changed = false;
    for (var k = 0; k < lines.length; k++) {
      final l = lines[k], old = eps[k];
      if (!grouped(l, old.deal)) continue;
      final alone = effectivePrice(l.p, dealsById, skipTags: skipTags, qty: l.amount);
      if (alone.deal?.id == old.deal!.id) continue; // same deal either way: the shared group count is what the till does
      // judged on the whole basket: leaving a group can break the partners left behind or crowd the deal it joins
      eps[k] = alone;
      final t = total();
      if (t < cur - 0.001) {
        cur = t;
        changed = true;
      } else {
        eps[k] = old;
      }
    }
    if (!changed) break;
  }
  g = groups();
  return [
    for (var k = 0; k < lines.length; k++)
      () {
        final l = lines[k], ep = eps[k];
        final group = grouped(l, ep.deal) ? g[ep.deal!.id] : null;
        final c = lineCost(ep, l.amount, byWeight: l.byWeight, groupQty: group);
        return (ep: ep, cost: c.cost, saved: c.saved, group: group);
      }(),
  ];
}
