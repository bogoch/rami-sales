import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/backup.dart';
import 'package:rami_sales/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('restoring a backup from before the newMember default hides newMember again', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Settings();
    await s.load(); // first launch of the new build
    expect(s.hiddenTags, {'insurance', 'newMember'});

    final old = encodeBackup(
        {'hiddenTags': ['insurance', 'club'], 'insuranceDefaultApplied': true, 'storeId': '23'}, DateTime(2026, 12, 1));
    await restoreBackup(decodeBackup(old), s);
    expect(s.hiddenTags, {'insurance', 'club', 'newMember'});
    final p = await SharedPreferences.getInstance();
    expect(p.getBool('newMemberDefaultApplied'), true);
  });

  test('a backup that has the flag keeps the user choice (newMember shown, insurance shown)', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Settings();
    await s.load();

    final b = encodeBackup({
      'hiddenTags': <String>[],
      'insuranceDefaultApplied': true,
      'newMemberDefaultApplied': true,
    }, DateTime(2026, 12, 18));
    await restoreBackup(decodeBackup(b), s);
    expect(s.hiddenTags, isEmpty);
  });

  test('a backup without any flag gets both one-time defaults', () async {
    SharedPreferences.setMockInitialValues({'insuranceDefaultApplied': true, 'newMemberDefaultApplied': true});
    final s = Settings();
    await s.load();
    expect(s.hiddenTags, isEmpty);

    await restoreBackup(decodeBackup(encodeBackup({'hiddenTags': <String>[]}, DateTime(2026, 11, 1))), s);
    expect(s.hiddenTags, {'insurance', 'newMember'});
  });
}
