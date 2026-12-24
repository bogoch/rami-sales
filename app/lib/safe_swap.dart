import 'alternatives.dart' show effectivePerUnit, kindWord;
import 'catalog.dart';
import 'models.dart';
import 'tidy.dart';

/// Swaps that are safe to offer without the person asking: the same product in another make.
///
/// [cheaperAlternatives] is made for "there is something similar", where a person reads one suggestion. On the real
/// catalog about half of its first picks are another product (gluten free pasta → plain, goat's cheese → cow's,
/// pareve ice cream → dairy), so the draggable total has its own, much stricter rule: once makers, sizes and pack
/// words are taken out, both names must say exactly the same thing. A word nobody knows is a reason not to offer.

/// Categories where another make isn't the same thing: formula and nappies by age, creams, wine, tableware.
const _neverSwap = {'baby', 'hygiene', 'alcohol', 'disposables', 'home_textile', 'fruit', 'cakes', 'sweets'};

/// Kinds whose name doesn't say what they are: "חומוס גדול" is a bag of dry chickpeas, or a tub of the spread.
const _neverKinds = {'חומוס', 'סלט'};

/// Sizes, packs and shop words that don't change what the product is.
const _neutral = {
  'גרם', 'גר', 'גרמ', 'ג', 'קג', 'קילו', 'ליטר', 'ליט', 'לי', 'ל', 'מל', 'יח', 'יחי', 'יחידות', 'יחידה', 'במשקל', 'ארוז', //
  'ארוזה', 'שקית', 'בשקית', 'בקבוק', 'צנצנת', 'בצנצנת', 'קופסא', 'אריזה', 'חבילה', 'וואקום', 'בואקום', 'מבצע', 'טרי', 'טריה', 'xl', 'gr', 'kg',
  'של', 'עם', 'גדול', 'קטן', 'מובחר', 'איכותי', 'מעולה', 'קלאסי', 'קלאסית', 'קלסי', 'מקורי', 'מקורית', 'אמיתי', 'חדש', 'שומן',
};

/// Makers' names the price file leaves out of the maker column.
const _extraBrands = {
  'רמי', 'לוי', 'רמילוי', 'רמיל', 'הלמנס', 'הלמנז', 'היינץ', 'ברילה', 'טסטרס', 'גייקובס', 'גקובס', 'דוידוף', 'פיירי', 'אריאל', 'ביומט', 'פוסידון', //
  'סטארקיסט', 'ויליגר', 'עלמה', 'פרזידנט', 'לורפק', 'נוטלה', 'השחר', 'תלמה', 'בלובנד', 'מזולה', 'סנפרוסט', 'טבעול', 'יטבתה', 'טרה', 'גד', 'יכין',
  'פריניר', 'יבנה', 'זנלכל', 'סוגת', 'מיה', 'אסם', 'עלית', 'תנובה', 'שטראוס', 'קומפלקס', 'סנו', 'קלין', 'לנור', 'בדין', 'סוד', 'מקסימה', 'פרסיל',
  'דומסטוס', 'פינוק', 'ספארק', 'סאסא', 'אלארז', 'ירושלים', 'הנסיך', 'אחלה', 'צבר', 'מאסטר', 'שף', 'אנגל', 'ברמן', 'אלפרו', 'אוטלי', 'שקדיה', 'סקי', 'נפוליאון',
};

String _plain(String s) => s.toLowerCase().replaceAll(RegExp('[\'"`׳״’]'), '');
final _split = RegExp(r'[^\u0590-\u05FFa-z%]+');

/// The words of a name, quotes joined ("ג'ייקובס" → "גייקובס", 'ק"ג' → "קג") and numbers dropped; a fat or strength
/// percentage stays with its number, since 3% and 1% are two products.
List<String> _words(String name) => [
      for (final m in RegExp(r'\d+(?:\.\d+)?%').allMatches(name)) m[0]!,
      for (final w in _plain(name).replaceAll(RegExp(r'\d+(?:\.\d+)?%?'), ' ').split(_split))
        if (w.isNotEmpty) w,
    ];

