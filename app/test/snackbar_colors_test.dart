import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/data.dart';
import 'package:rami_sales/main.dart';
import 'package:rami_sales/settings.dart';
import 'package:rami_sales/updater.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Snackbars: calm in dark mode, readable in both.
double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

void main() {
  testWidgets('dark snackbars are a lifted dark surface with readable text and action', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(RamiSalesApp(settings: Settings(), api: Api(), updater: Updater()));
    final app = t.widget<MaterialApp>(find.byType(MaterialApp));
    for (final theme in [app.theme!, app.darkTheme!]) {
      final cs = theme.colorScheme, bar = theme.snackBarTheme;
      final bg = bar.backgroundColor ?? cs.inverseSurface;
      final text = bar.contentTextStyle?.color ?? cs.onInverseSurface;
      expect(_contrast(bg, text), greaterThan(4.5));
      expect(_contrast(bg, bar.actionTextColor ?? cs.inversePrimary), greaterThan(4.5));
      expect(bg.computeLuminance(), lessThan(0.1)); // never a near-white slab
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });
}
