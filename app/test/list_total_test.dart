import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/screens/list_screen.dart';

void main() {
  test('no prices at all: count headline, no ₪0', () {
    final l = totalBarLines(total: 0, saved: 0, unpriced: 7, count: 7, inCart: 0);
    expect(l.head, '7 פריטים');
    expect(l.head.contains('₪'), isFalse);
    expect(l.sub, 'עוד אין מחיר לפריטים');
  });

  test('one unpriced item', () {
    final l = totalBarLines(total: 0, saved: 0, unpriced: 1, count: 1, inCart: 0);
    expect(l.head, 'פריט אחד');
    expect(l.sub, 'עוד אין לו מחיר');
  });

  test('still loading prices says so', () {
    final l = totalBarLines(total: 0, saved: 0, unpriced: 3, count: 3, inCart: 0, loading: true);
    expect(l.sub, 'טוען מחירים…');
  });

  test('some priced: total stays, unpriced count noted once', () {
    final l = totalBarLines(total: 25.8, saved: 4, unpriced: 2, count: 5, inCart: 0);
    expect(l.head, startsWith('הערכה: ₪'));
    expect(l.sub, contains('5 פריטים'));
    expect(l.sum, 25.8);
    expect(l.savings, 'חוסכים ₪4');
    expect(l.missing, '2 פריטים בלי מחיר');
    expect(l.sub, isNot(contains('בלי מחיר')));
  });

  test('all priced: no unpriced note', () {
    final l = totalBarLines(total: 10, saved: 0, unpriced: 0, count: 2, inCart: 0);
    expect(l.sub, '2 פריטים');
    expect(l.missing, isNull);
    expect(l.savings, isNull);
  });

  test('what is in the cart is on the item line, one unpriced is said in words', () {
    final l = totalBarLines(total: 10, saved: 15.8, unpriced: 1, count: 10, inCart: 42.7);
    expect(l.sub, '10 פריטים · ₪42.70 בעגלה');
    expect(l.savings, 'חוסכים ₪15.80');
    expect(l.missing, 'פריט אחד בלי מחיר');
  });
}
