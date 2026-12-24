import 'tidy.dart';

// Data models matching the JSON produced by pipeline/build.py.

double _d(dynamic v) => v == null ? 0 : (v as num).toDouble();
double? _dn(dynamic v) => v == null ? null : (v as num).toDouble();

class DealItem {
  final String code;
  final String name;
  final double regular;
  final double promo;
  final double pct;
  final double save;
  final String? unit; // kg / l / unit
  final double? regPU;
  final double? promoPU;
  final double? min30;
  final bool complex;

  /// The name to show; [name] is what is saved and compared.
  String get title => shownName(code, name);

  DealItem.fromJson(Map<String, dynamic> j)
      : code = j['code'] as String,
        name = j['name'] as String,
        regular = _d(j['regular']),
        promo = _d(j['promo']),
        pct = _d(j['pct']),
        save = _d(j['save']),
        unit = j['unit'] as String?,
        regPU = _dn(j['regPU']),
        promoPU = _dn(j['promoPU']),
        min30 = _dn(j['min30']),
        complex = j['complex'] == true;
}

class Deal {
  final String id;
  final String desc;
  final DateTime? start;
  final DateTime? end;
  final DateTime? firstSeen;
  final double pct;
  final double save;
  final double buyQty;
  final List<String> cats;
  final List<String> tags;
  final double? minBasket;
  final int? limit;
  final List<DealItem> items;

  Deal.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        desc = prettyDesc(j['desc'] as String),
        start = DateTime.tryParse((j['start'] ?? '') as String),
        end = DateTime.tryParse((j['end'] ?? '') as String),
        firstSeen = DateTime.tryParse((j['firstSeen'] ?? '') as String),
        pct = _d(j['pct']),
        save = _d(j['save']),
        buyQty = _d(j['buyQty'] ?? 1),
        cats = List<String>.from(j['cats'] as List? ?? const []),
        tags = withDerivedTags(List<String>.from(j['tags'] as List? ?? const []), j['desc'] as String),
        minBasket = _dn(j['minBasket']),
        limit = (j['limit'] as num?)?.toInt(),
        items = (j['items'] as List)
            .map((e) => DealItem.fromJson(e as Map<String, dynamic>))
            .toList();

  bool get isComplex => tags.contains('complex');

  /// The regular price went up during the last 30 days, so most of the "discount" is the raise.
  /// True when the deal is less than [inflatedBelowPct]% under the lowest regular price of the month.
  bool get inflated {
    final it = best;
    final m = it.min30;
    if (isComplex || m == null || m <= 0 || m >= it.regular) return false;
    return realPct < inflatedBelowPct;
  }

  /// Discount against the lowest regular price of the last 30 days (= [pct] when the price didn't move).
  double get realPct {
    final it = best;
    final base = it.min30 ?? it.regular;
    return base <= 0 ? 0 : (1 - it.promo / base) * 100;
  }
  DealItem get best => items.first;

  /// Text used for free-text search.
  late final String searchText =
      ('$desc ${items.map((e) => e.name).join(' ')}').toLowerCase();

  /// The same with the tidy names, where cut words are whole. Alerts keep to [searchText].
  late final String searchable =
      '$searchText ${items.map((e) => e.title).join(' ')}'.toLowerCase();
}

const inflatedBelowPct = 10.0;

/// "…ב-9.90 מצטרפים": a coupon only for people who just joined the club. Always the last word of the
/// description, often glued to the price and sometimes cut to "מצטרפי".
final _newMemberDesc = RegExp(r'מצטרפי?ם?\s*$');

bool isNewMemberDesc(String desc) => _newMemberDesc.hasMatch(desc.trim());

/// Tags the pipeline doesn't compute, added app-side: 'newMember' (coupons for new club members).
List<String> withDerivedTags(List<String> tags, String desc) =>
    isNewMemberDesc(desc) && !tags.contains('newMember') ? [...tags, 'newMember'] : tags;

class DealsFile {
  final String store;
  final DateTime generated;
  final List<Deal> deals;

  DealsFile.fromJson(Map<String, dynamic> j)
      : store = j['store'] as String,
        generated = DateTime.parse(j['generated'] as String).toLocal(), // parse() gives UTC; badges compare local dates
        deals = (j['deals'] as List)
            .map((e) => Deal.fromJson(e as Map<String, dynamic>))
            .toList();
}

