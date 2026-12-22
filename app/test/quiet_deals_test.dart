import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/background.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/logic.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/screens/deal_card.dart';
import 'package:rami_sales/screens/deals_screen.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/screens/prices_screen.dart';
import 'package:rami_sales/screens/settings_screen.dart';
import 'package:rami_sales/screens/watch_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:rami_sales/updater.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The deals in quiet rows, what moved behind the filter button, and the three tabs.
Map<String, dynamic> _deal(String id, String name,
        {double pct = 50, double buy = 1, List<String> tags = const [], String cat = 'dairy', String? end, int more = 0, double? minBasket}) =>
    {
      'id': id, 'desc': 'מבצע $name', 'pct': pct, 'save': 10 * pct / 100, 'buyQty': buy, 'cats': [cat], 'tags': tags,
      if (end != null) 'end': end,
      if (minBasket != null) 'minBasket': minBasket,
      'items': [
        for (var k = 0; k <= more; k++)
          {
            'code': '$id$k', 'name': k == 0 ? name : 'טעם $k', 'regular': 10, 'promo': 10 - pct / 10, //
            'pct': pct, 'save': pct / 10,
          },
      ],
    };

String _day(int plus) => DateTime.now().add(Duration(days: plus)).toIso8601String().substring(0, 10);

class _Api extends Api {
  @override
  Future<Loaded<DealsFile>> deals(String storeId) async => Loaded(DealsFile.fromJson({
        'store': storeId,
        'generated': DateTime.now().toIso8601String(),
        'deals': [
          _deal('a', 'חלב', tags: ['coupon'], more: 2),
          _deal('b', 'במבה', buy: 3),
          _deal('c', 'אקונומיקה', cat: 'cleaning', pct: 60),
          for (var k = 0; k < 20; k++) _deal('d$k', 'יוגורט $k', pct: 40),
          _deal('g', 'סל', tags: ['complex', 'gift']),
        ],
      }));
  @override
  Future<List<ProductCategory>> categories() async => [
        ProductCategory.fromJson({'id': 'dairy', 'name': 'חלב', 'group': 'מוצרי חלב וביצים'}),
        ProductCategory.fromJson({'id': 'cleaning', 'name': 'ניקיון', 'group': 'בית וטיפוח'}),
      ];
}

