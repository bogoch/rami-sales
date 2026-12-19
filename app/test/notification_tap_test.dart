import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/background.dart';

void main() {
  test('list notifications open the list tab', () {
    expect(tabForPayload(payloadList), 2);
  });

  test('deals summary opens the deals tab', () {
    expect(tabForPayload(payloadDeals), 0);
  });

  test('watch and price-drop notifications open the watch tab', () {
    expect(tabForPayload(payloadWatch), 3);
  });

  test('old notifications without a payload still open the watch tab', () {
    expect(tabForPayload(null), 3);
    expect(tabForPayload('something-else'), 3);
  });
}
