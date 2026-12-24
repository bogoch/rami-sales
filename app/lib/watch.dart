import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'safe_load.dart';
import 'tidy.dart';

/// Something the user follows: a specific product (barcode), a category, or free text.
class WatchItem {
  final String type; // product | cat | text
  final String value;
  final String label;

  /// The label to show; for a product, its tidy name.
  String get title => type == 'product' ? shownName(value, label) : label;

  const WatchItem(this.type, this.value, this.label);

  Map<String, String> toJson() => {'type': type, 'value': value, 'label': label};
  factory WatchItem.fromJson(Map<String, dynamic> j) =>
      WatchItem(j['type'] as String, j['value'] as String, (j['label'] ?? j['value']) as String);

  String get key => '$type:$value';

  bool matches(Deal d) => switch (type) {
        'product' => d.items.any((i) => i.code == value),
        'cat' => d.cats.contains(value),
        _ => textWatchMatches(value, d.searchText),
      };
}

/// Free-text watch match: every word of [query] must appear in [text] as a whole word, so
/// "יין" (wine) doesn't fire for סנסודיין and "חלב" (milk) doesn't fire for חלבון or חלבה.
/// A word may carry the prefix ה or ו (החלב, ואורז) and a plural or construct ending:
/// יין→יינות, גבינה→גבינת/גבינות, ביצים→ביצי. [text] is expected lower-case (Deal.searchText).
bool textWatchMatches(String query, String text) =>
    _watchPatterns.putIfAbsent(query, () => _compileWatch(query)).every((re) => re.hasMatch(text));

final _watchPatterns = <String, List<RegExp>>{};

/// Brand names that glue the watched word inside them but really are that product.
const _compounds = {'קפה': 'נסקפה'};

const _finalToRegular = {'ך': 'כ', 'ם': 'מ', 'ן': 'נ', 'ף': 'פ', 'ץ': 'צ'};

final _letter = RegExp(r'\p{L}', unicode: true);
final _digit = RegExp(r'\d');

List<RegExp> _compileWatch(String query) =>
    query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).map(_wordPattern).toList();

RegExp _wordPattern(String w) {
  final hebrew = RegExp(r'^[\u05d0-\u05ea]{2,}$').hasMatch(w);
  String core;
  if (!hebrew) {
    core = RegExp.escape(w);
  } else if (w.endsWith('ה')) {
    final stem = RegExp.escape(w.substring(0, w.length - 1));
    // Too short to swap the ending: תה must not become תות.
    core = w.length < 3 ? RegExp.escape(w) : '(?:${RegExp.escape(w)}|$stem(?:ות|ת))';
  } else if (w.endsWith('ים')) {
    // Too short to drop the ם: מים must not become מי (מי פה).
    core = w.length < 4 ? RegExp.escape(w) : '${RegExp.escape(w.substring(0, w.length - 1))}(?:ם)?';
  } else {
    // Final letters take their regular form before an ending: יין→יינות.
    final last = w[w.length - 1];
    final stem = w.substring(0, w.length - 1) + (_finalToRegular[last] ?? last);
    core = '(?:${RegExp.escape(w)}|${RegExp.escape(stem)}(?:ים|ות))';
  }
  final alias = _compounds[w];
  if (alias != null) core = '(?:$core|$alias)';
  final prefix = hebrew ? '[הו]?' : '';
  // Word edges: a term that starts/ends with a letter can't touch another letter there, one
  // that starts/ends with a digit can't touch another digit ("3%" matches "מועשר3%", not "13%").
  final before = _edge(w[0], lookbehind: true);
  final after = _edge(w[w.length - 1], lookbehind: false);
  return RegExp('$before$prefix$core$after', unicode: true);
}

String _edge(String ch, {required bool lookbehind}) {
  final cls = _letter.hasMatch(ch)
      ? r'\p{L}'
      : _digit.hasMatch(ch)
          ? r'\d'
          : null;
  if (cls == null) return '';
  return lookbehind ? '(?<!$cls)' : '(?!$cls)';
}

enum NotifyMode { off, daily, instant }

const notifyModeLabels = {
  NotifyMode.off: 'כבוי',
  NotifyMode.daily: 'סיכום אחד בבוקר',
  NotifyMode.instant: 'מיד כשמופיע מבצע',
};

/// Persistent watchlist + notification preference. Used by the UI and the background task.
class Watchlist extends ChangeNotifier {
  static final Watchlist instance = Watchlist();

  List<WatchItem> items = [];
  NotifyMode mode = NotifyMode.daily;
  SharedPreferences? _p;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    await _p!.reload();
    items = decodeListOr('watchlist', loadOr('watchlist', null, () => _p!.getString('watchlist')), WatchItem.fromJson);
    mode = NotifyMode
        .values[(loadOr('notifyMode', null, () => _p!.getInt('notifyMode')) ?? NotifyMode.daily.index).clamp(0, 2)];
  }

  Future<void> _save() async {
    await _p?.setString('watchlist', jsonEncode(items.map((e) => e.toJson()).toList()));
    await _p?.setInt('notifyMode', mode.index);
    notifyListeners();
  }

  bool has(String type, String value) => items.any((w) => w.type == type && w.value == value);

  Future<void> toggle(WatchItem w) async {
    if (has(w.type, w.value)) {
      items.removeWhere((x) => x.key == w.key);
    } else {
      items.add(w);
    }
    await _save();
  }

  Future<void> add(WatchItem w) async {
    if (!has(w.type, w.value)) {
      items.add(w);
      await _save();
    }
  }

  Future<void> remove(WatchItem w) async {
    items.removeWhere((x) => x.key == w.key);
    await _save();
  }

  Future<void> setMode(NotifyMode m) async {
    mode = m;
    await _save();
  }

  bool watched(Deal d) => items.any((w) => w.matches(d));

  List<Deal> matches(Iterable<Deal> deals, {Set<String> hiddenTags = const {}}) => deals
      .where((d) =>
          !d.tags.any(hiddenTags.contains) &&
          !(hiddenTags.contains('inflated') && d.inflated) &&
          items.any((w) => w.matches(d)))
      .toList()
    ..sort((a, b) => b.pct.compareTo(a.pct));
}
