import 'models.dart';
import 'settings.dart';

String money(double v) {
  var s = v.toStringAsFixed(2);
  if (s.endsWith('.00')) s = s.substring(0, s.length - 3);
  // thousands: "₪12,345.60" (the budget field strips commas when it reads a value back)
  return s.replaceAllMapped(RegExp(r'^(-?\d+)'), (m) => m[1]!.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ','));
}

/// A whole count with thousands separators, "13,091 מוצרים".
String grouped(int n) => money(n.toDouble());

/// A shekel amount, "₪12.90". One place for the format, so it can change without touching every screen
/// (bidi marks around it hid the amount in some fonts, so it is plain for now).
String nis(double v) => '₪${money(v)}';


String pctText(double v) => '${v.round()}%';

String? unitLabel(String? unit) => switch (unit) {
      'kg' => 'לק״ג',
      'l' => 'לליטר',
      _ => null,
    };

/// "לק״ג" / "לליטר" / "ליחידה", for prices compared per unit of measure.
String perUnitLabel(String? unit) => unitLabel(unit) ?? 'ליחידה';

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// "today" according to the data file, so badges don't depend on the phone clock.
bool isNew(Deal d, DateTime dataDate) =>
    d.firstSeen != null && !dateOnly(d.firstSeen!).isBefore(dateOnly(dataDate));

/// The promo already ended by the phone's clock (an old saved file, or a store carried over from an earlier run).
bool isExpired(Deal d, [DateTime? now]) =>
    d.end != null && dateOnly(d.end!).isBefore(dateOnly(now ?? DateTime.now()));

/// Only deals that are still running today.
List<Deal> liveDeals(List<Deal> all, [DateTime? now]) => all.where((d) => !isExpired(d, now)).toList();

/// Deals by id, only those still running today. Every price that counts deals in starts from this map,
/// so an old saved file or a carried-over store never lowers a price with a deal that already ended.
Map<String, Deal> liveDealsById(Iterable<Deal> all, [DateTime? now]) =>
    {for (final d in all) if (!isExpired(d, now)) d.id: d};

/// Days left until the promo ends (0 = ends today), null if far away / unknown.
int? daysLeft(Deal d, DateTime now) {
  if (d.end == null) return null;
  final left = calendarDays(now, d.end!);
  return left < 0 ? null : left;
}

/// A promo running for this many days is part of the furniture, not a reason to hurry.
const alwaysOnDays = 90;

/// The deal started more than [alwaysOnDays] days before the data date ("today" of the file).
bool isAlwaysOn(Deal d, DateTime dataDate) => d.start != null && calendarDays(d.start!, dataDate) > alwaysOnDays;

String? endingText(Deal d, DateTime now) {
  final left = daysLeft(d, now);
  if (left == null || left > 3) return null;
  return switch (left) {
    0 => 'נגמר היום',
    1 => 'נגמר מחר',
    2 => 'נגמר בעוד יומיים',
    _ => 'נגמר בעוד $left ימים',
  };
}

const tagLabels = {
  'club': 'מועדון',
  'coupon': 'קופון',
  'credit': 'באשראי',
  'insurance': 'הטבת ביטוח',
  'newMember': 'למצטרפים חדשים',
  'gift': 'מתנה',
  'complex': 'מבצע מורכב',
};

List<String> tagTexts(Deal d) {
  final out = <String>[];
  if (d.inflated) out.add('מבצע מנופח');
  for (final t in d.tags) {
    if (t == 'minBasket') {
      out.add(d.minBasket != null ? 'בקנייה מעל ${nis(d.minBasket!)}' : 'מותנה בסכום קנייה');
    } else if (t == 'limit') {
      out.add('מוגבל ל־${d.limit}');
    } else if (tagLabels.containsKey(t)) {
      out.add(tagLabels[t]!);
    }
  }
  return out;
}

