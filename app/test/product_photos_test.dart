import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart' show HttpExceptionWithStatus;
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/backup.dart';
import 'package:rami_sales/category_style.dart';
import 'package:rami_sales/product_image.dart';
import 'package:rami_sales/product_photos.dart';
import 'package:rami_sales/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _milk = '7290004131074';
const _tile = SizedBox(key: ValueKey('tile'));

/// Stands in for the network: answers with a photo, "no such file" or no connection, and writes down who asked.
class _Net {
  final asked = <String>[];
  late ui.Image pic;
  /// By the last part of the address (small.jpg, trim.jpg, ...); a missing name has no photo.
  Set<String> has = {};
  Set<String> down = {};
  bool offline = false;
  Completer<void>? gate;

  Future<ui.Image> get(String url) async {
    final name = url.contains('pricez') ? 'pricez' : url.split('/').last;
    asked.add(name);
    await gate?.future;
    if (offline) throw const SocketException('no connection');
    if (down.contains(name)) throw const HttpExceptionWithStatus(503, 'busy');
    if (!has.contains(name)) throw const HttpExceptionWithStatus(404, 'missing');
    return pic.clone();
  }
}

class _FakePhoto extends ImageProvider<_FakePhoto> {
  final _Net net;
  final String url;
  const _FakePhoto(this.net, this.url);

  @override
  Future<_FakePhoto> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_FakePhoto key, ImageDecoderCallback decode) {
    final c = OneFrameImageStreamCompleter(net.get(url).then((i) => ImageInfo(image: i)));
    c.addEphemeralErrorListener((_, __) => scheduleMicrotask(() => imageCache.evict(key)));
    return c;
  }

  @override
  bool operator ==(Object other) => other is _FakePhoto && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

