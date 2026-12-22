import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/aisle_order.dart';
import 'package:rami_sales/alternatives.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/not_on_shelf.dart';
import 'package:rami_sales/screens/store_mode_screen.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _today = DateTime(2026, 12, 22), _tomorrow = DateTime(2026, 12, 23);
const _mark = 'לא היה על המדף 22.12';

ListItem _item(String id, {String note = '', bool done = false, int qty = 1, int ts = 1000}) =>
    ListItem(id: id, name: 'מוצר $id', note: note, done: done, qty: qty, ts: ts);

void main() {
  group('the note', () {
    test('marked at its end, once, and back to what it was', () {
      for (final own in ['', '3% בלבד', 'תנובה · לא קרטון', 'לא היה על המדף בפעם שעברה']) {
        final once = markNotOnShelf(own, _today);
        expect(once, own.isEmpty ? _mark : '$own · $_mark');
        expect(markNotOnShelf(once, _today), once);
        expect(isNotOnShelf(once, _today), isTrue);
        expect(isNotOnShelf(own, _today), isFalse);
        expect(clearNotOnShelf(once), own);
      }
    });

    test('counts only on its day, and a new day replaces it', () {
      final old = markNotOnShelf('3%', _today);
      expect(isNotOnShelf(old, _tomorrow), isFalse);
      expect(markNotOnShelf(old, _tomorrow), '3% · לא היה על המדף 23.12');
      expect(isNotOnShelf('לא היה על המדף 2.12', _today), isFalse);
      expect(isNotOnShelf('לא היה על המדף 22.1', _today), isFalse);
    });

    test('text typed around it stays', () {
      expect(clearNotOnShelf('$_mark · אולי מחר'), 'אולי מחר');
      expect(clearNotOnShelf('$_mark אולי מחר'), 'אולי מחר');
      expect(isNotOnShelf('$_mark אולי מחר', _today), isTrue);
    });

    test('what a person typed is not taken for the mark or cut', () {
      expect(clearNotOnShelf('$_mark.2026'), '$_mark.2026');
      for (final own in ['· 3%', '·3%']) {
        final once = markNotOnShelf(own, _today);
        expect(markNotOnShelf(once, _today), once);
        expect(clearNotOnShelf(once), own);
      }
    });

    test('a very long note keeps the mark through saving', () {
      final note = markNotOnShelf('🍎' * 300, _today);
      final saved = ListItem.fromJson(_item('a', note: note).toJson()).note;
      expect(isNotOnShelf(saved, _today), isTrue);
      expect(markNotOnShelf(saved, _today), saved);
    });
  });

  group('two phones', () {
    List<ListItem> merge(ListItem base, ListItem mine, ListItem theirs) => mergeLists([base], [mine], [theirs]);

    test('marked here while the note changed there: both stay, in either order', () {
      final base = _item('a'), marked = _item('a', note: _mark), noted = _item('a', note: '3%');
      expect(merge(base, marked, noted).single.note, '3% · $_mark');
      expect(merge(base, noted, marked).single.note, '3% · $_mark');
    });

    test('marked on both: one mark, and merging again changes nothing', () {
      final base = _item('a', note: '3%'), marked = _item('a', note: '3% · $_mark');
      final once = merge(base, marked, marked);
      expect(once.single.note, '3% · $_mark');
      expect(merge(base, marked, once.single).single.note, '3% · $_mark');
    });

    test('taken back here while the note changed there', () {
      final base = _item('a', note: _mark);
      expect(merge(base, _item('a'), _item('a', note: '3% · $_mark')).single.note, '3%');
    });

    test('a note deleted here stays deleted, and an untouched one is theirs', () {
      expect(merge(_item('a', note: '3%'), _item('a'), _item('a', note: '3%', qty: 2)).single.note, '');
      expect(merge(_item('a'), _item('a', qty: 2), _item('a', note: _mark)).single.note, _mark);
    });

    test('bought on one phone, marked on the other: in the cart, no mark', () {
      final base = _item('a', note: '3%'), marked = _item('a', note: '3% · $_mark');
      final bought = _item('a', note: '3%', done: true);
      for (final r in [merge(base, marked, bought).single, merge(base, bought, marked).single]) {
        expect((r.done, r.note), (true, '3%'));
      }
    });

    test('the same product added on both: the mark joins the other note', () {
      final mine = ListItem(id: 'a', name: 'חלב', note: _mark), theirs = ListItem(id: 'b', name: 'חלב', note: '3%');
      expect(mergeLists([], [mine], [theirs]).single.note, '3% · $_mark');
    });
  });

  group('something similar', () {
    // code, price, price per kg, sold by weight
    Catalog catalog(List<(String, double, double, bool)> rows) => Catalog.fromJson({
          'cols': ['code', 'name', 'manuf', 'price', 'unit', 'perUnit', 'cats', 'promoId', 'w'],
          'rows': [
            for (final (code, price, per, weighted) in rows)
              [code, 'קמח $code', '', price, 'kg', per, ['מזווה'], null, weighted ? 1 : 0],
          ],
        });
    String? pick(Catalog c, [Set<String> skip = const {}]) =>
        shelfAlternative(c.byCode['1']!, c, const {}, skip: skip)?.code;

    test('the best priced of its kind even if a bit dearer, never one to skip', () {
      final c = catalog([('1', 5, 5, false), ('2', 6, 6, false), ('3', 20, 20, false), ('4', 4, 4, false)]);
      expect(pick(c), '4');
      expect(pick(c, {'4'}), '2');
      expect(pick(c, {'4', '2'}), isNull); // four times the price is not a replacement
    });

    test('a pack from half to twice the size', () {
      // 1 kg; the cheapest per kg are 5 kg and 300 g packs
      final c = catalog([('1', 5, 5, false), ('2', 10, 2, false), ('3', .9, 3, false), ('4', 8, 4, false)]);
      expect(pick(c), '4');
      expect(pick(c, {'4'}), isNull);
    });

    test('packed for packed, by weight for by weight', () {
      expect(pick(catalog([('1', 5, 5, false), ('2', 4, 4, true)])), isNull);
      expect(pick(catalog([('1', 5, 5, true), ('2', 4, 4, false)])), isNull);
      expect(pick(catalog([('1', 5, 5, true), ('2', 4, 4, true)])), '2');
    });
  });

  group('store mode', () {
    ShoppingList sl() => ShoppingList.instance;

    Future<void> open(WidgetTester t, {int items = 2}) async {
      SharedPreferences.setMockInitialValues({});
      await AisleOrder.instance.load();
      await sl().load();
      await sl().addItem('חלב', code: '1');
      if (items > 1) await sl().addItem('לחם');
      await t.pumpWidget(MaterialApp(
        home: const Scaffold(body: Text('הרשימה')),
      ));
      t.state<NavigatorState>(find.byType(Navigator)).push(MaterialPageRoute(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: StoreModeScreen(
            department: (_) => otherDepartment,
            priceText: (_) => null,
            onDeal: (_) => false,
            instead: (i, skip) =>
                i.code == null || skip.contains('2') ? null : (name: 'חלב טרה', code: '2', weighted: false, price: '₪6'),
          ),
        ),
      ));
      await t.pumpAndSettle();
    }

    ListItem milk() => sl().items.first;
    bool marked() => isNotOnShelf(milk().note, DateTime.now());

    testWidgets('a long press moves the row to the end, still open; one tap brings it back', (t) async {
      await open(t);
      await t.longPress(find.text('חלב'));
      await t.pumpAndSettle();
      expect((marked(), milk().done), (true, false));
      expect(find.text('לא היה על המדף · 1'), findsOneWidget);
      expect(t.getTopLeft(find.text('חלב')).dy, greaterThan(t.getTopLeft(find.text('לחם')).dy));
      await t.tap(find.text('החזר'));
      await t.pumpAndSettle();
      expect(milk().note, '');
      expect(find.text('לא היה על המדף · 1'), findsNothing);
    });

    testWidgets('the message takes it back, or swaps for the similar one with an undo', (t) async {
      await open(t);
      await t.longPress(find.text('חלב'));
      await t.pumpAndSettle();
      final bar = find.byType(SnackBar);
      await t.tap(find.descendant(of: bar, matching: find.text('בטל')));
      await t.pumpAndSettle();
      expect(milk().note, '');

      await t.longPress(find.text('חלב'));
      await t.pumpAndSettle();
      await t.tap(find.descendant(of: bar, matching: find.text('החלף')));
      await t.pumpAndSettle();
      expect((milk().name, milk().code, milk().note), ('חלב טרה', '2', ''));
      await t.tap(find.descendant(of: bar, matching: find.text('בטל')));
      await t.pumpAndSettle();
      expect((milk().name, milk().code, marked()), ('חלב', '1', true));
      await t.pump(const Duration(seconds: 3)); // the outline's timer
    });

    testWidgets('the undo of a swap brings back the weight, the count and the note', (t) async {
      await open(t);
      milk()
        ..kg = 1.5
        ..qty = 2
        ..note = '3%';
      await t.longPress(find.text('חלב'));
      await t.pumpAndSettle();
      final before = milk().toJson();
      final bar = find.byType(SnackBar);
      await t.tap(find.descendant(of: bar, matching: find.text('החלף')));
      await t.pumpAndSettle();
      expect((milk().code, milk().kg, milk().note), ('2', null, '3%'));
      await t.tap(find.descendant(of: bar, matching: find.text('בטל')));
      await t.pumpAndSettle();
      expect(milk().toJson()..remove('ts'), before..remove('ts'));
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('swapping from the message after leaving store mode works, with an undo', (t) async {
      await open(t);
      await t.longPress(find.text('חלב'));
      await t.pumpAndSettle();
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();
      expect(find.byType(StoreModeScreen), findsNothing);
      final bar = find.byType(SnackBar);
      await t.tap(find.descendant(of: bar, matching: find.text('החלף')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(milk().code, '2');
      await t.tap(find.descendant(of: bar, matching: find.text('בטל')));
      await t.pumpAndSettle();
      expect((milk().code, marked()), ('1', true));
    });

    testWidgets('the similar one was added meanwhile: the rows are left alone', (t) async {
      await open(t);
      await t.longPress(find.text('חלב'));
      await t.pumpAndSettle();
      await sl().addItem('חלב טרה', code: '2');
      await t.pump();
      await t.tap(find.descendant(of: find.byType(SnackBar), matching: find.text('החלף')));
      await t.pumpAndSettle();
      expect([for (final i in sl().items) (i.code, i.qty)], [('1', 1), (null, 1), ('2', 1)]);
      expect(find.text('חלב טרה כבר ברשימה'), findsOneWidget);
    });

    testWidgets('the only row left is missing: still shown, not "all in the cart"', (t) async {
      await open(t, items: 1);
      await t.longPress(find.text('חלב'));
      await t.pumpAndSettle();
      expect(find.text('חלב'), findsOneWidget);
      expect(find.text('הכל בעגלה'), findsNothing);
      expect(find.text('הרשימה ריקה'), findsNothing);
      expect(find.text('סיימתי'), findsOneWidget);
    });

    testWidgets('a screen reader has it as a named action', (t) async {
      final handle = t.ensureSemantics();
      await open(t);
      final node = t.getSemantics(find.bySemanticsLabel('חלב'));
      final id = CustomSemanticsAction.getIdentifier(const CustomSemanticsAction(label: notOnShelfText));
      expect(node.getSemanticsData().customSemanticsActionIds, contains(id));
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      node.owner!.performAction(node.id, SemanticsAction.customAction, id);
      await t.pumpAndSettle();
      expect(marked(), isTrue);
      handle.dispose();
    });

    testWidgets('ticking it anywhere clears the mark', (t) async {
      await open(t);
      await sl().setNote(milk().id, '3%');
      await sl().setNotOnShelf(milk().id, true);
      expect(marked(), isTrue);
      await sl().setDone(milk().id, true);
      expect(milk().note, '3%');
      await sl().setNotOnShelf(milk().id, true); // in the cart: nothing to mark
      expect(milk().note, '3%');
    });
  });
}
