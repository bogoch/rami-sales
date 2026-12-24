import 'not_on_shelf.dart';
import 'shopping.dart';

/// What a sync brought from the other phones in the household. Kept in memory only, to tell the person shopping.
class ListChanges {
  final List<ListItem> added; // open rows that weren't here
  final List<ListItem> updated; // quantity, weight, note or product changed
  final List<ListItem> missing; // marked now as not on the shelf (not in [updated] too)
  final List<ListItem> returned; // taken back out of the cart
  final List<ListItem> ticked; // put in the cart
  final List<ListItem> removed; // open rows that are gone
  final bool finished; // "סיימתי" on another phone: the cart was cleared
  const ListChanges(
      {this.added = const [],
      this.updated = const [],
      this.missing = const [],
      this.returned = const [],
      this.ticked = const [],
      this.removed = const [],
      this.finished = false});

  static const none = ListChanges();

  bool get isEmpty =>
      !finished && toNotice.isEmpty && ticked.isEmpty && removed.isEmpty;

  /// Rows that now need picking and are new or different: worth a highlight.
  List<ListItem> get toNotice => [...added, ...updated, ...missing, ...returned];
}

/// Compares the list just before and just after a sync put the household's rows in place. This phone's own changes
/// are in both, so they never show up here.
ListChanges listChanges(List<ListItem> before, List<ListItem> after) {
  final was = {for (final i in before) i.id: i};
  final now = {for (final i in after) i.id};
  String key(ListItem i) => Staple.keyOf(i.name, i.code);
  final today = DateTime.now();
  final added = <ListItem>[], updated = <ListItem>[], missing = <ListItem>[], returned = <ListItem>[], ticked = <ListItem>[];
  final wasOpen = {for (final i in before) if (!i.done) key(i)};
  for (final i in after) {
    final b = was[i.id];
    if (b == null) {
      // the same product added on both phones becomes one row: not news here
      if (!i.done && !wasOpen.contains(key(i))) added.add(i);
    } else if (b.done != i.done) {
      (i.done ? ticked : returned).add(i);
    } else if (!i.done &&
        (b.qty != i.qty || b.kg != i.kg || b.note != i.note || b.name != i.name || b.code != i.code)) {
      (isNotOnShelf(i.note, today) && !isNotOnShelf(b.note, today) ? missing : updated).add(i);
    }
  }
  final gone = [for (final i in before) if (!now.contains(i.id)) i];
  final cleared = gone.where((i) => i.done).length;
  // one row deleted from the cart while others stay is not the end of the trip
  final finished = cleared > 1 || (cleared == 1 && !before.any((i) => i.done && now.contains(i.id)));
  final openNow = {for (final i in after) if (!i.done) key(i)};
  return ListChanges(
    added: added,
    updated: updated,
    missing: missing,
    returned: returned,
    ticked: ticked,
    removed: [for (final i in gone) if (!i.done && !openNow.contains(key(i))) i],
    finished: finished,
  );
}

/// Two syncs in a row told as one: each row by what happened to it last.
ListChanges joinChanges(ListChanges a, ListChanges b) {
  final later = {for (final i in [...b.toNotice, ...b.ticked, ...b.removed]) i.id: i};
  List<ListItem> keep(List<ListItem> l) => [for (final i in l) if (!later.containsKey(i.id)) i];
  final wasAdded = {for (final i in a.added) i.id};
  // marked and then changed: the mark is still the news, unless it was taken back
  final today = DateTime.now(), marked = {for (final i in a.missing) i.id};
  bool stillMissing(ListItem i) => marked.contains(i.id) && isNotOnShelf(i.note, today);
  return ListChanges(
    // added and then changed: still new to the reader
    added: [...keep(a.added), for (final i in [...b.updated, ...b.missing]) if (wasAdded.contains(i.id)) i, ...b.added],
    updated: [...keep(a.updated), for (final i in b.updated) if (!wasAdded.contains(i.id) && !stillMissing(i)) i],
    missing: [
      ...keep(a.missing),
      for (final i in b.updated) if (stillMissing(i)) i,
      for (final i in b.missing) if (!wasAdded.contains(i.id)) i,
    ],
    returned: [...keep(a.returned), ...b.returned],
    ticked: [...keep(a.ticked), ...b.ticked],
    // came and went before anyone was told: nothing to say
    removed: [...keep(a.removed), for (final i in b.removed) if (!wasAdded.contains(i.id)) i],
    finished: a.finished || b.finished,
  );
}

/// The changes in a line or two for the person shopping, null when there is nothing to say.
/// [me]: this phone's name, not repeated back. Who ticked isn't stored, so that part only says "another phone".
String? changesText(ListChanges c, {String me = ''}) {
  String name(ListItem i) => i.title.length <= 40 ? i.title : '${String.fromCharCodes(i.title.runes.take(39)).trimRight()}…';
  String? say(List<ListItem> l, String Function(ListItem) one, String Function(int) many) => l.isEmpty
      ? null
      : l.length == 1
          ? one(l.single)
          : many(l.length);
  final by = {for (final i in c.added) i.by};
  final who = by.length == 1 && by.single.isNotEmpty && by.single != me ? ' · ${by.single}' : '';
  final parts = [
    if (c.finished) 'הקנייה הסתיימה בטלפון אחר',
    say(c.added, (i) => 'נוסף לרשימה: ${name(i)}$who', (n) => '$n פריטים נוספו לרשימה$who'),
    say(c.updated, (i) => 'עודכן ברשימה: ${name(i)}${_amount(i)}', (n) => '$n פריטים עודכנו ברשימה'),
    say(c.missing, (i) => '$notOnShelfText: ${name(i)}', (n) => '$n פריטים לא היו על המדף'),
    say(c.returned, (i) => 'חזר לרשימה: ${name(i)}', (n) => '$n פריטים חזרו לרשימה'),
    // after "סיימתי" these are part of the same trip
    if (!c.finished) ...[
      say(c.removed, (i) => 'הוסר בטלפון אחר: ${name(i)}', (n) => '$n פריטים הוסרו בטלפון אחר'),
      say(c.ticked, (i) => 'סומן בטלפון אחר: ${name(i)}', (n) => '$n פריטים סומנו בטלפון אחר'),
    ],
  ].nonNulls.toList();
  if (parts.isEmpty) return null;
  if (parts.length <= 2) return parts.join('\n');
  final n = c.toNotice.length + (c.finished ? 0 : c.removed.length + c.ticked.length);
  return c.finished ? '${parts.first}\n$n שינויים נוספים ברשימה' : '$n שינויים ברשימה מטלפון אחר';
}

/// " ×3" (kept left to right inside Hebrew), ", 1.5 ק״ג", or nothing for a single unit.
String _amount(ListItem i) => i.kg != null ? ', ${kgText(i.kg!)}' : i.qty > 1 ? ' \u2066×${i.qty}\u2069' : '';
