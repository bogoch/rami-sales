import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('hidden deals that ended are forgotten, but an empty deals file forgets nothing', () async {
    SharedPreferences.setMockInitialValues({'hiddenDeals': ['a', 'b']});
    final s = Settings();
    await s.load();
    s.pruneHiddenDeals(const []);
    expect(s.hiddenDeals, {'a', 'b'});
    s.pruneHiddenDeals(['a', 'c']);
    expect(s.hiddenDeals, {'a'});
  });
}
