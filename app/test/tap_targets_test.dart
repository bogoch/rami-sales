import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/models.dart';
import 'package:rami_sales/screens/deal_card.dart';

Deal _deal() => Deal.fromJson({
      'id': 'x',
      'desc': 'חלב',
      'pct': 30,
      'save': 3,
      'items': [
        {'code': '1', 'name': 'חלב', 'regular': 10, 'promo': 7, 'pct': 30, 'save': 3},
      ],
    });

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.linux]) {
    testWidgets('deal card add button: 36 to look at, 48 to tap (${platform.name})', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: platform),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: DealCard(deal: _deal(), dataDate: DateTime(2026, 12, 19), storeName: 's', onAdd: (_) {}),
          ),
        ),
      ));
      final button = find.byWidgetPredicate((w) => w is IconButton && w.tooltip == 'הוסף לרשימה');
      expect(button, findsOneWidget);
      final hit = tester.getSize(button);
      expect(hit.width, greaterThanOrEqualTo(48));
      expect(hit.height, greaterThanOrEqualTo(48));
      final visual = tester.getSize(find.descendant(of: button, matching: find.byType(Material)).first);
      expect(visual, const Size(36, 36));
    });
  }
}
