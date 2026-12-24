import 'catalog.dart';

/// How search results are ordered. Everything is learned from the names and the catalog's own categories; there is
/// no list of products here. A result is compared by these, in this order:
///
///  1. how the typed words sit in the name ([_fit]): the name is just that ("מלפפון") > starts with it
///     ("חלב תנובה") > has it as a whole word ("משקה חלב") > only after "עם/בטעם…" ("קרקר עם חלב") >
///     starts with a longer word ("חלבה", or חלב while still typing "חל") > a longer word further on > anywhere,
///     the maker and the barcode included
///  2. the words in the order they were typed, next to each other
///  3. in the category most of the best-fitting products are in, so "ביצי שוקולד" comes after the eggs
///     (a product found only by its tidy name comes one step later)
///  4. bought before by this family, then on promotion, then the words exactly as typed, then the shorter
///     (plainer) name
class SearchQuery {
  final List<String> words;
  final List<_Word> _words;
  SearchQuery._(this.words, this._words);

  factory SearchQuery(String q) {
    final words = plainText(q).split(_spaces).where((w) => w.isNotEmpty).toList();
    return SearchQuery._(words, [for (var i = 0; i < words.length; i++) _Word(words[i], last: i == words.length - 1)]);
  }

  bool get isEmpty => words.isEmpty;

  /// Every word is somewhere in the name (the price file's or the tidy one), maker or barcode, or another form of it is a word of the name
  /// ("עגבניות" finds "עגבניה").
  bool matches(Product p) => _own(p) || (p.tidy != null && _in(p.tidy!.text, () => p.tidy!.words));

  /// Found by the price file's own name, maker or barcode, without the tidy name.
  bool _own(Product p) => _in(p.searchText, () => p.nameWords);

  bool _in(String text, List<String> Function() names) {
    for (final w in _words) {
      // the letters all forms share: one quick look rules out nearly the whole catalog
      if (!text.contains(w.stem)) return false;
      if (!text.contains(w.text) && !names().any(w.forms.contains)) return false;
    }
    return true;
  }

  List<Product> rank(List<Product> hits, {required bool Function(Product) onPromo, Set<String> bought = const {}}) {
    final whole = [for (final w in _words) _isWholeWord(w, hits)];
    final rows = [for (final p in hits) (p: p, fit: _fit(p, whole))];
    final cat = _mainCategory(rows);
    final scored = [
      for (final r in rows)
        (
          p: r.p,
          score: r.fit.level * 32 +
              (_own(r.p) ? 0 : 32) +
              (r.fit.inOrder ? 0 : 16) +
              (cat != null && !r.p.cats.contains(cat) ? 8 : 0) +
              (bought.contains(r.p.code) ? 0 : 4) +
              (onPromo(r.p) ? 0 : 2) +
              (words.every(r.p.searchText.contains) ? 0 : 1),
        )
    ]..sort((a, b) {
        final s = a.score.compareTo(b.score);
        return s != 0 ? s : a.p.name.length.compareTo(b.p.name.length);
      });
    return [for (final s in scored) s.p];
  }

  /// What the words name, for picking a product without asking: [kinds] are the products that are that thing
  /// (level 0 or 1 in the category most of them share, so "חלב" isn't "חלבה" or "שוקולד חלב"), and [just] those
  /// whose whole name it is ("עגבניה" for "עגבניות").
  ({List<Product> just, List<Product> kinds}) meaning(List<Product> hits) {
    final whole = [for (final w in _words) _isWholeWord(w, hits)];
    final rows = [for (final p in hits) (p: p, fit: _fit(p, whole))];
    final cat = _mainCategory(rows);
    final near = [
      for (final r in rows)
        if (r.fit.level <= 1 && (cat == null || r.p.cats.contains(cat))) r
    ];
    return (just: [for (final r in near) if (r.fit.level == 0) r.p], kinds: [for (final r in near) r.p]);
  }

  /// The price files cut names at 20 letters, so "חל" can look like a word at the end of a name when it is the start
  /// of חלב. False when [w] is seen mostly there: it is a word still being typed.
  static bool _isWholeWord(_Word w, List<Product> hits) {
    var inside = 0, atCut = 0;
    for (final p in hits) {
      final at = p.nameWords.indexWhere(w.forms.contains);
      if (at < 0) continue;
      _cutName(p) && at == p.nameWords.length - 1 ? atCut++ : inside++;
    }
    return inside * 3 >= atCut;
  }