/// Words of a maker's name that also say what a product is ("כרמל מזרחי", but "המבורגר מזרחי" is a flavour).
const _notBrands = {'מזרחי', 'טבע', 'טבעי', 'גורמה', 'פרימיום', 'מהדרין', 'כפרי', 'ביתי', 'בריאות', 'עוף', 'בשר', 'דגים', 'שמן', 'קפה', 'תבליני'};

/// Beginnings of "רמי לוי" and of sizes that a cut name may end with. Any other short ending could be a flavour.
const _knownEnds = {'ר', 'רמ', 'רמי', 'רמיל', 'רמילו', 'יחיד', 'גרא', 'ליט', 'מא'};

/// A cut name that ends with one of these hides the very thing that matters: "בטעם …", "ללא …".
const _dangling = {'בטעם', 'בטע', 'טעם', 'טע', 'ללא', 'לל', 'ללת', 'עם', 'בניחוח', 'ניחוח', 'בריח', 'חלבון', 'נטול', 'ב'};

final _brandsOf = Expando<Set<String>>();

/// Every word of a maker's name, except words that start product names ("עוף ירושלים" doesn't make עוף a brand).
Set<String> _brands(Catalog c) => _brandsOf[c] ??= () {
      final first = <String, int>{}, anywhere = <String, Set<String>>{};
      for (final p in c.products) {
        final k = kindWord(p.name);
        if (k != null) first[_plain(k)] = (first[_plain(k)] ?? 0) + 1;
        for (final w in _words(p.name)) {
          (anywhere[w] ??= {}).add(p.manuf);
        }
      }
      return {
        ..._extraBrands,
        for (final p in c.products)
          if (p.maker.isNotEmpty)
            for (final w in _words(p.maker))
              // a brand sits on one or two makers' products; a word many makers use is a plain word
              if (w.length >= 3 && !_notBrands.contains(w) && (first[w] ?? 0) < 3 && (anywhere[w]?.length ?? 0) <= 4) w,
      };
    }();

/// What a name says once makers and sizes are out. [cut]: the file cuts names at 20 characters, so the last word may
/// be only the beginning of one.
({Set<String> words, String? cut}) _meaning(Product p, Set<String> brands) {
  final all = _words(p.name);
  String? cut;
  if (p.name.length >= 19 && all.isNotEmpty && RegExp(r'[\u0590-\u05FFa-zA-Z]$').hasMatch(p.name)) {
    final last = all.last;
    if (!brands.contains(last) && !_neutral.contains(last)) {
      all.removeLast();
      cut = last;
    }
  }
  return (words: {for (final w in all) if (!brands.contains(w) && !_neutral.contains(w)) w}, cut: cut);
}

bool _explains(String? cut, Set<String> other, String? otherCut, Set<String> brands) =>
    cut == null ||
    other.any((w) => w.startsWith(cut)) ||
    (otherCut != null && (otherCut.startsWith(cut) || cut.startsWith(otherCut))) ||
    _knownEnds.contains(cut) ||
    (cut.length >= 4 && brands.any((w) => w.startsWith(cut)));

bool _hidesFlavour(Product p) => p.name.length >= 17 && _dangling.contains(_words(p.name).lastOrNull);

/// Sizes that are part of what it is: "75*90" bags, "12 יח" eggs (the file has no price per egg).
String _measures(Product p) {
  final dims = [for (final m in RegExp(r'\d+\s*[*/xX]\s*\d+').allMatches(p.name)) m[0]!.replaceAll(' ', '')];
  final uncounted = p.unit == 'unit' && p.perUnit != null && (p.perUnit! - p.price).abs() < 0.01;
  return (uncounted ? [for (final m in RegExp(r'\d+(?:\.\d+)?').allMatches(p.name)) m[0]!] : dims).join(' ');
}

