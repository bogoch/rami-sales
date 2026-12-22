/// Reads a shopping list the way people write it in WhatsApp: "היי אמא, תביאי 2 חלב ולחם (פרוס), קילו עגבניות 🍅".
/// Only the words are read here; which product they mean is decided in list_match.dart.
library;

import 'shopping.dart' show kgText;

/// One thing the message asks for.
class PastedLine {
  /// What to buy, without the quantity ("עגבניות").
  final String name;
  final int qty;

  /// A weight the message gave ("חצי קילו"); [qty] is 1 then.
  final double? kg;

  /// What else was said about it: "אם יש", "3 שקיות", "פרוס".
  final String note;

  /// False for what doesn't look like something to buy (a greeting, a question, "לא צריך חלב").
  final bool likely;
  const PastedLine(this.name, {this.qty = 1, this.kg, this.note = '', this.likely = true});

  PastedLine _plus(PastedLine o) => PastedLine(name,
      qty: kg != null || o.kg != null ? 1 : (qty + o.qty).clamp(1, _maxQty),
      kg: kg == null && o.kg == null ? null : (kg ?? 0) + (o.kg ?? 0),
      note: joinNotes(note, o.note),
      likely: likely || o.likely);

  @override
  String toString() => '${likely ? '' : '?'}$name${kg != null ? ' $kgק' : qty > 1 ? ' ×$qty' : ''}${note.isEmpty ? '' : ' ($note)'}';
}

/// Two remarks as one, without saying the same thing twice.
String joinNotes(String a, String b) => a.isEmpty || b.contains(a)
    ? b
    : b.isEmpty || a.contains(b)
        ? a
        : '$a, $b';

/// [cut]: the message was longer than what is read, so its end is missing.
typedef PastedList = ({List<PastedLine> lines, bool cut});

const kPasteMaxChars = 10000, kPasteMaxLines = 100;
const _maxQty = 99;

PastedList parsePastedList(String text) {
  var cut = text.length > kPasteMaxChars;
  if (cut) text = text.substring(0, kPasteMaxChars);
  final out = <PastedLine>[];
  final at = <String, int>{};
  for (final piece in _pieces(text)) {
    final l = _read(piece);
    if (l == null) continue;
    final key = '${l.likely}|${l.name.toLowerCase()}';
    final k = at[key];
    if (k != null) {
      // the same greeting twice is still one row, the same product twice is two of it
      if (l.likely) out[k] = out[k]._plus(l);
      continue;
    }
    if (out.length >= kPasteMaxLines) {
      cut = true;
      break;
    }
    at[key] = out.length;
    out.add(l);
  }
  return (lines: out, cut: cut);
}

typedef _Piece = ({String text, bool? likely});

// ------------------------------------------------------------------ splitting the message
final _invisible = RegExp('[\u00AD\u061C\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]');

/// Pictures, with their joiners, and numbers in a box (1️⃣), which people use as bullets.
final _emoji = RegExp(
    '[0-9#*]\uFE0F?\u20E3|[\u{1F000}-\u{1FAFF}\u{2190}-\u{21FF}\u{2300}-\u{2BFF}\u{3030}\u{FE0F}\u{E0020}-\u{E007F}]+',
    unicode: true);

/// "[21/12, 23:40] אמא: ", "21.12.2026, 23:40 - אמא: " in front of a copied message.
final _stamp = RegExp(
    r'^\[?\s*\d{1,2}[./]\d{1,2}(?:[./]\d{2,4})?,?\s+\d{1,2}:\d{2}(?::\d{2})?\s*(?:\]\s*(?:[^:\]]{1,40}:\s*)?|[-–]\s*[^:]{1,40}:\s*)');
final _stampFirst = RegExp(r'^\[\s*\d{1,2}:\d{2},\s*\d{1,2}[./]\d{1,2}(?:[./]\d{2,4})?\s*\]\s*[^:\]]{1,40}:\s*');

/// Lines WhatsApp itself writes.
final _system = RegExp(
    r'<[^>]{0,40}(?:המדיה|ההודעה|media|edited)[^>]*>|^\s*(?:ההודעה הזו נמחקה|הודעה זו נמחקה|this message was deleted)\.?\s*$',
    caseSensitive: false);
