import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'aisle_order.dart';
import 'app_state.dart';
import 'best_seen.dart';
import 'budget.dart';
import 'notify_permission.dart';
import 'product_photos.dart';
import 'recipes.dart';
import 'settings.dart';
import 'shopping.dart';
import 'swap_locks.dart';
import 'watch.dart';

/// Backup of everything the app keeps on the phone (settings, my stores, watch list, shopping list,
/// budget, recipes) as one JSON text the user can paste anywhere and paste back after reinstalling.
///
/// It copies every stored preference except the ones below, so keys added later are backed up too.
const _skipKeys = {
  // The shared-list code works like a password and the backup is meant to be pasted in a chat.
  // Ignored on import too (older backups have it); joining again takes one paste of the code.
  'household',
  'listBase', // the household list as last synced: goes with the code above
  'notifiedDeals', // which deals were already notified: per install, re-notifying is better than missing
  'endingNotified',
  'lastDigest',
  'updateCheckedAt',
  'lastPriceCheck', // price-drop alert state
  'priceSeen',
  'lastWeeklySummary',
  'boughtThisTrip', // which products this trip already counted; rebuilt from the checked-off items
  // asking for notifications is per install: a new phone has to ask again
  notifyAskedKey,
  notifyOfferedKey,
  notifyListSinceKey,
  ProductPhotos.prefKey, // which photo addresses are empty: found again by itself
  'aisleTripAt', // when store mode last recorded a walk: only for joining a trip split across visits
};
const _maxValueChars = 200000; // large caches don't belong in a text backup

const _marker = 'rami-sales-backup';

enum _Kind { boolean, integer, decimal, text, textList }

/// The stored keys the app reads, with their type and, for JSON text, a check that the app can read it.
/// A backup whose value for one of these is the wrong type or doesn't parse is rejected as a whole,
/// so a cut or edited paste never half-replaces the user's data.
final Map<String, (_Kind, void Function(String)?)> _knownKeys = {
  'storeId': (_Kind.text, null),
  'storeName': (_Kind.text, null),
  'memberName': (_Kind.text, null),
  // Personal like memberName, but not a secret: it's said aloud at every till. Kept so a reinstall doesn't lose it.
  'clubNumber': (_Kind.text, _checkDigits),
  'myStoreIds': (_Kind.textList, null),
  'myStoreNames': (_Kind.textList, null),
  'hiddenTags': (_Kind.textList, null),
  'hiddenCats': (_Kind.textList, null),
  'hiddenDeals': (_Kind.textList, null),
  swapLocksKey: (_Kind.textList, null),
  'minPct': (_Kind.decimal, null),
  'minSave': (_Kind.decimal, null),
  'monthlyBudget': (_Kind.decimal, null),
  'sort': (_Kind.integer, null),
  'notifyMode': (_Kind.integer, null),
  'insuranceDefaultApplied': (_Kind.boolean, null),
  'newMemberDefaultApplied': (_Kind.boolean, null),
  'listByDepartment': (_Kind.boolean, null),
  'swipeTipShown': (_Kind.boolean, null),
  'weeklySummary': (_Kind.boolean, null),
  'watchlist': (_Kind.text, _jsonList(WatchItem.fromJson)),
  'shoppingList': (_Kind.text, _jsonList(ListItem.fromJson)),
  'staples': (_Kind.text, _jsonList(Staple.fromJson)),
  'recipes': (_Kind.text, _jsonList(Recipe.fromJson)),
  'trips': (_Kind.text, _jsonList(Trip.fromJson)),
  'boughtCounts': (_Kind.text, _checkBoughtCounts),
  aisleTripsKey: (_Kind.text, _checkAisleTrips),
  aisleItemTripsKey: (_Kind.text, _checkItemTrips),
  aisleByProductKey: (_Kind.boolean, null),
  bestSeenKey: (_Kind.text, checkBestSeen),
};

void Function(String) _jsonList(Object Function(Map<String, dynamic>) parse) => (raw) {
      for (final e in jsonDecode(raw) as List) {
        parse(e as Map<String, dynamic>);
      }
    };

void _checkDigits(String raw) {
  if (!RegExp(r'^[0-9]*$').hasMatch(raw)) throw const FormatException('digits only');
}

void _checkAisleTrips(String raw) {
  for (final t in jsonDecode(raw) as List) {
    for (final d in t as List) {
      d as String;
    }
  }
}

void _checkItemTrips(String raw) {
  for (final t in jsonDecode(raw) as List) {
    for (final s in t as List) {
      final pair = s as List;
      if (pair.length != 2) throw const FormatException('stop is [product, department]');
      pair[0] as String;
      pair[1] as String;
    }
  }
}

void _checkBoughtCounts(String raw) {
  for (final v in (jsonDecode(raw) as Map<String, dynamic>).values) {
    Staple.fromJson(v as Map<String, dynamic>);
  }
}