void main() {
  Deal deal(Map<String, dynamic> j) => Deal.fromJson(j);

  test('a condition is said in full words', () {
    expect(conditionText(deal(_deal('a', 'חלב', tags: ['coupon']))), 'בקופון, צריך לגזור');
    expect(conditionText(deal(_deal('a', 'חלב', tags: ['club', 'minBasket'], minBasket: 75))), 'לחברי מועדון · בקנייה מעל ₪75');
    expect(conditionText(deal(_deal('a', 'חלב'))), '');
  });

  test('a row is named after the product that was searched for', () {
    final d = deal(_deal('a', 'חלב', more: 2));
    expect(dealName(d), 'חלב');
    expect(dealName(d, 'טעם 2'), 'טעם 2');
    expect(dealName(d, 'מבצע'), 'מבצע חלב'); // only the deal's own words match
  });

  Widget row(Map<String, dynamic> j, {bool perUnit = false}) => MaterialApp(
      home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: DealCard(deal: deal(j), dataDate: DateTime.now(), storeName: 's', perUnit: perUnit))));

  testWidgets('an ending is said when nothing else is, and in the last two days always', (t) async {
    await t.pumpWidget(row(_deal('a', 'חלב', end: _day(3))));
    expect(find.text('נגמר בעוד 3 ימים'), findsOneWidget);
    await t.pumpWidget(row(_deal('a', 'חלב', end: _day(3), tags: ['club'])));
    expect(find.text('לחברי מועדון'), findsOneWidget);
    await t.pumpWidget(row(_deal('a', 'חלב', end: _day(0), tags: ['club'])));
    expect(find.text('לחברי מועדון · נגמר היום'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
  });

  void screen(String name, Future<void> Function(WidgetTester t, Settings s) body, {bool deals = true}) =>
      testWidgets(name, (t) => http.runWithClient(() async {
            const paths = MethodChannel('plugins.flutter.io/path_provider');
            t.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, (_) async => null);
            const icon = MethodChannel('plugins.flutter.io/quick_actions');
            t.binding.defaultBinaryMessenger.setMockMethodCallHandler(icon, (_) async => null);
            t.view
              ..physicalSize = const Size(390, 844)
              ..devicePixelRatio = 1;
            addTearDown(t.view.reset);
            SharedPreferences.setMockInitialValues({'minPct': 30.0, 'swipeTipShown': true});
            final s = Settings();
            await s.load();
            await ShoppingList.instance.load();
            await t.pumpWidget(MaterialApp(
                home: Directionality(
                    textDirection: TextDirection.rtl, child: DealsScreen(settings: s, api: _Api(), updater: Updater()))));
            await _settle(t);
            if (deals) {
              await t.tap(find.text('מבצעים').last);
              await _settle(t);
            }
            await body(t, s);
            await t.pumpWidget(const SizedBox());
            await t.pump(const Duration(seconds: 10));
          }, () => MockClient((_) async => http.Response('', 404))));

  screen('the app opens on the list; back from another tab returns to it', (t, _) async {
    expect(find.byType(ListScreen), findsOneWidget);
    await t.tap(find.text('מחירים').last);
    await _settle(t);
    expect(find.byType(ListScreen), findsNothing);
    await t.binding.handlePopRoute();
    await _settle(t);
    expect(find.byType(ListScreen), findsOneWidget);
  }, deals: false);

  screen('the regulars and the voice button come up with the add field; the settings are in the menu', (t, _) async {
    final sl = ShoppingList.instance;
    await sl.toggleStaple('לחם', null);
    expect(find.byTooltip('הוספה בקול'), findsNothing);
    await _settle(t);
    expect(find.text('קבועים'), findsOneWidget); // nothing on the list yet
    await sl.addItem('חלב');
    await sl.addItem('ביצים');
    await _settle(t);
    expect(find.text('קבועים'), findsNothing);
    await t.tap(find.byType(TextField).first);
    await _settle(t);
    expect(find.byTooltip('הוספה בקול'), findsOneWidget);
    await t.tap(find.text('לחם'));
    await _settle(t);
    expect(sl.isOpen('לחם', null), isTrue);
    await t.tap(find.byType(PopupMenuButton<String>));
    await _settle(t);
    expect(find.text('לפי מחלקות בסופר'), findsOneWidget);
    await t.tap(find.text('הגדרות'));
    await _settle(t);
    expect(find.byType(SettingsScreen), findsOneWidget);
  }, deals: false);

  screen('a tapped notification still finds its place', (t, _) async {
    addTearDown(() => notificationTabRequested.value = null);
    notificationTabRequested.value = 3;
    await _settle(t);
    expect(find.byType(WatchScreen), findsOneWidget);
    notificationTabRequested.value = 0;
    await _settle(t);
    expect(find.byType(WatchScreen), findsNothing);
    expect(find.byType(DealCard), findsWidgets);
    notificationTabRequested.value = 2;
    await _settle(t);
    expect(find.byType(ListScreen), findsOneWidget);
  }, deals: false);

  screen('"מעקב" opens from the prices and closes back to them', (t, _) async {
    await t.tap(find.text('מחירים').last);
    await _settle(t);
    await t.tap(find.text('מעקב'));
    await _settle(t);
    expect(find.byType(WatchScreen), findsOneWidget);
    await t.binding.handlePopRoute();
    await _settle(t);
    expect(find.byType(WatchScreen), findsNothing);
    expect(find.byType(PricesScreen), findsOneWidget);
  }, deals: false);

  screen('another category starts from its first deal, not from the middle of the last one', (t, _) async {
    await t.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await _settle(t);
    expect(find.text('אקונומיקה'), findsNothing);
    await t.tap(find.text('בית וטיפוח'));
    await _settle(t);
    final row = find.widgetWithText(DealCard, 'אקונומיקה');
    expect(row, findsOneWidget);
    expect(find.byType(DealCard), findsOneWidget);
    expect(t.getTopLeft(row).dy, greaterThan(t.getBottomLeft(find.text('בית וטיפוח')).dy));
  });

  screen('gifts and sorting are behind the filter button', (t, s) async {
    await t.tap(find.byTooltip('סינון ומיון'));
    await _settle(t);
    await t.tap(find.text('חיסכון בשקלים'));
    await _settle(t);
    expect(s.sort, SortBy.save);
    await t.tap(find.text('מתנות ומורכבים · 1'));
    await _settle(t);
    await t.tapAt(const Offset(195, 20));
    await _settle(t);
    expect(find.text('מבצע סל', findRichText: true), findsOneWidget);
    await t.tap(find.text('חזרה למבצעים'));
    await _settle(t);
    expect(find.text('מבצע סל', findRichText: true), findsNothing);
  });

  screen('back closes the search before it leaves the deals', (t, _) async {
    await t.tap(find.byTooltip('חיפוש במבצעים'));
    await _settle(t);
    await t.enterText(find.byType(TextField), 'במבה');
    await _settle(t);
    expect(find.byType(DealCard), findsOneWidget);
    await t.binding.handlePopRoute();
    await _settle(t);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(DealCard), findsWidgets);
    await t.binding.handlePopRoute();
    await _settle(t);
    expect(find.byType(ListScreen), findsOneWidget);
  });
}

Future<void> _settle(WidgetTester t) async {
  for (var k = 0; k < 10; k++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
