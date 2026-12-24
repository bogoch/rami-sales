import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'budget.dart';
import 'list_changes.dart';
import 'not_on_shelf.dart';
import 'safe_load.dart';
import 'tidy.dart';

/// Firebase project used for the shared household list. Empty = local-only list.
const String kFirebaseProject = String.fromEnvironment('FIREBASE_PROJECT');

/// What a list row may hold. The shared document can carry anything (a newer app version, a bad write), and one
/// odd value must not break saving or the screen on every phone.
const _maxQty = 999, _maxKg = 999.0;
final _maxTime = DateTime.utc(2100).millisecondsSinceEpoch;

int _cleanQty(num v) => v.clamp(1, _maxQty).toInt();
double? _cleanKg(double? v) => v == null || !(v > 0) || v.isInfinite ? null : min(v, _maxKg);

/// An impossible time becomes 0 ("long ago") and not the current time: every reading must give the same value,
/// or the row would look changed on this phone.
int? _cleanTime(num? v) => v == null ? null : (v >= 0 && v <= _maxTime ? v.toInt() : 0);

final _direction = RegExp(r'[\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]');

/// Without invisible direction marks (they can flip the text around them), and at most [max] characters.
String _cleanText(String v, int max) {
  final t = v.replaceAll(_direction, '');
  return t.length <= max ? t : String.fromCharCodes(t.runes.take(max)); // runes: never half an emoji
}

String _cleanName(String v) => _cleanText(v, 200);

/// JSON text that never fails on a number JSON can't hold (1e999 is read as infinity).
String _json(Object? v) =>
    jsonEncode(v, toEncodable: (o) => o is double ? (o < 0 ? -double.maxFinite : double.maxFinite) : (o as dynamic).toJson());

class ListItem {
  final String id;
  String name;
  String? code; // barcode when added from the catalog / a deal
  int qty;
  bool done;
  String by;
  int ts;
  String note; // "3% בלבד", "תנובה": what the person shopping should know
  double? kg; // products sold by weight: estimated weight, instead of [qty]

  /// The name to show; [name] is what is saved and compared.
  String get title => shownName(code, name);

  /// What the price is multiplied by: kilos for weighed products, otherwise the count.
  double get amount => kg ?? qty.toDouble();

  ListItem(
      {required this.id,
      required this.name,
      this.code,
      this.qty = 1,
      this.done = false,
      this.by = '',
      int? ts,
      this.note = '',
      this.kg,
      int? added,
      Map<String, dynamic>? extra})
      : extra = extra ?? {},
        ts = ts ?? DateTime.now().millisecondsSinceEpoch,
        added = added ?? ts ?? DateTime.now().millisecondsSinceEpoch;

  /// When it was first put on the list ([ts] moves on every change); for "cheaper since you added it".
  int added;

  /// Fields this version doesn't know (a newer app wrote them), kept and written back as they were.
  final Map<String, dynamic> extra;
  static const _known = {'id', 'name', 'code', 'qty', 'done', 'by', 'ts', 'note', 'kg', 'added'};

  /// Cleaned like [ListItem.fromJson], so what is written reads back as the same row.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': _cleanName(name),
        'code': code,
        'qty': _cleanQty(qty),
        'done': done,
        'by': _cleanText(by, 40),
        'ts': _cleanTime(ts),
        if (_cleanText(note, 300) case final n when n.isNotEmpty) 'note': n,
        if (_cleanKg(kg) case final k?) 'kg': k,
        'added': _cleanTime(added),
        ...extra,
      };

  factory ListItem.fromJson(Map<String, dynamic> j) => ListItem(
        id: j['id'] as String,
        name: _cleanName(j['name'] as String),
        code: j['code'] as String?,
        qty: _cleanQty((j['qty'] as num?) ?? 1),
        done: j['done'] == true,
        by: _cleanText((j['by'] ?? '') as String, 40),
        ts: _cleanTime(j['ts'] as num?),
        note: _cleanText((j['note'] ?? '') as String, 300),
        kg: _cleanKg((j['kg'] as num?)?.toDouble()),
        added: _cleanTime(j['added'] as num?),
        extra: {
          for (final e in j.entries)
            if (!_known.contains(e.key)) e.key: e.value
        },
      );
}

/// "250 גר׳", "1.5 ק״ג": a weight for list rows and messages.
String kgText(double kg) {
  if (kg < 1) return '${(kg * 1000).round()} גר׳';
  final t = kg.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '$t ק״ג';
}

/// One line of a message for [ShoppingList.addLines]; [kg] only for products sold by weight.
typedef NewLine = ({String name, String? code, int qty, double? kg, String note});

/// What [ShoppingList.addLines] did for one line: a new row, or an open one that grew by [amount].
typedef LineAdded = ({String id, bool fresh, double amount, String noteWas, String note});

/// An open row that [ShoppingList.addItem] found already on the list: its amount before, and now.
typedef Grown = ({String id, String name, String? code, int qtyWas, double? kgWas, int qty, double? kg});

typedef ListOp = void Function(List<ListItem> items);

const _ridAlphabet = 'abcdefghjkmnpqrstuvwxyz23456789';
const _householdCodeLength = 12;

String _rid(int n) {
  final r = Random.secure();
  return List.generate(n, (_) => _ridAlphabet[r.nextInt(_ridAlphabet.length)]).join();
}

final _householdCode = RegExp('^[$_ridAlphabet]{$_householdCodeLength}\$');

/// True for a code [ShoppingList.createHousehold] could have made. Anything else must never reach the
/// Firestore URL (a code like "x/../other" would address another document).
bool isHouseholdCode(String code) => _householdCode.hasMatch(code);

/// The household code as typed or pasted ("ABCD efgh 2345" → "abcdefgh2345"), or null if it can't be one.
String? normalizeHouseholdCode(String input) {
  final code = input.replaceAll(RegExp(r'\s'), '').toLowerCase();
  return isHouseholdCode(code) ? code : null;
}

