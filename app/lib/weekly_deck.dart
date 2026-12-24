import 'dart:math';

import 'package:flutter/foundation.dart';

import 'budget.dart';
import 'catalog.dart';
import 'logic.dart';
import 'models.dart';
import 'shopping.dart';
import 'tidy.dart';

/// Why a product is offered this week, in the order the cards come.
enum DeckWhy { due, deal, usual }

/// One card of "הסל של השבוע": a product (or a free-text row) this family buys regularly.
class DeckCard {
  final String name;
  final String? code;

  /// The name to show; [name] is what is saved and compared.
  String get title => shownName(code, name);

  /// Null for free text: no price and no photo, only its name.
  final Product? product;
  final String? cat; // category id, for the tile when there is no photo
  final DeckWhy why;
  final String reason;

  /// What they usually take: kilos for a product sold by weight, otherwise a count.
  final double usual;
  const DeckCard(
      {required this.name,
      required this.code,
      required this.product,
      required this.cat,
      required this.why,
      required this.reason,
      required this.usual});

  String get key => Staple.keyOf(name, code);
  bool get byWeight => product?.weighted ?? false;
}

/// What the deal is measured against: the lowest regular price of the last 30 days, so a price raised just before it
/// doesn't count.
double _base(DealItem it) => it.min30 == null || it.min30! <= 0 ? it.regular : min(it.min30!, it.regular);

double _realPct(DealItem it) => _base(it) <= 0 ? 0 : (1 - it.promo / _base(it)) * 100;

/// What a line really saves, and the discount to show for it. Null when its quantity doesn't get the deal, or the
/// deal is mostly a raised price.
({double saved, double pct})? realSaving(BasketPrice? price) {
  final it = price?.ep.item;
  if (it == null || price!.saved <= 0.004 || it.regular <= it.promo) return null;
  final pct = _realPct(it);
  if (pct < inflatedBelowPct) return null;
  return (saved: price.saved * (_base(it) - it.promo) / (it.regular - it.promo), pct: pct);
}

/// What was put on the list by [WeeklyDeck.addTo], for [WeeklyDeck.takeBack].
typedef DeckAdded = List<({LineAdded added, TripLine line})>;

/// The cards for this week: what is probably running out, then regular products on a real deal, then the other
/// regular ones. Left out: what is on [list] already (open or in the cart), what isn't sold in the branch now, what
/// was bought too recently to be needed, and what they stopped buying.
List<DeckCard> weeklyCards({
  required Catalog catalog,
  required Map<String, Deal> deals,
  required List<ListItem> list,
  required Map<String, Staple> bought,
  required List<Staple> pinned,
  required List<Trip> trips,
  Set<String> skipTags = const {},
  Set<String> without = const {},
  DateTime? now,
  int limit = WeeklyDeck.maxCards,
}) {
  final at = now ?? DateTime.now();
  final recent = (trips.where((t) => t.lines.isNotEmpty).toList()..sort((a, b) => b.at.compareTo(a.at))).take(14).toList();
  final lines = <String, List<TripLine>>{}; // each product's lines, newest trip first, one per trip
  final dates = <String, List<DateTime>>{}; // and when
  for (final t in recent) {
    final seen = <String>{};
    for (final l in t.lines) {
      final k = Staple.keyOf(l.name, l.code);
      if (!seen.add(k)) continue;
      (lines[k] ??= []).add(l);
      (dates[k] ??= []).add(t.at);
    }
  }
  final pins = {for (final s in pinned) s.key};
  final regular = <String, Staple>{
    for (final s in pinned) s.key: s,
    for (final e in lines.entries)
      if (e.value.length >= 3) e.key: Staple(e.value.first.name, e.value.first.code),
    for (final b in bought.values)
      if (b.count >= 3 || pins.contains(b.key)) b.key: b,
  };
  final onList = {for (final i in list) Staple.keyOf(i.name, i.code)};

  final out = <({DeckCard card, double rank})>[];
  for (final MapEntry(key: k, value: s) in regular.entries) {
    if (onList.contains(k) || without.contains(k)) continue;
    final p = s.code == null ? null : catalog.byCode[s.code];
    if (s.code != null && p == null) continue;
    final times = lines[k]?.length ?? 0;
    final ratio = s.dueRatio(at);
    final stopped = ratio != null && ratio > 4;
    if (stopped && times == 0 && !pins.contains(k)) continue;

    if (_stillHave(s, dates[k] ?? const [], at)) continue; // a deal on it changes nothing

    final item = p == null ? null : effectivePrice(p, deals, skipTags: skipTags).item;
    final pct = item == null ? 0.0 : _realPct(item);
    final DeckWhy why;
    final double rank;
    if (ratio != null && ratio >= 0.9 && !stopped) {
      (why, rank) = (DeckWhy.due, ratio);
    } else if (pct >= inflatedBelowPct) {
      (why, rank) = (DeckWhy.deal, pct);
    } else {
      (why, rank) = (DeckWhy.usual, times * 1000.0 + s.count);
    }
    out.add((
      card: DeckCard(
        name: p?.name ?? s.name,
        code: s.code,
        product: p,
        cat: p?.cats.firstOrNull,
        why: why,
        reason: switch (why) {
          DeckWhy.due => 'קונים בערך כל ${_days(s.gap!.round())}, '
              'עברו ${calendarDays(DateTime.fromMillisecondsSinceEpoch(s.last!), at)}',
          DeckWhy.deal || DeckWhy.usual => _habit(times, recent.length, s.count),
        },
        usual: _usual(lines[k] ?? const [], byWeight: p?.weighted ?? false),
      ),
      rank: rank,
    ));
  }
  out.sort((a, b) {
    final w = a.card.why.index.compareTo(b.card.why.index);
    if (w != 0) return w;
    final r = b.rank.compareTo(a.rank);
    return r != 0 ? r : a.card.name.compareTo(b.card.name);
  });
  return [
    for (final o in out.take(limit))
      if (o.card.product != null)
        o.card
      else
        DeckCard(
            name: o.card.name,
            code: null,
            product: null,
            cat: catalog.search(o.card.name, limit: 1).firstOrNull?.cats.firstOrNull, // as the list's rows
            why: o.card.why,
            reason: o.card.reason,
            usual: o.card.usual),
  ];
}

