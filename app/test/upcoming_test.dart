import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/background.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/upcoming.dart';

// Saturday 19.12.2026 at 20:00: tomorrow is Sunday (א׳), Tuesday (ג׳) is in 3 days
final now = DateTime(2026, 12, 19, 20);

Map<String, dynamic> dealJson(String id,
        {String start = '2026-12-20',
        String code = '1',
        double regular = 10,
        double promo = 6,
        double buyQty = 1,
        List<String> tags = const []}) =>
    {
      'id': id,
      'desc': 'מבצע $id',
      'start': start,
      'end': '2026-12-31',
      'pct': ((1 - promo / regular) * 100),
      'save': regular - promo,
      'buyQty': buyQty,
      'tags': tags,
      'cats': const [],
      'items': [
        {'code': code, 'name': 'מוצר $code', 'regular': regular, 'promo': promo, 'pct': 40, 'save': regular - promo},
      ],
    };

Deal deal(String id,
        {String start = '2026-12-20',
        String code = '1',
        double regular = 10,
        double promo = 6,
        double buyQty = 1,
        List<String> tags = const []}) =>
    Deal.fromJson(dealJson(id, start: start, code: code, regular: regular, promo: promo, buyQty: buyQty, tags: tags));

Map<String, dynamic> file(Object? upcoming) => {
      'store': '23',
      'generated': '2026-12-19T18:00:00+02:00',
      'deals': [dealJson('live', start: '2026-12-01')],
      if (upcoming != null) 'upcoming': upcoming,
    };

void main() {
  group('parsing', () {
    test('old files without "upcoming" parse with an empty list', () {
      final f = DealsFile.fromJson(file(null));
      expect(f.deals, hasLength(1));
      expect(f.upcoming, isEmpty);
    });

    test('upcoming deals parse like deals, with their start date', () {
      final f = DealsFile.fromJson(file([dealJson('u1'), dealJson('u2', start: '2026-12-22')]));
      expect(f.upcoming.map((d) => d.id), ['u1', 'u2']);
      expect(f.upcoming.first.start, DateTime(2026, 12, 20));
      expect(f.upcoming.first.best.promo, 6);
    });

    test('a broken or start-less entry is skipped, the rest of the file still loads', () {
      final noStart = dealJson('x')..remove('start');
      final f = DealsFile.fromJson(file([
        {'id': 'bad'},
        'junk',
        noStart,
        dealJson('ok')
      ]));
      expect(f.upcoming.map((d) => d.id), ['ok']);
      expect(DealsFile.fromJson(file('not a list')).upcoming, isEmpty);
    });
  });

  group('pending', () {
    test('only promos starting 1-3 days from now, plain price deals, not hidden types', () {
      final list = pendingUpcoming([
        deal('tomorrow'),
        deal('tue', start: '2026-12-22'),
        deal('too far', start: '2026-12-24'),
        deal('started', start: '2026-12-19'), // an old saved file: it's in today's deals by now
        deal('gift', tags: ['gift', 'complex']),
        deal('coupon', tags: ['coupon']),
      ], now: now, skipTags: {'coupon'});
      expect(list.map((d) => d.id), ['tomorrow', 'tue']);
    });
  });

  group('better upcoming deal', () {
    final pending = [deal('a', promo: 6), deal('b', start: '2026-12-21', promo: 5.5), deal('c', code: '2', promo: 1)];

    test('the cheapest upcoming price for the barcode', () {
      final h = betterUpcoming('1', 10, pending, now: now)!;
      expect(h.deal.id, 'b');
      expect(h.days, 2);
    });

    test('not when today is already as cheap (a renewal of the same promo, or a few agorot)', () {
      expect(betterUpcoming('1', 5.5, pending, now: now), isNull); // today's deal = upcoming price
      expect(betterUpcoming('1', 5.7, pending, now: now), isNull); // 20 agorot: not worth waiting
      expect(betterUpcoming('1', 5.9, pending, now: now), isNotNull);
      expect(betterUpcoming('3', 10, pending, now: now), isNull);
      expect(betterUpcoming('1', 10, const [], now: now), isNull);
    });

    test('equal prices: the sooner one', () {
      final h = betterUpcoming('1', 10, [deal('later', start: '2026-12-22'), deal('sooner')], now: now)!;
      expect(h.deal.id, 'sooner');
      expect(h.days, 1);
    });

    test('the list line: tomorrow, a weekday, multi-buy', () {
      var l = upcomingLine(betterUpcoming('1', 10, [deal('a', promo: 5.9)], now: now)!);
      expect('${l.lead}${l.price}', 'במבצע ממחר ב־₪5.90');
      expect(l.price, '₪5.90');
      l = upcomingLine(betterUpcoming('1', 10, [deal('a', start: '2026-12-22', promo: 5.9)], now: now)!);
      expect('${l.lead}${l.price}', 'במבצע מיום ג׳ ב־₪5.90');
      l = upcomingLine(betterUpcoming('1', 10, [deal('a', promo: 6.67, buyQty: 3)], now: now)!);
      expect('${l.lead}${l.price}', 'במבצע ממחר: 3\u00A0ב־₪20');
      expect(startsTag(1, DateTime(2026, 12, 20)), 'מתחיל מחר');
      expect(startsTag(3, DateTime(2026, 12, 22)), 'מתחיל ביום ג׳');
    });
  });

  group('deals tab section', () {
    test('same bar as today\'s deals, but anything on our list counts; ours first, then soonest', () {
      final all = [
        deal('weak', promo: 9), // 10%: under the threshold
        deal('strong tue', start: '2026-12-22', code: '5', promo: 4),
        deal('strong', code: '6', promo: 5),
        deal('ours weak', code: '7', promo: 9),
        deal('hidden', code: '8', promo: 2),
      ];
      final out = upcomingToShow(all, minPct: 30, minSave: 1, hiddenDeals: {'hidden'}, ours: {'7'}, now: now);
      expect(out.map((d) => d.id), ['ours weak', 'strong', 'strong tue']);
      expect(upcomingToShow(const [], minPct: 30, minSave: 1, now: now), isEmpty);
    });
  });

  group('Thursday summary', () {
    test('list items going on deal: today\'s price is the live deal, else the regular one', () {
      final pending = [deal('a', promo: 6), deal('b', code: '2', promo: 6)];
      final out = listItemsGoingOnDeal(
          [(name: 'חלב', code: '1'), (name: 'קפה', code: '2'), (name: 'אחר', code: '9')], {'2': 6}, pending,
          now: now);
      expect(out.map((e) => e.name), ['חלב']);
    });

    test('one line, and a title when nothing on the list is on deal yet', () {
      final t = weeklySummaryText(onDeal: const [], newThisWeek: const [], soon: [(name: 'חלב', days: 1)])!;
      expect(t.title, 'פריט אחד מהרשימה נכנס למבצע מחר');
      expect(t.body, 'חלב');
      final t2 = weeklySummaryText(
          onDeal: [
            (name: 'קפה', qty: 1, item: deal('x').best)
          ],
          newThisWeek: const [],
          soon: [(name: 'חלב', days: 1), (name: 'במבה', days: 3)])!;
      expect(t2.title, contains('פריט אחד מהרשימה במבצע'));
      expect(t2.body, contains('ובקרוב במבצע: חלב · במבה'));
      expect(weeklySummaryText(onDeal: const [], newThisWeek: const []), isNull);
    });
  });
}