/// [v] as the type the app stores under a known key, or throws [FormatException].
/// Numbers are coerced both ways: on the web 35.0 is an int, so a web backup tags it 'i'.
Object _checkKnown(String key, Object v) {
  final (kind, check) = _knownKeys[key]!;
  final Object? out = switch (kind) {
    _Kind.boolean when v is bool => v,
    _Kind.integer when v is num && v == v.roundToDouble() => v.toInt(),
    _Kind.decimal when v is num => v.toDouble(),
    _Kind.text when v is String => v,
    _Kind.textList when v is List<String> => v,
    _ => null,
  };
  if (out == null) throw FormatException('bad value for $key');
  if (check != null) {
    try {
      check(out as String);
    } catch (_) {
      throw FormatException('bad value for $key');
    }
  }
  return out;
}

/// Encodes [values] (preference key → value) as backup text.
String encodeBackup(Map<String, Object> values, DateTime at) {
  final prefs = <String, Map<String, Object>>{};
  for (final e in values.entries) {
    if (_skipKeys.contains(e.key)) continue;
    final v = e.value;
    final String t;
    if (v is bool) {
      t = 'b';
    } else if (v is int) {
      t = 'i';
    } else if (v is double) {
      t = 'd';
    } else if (v is String) {
      if (v.length > _maxValueChars) continue;
      t = 's';
    } else if (v is List<String>) {
      t = 'l';
    } else {
      continue;
    }
    prefs[e.key] = {'t': t, 'v': v};
  }
  return jsonEncode({'app': _marker, 'v': 1, 'at': at.toIso8601String(), 'prefs': prefs});
}

/// Decodes backup text into preference key → value. Throws [FormatException] if it isn't a backup.
Map<String, Object> decodeBackup(String text) {
  final start = text.indexOf('{'), end = text.lastIndexOf('}');
  if (start < 0 || end < start) throw const FormatException('no backup found');
  final Object? j;
  try {
    j = jsonDecode(text.substring(start, end + 1)); // tolerate text around it (e.g. a WhatsApp header)
  } on FormatException {
    throw const FormatException('the text is cut or changed');
  }
  if (j is! Map || j['app'] != _marker || j['prefs'] is! Map) throw const FormatException('not a backup');
  final out = <String, Object>{};
  (j['prefs'] as Map).forEach((k, e) {
    if (k is! String || e is! Map || _skipKeys.contains(k)) return;
    final v = e['v'];
    final Object? value = switch (e['t']) {
      'b' when v is bool => v,
      'i' when v is num => v.toInt(),
      'd' when v is num => v.toDouble(),
      's' when v is String => v,
      'l' when v is List => v.map((x) => '$x').toList(),
      _ => null,
    };
    if (_knownKeys.containsKey(k)) {
      if (value == null) throw FormatException('bad value for $k');
      // 'i' already truncated a fraction; check the original number for whole-number keys
      out[k] = _checkKnown(k, e['t'] == 'i' && v is num ? v : value);
    } else if (value != null) {
      out[k] = value;
    }
  });
  if (out.isEmpty) throw const FormatException('empty backup');
  return out;
}

/// A short Hebrew summary of what a backup holds, shown before restoring.
String backupSummary(Map<String, Object> values) {
  final parts = <String>[];
  final stores = values['myStoreNames'];
  if (stores is List) parts.add('${stores.length} סניפים');
  int count(String key) {
    final raw = values[key];
    if (raw is! String) return 0;
    try {
      final l = jsonDecode(raw);
      return l is List ? l.length : 0;
    } catch (_) {
      return 0;
    }
  }

  final w = count('watchlist'), l = count('shoppingList');
  if (w > 0) parts.add('$w מעקבים');
  if (l > 0) parts.add('$l פריטים ברשימה');
  parts.add('הגדרות');
  return parts.join(' · ');
}

Future<String> exportBackup() async {
  final p = await SharedPreferences.getInstance();
  await p.reload();
  final values = <String, Object>{for (final k in p.getKeys()) if (p.get(k) != null) k: p.get(k)!};
  return encodeBackup(values, DateTime.now());
}

/// Writes [values] over the stored preferences and reloads the in-memory state.
Future<void> restoreBackup(Map<String, Object> values, Settings settings) async {
  final p = await SharedPreferences.getInstance();
  // A backup from before a one-time default (e.g. hidden newMember coupons) has no flag for it: clear this
  // phone's flag so Settings.load applies the default again on top of the restored hiddenTags.
  // A backup that has the flag keeps the user's choice, since its value is written below.
  for (final k in oneTimeDefaultFlags) {
    if (!values.containsKey(k)) await p.remove(k);
  }
  for (final e in values.entries) {
    final v = e.value;
    if (v is bool) {
      await p.setBool(e.key, v);
    } else if (v is int) {
      await p.setInt(e.key, v);
    } else if (v is double) {
      await p.setDouble(e.key, v);
    } else if (v is String) {
      await p.setString(e.key, v);
    } else if (v is List<String>) {
      await p.setStringList(e.key, v);
    }
  }
  // In a household the shared list wins over the backup's: the restored rows must not be taken for changes made
  // on this phone, or everyone's list would be rolled back to them.
  final list = p.getString('shoppingList');
  if (values.containsKey('shoppingList') && p.containsKey('household') && list != null) {
    await p.setString('listBase', list);
  }
  // Every model with stored state is re-read, or its next save would write the old state back over the restore.
  await loadAll(settings, notify: true);
}
