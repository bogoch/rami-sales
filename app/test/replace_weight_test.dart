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

  group('undo of a replacement', () {
    ListItem copy(ListItem i) => ListItem.fromJson(i.toJson());
    Future<ListItem> undo(ListItem row, {required bool weighted, void Function(ListItem row)? partner}) async {
      SharedPreferences.setMockInitialValues({});
      final sl = ShoppingList()..items = [row];
      final before = copy(row);
      final replaced = sl.replaceItem(row.id, 'מוצר 2', '2', weighted: weighted);
      final after = copy(row); // as store mode does, before the saving is done
      await replaced;
      expect(after.code, '2');
      partner?.call(sl.items.single);
      await sl.undoReplace(before, after);
      return sl.items.single;
    }

    ListItem milk({double? kg}) =>
        ListItem(id: 'a', name: 'מוצר 1', code: '1', qty: 2, kg: kg, note: '3% · לא היה על המדף 22.12', ts: 1000);

    test('nothing changed since: the row is as it was', () async {
      for (final kg in [null, 0.5]) {
        final i = await undo(milk(kg: kg), weighted: false);
        expect({...i.toJson()}..remove('ts'), {...milk(kg: kg).toJson()}..remove('ts'));
      }
    });

    test('a quantity the partner changed stays, and the note comes back', () async {
      final i = await undo(milk(), weighted: false, partner: (x) => x.qty = 5);
      expect((i.code, i.qty, i.note), ('1', 5, milk().note));
      final weighed = await undo(milk(kg: 0.5), weighted: false, partner: (x) => x.qty = 5);
      expect((weighed.code, weighed.qty, weighed.kg), ('1', 5, null));
    });

    test('a note the partner changed stays, and the quantity comes back', () async {
      final i = await undo(milk(kg: 0.5), weighted: false, partner: (x) => x.note = 'תנובה');
      expect((i.code, i.note, i.kg, i.qty), ('1', 'תנובה', 0.5, 2));
    });
  });
}