final _bullet = RegExp(r'^\s*(?:[-–—•*·✓✔☐☑▪◦●○>»]+(?!\d+%)|\d{1,2}[.)](?=\s|[א-ת])|\[[ xXvV]?\])\s*');
final _ownHeader = RegExp(r'^רשימת קניות · רמי לוי');

Iterable<_Piece> _pieces(String text) sync* {
  text = text.replaceAll('\u00A0', ' ').replaceAll('\r', '\n').replaceAll(_invisible, '');
  // a list this app sent: its department titles and total are not things to buy
  final own = text.split('\n').any((l) => _ownHeader.hasMatch(l.trim()));
  for (var line in text.split('\n')) {
    line = line.replaceFirst(_stamp, '').replaceFirst(_stampFirst, '').replaceAll(_system, '').trim();
    if (own && RegExp(r'^(?:רשימת קניות ·|הערכה: |\*[^*]+\*$)').hasMatch(line)) continue;
    // struck out: already bought, or not needed any more
    line = line.replaceAllMapped(RegExp(r'~([^~]+)~'), (m) => '\n\u0000${m[1]}\n');
    for (final part in line.split('\n')) {
      if (part.startsWith('\u0000')) {
        yield (text: part.substring(1).trim(), likely: false);
      } else {
        yield* _splitLine(part, own: own);
      }
    }
  }
}

Iterable<_Piece> _splitLine(String line, {required bool own}) sync* {
  line = line.replaceAllMapped(RegExp(r'(^|\s)([*_])(\S(?:.*?\S)?)\2(?=$|[\s:,.])'), (m) => '${m[1]}${m[3]}'); // *bold*
  line = line.replaceAllMapped(_emoji, (m) => RegExp('[☐☑✓✔▪◦●○]').hasMatch(m[0]!) ? '•' : '\n');
  final numbered = RegExp(r'^\s*1[.)]').hasMatch(line);
  final dashed = RegExp(r'\s[-–]\s+(?=[א-ת])').allMatches(line).length >= 2;
  if (numbered) line = line.replaceAll(RegExp(r'\s(?=\d{1,2}[.)]\s*[א-ת])'), '\n');
  if (dashed && !own) line = line.replaceAll(RegExp(r'\s[-–]\s+(?=[א-ת])'), '\n');
  final parts = <String>[];
  var depth = 0;
  final lastClose = line.lastIndexOf(')'); // a bracket that never closes holds nothing
  final b = StringBuffer();
  void end() {
    parts.add(b.toString());
    b.clear();
  }

  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    final next = i + 1 < line.length ? line[i + 1] : ' ', prev = i > 0 ? line[i - 1] : ' ';
    if (c == '(') depth++;
    if (c == ')' && depth > 0) depth--;
    final stop = c == '\n' ||
        // a remark in brackets stays with its product, commas and all
        ((depth == 0 || i > lastClose) &&
            (';،|•·'.contains(c) ||
                (c == ',' && !(_isDigit(prev) && _isDigit(next))) || // 1,5 is a number
                (c == '+' && prev == ' ' && next == ' ') ||
                // "חלב. ביצים. לחם", but not "1. חלב" or "ק. ביאליק"
                (c == '.' && next == ' ' && i > 1 && _isHebrew(prev) && _isHebrew(line[i - 2]))));
    // "אתה בסופר? תביא חלב": the mark stays, it says what the first part was
    final ends = (c == '?' || c == '!') && next == ' ' && (depth == 0 || i > lastClose);
    if (ends) {
      b.write(c);
      end();
    } else if (stop) {
      if (c == '\n') depth = 0;
      end();
    } else {
      b.write(c);
    }
  }
  end();
  for (var p in parts) {
    p = p.replaceFirst(_bullet, '').trim();
    if (p.isEmpty) continue;
    // "ירקות: עגבניות", but "חלב: 2" is a quantity
    final colon = RegExp(r'^([^:()]{2,30}):(?!\s*\d)\s*').firstMatch(p);
    if (colon != null && !p.contains('://')) {
      yield (text: colon[1]!.trim(), likely: false);
      p = p.substring(colon.end).trim();
      if (p.isEmpty) continue;
    }
    if (p.length > 200) {
      yield (text: '${p.substring(0, 80)}…', likely: false); // no list item is that long
      continue;
    }
    if (own) {
      yield (text: p, likely: null);
      continue;
    }
    yield* _splitAnd(p);
  }
}

