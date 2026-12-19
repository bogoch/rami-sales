// "Starts tomorrow": promos Rami Levy publishes a few days before they start (DealsFile.upcoming).

import 'dart:math';

import 'logic.dart';
import 'models.dart';

/// How far ahead the pipeline looks; anything further (an odd file) is ignored.
const upcomingMaxDays = 3;

/// Whole days until [d] starts by the phone's date (1 = tomorrow), or null when it has no start date.
int? daysUntilStart(Deal d, DateTime now) => d.start == null ? null : calendarDays(now, d.start!);

/// Upcoming promos still ahead today, plain price deals only. A saved file can be a few days old, so one that
/// already started (it is in today's deals by now) or ended is dropped.
List<Deal> pendingUpcoming(Iterable<Deal> upcoming, {DateTime? now, Set<String> skipTags = const {}}) {
  final t = now ?? DateTime.now();
  return [
    for (final d in upcoming)
      if (!d.isComplex &&
          !d.tags.any(skipTags.contains) &&
          !isExpired(d, t) &&
          (daysUntilStart(d, t) ?? 0) >= 1 &&
          daysUntilStart(d, t)! <= upcomingMaxDays)
        d,
  ];
}

typedef UpcomingHit = ({Deal deal, DealItem item, int days});

/// The upcoming deal on [code] that will be clearly cheaper than [todayPrice] (one unit, or per kg when weighed;
/// today's price already counts today's deals). "Clearly" = at least 5% and 30 agorot, so a renewal of the
/// same promo, or a few agorot, never tells anyone to wait. The cheapest wins; between equal prices, the sooner.
UpcomingHit? betterUpcoming(String code, double todayPrice, Iterable<Deal> pending, {DateTime? now}) {
  final t = now ?? DateTime.now();
  final bar = todayPrice - max(0.3, todayPrice * 0.05);
  UpcomingHit? best;
  for (final d in pending) {
    for (final it in d.items) {
      if (it.code != code || it.complex || it.promo <= 0 || it.promo > bar) continue;
      final days = daysUntilStart(d, t);
      if (days == null || days < 1) continue;
      if (best == null ||
          it.promo < best.item.promo - 0.001 ||
          (it.promo < best.item.promo + 0.001 && days < best.days)) {
        best = (deal: d, item: it, days: days);
      }
    }
  }
  return best;
}

const _weekdays = {
  DateTime.sunday: 'א׳',
  DateTime.monday: 'ב׳',
  DateTime.tuesday: 'ג׳',
  DateTime.wednesday: 'ד׳',
  DateTime.thursday: 'ה׳',
  DateTime.friday: 'ו׳',
  DateTime.saturday: 'שבת',
};

/// "ממחר" / "מיום ג׳": when the promo starts, said the way people say it.
String startsWhen(int days, DateTime start) => days <= 1 ? 'ממחר' : 'מיום ${_weekdays[start.weekday]}';

/// "מתחיל מחר" / "מתחיל ביום ג׳": the tag on an upcoming deal card.
String startsTag(int days, DateTime start) => days <= 1 ? 'מתחיל מחר' : 'מתחיל ביום ${_weekdays[start.weekday]}';

/// What the promo will ask for this item: "₪5.90", or "2 ב־₪10" for a multi-buy.
String upcomingOffer(UpcomingHit h) => h.deal.buyQty > 1
    ? '${h.deal.buyQty.round()}\u00A0ב־${nis(snapDealTotal(h.item.promo, h.deal.buyQty))}'
    : nis(h.item.promo);

/// The list row's line, split so the price can carry the accent: ("במבצע ממחר ב־", "₪5.90").
({String lead, String price}) upcomingLine(UpcomingHit h) {
  final when = startsWhen(h.days, h.deal.start!);
  return h.deal.buyQty > 1
      ? (lead: 'במבצע $when: ', price: upcomingOffer(h))
      : (lead: 'במבצע $when ב־', price: upcomingOffer(h));
}

/// What the deals tab's "מתחיל בקרוב" shows: upcoming promos that pass the same bar as today's deals
/// (threshold, minimum saving, hidden types / categories / deals), plus any on something this family buys
/// ([ours]) whatever the threshold. Theirs first, then the soonest, then the biggest discount.
List<Deal> upcomingToShow(Iterable<Deal> upcoming,
    {required double minPct,
    required double minSave,
    Set<String> hiddenTags = const {},
    Set<String> hiddenCats = const {},
    Set<String> hiddenDeals = const {},
    Set<String> ours = const {},
    DateTime? now}) {
  final t = now ?? DateTime.now();
  bool isOurs(Deal d) => d.items.any((it) => ours.contains(it.code));
  final out = [
    for (final d in pendingUpcoming(upcoming, now: t, skipTags: hiddenTags))
      if (!hiddenDeals.contains(d.id) &&
          (isOurs(d) ||
              (d.pct >= minPct &&
                  d.save >= minSave &&
                  !(hiddenTags.contains('inflated') && d.inflated) &&
                  !(hiddenCats.isNotEmpty && d.cats.isNotEmpty && d.cats.every(hiddenCats.contains)))))
        d,
  ];
  int key(Deal d) => isOurs(d) ? 0 : 1;
  out.sort((a, b) {
    var c = key(a).compareTo(key(b));
    if (c == 0) c = daysUntilStart(a, t)!.compareTo(daysUntilStart(b, t)!);
    if (c == 0) c = b.pct.compareTo(a.pct);
    return c;
  });
  return out;
}

/// List items that go on deal in the next days for clearly less than today, for the Thursday summary, which
/// has no catalog: today's price is the cheapest live deal on the barcode ([liveBest]), else the regular price
/// the upcoming promo was computed from.
List<({String name, UpcomingHit hit})> listItemsGoingOnDeal(
    Iterable<({String name, String code})> items, Map<String, double> liveBest, Iterable<Deal> pending,
    {DateTime? now}) {
  final regular = <String, double>{
    for (final d in pending)
      for (final it in d.items) it.code: it.regular,
  };
  final out = <({String name, UpcomingHit hit})>[];
  for (final i in items) {
    final today = liveBest[i.code] ?? regular[i.code];
    if (today == null) continue;
    final h = betterUpcoming(i.code, today, pending, now: now);
    if (h != null) out.add((name: i.name, hit: h));
  }
  return out;
}