/// Merges what changed on this phone ([local] compared with [base], the last copy both sides had) into [remote].
/// Applying the same merge twice gives the same list, so a write whose answer was lost can safely be sent again.
/// - A row changed here keeps this phone's value for the fields changed here, and the remote one for the rest.
///   A quantity raised on both sides is the larger of the two.
/// - A row removed on either side is gone.
/// - More was asked for on one side, and the other bought the row or removed it before seeing that: what is
///   missing becomes an open row of its own ([_stillNeeded]), whichever side it was.
/// - A row added here is added, unless someone else added the same product meanwhile: then it stays one row,
///   with the larger of the two quantities.
///
/// [onTop]: [remote] is known to be what became of [base], with nothing of [local]'s changes in it yet, so more
/// of a product that already has an open row there is added to it (otherwise it may be this very change).
///
/// [moved], when given, is filled with the rows of [local] whose request went to a row with another id.
List<ListItem> mergeLists(List<ListItem> base, List<ListItem> local, List<ListItem> remote,
    {bool onTop = false, List<_Moved>? moved}) {
  final was = {for (final i in base) i.id: i};
  final mine = {for (final i in local) i.id: i};
  final there = {for (final i in remote) i.id};
  final out = <ListItem>[];
  final theirs = <ListItem>[]; // rows someone else added since [base]
  final needed = <ListItem>[]; // asked for here, on rows bought or removed there
  final boughtThere = <ListItem, (ListItem asked, ListItem got)>{}; // of [needed]: what each one came from
  final askedIn = <ListItem, String>{}; // of [needed]: the id of the row here that asked for it
  void addTheirs(ListItem more) {
    if (there.contains(more.id)) return;
    out.add(more);
    theirs.add(more);
  }

  for (final r in remote) {
    final b = was[r.id], l = mine.remove(r.id);
    if (b == null) {
      if (l == null) {
        final row = ListItem.fromJson(r.toJson());
        out.add(row);
        theirs.add(row);
        continue;
      }
      // on both sides but not in [base]: an earlier write from this phone whose answer was lost. The later one
      // counts, without losing more that was asked for on the other.
      final (last, other) = l.ts >= r.ts ? (l, r) : (r, l);
      final row = ListItem.fromJson(last.toJson());
      _fillExtra(row, other);
      out.add(row);
      if (!last.done && !other.done) {
        row.qty = max(l.qty, r.qty);
        if (l.kg != null && r.kg != null) row.kg = max(l.kg!, r.kg!);
      } else if (last.done) {
        final more = _stillNeeded(other, last, last);
        if (more != null) other == l ? needed.add(more) : addTheirs(more);
        if (more != null) askedIn[more] = l.id;
      }
    } else if (l == null) {
      // removed here
      final more = b.done ? null : _stillNeeded(r, b, null);
      if (more != null) addTheirs(more);
    } else {
      final had = b.toJson(), now = l.toJson(), row = r.toJson();
      final mineMore = r.done && !b.done ? _stillNeeded(l, b, r) : null;
      final theirMore = l.done && !b.done ? _stillNeeded(r, b, l) : null;
      if (mineMore != null) {
        needed.add(mineMore);
        askedIn[mineMore] = l.id;
        boughtThere[mineMore] = (l, r);
      }
      for (final k in {...had.keys, ...now.keys}) {
        if (k == 'qty' || k == 'kg') {
          // the row in the cart says what was bought
          if (mineMore != null) continue;
          if (theirMore != null) {
            row[k] = now[k];
            continue;
          }
        }
        if (k == 'note') {
          row[k] = mergeNotes(b.note, l.note, r.note);
          continue;
        }
        // the partner chose a product: its name goes with its code
        if (k == 'name' && l.code == b.code && r.code != b.code) continue;
        if (_json(now[k]) == _json(had[k])) continue; // as text: an unknown field may hold a list or a map
        if (now.containsKey(k)) {
          final (a, m, t) = (had[k], now[k], row[k]);
          // both asked for more: the larger, whoever syncs last
          final both = (k == 'qty' || k == 'kg') && a is num && m is num && t is num && m > a && t > a;
          row[k] = both ? max(m, t) : m;
        } else {
          row.remove(k);
        }
      }
      final merged = ListItem.fromJson(row);
      if (merged.done) merged.note = clearNotOnShelf(merged.note); // bought on one phone: it was there after all
      out.add(merged);
      if (theirMore != null) addTheirs(theirMore);
    }
  }
  final added = <ListItem>[];
  for (final l in local) {
    if (!mine.containsKey(l.id)) continue;
    final b = was[l.id];
    if (b == null) {
      added.add(l);
    } else if (!b.done) {
      if (_stillNeeded(l, b, null) case final more?) {
        needed.add(more); // removed there
        askedIn[more] = l.id;
      }
    }
  }
  final before = <String, ListItem>{}; // their rows that something of ours joined, as they were
  for (final l in [...needed, ...added]) {
    final raised = needed.contains(l);
    void movedTo(String id) => moved?.add(
        (from: askedIn[l] ?? l.id, to: id, asked: ListItem.fromJson(l.toJson()), theirs: before[id])); // [l] may change
    if (raised && there.contains(l.id)) {
      movedTo(l.id);
      continue; // already sent, and theirs to change since
    }
    final same = l.done || l.kg != null
        ? null
        : theirs
            .where((t) => !t.done && t.kg == null && Staple.keyOf(t.name, t.code) == Staple.keyOf(l.name, l.code))
            .firstOrNull;
    if (same == null) {
      out.add(ListItem.fromJson(l.toJson()));
      if (raised) movedTo(l.id);
    } else {
      before.putIfAbsent(same.id, () => ListItem.fromJson(same.toJson()));
      movedTo(same.id);
      same.qty = raised && onTop ? same.qty + l.qty : max(same.qty, l.qty);
      if (!onTop) {
        if (boughtThere[l] case (final asked, final got)
            when asked.kg == null && got.kg == null && same.id.startsWith('${got.id}-')) {
          // both are what was missing of one row, and [same] may be the part this phone already knew about:
          // what is open is all that was asked for, less all that was bought of it
          final bought = out.where((o) => o.done && o.id.startsWith('${got.id}-')).fold(got.qty, (n, o) => n + o.qty);
          same.qty = max(same.qty, _cleanQty(asked.qty) - bought);
        }
      }
      same.note = joinNotes(same.note, l.note);
      _fillExtra(same, l);
    }
  }
  return out;
}

/// The request of the row [from] here went to the row [to]: [asked] is what it added there, [theirs] the partner's
/// row as it was before that (null when there was none).
typedef _Moved = ({String from, String to, ListItem asked, ListItem? theirs});

