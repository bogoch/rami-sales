/// "לא היה על המדף": a product that wasn't in the shop today. It is written at the end of the row's note, with the
/// day ("3% בלבד · לא היה על המדף 22.12"), so older versions of the app and the WhatsApp text show it as it is,
/// and on another day it is only a remark: the row is back in its place for the next trip.
const notOnShelfText = 'לא היה על המדף';

final _mark = RegExp('(?:^|\\s*·\\s*|\\s+)$notOnShelfText (\\d{1,2}\\.\\d{1,2})(?!\\d|\\.\\d)');

String _day(DateTime d) => '${d.day}.${d.month}';

/// Marked today ([now]).
bool isNotOnShelf(String note, DateTime now) => _mark.allMatches(note).any((m) => m[1] == _day(now));

/// The note with the mark for today, once, whatever it held before. Saving cuts a note longer than [max] at its
/// end, where the mark is, so the rest gives way.
String markNotOnShelf(String note, DateTime now, {int max = 300}) {
  final mark = '$notOnShelfText ${_day(now)}';
  final own = clearNotOnShelf(note), room = max - mark.length - 3;
  if (own.isEmpty) return mark;
  return '${String.fromCharCodes(own.runes.take(room))} · $mark';
}

/// The person's own note, without the mark of any day.
String clearNotOnShelf(String note) {
  final first = _mark.firstMatch(note);
  if (first == null) return note;
  final own = note.replaceAll(_mark, '');
  // a dot left at the start belonged to the mark only when the mark was there
  return (first.start == 0 ? own.replaceFirst(RegExp(r'^\s*·\s*'), '') : own).trim();
}

String _markOf(String note) => _mark.allMatches(note).lastOrNull?[1] ?? '';

String _join(String own, String day) =>
    [if (own.isNotEmpty) own, if (day.isNotEmpty) '$notOnShelfText $day'].join(' · ');

/// A note changed on two phones since [had]: the text and the mark are two separate things, so marking a product
/// on one phone doesn't undo what was written on the other. For each, a change made here ([mine]) counts.
String mergeNotes(String had, String mine, String theirs) {
  if (theirs == had || mine == theirs) return mine;
  if (mine == had) return theirs;
  final own = clearNotOnShelf(mine), day = _markOf(mine);
  return _join(own != clearNotOnShelf(had) ? own : clearNotOnShelf(theirs), day != _markOf(had) ? day : _markOf(theirs));
}

/// Two rows became one: the first note wins, the other fills in what it doesn't have.
String joinNotes(String a, String b) {
  final own = clearNotOnShelf(a), day = _markOf(a);
  return _join(own.isEmpty ? clearNotOnShelf(b) : own, day.isEmpty ? _markOf(b) : day);
}
