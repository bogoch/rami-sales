import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'best_seen.dart';
import 'data.dart';
import 'history.dart';
import 'home_widget.dart';
import 'settings.dart';
import 'shopping.dart';
import 'logic.dart';
import 'models.dart';
import 'watch.dart';

const _taskName = 'rami-sales-watch';
final _notifs = FlutterLocalNotificationsPlugin();

const _channel = AndroidNotificationDetails(
  'deals',
  'מבצעים שאתה עוקב אחריהם',
  channelDescription: 'התראות על מבצעים במוצרים ובקטגוריות שבמעקב',
  importance: Importance.defaultImportance,
  icon: 'ic_stat_notify',
  color: Color(0xFFD21F2C),
);

/// What a notification is about, sent as its payload so a tap opens the matching tab.
const payloadWatch = 'watch', payloadList = 'list', payloadDeals = 'deals';

/// Bottom-bar tab for a tapped notification's payload: 0 deals, 2 list, 3 watch.
/// Notifications shown before payloads existed carry none; they were all about watched items.
int tabForPayload(String? payload) => switch (payload) {
      payloadList => 2,
      payloadDeals => 0,
      _ => 3,
    };

/// Set to a tab index when the user taps one of our notifications; the deals screen opens that tab.
final ValueNotifier<int?> notificationTabRequested = ValueNotifier(null);

Future<void> initNotifications({bool foreground = false}) async {
  await _notifs.initialize(
    settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_notify')),
    onDidReceiveNotificationResponse:
        foreground ? (r) => notificationTabRequested.value = tabForPayload(r.payload) : null,
  );
  if (foreground) {
    // The tap callback doesn't fire when the tap is what launched the app.
    final launch = await _notifs.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      notificationTabRequested.value = tabForPayload(launch!.notificationResponse?.payload);
    }
  }
}

Future<bool> requestNotificationPermission() async {
  final android = _notifs.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  return await android?.requestNotificationsPermission() ?? false;
}

/// Whether our notifications can show: allowed for the app, and the channel wasn't turned off by itself (a long
/// press on a notification offers that). Null when it can't be known (not Android).
Future<bool?> notificationsAllowed() async {
  final android = _notifs.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  final on = await android?.areNotificationsEnabled();
  if (on != true) return on;
  try {
    final channels = await android!.getNotificationChannels() ?? const [];
    return !channels.any((c) => c.id == _channel.channelId && c.importance == Importance.none);
  } catch (_) {
    return true;
  }
}

/// The phone's notification settings for this app, or its general app page where those can't be opened.
Future<void> openNotificationSettings() async {
  final android = _notifs.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  if (await android?.openAppNotificationSettings() != true) await Geolocator.openAppSettings();
}

/// Registers the periodic background check (Android keeps it across restarts).
Future<void> initBackground() async {
  await Workmanager().initialize(callbackDispatcher);
  await Workmanager().registerPeriodicTask(_taskName, _taskName, frequency: const Duration(hours: 2));
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await initNotifications();
      await refreshWidget();
      await runWatchCheck();
    } catch (_) {}
    return true;
  });
}

/// Keeps the home-screen widget current every two hours, even when the app isn't opened.
Future<void> refreshWidget() async {
  try {
    final s = Settings();
    await s.load();
    final file = (await Api().deals(s.storeId)).data;
    await updateHomeWidget(file, s);
  } catch (_) {}
}

/// [day] is a "y-m-d" key written by [runWatchCheck]; unreadable keys count as old.
bool _olderThan(String day, DateTime now, int days) {
  final p = day.split('-').map(int.tryParse).toList();
  if (p.length != 3 || p.contains(null)) return true;
  return calendarDays(DateTime(p[0]!, p[1]!, p[2]!), now) > days;
}

bool _quietHours(DateTime t) => t.hour >= 22 || t.hour < 8;

