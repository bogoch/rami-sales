import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/screens/store_mode_screen.dart';
import 'package:rami_sales/shopping.dart';

Product _p(String code, String name) => Product(code, name, '', 10, null, null, const [], null);

void main() {
  final milk = _p('7290000000017', 'חלב 3%');
  final cola = _p('0049000000443', 'קולה');
  final catalog = Catalog([milk, cola]);
  Product? lookup(String c) => catalog.scanned(c);

  ListItem item(String id, String name, {String? code, bool done = false}) =>
      ListItem(id: id, name: name, code: code, done: done);

  test('open row with the barcode: tick it', () {
    final items = [item('a', 'לחם'), item('b', 'חלב 3%', code: milk.code)];
    final r = scanAction(milk.code, items, lookup: lookup);
    expect(r, isA<ScanTick>());
    expect((r as ScanTick).item.id, 'b');
  });

  test('matches with or without leading zeros (UPC-A vs EAN)', () {
    final items = [item('c', 'קולה', code: cola.code)];
    final r = scanAction('049000000443', items);
    expect((r as ScanTick).item.id, 'c');
  });

  test('matches through the catalog code when the row has the catalog form', () {
    final items = [item('c', 'קולה', code: '49000000443')];
    expect(scanAction('0049000000443', items, lookup: lookup), isA<ScanTick>());
  });

  test('prefers an open row over one already in the cart', () {
    final items = [item('x', 'חלב 3%', code: milk.code, done: true), item('y', 'חלב 3%', code: milk.code)];
    expect((scanAction(milk.code, items) as ScanTick).item.id, 'y');
  });

  test('already ticked: say so', () {
    final items = [item('b', 'חלב 3%', code: milk.code, done: true)];
    final r = scanAction(milk.code, items, lookup: lookup);
    expect(r, isA<ScanAlreadyInCart>());
    expect((r as ScanAlreadyInCart).item.id, 'b');
  });

  test('ticked a moment ago (still leaving) counts as in the cart', () {
    final items = [item('b', 'חלב 3%', code: milk.code)];
    expect(scanAction(milk.code, items, leaving: {'b'}), isA<ScanAlreadyInCart>());
  });

  test('not on the list but sold here: offer to add with the catalog name', () {
    final items = [item('a', 'חלב', code: null)]; // free text never matches by barcode
    final r = scanAction(milk.code, items, lookup: lookup);
    expect(r, isA<ScanAddNew>());
    expect((r as ScanAddNew).product.name, 'חלב 3%');
  });

  test('unknown barcode, or catalog not loaded', () {
    expect(scanAction('123456789', [item('a', 'לחם')], lookup: lookup), isA<ScanUnknown>());
    expect(scanAction(milk.code, const []), isA<ScanUnknown>());
  });

  test('sameBarcode', () {
    expect(sameBarcode('0123', '123'), isTrue);
    expect(sameBarcode('000', '0'), isFalse); // all zeros is not a barcode
    expect(sameBarcode('123', '1230'), isFalse);
  });
}