/// Whether the two names say the same thing apart from the maker and the size.
bool sameThing(Product a, Product b, Catalog c) {
  if (_hidesFlavour(a) || _hidesFlavour(b) || _measures(a) != _measures(b)) return false;
  final brands = _brands(c);
  final x = _meaning(a, brands), y = _meaning(b, brands);
  // a cut word also stands for the whole word on the other side
  bool covered(Set<String> from, Set<String> to, String? cut) =>
      from.every((w) => to.contains(w) || (cut != null && cut.length >= 2 && w.startsWith(cut)));
  return x.words.isNotEmpty &&
      covered(x.words, y.words, y.cut) &&
      covered(y.words, x.words, x.cut) &&
      _explains(x.cut, y.words, y.cut, brands) &&
      _explains(y.cut, x.words, x.cut, brands);
}

final _byKind = Expando<Map<String, List<Product>>>();
Map<String, List<Product>> _kindIndex(Catalog c) => _byKind[c] ??= () {
      final m = <String, List<Product>>{};
      for (final p in c.products) {
        final k = kindWord(p.name);
        if (k != null && p.perUnit != null && p.perUnit! > 0) (m[k] ??= []).add(p);
      }
      return m;
    }();

/// Everyday products where one stands in for another even when the names differ a little (macaroni and penne, an
/// extra strong washing powder and a plain one). Kept by hand and checked against the catalog, because outside such a
/// list "the same first words" is often another product.
const _staples = [
  'פסטה', 'ספגטי', 'פתיתים', 'קוסקוס', 'אורז בסמטי', 'אורז יסמין', 'אורז פרסי', 'טחינה', 'קטשופ', 'מיונז', 'קפה נמס', 'קפה טורקי', //
  'קפה שחור', 'טונה', 'קורנפלקס', 'חמאה', 'גבינה צהובה', 'גבינה לבנה', 'קוטג', 'שמנת חמוצה', 'שמן קנולה', 'שמן זית', 'שמן חמניות',
  'במבה', 'ביסלי', 'קרקר', 'דבש', 'סילאן', 'חזה עוף', 'שניצל תירס', 'נוזל כלים', 'אבקת כביסה', 'גל כביסה', 'מרכך כביסה', 'אקונומיקה', 'נייר טואלט',
  'מגבות נייר', 'מים מינרלים', 'קמח לבן', 'סוכר לבן', 'רסק עגבניות', 'עגבניות מרוסקות', 'גחנון', 'מלאווח', 'בצק עלים', 'לחם אחיד', 'לחם לבן', 'שוקולד חלב',
];

