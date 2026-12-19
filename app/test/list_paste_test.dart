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
}
