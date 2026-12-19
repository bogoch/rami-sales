import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/list_paste.dart';

void main() {
  test('commas, lines, bullets and quantities', () {
    final r = parsePastedList('חלב, ביצים\n- 2 לחם\n• עגבניות x3\n1. במבה\n☐ קפה 2\n\nחלב');
    expect(r.map((e) => '${e.name}:${e.qty}').toList(), ['חלב:2', 'ביצים:1', 'לחם:2', 'עגבניות:3', 'במבה:1', 'קפה:2']);
  });

  test('numbers that are part of the product stay', () {
    final r = parsePastedList('חלב 3%\n1 ליטר מיץ\nשמנת 32%');
    expect(r.map((e) => '${e.name}:${e.qty}').toList(), ['חלב 3%:1', '1 ליטר מיץ:1', 'שמנת 32%:1']);
  });

  test('sizes at the end of a name are not quantities', () {
    final r = parsePastedList('יוגורט 200\nקוטג 250\nקולה 1.5\n1.5 ספרייט\nלחםx2');
    expect(r.map((e) => '${e.name}:${e.qty}').toList(),
        ['יוגורט 200:1', 'קוטג 250:1', 'קולה 1.5:1', '1.5 ספרייט:1', 'לחם:2']);
  });
}
