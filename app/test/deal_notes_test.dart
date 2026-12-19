import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/logic.dart';
import 'package:rami_sales/models.dart';

Deal deal({double regular = 10, double promo = 7, double? min30, double buyQty = 1}) => Deal.fromJson({
      'id': 'x',
      'desc': 'd',
      'pct': (1 - promo / regular) * 100,
      'save': regular - promo,
      'buyQty': buyQty,
      'items': [
        {'code': '1', 'name': 'n', 'regular': regular, 'promo': promo, 'pct': 30, 'save': 3, 'min30': min30},
      ],
    });

void main() {
  test('a deal after a price raise is inflated', () {
    final d = deal(regular: 10, promo: 7.5, min30: 8); // 25% off today's price, 6% off last month's
    expect(d.inflated, isTrue);
    expect(d.realPct, closeTo(6.25, 0.01));
    expect(tagTexts(d), contains('מבצע מנופח'));
    expect(dealNotes(d).first.warn, isTrue);
  });

  test('a real discount is not inflated', () {
    expect(deal(min30: 9).inflated, isFalse); // 22% under last month's lowest price
    expect(deal().inflated, isFalse);
  });

  test('buy-N note shows what you really pay', () {
    final n = dealNotes(deal(regular: 10, promo: 7.5, buyQty: 2));
    expect(n.single.title, contains('7.50'));
    expect(n.single.body, contains('₪15'));
  });

  test('stock up when the deal ends before the next usual purchase', () {
    final now = DateTime(2026, 12, 19, 10);
    final d = Deal.fromJson({
      'id': 'x', 'desc': 'd', 'pct': 30, 'save': 3, 'end': '2026-12-22',
      'items': [
        {'code': '1', 'name': 'n', 'regular': 10, 'promo': 7, 'pct': 30, 'save': 3},
      ],
    });
    expect(stockUpNote(d, gapDays: 10, count: 4, now: now)?.title, 'כדאי להצטייד');
    expect(stockUpNote(d, gapDays: 2.5, count: 4, now: now), isNull); // bought before it ends anyway
    expect(stockUpNote(d, gapDays: 10, count: 1, now: now), isNull); // no rhythm yet
  });
}
