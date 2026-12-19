import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/background.dart';
import 'package:rami_sales/models.dart';

DealItem item(double save) =>
    DealItem.fromJson({'code': '1', 'name': 'n', 'regular': 10, 'promo': 10 - save, 'pct': save * 10, 'save': save});
Deal deal(String desc) => Deal.fromJson({
      'id': desc,
      'desc': desc,
      'pct': 40,
      'save': 4,
      'items': [
        {'code': '1', 'name': 'n', 'regular': 10, 'promo': 6, 'pct': 40, 'save': 4},
      ],
    });

void main() {
  test('list items on deal lead, with the saving', () {
    final t = weeklySummaryText(
        onDeal: [(name: 'חלב', qty: 2, item: item(1.3)), (name: 'קפה', qty: 1, item: item(7))], newThisWeek: [deal('במבה')])!;
    expect(t.title, contains('2 פריטים מהרשימה במבצע'));
    expect(t.title, contains('9.60'));
    expect(t.body, contains('חלב · קפה'));
    expect(t.body, contains('במבה'));
  });

  test('nothing to say: no notification', () {
    expect(weeklySummaryText(onDeal: const [], newThisWeek: [deal('a'), deal('b')]), isNull);
    expect(weeklySummaryText(onDeal: const [], newThisWeek: [deal('a'), deal('b'), deal('c')])!.title,
        '3 מבצעים טובים חדשים השבוע');
  });

  test('products they usually buy that are on deal, when nothing on the list is', () {
    final t = weeklySummaryText(onDeal: const [], newThisWeek: const [], usual: [(name: 'במבה', item: item(4))])!;
    expect(t.title, 'מוצר אחד שאתם קונים במבצע השבוע');
    expect(t.body, contains('במבה 40%'));
  });
}
