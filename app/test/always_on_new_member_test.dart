import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/logic.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Deal deal(String id, {String desc = 'd', String? start, List<String> tags = const []}) => Deal.fromJson({
      'id': id,
      'desc': desc,
      'pct': 40,
      'save': 4,
      if (start != null) 'start': start,
      'tags': tags,
      'items': [
        {'code': '1', 'name': 'n', 'regular': 10, 'promo': 6, 'pct': 40, 'save': 4},
      ],
    });

void main() {
  final today = DateTime(2026, 12, 19, 19, 43);

  group('always on', () {
    test('only a deal that started more than 90 days ago', () {
      expect(isAlwaysOn(deal('a', start: '2025-01-01'), today), isTrue);
      expect(isAlwaysOn(deal('b', start: '2026-09-19'), today), isTrue); // 91 days
      expect(isAlwaysOn(deal('c', start: '2026-09-20'), today), isFalse); // exactly 90
      expect(isAlwaysOn(deal('d', start: '2026-12-01'), today), isFalse);
      expect(isAlwaysOn(deal('e'), today), isFalse); // no start date
    });
  });

  group('new-member coupons', () {
    test('matches the real descriptions, glued or cut', () {
      for (final d in [
        'שמן קנולה 1לי ב2.90-מצטרפים',
        'חלומי צוריאל ב-9.90 מצטרפים',
        'מארז אבוקדו מוכן לאכילה 2יח ב-10מצטרפים',
        'חיתולים בייביסיטר רמי לוי ב14.90- מצטרפי',
        'סימילאק גולד 700גר ב39.90- מצטרפים ',
      ]) {
        expect(isNewMemberDesc(d), isTrue, reason: d);
      }
    });

    test('does not match other descriptions', () {
      for (final d in ['חלומי צוריאל ב-9.90', 'קופון מצטרפים לחבילה ב-5 ועוד', 'שמן קנולה 2 ב-20', 'תפוזים ב-4.90 לק"ג']) {
        expect(isNewMemberDesc(d), isFalse, reason: d);
      }
    });

    test('the app adds the tag and a label, once', () {
      final d = deal('x', desc: 'סלטי אחלה ב-7.90 מצטרפים', tags: ['coupon']);
      expect(d.tags, ['coupon', 'newMember']);
      expect(tagTexts(d), contains('למצטרפים חדשים'));
      expect(deal('y', desc: 'סלטי אחלה ב-7.90 מצטרפים', tags: ['newMember']).tags, ['newMember']);
      expect(deal('z', desc: 'סלטי אחלה ב-7.90', tags: ['coupon']).tags, ['coupon']);
    });

    test('hidden from good deals when the tag is hidden', () {
      final all = [deal('member', desc: 'סלטי אחלה ב-7.90 מצטרפים', tags: ['coupon']), deal('plain')];
      final s = Settings()..hiddenTags = {'newMember'};
      expect(goodDeals(all, s, const Filter()).map((d) => d.id), ['plain']);
      s.hiddenTags = {};
      expect(goodDeals(all, s, const Filter()).map((d) => d.id), ['member', 'plain']);
    });

    test('hidden by default on first run, and a user who shows them keeps it', () async {
      SharedPreferences.setMockInitialValues({});
      final fresh = Settings();
      await fresh.load();
      expect(fresh.hiddenTags, containsAll(['insurance', 'newMember']));

      SharedPreferences.setMockInitialValues({
        'insuranceDefaultApplied': true,
        'newMemberDefaultApplied': true,
        'hiddenTags': <String>[],
      });
      final shown = Settings();
      await shown.load();
      expect(shown.hiddenTags, isEmpty);

      // an existing user (insurance default already applied) gets the new default once
      SharedPreferences.setMockInitialValues({'insuranceDefaultApplied': true, 'hiddenTags': <String>['club']});
      final existing = Settings();
      await existing.load();
      expect(existing.hiddenTags, {'club', 'newMember'});
    });
  });
}
