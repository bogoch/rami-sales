import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/on_the_way.dart';
import 'package:rami_sales/shopping.dart';

void main() {
  test('asks, and says briefly what is on the list', () {
    expect(onTheWayText([]), 'אני בדרך לסופר, חסר משהו?');
    expect(
        onTheWayText([
          ListItem(id: 'a', name: 'חלב', note: '3%'),
          ListItem(id: 'b', name: 'ביצים', qty: 2),
          ListItem(id: 'c', name: 'עגבניות', kg: 1.5),
        ]),
        'אני בדרך לסופר, חסר משהו?\n\nכבר ברשימה: חלב, ביצים ×2, עגבניות 1.5 ק״ג');
  });

  test('a long list is cut with a count', () {
    final open = [for (var k = 1; k <= 14; k++) ListItem(id: '$k', name: 'מוצר $k')];
    expect(onTheWayText(open), endsWith('מוצר 11, מוצר 12 ועוד 2'));
    expect(onTheWayText(open.take(12).toList()), endsWith('מוצר 12'));
  });
}
