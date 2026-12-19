import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'catalog.dart';
import 'history.dart';
import 'models.dart';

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

  /// Fetch JSON from the network, falling back to the last cached copy.
  Future<Loaded<Map<String, dynamic>>> _getJson(String path) async {
    final cache = await _cacheFile(path);
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/$path?t=${DateTime.now().millisecondsSinceEpoch ~/ 600000}'))
          .timeout(const Duration(seconds: 25));
      if (res.statusCode != 200) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      final body = utf8.decode(res.bodyBytes);
      final json = jsonDecode(body) as Map<String, dynamic>;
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
      return Loaded(json);
    } catch (e) {
      if (cache != null && await cache.exists()) {
        try {
          final json = jsonDecode(await cache.readAsString()) as Map<String, dynamic>;
          return Loaded(json, fromCache: true, error: e.toString());
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<Loaded<DealsFile>> deals(String storeId) async {
    final r = await _getJson('deals/$storeId.json');
    return Loaded(await compute(_parseDeals, r.data), fromCache: r.fromCache, error: r.error);
  }

  Future<List<Store>> stores() async {
    final r = await _getJson('stores.json');
    return (r.data['stores'] as List)
        .map((e) => Store.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<ProductCategory>> categories() async {
    final r = await _getJson('categories.json');
    return (r.data['categories'] as List)
        .map((e) => ProductCategory.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}

DealsFile _parseDeals(Map<String, dynamic> j) => DealsFile.fromJson(j);

Catalog _parseCatalog(Map<String, dynamic> j) => Catalog.fromJson(j);

/// Parsed catalogs kept in memory for a while: the list, prices, scanner and comparison screens all
/// read the same multi-megabyte file, so it is downloaded and parsed once instead of on every visit.
final _catalogs = <String, ({DateTime at, Future<Catalog> catalog})>{};
const _catalogTtl = Duration(minutes: 30);
/// Stores whose cached catalog came from the offline copy: kept only briefly, so prices update once the signal is back.
final _offlineCatalogs = <String>{};
const _offlineTtl = Duration(minutes: 1);
const _catalogMax = 3; // parsed catalogs are big; keep the current store and a couple of others

/// Drops cached catalogs, e.g. when a newer deals file shows the pipeline published new data.
void invalidateCatalogs() {
  _catalogs.clear();
  _histories.clear();
}

extension CatalogApi on Api {
  Future<Catalog> catalog(String storeId) {
    final now = DateTime.now();
    _catalogs.removeWhere((id, v) =>
        now.difference(v.at) >= (_offlineCatalogs.contains(id) ? _offlineTtl : _catalogTtl));
    final hit = _catalogs.remove(storeId);
    if (hit != null) {
      _catalogs[storeId] = hit; // re-insert: the map's order doubles as least-recently-used
      return hit.catalog;
    }
    _offlineCatalogs.remove(storeId);
    final f = _fetchCatalog(storeId);
    _catalogs[storeId] = (at: now, catalog: f);
    while (_catalogs.length > _catalogMax) {
      _catalogs.remove(_catalogs.keys.first);
    }
    f.catchError((_) {
      if (identical(_catalogs[storeId]?.catalog, f)) _catalogs.remove(storeId); // don't keep a failure
      return Catalog(const []);
    });
    return f;
  }

  /// Uncached download for the background check, which must know whether the data is current.
  Future<({Catalog catalog, bool fromCache})> catalogFresh(String storeId) async {
    final r = await _getJson('catalog/$storeId.json');
    return (catalog: await compute(_parseCatalog, r.data), fromCache: r.fromCache);
  }

  Future<Catalog> _fetchCatalog(String storeId) async {
    final r = await _getJson('catalog/$storeId.json');
    if (r.fromCache) _offlineCatalogs.add(storeId);
    return compute(_parseCatalog, r.data);
  }
}

PriceHistory _parseHistory(Map<String, dynamic> j) => PriceHistory.fromJson(j);

/// 30-day price history per store, kept in memory like catalogs (one file per store, loaded on demand).
final _histories = <String, ({DateTime at, Future<PriceHistory> history})>{};

extension HistoryApi on Api {
  Future<PriceHistory> history(String storeId) {
    final now = DateTime.now();
    _histories.removeWhere((_, v) => now.difference(v.at) >= _catalogTtl);
    final hit = _histories[storeId];
    if (hit != null) return hit.history;
    final f = _getJson('history/$storeId.json').then((r) => compute(_parseHistory, r.data));
    _histories[storeId] = (at: now, history: f);
    while (_histories.length > 2) {
      _histories.remove(_histories.keys.first);
    }
    f.catchError((_) {
      if (identical(_histories[storeId]?.history, f)) _histories.remove(storeId);
      return PriceHistory(const [], null, const {});
    });
    return f;
  }
}
