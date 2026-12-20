import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/alternatives.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/models.dart';

Product prod(String code, String name, double price, double? perUnit,
        {String unit = 'l', List<String> cats = const ['milk'], String? promo}) =>
    Product(code, name, '', price, unit, perUnit, cats, promo);

void main() {
  test('kindWord takes the first real word', () {
    expect(kindWord('חלב תנובה 3% 1 ליטר'), 'חלב');
    expect(kindWord('"במבה" אסם 80 גרם'), 'במבה');
    expect(kindWord('3 יוגורט'), isNull);
  });

  test('offers same-kind products that are cheaper per unit, best first', () {
    final milk = prod('1', 'חלב תנובה 3%', 7.0, 7.0);
    final cheap = prod('2', 'חלב טרה 3%', 6.0, 6.0);
    final cheaper = prod('3', 'חלב יטבתה 3% 2 ליטר', 11.0, 5.5);
    final almond = prod('4', 'חלב שקדים', 9.0, 4.0, cats: ['plant_milk']); // other category
    final kg = prod('5', 'חלב בקרטון', 3.0, 3.0, unit: 'kg'); // other unit
    final almostSame = prod('6', 'חלב מהדרין', 6.9, 6.9); // < 5% cheaper
    final c = Catalog([milk, cheap, cheaper, almond, kg, almostSame]);
    final alts = cheaperAlternatives(milk, c, const {});
    expect(alts.map((a) => a.product.code), ['3', '2']);
    expect(alts.first.pctCheaper, closeTo(21.4, 0.1));
  });

  test('uses the deal unit price, and skips deals with skipped tags', () {
    final a = prod('1', 'קפה עלית', 30, 150, unit: 'kg', cats: ['coffee']);
    final b = prod('2', 'קפה נמס', 30, 150, unit: 'kg', cats: ['coffee'], promo: 'p1');
    final deal = Deal.fromJson({
      'id': 'p1',
      'desc': 'קפה',
      'pct': 50,
      'save': 15,
      'tags': ['coupon'],
      'items': [
        {'code': '2', 'name': 'קפה נמס', 'regular': 30, 'promo': 15, 'pct': 50, 'save': 15, 'promoPU': 75},
      ],
    });
    final c = Catalog([a, b]);
    expect(cheaperAlternatives(a, c, {'p1': deal}).single.perUnit, 75);
    expect(cheaperAlternatives(a, c, {'p1': deal}, skipTags: {'coupon'}), isEmpty);
  });

  test('instant coffee is not replaced by Turkish or black coffee (types come from the catalog)', () {
    Product c(String code, String name, String manuf, double pu) =>
        Product(code, name, manuf, pu / 5, 'kg', pu, const ['coffee_tea'], null);
    final tasters = c('1', 'קפה נמס מיובש טסטרס', 'אסם', 179.5);
    final cat = Catalog([
      tasters,
      c('2', 'קפה שחור אחלן 150 ג', 'לא ידוע', 99.3), // black: no type word, so not instant
      c('3', 'קפה טורקי וואקום 1קג', 'עלית', 59.9),
      c('4', 'קפה טורקי 200גר', 'שטראוס', 69.5),
      c('5', 'קפה נמס מגורען רד מאג', 'אסם', 94.5),
      c('6', 'קפה נמס 200 גרם עלית', 'עלית', 124.5), // "עלית" is a maker's name, never a type
      c('7', 'קפה נחלה 250 ג', 'סוגת', 87.6),
    ]);
    expect(cheaperAlternatives(tasters, cat, const {}).map((a) => a.product.code), ['5', '6']);
    // Turkish stays with Turkish, untyped ground coffee with untyped
    expect(cheaperAlternatives(cat.byCode['4']!, cat, const {}).map((a) => a.product.code), ['3']);
    expect(cheaperAlternatives(cat.byCode['7']!, cat, const {}).map((a) => a.product.code), isEmpty);
  });

  test('a word right after the kind in two products is a type too (sesame oil is not corn oil)', () {
    Product o(String code, String name, double pu) => Product(code, name, 'לא ידוע', pu, 'l', pu, const ['oil'], null);
    final sesame = o('1', 'שמן שומשום 150 מל', 80);
    final cat = Catalog(
        [sesame, o('2', 'שמן שומשום טהור 370', 50), o('3', 'שמן תירס 1 ליטר', 10), o('4', 'שמן תירס 3 ליטר', 9)]);
    expect(cheaperAlternatives(sesame, cat, const {}).map((a) => a.product.code), ['2']);
  });

  test('departments sort in store order with unknown last', () {
    expect(departmentRank('פירות וירקות') < departmentRank('קפואים'), isTrue);
    expect(departmentRank(otherDepartment), departmentOrder.length);
  });

  test('deals matching free text', () {
    Deal d(String id, String desc, double pct, [List<String> tags = const []]) => Deal.fromJson({
          'id': id,
          'desc': desc,
          'pct': pct,
          'save': 3,
          'tags': tags,
          'items': [
            {'code': id, 'name': desc, 'regular': 10, 'promo': 7, 'pct': pct, 'save': 3},
          ],
        });
    final deals = [
      d('a', 'חלב תנובה', 20),
      d('b', 'חלב טרה', 35),
      d('c', 'לחם', 40),
      d('d', 'חלב', 50, ['complex'])
    ];
    expect(dealsMatchingText('חלב', deals).map((x) => x.id), ['b', 'a']);
  });

  test('free-text deals skip inflated ones when the user hides them', () {
    // regular went 7.2 -> 10 this month, promo 7: only ~3% under the month's low
    final inflated = Deal.fromJson({
      'id': 'x',
      'desc': 'חלב עמק',
      'pct': 30,
      'save': 3,
      'items': [
        {'code': 'x', 'name': 'חלב עמק', 'regular': 10, 'promo': 7, 'pct': 30, 'save': 3, 'min30': 7.2},
      ],
    });
    expect(inflated.inflated, isTrue);
    expect(dealsMatchingText('חלב', [inflated]).length, 1);
    expect(dealsMatchingText('חלב', [inflated], hiddenTags: {'inflated'}), isEmpty);
  });

  group('free-text deals match whole words and prefer the product itself', () {
    Deal d(String id, String desc, List<String> names, [double pct = 30]) => Deal.fromJson({
          'id': id,
          'desc': desc,
          'pct': pct,
          'save': 3,
          'items': [
            for (final n in names) {'code': '$id$n', 'name': n, 'regular': 10, 'promo': 7, 'pct': pct, 'save': 3},
          ],
        });
    final deals = [
      d('milk', 'קופון חלב תנובה קרטון 1לי ב1שח', ['חלב תנובה 3% שומן 1', 'חלב תנובה 1% 1 לי'], 20),
      d('choc', 'מטבעות שוקולד חלב צוקטה 32 גרם', ['מטבעות שוקולד 32.4 ג'], 45),
      d('amic', 'אמיצלי 150-187 גרם ב9.90', ["אמיצ'לי אגוז 150 גרם", "אמיצ'לי חלב 150גרם"], 47),
      d('jam', 'ריבת חלב מיה 9.90', ['ריבת חלב 400 גר מיה'], 23),
      d('prot', 'יוגורט פרו', ['דנונה פרו 20ג חלבון'], 60),
      d('noodle', 'אטריות ביצים 400 גרם 2ב10', ['אטריות ביצים רחבות 4'], 38),
      d('tuna', 'טונה שלישייה בשמן זית', ['טונה בשמן זית פתיחה'], 47),
      d('oil', 'שמן קנולה 1לי ב2.90', ['שמן קנולה 1 ליטר רמי'], 67),
      d('olive', 'שמן זית 750 מל רמי לוי', ['שמן זית כתית מעולה'], 40),
      d('sauce', 'רוטב עגבניות להכנת', ['רוטב עגבניות להכנת ב'], 41),
      d('tom', 'עגבניות חתוכות שלישייה', ['עגבניות חתוכות דק'], 41),
      d('bamba', 'קופון במבה מארז', ['במבה חטיף בוטנים אסם'], 94),
      d('osem', 'מארזי חטיפי אסם 2ב22', ['מארז במבה חטיף בוטני', 'ביסלי גריל'], 31),
      d('cheese', 'חלומי צוריאל', ['גבינת חלומי מחלב בקר'], 59),
      d('yellow', 'צהובה מגורדת 500 גרם טרה', ['נעם גבינה צהובה מגורדת'], 13),
      d('mix', 'מוצרים ב25% הנחה', ['גבינה לבנה 5%', 'חטיף בטעם גבינה צהובה'], 25),
      d('emek', 'גבינה צהובה עמק 200 גר', ['גבינה צהובה עמק'], 10),
      d('wings', 'כנפיים עוף טרי ב7.90', ['כנפיים עוף טרי'], 30),
      d('chicken', 'עוף טוב שלם', ['עוף שלם טרי'], 20),
      d('soup', 'מרק בטעם עוף זך', ['מרק עדיף זך טעם עוף'], 44),
      d('choccut', 'פרוסות שוקולד חלב', ['פרוסות שוקולד חלב'], 70),
      d('coffee', 'קפסולות קפה סטארבקס', ['קפסולות סטארבקס קולומביה'], 28),
      d('nes', 'נסקפה טסטרס צ׳ויס', ['נסקפה טסטרס צ׳ויס 200 גר'], 50),
    ];
    List<String> ids(String text) => dealsMatchingText(text, deals, limit: 99).map((x) => x.id).toList();

    test('milk gets milk, not chocolate, milk jam or protein', () => expect(ids('חלב'), ['milk']));
    test('eggs do not get egg noodles', () => expect(ids('ביצים'), isEmpty));
    test('oil gets oil, not tuna in oil', () => expect(ids('שמן'), ['oil', 'olive']));
    test('tomatoes get tomatoes, not tomato sauce', () => expect(ids('עגבניות'), ['tom']));
    test('lead-in words are skipped', () {
      expect(ids('במבה'), ['bamba', 'osem']);
      expect(ids('קפה'), ['nes', 'coffee']); // נסקפה is coffee, as in watch alerts
    });
    test('construct form counts', () => expect(ids('גבינה'), ['cheese', 'mix', 'emek']));
    test('two words must sit in one product name; names that start with them come first', () {
      expect(ids('גבינה צהובה'), ['emek', 'mix', 'yellow']);
      expect(ids('שמן זית'), ['olive']); // "בשמן" in the tuna is not the word שמן
    });
    test('a cut of the item counts, after names that start with it', () {
      expect(ids('עוף'), ['chicken', 'wings']); // not the soup "בטעם עוף"
      expect(ids('חלב'), ['milk']); // "פרוסות שוקולד חלב": חלב is not the second word
    });
    test('pasted counts are ignored', () => expect(ids('חלב 2'), ['milk']));
  });
}
