import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/watch.dart';

// Real product names from the branch 023 deals and catalog.
bool m(String query, String name) => textWatchMatches(query, name.toLowerCase());

void main() {
  test('wine watch skips words that only contain יין', () {
    expect(m('יין', 'יין אדום יבש 750 מל'), isTrue);
    expect(m('יין', 'מגוון יינות ב-25% הנחה'), isTrue);
    expect(m('יין', 'משחת שיניים סנסודיין ב־9.9'), isFalse);
    expect(m('יין', 'מארז תחתונים קלווין קליין ב־49.90'), isFalse);
    expect(m('יין', 'מארז מעיין 5 חלקים סיר + מחבת'), isFalse);
    expect(m('יין', 'סוללות אלקליין קרליין'), isFalse);
  });

  test('milk watch keeps milk, skips protein, halva and dairy chocolate', () {
    expect(m('חלב', 'חלב 3% 1 ליטר'), isTrue);
    expect(m('חלב', 'החלב החדש 750 מ ל 2ב20'), isTrue);
    expect(m('חלב', 'חטיף חלבון אול אין'), isFalse);
    expect(m('חלב', 'חלבה וניל 300 גרם'), isFalse);
    expect(m('חלב', 'שוקולד מריר חלבי 60%'), isFalse);
    expect(m('חלב', 'סחלב 130 גרם מיימונס'), isFalse);
    expect(m('חלב', 'גבינה לבנה מחלב עיזי'), isFalse);
  });

  test('plural and construct forms count', () {
    expect(m('גבינה', 'גבינה צהובה 28%'), isTrue);
    expect(m('גבינה', 'גבינת שמנת 25%'), isTrue);
    expect(m('גבינה', 'מיקס 4 גבינות מגורדות'), isTrue);
    expect(m('ביצים', 'ביצים L 12 יח'), isTrue);
    expect(m('ביצים', 'ביצי חופש 30יח L'), isTrue);
    expect(m('ביצים', '12ביצים'), isTrue);
    expect(m('תה', 'תה ויסוצקי'), isTrue);
    expect(m('תה', 'תות שדה'), isFalse);
    expect(m('מים', 'מים מינרליים'), isTrue);
    expect(m('מים', 'מי פה'), isFalse);
    expect(m('דג', 'אצבעות דגים'), isTrue);
  });

  test('prefixes ה/ו count, ב/ל do not', () {
    expect(m('אורז', 'משקה שקדים ואורז'), isTrue);
    expect(m('אורז', 'אורז פרסי 1 ק"ג'), isTrue);
    expect(m('שמן', 'שמן זית כתית 750 מל'), isTrue);
    expect(m('שמן', 'טונה בשמן זית'), isFalse);
    expect(m('קפה', 'החלב החדש מושלם לקפה'), isFalse);
    expect(m('קפה', 'קפה נמס 200 ג'), isTrue);
    expect(m('קפה', "נסקפה קפוצ'ינו קלאסי"), isTrue);
    expect(m('טונה', 'טונה בשמן זית 4*160'), isTrue);
  });

  test('multi-word watches need every word as a word', () {
    expect(m('יין אדום', 'יין אדום יבש'), isTrue);
    expect(m('יין אדום', 'סנסודיין אדום'), isFalse);
    expect(m('גבינה צהובה', 'גבינה צהובה עמק 28%'), isTrue);
    expect(m('חלב 3%', 'חלב 3% 1 ליטר'), isTrue);
    expect(m('חלב 3%', 'חלב מועשר3%'), isTrue);
    expect(m('חלב 3%', 'חלב 13%'), isFalse);
    expect(m('חלב 3%', 'יוגורט חלבון 3%'), isFalse);
  });

  test('latin words match whole words, case-insensitive', () {
    expect(m('Coca', 'COCA COLA 1.5L'), isTrue);
    expect(m('cola', 'cocacola'), isFalse);
  });

  test('WatchItem: text uses word match, product still by barcode', () {
    final d = Deal.fromJson({
      'id': '1',
      'desc': 'סנסודיין 2 ב־30',
      'pct': 20,
      'items': [
        {'code': '7290000000001', 'name': 'סנסודיין רגיל 75מל', 'regular': 20, 'promo': 15},
      ],
    });
    expect(const WatchItem('text', 'יין', 'יין').matches(d), isFalse);
    expect(const WatchItem('text', 'סנסודיין', 'סנסודיין').matches(d), isTrue);
    expect(const WatchItem('product', '7290000000001', 'x').matches(d), isTrue);
    expect(const WatchItem('product', '7290000000002', 'x').matches(d), isFalse);
  });
}
