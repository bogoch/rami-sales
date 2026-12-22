import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart' as hw;

import 'background.dart';
import 'logic.dart';
import 'models.dart';
import 'settings.dart';

/// A tap on the home-screen widget opens the deals it shows (the app itself opens on the list).
Future<void> openDealsFromWidget() async {
  hw.HomeWidget.widgetClicked.listen((_) => notificationTabRequested.value = 0, onError: (_) {});
  if (await hw.HomeWidget.initiallyLaunchedFromHomeWidget() != null) notificationTabRequested.value = 0;
}

const _provider = 'com.bogoch.rami_sales.DealsWidgetProvider';

/// Writes today's top deals (with the user's thresholds and hidden types) to the home-screen widget.
/// Called when the app loads deals and from the background check, so the widget stays fresh without the app.
Future<void> updateHomeWidget(DealsFile file, Settings s) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    final top = goodDeals(file.deals, s, const Filter()).take(3).toList();
    final g = file.generated.toLocal();
    await hw.HomeWidget.saveWidgetData<String>('w_title', 'מבצעי רמי · ${s.storeName}');
    await hw.HomeWidget.saveWidgetData<String>(
        'w_updated', '${g.hour.toString().padLeft(2, '0')}:${g.minute.toString().padLeft(2, '0')}');
    await hw.HomeWidget.saveWidgetData<int>('w_count', top.length);
    for (var i = 0; i < top.length; i++) {
      final d = top[i];
      await hw.HomeWidget.saveWidgetData<String>('w_pct$i', '\u200E−${pctText(d.pct)}'); // LRM: keep "−45%" in order
      await hw.HomeWidget.saveWidgetData<String>('w_desc$i', d.desc);
      await hw.HomeWidget.saveWidgetData<String>('w_price$i', offerText(d));
    }
    await hw.HomeWidget.updateWidget(qualifiedAndroidName: _provider);
  } catch (_) {
    // no widget on the home screen, or the plugin isn't available: nothing to do
  }
}
