import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/models.dart';

Deal _deal(String id, String code, {List<String> tags = const []}) => Deal.fromJson({
      'id': id,
      'desc': id,
      'pct': 20,
      'save': 1,
      'tags': tags,
      'items': [
        {'code': code, 'name': 'n', 'regular': 10, 'promo': 8, 'pct': 20, 'save': 2}
      ],
    });

void main() {
  // "חלב דל" (shortest name) points at a deal that ended; "חלב טרי" is on a live deal the row doesn't mention;
  // "חלב עמיד" points at a live coupon the user hides.
  final ended = Product('1', 'חלב דל', 'm', 6, null, null, const [], 'gone');
  final liveNoRow = Product('2', 'חלב טרי', 'm', 7, null, null, const [], null);
  final hiddenCoupon = Product('3', 'חלב עמיד', 'm', 8, null, null, const [], 'cpn');
  final catalog = Catalog([ended, liveNoRow, hiddenCoupon]);
  final live = {'live': _deal('live', '2'), 'cpn': _deal('cpn', '3', tags: ['coupon'])};

  test('promo-only keeps products with a live deal, not ones whose row points at an ended or hidden deal', () {
    final r = catalog.search('חלב', onPromoOnly: true, dealsById: live, skipTags: {'coupon'});
    expect(r.map((p) => p.code), ['2']);
  });

  test('products on a live deal sort first', () {
    final r = catalog.search('חלב', dealsById: live, skipTags: {'coupon'});
    expect(r.map((p) => p.code), ['2', '1', '3']);
  });

  test('without deals it still goes by the catalog row', () {
    expect(catalog.search('חלב', onPromoOnly: true).map((p) => p.code), ['1', '3']);
  });

  test('results follow a new deals map', () {
    expect(catalog.search('חלב', onPromoOnly: true, dealsById: live).map((p) => p.code), ['2', '3']);
    expect(catalog.search('חלב', onPromoOnly: true, dealsById: <String, Deal>{}).map((p) => p.code), isEmpty);
  });
}