/// What the price depends on, in full words, for a deal's row; "" when it is simply the price.
/// How many to buy is not here: it is written with the price itself ([offerText]).
String conditionText(Deal d) => [
      for (final t in tagTexts(d))
        if (t == tagLabels['coupon'])
          'בקופון, צריך לגזור'
        else if (t == tagLabels['club'])
          'לחברי מועדון'
        else if (t != tagLabels['complex'])
          t,
    ].join(' · ');

/// The product a deal's row is named after: the best one, or the one that was searched for.
String dealName(Deal d, [String query = '']) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  bool has(DealItem it) => words.every('${it.name} ${it.title}'.toLowerCase().contains);
  if (words.isEmpty || has(d.best)) return d.best.title;
  for (final it in d.items) {
    if (has(it)) return it.title;
  }
  return d.desc; // found by the deal's own words
}

/// What the promo asks you to buy, e.g. "2 ב-₪20" or "₪9.90".
String offerText(Deal d) {
  final it = d.best;
  if (d.buyQty > 1) {
    return '${d.buyQty.round()}\u00A0ב־${nis(dealTotal(d))}';
  }
  return '${nis(it.promo)}${it.unit == 'kg' && it.regPU == it.regular ? ' לק״ג' : ''}';
}

class Filter {
  final String query;
  final Set<String>? groupCats; // null = all categories

  const Filter({this.query = '', this.groupCats});
}

bool _hiddenByCats(Deal d, Set<String> hidden) =>
    hidden.isNotEmpty && d.cats.isNotEmpty && d.cats.every(hidden.contains);

/// The user hid one of the deal's types ("inflated" is worked out from the prices, not a tag in the file).
bool hiddenByTags(Deal d, Set<String> hidden) =>
    d.tags.any(hidden.contains) || (hidden.contains('inflated') && d.inflated);

bool _matches(Deal d, Filter f) {
  if (f.groupCats != null && !d.cats.any(f.groupCats!.contains)) return false;
  if (f.query.isNotEmpty) {
    final words = f.query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (!words.every(d.searchable.contains)) return false;
  }
  return true;
}

/// The highest discount threshold (in 5% steps) that still shows at least [want] deals, given the
/// user's other filters. Used once on first run instead of a fixed 30%.
double suggestMinPct(List<Deal> all, Settings s, {int want = 25}) {
  final pcts = [
    for (final d in all)
      if (!d.isComplex && !isExpired(d) && d.save >= s.minSave && !hiddenByTags(d, s.hiddenTags) && !_hiddenByCats(d, s.hiddenCats))
        d.pct,
  ];
  for (var x = 60.0; x > 15; x -= 5) {
    if (pcts.where((p) => p >= x).length >= want) return x;
  }
  return 15;
}

List<Deal> goodDeals(List<Deal> all, Settings s, Filter f) {
  final out = all
      .where((d) =>
          !isExpired(d) &&
          !d.isComplex &&
          !s.hiddenDeals.contains(d.id) &&
          d.pct >= s.minPct &&
          d.save >= s.minSave &&
          !hiddenByTags(d, s.hiddenTags) &&
          !_hiddenByCats(d, s.hiddenCats) &&
          _matches(d, f))
      .toList();
  _sort(out, s.sort);
  return out;
}

List<Deal> complexDeals(List<Deal> all, Settings s, Filter f) {
  final out = all
      .where((d) =>
          !isExpired(d) &&
          d.isComplex &&
          !s.hiddenDeals.contains(d.id) &&
          !hiddenByTags(d, s.hiddenTags) &&
          !_hiddenByCats(d, s.hiddenCats) &&
          _matches(d, f))
      .toList();
  out.sort((a, b) => (a.end ?? DateTime(2100)).compareTo(b.end ?? DateTime(2100)));
  return out;
}

