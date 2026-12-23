import 'catalog.dart';
import 'models.dart';
import 'safe_swap.dart';

/// One open row of the list that has a price.
typedef PathLine = ({String id, Product p, double amount, bool byWeight});

/// One swap on the way down: row [line] becomes [amount] of [to], and the whole basket gets [saves] cheaper.
class SwapStep {
  final int line;
  final Product to;

  /// Differs from the row's own when the same quantity comes in other packs (2 × 1 litre for one of 2).
  final double amount;
  final double saves;

  /// Not quite the same product (macaroni for penne), said in the row.
  final bool near;
  const SwapStep(this.line, this.to, this.amount, this.saves, {this.near = false});
}

/// The way from the list's sum today down to the cheapest one that is still the same shopping, swap after swap.
/// Dragging the total walks along it: further only adds swaps, back takes them away in reverse.
class TotalPath {
  final List<PathLine> lines;
  final List<SwapStep> steps;

  /// The basket's sum after 0, 1, 2… steps, and what each line costs in it. Always going down.
  final List<double> totals;
  final List<List<double>> costs;
  const TotalPath(this.lines, this.steps, this.totals, this.costs);

  double get full => totals.first;
  double get least => totals.last;

  /// How far along the slider [k] swaps are, by money: 0 = today's sum, 1 = the lowest.
  double at(int k) => full - least < 0.01 ? 0 : (full - totals[k]) / (full - least);

  /// The number of swaps whose place is nearest to [v].
  int nearest(double v) {
    var best = 0;
    for (var k = 1; k < totals.length; k++) {
      if ((at(k) - v).abs() < (at(best) - v).abs()) best = k;
    }
    return best;
  }

  /// The number of swaps whose sum is nearest to [sum] (after a product was locked).
  int nearestTotal(double sum) {
    var best = 0;
    for (var k = 1; k < totals.length; k++) {
      if ((totals[k] - sum).abs() < (totals[best] - sum).abs()) best = k;
    }
    return best;
  }
}

/// Builds the path. The same thing in another make comes before what only stands in for it. Then easy swaps first: a lot of money for a product the family isn't used to, or a change to one
/// they have already bought. What they buy again and again goes last. [bought]: barcode → times bought; [locked]:
/// barcodes that stay whatever happens.
TotalPath totalPath(List<PathLine> lines, Catalog c, Map<String, Deal> dealsById,
    {Set<String> skipTags = const {}, Map<String, int> bought = const {}, Set<String> locked = const {}}) {
  List<BasketPrice> price(List<({Product p, double amount})> ps) => priceBasket([
        for (var i = 0; i < lines.length; i++) (p: ps[i].p, amount: ps[i].amount, byWeight: lines[i].byWeight),
      ], dealsById, skipTags: skipTags);
  double sum(List<BasketPrice> b) => b.fold(0.0, (n, x) => n + x.cost);

  var now = [for (final l in lines) (p: l.p, amount: l.amount)];
  final priced = price(now);
  final totals = [sum(priced)], costs = [
    [for (final b in priced) b.cost]
  ];
  final onList = {for (final l in lines) l.p.code};

  final ideas = <({int line, ({Product p, double amount}) to, double ease, bool near})>[];
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    // a product sold by weight that is counted in packs has no real price to compare
    if (locked.contains(l.p.code) || l.amount <= 0 || l.p.weighted != l.byWeight) continue;
    List<({Product p, double amount})> options(bool near) => [
          for (final q in safeSwaps(l.p, c, dealsById, amount: l.amount, skipTags: skipTags, skip: onList, near: near))
            if (_holds(l, q, l.amount, dealsById, skipTags, totals.first)) (p: q, amount: l.amount)
        ];
    final same = options(false);
    final packs = [
      for (final o in otherPacks(l.p, l.amount, c, dealsById, skipTags: skipTags, skip: onList))
        if (_holds(l, o.p, o.amount, dealsById, skipTags, totals.first)) o
    ];
    final near = same.isEmpty && packs.isEmpty;
    final all = near ? options(true) : [...same, ...packs];
    if (all.isEmpty) continue;
    final known = all.where((o) => (bought[o.p.code] ?? 0) > 0);
    var to = all.first;
    var saves = double.negativeInfinity;
    for (final o in known.isEmpty ? all : known) {
      final s = totals.first - sum(price([...now]..[i] = o));
      if (s > saves + 0.01) (to, saves) = (o, s);
    }
    ideas.add((line: i, near: near, to: to, ease: saves * (known.isEmpty ? 1 : 3) / (1 + (bought[l.p.code] ?? 0))));
  }
  ideas.sort((a, b) {
    if (a.near != b.near) return a.near ? 1 : -1;
    final r = b.ease.compareTo(a.ease);
    return r != 0 ? r : a.line.compareTo(b.line);
  });

  final steps = <SwapStep>[];
  final used = <String>{};
  for (final e in ideas) {
    if (!used.add(e.to.p.code)) continue; // two rows never become the same product
    final next = [...now]..[e.line] = e.to;
    final b = price(next);
    final t = sum(b);
    // leaving a "2 ב־10" can make the partner that stays dearer: then it is no saving
    if (t > totals.last - 0.3) continue;
    steps.add(SwapStep(e.line, e.to.p, e.to.amount, totals.last - t, near: e.near));
    totals.add(t);
    costs.add([for (final x in b) x.cost]);
    now = next;
  }
  return TotalPath(lines, steps, totals, costs);
}

/// The new product's price holds, and the old one has no coupon that beats it.
bool _holds(PathLine l, Product q, double amount, Map<String, Deal> dealsById, Set<String> skipTags, double total) {
  final ep = effectivePrice(q, dealsById, skipTags: skipTags);
  // the sum goes down on the way: a deal "from ₪75" must still be there at the end of it
  if (ep.deal?.tags.contains('minBasket') ?? false) {
    final min = ep.deal!.minBasket;
    if (min == null || min > total * 0.6) return false;
  }
  return !dealsFor(l.p.code, dealsById)
      .any((e) => e.deal.tags.contains('coupon') && !e.deal.isComplex && !e.item.complex && e.item.promo * l.amount < ep.price * amount);
}
