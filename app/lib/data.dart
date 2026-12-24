import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'catalog.dart';
import 'history.dart';
import 'models.dart';
import 'tidy.dart';

const baseUrl = 'https://bogoch.github.io/rami-sales';

/// Result of a load: data plus whether it came from the offline cache.
class Loaded<T> {
  final T data;
  final bool fromCache;
  final String? error;
  Loaded(this.data, {this.fromCache = false, this.error});
}

class Api {
  Future<File?> _cacheFile(String path) async {
    if (kIsWeb) return null; // the browser has its own HTTP cache
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}/cache/${path.replaceAll('/', '_')}');
    } catch (_) {
      return null;
    }
  }

  /// Fetch a file from the network, falling back to the last saved copy.
  /// [parse] runs off the UI thread, and only a file it can read replaces the saved copy.
  Future<Loaded<T>> _get<T>(String path, T Function(String) parse) async {
    final cache = await _cacheFile(path);
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/$path?t=${DateTime.now().millisecondsSinceEpoch ~/ 600000}'))
          .timeout(const Duration(seconds: 25));
      if (res.statusCode != 200) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      final body = utf8.decode(res.bodyBytes);
      final data = await compute(parse, body);
      if (cache != null) {
        // write aside and rename, so a kill mid-write (or the background task writing at the same time)
        // never leaves a half file that breaks the offline fallback
        try {
          await cache.parent.create(recursive: true);
          final tmp = File('${cache.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
          await tmp.writeAsString(body, flush: true);
          await tmp.rename(cache.path);
        } catch (_) {}
      }
      return Loaded(data);
    } catch (e) {
      final saved = await _saved(path, parse);
      if (saved != null) return Loaded(saved, fromCache: true, error: e.toString());
      rethrow;
    }
  }

  /// The copy saved on the phone, without the network; null when there is none or it can't be read.
  Future<T?> _saved<T>(String path, T Function(String) parse) async {
    try {
      final cache = await _cacheFile(path);
      if (cache == null || !await cache.exists()) return null;
      return await compute(parse, await cache.readAsString());
    } catch (_) {
      return null;
    }
  }

  Future<Loaded<DealsFile>> deals(String storeId) => _get('deals/$storeId.json', _parseDeals);

  /// For showing something at once while [deals] is on its way.
  Future<DealsFile?> savedDeals(String storeId) => _saved('deals/$storeId.json', _parseDeals);

  Future<List<Store>> stores() async => (await _get('stores.json', _parseStores)).data;

  Future<List<ProductCategory>> categories() async => (await _get('categories.json', _parseCategories)).data;

  Future<List<ProductCategory>?> savedCategories() => _saved('categories.json', _parseCategories);
}

/// The [saved] copy, or null once [current] is here first (or failed): then there is nothing to wait for.
Future<T?> savedUnless<T>(Future<Object?> current, Future<T?> saved) =>
    Future.any<T?>([saved, current.then<T?>((_) => null, onError: (_) => null)]);

Map<String, dynamic> _json(String body) => jsonDecode(body) as Map<String, dynamic>;

DealsFile _parseDeals(String body) => DealsFile.fromJson(_json(body));

Catalog _parseCatalog(String body) => Catalog.fromJson(_json(body));

PriceHistory _parseHistory(String body) => PriceHistory.fromJson(_json(body));

List<Store> _parseStores(String body) =>
    [for (final e in _json(body)['stores'] as List) Store.fromJson(e as Map<String, dynamic>)];

List<ProductCategory> _parseCategories(String body) =>
    [for (final e in _json(body)['categories'] as List) ProductCategory.fromJson(e as Map<String, dynamic>)];

/// A big file kept in memory: when it was asked for, and what came.
class _Kept<T> {
  final at = DateTime.now();
  final Future<Loaded<T>> load;
  Loaded<T>? got; // null while on its way
  Future<T?>? saved; // the phone's copy, for screens that show it while waiting
  _Kept(this.load) {
    load.then((r) {
      got = r;
      saved = null;
    }).ignore();
  }

  bool get offline => got?.fromCache ?? false;

  /// An offline copy is kept only briefly, so prices update once the signal is back.
  bool get old => DateTime.now().difference(at) >= (offline ? _offlineTtl : _catalogTtl);
}

/// Parsed catalogs kept in memory for a while: the list, prices, scanner and comparison screens all
/// read the same multi-megabyte file, so it is downloaded and parsed once instead of on every visit.
final _catalogs = <String, _Kept<Catalog>>{};
const _catalogTtl = Duration(minutes: 30);
const _offlineTtl = Duration(minutes: 1);
const _catalogMax = 3; // parsed catalogs are big; keep the current store and a couple of others

