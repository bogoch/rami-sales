import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/models.dart';

void main() {
  test('calendar days ignore the hour, so a 23-hour night still counts as a day', () {
    expect(calendarDays(DateTime(2027, 3, 26, 23, 30), DateTime(2027, 3, 27)), 1);
    expect(calendarDays(DateTime(2027, 3, 26), DateTime(2027, 3, 26, 22)), 0);
    expect(calendarDays(DateTime(2026, 12, 31, 8), DateTime(2027, 1, 2, 1)), 2);
  });

  test('a scanned UPC-A finds the EAN-13 with a leading zero, and back', () {
    final c = Catalog([
      Product('0012345678905', 'a', '', 1, null, null, const [], null),
      Product('7290000000001', 'b', '', 1, null, null, const [], null),
      Product('41789001234', 'c', '', 1, null, null, const [], null),
    ]);
    expect(c.scanned('012345678905')?.name, 'a');
    expect(c.scanned('7290000000001')?.name, 'b');
    expect(c.scanned('0041789001234')?.name, 'c');
    expect(c.scanned('999'), isNull);
  });
}
