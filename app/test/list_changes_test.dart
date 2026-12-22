import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/list_changes.dart';
import 'package:rami_sales/not_on_shelf.dart';
import 'package:rami_sales/shopping.dart';

ListItem _i(String id, {String? name, bool done = false, int qty = 1, double? kg, String by = 'אמא', String note = ''}) =>
    ListItem(id: id, name: name ?? 'מוצר $id', done: done, qty: qty, kg: kg, by: by, note: note, ts: 1);

String? _say(List<ListItem> before, List<ListItem> after, {String me = 'אבא'}) =>
    changesText(listChanges(before, after), me: me);

void main() {
  test('nothing changed: nothing to say', () {
    expect(listChanges([_i('1')], [_i('1')]).isEmpty, isTrue);
    expect(_say([_i('1')], [_i('1')]), isNull);
  });

  test('one added row is named, with who added it', () {
    expect(_say([_i('1')], [_i('1'), _i('2', name: 'ביצים')]), 'נוסף לרשימה: ביצים · אמא');
    expect(_say([], [_i('2', name: 'ביצים', by: '')]), 'נוסף לרשימה: ביצים');
    expect(_say([], [_i('2', name: 'ביצים')], me: 'אמא'), 'נוסף לרשימה: ביצים'); // same name on both phones
  });

  test('several added rows are counted; the name only when one person added them all', () {
    expect(_say([], [_i('1'), _i('2'), _i('3')]), '3 פריטים נוספו לרשימה · אמא');
    expect(_say([], [_i('1'), _i('2', by: 'סבתא')]), '2 פריטים נוספו לרשימה');
  });

  test('a very long name keeps who added it in view', () {
    final t = _say([], [_i('1', name: 'א' * 90)])!;
    expect(t.length, lessThan(70));
    expect(t, endsWith('… · אמא'));
  });

  test('the same product added on both phones became one row: not news', () {
    expect(_say([_i('mine', name: 'חלב')], [_i('theirs', name: 'חלב')]), isNull);
  });

  test('ticked rows: one named, several counted', () {
    expect(_say([_i('1', name: 'חלב')], [_i('1', name: 'חלב', done: true)]), 'סומן בטלפון אחר: חלב');
    expect(_say([_i('1'), _i('2')], [_i('1', done: true), _i('2', done: true)]), '2 פריטים סומנו בטלפון אחר');
  });

  test('a changed quantity or weight says the new one', () {
    expect(_say([_i('1', name: 'חלב')], [_i('1', name: 'חלב', qty: 3)]), 'עודכן ברשימה: חלב \u2066×3\u2069');
    expect(_say([_i('1', name: 'בצל', kg: 1)], [_i('1', name: 'בצל', kg: 1.5)]), 'עודכן ברשימה: בצל, 1.5 ק״ג');
  });

  group('not on the shelf', () {
    final mark = markNotOnShelf('', DateTime.now());

    test('is said as it is: one named, several counted', () {
      expect(_say([_i('1', name: 'לחם')], [_i('1', name: 'לחם', note: mark)]), 'לא היה על המדף: לחם');
      expect(_say([_i('1'), _i('2')], [_i('1', note: mark), _i('2', note: mark)]), '2 פריטים לא היו על המדף');
      expect(_say([_i('1', name: 'לחם', note: 'פרוס')], [_i('1', name: 'לחם', note: markNotOnShelf('פרוס', DateTime.now()))]),
          'לא היה על המדף: לחם');
    });

    test('another change to a row marked earlier, or a mark of another day, is an ordinary update', () {
      expect(_say([_i('1', name: 'לחם', note: mark)], [_i('1', name: 'לחם', note: mark, qty: 2)]),
          'עודכן ברשימה: לחם \u2066×2\u2069');
      final old = markNotOnShelf('', DateTime.now().subtract(const Duration(days: 3)));
      expect(_say([_i('1', name: 'לחם')], [_i('1', name: 'לחם', note: old)]), 'עודכן ברשימה: לחם');
      expect(_say([_i('1', name: 'לחם', note: mark)], [_i('1', name: 'לחם')]), 'עודכן ברשימה: לחם'); // taken back
    });

    test('still said when more changed before anyone was told, unless the mark was taken back', () {
      final a = [_i('1', name: 'לחם')], b = [_i('1', name: 'לחם', note: mark)];
      String? told(ListItem last) => changesText(joinChanges(listChanges(a, b), listChanges(b, [last])));
      expect(told(_i('1', name: 'לחם', note: mark, qty: 2)), 'לא היה על המדף: לחם');
      expect(told(_i('1', name: 'לחם')), 'עודכן ברשימה: לחם');
      expect(told(_i('1', name: 'לחם', done: true)), 'סומן בטלפון אחר: לחם');
    });

    test('counts as one of many changes', () {
      expect(_say([_i('1'), _i('2'), _i('3')], [_i('1', done: true), _i('2', note: mark), _i('4')]),
          '4 שינויים ברשימה מטלפון אחר');
    });
  });

  test('taken back out of the cart, and removed', () {
    expect(_say([_i('1', name: 'חלב', done: true)], [_i('1', name: 'חלב')]), 'חזר לרשימה: חלב');
    expect(_say([_i('1', name: 'חלב'), _i('2')], [_i('2')]), 'הוסר בטלפון אחר: חלב');
  });

  test('"סיימתי" on the other phone is one sentence, however many rows it cleared', () {
    final before = [for (var k = 0; k < 20; k++) _i('$k', done: k < 15)];
    // meanwhile they also ticked and cleared 3 that were still open here
    expect(_say(before, before.sublist(18)), 'הקנייה הסתיימה בטלפון אחר');
    expect(_say([_i('1', done: true), _i('2')], [_i('2')]), 'הקנייה הסתיימה בטלפון אחר');
    expect(_say(before, [...before.sublist(15), _i('new', name: 'ביצים')]),
        'הקנייה הסתיימה בטלפון אחר\nנוסף לרשימה: ביצים · אמא');
  });

  test('one row deleted from a fuller cart is not the end of the trip', () {
    expect(_say([_i('1', done: true), _i('2', done: true)], [_i('2', done: true)]), isNull);
  });

  test('two kinds take two lines; more become one count', () {
    final before = [_i('1'), _i('2'), _i('3')];
    expect(_say(before, [_i('1', done: true), _i('2'), _i('3'), _i('4')]), 'נוסף לרשימה: מוצר 4 · אמא\nסומן בטלפון אחר: מוצר 1');
    expect(_say(before, [_i('1', done: true), _i('2', qty: 2), _i('4')]), '4 שינויים ברשימה מטלפון אחר');
  });

  test('two syncs told as one: each row by its last change', () {
    final a = [_i('1')], b = [_i('1'), _i('2')];
    ListChanges join(List<ListItem> c) => joinChanges(listChanges(a, b), listChanges(b, c));
    expect(changesText(join([_i('1'), _i('2', qty: 3)])), 'נוסף לרשימה: מוצר 2 · אמא');
    expect(changesText(join([_i('1'), _i('2', done: true)])), 'סומן בטלפון אחר: מוצר 2');
    expect(join([_i('1')]).isEmpty, isTrue); // added and removed again
    expect(changesText(join([_i('1'), _i('2'), _i('3')])), '2 פריטים נוספו לרשימה · אמא');
  });
}