/// Words two products must share, or both not have: diets, allergies, kashrut, what it is made of and its taste.
const _sensitive = {
  'הצומח', 'חלבון', 'אקולוגי', 'תינוקלין', 'חום', 'אורז', 'חמאה', 'אפוי', 'בזיל', 'בזיליקום', 'אספרסו', 'זית', 'חציל', 'מרכך', 'קנלוני', //
  'גלוטן', 'ללא', 'לל', 'ללג', 'ללס', 'ללתס', 'ללת', 'סוכר', 'נטול', 'לקטוז', 'דיאט', 'זירו', 'לייט', 'קל', 'מופחת', 'טבעוני', 'צמחי', 'צמחית', 'מהצומח', 'סויה', //
  'פרווה', 'חלבי', 'חלב', 'מהדרין', 'חלק', 'גלאט', 'בדץ', 'כשר', 'לפסח', 'עיזים', 'עזים', 'עיזי', 'כבשים', 'צאן', 'אורגני', 'אורגנית', 'אורגניו', 'ביו', 'כוסמין', 'מלא', 'מלאה', 'דגנים', 'קמח',
  'שיפון', 'עדשים', 'חריף', 'חריפה', 'פיקנטי', 'מתוק', 'מתוקה', 'שום', 'בצל', 'זיתים', 'עשבי', 'פטריות', 'שמנת', 'במים', 'בשמן', 'מעושן', 'מעושנת', 'מלוחה', 'מלוח', 'ממולא', 'ממולאת', 'רביולי', 'טורטליני',
  'לזניה', 'ניוקי', 'ברביקיו', 'גריל', 'פיצה', 'פלאפל', 'נוגט', 'תות', 'וניל', 'שוקולד', 'דבש', 'אגוזי', 'אגוז', 'קרמל', 'מוקה', 'נטו', 'מגורדת', 'מגורדה', 'פרוסה', 'פרוס', 'פרוסות', 'טחון', 'קפוא', 'קפואה', 'ארטישוק',
  'סלט', 'מסבחה', 'צנובר', 'גרגירים', 'גרגרים', 'למריחה', 'רכה', 'רך', 'תינוק', 'לתינוק', 'תינוקות', 'ילדים', 'בייבי', 'עדין', 'לשבת', 'לח', 'צבעוני', 'לבן', 'שחור', 'כתית', 'מזוכך', 'למאור', 'להדלקת', 'ספריי', 'תרסיס',
  'הודו', 'עוף', 'בקר', 'מיקס', 'שרי', 'לימון', 'קולה', 'טעם', 'בטעם', 'עם', 'נודלס', 'פריכיות', 'חטיף', 'חטיפי', 'מיני', 'אישי', 'מוצרלה', 'מרגריטה', 'סלק', 'פלפל', 'פלפלים', 'לבבות', 'אמריקאי', 'מנה', 'חמה',
};

String? _staple(Product p) {
  final n = _words(p.name).where((w) => !w.contains('%')).join(' ');
  return _staples.where((s) => n == s || n.startsWith('$s ')).fold<String?>(null, (a, b) => a == null || b.length > a.length ? b : a);
}

/// Whether [b] can stand in for [a] in the shopping of an ordinary week, though it isn't quite the same.
bool standsIn(Product a, Product b, Catalog c) {
  final s = _staple(a);
  if (s == null || s != _staple(b)) return false;
  if (_hidesFlavour(a) || _hidesFlavour(b) || _measures(a) != _measures(b)) return false;
  Set<String> said(Product p) => {for (final w in _words(p.name)) if (_sensitive.contains(w)) w};
  // fat matters in what is made of milk; elsewhere the number is tahini in hummus or tomato in ketchup
  Set<String> fat(Product p) => p.cats.contains('cheese') || p.cats.contains('milk')
      ? {for (final w in _words(p.name)) if (w.contains('%')) w}
      : const {};
  bool same(Set<String> x, Set<String> y) => x.length == y.length && x.containsAll(y);
  if (!same(said(a), said(b)) || !same(fat(a), fat(b))) return false;
  // a cut word that begins like a sensitive one, on one side only, may be just that
  bool mayHide(Product x, Product y) {
    final cut = _meaning(x, _brands(c)).cut;
    if (cut == null || _knownEnds.contains(cut)) return false;
    return _sensitive.any((w) => w.startsWith(cut)) && !_words(y.name).any((w) => w.startsWith(cut));
  }
  return !mayHide(a, b) && !mayHide(b, a);
}