/// Bought less than half its usual gap ago. The last purchase is the later of the tick and the trip ([dates], newest
/// first); without a known gap it is worked out from the trips, or taken as a week.
bool _stillHave(Staple s, List<DateTime> dates, DateTime now) {
  final ticked = s.last == null ? null : DateTime.fromMillisecondsSinceEpoch(s.last!);
  final trip = dates.firstOrNull;
  final last = ticked == null || (trip != null && trip.isAfter(ticked)) ? trip : ticked;
  if (last == null) return false;
  double days(DateTime a, DateTime b) => b.difference(a).inMinutes / Duration.minutesPerDay;
  final gap = s.gap ?? (dates.length < 2 ? 7.0 : days(dates.last, dates.first) / (dates.length - 1));
  return days(last, now) < max(gap, 2) / 2;
}

String _days(int n) => n == 2 ? 'יומיים' : '$n ימים';

String _habit(int times, int trips, int count) {
  if (trips >= 3 && times >= 2) {
    return times == trips ? 'קניתם בכל $trips הקניות האחרונות' : 'קניתם ב־$times מ־$trips הקניות האחרונות';
  }
  return count >= 3 ? 'קניתם $count פעמים' : 'מהקבועים שלכם';
}

/// The amount they took most often lately; the newest of equals. Weights are the middle one, to the nearest 250 g.
double _usual(List<TripLine> lines, {required bool byWeight}) {
  final last = lines.take(6).toList();
  if (byWeight) {
    final kg = [for (final l in last) if (l.kg case final k?) k]..sort();
    return kg.isEmpty ? 1 : max(0.25, (kg[kg.length ~/ 2] * 4).round() / 4);
  }
  final n = <int, int>{};
  for (final l in last) {
    n[l.qty] = (n[l.qty] ?? 0) + 1;
  }
  int? best;
  for (final e in n.entries) {
    if (best == null || e.value > n[best]!) best = e.key; // newest first, so an equal one later doesn't win
  }
  return (best ?? 1).toDouble();
}

/// A week's deck being gone through: what was chosen so far and what it costs. Nothing here touches the list;
/// [addTo] does, once, at the end.
class WeeklyDeck {
  static const maxCards = 25;

  /// Fewer than this isn't a week's basket, and the deck isn't offered.
  static const minCards = 4;

  final Catalog catalog;
  final Map<String, Deal> deals;
  final Set<String> skipTags;
  final List<DeckCard> cards;
  final List<double> amounts;
  final List<bool> choices; // of the cards before [at]: taken or not now

  WeeklyDeck(this.cards, {required this.catalog, required this.deals, this.skipTags = const {}})
      : amounts = [for (final c in cards) c.usual],
        choices = [];