/// Words that start with ו on their own, so "סוכר וניל" is one product.
final _vavWord = RegExp(
    r'^(?:וו|וניל|וניש|ופל|ונוס|ואדל|ואזה|ואקום|וילי|ויול|ויט|ויסק|ויסוצ|ורד|ורוד|וזלי|ויוה|וישי|ואניש|וילון|ולרי|ויניל|וקס|ותיק)');

/// After these the words say what is in the product: "לחם עם שומשום וקימל".
final _inside = RegExp(r'(?:^|\s)(?:עם|בטעם|ברוטב|במילוי|של|בלי|ללא|בתוספת)\s');
const _looks = {
  'לבן', 'לבנה', 'לבנים', 'לבנות', 'שחור', 'שחורה', 'שחורים', 'שחורות', 'אדום', 'אדומה', 'אדומים', 'אדומות', //
  'ירוק', 'ירוקה', 'ירוקים', 'ירוקות', 'צהוב', 'צהובה', 'צהובים', 'צהובות', 'סגול', 'סגולה', 'כתום', 'כתומים', //
  'גדול', 'גדולה', 'גדולים', 'גדולות', 'קטן', 'קטנה', 'קטנים', 'קטנות', 'חריף', 'חריפה', 'מתוק', 'מתוקה', //
  'טרי', 'טריים', 'טרייה', 'טובים', 'טובות', 'יפים', 'יפות', 'בשלים', 'בשלות', 'קשה', 'רך', 'חצי',
};

/// "2 לחם ועגבניות" is two things.
Iterable<_Piece> _splitAnd(String p) sync* {
  final words = _words(p);
  // a sentence is judged as a whole ("אני בדרך ומגיעה עוד מעט")
  if (_isChat(_bare(p))) {
    yield (text: p, likely: null);
    return;
  }
  var start = 0;
  final cur = <String>[];
  var depth = 0;
  for (var i = 0; i < words.length; i++) {
    var w = words[i];
    var split = false;
    if (depth == 0 && (i > start || i == 0) && w.length > 1 && w.startsWith('ו')) {
      final rest = w.substring(1).replaceFirst(RegExp(r'^[-־]'), '');
      final num = RegExp(r'^\d').hasMatch(rest);
      split = (num || (rest.length >= 2 && _isHebrew(rest[0]))) &&
          !_vavWord.hasMatch(w) &&
          // "ולחם" after a comma: only the ו goes
          (i == 0 || (!_looks.contains(rest) && rest != 'רבע' && !_inside.hasMatch('${cur.join(' ')} ')));
      if (split) w = rest;
    }
    depth += '('.allMatches(w).length - ')'.allMatches(w).length;
    if (split && cur.isNotEmpty) {
      yield (text: cur.join(' '), likely: null);
      cur.clear();
      start = i;
    }
    cur.add(w);
  }
  yield (text: cur.join(' '), likely: null);
}

// ------------------------------------------------------------------ what isn't something to buy
/// Pieces made only of these are talk.
const _talk = {
  'היי', 'הי', 'הייי', 'היייי', 'אהלן', 'הלו', 'שלום', 'בוקר', 'ערב', 'לילה', 'צהריים', 'טוב', 'טובה', 'אור', 'אמא', //
  'אמאלה', 'אימא', 'אבא', 'אבאלה', 'סבתא', 'סבא', 'מותק', 'יקירי', 'יקירתי', 'אהובי', 'אהובה', 'אהובתי', 'חמוד', //
  'חמודה', 'נשמה', 'מאמי', 'תודה', 'תודהה', 'תודההה', 'רבה', 'מראש', 'המון', 'תודות', 'בבקשה', 'פליז', 'נשיקות', //
  'חיבוק', 'ביי', 'להתראות', 'אוקי', 'אוקיי', 'אוקיי!', 'סבבה', 'מעולה', 'יופי', 'מושלם', 'אחלה', 'כן', 'לא', 'שבת', //
  'שבוע', 'חג', 'שמח', 'לך', 'לכם', 'לכולם', 'משפחה', 'חחח', 'חח', 'חחחח', 'ok', 'hi', 'hey', 'hello', 'thanks', 'bye', //
  'please', 'וכו', 'וזהו', 'זהו', 'הכל', 'זה', 'קניות', 'רשימה', 'רשימת', 'הרשימה', 'לסופר', 'מהסופר', 'לקניות', //
};
const _hello = r'(?:היי+|הי|אהלן|הלו|שלום|בוקר טוב|ערב טוב|צהריים טובים|hi|hey|תודה(?: רבה)?)';