/// [sent] was written as [merged], and [now] is the list after what was changed here meanwhile. A row that [moved]
/// has another id there, so its change would look like one to a row that is gone. Returns [sent] and [now] with such
/// a row under its new id, for [mergeLists] to put on top of [merged]:
/// - Ticked: what the partner asked for beyond it stays open.
/// - A quantity: the larger of the two still counts. Removed: what the partner asked for stays.
/// - A note: the partner's own text stays, as whenever two rows join.
({List<ListItem> sent, List<ListItem> now}) _followMoved(
    List<ListItem> sent, List<ListItem> now, List<ListItem> merged, List<_Moved> moved) {
  final was = {for (final i in sent) i.id: i}, mine = {for (final i in now) i.id: i};
  final there = {for (final i in merged) i.id: i};
  for (final m in moved) {
    final s = was[m.from], l = mine[m.from], row = there[m.to];
    if (s == null || row == null || (l != null && _json(l) == _json(s))) continue;
    if (moved.where((o) => o.to == m.to).length > 1) continue; // two rows here became one: not clear whose it is
    // what was left open of this same request: all of it is ours, and the row says how much
    final part = m.to.startsWith('${m.from}-');
    final theirs = part ? null : m.theirs, asked = part ? row.qty : m.asked.qty;
    // the row that was bought there keeps its id; only the missing part moved
    if (l != null) there.containsKey(m.from) ? mine[m.from] = s : mine.remove(m.from);
    if (l == null) {
      was[m.to] = row;
      if (theirs != null) {
        mine[m.to] = ListItem.fromJson(row.toJson())
          ..qty = theirs.qty
          ..note = theirs.note;
      }
      continue;
    }
    final had = ListItem.fromJson({...s.toJson(), 'id': m.to}), next = ListItem.fromJson({...l.toJson(), 'id': m.to});
    final qty = asked + l.qty - s.qty;
    var left = max(theirs?.qty ?? 0, qty);
    final (askedKg, sKg, lKg) = (part ? row.kg : m.asked.kg, s.kg, l.kg);
    if (askedKg != null && sKg != null && lKg != null) {
      final kg = ((askedKg + lKg - sKg) * 1000).round() / 1000;
      had.kg = row.kg;
      next.kg = kg;
      if (kg <= 0) left = 0;
    }
    if (left <= 0) {
      was[m.to] = row; // less than what was bought or removed there: nothing is missing any more
      continue;
    }
    // in the cart the row says what was bought, and what they asked for is compared with it
    had.qty = l.done ? asked : row.qty;
    next.qty = l.done ? max(1, qty) : left;
    had.note = row.note;
    final note = mergeNotes(s.note, l.note, row.note), own = clearNotOnShelf(row.note);
    next.note = own == clearNotOnShelf(s.note) ? note : joinNotes(own, note);
    was[m.to] = had;
    mine[m.to] = next;
  }
  return (sent: [...was.values], now: [...mine.values]);
}

/// What is still missing of [up], a row that was [had] when both sides last agreed and has more on it since,
/// after the other side bought it as [got] or removed it (null). Null when nothing is.
/// The id comes from the request itself, so every phone and every repeat makes the same row.
ListItem? _stillNeeded(ListItem up, ListItem had, ListItem? got) {
  if (up.done) return null;
  up = ListItem.fromJson(up.toJson()); // as every phone reads it
  int grams(double? kg) => ((kg ?? 0) * 1000).round();
  final g = up.kg == null || had.kg == null ? 0 : grams(up.kg) - max(grams(had.kg), grams(got?.kg));
  final qty = up.qty - max(had.qty, got?.qty ?? 0);
  if (g <= 0 && qty <= 0) return null;
  return ListItem.fromJson({
    ...up.toJson(),
    'id': '${up.id}-${up.ts.toRadixString(36)}-${g > 0 ? grams(up.kg) : up.qty}',
    'qty': g > 0 ? 1 : qty,
    'kg': g > 0 ? g / 1000 : null,
    'added': up.ts,
  });
}

/// Two copies became one [row]: unknown fields only the [other] one has are kept too.
void _fillExtra(ListItem row, ListItem other) {
  for (final e in other.extra.entries) {
    row.extra.putIfAbsent(e.key, () => e.value);
  }
}

/// The household document as read: the rows this version understands, and the rest as they came, to be written
/// back with every write (a newer app version may have made them).
typedef _Remote = ({List<ListItem> items, List<Object?> unreadable, String? updateTime});

/// Ids of rows that are in the document but can't be read here: never add them a second time.
Set<Object?> _unreadableIds(_Remote? r) => r == null || r.unreadable.isEmpty
    ? const {}
    : ({for (final u in r.unreadable) if (u is Map) u['id']}..removeAll(r.items.map((i) => i.id)));

/// The household document was received but isn't a list. It must not count as an empty one: that would clear
/// the list on every phone.
class _UnreadableList implements Exception {
  const _UnreadableList();
  @override
  String toString() => 'הרשימה המשותפת לא נפתחת, כדאי לבדוק אם יש עדכון לאפליקציה';
}

/// Shopping list: local-first, optionally synced to a household document in Firestore.
/// The last copy both sides agreed on is kept next to the list; whatever differs from it was changed on this
/// phone and is merged into the latest remote copy ([mergeLists]). So two people editing at once never overwrite
/// each other, and changes made without reception wait on the phone, even if the app is closed meanwhile.
class ShoppingList extends ChangeNotifier {
  static final ShoppingList instance = ShoppingList();

  List<ListItem> items = [];
  String? household; // shared code, null = not shared
  String me = '';
  bool syncing = false;
  String? syncError;
  DateTime? lastSync;
  SharedPreferences? _p;
  String? _remoteUpdateTime;
  Timer? _poll;

  /// The household list as last synced (copies, never shown or edited). Differs from [items] = not sent yet.
  List<ListItem> _base = [];
  static const _baseKey = 'listBase';
  Future<void>? _running; // the sync in progress, if any
  int _epoch = 0; // moves when the list is loaded or changes household: a sync from before must not touch it

  /// A write that got no answer: what this phone had ([sent]) and what was written ([merged]). It may have landed.
  ({List<ListItem> sent, List<ListItem> merged, List<_Moved> moved})? _unanswered;

  /// What each sync brought from the other phones, one event per sync. Never this phone's own changes, and not
  /// the first one that succeeds after the app opens (that is just the list loading, even if reception came late).
  Stream<ListChanges> get fromOthers => _fromOthers.stream;
  final _fromOthers = StreamController<ListChanges>.broadcast(sync: true);
  bool _opened = false; // the household's list arrived at least once since loading

  /// [syncError] won't pass by waiting (a list this version can't open): it says itself what to do.
  bool syncBlocked = false;

  int _failures = 0; // polls in a row that got no answer

  /// The household can't be reached, by more than one poll in a row: a single slow or dropped one is normal in a
  /// shop and says nothing.
  bool get outOfReach => household != null && syncError != null && _failures >= 2;

  void _newEpoch() {
    _epoch++;
    _opened = false;
    _failures = 0;
    _unanswered = null;
    _remoteUpdateTime = null;
  }

  /// "Regular products": pinned by the user, added back in one tap. Kept on this phone only.
  List<Staple> staples = [];

  /// How often each product was checked off (key: barcode, or the name for free text), to suggest staples.
  Map<String, Staple> bought = {};

  /// Products counted in [bought] during the current trip (key → its count before the tick, and when),
  /// so a mis-tap that is unticked is taken back and ticking again doesn't count twice. An entry ends when
  /// nothing with that key is left checked off (the cart is cleared after "סיימתי"), or after
  /// [_tripLength] (a row left checked off from last week).
  Map<String, _TripEntry> _tripCounted = {};

  /// Entries whose product stopped being checked off (cleared, deleted), kept in memory so an undo that
  /// brings the row back can still take its count back.
  final Map<String, _TripEntry> _ended = {};
  static const _tripLength = Duration(hours: 12); // as [_countBought]'s "same trip" window

  /// Group the open items by store department instead of the order they were added.
  bool byDepartment = false;