/// Fetches today's deals and notifies about watched items. Safe to call from UI or background.
Future<void> runWatchCheck({DateTime? now}) async {
  now ??= DateTime.now();
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final wl = Watchlist();
  await wl.load();
  if (wl.mode == NotifyMode.off || _quietHours(now)) return; // an empty watchlist still gets list alerts
  await Api().savedTidy();

  final storeId = prefs.getString('storeId') ?? '23';
  final hidden = (prefs.getStringList('hiddenTags') ?? []).toSet();
  final loaded = await Api().deals(storeId);
  final file = loaded.data;
  // offline with an old saved copy: its deals may be over, so don't notify about them
  if (loaded.fromCache && now.difference(file.generated) > const Duration(hours: 12)) return;
  final live = liveDeals(file.deals, now);
  if (!loaded.fromCache && file.store == storeId) {
    // the long "best price we've seen" memory for what this family buys or follows
    await recordBestSeen(prefs, storeId, dealPricesFor(bestSeenCodes(prefs), liveDealsById(live), skipTags: hidden),
        file.generated);
  }
  final matches = wl.matches(live, hiddenTags: hidden);

  final today = '${now.year}-${now.month}-${now.day}';
  final notified = Map<String, String>.from(jsonDecode(prefs.getString('notifiedDeals') ?? '{}') as Map);
  final ending = Map<String, String>.from(jsonDecode(prefs.getString('endingNotified') ?? '{}') as Map);
  // Forget entries after two weeks, not when a deal is missing from one file: a deal that drops out of
  // a single build (discount dipped under 10%, a store carried over) would otherwise be notified again.
  notified.removeWhere((_, day) => _olderThan(day, now!, 14));
  ending.removeWhere((_, day) => _olderThan(day, now!, 14));

  final fresh = matches.where((d) => !notified.containsKey(d.id)).toList();
  final digestDue = prefs.getString('lastDigest') != today;

  if (fresh.isNotEmpty && (wl.mode == NotifyMode.instant || digestDue)) {
    final title = fresh.length == 1 ? 'מבצע על משהו שאתה עוקב אחריו' : '${fresh.length} מבצעים על דברים שאתה עוקב אחריהם';
    final body = fresh.take(4).map((d) => '${pctText(d.pct)} · ${d.desc}').join('\n');
    await _notifs.show(
      id: 1,
      title: title,
      body: body,
      payload: payloadWatch,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channel.channelId,
          _channel.channelName,
          channelDescription: _channel.channelDescription,
          icon: _channel.icon,
          color: _channel.color,
          styleInformation: BigTextStyleInformation(body),
        ),
      ),
    );
    for (final d in fresh) {
      notified[d.id] = today;
    }
    await prefs.setString('lastDigest', today);
  }

  // "ends tomorrow" reminders for watched deals, once per deal
  final endingSoon = matches.where((d) => daysLeft(d, now!) == 1 && !ending.containsKey(d.id)).toList();
  if (endingSoon.isNotEmpty) {
    await _notifs.show(
      id: 2,
      title: endingSoon.length == 1 ? 'מבצע שאתה עוקב אחריו נגמר מחר' : '${endingSoon.length} מבצעים שאתה עוקב אחריהם נגמרים מחר',
      body: endingSoon.take(4).map((d) => d.desc).join('\n'),
      payload: payloadWatch,
      notificationDetails: const NotificationDetails(android: _channel),
    );
    for (final d in endingSoon) {
      ending[d.id] = today;
    }
  }
  // saved now and again below: the list may wait on the network, and if Android stops us there the alerts
  // already shown must not come again
  await prefs.setString('notifiedDeals', jsonEncode(notified));
  await prefs.setString('endingNotified', jsonEncode(ending));
  // a shared list is fetched only if one of these needs it, and once for both
  Future<List<ListItem>>? fetched;
  Future<List<ListItem>> list() => fetched ??= latestList(prefs);
  await _listEndingSoon(list, file, hidden, now, ending, today);
  if (!loaded.fromCache) await _thursdaySummary(prefs, list, file, hidden, now);
  await prefs.setString('notifiedDeals', jsonEncode(notified));
  await prefs.setString('endingNotified', jsonEncode(ending));

  try {
    // offline: the saved copy may be old, and comparing old prices with new ones would invent price drops
    if (!loaded.fromCache) await _priceDrops(prefs, wl, file, storeId, hidden, now, notified.keys.toSet());
  } catch (_) {
    // the catalog is big; a failed download just means no price-drop check this time
  }
}