  WeeklyDeck._(this.cards, this.amounts, this.choices,
      {required this.catalog, required this.deals, required this.skipTags});

  /// The card in hand; [length] when all were gone through.
  int get at => choices.length;
  int get length => cards.length;
  bool get finished => at >= length;
  List<int> get taken => [for (var i = 0; i < at; i++) if (choices[i]) i];

  void decide(bool take) {
    if (!finished) choices.add(take);
  }

  /// Puts the last card back in hand. Returns whether it had been taken, null when there is none.
  bool? undo() => choices.isEmpty ? null : choices.removeLast();

  /// Steps as on the list: 250 g up to a kilo, then 500 g; never below the smallest amount ("not now" is for that).
  void step(int i, bool up) {
    final a = amounts[i];
    if (cards[i].byWeight) {
      amounts[i] = (a + (up ? (a < 1 ? 0.25 : 0.5) : (a <= 1 ? -0.25 : -0.5))).clamp(0.25, 99);
    } else {
      amounts[i] = (a + (up ? 1 : -1)).clamp(1, 99);
    }
  }

  List<BasketPrice?> _price(List<int> which) {
    final priced = [for (final i in which) if (cards[i].product != null) i];
    final r = priceBasket([
      for (final i in priced) (p: cards[i].product!, amount: amounts[i], byWeight: cards[i].byWeight),
    ], deals, skipTags: skipTags);
    final of = {for (var k = 0; k < priced.length; k++) priced[k]: r[k]};
    return [for (final i in which) of[i]];
  }

  /// What card [i] costs together with what was taken before it ("2 ב־10, any flavour" counts them all).
  BasketPrice? priceOf(int i) => _price([for (final t in taken) if (t != i) t, i]).last;

  /// Units to add so that the whole quantity of card [i] gets its deal price, 0 when it does already.
  int missingForDeal(int i, BasketPrice? price) {
    final d = price?.ep.deal;
    if (d == null || cards[i].byWeight || d.buyQty <= 1) return 0;
    final buy = d.buyQty.round(), group = price!.group ?? amounts[i].round();
    final need = (buy - group % buy) % buy;
    return need > 0 && dealUnits(d, group + need) > dealUnits(d, group) ? need : 0;
  }

  /// What the price of card [i] depends on, and the one more thing that matters most, in the words of the list's rows:
  /// a condition, then how many more get the deal ([need]), then that it is on one.
  ({String terms, String? more, bool warn, int need}) termsOf(int i, BasketPrice? price) {
    final d = price?.ep.deal;
    if (d == null) return (terms: '', more: null, warn: false, need: 0);
    final onDeal = price!.saved > 0, need = missingForDeal(i, price);
    final all = [
      if (d.tags.contains('club')) 'לחברי מועדון',
      if (d.tags.contains('credit')) 'באשראי',
      if (d.minBasket != null) 'בקנייה מעל ${nis(d.minBasket!)}' else if (d.tags.contains('minBasket')) 'מותנה בסכום קנייה',
    ].join(', ');
    final terms = onDeal || need > 0 ? all : '';
    final cap = d.limit == null || cards[i].byWeight ? null : dealUnits(d, 1 << 20);
    if (cap != null && amounts[i] > cap) {
      return (terms: terms, more: 'המבצע עד $cap יח׳, השאר במחיר מלא', warn: true, need: 0);
    }
    if (need > 0) return (terms: terms, more: 'עוד $need ומקבלים ${offerText(d)}', warn: false, need: need);
    final more = !onDeal
        ? null
        : d.buyQty > 1
            ? offerText(d)
            : realSaving(price) == null // a raised price is not called a deal
                ? null
                : 'במבצע';
    return (terms: terms, more: more, warn: false, need: 0);
  }

  /// The basket so far: each taken card with its price (null without one), and the sums.
  ({List<(int, BasketPrice?)> rows, double total, double saved, int unpriced}) get basket {
    final t = taken, p = _price(t);
    var total = 0.0, saved = 0.0, unpriced = 0;
    for (final x in p) {
      total += x?.cost ?? 0;
      saved += realSaving(x)?.saved ?? 0;
      if (x == null) unpriced++;
    }
    return (rows: [for (var k = 0; k < t.length; k++) (t[k], p[k])], total: total, saved: saved, unpriced: unpriced);
  }

