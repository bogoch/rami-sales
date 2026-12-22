import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart' show HttpExceptionWithStatus;
import 'package:shared_preferences/shared_preferences.dart';

import 'safe_load.dart';

/// Where a photo comes from, which also says how it is framed.
enum PhotoKind {
  /// Rami Levy Online, 320×320 with white around the product. Has a 1024px twin ("large").
  small,

  /// Rami Levy Online, cut to the product's edges, so it can have any shape.
  trim,

  /// Pricez, 1000×1000 on white.
  pricez,
}

typedef PhotoSource = ({PhotoKind kind, String url});

const _host = 'https://img.rami-levy.co.il/product';

/// Rami Levy Online's photo address (by barcode).
String productImageUrl(String code, {bool large = false}) => '$_host/$code/${large ? 'large' : 'small'}.jpg';

final _produce = RegExp(r'^7290000000(\d{3})$');

/// The addresses worth trying for a product, best first. All unofficial, so none of them is relied on.
/// Loose fruit and vegetables (7290000000NNN) are kept online under their short number, cut to the edge only.
List<PhotoSource> photoSources(String code) {
  final short = _produce.firstMatch(code)?.group(1);
  if (short == '091') return const []; // the delivery fee
  return [
    if (short == null) (kind: PhotoKind.small, url: productImageUrl(code)),
    (kind: PhotoKind.trim, url: '$_host/${short == null ? code : int.parse(short)}/trim.jpg'),
    (kind: PhotoKind.pricez, url: 'https://m.pricez.co.il/ProductPictures/$code.jpg'),
  ];
}

/// Whether [error] means "there is no such photo", rather than no reception or a server having a bad moment.
/// 403 is what a missing file gets from some hosts, but also a phone that was blocked: see [ProductPhotos._missing].
bool photoMissing(Object error) =>
    error is HttpExceptionWithStatus && const {403, 404, 410}.contains(error.statusCode);

/// Remembers which addresses have no photo, so a product without one is asked about once and not on every scroll,
/// nor on every cold start in the shop.
class ProductPhotos {
  static const prefKey = 'photoSources';
  static const _maxKept = 1500;
  static const _maxDays = 14; // photos get added, so a "none" is asked again after two weeks
  static const _maxRefused = 8;

  /// Code → how many of its addresses, from the first, are known to have nothing, and the day that was learned.
  static final _skip = <String, ({int count, int day})>{};

  /// Code → the address that answered in this session. Wins over [_skip]: the ones before it may only have been
  /// out of reach.
  static final _found = <String, int>{};
  static final _noLarge = <String>{};

  /// Host → the products it refused (403) since its last photo. Too many in a row is a block, not missing photos.
  static final _refused = <String, Set<String>>{};
  static bool _dirty = false;
  static AppLifecycleListener? _leaving;

  /// The loader of one address; tests put their own here.
  @visibleForTesting
  static ImageProvider Function(String url) open = CachedNetworkImageProvider.new;

  static int _today() => DateTime.now().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  static bool _stale(int day) => day > _today() || _today() - day >= _maxDays;

  static int _first(String code) {
    if (_found[code] case final i?) return i;
    final skip = _skip[code];
    if (skip == null) return 0;
    if (!_stale(skip.day)) return skip.count;
    _skip.remove(code); // the app can stay open for days
    return 0;
  }

  /// Every address was asked and none has a photo.
  static bool knownNone(String code) => _first(code) >= photoSources(code).length;

  /// The photo that is known to exist for [code], at the size [ProductImage] shows it, or null when there is none
  /// or nobody asked yet. Decoded already if a row with the same [size] has shown it.
  static ImageProvider? known(BuildContext context, String code, {required double size, double? height}) {
    final i = _found[code];
    return i == null ? null : _sized(photoSources(code)[i].url, _box(context, size, height));
  }

  /// Fetches and decodes a photo ahead of being shown at [size]. Completes when it is there or there is none.
  static Future<void> precache(BuildContext context, String code, {required double size, double? height}) {
    final done = Completer<void>();
    void end() => done.isCompleted ? null : done.complete();
    final load = PhotoLoad(code, box: _box(context, size, height), config: createLocalImageConfiguration(context),
        onPhoto: (_, __) => end(), onNone: end);
    return done.future.whenComplete(load.cancel);
  }

  static Size _box(BuildContext context, double width, double? height) =>
      Size(width, height ?? width) * MediaQuery.devicePixelRatioOf(context);

  /// Decoded no bigger than it is shown (some are 1000px), in its own proportions.
  static ImageProvider _sized(String url, Size box) => ResizeImage(open(url),
      width: box.width.ceil(), height: box.height.ceil(), policy: ResizeImagePolicy.fit);

  static void _answered(String code, int i, String url) {
    _found[code] = i;
    _refused.remove(Uri.parse(url).host);
  }

