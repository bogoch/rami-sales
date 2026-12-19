import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'settings.dart';
import 'shopping.dart';
import 'watch.dart';

/// Backup of everything the app keeps on the phone (settings, my stores, watch list, shopping list,
/// household code) as one JSON text the user can paste anywhere and paste back after reinstalling.
///
/// It copies every stored preference except the ones below, so keys added later are backed up too.
const _skipKeys = {
  'notifiedDeals', // which deals were already notified: per install, re-notifying is better than missing
  'endingNotified',
  'lastDigest',
  'updateCheckedAt',
  'lastPriceCheck', // price-drop alert state
  'priceSeen',
  'lastWeeklySummary',
};
const _maxValueChars = 200000; // large caches don't belong in a text backup

const _marker = 'rami-sales-backup';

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
    if (value != null) out[k] = value;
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
  if (values['household'] is String) parts.add('רשימה משותפת');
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
  await settings.load();
  await Watchlist.instance.load();
  await ShoppingList.instance.load();
  // load() reads state without notifying; the screens listen to these objects.
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  settings.notifyListeners();
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  Watchlist.instance.notifyListeners();
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  ShoppingList.instance.notifyListeners();
}