  @visibleForTesting
  static bool? debugCanShare;
  bool get canShare => debugCanShare ?? kFirebaseProject.isNotEmpty;
  int get openCount => items.where((i) => !i.done).length;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    String? str(String key) => loadOr(key, null, () => _p!.getString(key));
    final rawItems = str('shoppingList');
    items = decodeListOr('shoppingList', rawItems, ListItem.fromJson);
    final whole = rawItems != null &&
        loadOr('shoppingList', false, () => (jsonDecode(rawItems) as List).length == items.length);
    final h = str('household');
    household = h != null && isHouseholdCode(h) ? h : null;
    // Missing or corrupt: taken as "nothing changed here". Guessing the opposite would send this phone's old
    // rows to everyone, bringing back what the family already bought.
    _base = loadOr(_baseKey, null, () {
          final raw = str(_baseKey);
          return raw == null
              ? null
              : [for (final e in jsonDecode(raw) as List) ListItem.fromJson(e as Map<String, dynamic>)];
        }) ??
        _copy(items);
    if (!whole) {
      // Rows that couldn't be read weren't deleted by anyone: forget them, so the household's copy comes back
      // instead of being removed for everyone.
      final read = {for (final i in items) i.id};
      _base.removeWhere((b) => !read.contains(b.id));
    }
    _newEpoch();
    me = str('memberName') ?? '';
    staples = decodeListOr('staples', str('staples'), Staple.fromJson);
    final b = str('boughtCounts');
    bought = b == null
        ? {}
        : loadOr('boughtCounts', <String, Staple>{}, () {
            final out = <String, Staple>{};
            for (final e in (jsonDecode(b) as Map<String, dynamic>).entries) {
              try {
                // by today's key: an older version kept direction marks in the name, which made two of one product
                final s = Staple.fromJson(e.value as Map<String, dynamic>);
                if (s.count >= (out[s.key]?.count ?? 0)) out[s.key] = s;
              } catch (_) {
                // one broken count shouldn't drop the rest
              }
            }
            return out;
          });
    final t = str(_tripKey);
    _tripCounted = t == null
        ? {}
        : loadOr(_tripKey, <String, _TripEntry>{}, () => {
              for (final e in (jsonDecode(t) as Map<String, dynamic>).entries)
                if (e.value is Map) e.key: _TripEntry.fromJson(e.value as Map<String, dynamic>),
            });
    _syncTrip();
    byDepartment = loadOr('listByDepartment', null, () => _p!.getBool('listByDepartment')) ?? false;
    // kept too: the next change here saves a readable list, and after a restart nothing would show rows were lost
    if (!whole && household != null) await _p!.setString(_baseKey, _encode(_base));
    if (household != null) unawaited(pull());
  }

  Future<void> _saveLocal() async {
    _syncTrip();
    await _p?.setString('shoppingList', _encode(items));
  }

  static String _encode(List<ListItem> list) => _json(list);
  static List<ListItem> _copy(List<ListItem> list) => [for (final i in list) ListItem.fromJson(i.toJson())];

  /// True while this phone has changes the household hasn't received.
  bool get _unsent => _encode(items) != _encode(_base);

  Future<void> _saveSynced() async {
    // the list first: if the app dies in between, the merge just runs again
    await _saveLocal();
    await _p?.setString(_baseKey, _encode(_base));
  }

  // ------------------------------------------------------------------ operations
  /// A change is done once it is saved on the phone; the household gets it behind that, however weak the
  /// reception is ([syncError] says when it couldn't). [pull] waits for the sync.
  Future<void> _apply(ListOp op) async {
    op(items);
    await _saveLocal();
    notifyListeners();
    if (household != null) unawaited(_sync());
  }

  /// Returns the row that was already open and grew instead (for [undoAdd]), null when it is a new one.
  Future<Grown?> addItem(String name, {String? code, int qty = 1}) async {
    Grown? grown;
    await _apply((list) => grown = _addTo(list, name, code: code, qty: qty));
    return grown;
  }

  /// Takes back an [addItem] that made an open row grow: only what it added goes, so a change the partner made
  /// meanwhile stays. Never below what was there before, and what was bought stays as it is.
  Future<void> undoAdd(Grown g) => _apply((list) {
        final was = g.kgWas ?? g.qtyWas, added = (g.kg ?? g.qty) - was;
        void takeBack(ListItem x) {
          final now = x.kg ?? x.qty;
          if (now <= was) return; // lowered since: nothing of this is left in it
          final left = max(was, now - added);
          x.kg != null ? x.kg = left.toDouble() : x.qty = left.round();
        }

        final row = list.where((x) => x.id == g.id).firstOrNull;
        if (row != null && !row.done) {
          if (row.code != g.code) return; // swapped for another product since: this amount isn't about it
          return takeBack(row);
        }
        // The partner bought or removed the row: the sync kept what is still missing as an open row of its own, and
        // what was added here is a part of it.
        final rest = list.where((x) => !x.done && x.id.startsWith('${g.id}-')).firstOrNull;
        if (rest != null) {
          final kg = rest.kg == null ? null : rest.kg! - ((g.kg ?? 0) - (g.kgWas ?? 0));
          final qty = rest.qty - (g.qty - g.qtyWas);
          if (kg != null ? kg < 0.001 : qty <= 0) {
            list.remove(rest);
          } else if (kg != null) {
            rest.kg = kg;
          } else {
            rest.qty = qty;
          }
          return;
        }
        if (row != null) return;
        // both had added the same product: one row now, with the partner's id
        list.where((x) => !x.done && Staple.keyOf(x.name, x.code) == Staple.keyOf(g.name, g.code)).take(1).forEach(takeBack);
      });

  /// Adds several products in one change (one sync write, so a shared list never drops any of them).
  Future<void> addItems(List<({String name, String? code, int qty})> all) => _apply((list) {
        for (final a in all) {
          _addTo(list, a.name, code: a.code, qty: a.qty);
        }
      });

  /// Puts a past trip back on the list ("כמו בפעם הקודמת"). What is already on the list, open or in the cart,
  /// is left as it is (no doubled quantities); weighed products come back with their weight.
  /// Returns the ids of the rows added (for undo).
  Future<List<String>> addTripLines(List<TripLine> lines) async {
    final fresh = [for (final l in tripLinesToAdd(items, lines)) (id: _rid(10), line: l)];
    if (fresh.isEmpty) return const [];
    await _apply((list) {
      final want = tripLinesToAdd(list, [for (final f in fresh) f.line]).toSet();
      for (final f in fresh) {
        if (!want.contains(f.line)) continue;
        final l = f.line;
        list.add(ListItem(id: f.id, name: _cleanName(l.name), code: l.code, qty: l.kg == null ? l.qty : 1, kg: l.kg, by: me));
      }
    });
    return [for (final f in fresh) f.id];
  }

  /// Adds the lines of a pasted or shared message in one change. What is already open on the list grows by the new
  /// amount. Returns at once with what was done, for [undoLines]; saving and sending go on by themselves.
  List<LineAdded> addLines(List<NewLine> lines) {
    final out = <LineAdded>[];
    unawaited(_apply((list) {
      for (final l in lines) {
        final name = _cleanName(l.name);
        final x = list
            .where((i) => !i.done && (l.code != null ? i.code == l.code : i.code == null && i.name == name))
            .firstOrNull;
        if (x == null) {
          final row = ListItem(id: _rid(10), name: name, code: l.code, qty: l.qty, kg: l.kg, note: l.note, by: me);
          list.add(row);
          out.add((id: row.id, fresh: true, amount: 0, noteWas: '', note: row.note));
          continue;
        }
        final noteWas = x.note;
        if (l.kg != null || x.kg != null) {
          x.kg = min(x.amount + (l.kg ?? l.qty), _maxKg);
        } else {
          x.qty = min(x.qty + l.qty, _maxQty);
        }
        if (l.note.isNotEmpty && !x.note.contains(l.note)) {
          final own = clearNotOnShelf(x.note); // the "not on the shelf" mark stays last
          x.note = joinNotes(own.isEmpty ? l.note : '$own, ${l.note}', x.note);
        }
        x.ts = DateTime.now().millisecondsSinceEpoch;
        out.add((id: x.id, fresh: false, amount: l.kg ?? l.qty.toDouble(), noteWas: noteWas, note: x.note));
      }
    }));
    return out;
  }

  /// Takes back [addLines]: new rows go, rows that grew get their amount back. Changes made since are kept, and so
  /// is a row ticked since: it says what was bought.
  Future<void> undoLines(List<LineAdded> added) => _apply((list) {
        for (final a in added) {
          if (a.fresh) {
            list.removeWhere((x) => x.id == a.id && !x.done);
            continue;
          }
          for (final x in list.where((x) => x.id == a.id && !x.done)) {
            if (x.kg case final kg?) {
              if (kg > a.amount) x.kg = kg - a.amount;
            } else {
              x.qty = max(1, x.qty - a.amount.round());
            }
            if (x.note == a.note) x.note = a.noteWas;
          }
        }
      });

  /// Removes several rows in one change (undo of [addTripLines]).
  Future<void> removeAll(List<String> ids) {
    final set = ids.toSet();
    return _apply((list) => list.removeWhere((x) => set.contains(x.id)));
  }

  Grown? _addTo(List<ListItem> list, String name, {String? code, int qty = 1}) {
    name = _cleanName(name); // as it will be saved, so adding it again finds the row
    final existing = list.where((i) => !i.done && ((code != null && i.code == code) || (code == null && i.name == name)));
    if (existing.isNotEmpty) {
      final x = existing.first;
      final (qtyWas, kgWas) = (x.qty, x.kg);
      if (kgWas != null) {
        x.kg = min(kgWas + qty, _maxKg); // the weight is what counts: one more is one more kilo
      } else {
        x.qty = min(x.qty + qty, _maxQty);
      }
      x.ts = DateTime.now().millisecondsSinceEpoch;
      return (id: x.id, name: x.name, code: x.code, qtyWas: qtyWas, kgWas: kgWas, qty: x.qty, kg: x.kg);
    }
    list.add(ListItem(id: _rid(10), name: name, code: code, qty: qty, by: me));
    return null;
  }

  Future<void> setQty(String id, int qty) => _apply((list) {
        final i = list.where((x) => x.id == id);
        if (i.isEmpty) return;
        if (qty <= 0) {
          list.removeWhere((x) => x.id == id);
        } else {
          i.first.qty = qty;
        }
      });

  /// Puts a row in the cart ([done]) or back on the list. Says what the user wants, not "flip it": a tick from
  /// the partner may have arrived since the row was drawn, and then there is nothing to change.
  Future<void> setDone(String id, bool done) async {
    final rows = items.where((x) => x.id == id && x.done != done).toList();
    if (rows.isEmpty) return;
    for (final x in rows) {
      final k = Staple.keyOf(x.name, x.code);
      final e = _tripCounted[k];
      final now = DateTime.now().millisecondsSinceEpoch;
      final fresh = e != null && now - e.t < _tripLength.inMilliseconds;
      if (done) {
        if (!fresh) {
          // first tick this trip (an older entry is last trip's: this is a new purchase)
          _tripCounted[k] = _TripEntry(bought[k], now);
          _countBought(x);
          _saveTrip();
        }
      } else if (e != null && !items.any((o) => o.id != id && o.done && Staple.keyOf(o.name, o.code) == k)) {
        _tripCounted.remove(k);
        if (fresh) _uncountBought(k, e.before); // last trip's purchase stays counted
        _saveTrip();
      }
    }
    await _apply((list) {
      for (final x in list.where((x) => x.id == id)) {
        x.done = done;
        if (done) x.note = clearNotOnShelf(x.note); // found after all
        x.ts = DateTime.now().millisecondsSinceEpoch;
      }
    });
  }

  /// Flips a row. Screens use [setDone], which is safe when the partner ticks at the same time.
  @visibleForTesting
  Future<void> toggleDone(String id) => setDone(id, !items.any((x) => x.id == id && x.done));

  /// Weight for a product sold by weight (kg, > 0).
  Future<void> setKg(String id, double kg) => _apply((list) {
        for (final x in list.where((x) => x.id == id)) {
          x.kg = kg;
        }
      });

  /// Fixes the text of a free-text row, and of its pin; everything else about the row stays. A product keeps its
  /// own name.
  Future<void> rename(String id, String name) async {
    final text = _cleanName(name.trim());
    bool changes(ListItem x) => x.id == id && x.code == null && x.name != text;
    if (text.isEmpty || !items.any(changes)) return;
    final pin = staples.indexWhere((s) => s.key == Staple.keyOf(items.firstWhere(changes).name, null));
    if (pin >= 0) {
      isStaple(text, null) ? staples.removeAt(pin) : staples[pin] = Staple(text, null);
      await _saveStaples();
    }
    await _apply((list) {
      for (final x in list.where(changes)) {
        x.name = text;
      }
    });
  }

  Future<void> setNote(String id, String note) => _apply((list) {
        for (final x in list.where((x) => x.id == id)) {
          x.note = note.trim();
        }
      });

  /// "לא היה על המדף": marks an open row as missing from the shop today, or takes the mark back ([missing] false).
  Future<void> setNotOnShelf(String id, bool missing) async {
    final now = DateTime.now();
    String note(ListItem x) => missing ? markNotOnShelf(x.note, now) : clearNotOnShelf(x.note);
    bool changes(ListItem x) => x.id == id && !x.done && note(x) != x.note;
    if (!items.any(changes)) return; // marked already, here or by the partner
    await _apply((list) {
      for (final x in list.where(changes)) {
        x.note = note(x);
      }
    });
  }

  Future<void> remove(String id) => _apply((list) => list.removeWhere((x) => x.id == id));

  Future<void> restore(ListItem item) => _apply((list) {
        if (!list.any((x) => x.id == item.id)) list.add(item);
      });

  /// Clears these rows from the cart. A row that is no longer checked off stays, and so does anything checked
  /// off meanwhile that isn't in [ids]. Returns what was removed here (for undo).
  Future<List<ListItem>> removeDone(Iterable<String> ids) async {
    final set = ids.toSet();
    final removed = <ListItem>[];
    await _apply((list) => list.removeWhere((x) {
          if (!x.done || !set.contains(x.id)) return false;
          removed.add(x);
          return true;
        }));
    return removed;
  }

  /// Clears the whole cart. Screens use [removeDone], which leaves what the partner ticked meanwhile.
  @visibleForTesting
  Future<void> clearDone() => removeDone([for (final i in items) i.id]);

  // ------------------------------------------------------------------ regular products
  bool isStaple(String name, String? code) => staples.any((s) => s.key == Staple.keyOf(name, code));

  Future<void> toggleStaple(String name, String? code) async {
    final k = Staple.keyOf(name, code);
    if (staples.any((s) => s.key == k)) {
      staples.removeWhere((s) => s.key == k);
    } else {
      staples.add(Staple(name, code));
    }
    await _saveStaples();
    notifyListeners();
  }

  Future<void> _saveStaples() async =>
      _p?.setString('staples', jsonEncode(staples.map((e) => e.toJson()).toList()));

  /// True when the product is already on the list and not yet in the cart.
  bool isOpen(String name, String? code) {
    name = _cleanName(name);
    return items.any((i) => !i.done && (code != null ? i.code == code : i.code == null && i.name == name));
  }

  /// Often-bought products that are not pinned yet (checked off at least [min] times), most frequent first.
  List<Staple> frequent({int min = 3, int limit = 8}) {
    final pinned = staples.map((s) => s.key).toSet();
    final out = bought.values.where((b) => b.count >= min && !pinned.contains(b.key)).toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return out.take(limit).toList();
  }

  /// Barcodes of products this family has bought, for the search to put first.
  Set<String> get boughtCodes => {for (final b in bought.values) if (b.code case final c?) c};

  /// Products that are probably running out: bought regularly, and the usual gap since the last time has passed.
  List<Staple> due({DateTime? now, int limit = 5}) {
    now ??= DateTime.now();
    final out = [
      for (final b in bought.values)
        if ((b.dueRatio(now) ?? 0) >= 0.9 && !isOpen(b.name, b.code)) b,
    ]..sort((a, b) => b.dueRatio(now!)!.compareTo(a.dueRatio(now)!));
    return out.take(limit).toList();
  }

  void _countBought(ListItem i) {
    final k = Staple.keyOf(i.name, i.code);
    final prev = bought[k];
    final now = DateTime.now().millisecondsSinceEpoch;
    var last = prev?.last, gap = prev?.gap;
    final days = last == null ? null : (now - last) / Duration.millisecondsPerDay;
    if (days == null || days >= 0.5) {
      // same trip (checked twice within hours) doesn't count as a new gap
      if (days != null) gap = gap == null ? days : gap * 0.6 + days * 0.4;
      last = now;
    }
    bought[k] = Staple(i.name, i.code, (prev?.count ?? 0) + 1, last, gap);
    _p?.setString('boughtCounts', jsonEncode(bought.map((k, v) => MapEntry(k, v.toJson()))));
  }

  /// Takes back the count added by a tick on this phone: back to [before], if nothing changed the count
  /// since. Anything else (a row checked off on another phone, or before this was kept) is left as is:
  /// losing a real purchase is worse than counting one twice.
  void _uncountBought(String k, Staple? before) {
    if ((bought[k]?.count ?? 0) != (before?.count ?? 0) + 1) return;
    if (before == null) {
      bought.remove(k);
    } else {
      bought[k] = before;
    }
    _p?.setString('boughtCounts', jsonEncode(bought.map((k, v) => MapEntry(k, v.toJson()))));
  }

  static const _tripKey = 'boughtThisTrip';

  /// Keeps [_tripCounted] in step with what is checked off: a key with nothing checked off any more has
  /// finished its trip (the next tick counts again). One checked off without a tick here is taken as
  /// already counted: its own entry if an undo brought it back, otherwise (another phone in the household,
  /// a list from before this was kept) one that never takes a count back.
  void _syncTrip() {
    final done = <String, int>{}; // key → newest change among its checked-off rows
    for (final i in items) {
      if (!i.done) continue;
      final k = Staple.keyOf(i.name, i.code);
      done[k] = max(done[k] ?? 0, i.ts);
    }
    var changed = false;
    for (final k in _tripCounted.keys.where((k) => !done.containsKey(k)).toList()) {
      _ended[k] = _tripCounted.remove(k)!;
      changed = true;
    }
    for (final e in done.entries) {
      if (!_tripCounted.containsKey(e.key)) {
        _tripCounted[e.key] = _ended.remove(e.key) ?? _TripEntry(bought[e.key], e.value);
        changed = true;
      }
    }
    if (changed) _saveTrip();
  }

  void _saveTrip() => _p?.setString(_tripKey, jsonEncode(_tripCounted.map((k, v) => MapEntry(k, v.toJson()))));

  Future<void> setByDepartment(bool v) async {
    byDepartment = v;
    await _p?.setBool('listByDepartment', v);
    notifyListeners();
  }

  /// Replaces an item with another product (a cheaper alternative, or a deal for free text), keeping its quantity.
  /// When that product is already open on the list, the quantities are merged into one row.
  /// A weight carries over only to a product that is also sold by weight ([weighted]).
  Future<void> replaceItem(String id, String name, String code, {required bool weighted}) =>
      _apply((list) => _replaceIn(list, id, name, code, weighted));

  /// Several products replaced in one change (the draggable total). A row whose product changed since [from] was
  /// read (the partner replaced it) or that is already in the cart stays as it is. [qty]: the new count, when the
  /// same quantity comes in other packs.
  Future<void> replaceItems(List<({String id, String from, String name, String code, bool weighted, int? qty})> all) =>
      _apply((list) {
        for (final r in all) {
          if (list.any((x) => x.id == r.id && !x.done && x.code == r.from)) {
            _replaceIn(list, r.id, r.name, r.code, r.weighted, r.qty);
          }
        }
      });

  static void _replaceIn(List<ListItem> list, String id, String name, String code, bool weighted, [int? qty]) {
    final x = list.where((x) => x.id == id).firstOrNull;
    if (x == null) return;
    if (qty != null) x.qty = qty;
    if (!weighted && x.kg != null) {
      x.kg = null;
      x.qty = 1; // the weight stood instead of a count: one pack
    }
    final same = list.where((o) => o.id != id && !o.done && o.code == code).firstOrNull;
    if (same != null && !x.done) {
      if (weighted && (x.kg != null || same.kg != null)) same.kg = same.amount + x.amount;
      if (!weighted) same.kg = null; // left there by an older version: the row counts packs
      same.qty += x.qty;
      same.note = joinNotes(same.note, clearNotOnShelf(x.note));
      same.ts = DateTime.now().millisecondsSinceEpoch;
      list.removeWhere((o) => o.id == id);
      return;
    }
    x.name = name;
    x.code = code;
    x.note = clearNotOnShelf(x.note); // that was the other product
    x.ts = DateTime.now().millisecondsSinceEpoch;
    x.added = x.ts; // another product: its own "since added" starts now
  }

  /// Undo of [replaceItem]: the product [before] it is back, unless the row was bought, removed or replaced again
  /// since. [after] is the row as it was right after the swap: an amount or a note changed since then (the partner
  /// may have) stays.
  Future<void> undoReplace(ListItem before, ListItem after) => undoReplaces([(before: before, after: after)]);

  /// Undo of [replaceItems], in one change.
  Future<void> undoReplaces(List<({ListItem before, ListItem after})> all) => _apply((list) {
        for (final r in all) {
          _undoReplaceIn(list, r.before, r.after);
        }
      });

  static void _undoReplaceIn(List<ListItem> list, ListItem before, ListItem after) {
    final x = list.where((x) => x.id == before.id && !x.done && x.code == after.code).firstOrNull;
    if (x == null) return;
    x.name = before.name;
    x.code = before.code;
    x.added = before.added;
    if (x.qty == after.qty && x.kg == after.kg) {
      x.qty = before.qty; // together: a weight put back would hide a new count
      x.kg = before.kg;
    }
    if (x.note == after.note) x.note = before.note;
    x.ts = DateTime.now().millisecondsSinceEpoch;
  }

  // ------------------------------------------------------------------ household
  String _docUrl(String code) {
    if (!isHouseholdCode(code)) throw 'קוד הבית לא תקין';
    return 'https://firestore.googleapis.com/v1/projects/$kFirebaseProject/databases/(default)/documents/households/$code';
  }

  Future<_Remote?> _fetch(String code) async {
    final res = await http.get(Uri.parse(_docUrl(code))).timeout(const Duration(seconds: 15));
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final List rows;
    try {
      rows = jsonDecode((j['fields'] as Map)['data']['stringValue'] as String) as List;
    } catch (_) {
      throw const _UnreadableList();
    }
    final items = <ListItem>[], unreadable = <Object?>[];
    for (final e in rows) {
      try {
        items.add(ListItem.fromJson(e as Map<String, dynamic>));
      } catch (err) {
        debugPrint('shared list: a row this version cannot read: $err');
        unreadable.add(e);
      }
    }
    return (items: items, unreadable: unreadable, updateTime: j['updateTime'] as String?);
  }

  /// Replaces what was read as [was] (null = no document yet) with [list].
  /// Returns the new update time, or null when the document changed since.
  Future<String?> _write(String code, List<ListItem> list, _Remote? was) async {
    final updateTime = was?.updateTime;
    final pre = updateTime == null ? 'currentDocument.exists=false' : 'currentDocument.updateTime=$updateTime';
    final body = jsonEncode({
      'fields': {
        'data': {'stringValue': _json([...list, ...?was?.unreadable])},
        'v': {'integerValue': '${DateTime.now().millisecondsSinceEpoch}'},
      }
    });
    final res = await http
        .patch(Uri.parse('${_docUrl(code)}?$pre'), headers: {'Content-Type': 'application/json'}, body: body)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 200) {
      return (jsonDecode(res.body) as Map<String, dynamic>)['updateTime'] as String? ?? '';
    }
    if (res.statusCode == 400 || res.statusCode == 409 || res.statusCode == 412) return null; // precondition
    throw 'HTTP ${res.statusCode}';
  }

  /// Brings this phone and the household to the same list. One at a time: a change made while a sync runs
  /// is picked up by that sync.
  Future<void> _sync({bool poll = false}) => _running ??= _syncLoop(poll);

  Future<void> _syncLoop(bool poll) async {
    var conflicts = 0;
    var started = _epoch, quiet = !_opened;
    var news = ListChanges.none;
    // most polls bring nothing: the screens are told only when something they show is different
    final shown = (syncError, outOfReach);
    var changed = false;
    void take(List<ListItem> next, {List<ListItem>? was}) {
      changed = changed || _encode(next) != _encode(items);
      news = joinChanges(news, listChanges(was ?? items, next));
      items = next;
    }

    // [sent] is in the household as [merged]: what changed here since stays on top of it
    void landed(List<ListItem> sent, List<ListItem> merged, List<_Moved> moved) {
      final f = _followMoved(sent, items, merged, moved);
      take(mergeLists(f.sent, f.now, merged, onTop: true), was: f.now);
      _base = merged;
    }

    try {
      while (household != null) {
        final code = household!, epoch = _epoch;
        if (epoch != started) {
          // another household (or a reload) since this sync began: nothing to tell about it yet
          started = epoch;
          quiet = true;
          news = ListChanges.none;
        }
        final remote = await _fetch(code);
        if (epoch != _epoch) continue;
        final lost = _unanswered;
        _unanswered = null;
        if (lost != null && remote != null && _encode(remote.items) == _encode(lost.merged)) {
          // it did land. Without this, an undo made since then would look like "nothing changed here".
          landed(lost.sent, lost.merged, lost.moved);
        }
        if (_unsent) {
          if (!syncing) {
            syncing = true;
            notifyListeners();
          }
          // no document: nothing to merge with, send the list as it is
          final moved = <_Moved>[];
          final merged = remote == null ? _copy(items) : mergeLists(_base, items, remote.items, moved: moved);
          final hidden = _unreadableIds(remote);
          merged.removeWhere((i) => hidden.contains(i.id));
          final sent = _copy(items);
          _unanswered = (sent: sent, merged: merged, moved: moved);
          final updateTime = await _write(code, merged, remote);
          if (epoch != _epoch) continue;
          _unanswered = null;
          if (updateTime == null) {
            // someone else wrote in between: merge again with what they wrote
            if (++conflicts < 5) continue;
            _failed(_unavailable, poll);
            return;
          }
          landed(sent, merged, moved);
          _remoteUpdateTime = updateTime;
          await _saveSynced();
        } else if (remote != null && remote.updateTime != _remoteUpdateTime) {
          take(remote.items);
          _base = _copy(remote.items);
          _remoteUpdateTime = remote.updateTime;
          _ended.clear(); // a remote list is not an undo: never reuse an ended trip entry for it
          await _saveSynced();
        }
        if (epoch != _epoch) continue;
        syncError = null;
        _failures = 0;
        _opened = true;
        lastSync = DateTime.now();
        if (remote == null || !_unsent) return;
      }
    } on _UnreadableList catch (e) {
      _failed('$e', poll, blocked: true);
    } catch (e) {
      // an answer that isn't the list (quota, server trouble) is not the phone's reception
      _failed(e is String || e is FormatException || e is Error ? _unavailable : 'אין קליטה', poll);
    } finally {
      _running = null;
      final tell = changed || syncing || (syncError, outOfReach) != shown;
      syncing = false;
      if (tell) notifyListeners();
      if (!quiet && started == _epoch && !news.isEmpty) _fromOthers.add(news);
    }
  }

  static const _unavailable = 'הרשימה המשותפת לא זמינה כרגע';

  /// Several ticks in one dead spot are one failure; only the next poll can confirm it.
  void _failed(String why, bool poll, {bool blocked = false}) {
    syncError = why;
    syncBlocked = blocked;
    _failures = poll ? _failures + 1 : max(_failures, 1);
  }

  /// Sends what wasn't sent yet and fetches the household list (no-op when not shared).
  Future<void> pull() async {
    if (household != null) await _sync(poll: true);
  }

  /// Poll while the list screen is open, so changes by others appear within seconds.
  void startPolling() {
    _poll?.cancel();
    if (household == null) return;
    _poll = Timer.periodic(const Duration(seconds: 8), (_) => pull());
  }

  void stopPolling() => _poll?.cancel();

  Future<void> setMe(String name) async {
    me = name.trim();
    await _p?.setString('memberName', me);
    notifyListeners();
  }

  /// Creates a new household from the current list; returns its code.
  Future<String> createHousehold() async {
    var code = _rid(_householdCodeLength);
    while (!code.contains(RegExp('[0-9]'))) {
      code = _rid(_householdCodeLength); // with a digit it can't be mistaken for a word when pasted inside text
    }
    final sent = _copy(items);
    final updateTime = await _write(code, sent, null);
    if (updateTime == null) throw 'קוד תפוס, נסו שוב';
    household = code;
    _newEpoch();
    _base = sent;
    _remoteUpdateTime = updateTime;
    await _saveSynced();
    await _p?.setString('household', code);
    notifyListeners();
    startPolling();
    return code;
  }

  /// Joins an existing household. Local items are merged into it, or dropped when [keepMine] is false
  /// (only those here now: something added while this runs was never agreed on, so it stays).
  Future<void> joinHousehold(String code, {bool keepMine = true}) async {
    final valid = normalizeHouseholdCode(code);
    if (valid == null) throw 'הקוד לא נראה נכון: 12 אותיות ומספרים באנגלית';
    code = valid;
    final dropped = {if (!keepMine) for (final i in items) i.id};
    final remote = await _fetch(code);
    if (remote == null) throw 'לא מצאתי רשימה עם הקוד הזה';
    household = code;
    _newEpoch();
    // rows already there (joining again after leaving) are newer there
    final there = {for (final r in remote.items) r.id, ..._unreadableIds(remote)};
    final mine = [for (final i in items) if (!there.contains(i.id) && !dropped.contains(i.id)) i];
    items = mergeLists(const [], mine, remote.items);
    _base = _copy(remote.items);
    _ended.clear();
    _remoteUpdateTime = remote.updateTime;
    await _saveSynced();
    await _p?.setString('household', code);
    notifyListeners();
    if (_unsent) unawaited(_sync()); // joined already; sending this phone's rows can wait for reception
    startPolling();
  }

  Future<void> leaveHousehold() async {
    stopPolling();
    household = null;
    _newEpoch();
    _base = [];
    syncError = null;
    await _p?.remove('household');
    await _p?.remove(_baseKey);
    notifyListeners();
  }
}