  /// A 404 is remembered for [_maxDays]. A 403 only until tomorrow, and not at all while the host refuses everything.
  static void _missing(String code, int i, String url, {required bool refused}) {
    if (_found[code] == i) _found.remove(code);
    if (refused) {
      final run = _refused.putIfAbsent(Uri.parse(url).host, () => {})..add(code);
      if (run.length >= _maxRefused) {
        for (final c in run) {
          if (_skip.remove(c) != null) _dirty = true;
        }
        return;
      }
    }
    // only in order: an earlier address that didn't answer is still worth asking
    if (i != (_skip[code]?.count ?? 0)) return;
    // the whole entry is as short-lived as its weakest answer
    final day = refused ? _today() - _maxDays + 1 : _today(), before = _skip.remove(code)?.day ?? day;
    _skip[code] = (count: i + 1, day: before < day ? before : day); // at the end: the oldest are dropped first
    if (_skip.length > _maxKept) _skip.remove(_skip.keys.first);
    _dirty = true;
  }

  /// Once, when the app leaves the screen: scrolling would write with every row.
  static Future<void> _save() async {
    if (!_dirty) return;
    _dirty = false;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(prefKey, [for (final e in _skip.entries) '${e.key}:${e.value.count}:${e.value.day}'].join(';'));
    } catch (e) {
      debugPrint('saving $prefKey failed: $e');
    }
  }

  /// Not waited for at startup: until it is in, rows just ask the first address again.
  static Future<void> load() async {
    _leaving ??= AppLifecycleListener(onHide: _save);
    try {
      final raw = (await SharedPreferences.getInstance()).getString(prefKey) ?? '';
      loadOr(prefKey, null, () {
        for (final e in raw.split(';')) {
          final f = e.split(':');
          final count = f.length == 3 ? int.tryParse(f[1]) : null, day = f.length == 3 ? int.tryParse(f[2]) : null;
          if (count == null || count < 1 || day == null || _stale(day)) continue;
          _skip.putIfAbsent(f[0], () => (count: count, day: day));
        }
      });
    } catch (e) {
      debugPrint('loading $prefKey failed: $e');
    }
  }

  @visibleForTesting
  static void reset() {
    _skip.clear();
    _found.clear();
    _noLarge.clear();
    _refused.clear();
    _dirty = false;
    _leaving?.dispose();
    _leaving = null;
    open = CachedNetworkImageProvider.new;
  }
}

/// Asks a product's addresses one after the other until one has a photo. With [large], the 1024px one then takes
/// over from the small one when it arrives. Answers during the constructor when the photo is already decoded.
class PhotoLoad {
  final String code;
  final Size box;
  final ImageConfiguration config;
  final bool large;
  final void Function(ImageProvider photo, PhotoKind kind) onPhoto;
  final VoidCallback? onNone;

  /// Where it is shown: while the list around it is flung past, nothing is asked. Owned and disposed by this.
  final DisposableBuildContext? scrolling;

  PhotoLoad(this.code,
      {this.scrolling, required this.box, required this.config, required this.onPhoto, this.onNone, this.large = false}) {
    _try(ProductPhotos._first(code));
  }

  /// Photos on their way or shown: held until [cancel], so the image cache can't drop one in use.
  final _held = <VoidCallback>[];
  bool _over = false;

  void cancel() {
    _over = true;
    scrolling?.dispose();
    for (final release in _held) {
      release();
    }
    _held.clear();
  }

  void _try(int i) {
    final sources = photoSources(code);
    if (i >= sources.length) return onNone?.call();
    final (:kind, :url) = sources[i];
    _fetch(url, onPhoto: (p) {
      ProductPhotos._answered(code, i, url);
      onPhoto(p, kind);
      if (large && kind == PhotoKind.small && !ProductPhotos._noLarge.contains(code)) _upgrade();
    }, onError: (e) {
      if (photoMissing(e)) {
        ProductPhotos._missing(code, i, url, refused: (e as HttpExceptionWithStatus).statusCode == 403);
      }
      _try(i + 1);
    });
  }

  void _upgrade() => _fetch(productImageUrl(code, large: true), onPhoto: (p) => onPhoto(p, PhotoKind.small),
      onError: (e) {
    if (photoMissing(e)) ProductPhotos._noLarge.add(code);
  });

  void _fetch(String url, {required ValueChanged<ImageProvider> onPhoto, required ValueChanged<Object> onError}) {
    if (_over) return;
    final provider = ProductPhotos._sized(url, box);
    final stream = (scrolling == null ? provider : ScrollAwareImageProvider(context: scrolling!, imageProvider: provider))
        .resolve(config);
    var shown = false;
    final listener = ImageStreamListener((info, _) {
      info.dispose();
      if (_over || shown) return;
      shown = true;
      onPhoto(provider);
    }, onError: (e, _) {
      // a photo kept on the phone is shown first and refreshed after: a refresh that fails takes nothing away
      if (!_over && !shown) onError(e);
    });
    _held.add(() => stream.removeListener(listener));
    stream.addListener(listener);
  }
}
