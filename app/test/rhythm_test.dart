import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/shopping.dart';

void main() {
  test('due once the usual gap has passed', () {
    final now = DateTime(2026, 12, 19);
    final last = now.subtract(const Duration(days: 9)).millisecondsSinceEpoch;
    expect(Staple('חלב', '1', 5, last, 10).dueRatio(now), closeTo(0.9, 0.01));
    expect(Staple('חלב', '1', 2, last, 10).dueRatio(now), isNull, reason: 'too few purchases to know');
    expect(Staple('חלב', '1', 5, last, 1).dueRatio(now), isNull, reason: 'daily items are noise');
    final round = Staple.fromJson(Staple('חלב', '1', 5, last, 10).toJson());
    expect(round.gap, 10);
    expect(round.last, last);
  });
}
