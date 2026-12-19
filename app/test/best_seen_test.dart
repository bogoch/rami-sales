import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/backup.dart';
import 'package:rami_sales/best_seen.dart';
import 'package:rami_sales/models.dart';

Deal _deal(String id, String code, double promo, {double regular = 20, List<String> tags = const [], double buyQty = 1}) =>
    Deal.fromJson({
      'id': id,
      'desc': 'd',
      'pct': 10,
      'save': 1,
      'buyQty': buyQty,
      'tags': tags,
      'items': [
        {'code': code, 'name': 'n', 'regular': regular, 'promo': promo, 'pct': 10, 'save': 1},
      ],
    });

void main() {
  final d1 = DateTime(2026, 10, 1), d2 = DateTime(2026, 11, 5), d3 = DateTime(2026, 12, 19);

  group('update rule', () {
    test('a new product starts its memory', () {
      final m = updateBestSeen({}, {'1': 12.9}, d1);
      expect(m['1']!.price, 12.9);
      expect(m['1']!.day, d1);
      expect(m['1']!.since, d1);
    });

    test('a lower price replaces the best; a higher one keeps it and marks the product as seen', () {
      var m = updateBestSeen({}, {'1': 12.9}, d1);
      m = updateBestSeen(m, {'1': 9.9}, d2);
      expect((m['1']!.price, m['1']!.day, m['1']!.since), (9.9, d2, d1));
      m = updateBestSeen(m, {'1': 14.9}, d3);
      expect((m['1']!.price, m['1']!.day, m['1']!.since, m['1']!.last), (9.9, d2, d1, d3));
    });

    test('the same price again moves its day forward', () {
      var m = updateBestSeen({}, {'1': 9.9}, d1);
      m = updateBestSeen(m, {'1': 9.9}, d2);
      expect((m['1']!.day, m['1']!.since), (d2, d1));
    });

    test('an older saved file never rewrites newer memory', () {
      var m = updateBestSeen({}, {'1': 9.9}, d2);
      m = updateBestSeen(m, {'1': 5}, d1);
      expect(m['1']!.price, 9.9);
    });

    test('zero or broken prices are ignored', () {
      expect(updateBestSeen({}, {'1': 0}, d1), isEmpty);
    });

    test('past the cap, the products not seen for longest are dropped', () {
      var m = updateBestSeen({}, {'old': 5, 'mid': 5}, d1, cap: 3);
      m = updateBestSeen(m, {'mid': 6}, d2, cap: 3); // still seen
      m = updateBestSeen(m, {'a': 1, 'b': 2}, d3, cap: 3);
      expect(m.keys.toSet(), {'mid', 'a', 'b'});
    });
  });

  group('prices from the deals file', () {
    test('cheapest usable deal, skipping hidden tags and complex deals', () {
      final deals = {
        for (final d in [
          _deal('a', '1', 8, tags: ['insurance']),
          _deal('b', '1', 11),
          _deal('c', '1', 5, tags: ['complex']),
          _deal('e', '2', 7),
        ])
          d.id: d,
      };
      final p = dealPricesFor({'1', '2', '3'}, deals, skipTags: {'insurance'});
      expect(p, {'1': 11, '2': 7}); // '3' isn't on any deal: no price known from this file
    });

    test('a product only on hidden deals counts at its regular price', () {
      final deals = {'a': _deal('a', '1', 8, regular: 15, tags: ['coupon'])};
      expect(dealPricesFor({'1'}, deals, skipTags: {'coupon'}), {'1': 15});
    });
  });

  group('text', () {
    final best = BestSeen(24.9, d2, d1, d3, 29.9);

    test('dearer than the best: says when it was cheaper', () {
      expect(bestSeenText(best, 29.9, d3), 'הכי זול שראינו: ₪24.90 ב־5.11');
      expect(bestSeenText(best, 29.9, d3, perKg: true), 'הכי זול שראינו: ₪24.90 לק״ג ב־5.11');
    });

    test('as cheap as the best, with enough memory: the best since the memory began', () {
      expect(bestSeenText(best, 24.9, d3), 'המחיר הכי טוב שראינו מאז 1.10');
      expect(bestSeenText(best, 19.9, d3), 'המחיר הכי טוב שראינו מאז 1.10');
    });

    test('a few days of memory make no record claims', () {
      final young = BestSeen(9.9, DateTime(2026, 12, 10), DateTime(2026, 12, 10), d3, 12.9);
      expect(bestSeenText(young, 9.9, d3), isNull);
      expect(bestSeenText(young, 9.9, DateTime(2026, 12, 23)), isNull); // 13 days
      expect(bestSeenText(young, 9.9, DateTime(2026, 12, 24)), isNotNull); // 14 days
      // but a dearer price can still say when it was cheaper
      expect(bestSeenText(young, 12.9, d3), 'הכי זול שראינו: ₪9.90 ב־10.12');
    });

    test('a price that never moved makes no record claim, however long the memory', () {
      var m = updateBestSeen({}, {'1': 6.6}, d1);
      m = updateBestSeen(m, {'1': 6.6}, d2);
      expect(m['1']!.high, 6.6);
      expect(bestSeenText(m['1'], 6.6, d3), isNull);
      // once it was seen dearer, the same price is a real "best since"
      m = updateBestSeen(m, {'1': 7.2}, DateTime(2026, 12, 1));
      expect(m['1']!.high, 7.2);
      expect(bestSeenText(m['1'], 6.6, d3), 'המחיר הכי טוב שראינו מאז 1.10');
    });

    test('an entry stored without a high price counts as never moved', () {
      final b = BestSeen.fromJson({'p': 6.6, 'd': '2026-10-01', 's': '2026-10-01', 'l': '2026-12-18'});
      expect(bestSeenText(b, 6.6, d3), isNull);
    });

    test('cheaper only earlier today: nothing to say yet', () {
      expect(bestSeenText(BestSeen(9.9, d3, d1, d3), 12.9, d3), isNull);
    });

    test('no memory: nothing', () {
      expect(bestSeenText(null, 10, d3), isNull);
    });
  });

  test('codes to remember: watched first, then the most bought, up to the cap', () {
    final picked = pickBestSeenCodes(['w'], [(code: 'rare', n: 1), (code: 'often', n: 9), (code: 'mid', n: 4)], limit: 3);
    expect(picked, {'w', 'often', 'mid'});
  });

  group('storage and backup', () {
    test('round trip, skipping a broken entry', () {
      final m = updateBestSeen({}, {'1': 9.9}, d1);
      final raw = encodeBestSeen('23', m);
      final j = jsonDecode(raw) as Map<String, dynamic>;
      (j['m'] as Map<String, dynamic>)['bad'] = {'p': 'x'};
      final back = decodeBestSeen(jsonEncode(j));
      expect(back.store, '23');
      expect(back.items.keys, ['1']);
      expect(back.items['1']!.price, 9.9);
      expect(decodeBestSeen('{').items, isEmpty);
    });

    String backupWith(Map<String, Object> prefs) => jsonEncode({'app': 'rami-sales-backup', 'v': 1, 'prefs': prefs});

    test('backup keeps a good memory and rejects a broken one', () {
      final raw = encodeBestSeen('23', updateBestSeen({}, {'1': 9.9}, d1));
      final v = decodeBackup(encodeBackup({bestSeenKey: raw}, d3));
      expect(v[bestSeenKey], raw);
      expect(() => decodeBackup(backupWith({bestSeenKey: {'t': 's', 'v': '{"s":"23","m":{"1":{"p":-1}}}'}})),
          throwsFormatException);
      expect(() => decodeBackup(backupWith({bestSeenKey: {'t': 's', 'v': '[1]'}})), throwsFormatException);
    });
  });
}