/// Sentences start like this, products don't.
final _sentence = RegExp(
    r'^(?:אני|אנחנו|אתה|אתם|הוא|היא|הם|מה|מתי|איפה|איך|למה|האם|כבר|נתראה|נדבר|תתקשר\S*|אתקשר|אגיע|נגיע|מגיע\S*|חוזר\S*|'
    r'אוהב\S*|אל|לא|יש|אם|כמה זה|בדרך|עוד מעט|עוד רגע|תגיד\S*|שכחתי|נראה|הנה|זאת|זה|ראית\S*|קנית\S*|לקחת\S*|http\S*|www\S*)(?:\s|$)',
    caseSensitive: false);
final _link = RegExp(r'https?://|www\.|\S+@\S+\.\S|\d{2,3}-?\d{7}', caseSensitive: false);

/// "תביאי בבקשה גם", "לא לשכוח", "צריך לקנות": said before the product.
final _ask = RegExp(
    r'^(?:(?:(?:אתה|את|אתם)(?=\s+ו?(?:תביא|תקנ|תוסיפ|תיקח|תוכל|יכול|צריכ?ה?|צריך|מוכן|מוכנה)(?:[הויא]*)\s)|ו?(?:אם אפשר|יכולה|יכולים|יכול|מוכנה|מוכן|תקנ[הוי]|קנ[הוי]|לקנות|תביא[יו]?|להביא|תוסיפ[יו]?|תוסיף|להוסיף|תיקח[יו]?|תיקח|קח[יו]?|לקחת|צריך|צריכים|צריכה|חייב|חייבים|'
    r'חייבת|תוכל[יו]?|תוכל|אפשר|אשמח|נא|בבקשה|לי|לנו|בבית|גם|עוד|אז|רק|פלוס|וגם|ועוד|תזכור|תזכרי|לזכור|לא לשכוח|אל תשכח[יו]?|אל תשכח|חסר|חסרה|חסרים|חסרות|'
    r'להשיג|מהסופר|בסופר|מרמי לוי))(?:\s+|$|:\s*))+');
/// Asked for, but not something to buy: "אתה יכול לאסוף את הילדים?", "צריך משהו?"
final _errand = RegExp(r'^(?:משהו(?:\s+מהסופר|\s+מהחנות)?$|(?:לאסוף|לבוא|להגיע|לחזור|להתקשר|לדבר|לעשות|לעבור|לקפוץ|לשלוח|לבדוק|להזמין|עזרה)(?:\s|$))');
final _ranOut = RegExp(r'^(?:נגמר(?:ו|ה)?|אין)\s+(?:(?:לנו|לי|כבר|בבית)\s+)*(?=[א-ת])');
final _notNeeded = RegExp(r'^(?:לא צריך|לא צריכים|אין צורך|לא לקנות|אל תקנ[הוי]|אל תביא[יו]?|אל תביא|יש (?:כבר|לנו|בבית)|כבר יש|קניתי|כבר קניתי)(?:\s|$)');

String _bare(String s) => s.replaceAll(RegExp('["\'`´׳״!?.,:~*_()]'), '').trim();

bool _isChat(String s) {
  final words = _words(s.toLowerCase());
  if (words.isEmpty) return true;
  if (words.every((w) => _talk.contains(w) || (w.startsWith('ו') && _talk.contains(w.substring(1))))) return true;
  if (_notNeeded.hasMatch(s)) return true;
  if (_ask.hasMatch(s) || _ranOut.hasMatch(s)) return false; // "לא לשכוח חלב"
  return _sentence.hasMatch(s) || _link.hasMatch(s);
}

// ------------------------------------------------------------------ one line
const _numberWords = {
  'אחד': 1, 'אחת': 1, 'שני': 2, 'שתי': 2, 'שניים': 2, 'שתיים': 2, 'זוג': 2, 'שלוש': 3, 'שלושה': 3, 'שלושת': 3, //
  'ארבע': 4, 'ארבעה': 4, 'חמש': 5, 'חמישה': 5, 'שש': 6, 'שישה': 6, 'שבע': 7, 'שבעה': 7, 'שמונה': 8, 'תשע': 9, //
  'תשעה': 9, 'עשר': 10, 'עשרה': 10,
};
final _numberWord = _numberWords.keys.join('|');
final _num = '(?:\\d{1,3}(?:[.,]\\d{1,2})?|$_numberWord)';
const _kiloWord = '(?:קילוגרם|קילו|ק["״\']{0,2}ג)';
const _gramWord = '(?:גרמים|גרם|גר[\'׳]?|ג[\'׳])';