  static bool _cutName(Product p) => p.name.length >= 19;

  /// 0 the name is just the typed words · 1 starts with one of them · 2 whole words · 3 whole words, but after
  /// "עם/בטעם…" · 4 starts with a longer word · 5 a longer word further on · 6 anywhere else.
  ({int level, bool inOrder}) _fit(Product p, List<bool> whole) {
    final own = p.tidy == null || _own(p);
    final name = own ? p.nameWords : p.tidy!.words;
    if (words.length == 1 && p.code == words.first) return (level: 0, inOrder: true);
    // "750 שמפו", "מארז אבוקדו": the size in front isn't the start of the name
    var first = name.indexWhere((n) => !_isSize(n));
    if (first < 0) first = 0;
    var cut = name.indexWhere(_sideWords.contains);
    if (cut <= 0) cut = name.length;
    var level = 1;
    var starts = false, inOrder = true;
    var prev = -1;
    final used = <int>{};
    for (var k = 0; k < _words.length; k++) {
      final w = _words[k];
      var at = prev + 1 < name.length && w.forms.contains(name[prev + 1]) ? prev + 1 : name.indexWhere(w.forms.contains);
      if (own && !whole[k] && at == name.length - 1 && _cutName(p)) at = -1;
      int l;
      if (at >= 0) {
        l = at < cut ? 1 : 3;
        used.add(at);
      } else if (k > 0 && p.makerWords.any(w.forms.contains)) {
        l = 1; // "חלב תנובה" where only the maker column says תנובה
        at = prev;
      } else {
        at = name.indexWhere((n) => n.startsWith(w.text));
        l = at < 0 ? 6 : 4;
      }
      if (at >= 0 && at <= first) starts = true;
      if (k > 0 && at != prev + 1 && at != prev) inOrder = false;
      prev = at;
      if (l > level) level = l;
    }
    // still typing "עגבנ": a name that is only that longer word ("עגבניה") counts as well as the full words
    if (level == 4 && starts) {
      var only = true;
      for (var i = 0; i < name.length && only; i++) {
        only = i == prev || used.contains(i) || _isSize(name[i]);
      }
      if (only) return (level: 1, inOrder: false);
    }
    if ((level == 1 || level == 4) && !starts) level++;
    if (level == 1) {
      var just = true;
      for (var i = 0; i < name.length && just; i++) {
        just = used.contains(i) || _isSize(name[i]);
      }
      if (just) level = 0;
    }
    return (level: level, inOrder: inOrder);
  }

  /// The category most of the best-fitting products share, null when they have none.
  static String? _mainCategory(List<({Product p, ({int level, bool inOrder}) fit})> rows) {
    if (rows.isEmpty) return null;
    // a name that is just the typed words says best what they mean: "עגבניה" makes עגבניות a vegetable,
    // although most names that start with it are cans
    final best = rows.map((r) => r.fit.level).reduce((a, b) => a < b ? a : b);
    final votes = <String, int>{};
    for (final r in rows) {
      if (r.fit.level == best && r.p.cats.isNotEmpty) votes[r.p.cats.first] = (votes[r.p.cats.first] ?? 0) + 1;
    }
    if (votes.isEmpty) return null;
    return votes.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }
}

/// One typed word and the other forms it can take in a product name.
class _Word {
  final String text;
  final Set<String> forms;
  final String stem; // what all the forms start with
  _Word._(this.text, this.forms, this.stem);

  factory _Word(String w, {required bool last}) {
    final forms = {w, ..._otherForms(w, last: last)};
    var stem = w;
    for (final f in forms) {
      while (!f.startsWith(stem)) {
        stem = stem.substring(0, stem.length - 1);
      }
    }
    return _Word._(w, forms, stem);
  }
}

