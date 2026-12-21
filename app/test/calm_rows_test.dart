import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';

void main() {
  test("the price files' \"unknown\" maker is not shown as a brand", () {
    Product p(String manuf) => Product('1', 'חלב', manuf, 6, 'l', 6, const [], null);
    expect(p('לא ידוע').brand, '');
    expect(p(' לא ידוע ').brand, '');
    expect(p('').brand, '');
    expect(p('תנובה').brand, 'תנובה');
  });
}