/// 30-day price history per store, kept in memory like catalogs (one file per store, loaded on demand).
final _histories = <String, _Kept<PriceHistory>>{};

/// The network answered with [storeId]'s deals, built at [generated]: drops from memory offline copies and what
/// was loaded before that. Files still on their way stay (on a slow start all are downloaded together, once).
void dropOldPrices(String storeId, DateTime generated) {
  bool old(_Kept v) => v.got != null && (v.offline || v.at.isBefore(generated));
  _catalogs.removeWhere((id, v) {
    final built = id == storeId ? v.got?.data.generated : null;
    return built == null ? old(v) : v.offline || built != generated; // its own time doesn't depend on the phone's clock
  });
  _histories.removeWhere((_, v) => old(v));
}

@visibleForTesting
void forgetPrices() {
  _catalogs.clear();
  _histories.clear();
}

extension CatalogApi on Api {
  Future<Catalog> catalog(String storeId) => _keptCatalog(storeId).load.then((r) => r.data);

  /// The prices for a screen: the copy saved on the phone at once, then the current one if it is different.
  /// [have] is what the screen already shows. Fails only when there is nothing to show.
  Stream<Catalog> catalogs(String storeId, {Catalog? have}) async* {
    final kept = _keptCatalog(storeId);
    var shown = have;
    if (shown == null && kept.got == null) {
      shown = await savedUnless(kept.load, kept.saved ??= _saved('catalog/$storeId.json', _parseCatalog));
      if (shown != null) yield shown;
    }
    try {
      final c = (await kept.load).data;
      if (shown == null || c.generated == null || c.generated != shown.generated) yield c;
    } catch (_) {
      if (shown == null) rethrow;
    }
  }

  _Kept<Catalog> _keptCatalog(String storeId) {
    _catalogs.removeWhere((_, v) => v.old);
    // re-insert: the map's order doubles as least-recently-used
    final kept = _catalogs.remove(storeId) ?? _Kept(_get('catalog/$storeId.json', _parseCatalog));
    _catalogs[storeId] = kept;
    while (_catalogs.length > _catalogMax) {
      _catalogs.remove(_catalogs.keys.first);
    }
    kept.load.catchError((Object e) {
      if (identical(_catalogs[storeId], kept)) _catalogs.remove(storeId); // don't keep a failure
      throw e;
    }).ignore();
    return kept;
  }

  /// Uncached download for the background check, which must know whether the data is current.
  Future<({Catalog catalog, bool fromCache})> catalogFresh(String storeId) async {
    final r = await _get('catalog/$storeId.json', _parseCatalog);
    return (catalog: r.data, fromCache: r.fromCache);
  }
}

const _tidyFile = 'products.json';

/// Counts up when other names are in use, for the screens to redraw.
final tidyChanges = ValueNotifier(0);

void _useTidy(TidyProducts t) {
  tidyProducts = t;
  tidyChanges.value++;
}

/// Tidy names and substitutes. Without them the price file's own names are shown, so nothing here may fail or wait long.
extension TidyApi on Api {
  /// The copy saved on the phone.
  Future<void> savedTidy() async {
    final t = await _saved(_tidyFile, parseTidy);
    if (t != null) _useTidy(t);
  }

  /// The current file, asked for once a day: it changes rarely.
  Future<void> refreshTidy() async {
    try {
      final cache = await _cacheFile(_tidyFile);
      final had = cache != null && await cache.exists() ? await cache.lastModified() : null;
      if (had != null && tidyProducts.byCode.isNotEmpty && DateTime.now().difference(had) < const Duration(days: 1)) return;
      _useTidy((await _get(_tidyFile, parseTidy)).data);
    } catch (e) {
      debugPrint('no tidy names: $e');
    }
  }
}

extension HistoryApi on Api {
  Future<PriceHistory> history(String storeId) {
    _histories.removeWhere((_, v) => v.old);
    final kept = _histories[storeId] ??= _Kept(_get('history/$storeId.json', _parseHistory));
    while (_histories.length > 2) {
      _histories.remove(_histories.keys.first);
    }
    kept.load.catchError((Object e) {
      if (identical(_histories[storeId], kept)) _histories.remove(storeId);
      throw e;
    }).ignore();
    return kept.load.then((r) => r.data);
  }
}
