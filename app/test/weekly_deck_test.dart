import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/budget.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/screens/weekly_deck_screen.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/weekly_deck.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 12, 22, 18);
int _ago(double days) => _now.subtract(Duration(minutes: (days * 1440).round())).millisecondsSinceEpoch;

Product _p(String code, String name, double price, {bool weighted = false}) =>
    Product(code, name, '', price, null, null, const ['dairy'], null, null, null, weighted);

Deal _deal(String id, String code, double regular, double promo, {double buy = 1, double? min30}) => Deal.fromJson({
      'id': id, 'desc': id, 'pct': (1 - promo / regular) * 100, 'save': regular - promo, 'buyQty': buy,
      'items': [
        {'code': code, 'name': code, 'regular': regular, 'promo': promo, 'pct': (1 - promo / regular) * 100, 'save': regular - promo, 'min30': min30}
      ],
    });

final _catalog = Catalog([
  _p('milk', 'חלב', 7),
  _p('eggs', 'ביצים', 14),
  _p('bread', 'לחם', 9),
  _p('coffee', 'קפה', 30),
  _p('pasta', 'פסטה', 6),
  _p('tomato', 'עגבניות', 8, weighted: true),
]);
final _deals = {
  for (final d in [
    _deal('d1', 'coffee', 30, 18),
    _deal('d2', 'pasta', 6, 5, buy: 2),
    _deal('d3', 'bread', 9, 6, min30: 6.2), // raised just before the deal
  ])
    d.id: d
};

Staple _s(String code, String name, {int n = 5, double last = 6, double gap = 7}) => Staple(name, code, n, _ago(last), gap);
Map<String, Staple> _bought(List<Staple> l) => {for (final s in l) s.key: s};

final _all = [
  _s('milk', 'חלב', last: 8, gap: 6),
  _s('eggs', 'ביצים', last: 14, gap: 7),
  _s('bread', 'לחם', last: 4, gap: 7),
  _s('coffee', 'קפה', last: 12, gap: 20),
  _s('pasta', 'פסטה', last: 5, gap: 8),
  _s('tomato', 'עגבניות', last: 4, gap: 7, n: 9),
];

List<DeckCard> _cards(
        {List<Staple>? bought, List<ListItem> list = const [], List<Trip> trips = const [], List<Staple> pinned = const [], int limit = 25}) =>
    weeklyCards(
        catalog: _catalog, deals: _deals, list: list, bought: _bought(bought ?? _all), pinned: pinned, trips: trips, now: _now, limit: limit);

Trip _trip(double daysAgo, List<TripLine> lines) =>
    Trip(DateTime.fromMillisecondsSinceEpoch(_ago(daysAgo)), 100, 0, lines.length, lines: lines);