/// "קילו וחצי", "2.5 ק״ג", "חצי קילו", "200 גרם": how much, wherever it stands in the line.
final _weight = RegExp('(?:^|(?<=\\s))(?:'
    '(?:(?<n>$_num)\\s*(?<nhalf>וחצי\\s+)?)?(?<part>חצי|רבע|½|¼)?\\s*(?<kilo>$_kiloWord)(?<half>\\s+וחצי|\\s+ורבע)?'
    '|(?<grams>\\d{2,4})\\s*$_gramWord'
    ')(?=\\s|\$|[(])');

/// How it is packed says how many, and is worth keeping as a remark.
const _packs = r'(?:בקבוקים|בקבוקי|בקבוק|פחיות|פחית|קרטונים|קרטוני|קרטון|ארגזים|ארגזי|ארגז|שישיות|שישיית|שישייה|שישיה|מארזים|מארזי|מארז|'
    r'שקיות|שקית|קופסאות|קופסת|קופסה|קופסא|צנצנות|צנצנת|גביעים|גביעי|גביע|סלסלות|סלסלת|סלסלה|ראשים|ראשי|ראש|צרורות|צרור|חבילות|חבילת|חבילה|'
    '''חב['׳]?|יחידות|יחידה|יח['׳]?)''';
final _pack = RegExp('^($_packs)(?:\\s+של)?\\s+(?=\\S)');
final _plainPack = RegExp('^(?:חבי|חב[\'׳]?\$|יח)');

/// "שקיות אשפה" are bags, not a bag of something.
final _isThePack = RegExp(r'^(?:אשפה|זבל|הקפאה|סנדוו?יץ\S*|אוכל|ואקום|נייר|פלסטיק|אחסון|חד|מתנה|קרח|תה|בישול|ריצ\S*|קוקי|נצרים|קש|מיון)(?:\s|$)');

final _lead = RegExp('^(?:[xX×*]\\s*)?(?:(\\d{1,2})(?:\\s*[-–]\\s*(\\d{1,2}))?(?![\\d.,%])\\s*(?:[xX×*](?=\\s|\\d|[א-ת]))?|($_numberWord)(?=\\s))\\s*(?=\\D)');
final _trail = RegExp('(?:\\s*[:=]\\s*|\\s+[-–]\\s*|\\s+[xX×*]?|\\s*[xX×*])\\s*(\\d{1,2})(?:\\s*(?:[xX×*]|$_packs))?\$');
final _trailWord = RegExp('\\s+(אחד|אחת|שניים|שתיים|שלוש|שלושה|ארבע|ארבעה|חמש|חמישה)(?:\\s+$_packs)?\$');

/// A number with one of these is the product's size: "1 ליטר מיץ", "3% שומן".
final _sizeFirst = RegExp(r'^\d{1,4}(?:[.,]\d+)?\s*(?:%|אחוז|ליטר|ל(?![א-ת])|מ["״]?ל(?![א-ת])|מיל|גליל|שכבות|up\b|ק["״]?ג|גר)', caseSensitive: false);
final _eggs = RegExp(r'^ביצ(?:ים|ה|י)(?![א-ת])');

/// Remarks written without brackets.
final _remark = RegExp(
    r'(?:^|\s)[-–]?\s*((?:רק\s+)?(?:אם (?:יש|אפשר|נשאר|במבצע|זה|הן|הם|הוא|היא)(?:\s.*)?|אולי|דחוף!?|לא דחוף|במבצע|מהמבצע|הכי זול\S*|לא חובה|לשבת|לשישי|לחג|למחר|להיום))\s*$');
final _price = RegExp(
    r'\s+(?:ב[-־]?\s?(?:₪\s?)?\d{1,3}[.,]\d{1,2}(?:\s*(?:₪|ש["״]?ח|שקל\S*))?(?=\s|$)|(?:ב[-־]?\s?)?(?:₪\s?\d{1,3}(?:[.,]\d{1,2})?|'
    r'\d{1,3}(?:[.,]\d{1,2})?\s*(?:₪|ש["״]?ח|שקל\S*))(?=\s|$)|ב[-־]?\d{1,3}$)');