/// The list as it is now, for a reminder built in the background: on a shared list, what the family has plus
/// what this phone hasn't sent yet. No answer, or one that can't be read: the list stored on the phone.
/// Only reads. The app may be open at the same time, so nothing is saved here or sent.
Future<List<ListItem>> latestList(SharedPreferences prefs) async {
  final raw = loadOr('shoppingList', null, () => prefs.getString('shoppingList'));
  final stored = decodeListOr('shoppingList', raw, ListItem.fromJson);
  final code = loadOr('household', null, () => prefs.getString('household'));
  if (code == null || !isHouseholdCode(code)) return stored;
  // as in [ShoppingList.load]: without a readable synced copy, nothing counts as changed here
  final base = loadOr(ShoppingList._baseKey, null, () {
        final b = prefs.getString(ShoppingList._baseKey);
        return b == null
            ? null
            : [for (final e in jsonDecode(b) as List) ListItem.fromJson(e as Map<String, dynamic>)];
      }) ??
      stored;
  // a stored row that can't be read wasn't removed by anyone
  final whole = raw != null && loadOr('shoppingList', false, () => (jsonDecode(raw) as List).length == stored.length);
  final read = {for (final i in stored) i.id};
  final had = whole ? base : [for (final b in base) if (read.contains(b.id)) b];
  try {
    final remote = await ShoppingList()._fetch(code).timeout(const Duration(seconds: 8));
    if (remote == null) return stored;
    final hidden = _unreadableIds(remote);
    return mergeLists(had, stored, remote.items)..removeWhere((i) => hidden.contains(i.id));
  } catch (_) {
    return stored;
  }
}

