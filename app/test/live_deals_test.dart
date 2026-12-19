import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/logic.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/settings.dart';

Deal deal(String id, {String? end, String? firstSeen}) => Deal.fromJson({
      'id': id,
      'desc': 'd',
      'pct': 40,
      'save': 4,
      if (end != null) 'end': end,
      if (firstSeen != null) 'firstSeen': firstSeen,
      'items': [
        {'code': '1', 'name': 'n', 'regular': 10, 'promo': 6, 'pct': 40, 'save': 4},
      ],
    });

void main() {
  final now = DateTime(2026, 12, 19, 10);

  test('a deal that ended yesterday is not live, one ending today still is', () {
    final all = [deal('old', end: '2026-12-18'), deal('today', end: '2026-12-19'), deal('open')];
    expect(liveDeals(all, now).map((d) => d.id), ['today', 'open']);
    expect(isExpired(all.first, now), isTrue);
  });

  test('expired deals never set a price', () {
    final all = [deal('old', end: '2026-12-18'), deal('today', end: '2026-12-19'), deal('open')];
    expect(liveDealsById(all, now).keys, ['today', 'open']);
    // ended yesterday: the product is back at its regular price, even when the catalog row still points at it
    final p = Product('1', 'n', '', 10, null, null, const [], 'old');
    final ended = liveDealsById([deal('old', end: '2026-12-18')], now);
    expect(effectivePrice(p, ended).price, 10);
    expect(effectivePrice(p, ended).deal, isNull);
    // ending today, late in the evening: still counts
    final lastDay = liveDealsById([deal('today', end: '2026-12-19')], DateTime(2026, 12, 19, 23, 30));
    expect(effectivePrice(p, lastDay).price, 6);
    // no end date: counts
    expect(effectivePrice(p, liveDealsById([deal('open')], now)).price, 6);
  });

  test('"new" compares the Israeli date of the build, not its UTC date', () {
    // the 00:23 build on Dec 20 in Israel is Dec 19 22:23 in UTC
    final file = DealsFile.fromJson({'store': '23', 'generated': '2026-12-20T00:23:00+02:00', 'deals': []});
    final yesterday = deal('a', firstSeen: '2026-12-19');
    expect(isNew(yesterday, file.generated), file.generated.timeZoneOffset.inHours == 2 ? isFalse : anything);
    expect(isNew(deal('b', firstSeen: '2026-12-20'), file.generated), file.generated.timeZoneOffset.inHours == 2 ? isTrue : anything);
  });

  test('smart threshold shows at least 25 deals', () {
    Deal d(int i, double pct) => Deal.fromJson({
          'id': '$i',
          'desc': 'd',
          'pct': pct,
          'save': 5,
          'items': [
            {'code': '$i', 'name': 'n', 'regular': 10, 'promo': 5, 'pct': pct, 'save': 5},
          ],
        });
    final all = [for (var i = 0; i < 100; i++) d(i, 10.0 + i * 0.5)]; // 10% .. 59.5%
    expect(suggestMinPct(all, Settings()), 45); // 30 deals at >= 45%, 20 at >= 50%
  });
}
