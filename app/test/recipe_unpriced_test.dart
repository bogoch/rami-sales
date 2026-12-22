import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/recipes.dart';
import 'package:rami_sales/screens/budget_recipes.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('a recipe total says how many ingredients it could not price', (t) async {
    SharedPreferences.setMockInitialValues({});
    await ShoppingList.instance.load();
    await Recipes.instance.load();
    await Recipes.instance.upsert(
        Recipe('r1', 'שקשוקה', const [Ingredient('עגבניה'), Ingredient('כמון'), Ingredient('חריסה')]));
    final catalog = Catalog([Product('1', 'עגבניה', '', 7.9, 'kg', null, ['vegetables'], null, null, null, true)]);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showRecipesSheet(context, catalog: catalog, dealsById: const {}, skip: const {}),
            child: const Text('פתח'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('פתח'));
    await t.pumpAndSettle();
    expect(find.textContaining('בערך\u00A0₪7.90 · 2\u00A0בלי\u00A0מחיר'), findsOneWidget);
  });
}
