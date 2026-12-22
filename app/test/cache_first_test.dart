import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'; // ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/screens/deals_screen.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/screens/prices_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/updater.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoPhotos extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(String url, {String? key, Map<String, String>? headers, bool withProgress = false}) =>
      const Stream.empty();
}

String _day(int d) => DateTime.now().add(Duration(days: d)).toIso8601String().substring(0, 10);

Map<String, dynamic> _deal(String id, String desc, {String? end}) => {
      'id': id, 'desc': desc, 'pct': 50, 'save': 10, 'buyQty': 1, 'tags': [], 'cats': [],
      if (end != null) 'end': end,
      'items': [
        {'code': id, 'name': desc, 'regular': 20, 'promo': 10, 'pct': 50, 'save': 10}
      ],
    };

String _deals(DateTime at, List<Map<String, dynamic>> deals) =>
    jsonEncode({'store': '23', 'generated': at.toUtc().toIso8601String(), 'deals': deals});

String _catalog(DateTime at, double price) => jsonEncode({
      'store': '23',
      'generated': at.toUtc().toIso8601String(),
      'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'min30', 'promoId'],
      'rows': [
        ['1', 'חלב', '', price, null, null, [], null, null]
      ],
    });

void main() {
  CachedNetworkImageProvider.defaultCacheManager = _NoPhotos();
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.now();
  final older = now.subtract(const Duration(hours: 5)), newer = now.subtract(const Duration(hours: 1));
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const shortcuts = MethodChannel('plugins.flutter.io/quick_actions');
  late Directory dir;
  late Map<String, FutureOr<http.Response> Function()> net; // by file; anything else is a 404
  late List<String> asked;

  File cacheOf(String path) => File('${dir.path}/cache/${path.replaceAll('/', '_')}');
  void save(String path, String body) => cacheOf(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(body);
  http.Response ok(String body) => http.Response.bytes(utf8.encode(body), 200);
  FutureOr<http.Response> noSignal() => throw const SocketException('no signal');

  Future<void> online(Future<void> Function() body) => http.runWithClient(
      body,
      () => MockClient((r) async {
            final f = r.url.path.replaceFirst('/rami-sales/', '');
            asked.add(f);
            return await (net[f] ?? () => http.Response('', 404))();
          }));

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cache_first');
    net = {};
    asked = [];
    forgetPrices();
    SharedPreferences.setMockInitialValues({'minPct': 20.0, 'swipeTipShown': true});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(paths, (_) async => dir.path)
      ..setMockMethodCallHandler(shortcuts, (_) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(paths, null)
      ..setMockMethodCallHandler(shortcuts, null);
    dir.deleteSync(recursive: true);
  });

  group('catalogs()', () {
    const f = 'catalog/23.json';
    test('saved copy and a slow network: the saved prices first, then the current ones', () => online(() async {
          save(f, _catalog(older, 5));
          final slow = Completer<http.Response>();
          net[f] = () => slow.future;
          final got = StreamIterator(Api().catalogs('23'));
          expect(await got.moveNext(), isTrue);
          expect(got.current.byCode['1']!.price, 5);
          slow.complete(ok(_catalog(newer, 6)));
          expect(await got.moveNext(), isTrue);
          expect(got.current.byCode['1']!.price, 6);
          expect(await got.moveNext(), isFalse);
          expect(asked, [f]);
        }));

    test('saved copy and no network: the saved prices, once', () => online(() async {
          save(f, _catalog(older, 5));
          net[f] = noSignal;
          final got = await Api().catalogs('23').toList();
          expect(got.map((c) => c.byCode['1']!.price), [5]);
        }));

    test('no saved copy: waits for the network, and fails without it', () => online(() async {
          net[f] = noSignal;
          await expectLater(Api().catalogs('23').toList(), throwsA(anything));
          net[f] = () => ok(_catalog(newer, 6)); // the failure is not kept
          expect((await Api().catalogs('23').toList()).single.byCode['1']!.price, 6);
        }));

    test('the current file is the saved one: nothing new to draw', () => online(() async {
          save(f, _catalog(newer, 5));
          net[f] = () => ok(_catalog(newer, 5));
          expect(await Api().catalogs('23').toList(), hasLength(1));
        }));

    test('a corrupt saved copy is ignored, and a page that is not the file never replaces a good one', () => online(() async {
          save(f, '{"rows": [[');
          net[f] = () => ok(_catalog(newer, 6));
          expect((await Api().catalogs('23').toList()).single.byCode['1']!.price, 6);
          forgetPrices();
          net[f] = () => ok('<html>התחברות לרשת</html>'); // a shop's wifi sign-in page
          expect((await Api().catalogs('23').toList()).single.byCode['1']!.price, 6);
          expect(cacheOf(f).readAsStringSync(), _catalog(newer, 6));
        }));

    test('the background check still asks the network first and knows when it got the saved copy', () => online(() async {
          save(f, _catalog(older, 5));
          net[f] = () => ok(_catalog(newer, 6));
          final a = await Api().catalogFresh('23');
          expect((a.fromCache, a.catalog.byCode['1']!.price), (false, 6));
          net['deals/23.json'] = noSignal;
          save('deals/23.json', _deals(older, []));
          expect((await Api().deals('23')).fromCache, isTrue);
        }));
  });

  // files and isolates need real time, the screen needs pumps
  Future<void> settle(WidgetTester t, [int rounds = 24]) async {
    for (var i = 0; i < rounds; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester t) async {
    final settings = Settings();
    await settings.load();
    await ShoppingList.instance.load();
    await t.pumpWidget(MaterialApp(
        home: Directionality(
            textDirection: TextDirection.rtl, child: DealsScreen(settings: settings, api: Api(), updater: Updater()))));
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  }

  void resume(WidgetTester t) {
    for (final s in [
      AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, //
      AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
  }

  const d = 'deals/23.json';
  Finder text(String s) => find.textContaining(s, findRichText: true);
  const offline = 'אין חיבור';

  testWidgets('saved deals show while the network is slow, without the ones that ended; then the current ones',
      (t) => online(() async {
            save(d, _deals(older, [_deal('a', 'קפה ישן'), _deal('b', 'מבצע שנגמר', end: _day(-1))]));
            final slow = Completer<http.Response>();
            net[d] = () => slow.future;
            await open(t);
            expect(text('קפה ישן'), findsWidgets);
            expect(text('מבצע שנגמר'), findsNothing);
            expect(text('עודכן ${DateUtils.isSameDay(older, now) ? 'היום' : 'אתמול'} ${older.toIso8601String().substring(11, 16)}'), findsOneWidget);
            expect(text('מתעדכן'), findsOneWidget);
            expect(text(offline), findsNothing);

            // a finger on the screen: nothing moves until it is lifted
            final finger = await t.startGesture(const Offset(200, 500));
            slow.complete(ok(_deals(newer, [_deal('c', 'תה חדש')])));
            await settle(t);
            expect(text('קפה ישן'), findsWidgets);
            await finger.cancel();
            await settle(t);
            expect(text('קפה ישן'), findsNothing);
            expect(text('תה חדש'), findsWidgets);
            expect(text('מתעדכן'), findsNothing);
            await close(t);
          }));

  testWidgets('saved deals and no network: says so, and coming back to the app tries again', (t) => online(() async {
        save(d, _deals(older, [_deal('a', 'קפה ישן')]));
        net[d] = noSignal;
        await open(t);
        expect(text('קפה ישן'), findsWidgets);
        expect(text(offline), findsOneWidget);
        net[d] = () => ok(_deals(newer, [_deal('c', 'תה חדש')]));
        resume(t);
        await settle(t);
        expect(text('תה חדש'), findsWidgets);
        expect(text(offline), findsNothing);
        // loaded a moment ago: coming back again does not download again
        final before = asked.where((x) => x == d).length;
        resume(t);
        await settle(t);
        expect(asked.where((x) => x == d).length, before);
        await close(t);
      }));

  testWidgets('nothing saved and no network: an error, and coming back to the app tries again', (t) => online(() async {
        net[d] = noSignal;
        await open(t);
        expect(text('לא הצלחתי לטעון'), findsOneWidget);
        net[d] = () => ok(_deals(newer, [_deal('c', 'תה חדש')]));
        resume(t);
        await settle(t);
        expect(text('תה חדש'), findsWidgets);
        await close(t);
      }));

  testWidgets('pull to refresh asks the network and reports a failure', (t) => online(() async {
        net[d] = () => ok(_deals(newer, [_deal('a', 'קפה ישן')]));
        await open(t);
        net[d] = noSignal;
        final before = asked.where((x) => x == d).length;
        final done = t.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
        await settle(t);
        await done;
        expect(asked.where((x) => x == d).length, before + 1);
        expect(text('לא הצלחתי לרענן'), findsOneWidget);
        await close(t);
      }));

  testWidgets('the current deals are the saved ones: the same data stays on screen and prices load once',
      (t) => online(() async {
            save(d, _deals(newer, [_deal('a', 'קפה')]));
            save('catalog/23.json', _catalog(newer, 5));
            final slow = Completer<http.Response>();
            net[d] = () => slow.future;
            net['catalog/23.json'] = () => ok(_catalog(newer, 5));
            await open(t);
            await t.tap(find.text('רשימה').last);
            await settle(t);
            final file = t.widget<ListScreen>(find.byType(ListScreen)).file;
            expect(file, isNotNull);
            slow.complete(ok(_deals(newer, [_deal('a', 'קפה')])));
            await settle(t);
            expect(t.widget<ListScreen>(find.byType(ListScreen)).loads, 1);
            expect(t.widget<ListScreen>(find.byType(ListScreen)).file, same(file));
            expect(asked.where((x) => x == 'catalog/23.json'), hasLength(1));
            await close(t);
          }));

  testWidgets('opened without reception: prices are updated too once the deals get through', (t) => online(() async {
        save(d, _deals(newer, [_deal('a', 'קפה')])); // the background check saved newer deals than prices
        save('catalog/23.json', _catalog(older, 5));
        net[d] = noSignal;
        net['catalog/23.json'] = noSignal;
        await open(t);
        await t.tap(find.text('מחירים').last);
        await settle(t);
        await t.enterText(find.descendant(of: find.byType(PricesScreen), matching: find.byType(TextField)), 'חלב');
        await settle(t);
        expect(text('₪5'), findsWidgets);
        // the small deals file gets through, the big price file only the next time the app is opened
        net[d] = () => ok(_deals(newer, [_deal('a', 'קפה')]));
        resume(t);
        await settle(t);
        expect(text('₪5'), findsWidgets);
        forgetPrices(); // the minute an offline copy is kept has passed
        net['catalog/23.json'] = () => ok(_catalog(newer, 6));
        resume(t);
        await settle(t);
        expect(text('₪6'), findsWidgets);
        expect(text('₪5'), findsNothing);
        await close(t);
      }));

  test('a catalog knows when it was built', () {
    expect(Catalog.fromJson(jsonDecode(_catalog(newer, 5)) as Map<String, dynamic>).generated, isNotNull);
  });
}
