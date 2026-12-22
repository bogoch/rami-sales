import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/recipes.dart';
import 'package:rami_sales/screens/budget_recipes.dart';

void main() {
  Product p(String code, String name, double price, String? cat, {bool kg = false}) =>
      Product(code, name, '', price, 'kg', null, [if (cat != null) cat], null, null, null, kg);
  final catalog = Catalog([
    p('1', 'קינמון טחון', 59, 'sauces_spices', kg: true),
    p('2', 'קינמון טחון רמי לוי', 8.9, 'sauces_spices'),
    p('3', 'שקדים מולבנים משקל', 90, 'snacks', kg: true),
    p('4', 'משקה שקדים 1 ליטר', 12, 'plant_milk'),
    p('5', 'עגבניה', 7.9, 'vegetables', kg: true),
  ]);
  double? price(Ingredient i) => priceIngredient(i, catalog, const {}, const {})?.price;

  test('a spice typed as text is priced by a pack, not by a whole kilo', () {
    expect(price(const Ingredient('קינמון')), 8.9);
  });
  test('only sold by weight: no price rather than a kilo or another product', () {
    expect(price(const Ingredient('שקדים')), isNull);
  });
  test('vegetables keep the price per kg, and a chosen product keeps its own price', () {
    expect(price(const Ingredient('עגבניות')), 7.9);
    expect(price(const Ingredient('קינמון', code: '1')), 59);
  });
}