/// "חיתולים מידה 4", "מטרנה שלב 2": the number says which one.
final _whichOne = RegExp(r'(?:^|\s)(?:מידה|מידות|מס[\x27׳]?|מספר|גודל|שלב)$');
final _soft = RegExp(r'^(אולי|קצת|כמה|הרבה|מעט)\s+(?=\S)');

PastedLine? _read(_Piece piece) {
  final original = piece.text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (!RegExp(r'[A-Za-zא-ת]').hasMatch(original)) return null; // "!!!", "...", a lone number
  PastedLine asIs() => PastedLine(original.replaceFirst(RegExp(r'[.,:]+$'), ''), likely: false);
  if (piece.likely == false) return asIs();

  var s = original;
  final notes = <String>[];
  int? qty;
  double? kg;
  final wasQuestion = s.endsWith('?');
  var asked = false; // "אתה יכול להביא חלב?" is a request

  // "עגבניות (אם יש, 3%)", "לחם (2)"
  s = s.replaceAllMapped(RegExp(r'\(([^()]*)\)?'), (m) {
    final t = m[1]!.trim();
    final n = RegExp(r'^[xX×]?\s*(\d{1,2})\s*[xX×]?$').firstMatch(t);
    if (n != null) {
      qty = int.parse(n[1]!);
    } else if (t.isNotEmpty && t != 'במבצע') {
      notes.add(t);
    }
    return ' ';
  }).trim();
  s = s.replaceAll(RegExp(r'[!?.]+$'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (_isChat(_bare(s))) return asIs();

  // "היי אמא תביאי בבקשה חלב תודה"
  s = s
      .replaceFirst(RegExp('^$_hello(?:\\s+(?:אמא|אבא|אימא|מותק|מאמי|סבתא|סבא|אהוב\\S*))?\\s+', caseSensitive: false), '')
      .replaceFirstMapped(_ask, (_) {
        asked = true;
        return '';
      })
      .replaceFirst(RegExp(r'\s+(?:בבקשה|תודה(?: רבה)?|פליז|please|וכו.?)$', caseSensitive: false), '');
  final gone = _ranOut.firstMatch(s);
  if (gone != null) {
    s = s.substring(gone.end); // "נגמר החלב"
    if (s.startsWith('ה') && s.split(' ').first.length > 3) s = s.substring(1);
  }
  // our own "שלח בוואטסאפ" writes a remark after a long dash
  final dash = s.indexOf(' – ');
  if (dash > 0 && !RegExp(r'^\s*\d+\s*$').hasMatch(s.substring(dash + 3))) {
    notes.add(s.substring(dash + 3).trim());
    s = s.substring(0, dash);
  }
  for (var m = _remark.firstMatch(s); m != null && m.start > 0; m = _remark.firstMatch(s)) {
    notes.insert(0, m[1]!.trim());
    s = s.substring(0, m.start).trim();
  }
  final soft = _soft.firstMatch(s);
  if (soft != null) {
    notes.add(soft[1]!);
    s = s.substring(soft.end);
  }
  s = s
      .replaceAllMapped(RegExp(r'(?<!\d\s?)%\s*(\d+(?:\.\d+)?)(?![\d%])'), (m) => '${m[1]}%') // "%3", as some keyboards turn it
      .replaceAllMapped(RegExp(r'(\d)\s*(?:%|אחוזים|אחוז)'), (m) => '${m[1]}%')
      .trim();

  s = s
      .replaceAllMapped(RegExp(r'(\d)\s*(?:\s1/2|½)(?=\s)'), (m) => '${m[1]}.5')
      .replaceAll(RegExp(r'(?<![\d/])1/2(?=\s)'), 'חצי')
      .replaceAll(RegExp(r'(?<![\d/])1/4(?=\s)'), 'רבע')
      .replaceAll(RegExp(r'(?<![\d/])3/4(?=\s)'), '0.75');
  // "חלב ב7.90": what it costs is a remark
  s = s.replaceFirstMapped(_price, (m) {
    if (m.start == 0) return m[0]!;
    notes.add(m[0]!.trim());
    return '';
  }).trim();

  // weight first, or "2 קילו עגבניות" would be two of "קילו עגבניות"
  final w = _weight.firstMatch(s);
  if (w != null) {
    final rest = '${s.substring(0, w.start)} ${s.substring(w.end)}'.replaceAll(RegExp(r'\s+'), ' ').trim();
    // two different numbers ("2 גבינה צהובה 200 גרם"): the first is how many
    if (rest.isNotEmpty) {
      kg = _kilos(w);
      s = rest.replaceFirst(RegExp(r'^של\s+'), '');
    }
  }

  final size = _sizeFirst.hasMatch(s);
  final lead = size ? null : _lead.firstMatch(s);
  final trail = _trail.firstMatch(s);
  if (lead != null && lead.end < s.length) {
    final hi = int.tryParse(lead[2] ?? '');
    qty = hi ?? int.tryParse(lead[1] ?? '') ?? _numberWords[lead[3]];
    if (hi != null) notes.add('${lead[1]}-${lead[2]}');
    s = s.substring(lead.end).trim();
  } else if (trail != null && trail.start > 0 && !_whichOne.hasMatch(s.substring(0, trail.start)) && !(int.parse(trail[1]!) > 20 && !_eggs.hasMatch(s))) {
    qty = int.parse(trail[1]!);
    s = s.substring(0, trail.start).trim();
  } else if (_trailWord.firstMatch(s) case final t? when t.start > 0 && !_whichOne.hasMatch(s.substring(0, t.start))) {
    qty = _numberWords[t[1]];
    s = s.substring(0, t.start).trim();
  }
  // "2 חבילות פסטה", "קרטון חלב"
  final pack = _pack.firstMatch(s);
  if (pack != null && !_isThePack.hasMatch(s.substring(pack.end))) {
    if (!_plainPack.hasMatch(pack[1]!)) notes.add(pack[1]!);
    s = s.substring(pack.end).trim();
  }
  if (RegExp(r'^(חצי|רבע)\s+\S').firstMatch(s) case final h?) {
    notes.add(h[1]!); // "חצי לחם"
    s = s.substring(4).trim();
  }
  s = s.replaceFirst(RegExp(r'^של\s+'), '').replaceAll(RegExp(r'^[\s\-–:]+|[\s\-–:.,]+$'), '').trim();
  if (qty == 0) return PastedLine(original, likely: false);
  if (!RegExp(r'[A-Za-zא-ת]').hasMatch(s) || RegExp('^$_kiloWord\$').hasMatch(s)) return asIs();

  // eggs come in twelves: "30 ביצים" is one tray
  if (_eggs.hasMatch(s) && (qty ?? 1) >= 6) {
    notes.add('$qty יחידות');
    qty = 1;
  }
  if (kg != null && (qty ?? 1) > 1) {
    // "2 גבינה צהובה 200 גרם": two packs of that size
    notes.insert(0, kgText(kg));
    kg = null;
  }
  if (asked && _errand.hasMatch(_bare(s))) return asIs();
  final words = _words(s).length;
  return PastedLine(s,
      qty: (qty ?? 1).clamp(1, _maxQty),
      kg: kg,
      note: notes.fold('', joinNotes),
      likely: words <= 6 && !(wasQuestion && !asked && words > 2) && !_isChat(_bare(s)));
}

double _kilos(RegExpMatch m) {
  final g = m.namedGroup('grams');
  if (g != null) return int.parse(g) / 1000;
  final n = m.namedGroup('n');
  final count = n == null ? null : _numberWords[n]?.toDouble() ?? double.parse(n.replaceAll(',', '.'));
  final part = switch (m.namedGroup('part')) { 'חצי' || '½' => 0.5, 'רבע' || '¼' => 0.25, _ => null };
  final more = m.namedGroup('nhalf') != null
      ? 0.5
      : switch (m.namedGroup('half')?.trim()) { 'וחצי' => 0.5, 'ורבע' => 0.25, _ => 0.0 };
  final kg = part != null ? (count ?? 1) * part : (count ?? 1) + more;
  return kg <= 0 ? 1 : kg.clamp(0.01, 99).toDouble();
}

List<String> _words(String s) => s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
bool _isDigit(String c) => c.codeUnitAt(0) >= 0x30 && c.codeUnitAt(0) <= 0x39;
bool _isHebrew(String c) => c.codeUnitAt(0) >= 0x5d0 && c.codeUnitAt(0) <= 0x5ea;