void _sort(List<Deal> list, SortBy by) {
  int cmpNum(double a, double b) => b.compareTo(a);
  switch (by) {
    case SortBy.pct:
      list.sort((a, b) => cmpNum(a.pct, b.pct) != 0 ? cmpNum(a.pct, b.pct) : cmpNum(a.save, b.save));
    case SortBy.save:
      list.sort((a, b) => cmpNum(a.save, b.save));
    case SortBy.perUnit:
      double pu(Deal d) => d.best.promoPU ?? double.infinity;
      list.sort((a, b) => pu(a).compareTo(pu(b)));
    case SortBy.newest:
      list.sort((a, b) =>
          (b.firstSeen ?? DateTime(2000)).compareTo(a.firstSeen ?? DateTime(2000)));
    case SortBy.ending:
      list.sort((a, b) => (a.end ?? DateTime(2100)).compareTo(b.end ?? DateTime(2100)));
  }
}

/// Plain-language notes for the deal sheet: is the discount real, and what does "buy N" actually cost.
List<({String title, String body, bool warn})> dealNotes(Deal d) {
  final out = <({String title, String body, bool warn})>[];
  if (d.isComplex) return out;
  final it = d.best;
  if (d.inflated) {
    out.add((
      title: 'מבצע מנופח',
      body: 'המחיר הרגיל עלה החודש מ־${nis(it.min30!)} ל־${nis(it.regular)}. '
          'לעומת המחיר הקודם ההנחה היא רק ${pctText(d.realPct.clamp(0, 100))}.',
      warn: true,
    ));
  }
  if (d.buyQty > 1) {
    final n = d.buyQty.round();
    final total = dealTotal(d);
    out.add((
      title: 'המחיר האמיתי: ${nis(it.promo)} ליחידה',
      body: 'צריך לקנות $n כדי לקבל אותו: ${nis(total)} במקום ${nis(it.regular * d.buyQty)}. '
          'מי שצריך רק אחד משלם ${nis(it.regular)}, בלי הנחה.',
      warn: false,
    ));
  }
  return out;
}

/// "Stock up": a product this family buys every [gapDays] days is on a real deal that ends before the next
/// usual purchase, so buying extra now beats paying full price next time. Null when it doesn't apply.
({String title, String body, bool warn})? stockUpNote(Deal d, {required double? gapDays, required int count, DateTime? now}) {
  if (d.isComplex || d.inflated || gapDays == null || gapDays < 3 || count < 3) return null;
  final left = daysLeft(d, now ?? DateTime.now());
  if (left == null || left >= gapDays) return null; // there's another purchase before it ends anyway
  final buy = d.buyQty.round() < 1 ? 1 : d.buyQty.round();
  var extra = buy; // one more round of the deal
  final lim = d.limit;
  if (lim != null && lim > 0 && lim <= buy) return null; // can't take more than one round
  final save = d.best.save * extra;
  if (save < 2) return null;
  final every = gapDays.round();
  return (
    title: 'כדאי להצטייד',
    body: 'אתם קונים את זה בערך כל $every ימים, והמבצע ${left == 0 ? 'נגמר היום' : left == 1 ? 'נגמר מחר' : left == 2 ? 'נגמר בעוד יומיים' : 'נגמר בעוד $left ימים'}. '
        'עוד $extra עכשיו ${extra == 1 ? 'חוסך' : 'חוסכים'} כ־${nis(save)} לעומת הפעם הבאה, אם זה נשמר.',
    warn: false,
  );
}

String shareText(Deal d, String storeName) {
  final it = d.best;
  final b = StringBuffer()
    ..writeln('🔥 ${d.desc}')
    ..writeln(d.isComplex
        ? it.title
        : '${it.title}: ${nis(it.regular * (d.buyQty > 1 ? d.buyQty : 1))} ← ${offerText(d)} (${pctText(d.pct)} הנחה)');
  final tags = tagTexts(d);
  if (tags.isNotEmpty) b.writeln(tags.join(' · '));
  if (d.end != null) b.writeln('עד ${d.end!.day}.${d.end!.month}');
  b.write('רמי לוי $storeName');
  return b.toString();
}