/// A product counted as bought this trip: its count before the tick ([before], null if never bought) and when.
class _TripEntry {
  final Staple? before;
  final int t;
  const _TripEntry(this.before, this.t);

  Map<String, dynamic> toJson() => {'b': before?.toJson(), 't': t};
  factory _TripEntry.fromJson(Map<String, dynamic> j) => _TripEntry(
      j['b'] == null ? null : Staple.fromJson(j['b'] as Map<String, dynamic>), (j['t'] as num).toInt());
}

/// A product the user buys regularly (or a count of how often it was bought).
class Staple {
  final String name;
  final String? code;
  final int count;
  final int? last; // when it was last checked off (ms since epoch)
  final double? gap; // usual days between purchases (moving average)
  const Staple(this.name, this.code, [this.count = 0, this.last, this.gap]);

  /// The name to show; [name] is what is saved and compared.
  String get title => shownName(code, name);

  /// How far past its usual purchase gap this product is (1 = exactly due), null when unknown.
  double? dueRatio(DateTime now) {
    if (last == null || gap == null || gap! < 2 || count < 3) return null;
    return now.difference(DateTime.fromMillisecondsSinceEpoch(last!)).inHours / 24 / gap!;
  }

  static String keyOf(String name, String? code) => code ?? 'name:${_cleanName(name)}';
  String get key => keyOf(name, code);

  Map<String, dynamic> toJson() =>
      {'name': name, 'code': code, if (count > 0) 'n': count, if (last != null) 'l': last, if (gap != null) 'g': gap};
  factory Staple.fromJson(Map<String, dynamic> j) => Staple(j['name'] as String, j['code'] as String?,
      (j['n'] as num?)?.toInt() ?? 0, (j['l'] as num?)?.toInt(), (j['g'] as num?)?.toDouble());
}

/// The lines of a past trip that are not already on [list] (same barcode, or same name for free text), each once.
/// A row ticked in the cart counts too: it means "we already have it".
List<TripLine> tripLinesToAdd(List<ListItem> list, List<TripLine> lines) {
  bool same(String? code, String name, String? c2, String n2) =>
      code != null ? code == c2 : c2 == null && _cleanName(name).trim() == _cleanName(n2).trim();
  final out = <TripLine>[];
  for (final l in lines) {
    if (list.any((i) => same(l.code, l.name, i.code, i.name))) continue;
    if (out.any((o) => same(l.code, l.name, o.code, o.name))) continue;
    out.add(l);
  }
  return out;
}
