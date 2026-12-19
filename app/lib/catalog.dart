import 'models.dart';

/// One product in the store catalog (compact rows from catalog/<store>.json).
class Product {
  final String code;
  final String name;
  final String manuf;
  final double price;
  final String? unit;
  final double? perUnit;
  final List<String> cats;
  final String? promoId;
  final double? min30; // lowest regular price in the last 30 days, when lower than today's
  final String? newSince; // "2026-12-17": first seen in this store in the last two weeks
  late final String _search = '$name $manuf $code'.toLowerCase(); // code: search by barcode too

  Product(this.code, this.name, this.manuf, this.price, this.unit, this.perUnit, this.cats, this.promoId,
      [this.min30, this.newSince]);

  bool matches(List<String> words) => words.every(_search.contains);
}

class Catalog {
  final List<Product> products;
  final Map<String, Product> byCode;
  Catalog(this.products) : byCode = {for (final p in products) p.code: p};

  static Catalog fromJson(Map<String, dynamic> j) {
    final cols = List<String>.from(j['cols'] as List);
    int ix(String c) => cols.indexOf(c);
    final iCode = ix('code'), iName = ix('name'), iManuf = ix('manuf'), iPrice = ix('price');
    final iUnit = ix('unit'), iPU = ix('perUnit'), iCats = ix('cats'), iPromo = ix('promoId');
    final iMin30 = ix('min30'), iNew = ix('new');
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
      ));
    }
    return Catalog(out);
  }

  /// Search by words; products on promotion first, then shortest names (most generic).
  /// Products that arrived in the store in the last two weeks, newest first.
  late final List<Product> newProducts = products.where((p) => p.newSince != null).toList()
    ..sort((a, b) => b.newSince!.compareTo(a.newSince!));

  /// Screens call [search] from build(), so the same query runs on every rebuild (list polling, typing in
  /// another field). Recent results are kept; the catalog itself never changes after loading.
  final _searchCache = <String, List<Product>>{};

  List<Product> search(String q, {int limit = 8, bool onPromoOnly = false}) {
    final key = '$limit|$onPromoOnly|$q';
    final cached = _searchCache.remove(key);
    if (cached != null) return _searchCache[key] = cached; // re-insert: most recent last
    final r = _search(q, limit, onPromoOnly);
    if (_searchCache.length >= 40) _searchCache.remove(_searchCache.keys.first);
    return _searchCache[key] = r;
  }

  List<Product> _search(String q, int limit, bool onPromoOnly) {
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const [];
    final hits = products.where((p) => p.matches(words) && (!onPromoOnly || p.promoId != null)).toList()
      ..sort((a, b) {
        if ((a.promoId != null) != (b.promoId != null)) return a.promoId != null ? -1 : 1;
        return a.name.length.compareTo(b.name.length);
      });
    return hits.take(limit).toList();
  }
}

/// Effective unit price for a product given today's deals (promo unit price when on sale).
/// Deals carrying any of [skipTags] (e.g. coupons that need clipping) don't count.
({double price, Deal? deal, DealItem? item}) effectivePrice(Product p, Map<String, Deal> dealsById,
    {Set<String> skipTags = const {}}) {
  final d = p.promoId == null ? null : dealsById[p.promoId];
  if (d != null && !d.isComplex && !d.tags.any(skipTags.contains)) {
    for (final it in d.items) {
      if (it.code == p.code && !it.complex) return (price: it.promo, deal: d, item: it);
    }
  }
  return (price: p.price, deal: null, item: null);
}
