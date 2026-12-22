import 'shopping.dart';

/// Downloads the newest version directly (every release has the app under this name).
const kReleaseUrl = 'https://github.com/bogoch/rami-sales/releases/latest/download/rami-sales.apk';

/// The WhatsApp invite to the shared list. The code stands on its own line, so it is easy to copy, and
/// [householdCodeIn] finds it when the whole message is pasted.
String householdInvite(String code) => '''
בואו לרשימת הקניות המשותפת שלנו, באפליקציה "מבצעים רמי לוי":

1. לוחצים על הקישור, האפליקציה יורדת לטלפון, ופותחים את הקובץ כדי להתקין:
$kReleaseUrl
2. נכנסים ל"רשימה" ולוחצים על סמל האנשים למעלה
3. מדביקים שם את כל ההודעה הזאת ולוחצים "הצטרפות"

קוד הבית:
$code''';

/// Direction marks, isolates and zero-width characters that chats add around text.
final _invisible = RegExp('[\u00AD\u061C\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]');
final _notWord = RegExp(r'[^A-Za-z0-9]+');
final _urlish = RegExp(r'[/\\@=&%#]|[A-Za-z0-9][.?:][A-Za-z0-9]|www\.', caseSensitive: false);
final _grouped = RegExp(r'^(\w{4}([ -]+\w{4}){2}|\w{6}[ -]+\w{6}|\w{3}([ -]+\w{3}){3})$');
final _label = RegExp(r'(^|\s)([("*_]*code):', caseSensitive: false, multiLine: true);
// "הקוד: abcdefgh 2345": only right after the word "code", since a product and a number can look the same
final _split = RegExp(
    r'(?:(?<!ר)קוד|\bcode)(?:\s+(?:הבית|שלנו|הוא|is))*[\s:"*־]*([a-z0-9]+)[ \u00A0]([a-z0-9]+)(?![\w-]|[./@:][a-z0-9])',
    caseSensitive: false);
final _letter = RegExp('[a-z]'), _digit = RegExp('[0-9]');

/// The household code in any pasted text (the whole invite, a chat with several messages, or the code alone),
/// or null when there is none or more than one. Pieces of links never count. Inside other text a code has
/// letters and digits; one with letters only (rare) must stand alone on its line, so a word isn't taken for it.
String? householdCodeIn(String text) {
  final clean = text.replaceAll(_invisible, '').replaceAllMapped(_label, (m) => '${m[1]}${m[2]} ');
  final whole = normalizeHouseholdCode(clean);
  if (whole != null) return whole;
  final sure = <String>{}, maybe = <String>{};
  void check(String s, {required bool alone}) {
    final code = normalizeHouseholdCode(s);
    if (code == null || !_letter.hasMatch(code)) return; // digits only: a phone number
    if (_digit.hasMatch(code)) {
      sure.add(code);
    } else if (alone) {
      maybe.add(code);
    }
  }

  for (final line in clean.split(RegExp(r'[\r\n]+'))) {
    final tokens = line.split(RegExp(r'\s+')).where((t) => t.isNotEmpty && !_urlish.hasMatch(t)).toList();
    // a code written in groups: "קוד: abcd efgh 2345"
    final latin = line.replaceAll(RegExp(r'^[^A-Za-z0-9]+|[^A-Za-z0-9]+$'), '');
    if (_grouped.hasMatch(latin) && _digit.hasMatch(latin)) check(latin.replaceAll('-', ''), alone: true);
    for (final t in tokens) {
      // "קוד:abcdefgh2345." and "*abcdefgh2345*", but not a part of "abc-abcdefgh2345"
      final words = t.split(RegExp(r'[\u0590-\u05FF]+|[^\w-]+'));
      for (final w in words) {
        final s = w.replaceAll(RegExp(r'^[_-]+|[_-]+$'), '');
        if (!s.contains(_notWord)) check(s, alone: tokens.length == 1 && latin == s);
      }
    }
  }
  if (sure.isEmpty) {
    for (final m in _split.allMatches(clean)) {
      check('${m[1]}${m[2]}', alone: false);
    }
  }
  final found = sure.isNotEmpty ? sure : maybe;
  return found.length == 1 ? found.single : null;
}

const _codeShape = r'([a-z0-9]{12}|[a-z0-9]{4}(?:[ -]+[a-z0-9]{4}){2}|[a-z0-9]{6}[ -]+[a-z0-9]{6})(?![a-z0-9])';
final _labelled = RegExp('קוד הבית(?: שלנו)?[\\s:"*_]*$_codeShape', caseSensitive: false);
final _bare = RegExp('^["*_(]*(?:(?:הנה )?ה?קוד(?: הבית)?(?: שלנו)?[ :"*_]+)?$_codeShape["*_).]*\$', caseSensitive: false);

/// True when a text pasted as a shopping list is really an invite: it has the invite's "קוד הבית" with a code
/// after it, or is nothing but a code. Stricter than [householdCodeIn], so a list with an odd word or a model
/// number in it stays a list.
bool isHouseholdInvite(String text) {
  final clean = text.replaceAll(_invisible, '').trim();
  bool code(RegExpMatch m) => normalizeHouseholdCode(m[1]!.replaceAll('-', ''))?.contains(_letter) ?? false;
  if (_labelled.allMatches(clean).any(code)) return true;
  final only = _bare.firstMatch(clean);
  return only != null && code(only) && _digit.hasMatch(only[1]!);
}

/// What to show when creating or joining failed: the app's own Hebrew messages as they are, never the
/// text of a technical error (it is in English and may hold the address).
String householdError(Object e) =>
    e is String && RegExp('[א-ת]').hasMatch(e) ? e : 'אין חיבור. נסו שוב';