/// Singular, plural and construct forms: ביצים → ביצה, ביצי · עגבניה → עגבניות · לימון → לימונים.
Iterable<String> _otherForms(String w, {required bool last}) {
  if (w.length < 3 || !_hebrew.hasMatch(w)) return const [];
  if (_toFinal.containsKey(w[w.length - 1])) return const []; // a plain כמנפצ at the end: a word still being typed
  String closed(String s) => s.substring(0, s.length - 1) + (_toFinal[s[s.length - 1]] ?? s[s.length - 1]);
  if (w.length > 4 && (w.endsWith('ים') || w.endsWith('ות'))) {
    final s = w.substring(0, w.length - 2);
    return [closed(s), '$sה', '$sת', if (w.endsWith('ים')) '$sי'];
  }
  // "תפוחי אדמה" → "תפוח אדמה"
  if (!last && w.length > 3 && w.endsWith('י')) return [closed(w.substring(0, w.length - 1)), '$wם'];
  if (w.endsWith('י')) return const []; // תפוחי, עגבני: a construct or a word still being typed
  if (w.endsWith('ה')) {
    final s = w.substring(0, w.length - 1);
    return ['$sות', '$sים', '$sת'];
  }
  final s = w.substring(0, w.length - 1) + (_toRegular[w[w.length - 1]] ?? w[w.length - 1]);
  // "תפוח אדמה" → "תפוחי אדמה"; a word on its own doesn't take it, or חלב would find חלבי
  return ['$sים', '$sות', if (!last) '$sי'];
}

const _toRegular = {'ך': 'כ', 'ם': 'מ', 'ן': 'נ', 'ף': 'פ', 'ץ': 'צ'};
const _toFinal = {'כ': 'ך', 'מ': 'ם', 'נ': 'ן', 'פ': 'ף', 'צ': 'ץ'};
final _hebrew = RegExp(r'^[\u05d0-\u05ea]+$');
final _spaces = RegExp(r'\s+');
final _quoteMarks = RegExp('[\'"`´’‘“”׳״]');
// ' " ` ´ and the Hebrew and curly ones; Hebrew letters, spaces and digits are ruled out by the first test
bool _isQuote(int c) =>
    ((c > 0x20 && c < 0x28) || c == 0x60 || c == 0xb4 || c > 0x5ea) &&
    const {0x22, 0x27, 0x60, 0xb4, 0x5f3, 0x5f4, 0x2018, 0x2019, 0x201c, 0x201d}.contains(c);

/// From here on the name says what is in it or next to it, not what it is.
const _sideWords = {'עם', 'טעם', 'בטעם', 'בטעמי', 'ניחוח', 'בניחוח', 'בריח', 'בתוספת', 'ללא', 'בלי', 'ברוטב', 'בשמן', 'במילוי', 'להכנת'};

/// Pack and size words: "מים 2 ליטר" is still just "מים".
const _sizeWords = {'גרם', 'גר', 'ג', 'קג', 'קילו', 'ליטר', 'ליט', 'לי', 'ל', 'מל', 'יח', 'יחי', 'יחידות', 'במשקל', 'מארז', 'ארוז'};

bool _isSize(String word) => _isDigit(word.codeUnitAt(0)) || _sizeWords.contains(word);

/// Lower case without quote marks, so קוטג finds קוטג' and "קג" finds ק"ג.
String plainText(String s) {
  final low = s.toLowerCase();
  for (var i = 0; i < low.length; i++) {
    if (_isQuote(low.codeUnitAt(i))) return low.replaceAll(_quoteMarks, '');
  }
  return low; // most names have none: the first search goes over the whole catalog
}

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
bool _isLetter(int c) => (c >= 0x5d0 && c <= 0x5ea) || (c >= 0x61 && c <= 0x7a) || (c >= 0xc0 && c <= 0x24f);

/// The words and numbers of a name, digits split from letters: "חלב 3%, 1ל" → [חלב, 3%, 1, ל].
/// Read letter by letter: it runs on thousands of names while typing, where a regular expression is felt.
List<String> wordsOf(String name) {
  final s = plainText(name);
  final out = <String>[];
  var i = 0;
  while (i < s.length) {
    final start = i;
    if (_isLetter(s.codeUnitAt(i))) {
      while (i < s.length && _isLetter(s.codeUnitAt(i))) {
        i++;
      }
    } else if (_isDigit(s.codeUnitAt(i))) {
      while (i < s.length &&
          (_isDigit(s.codeUnitAt(i)) || // 1.5 is one number
              (s[i] == '.' && i + 1 < s.length && _isDigit(s.codeUnitAt(i + 1))))) {
        i++;
      }
      if (i < s.length && s[i] == '%') i++;
    } else {
      i++;
      continue;
    }
    out.add(s.substring(start, i));
  }
  return out;
}
