import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/screens/list_screen.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fixing the text of a free-text row, without making it another row.
ListItem _i({String name = 'קוטגג', int qty = 2, String? code, String note = '3%', bool done = false, String? extra}) =>
    ListItem.fromJson({
      'id': 'a', 'name': name, 'code': code, 'qty': qty, 'done': done, 'by': 'אמא', 'ts': 1000, 'note': note, 'added': 900, //
      if (extra != null) 'new': extra,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ShoppingList sl() => ShoppingList.instance;

  Future<void> start(ListItem i) async {
    SharedPreferences.setMockInitialValues({
      'shoppingList': jsonEncode([i.toJson()])
    });
    await sl().load();
  }

  test('only the name changes, and it is saved', () async {
    await start(_i(extra: 'x'));
    await sl().rename('a', '  קוטג\u200f ');
    final want = {..._i(extra: 'x').toJson(), 'name': 'קוטג'};
    expect(sl().items.single.toJson(), want);
    await sl().load();
    expect(sl().items.single.toJson(), want);
  });

  test('an empty name, or a product, changes nothing', () async {
    await start(_i());
    await sl().rename('a', '  ');
    expect(sl().items.single.name, 'קוטגג');
    await start(_i(code: '1'));
    await sl().rename('a', 'קוטג');
    expect(sl().items.single.name, 'קוטגג');
  });

  test('the merge carries the new name, beside what the partner changed', () {
    final base = [_i()], mine = [_i(name: 'קוטג')];
    final m = mergeLists(base, mine, [_i(qty: 5, note: 'תנובה')]).single;
    expect((m.id, m.name, m.qty, m.note, m.by), ('a', 'קוטג', 5, 'תנובה', 'אמא'));
    // renamed there, changed here
    final n = mergeLists(base, [_i(qty: 5)], [_i(name: 'קוטג')]).single;
    expect((n.id, n.name, n.qty), ('a', 'קוטג', 5));
    // bought there meanwhile: one row, in the cart, with the right name
    final b = mergeLists(base, mine, [_i(done: true)]).single;
    expect((b.name, b.done), ('קוטג', true));
  });

  test('renamed here while the partner chose a product for it: the product keeps its own name', () {
    final m = mergeLists([_i()], [_i(name: 'קוטג')], [_i(name: 'קוטג׳ תנובה 5%', code: '7')]).single;
    expect((m.name, m.code), ('קוטג׳ תנובה 5%', '7'));
    // and the other way around
    final n = mergeLists([_i()], [_i(name: 'קוטג׳ תנובה 5%', code: '7')], [_i(name: 'קוטג')]).single;
    expect((n.name, n.code), ('קוטג׳ תנובה 5%', '7'));
  });

  test('a pinned text gets the new name in its pin too, once', () async {
    await start(_i());
    await sl().toggleStaple('חלב', null);
    await sl().toggleStaple('קוטגג', null);
    await sl().rename('a', 'קוטג');
    expect([for (final s in sl().staples) s.name], ['חלב', 'קוטג']);
    await sl().load();
    expect([for (final s in sl().staples) s.name], ['חלב', 'קוטג']);
    await sl().rename('a', 'חלב');
    expect([for (final s in sl().staples) s.name], ['חלב']);
  });

  testWidgets('from the row\'s sheet', (t) => http.runWithClient(() async {
        await start(_i());
        await t.pumpWidget(MaterialApp(
          home: Directionality(
              textDirection: TextDirection.rtl, child: ListScreen(settings: Settings(), api: Api(), file: null)),
        ));
        await t.pump();
        Future<void> settle() async {
          await t.pump();
          await t.pump(const Duration(seconds: 1));
        }

        await t.longPress(find.text('קוטגג'));
        await settle();
        await t.tap(find.byTooltip('שינוי השם'));
        await settle();
        final field = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
        expect(t.widget<TextField>(field).controller!.text, 'קוטגג');
        await t.enterText(field, 'קוטג');
        await t.tap(find.text('שמור'));
        await settle();
        expect(find.text('קוטג'), findsNWidgets(2)); // the sheet, and the row behind it
        expect(find.text('קוטגג'), findsNothing);
        expect(sl().items.single.name, 'קוטג');
      }, () => MockClient((_) async => http.Response('', 404))));

  testWidgets('a product has no rename', (t) => http.runWithClient(() async {
        await start(_i(code: '1'));
        await t.pumpWidget(MaterialApp(home: ListScreen(settings: Settings(), api: Api(), file: null)));
        await t.pump();
        await t.longPress(find.text('קוטגג'));
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        expect(find.text('הוספת הערה').evaluate().length + find.text('3%').evaluate().length, greaterThan(1));
        expect(find.byTooltip('שינוי השם'), findsNothing);
      }, () => MockClient((_) async => http.Response('', 404))));
}