  /// Puts everything taken on the list in one change, for [takeBack]. What got there meanwhile (the
  /// partner added it) is left as it is, so nothing is doubled.
  DeckAdded addTo(ShoppingList list) {
    final want = [
      for (final i in taken)
        TripLine(cards[i].name,
            code: cards[i].code,
            qty: cards[i].byWeight ? 1 : amounts[i].round(),
            kg: cards[i].byWeight ? amounts[i] : null),
    ];
    final lines = tripLinesToAdd(list.items, want);
    if (lines.isEmpty) return const [];
    final added = list.addLines([for (final l in lines) (name: l.name, code: l.code, qty: l.qty, kg: l.kg, note: '')]);
    return [for (var k = 0; k < added.length; k++) (added: added[k], line: lines[k])];
  }

  /// Undo of [addTo]. A row that became one with the partner's (it has their id) is left as it is: how much of it is
  /// theirs isn't known. One of ours that they asked for more of stays with what they added.
  static Future<void> takeBack(ShoppingList list, DeckAdded all) async {
    final ours = <LineAdded>[], shared = <Grown>[];
    for (final (:added, :line) in all) {
      final row = list.items.where((x) => x.id == added.id).firstOrNull;
      if (row == null) continue;
      if (row.done || row.amount <= (line.kg ?? line.qty)) {
        ours.add(added);
      } else {
        // at least the smallest amount is the partner's
        shared.add((
          id: added.id,
          name: line.name,
          code: line.code,
          qtyWas: 1,
          kgWas: line.kg == null ? null : 0.25,
          qty: line.qty + 1,
          kg: line.kg == null ? null : line.kg! + 0.25
        ));
      }
    }
    await list.undoLines(ours);
    for (final g in shared) {
      await list.undoAdd(g);
    }
  }
}

/// The deck in the making, in memory only: leaving halfway and coming back the same day goes on from there.
class WeeklyDecks {
  static final instance = WeeklyDecks();

  WeeklyDeck? _open;
  Set<String> _passed = {}; // "not now" in a deck that was added: not asked again today
  DateTime? _day;

  /// The deck to go through now, or null when there is too little to go on.
  WeeklyDeck? offer({
    required Catalog? catalog,
    required Map<String, Deal> deals,
    required ShoppingList list,
    required List<Trip> trips,
    Set<String> skipTags = const {},
    DateTime? now,
  }) {
    if (catalog == null) return null;
    final at = now ?? DateTime.now();
    if (_day == null || calendarDays(_day!, at) != 0) {
      _day = at;
      _open = null;
      _passed = {};
    }
    final was = _open;
    final onList = {for (final i in list.items) Staple.keyOf(i.name, i.code)};
    // what was decided stays decided, at today's prices; the rest is worked out again for the list as it is now
    final kept = [
      if (was != null)
        for (var i = 0; i < was.at; i++)
          if (!onList.contains(was.cards[i].key)) i,
    ];
    final fresh = weeklyCards(
      catalog: catalog,
      deals: deals,
      list: list.items,
      bought: list.bought,
      pinned: list.staples,
      trips: trips,
      skipTags: skipTags,
      without: {..._passed, for (final i in kept) was!.cards[i].key},
      now: at,
      limit: WeeklyDeck.maxCards - kept.length,
    );
    if (kept.isEmpty) {
      return fresh.length < WeeklyDeck.minCards
          ? null
          : WeeklyDeck(fresh, catalog: catalog, deals: deals, skipTags: skipTags);
    }
    if (fresh.isEmpty && !kept.any((i) => was!.choices[i])) return null;
    final old = was!;
    return WeeklyDeck._(
      [
        for (final i in kept)
          () {
            final c = old.cards[i];
            return DeckCard(
                name: c.name,
                code: c.code,
                product: c.code == null ? null : catalog.byCode[c.code] ?? c.product,
                cat: c.cat,
                why: c.why,
                reason: c.reason,
                usual: c.usual);
          }(),
        ...fresh,
      ],
      [for (final i in kept) old.amounts[i], for (final c in fresh) c.usual],
      [for (final i in kept) old.choices[i]],
      catalog: catalog,
      deals: deals,
      skipTags: skipTags,
    );
  }

  void open(WeeklyDeck deck) => _open = deck;

  /// The deck was added to the list. The result takes that back, for the undo.
  VoidCallback added(WeeklyDeck deck) {
    final before = _passed;
    _open = null;
    _passed = {...before, for (var i = 0; i < deck.at; i++) if (!deck.choices[i]) deck.cards[i].key};
    return () {
      _open = deck;
      _passed = before;
    };
  }

  @visibleForTesting
  void forget() {
    _open = null;
    _day = null;
    _passed = {};
  }
}