/// What the Thursday summary says, or null when there's nothing worth a notification.
@visibleForTesting
({String title, String body})? weeklySummaryText(
    {required List<({String name, int qty, DealItem item})> onDeal,
    required List<Deal> newThisWeek,
    List<({String name, DealItem item})> usual = const []}) {
  if (onDeal.isEmpty && usual.isEmpty && newThisWeek.length < 3) return null;
  final save = onDeal.fold<double>(0, (a, e) => a + e.item.save * e.qty);
  final title = onDeal.isNotEmpty
      ? '${onDeal.length == 1 ? 'פריט אחד' : '${onDeal.length} פריטים'} מהרשימה במבצע${save >= 1 ? ', חוסכים ${nis(save)}' : ''}'
      : usual.isNotEmpty
          ? '${usual.length == 1 ? 'מוצר אחד' : '${usual.length} מוצרים'} שאתם קונים במבצע השבוע'
          : '${newThisWeek.length} מבצעים טובים חדשים השבוע';
  final lines = <String>[
    if (onDeal.isNotEmpty) onDeal.take(4).map((e) => e.name).join(' · '),
    // what they buy regularly but haven't put on the list yet
    if (usual.isNotEmpty)
      '${onDeal.isNotEmpty ? 'וגם במבצע, ממה שאתם קונים: ' : ''}${usual.take(4).map((e) => '${e.name} ${pctText(e.item.pct)}').join(' · ')}',
    if (newThisWeek.isNotEmpty) ...[
      if (onDeal.isNotEmpty) 'חדש השבוע: ${newThisWeek.length} מבצעים',
      for (final d in newThisWeek.take(3)) '${pctText(d.pct)} · ${d.desc}',
    ],
  ];
  return (title: title, body: lines.join('\n'));
}

/// Thursday from 10:00, before the weekend shop: list items on deal now and the best deals that are new
/// this week. Once a week; turned off in settings ("weeklySummary").
Future<void> _thursdaySummary(SharedPreferences prefs, Future<List<ListItem>> Function() list, DealsFile file,
    Set<String> hidden, DateTime now) async {
  if (now.weekday != DateTime.thursday || now.hour < 10) return;
  if (prefs.getBool('weeklySummary') == false) return;
  final today = '${now.year}-${now.month}-${now.day}';
  if (prefs.getString('lastWeeklySummary') == today) return;
  final s = Settings();
  await s.load();
  final live = liveDeals(file.deals, now);
  // deals anyone gets: coupons need clipping, so they don't count as "on deal" here
  final usable = live.where((d) => !d.isComplex && !d.tags.contains('coupon') && !d.tags.any(hidden.contains));
  // a product on several deals: the cheapest one (not whichever comes last)
  final byCode = <String, DealItem>{};
  for (final d in usable) {
    for (final it in d.items) {
      final had = byCode[it.code];
      if (!it.complex && (had == null || it.promo < had.promo)) byCode[it.code] = it;
    }
  }
  final rows = await list();
  final onDeal = [
    for (final i in rows)
      if (!i.done && i.code != null && byCode[i.code] != null) (name: i.title, qty: i.qty, item: byCode[i.code]!),
  ];
  final fresh = goodDeals(live, s, const Filter())
      .where((d) => d.firstSeen != null && now.difference(d.firstSeen!).inDays < 7)
      .toList();
  // products bought at least 3 times that are on deal and not on the list (nor already in the cart): "for us"
  final onList = {for (final i in rows) if (i.code != null) i.code};
  final b = prefs.getString('boughtCounts');
  final usual = <({String name, DealItem item})>[];
  if (b != null) {
    final counts = (jsonDecode(b) as Map<String, dynamic>).values.map((e) => Staple.fromJson(e as Map<String, dynamic>));
    for (final st in counts) {
      final it = st.code == null ? null : byCode[st.code];
      if (it != null && st.count >= 3 && !onList.contains(st.code)) usual.add((name: st.title, item: it));
    }
    usual.sort((x, y) => y.item.pct.compareTo(x.item.pct));
  }
  final text = weeklySummaryText(onDeal: onDeal, newThisWeek: fresh, usual: usual);
  await prefs.setString('lastWeeklySummary', today);
  if (text == null) return;
  await _notifs.show(
    id: 5,
    title: text.title,
    body: text.body,
    // led by list items → the list; otherwise it's about deals they buy or new ones → the deals
    payload: onDeal.isNotEmpty ? payloadList : payloadDeals,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _channel.channelId,
        _channel.channelName,
        channelDescription: _channel.channelDescription,
        icon: _channel.icon,
        color: _channel.color,
        styleInformation: BigTextStyleInformation(text.body),
      ),
    ),
  );
}

