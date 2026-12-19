import 'catalog.dart';
import 'models.dart';

/// One line of a basket to price: a barcode and a quantity.
typedef BasketLine = ({String code, double qty});

/// What a basket costs in one store.
class StoreBasket {
  final String storeId;
  final String storeName;
  final double total; // priced lines only, deal prices where they apply
  final double saved; // vs. regular prices
  final int priced;
  final List<String> missing; // codes not sold in this store
  const StoreBasket(this.storeId, this.storeName, this.total, this.saved, this.priced, this.missing);
}

/// Prices [lines] in one store. Deals carrying any of [skipTags] (coupons, insurance perks…) are ignored.
StoreBasket priceBasket(
  String storeId,
  String storeName,
  List<BasketLine> lines,
  Catalog catalog,
  Map<String, Deal> dealsById, {
  Set<String> skipTags = const {},
}) {
  var total = 0.0, saved = 0.0;
  var priced = 0;
  final missing = <String>[];
  for (final l in lines) {
    final p = catalog.byCode[l.code];
    if (p == null) {
      missing.add(l.code);
      continue;
    }
    final ep = effectivePrice(p, dealsById, skipTags: skipTags);
    total += ep.price * l.qty;
    if (ep.item != null) saved += (p.price - ep.price) * l.qty;
    priced++;
  }
  return StoreBasket(storeId, storeName, total, saved, priced, missing);
}

/// Totals are only comparable over the lines every store sells, so this prices just those
/// (and still reports, per store, what it lacks from the full basket).
List<StoreBasket> compareBaskets(
  List<BasketLine> lines,
  List<({String id, String name, Catalog catalog, Map<String, Deal> deals})> stores, {
  Set<String> skipTags = const {},
}) {
  final common = lines.where((l) => stores.every((s) => s.catalog.byCode.containsKey(l.code))).toList();
  return [
    for (final s in stores)
      () {
        final full = priceBasket(s.id, s.name, lines, s.catalog, s.deals, skipTags: skipTags);
        final shared = priceBasket(s.id, s.name, common, s.catalog, s.deals, skipTags: skipTags);
        return StoreBasket(s.id, s.name, shared.total, shared.saved, shared.priced, full.missing);
      }(),
  ]..sort((a, b) => a.total.compareTo(b.total));
}
