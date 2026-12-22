import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/search_rank.dart';

/// Real names from store 23, as (name, category, on promotion). Names are cut at 20 letters in the price files.
const _rows = [
  ('מרסי חלב 250 ג', '', true),
  ('אקוה שיני חלב50', '', true),
  ('ריבת חלב 400 גר מיה', 'spreads', true),
  ('חלב לקפה 800 מל', 'coffee_tea', false),
  ('חלב 3% טרה 2 ליטר', 'milk', false),
  ('חלב תנובה 3% שומן 1', 'milk', false),
  ('חלב תנובה 1% 1 לי', 'milk', true),
  ('משקה חלב וניל תנובה', 'milk', true),
  ('חלבה וניל 500 גרם', 'spreads', true),
  ('מולר פרוטאין משקה חל', 'yogurt', true),
  ('יוגורט יווני 6.5% חל', 'yogurt', false),
  ('גלידה וניל 2 ליט חל', 'ice_cream', false),
  ('מאגדת 3 מעדן קפוא חל', 'yogurt', false),
  ('אטריות ביצים דקות 40', 'rice_pasta', true),
  ('אטריות ביצים רחבות ל', 'rice_pasta', true),
  ('ביצי שוקולד חנוכיה ק', 'sweets', true),
  ('ביצים 12 יח גדול L', 'eggs', false),
  ('ביצים 30יח בינוני M', 'eggs', false),
  ('ביצי חופש 30יח L', 'eggs', false),
  ('עגבניה', 'vegetables', false),
  ('עגבניות שרי לובלו', 'vegetables', false),
  ('עגבניות מרוסקות 180', 'canned', true),
  ('עגבניות מרוסקות בצל', 'canned', true),
  ('עגבניות חתוכות פולפה', 'canned', false),
  ('פריניר רוטב עגבניות', 'sauces_spices', true),
  ('תפוח אדמה לבן ארוז', 'vegetables', true),
  ('בורקס תפוחי אדמה שלו', 'frozen_meals', true),
  ('קרקר עם שמן זית 125', '', true),
  ('טונה בשמן זית פתיחה', 'fish', true),
  ('שמן זית 500 מ"ל', 'oil', false),
  ('שמן קנולה 1 ליטר רמי', 'oil', true),
  ("קוטג' תנובה 5% שומן", 'cheese', false),
  ('750 שמפו קרטין', 'hygiene', false),
  ('הוואי שמפו + מרכך 2', 'hygiene', true),
];

void main() {
  final catalog = Catalog([
    for (final (i, r) in _rows.indexed)
      Product('${1000 + i}', r.$1, 'לא ידוע', 5, null, null, [if (r.$2.isNotEmpty) r.$2], r.$3 ? 'p' : null),
    Product('7290000000017', 'גבינה לבנה 5%', 'תנובה', 5, null, null, const ['cheese'], null),
  ]);
  List<String> names(String q, {int limit = 8, Set<String> bought = const {}}) =>
      [for (final p in catalog.search(q, limit: limit, bought: bought)) p.name];

  test('milk comes before chocolate, toothpaste and jam on promotion', () {
    final r = names('חלב');
    expect(r.take(3), ['חלב תנובה 1% 1 לי', 'חלב 3% טרה 2 ליטר', 'חלב תנובה 3% שומן 1']);
    expect(r[3], 'חלב לקפה 800 מל', reason: 'another category than most milk');
    expect(r[4], 'משקה חלב וניל תנובה', reason: 'a whole word further on, in the milk category');
  });

  test('eggs come before egg noodles and chocolate eggs', () {
    expect(names('ביצים').take(3), ['ביצים 12 יח גדול L', 'ביצים 30יח בינוני M', 'ביצי חופש 30יח L']);
    expect(names('ביצים')[3], 'ביצי שוקולד חנוכיה ק');
    expect(names('ביצה').take(2), ['ביצים 12 יח גדול L', 'ביצים 30יח בינוני M']);
  });

  test('a free-text item gets the category of what it means', () {
    String? cat(String q) => catalog.search(q, limit: 1).firstOrNull?.cats.firstOrNull;
    expect(cat('חלב'), 'milk');
    expect(cat('ביצים'), 'eggs');
    expect(cat('עגבניות'), 'vegetables');
    expect(cat('שמן'), 'oil');
  });

  test('singular and plural find each other, fresh tomatoes before the cans', () {
    expect(names('עגבניות').take(2), ['עגבניה', 'עגבניות שרי לובלו']);
    expect(names('עגבניה').take(2), ['עגבניה', 'עגבניות שרי לובלו']);
    expect(names('תפוחי אדמה').first, 'תפוח אדמה לבן ארוז');
  });

  test('two words: names that start with them, not ones that only contain them', () {
    expect(names('שמן זית').first, 'שמן זית 500 מ"ל');
    expect(names('שמן זית').last, 'טונה בשמן זית פתיחה');
    expect(names('תנובה חלב').first, 'חלב תנובה 1% 1 לי', reason: 'the order typed is not a must');
  });

  test('while typing: a name cut in the middle of a word is not that word', () {
    expect(names('חל').first, startsWith('חלב'));
    expect(names('ביצ').first, startsWith('ביצ'));
    for (final q in ['עג', 'עגב', 'עגבנ', 'עגבני']) {
      expect(names(q).first, 'עגבניה', reason: q);
    }
  });

  test('quote marks, a size in front, maker and barcode', () {
    expect(names("קוטג'"), names('קוטג'));
    expect(names('קוטג'), hasLength(1));
    expect(names('שמפו').first, '750 שמפו קרטין');
    expect(names('גבינה תנובה'), ['גבינה לבנה 5%']);
    expect(names('7290000000017'), ['גבינה לבנה 5%']);
    expect(names('  '), isEmpty);
    expect(names('שוקוגולגול'), isEmpty);
  });

  test('bought before goes first among equal matches, not above a better match', () {
    final code = {for (final p in catalog.products) p.name: p.code};
    expect(names('חלב', bought: {code['חלב תנובה 3% שומן 1']!}).first, 'חלב תנובה 3% שומן 1');
    expect(names('חלב', bought: {code['מרסי חלב 250 ג']!}).first, 'חלב תנובה 1% 1 לי');
  });

  test('promo-only keeps the same meaning', () {
    expect(catalog.search('חלב', onPromoOnly: true).first.name, 'חלב תנובה 1% 1 לי');
    expect(catalog.search('חלב', onPromoOnly: true, dealsById: const <String, Deal>{}), isEmpty);
  });

  test('words are split from digits and marks', () {
    expect(wordsOf('חלב מועשר3%, 1.5ל'), ['חלב', 'מועשר', '3%', '1.5', 'ל']);
    expect(wordsOf('ק"ג אחד-שניים'), ['קג', 'אחד', 'שניים']);
  });
}
