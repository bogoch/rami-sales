import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/backup.dart';

void main() {
  test('round trip keeps types and skips per-install keys', () {
    final text = encodeBackup({
      'minPct': 35.0,
      'sort': 2,
      'swipeTipShown': true,
      'storeId': '23',
      'hiddenTags': ['club', 'insurance'],
      'watchlist': '[{"a":1}]',
      'notifiedDeals': '{"x":"y"}',
    }, DateTime(2026, 12, 19));
    final v = decodeBackup('גיבוי:\n$text\n');
    expect(v['minPct'], 35.0);
    expect(v['minPct'], isA<double>());
    expect(v['sort'], 2);
    expect(v['sort'], isA<int>());
    expect(v['swipeTipShown'], true);
    expect(v['storeId'], '23');
    expect(v['hiddenTags'], ['club', 'insurance']);
    expect(v.containsKey('notifiedDeals'), isFalse);
    expect(backupSummary(v), contains('1 מעקבים'));
  });

  test('rejects text that is not a backup', () {
    expect(() => decodeBackup('שלום'), throwsFormatException);
    expect(() => decodeBackup('{"a":1}'), throwsFormatException);
    expect(() => decodeBackup('{"app":"rami-sales-backup","prefs":{'), throwsFormatException);
  });
}