void main() {
  late _Net net;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ProductPhotos.reset();
    net = _Net()..pic = await createTestImage(width: 4, height: 8);
    ProductPhotos.open = (url) => _FakePhoto(net, url);
  });
  tearDown(() {
    ProductPhotos.reset();
    imageCache
      ..clear()
      ..clearLiveImages();
  });

  Future<void> show(WidgetTester t, {String code = _milk, bool large = false, Key? key}) async {
    await t.pumpWidget(MaterialApp(
        home: Center(child: ProductImage(key: key, code: code, size: 40, large: large, fallback: _tile))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
  }

  /// Scrolled away and back.
  Future<void> again(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    imageCache
      ..clear()
      ..clearLiveImages();
    net.asked.clear();
    await show(t);
  }

  /// The app goes to the background, where it writes down what it learned, and comes back.
  Future<void> saved(WidgetTester t) async {
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
  }

  group('addresses', () {
    String short(PhotoSource s) => s.url.replaceFirst('https://', '');

    test('a barcode: small, cut, then the other site', () {
      expect(photoSources(_milk).map(short), [
        'img.rami-levy.co.il/product/$_milk/small.jpg',
        'img.rami-levy.co.il/product/$_milk/trim.jpg',
        'm.pricez.co.il/ProductPictures/$_milk.jpg',
      ]);
    });

    test('loose produce: under its short number, without leading zeros', () {
      expect(short(photoSources('7290000000408').first), 'img.rami-levy.co.il/product/408/trim.jpg');
      expect(short(photoSources('7290000000052').first), 'img.rami-levy.co.il/product/52/trim.jpg');
      expect(photoSources('7290000000408').any((s) => s.kind == PhotoKind.small), isFalse);
      expect(photoSources('7290000001408'), hasLength(3)); // an ordinary barcode
    });

    test('the delivery fee has no photo to look for', () => expect(photoSources('7290000000091'), isEmpty));
  });

  test('only "no such file" means there is no photo', () {
    for (final s in [403, 404, 410]) {
      expect(photoMissing(HttpExceptionWithStatus(s, '')), isTrue, reason: '$s');
    }
    for (final e in [
      const HttpExceptionWithStatus(400, ''),
      const HttpExceptionWithStatus(500, ''),
      const HttpExceptionWithStatus(429, ''),
      const SocketException('x'),
      TimeoutException('x'),
      Exception('not a picture'),
    ]) {
      expect(photoMissing(e), isFalse, reason: '$e');
    }
  });

  testWidgets('asks in order, stops at the first photo, and remembers it', (t) async {
    net.has = {'trim.jpg', 'pricez'};
    await show(t);
    expect(net.asked, ['small.jpg', 'trim.jpg']);
    expect(find.byType(Image), findsOneWidget);
    expect(find.byKey(const ValueKey('tile')), findsNothing);
    await again(t);
    expect(net.asked, ['trim.jpg']);
  });

  testWidgets('the tile stays put until there is a photo', (t) async {
    net
      ..has = {'pricez'}
      ..gate = Completer();
    await show(t);
    expect(find.byKey(const ValueKey('tile')), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    net.gate!.complete();
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('a photo already decoded is there from the first frame', (t) async {
    net.has = {'small.jpg'};
    await show(t);
    await t.pumpWidget(const MaterialApp(home: Center(child: ProductImage(key: ValueKey(2), code: _milk, size: 40, fallback: _tile))));
    expect(find.byType(Image), findsOneWidget);
    expect(find.byKey(const ValueKey('tile')), findsNothing);
    expect(net.asked, ['small.jpg']);
  });

  testWidgets('none: asked once, also after a restart, and again two weeks later', (t) async {
    await ProductPhotos.load();
    await show(t);
    expect(net.asked, ['small.jpg', 'trim.jpg', 'pricez']);
    expect(find.byKey(const ValueKey('tile')), findsOneWidget);
    expect(ProductPhotos.knownNone(_milk), isTrue);
    await again(t);
    expect(net.asked, isEmpty);
    await saved(t);

    final open = ProductPhotos.open;
    ProductPhotos.reset();
    ProductPhotos.open = open;
    await ProductPhotos.load();
    await again(t);
    expect(net.asked, isEmpty);

    final p = await SharedPreferences.getInstance();
    final f = p.getString(ProductPhotos.prefKey)!.split(':');
    await p.setString(ProductPhotos.prefKey, '${f[0]}:${f[1]}:${int.parse(f[2]) - 14}');
    ProductPhotos.reset();
    ProductPhotos.open = open;
    await ProductPhotos.load();
    await again(t);
    expect(net.asked, hasLength(3));
    await saved(t);
  });

  testWidgets('no reception is not "no photo"', (t) async {
    await ProductPhotos.load();
    net.offline = true;
    await show(t);
    expect(find.byKey(const ValueKey('tile')), findsOneWidget);
    await saved(t);
    expect((await SharedPreferences.getInstance()).getString(ProductPhotos.prefKey), isNull);
    net
      ..offline = false
      ..has = {'small.jpg'};
    await again(t);
    expect(net.asked, ['small.jpg']);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('a server having a bad moment is passed over now and asked again next time', (t) async {
    await ProductPhotos.load();
    net
      ..down = {'small.jpg'}
      ..has = {'pricez'};
    await show(t);
    expect(find.byType(Image), findsOneWidget);
    await saved(t);
    expect((await SharedPreferences.getInstance()).getString(ProductPhotos.prefKey), isNull);
  });

  testWidgets('large: the small one first, then the sharp one; only where there is a small one', (t) async {
    net.has = {'small.jpg', 'large.jpg'};
    await show(t, large: true);
    expect(net.asked, ['small.jpg', 'large.jpg']);
    net
      ..asked.clear()
      ..has = {'trim.jpg'};
    await show(t, large: true, code: '7290011765095');
    expect(net.asked, ['small.jpg', 'trim.jpg']);
  });

  testWidgets('another product in the same row never shows the last one\'s photo', (t) async {
    net.has = {'small.jpg'};
    await show(t);
    net.has = {};
    await t.pumpWidget(const MaterialApp(
        home: Center(child: ProductImage(code: '7290011765095', size: 40, fallback: _tile))));
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('fetched ahead: known, and decoded for the row', (t) async {
    net.has = {'trim.jpg'};
    late BuildContext context;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    })));
    expect(ProductPhotos.known(context, _milk, size: 40), isNull);
    await ProductPhotos.precache(context, _milk, size: 40);
    expect(ProductPhotos.known(context, _milk, size: 40), isNotNull);
    net.asked.clear();
    await t.pumpWidget(const MaterialApp(home: Center(child: ProductImage(code: _milk, size: 40, fallback: _tile))));
    expect(find.byType(Image), findsOneWidget);
    expect(net.asked, isEmpty);
  });

  group('on the plate', () {
    BoxDecoration plateOf(WidgetTester t, Finder inside) =>
        t.widgetList<DecoratedBox>(find.descendant(of: inside, matching: find.byType(DecoratedBox))).first.decoration
            as BoxDecoration;

    for (final b in Brightness.values) {
      testWidgets('photo and category icon share it, ${b.name}', (t) async {
        net.has = {'small.jpg'};
        const tile = CategoryTile(icon: 'tag', color: Color(0xFF2F6FDB), size: 48);
        await t.pumpWidget(MaterialApp(
            theme: ThemeData(brightness: b),
            home: const Column(children: [ProductImage(code: _milk, size: 48, fallback: tile), tile])));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        await t.pump(const Duration(milliseconds: 300));
        final photo = plateOf(t, find.byType(ProductImage)), icon = plateOf(t, find.byType(CategoryTile));
        expect(photo.color, icon.color);
        expect(photo.borderRadius, icon.borderRadius);
        // the photo's white becomes exactly the plate
        final image = t.widget<Image>(find.byType(Image));
        expect(image.color, photo.color);
        expect(image.colorBlendMode, BlendMode.multiply);
      });
    }

    test('the corners of a photo stay inside the round corners of its plate', () {
      for (final side in [40.0, 48.0, 80.0, 116.0, 320.0]) {
        expect(side * 0.075, greaterThanOrEqualTo(plateRadius(side).topLeft.x * (1 - 0.7071)), reason: '$side');
      }
    });
  });

  group('full size', () {
    Future<void> sheet(WidgetTester t, {bool still = false}) async {
      await t.pumpWidget(MaterialApp(
          builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: still), child: child!),
          home: const Center(child: ProductImage(code: _milk, size: 116, large: true, zoom: 'חלב 3%', fallback: _tile))));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
    }

    testWidgets('a tap opens the photo with its name, a tap closes it', (t) async {
      net.has = {'small.jpg', 'large.jpg'};
      await sheet(t);
      expect(find.bySemanticsLabel('הגדלת התמונה'), findsOneWidget);
      final thumb = t.getRect(find.byType(ProductImage));
      await t.tap(find.byType(ProductImage));
      await t.pump();
      expect(t.getRect(find.byType(ProductImage).last), rectMoreOrLessEquals(thumb, epsilon: 1)); // out of its place
      await t.pump(const Duration(milliseconds: 100));
      final midway = t.getRect(find.byType(ProductImage).last).width;
      await t.pumpAndSettle();
      expect(midway, inExclusiveRange(thumb.width, t.getSize(find.byType(ProductImage).last).width));
      expect(find.text('חלב 3%'), findsOneWidget);
      expect(t.getSize(find.byType(ProductImage).last).width, greaterThan(300));
      await t.tapAt(const Offset(5, 300));
      await t.pumpAndSettle();
      expect(find.text('חלב 3%'), findsNothing);
    });

    testWidgets('reduced motion: there at once', (t) async {
      net.has = {'small.jpg'};
      await sheet(t, still: true);
      await t.tap(find.byType(ProductImage));
      await t.pump();
      await t.pump();
      expect(t.getSize(find.byType(ProductImage).last).width, greaterThan(300));
      await t.tap(find.byTooltip('סגירה'));
      await t.pumpAndSettle();
      expect(find.text('חלב 3%'), findsNothing);
    });

    testWidgets('no photo: nothing to open', (t) async {
      await sheet(t);
      expect(find.bySemanticsLabel('הגדלת התמונה'), findsNothing);
      await t.tap(find.byType(ProductImage), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(find.text('חלב 3%'), findsNothing);
    });
  });

  test('a broken saved value is ignored, and it stays out of backups', () async {
    SharedPreferences.setMockInitialValues({ProductPhotos.prefKey: 'x;1:2;a:b:c;:::;7:9:99999999', 'storeId': '23'});
    await ProductPhotos.load();
    expect(ProductPhotos.knownNone('7'), isFalse);
    expect(await exportBackup(), isNot(contains(ProductPhotos.prefKey)));
  });
}
