import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/not_on_shelf.dart';
import 'package:rami_sales/shopping.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Notes written by different features on the same row.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sl = ShoppingList.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await sl.load();
  });

  test('a remark pasted onto a row marked "not on the shelf" leaves with neither a comma nor the mark', () async {
    await sl.addItem('חלב');
    final id = sl.items.single.id;
    await sl.setNotOnShelf(id, true);
    sl.addLines([(name: 'חלב', code: null, qty: 1, kg: null, note: 'אם יש')]);
    expect(sl.items.single.note, startsWith('אם יש · $notOnShelfText'));
    await sl.setNotOnShelf(id, false);
    expect(sl.items.single.note, 'אם יש');
  });

  test('a second remark is added before the mark', () async {
    await sl.addItem('חלב');
    final id = sl.items.single.id;
    await sl.setNote(id, '3%');
    await sl.setNotOnShelf(id, true);
    sl.addLines([(name: 'חלב', code: null, qty: 1, kg: null, note: 'אם יש')]);
    await sl.setNotOnShelf(id, false);
    expect(sl.items.single.note, '3%, אם יש');
  });

  test('choosing a product that is already on the list keeps the remark of the free text', () async {
    await sl.addItem('חלב תנובה', code: '7');
    await sl.addItem('חלב');
    final id = sl.items.firstWhere((i) => i.code == null).id;
    await sl.setNote(id, '3% בלבד');
    await sl.replaceItem(id, 'חלב תנובה', '7', weighted: false);
    expect((sl.items.single.qty, sl.items.single.note), (2, '3% בלבד'));
  });
}
