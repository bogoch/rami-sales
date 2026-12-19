import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/recipes.dart';

void main() {
  test('parses ingredient lines with quantities', () {
    final r = parseIngredients('6 ביצים\n• עגבניות\nפלפל אדום 2\n\nרסק עגבניות, בצל');
    expect(r.map((i) => (i.name, i.qty)), [('ביצים', 6), ('עגבניות', 1), ('פלפל אדום', 2), ('רסק עגבניות', 1), ('בצל', 1)]);
  });

  test('a number inside the name is kept', () {
    expect(parseIngredients('חלב 3%').single.name, 'חלב 3%');
  });
}