class Store {
  final String id;
  final String name;
  final String address;
  final String city;
  final double? lat;
  final double? lon;
  final bool hasData;
  final int deals;
  final DateTime? updated; // when this store's data was built
  final bool fixed; // refreshed every 3 hours (otherwise nightly)

  Store.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        name = j['name'] as String,
        address = (j['address'] ?? '') as String,
        city = (j['city'] ?? '') as String,
        lat = _dn(j['lat']),
        lon = _dn(j['lon']),
        hasData = j['hasData'] == true,
        deals = (j['deals'] as num?)?.toInt() ?? 0,
        updated = DateTime.tryParse((j['updated'] ?? '') as String),
        fixed = j['fixed'] == true;
}

class ProductCategory {
  final String id;
  final String name;
  final String group;

  ProductCategory.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        name = j['name'] as String,
        group = j['group'] as String;
}

/// Cleans Rami Levy's terse promo descriptions and fixes bidi-hostile patterns:
/// "2ב10" renders as "10ב2" in RTL, so it becomes "2 ב־10" — the Hebrew maqaf (U+05BE) is a strong
/// RTL character, unlike "-", so the number stays after the letter. "מו3" → "(מוגבל ל־3)".
String prettyDesc(String s) {
  var t = ' $s ';
  t = t.replaceAllMapped(RegExp(r'(?<=\s)(\d+)\s*ב\s*-?\s*(\d+(?:\.\d+)?)'), (m) => '${m[1]} ב־${m[2]}');
  t = t.replaceAllMapped(RegExp(r'(?<=\s)ב-?(\d+(?:\.\d+)?)'), (m) => 'ב־${m[1]}');
  t = t.replaceAllMapped(RegExp(r'(?<=\s)מו(\d+)(?=\s)'), (m) => '(מוגבל ל־${m[1]})');
  // "ב־1שח-הטבת ביטוח רמילוי" → "ב־₪1 · הטבת ביטוח רמי לוי"
  t = t.replaceAllMapped(RegExp(r'(?<=[\sב־])(\d+(?:\.\d+)?)(?:\s*ש\s?"?ח|ש)(?=[\s\-])'), (m) => '₪${m[1]}');
  // descriptions are cut at ~40 chars: "הטבת ביט" / "הטבת ביטוח רמיל" → "הטבת ביטוח"
  t = t.replaceAll(RegExp(r'\s*-\s*הטבת\s*ב(?:י|יט|יטו|יטוח)?(?:\s+רמי?ל?ו?י?)?\s*$'), ' · הטבת ביטוח ');
  t = t.replaceAll(RegExp(r'\s*-\s*(?=הטב)'), ' · ');
  t = t.replaceAll('רמילוי', 'רמי לוי');
  const words = {
    ' ש ח ': ' ₪ ',
    ' מ ל ': ' מ"ל ',
    ' ק ג ': ' ק"ג ',
    ' לל ג ': ' ללא גלוטן ',
    ' לל ס ': ' ללא סוכר ',
    ' לי ': ' ל\' ',
  };
  for (final e in words.entries) {
    t = t.replaceAll(e.key, e.value);
  }
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Whole calendar days from [from] to [to] by their dates only. Safe across daylight-saving changes,
/// where two local midnights can be 23 or 25 hours apart.
int calendarDays(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// The total a "N ב־X" deal asks for. The pipeline stores the unit price rounded to agorot, so 20/3 comes back
/// as 6.67 and ×3 would show "₪20.01": snap to the nearest 10 agorot when that is clearly what was meant.
double dealTotal(Deal d) => snapDealTotal(d.best.promo, d.buyQty);

/// [unitPrice] × [buyQty], minus only the agorot lost when the pipeline rounded the unit price
/// (6.67 × 3 → 20, but 4.99 × 2 stays 9.98).
double snapDealTotal(double unitPrice, double buyQty) {
  final t = unitPrice * buyQty;
  final r = (t * 10).round() / 10;
  return (t - r).abs() <= 0.005 * buyQty + 1e-9 ? r : t;
}