/// "Ends tomorrow" for deals on products that are on the open shopping list (once per deal).
Future<void> _listEndingSoon(Future<List<ListItem>> Function() list, DealsFile file, Set<String> hidden, DateTime now,
    Map<String, String> ending, String today) async {
  final deals = [
    for (final d in liveDeals(file.deals, now))
      if (!d.isComplex && !d.tags.any(hidden.contains) && daysLeft(d, now) == 1 && !ending.containsKey('list:${d.id}')) d,
  ];
  if (deals.isEmpty) return; // nothing to say, so no need for the list
  final open = (await list()).where((i) => !i.done && i.code != null).toList();
  final names = <String>[];
  for (final d in deals) {
    final hit = open.where((i) => d.items.any((it) => it.code == i.code)).firstOrNull;
    if (hit == null) continue;
    names.add(hit.title);
    ending['list:${d.id}'] = today;
  }
  if (names.isEmpty) return;
  await _notifs.show(
    id: 4,
    title: names.length == 1 ? 'המבצע על ${names.first} נגמר מחר' : '${names.length} מבצעים על דברים מהרשימה נגמרים מחר',
    body: names.length == 1 ? 'הוא ברשימת הקניות שלך. כדאי לקנות היום או מחר.' : names.take(5).join('\n'),
    payload: payloadList,
    notificationDetails: const NotificationDetails(android: _channel),
  );
}

/// A watched product got at least this much cheaper (deal included) since the last check.
const _dropPct = 3.0;

/// Price-drop alerts for watched products: compares today's price (regular, or a deal anyone gets)
/// with the price seen at the previous check. Runs at most every 5 hours, because it needs the full catalog.
Future<void> _priceDrops(SharedPreferences prefs, Watchlist wl, DealsFile file, String storeId, Set<String> hidden,
    DateTime now, Set<String> notifiedDeals) async {
  final watched = wl.items.where((w) => w.type == 'product').toList();
  if (watched.isEmpty) return;
  final last = DateTime.tryParse(prefs.getString('lastPriceCheck') ?? '');
  if (last != null && now.difference(last) < const Duration(hours: 5)) return;
  final cat = await Api().catalogFresh(storeId);
  if (cat.fromCache) return;
  final catalog = cat.catalog;
  final dealsById = liveDealsById(file.deals, now);
  final seen = Map<String, num>.from(jsonDecode(prefs.getString('priceSeen') ?? '{}') as Map);
  final drops = <({String name, double from, double to})>[];
  for (final w in watched) {
    final p = catalog.byCode[w.value];
    if (p == null) continue;
    final ep = plainPrice(p, dealsById, skipTags: hidden);
    final key = '$storeId:${p.code}'; // per store, so switching stores doesn't look like a price change
    final prev = seen[key]?.toDouble();
    final alreadyTold = ep.deal != null && notifiedDeals.contains(ep.deal!.id); // a deal alert already said it
    if (prev != null && !alreadyTold && ep.price <= prev * (1 - _dropPct / 100) - 0.001) {
      drops.add((name: p.title, from: prev, to: ep.price));
    }
    seen[key] = ep.price;
  }
  await prefs.setString('priceSeen', jsonEncode(seen));
  // the catalog is here anyway: remember today's price of everything bought or followed, deal or not
  await recordBestSeen(prefs, storeId, catalogPricesFor(bestSeenCodes(prefs), catalog, dealsById, hidden), now);
  await prefs.setString('lastPriceCheck', now.toIso8601String());
  if (drops.isEmpty) return;
  final body = drops.take(4).map((d) => '${d.name}: מ־${nis(d.from)} ל־${nis(d.to)}').join('\n');
  await _notifs.show(
    id: 3,
    payload: payloadWatch,
    title: drops.length == 1 ? 'ירד המחיר של ${drops.first.name}' : 'ירד המחיר של ${drops.length} מוצרים שאתה עוקב אחריהם',
    body: body,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _channel.channelId,
        _channel.channelName,
        channelDescription: _channel.channelDescription,
        icon: _channel.icon,
        color: _channel.color,
        styleInformation: BigTextStyleInformation(body),
      ),
    ),
  );
}

/// Marks everything currently matching as already notified (used when the user just looked at them).
Future<void> markSeen(List<Deal> matches) async {
  final prefs = await SharedPreferences.getInstance();
  final now = DateTime.now();
  final today = '${now.year}-${now.month}-${now.day}';
  final notified = Map<String, String>.from(jsonDecode(prefs.getString('notifiedDeals') ?? '{}') as Map);
  for (final d in matches) {
    notified.putIfAbsent(d.id, () => today);
  }
  await prefs.setString('notifiedDeals', jsonEncode(notified));
}