/// Cheaper makes of [p] to put in its place, cheapest pack first. [skip]: barcodes that are on the list already.
/// [near] looks for what isn't quite the same ([standsIn], or the same group in products.json) instead of the same
/// thing in another make.
List<Product> safeSwaps(Product p, Catalog c, Map<String, Deal> dealsById,
    {double amount = 1, Set<String> skipTags = const {}, Set<String> skip = const {}, bool near = false}) {
  final base = effectivePerUnit(p, dealsById, skipTags: skipTags), kind = kindWord(p.name);
  if (base == null || base <= 0 || !base.isFinite || p.cats.isEmpty) return const [];
  final group = near ? {...tidyProducts.standIns(p.code)} : const <String>{};
  final byName = kind != null && !_neverKinds.contains(kind);
  if (!byName && group.isEmpty) return const [];
  if (p.cats.any(_neverSwap.contains)) return const [];
  double size(Product x) => x.price / x.perUnit!;
  // what this many cost at the till: "3 ב־10" is no price for one
  double cost(Product x) =>
      lineCost(effectivePrice(x, dealsById, skipTags: skipTags, qty: x.weighted ? null : amount), amount, byWeight: x.weighted).cost;
  final now = cost(p);
  final out = <({Product p, double price})>[];
  final candidates = {
    if (byName) ...?_kindIndex(c)[kind],
    for (final code in group)
      if (c.byCode[code] case final q? when q.perUnit != null && q.perUnit! > 0) q,
  };
  for (final q in candidates) {
    if (q.code == p.code || q.unit != p.unit || q.weighted != p.weighted || skip.contains(q.code)) continue;
    if (!q.cats.any(p.cats.contains)) continue;
    final pu = effectivePerUnit(q, dealsById, skipTags: skipTags);
    // under 40% of the regular price per unit it is hardly the same thing, or the file has a wrong size
    if (pu == null || pu > base * 0.97 || q.perUnit! < p.perUnit! * (near ? 0.3 : 0.4)) continue;
    if (!p.weighted && (size(q) < size(p) * 0.9 || size(q) > size(p) * 2)) continue; // a smaller pack isn't a saving
    final price = cost(q);
    if (price > now - 0.3 || !(near ? group.contains(q.code) || (byName && standsIn(p, q, c)) : sameThing(p, q, c))) continue;
    out.add((p: q, price: price));
  }
  out.sort((a, b) => a.price.compareTo(b.price));
  return [for (final o in out) o.p];
}

/// Small packs that are bought because they are small (a bottle or a bag for each child): no family pack instead.
const _portions = {'soft_drinks', 'snacks', 'yogurt'};

/// The same thing in other packs that add up to the same quantity: two 1 litre cartons for one of 2 litres, or one
/// family pack for three small ones. Cheapest first, each with how many to take instead of [amount].
List<({Product p, double amount})> otherPacks(Product p, double amount, Catalog c, Map<String, Deal> dealsById,
    {Set<String> skipTags = const {}, Set<String> skip = const {}}) {
  final kind = kindWord(p.name);
  if (p.weighted || amount < 1 || amount != amount.roundToDouble()) return const [];
  if (p.perUnit == null || p.perUnit! <= 0 || kind == null || _neverKinds.contains(kind)) return const [];
  if (p.cats.isEmpty || p.cats.any(_neverSwap.contains)) return const [];
  double size(Product x) => x.price / x.perUnit!;
  double cost(Product x, double n) => lineCost(effectivePrice(x, dealsById, skipTags: skipTags, qty: n), n).cost;
  final now = cost(p, amount), want = size(p) * amount;
  final out = <({Product p, double amount, double price})>[];
  for (final q in _kindIndex(c)[kind] ?? const <Product>[]) {
    if (q.code == p.code || q.unit != p.unit || q.weighted || skip.contains(q.code)) continue;
    if (!q.cats.any(p.cats.contains) || q.perUnit! < p.perUnit! * 0.4) continue;
    final n = (want / size(q)).roundToDouble();
    // six at most: more is a load to carry, and often a wrong size in the file
    if (n < 1 || n == amount || (n > amount && n > 6) || (n * size(q) / want - 1).abs() > 0.03) continue;
    if (n < amount && p.cats.any(_portions.contains)) continue;
    final price = cost(q, n);
    // every pack more to carry has to be worth a shekel
    if (price > now - (n > amount ? n - amount : 1) || !sameThing(p, q, c)) continue;
    out.add((p: q, amount: n, price: price));
  }
  out.sort((a, b) => a.price.compareTo(b.price));
  return [for (final o in out) (p: o.p, amount: o.amount)];
}