void main() {
  group('the cards', () {
    test('running out first (the latest first), then real deals, then the other regulars', () {
      final c = _cards();
      expect([for (final x in c) x.code], ['eggs', 'milk', 'coffee', 'pasta', 'tomato', 'bread']);
      expect([for (final x in c) x.why],
          [DeckWhy.due, DeckWhy.due, DeckWhy.deal, DeckWhy.deal, DeckWhy.usual, DeckWhy.usual]);
      expect(c[1].reason, 'קונים בערך כל 6 ימים, עברו 8');
    });

    test('left out: on the list or in the cart, not sold here, just bought, no longer bought', () {
      final c = _cards(bought: [
        ..._all,
        _s('gone', 'לא נמכר', last: 9),
        _s('pasta', 'פסטה', last: 80, gap: 8),
      ], list: [
        ListItem(id: '1', name: 'חלב', code: 'milk'),
        ListItem(id: '2', name: 'ביצים', code: 'eggs', done: true),
      ]);
      expect([for (final x in c) x.code], ['coffee', 'tomato', 'bread']);
      expect(_cards(bought: [_s('bread', 'לחם', last: 1)]), isEmpty);
    });

    test('bought too recently: not offered, not even on a deal or without a known gap', () {
      expect(_cards(bought: [_s('coffee', 'קפה', last: 2, gap: 20)]), isEmpty);
      // never ticked here: only the trip says when
      const milk = TripLine('חלב', code: 'milk');
      List<DeckCard> after(double days) => _cards(
          bought: const [], pinned: const [Staple('חלב', 'milk')], trips: [_trip(days, [milk]), _trip(days + 6, [milk])]);
      expect(after(0.04), isEmpty);
      expect(after(5).single.code, 'milk');
      expect(_cards(bought: [Staple('קפה', 'coffee', 4, _ago(0.04))]), isEmpty);
      expect(_cards(bought: const [], pinned: const [Staple('קפה', 'coffee')]).single.code, 'coffee');
    });

    test('two amounts as often: the newest', () {
      final trips = [
        for (final (i, q) in [2, 1, 2, 1].indexed) _trip(4 + i * 6, [TripLine('לחם', code: 'bread', qty: q)])
      ];
      expect(_cards(trips: trips).firstWhere((c) => c.code == 'bread').usual, 2);
    });

    test('at most the limit', () => expect(_cards(limit: 2).length, 2));

    test('the usual amount and how often, from past trips; kilos for what is weighed', () {
      final trips = [
        _trip(4, [const TripLine('עגבניות', code: 'tomato', kg: 1.4), const TripLine('לחם', code: 'bread', qty: 2)]),
        _trip(10, [const TripLine('עגבניות', code: 'tomato', kg: 0.8), const TripLine('לחם', code: 'bread')]),
        _trip(17, [const TripLine('עגבניות', code: 'tomato', kg: 1.6), const TripLine('לחם', code: 'bread', qty: 2)]),
        _trip(24, [const TripLine('עגבניות', code: 'tomato', kg: 1.5)]),
      ];
      final c = {for (final x in _cards(trips: trips)) x.code: x};
      expect(c['bread']!.usual, 2);
      expect(c['bread']!.reason, 'קניתם ב־3 מ־4 הקניות האחרונות');
      expect(c['tomato']!.reason, 'קניתם בכל 4 הקניות האחרונות');
      expect(c['tomato']!.usual, 1.5);
      expect(c['milk']!.usual, 1);
    });

    test('free text they always buy is a card too, without a price', () {
      final c = _cards(bought: [Staple('נרות', null, 6, _ago(8), 7)]).single;
      expect((c.name, c.product, c.why), ('נרות', null, DeckWhy.due));
    });
  });

  group('the deck', () {
    WeeklyDeck deck() => WeeklyDeck(_cards(), catalog: _catalog, deals: _deals);

    test('choices, undo of several, and the sums', () {
      final d = deck();
      d.decide(true); // eggs 14
      d.decide(false);
      d.decide(true); // coffee 18 instead of 30
      expect(d.basket.total, closeTo(32, 0.01));
      expect(d.basket.saved, closeTo(12, 0.01));
      expect(d.undo(), isTrue);
      expect(d.undo(), isFalse);
      expect(d.at, 1);
      expect(d.basket.total, 14);
      expect(d.undo(), isTrue);
      expect(d.undo(), isNull);
    });

    test('"2 for" pays only with two, and says how many are missing', () {
      final d = deck();
      final i = d.cards.indexWhere((c) => c.code == 'pasta');
      expect(d.priceOf(i)!.cost, 6);
      expect(d.missingForDeal(i, d.priceOf(i)), 1);
      d.step(i, true);
      expect(d.priceOf(i)!.cost, 10);
      expect(d.missingForDeal(i, d.priceOf(i)), 0);
      d..step(i, false)..step(i, false)..step(i, false);
      expect(d.amounts[i], 1);
    });

    test('a saving is shown only when the quantity gets it, and never against a raised price', () {
      final d = deck();
      int at(String code) => d.cards.indexWhere((c) => c.code == code);
      expect(realSaving(d.priceOf(at('pasta'))), isNull); // one of "2 for"
      expect(realSaving(d.priceOf(at('bread'))), isNull); // 9 → 6, but it was 6.2 this month
      expect(realSaving(d.priceOf(at('coffee')))!.pct, closeTo(40, 0.1));
      final half = WeeklyDeck(d.cards, catalog: _catalog, deals: {'d': _deal('d', 'coffee', 30, 18, min30: 24)});
      final r = realSaving(half.priceOf(at('coffee')))!;
      expect((r.saved.round(), r.pct.round()), (6, 25));
    });

    test('weight steps as on the list, never below 250 g', () {
      final d = deck();
      final i = d.cards.indexWhere((c) => c.code == 'tomato');
      d.step(i, true);
      expect(d.amounts[i], 1.5);
      for (var k = 0; k < 9; k++) {
        d.step(i, false);
      }
      expect(d.amounts[i], 0.25);
    });

    test('added in one change; what the partner added meanwhile is not doubled; undo takes back only ours', () async {
      SharedPreferences.setMockInitialValues({});
      final sl = ShoppingList();
      await sl.load();
      final d = deck();
      while (!d.finished) {
        d.decide(true);
      }
      await sl.addItem('חלב', code: 'milk');
      var changes = 0;
      sl.addListener(() => changes++);
      final added = d.addTo(sl);
      await pumpEventQueue();
      expect(changes, 1);
      expect(added.length, 5);
      expect(sl.items.where((i) => i.code == 'milk').single.qty, 1);
      expect(sl.items.where((i) => i.code == 'tomato').single.kg, 1);
      await WeeklyDeck.takeBack(sl, added);
      expect([for (final i in sl.items) i.code], ['milk']);
    });
  });

  group('undo after the partner', () {
    late ShoppingList sl;
    late DeckAdded added;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      sl = ShoppingList();
      await sl.load();
      final d = WeeklyDeck(_cards(), catalog: _catalog, deals: _deals)..amounts[1] = 2;
      d..decide(false)..decide(true); // two milks
      added = d.addTo(sl);
    });

    for (final qty in [2, 3]) {
      test('added the same, $qty of it: their row stays as it is', () async {
        sl.items = [ListItem(id: 'theirs', name: 'חלב', code: 'milk', qty: qty)];
        await WeeklyDeck.takeBack(sl, added);
        expect((sl.items.single.id, sl.items.single.qty), ('theirs', qty));
      });
    }

    test('they asked for 3 and we added 1: 3 stay', () async {
      sl.items = [];
      final d = WeeklyDeck(_cards(), catalog: _catalog, deals: _deals)..decide(false)..decide(true);
      final one = d.addTo(sl);
      sl.items = [ListItem(id: 'theirs', name: 'חלב', code: 'milk', qty: 3)];
      await WeeklyDeck.takeBack(sl, one);
      expect(sl.items.single.qty, 3);
    });

    test('asked for more of ours: what they asked for stays', () async {
      sl.items.single.qty = 3;
      await WeeklyDeck.takeBack(sl, added);
      expect(sl.items.single.qty, 1);
    });

    test('bought it: it stays in the cart', () async {
      sl.items.single.done = true;
      await WeeklyDeck.takeBack(sl, added);
      expect(sl.items.single.qty, 2);
    });
  });

  group('offered', () {
    late WeeklyDecks decks;
    late ShoppingList sl;
    WeeklyDeck? offer([DateTime? now]) =>
        decks.offer(catalog: _catalog, deals: _deals, list: sl, trips: const [], now: now ?? _now);
    setUp(() {
      decks = WeeklyDecks();
      sl = ShoppingList()..bought = _bought(_all);
    });

    test('not without prices, and not with too little to go on', () {
      expect(offer()!.length, 6);
      expect(decks.offer(catalog: null, deals: _deals, list: sl, trips: const []), isNull);
      sl.bought = _bought(_all.take(3).toList());
      expect(offer(), isNull);
    });

    test('left halfway: goes on the same day, without what got on the list; a new day starts over', () {
      final d = offer()!..decide(true)..decide(false);
      d.amounts[0] = 3;
      decks.open(d);
      sl.items = [ListItem(id: '1', name: 'קפה', code: 'coffee')];
      final again = offer()!;
      expect(again.at, 2);
      expect(again.amounts[0], 3);
      expect([for (final c in again.cards) c.code], ['eggs', 'milk', 'pasta', 'tomato', 'bread']);
      expect(offer(_now.add(const Duration(days: 1)))!.at, 0);
    });

    test('once added, what was passed is not asked again today; undo brings the deck back', () {
      final d = offer()!..decide(false)..decide(false)..decide(false);
      decks.open(d);
      final back = decks.added(d);
      expect(offer(), isNull); // three left
      back();
      expect(offer()!.at, 3);
    });
  });

  group('on screen', () {
    late ShoppingList sl;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => null);
      sl = ShoppingList.instance;
      await sl.load();
      sl.items = [];
      WeeklyDecks.instance.forget();
    });

    /// Free text only: no photos to load.
    WeeklyDeck deck([int n = 4]) => WeeklyDeck([
          for (var i = 0; i < n; i++)
            DeckCard(name: 'מוצר $i', code: null, product: null, cat: null, why: DeckWhy.usual, reason: 'קניתם 5 פעמים', usual: 1)
        ], catalog: _catalog, deals: _deals);

    Future<void> open(WidgetTester t, WeeklyDeck d, {bool still = false}) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        locale: const Locale('he'),
        builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c).copyWith(disableAnimations: still),
            child: Directionality(textDirection: TextDirection.rtl, child: child!)),
        home: Scaffold(
            body: Builder(builder: (c) => TextButton(onPressed: () => openWeeklyDeck(c, d), child: const Text('open')))),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
    }

    Finder card(int i) => find.text('מוצר $i').first;
    final take = find.widgetWithText(FilledButton, 'לוקחים');

    testWidgets('left takes, right passes, a short drag comes back; the list changes only at the end', (t) async {
      final d = deck();
      await open(t, d);
      await t.timedDrag(card(0), const Offset(-60, 0), const Duration(milliseconds: 600));
      await t.pumpAndSettle();
      expect(d.at, 0);
      await t.timedDrag(card(0), const Offset(-160, 0), const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      await t.timedDrag(card(1), const Offset(160, 0), const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(d.choices, [true, false]);
      await t.timedDrag(card(2), const Offset(-60, 0), const Duration(milliseconds: 60)); // short and fast counts
      await t.pumpAndSettle();
      expect(d.choices, [true, false, true]);
      expect(sl.items, isEmpty);
      await t.tap(take);
      await t.pumpAndSettle();
      expect(sl.items, isEmpty);
      await t.tap(find.text('הוסיפו לרשימה'));
      await t.pumpAndSettle();
      expect([for (final i in sl.items) i.name], ['מוצר 0', 'מוצר 2', 'מוצר 3']);
      expect(find.text('3 מוצרים נוספו לרשימה'), findsOneWidget);
      await t.tap(find.text('בטל'));
      await t.pumpAndSettle();
      expect(sl.items, isEmpty);
    });

    testWidgets('fast taps while cards are still flying, then undo of all of them', (t) async {
      final d = deck(6);
      await open(t, d);
      for (var i = 0; i < 4; i++) {
        await t.tap(i == 1 ? find.text('לא עכשיו').last : take);
        await t.pump(const Duration(milliseconds: 40));
      }
      expect(d.choices, [true, false, true, true]);
      for (var i = 0; i < 4; i++) {
        await t.tap(find.byTooltip('ביטול הכרטיס האחרון'));
        await t.pump(const Duration(milliseconds: 40));
      }
      expect(d.at, 0);
      await t.pumpAndSettle();
      // the first card is back in place and can be dragged
      expect(t.getCenter(card(0)).dx, inInclusiveRange(0, 390));
      await t.timedDrag(card(0), const Offset(-160, 0), const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(d.choices, [true]);
    });

    testWidgets('a tap on a card that is flying back never decides it', (t) async {
      final d = deck();
      await open(t, d);
      await t.tap(find.text('לא עכשיו').last);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('ביטול הכרטיס האחרון'));
      await t.pump(const Duration(milliseconds: 60));
      await t.tapAt(const Offset(370, 300));
      await t.pumpAndSettle();
      expect(d.at, 0);
    });

    testWidgets('one tap too many after the last card adds nothing', (t) async {
      final d = deck();
      await open(t, d, still: true);
      for (var i = 0; i < 4; i++) {
        await t.tap(take);
        await t.pump();
      }
      await t.pump();
      await t.tap(find.text('הוסיפו לרשימה'));
      await t.pump(const Duration(milliseconds: 100));
      expect(sl.items, isEmpty);
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.text('הוסיפו לרשימה'));
      await t.pumpAndSettle();
      expect(sl.items.length, 4);
    });

    testWidgets('leaving halfway changes nothing', (t) async {
      final d = deck();
      await open(t, d);
      await t.tap(take);
      await t.pump(const Duration(milliseconds: 50));
      await t.tap(find.byTooltip('סגירה'));
      await t.pumpAndSettle();
      expect(sl.items, isEmpty);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('reduced motion: every step is there on the next frame', (t) async {
      final d = deck();
      await open(t, d, still: true);
      for (var i = 0; i < 4; i++) {
        await t.tap(take);
        await t.pump();
      }
      await t.pump();
      expect(find.text('הוסיפו לרשימה'), findsOneWidget);
    });

    testWidgets('a screen reader hears only the card in hand, with both choices as actions', (t) async {
      final h = t.ensureSemantics();
      final d = deck();
      await open(t, d);
      expect(find.bySemanticsLabel(RegExp('כרטיס 1 מתוך 4. מוצר 0. קניתם 5 פעמים')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('מוצר 1')), findsNothing);
      await t.tap(take);
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('כרטיס 2 מתוך 4. מוצר 1')), findsOneWidget);
      h.dispose();
    });
  });
}
