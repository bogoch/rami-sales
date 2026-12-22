import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sl = ShoppingList.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await sl.load();
  });

  Future<String> add(String code, double kg) async {
    await sl.addItem('מוצר $code', code: code);
    final id = sl.items.firstWhere((i) => i.code == code).id;
    await sl.setKg(id, kg);
    return id;
  }

  test('a weighed product replaced by a pack is one pack, not half of one', () async {
    final id = await add('1', 0.5);
    await sl.replaceItem(id, 'אריזה', '2', weighted: false);
    expect(sl.items.single.kg, isNull);
    expect(sl.items.single.amount, 1);
  });

  test('replaced by another weighed product: the weight stays', () async {
    final id = await add('1', 0.5);
    await sl.replaceItem(id, 'גבינה אחרת', '2', weighted: true);
    expect(sl.items.single.kg, 0.5);
  });

  test('merging into a weighed row that is already there adds the weights', () async {
    await add('2', 1.5);
    final id = await add('1', 0.5);
    await sl.replaceItem(id, 'מוצר 2', '2', weighted: true);
    expect(sl.items.single.amount, 2);
  });

  test('merging a weighed row into a pack that is already there adds one pack', () async {
    await sl.addItem('אריזה', code: '2');
    final id = await add('1', 0.5);
    await sl.replaceItem(id, 'אריזה', '2', weighted: false);
    expect(sl.items.single.amount, 2);
    expect(sl.items.single.kg, isNull);
  });

  test('merging into a pack row that still carries an old weight counts packs', () async {
    await add('2', 0.5); // saved by a version that kept the weight on a pack
    await sl.addItem('מוצר 1', code: '1');
    final id = sl.items.firstWhere((i) => i.code == '1').id;
    await sl.replaceItem(id, 'מוצר 2', '2', weighted: false);
    expect(sl.items.single.kg, isNull);
    expect(sl.items.single.amount, 2);
  });
}
