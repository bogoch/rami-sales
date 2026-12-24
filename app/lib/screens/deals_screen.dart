import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../already_on_list.dart';
import '../background.dart';
import '../best_seen.dart';
import '../category_style.dart';
import '../data.dart';
import '../fly_to_list.dart';
import '../home_widget.dart';
import '../logic.dart';
import '../models.dart';
import '../product_image.dart';
import '../settings.dart';
import '../shared_text.dart';
import '../ui.dart';
import '../updater.dart';
import '../shopping.dart';
import '../watch.dart';
import 'list_screen.dart';
import 'prices_screen.dart';
import 'store_picker.dart';
import 'watch_screen.dart';
import 'deal_card.dart';
import 'settings_screen.dart';

class DealsScreen extends StatefulWidget {
  final Settings settings;
  final Api api;
  final Updater updater;
  const DealsScreen({super.key, required this.settings, required this.api, required this.updater});

  @override
  State<DealsScreen> createState() => _DealsScreenState();
}

class _DealsScreenState extends State<DealsScreen> with WidgetsBindingObserver {
  DealsFile? _file;
  DateTime? _loadedAt;
  DateTime _shownAt = DateTime.now(); // when _file was put on screen
  List<ProductCategory> _cats = [];
  bool _loading = true;
  double? _chosenPct; // the first-run threshold, until the deals are on screen to say it on
  /// The first-run threshold notice, so the swipe tip waits for it instead of queueing behind it.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _thresholdSnack;
  bool _tipPending = false;
  String? _error;
  bool _fromCache = false;
  int _run = 0; // the newest _load owns the screen
  int _loads = 0; // the network answered, or the app came back: the list and prices tabs check theirs
  bool _catsChecked = false; // the saved categories were compared with the current ones
  String _query = '';
  bool _searching = false; // the search field is open
  final _searchFocus = FocusNode();
  final _listTop = GlobalKey(); // just above the categories, for getting back to the start of the deals
  final _searchCtl = TextEditingController();
  String? _group; // selected category group, null = all
  int _segment = 0; // 0 = good deals, 1 = gifts & complex
  static const _ours = '__ours'; // the "בשבילנו" tile: deals on what this family actually buys
  int _oursCount = 0;

  /// Barcodes this family buys: pinned regulars, things checked off at least twice, and what is on the list now.
  Set<String> _ourCodes() {
    final sl = ShoppingList.instance;
    return {
      for (final x in sl.staples)
        if (x.code != null) x.code!,
      for (final b in sl.bought.values)
        if (b.code != null && b.count >= 2) b.code!,
      for (final i in sl.items)
        if (i.code != null) i.code!,
    };
  }

  bool _isOurs(Deal d, Set<String> codes) =>
      d.items.any((it) => codes.contains(it.code)) || Watchlist.instance.items.any((w) => w.matches(d));
  late String _loadedStore;
  final _heroCtl = PageController(viewportFraction: 0.84); // kept across rebuilds so the carousel doesn't jump back
  final _dealsScroll = ScrollController();
  // the tabs' numbers are older than their order on the bar, and notifications and shortcuts use them:
  // 0 deals, 1 prices, 2 list; 3 is "מעקב", which opens over the prices
  int _tab = 2;
  static const _bar = [2, 0, 1];
  final _visited = <int>{0, 2}; // tabs are built on first visit, then kept alive; the deals load for all of them
  final _fresh = ValueNotifier(0); // new deals or categories, for "מעקב" when it is open
  bool _updateLater = false; // the update line was closed, until the app starts again

  Settings get s => widget.settings;

  @override
  void initState() {
    super.initState();
    Fingers.watch();
    _loadedStore = s.storeId;
    s.addListener(_onSettings);
    widget.updater.addListener(_onSettings);
    Watchlist.instance.addListener(_onSettings);
    ShoppingList.instance.addListener(_onList);
    tidyChanges.addListener(_onNames);
    _load();
    ShoppingList.instance.pull(); // the app opens on the list
    ShoppingList.instance.startPolling();
    widget.updater.check();
    WidgetsBinding.instance.addObserver(this);
    notificationTabRequested.addListener(_onNotificationTap); // a cold-start tap is handled when the first load finishes
    _shortcuts();
    sharedListText.addListener(_onSharedText);
    listenForSharedText();
  }

  /// A message shared from WhatsApp: over to the list, which shows what is in it.
  void _onSharedText() {
    if (sharedListText.value == null || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    _goTab(2);
  }

  /// Long-press on the app icon: straight to the list, the barcode scanner or prices.
  void _shortcuts() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    const qa = QuickActions();
    qa.initialize((type) {
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      switch (type) {
        case 'scan':
          listScanRequested.value = true; // the list tab may not be built yet; it picks this up
          _goTab(2);
        case 'prices':
          _goTab(1);
        default:
          _goTab(2);
      }
    });
    qa.setShortcutItems(const [
      ShortcutItem(type: 'list', localizedTitle: 'רשימת קניות'),
      ShortcutItem(type: 'scan', localizedTitle: 'סריקה לרשימה'),
      ShortcutItem(type: 'prices', localizedTitle: 'בדיקת מחיר'),
    ]).catchError((_) {});
  }

  /// A tapped notification opens its tab (once the deals are in, so it can show what's on sale).
  void _onNotificationTap() {
    final tab = notificationTabRequested.value;
    if (tab == null || !mounted || (_file == null && _loading)) return;
    notificationTabRequested.value = null;
    Navigator.of(context).popUntil((r) => r.isFirst); // settings, a sheet or the scanner may be on top
    _goTab(tab);
  }

  void _goTab(int i) {
    if (i == 3) {
      _goTab(1);
      _openWatch();
      return;
    }
    if (i == _tab) {
      // tapping the current tab again scrolls the deals back to the top
      if (i == 0 && _dealsScroll.hasClients) {
        _dealsScroll.animateTo(0,
            duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 360), curve: Curves.easeOutCubic);
      }
      return;
    }
    Haptics.select();
    FocusManager.instance.primaryFocus?.unfocus();
    // snackbars belong to the tab that showed them: don't let a deals tip follow the user elsewhere
    ScaffoldMessenger.of(context).clearSnackBars();
    // Household list changes are polled only while the list is on screen.
    if (i == 2) {
      ShoppingList.instance.pull();
      ShoppingList.instance.startPolling();
    } else {
      ShoppingList.instance.stopPolling();
    }
    setState(() {
      _tab = i;
      _visited.add(i);
    });
    if (i == 0 && _file != null) {
      _sayThreshold();
      _maybeTip();
    }
  }

  /// What the family follows, over the prices.
  void _openWatch() {
    Navigator.of(context).push(FluidRoute(
      builder: (_) => ValueListenableBuilder(
        valueListenable: _fresh,
        builder: (_, __, ___) => WatchScreen(settings: s, file: _file, categories: _cats),
      ),
    ));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android keeps the app alive in the background for days: look for a new version when it comes back.
    if (state == AppLifecycleState.resumed) {
      widget.updater.check();
      // a file loaded days ago is still on screen: fetch the current one (the pipeline publishes every 3 hours).
      // Opened without reception (saved copy, or nothing at all): try again every time
      final at = _loadedAt;
      if (!_loading) {
        if (_fromCache || at == null || DateTime.now().difference(at) >= const Duration(hours: 1)) {
          _load();
        } else {
          setState(() => _loads++); // the deals got through, but maybe the bigger price file didn't
        }
      }
      ShoppingList.instance.pull(); // on any tab: changes made without reception go out as soon as the app is back
      if (_tab == 2) ShoppingList.instance.startPolling();
    } else if (state == AppLifecycleState.paused) {
      ShoppingList.instance.stopPolling();
    }
  }

  @override
  void dispose() {
    Fingers.unwatch();
    _searchCtl.dispose();
    _searchFocus.dispose();
    WidgetsBinding.instance.removeObserver(this);
    notificationTabRequested.removeListener(_onNotificationTap);
    sharedListText.removeListener(_onSharedText);
    _heroCtl.dispose();
    _fresh.dispose();
    _dealsScroll.dispose();
    s.removeListener(_onSettings);
    widget.updater.removeListener(_onSettings);
    Watchlist.instance.removeListener(_onSettings);
    ShoppingList.instance.removeListener(_onList);
    tidyChanges.removeListener(_onNames);
    super.dispose();
  }

  /// The badge and the deals on what's on the list. The home-screen widget doesn't show the list, so it stays as is.
  void _onList() {
    if (mounted) setState(() {});
  }

  void _onNames() => setState(() {});

  void _onSettings() {
    if (s.storeId != _loadedStore) {
      _loadedStore = s.storeId;
      _file = null;
      _loadedAt = null;
      _fromCache = false;
      _load();
    } else {
      setState(() {});
      if (_file != null) updateHomeWidget(_file!, s); // thresholds or hidden types changed
    }
  }

  /// With nothing on screen the copy saved on the phone is shown at once; the current file replaces it when it
  /// arrives, and only then the widget, the price memory and the first-run threshold are updated.
  Future<void> _load({bool manual = false}) async {
    final store = s.storeId;
    final run = ++_run;
    // the store changed, or another load started, while this one was waiting
    bool left() => !mounted || run != _run || store != s.storeId;
    setState(() {
      _loading = true;
      _error = null;
    });
    final current = widget.api.deals(store)..ignore(); // an error is handled below, when it is awaited
    if (_file == null) {
      final saved = await savedUnless(current, widget.api.savedDeals(store));
      final cats = saved != null && _cats.isEmpty ? await savedUnless(current, widget.api.savedCategories()) : null;
      if (left()) return;
      if (saved != null) {
        if (cats != null) CategoryStyles.load(cats);
        shownDealsStore = saved.store;
        shownDealsSettings = s;
        setState(() {
          _file = saved;
          _shownAt = DateTime.now();
          if (cats != null) _cats = cats;
        });
        _fresh.value++;
        _onNotificationTap();
      }
    }
    try {
      final r = await current;
      var cats = _cats;
      if (cats.isEmpty) {
        try {
          cats = await widget.api.categories();
          _catsChecked = !r.fromCache;
        } catch (_) {}
      }
      if (_file != null) await Fingers.up();
      if (left()) return;
      if (manual && r.fromCache && _file != null) _refreshFailed();
      CategoryStyles.load(cats);
      if (!r.fromCache) dropOldPrices(store, r.data.generated);
      setState(() {
        // the same file again: keep the one on screen, so nothing that depends on it is worked out anew
        // (on another day it is: some of its deals ended)
        if (_file?.generated != r.data.generated || !DateUtils.isSameDay(_shownAt, DateTime.now())) {
          _file = r.data;
          _shownAt = DateTime.now();
        }
        if (!r.fromCache) {
          _loadedAt = DateTime.now();
          _loads++;
        }
        _fromCache = r.fromCache;
        _cats = cats;
        _loading = false;
      });
      _fresh.value++;
      _maybeSmartThreshold(r.data);
      _maybeTip();
      // hidden ids are one set for all stores: only prune when there is one store to compare with
      if (!r.fromCache && r.data.store == s.storeId && s.myStores.length <= 1) s.pruneHiddenDeals(r.data.deals.map((d) => d.id));
      updateHomeWidget(r.data, s);
      recordBestSeenFromDeals(r.data, s);
      _onNotificationTap();
      if (!r.fromCache && !_catsChecked) _checkCategories();
    } catch (e) {
      if (left()) return;
      if (_file != null) _refreshFailed(); // the error text only shows when there's nothing on screen
      setState(() {
        _error = 'לא הצלחתי לטעון את המבצעים.\nבדוק את החיבור לאינטרנט.';
        _loading = false;
      });
      _onNotificationTap();
    }
  }

  /// The saved categories are on screen: replace them if the site has others.
  Future<void> _checkCategories() async {
    _catsChecked = true;
    try {
      final cats = await widget.api.categories();
      String key(List<ProductCategory> l) => [for (final c in l) '${c.id}|${c.name}|${c.group}'].join('\n');
      if (cats.isEmpty || key(cats) == key(_cats)) return;
      await Fingers.up();
      if (!mounted) return;
      CategoryStyles.load(cats);
      setState(() => _cats = cats);
      _fresh.value++;
    } catch (_) {
      _catsChecked = false; // next load
    }
  }

  /// First run: instead of a fixed 30%, pick the threshold that shows about 25 good deals, and say so.
  void _maybeSmartThreshold(DealsFile f) {
    if (!s.thresholdsUntouched || f.deals.length < 10) return;
    final x = suggestMinPct(f.deals, s);
    s.setThresholds(pct: x); // saves, so this happens once
    if (x == 30) return;
    _chosenPct = x;
    if (_tab == 0) _sayThreshold();
  }

  void _sayThreshold() {
    final x = _chosenPct;
    if (x == null) return;
    _chosenPct = null;
    _thresholdSnack = ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      persist: false,
      duration: const Duration(seconds: 6),
      content: Text('בחרתי סף של ${x.round()}% הנחה, כדי שיוצגו המבצעים הכי טובים בסניף'),
      action: SnackBarAction(label: 'שינוי', onPressed: _openFilter),
    ));
  }

  void _refreshFailed() {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(persist: false, 
      content: const Text('לא הצלחתי לרענן. מוצגים המבצעים שנשמרו.'),
      action: SnackBarAction(label: 'נסה שוב', onPressed: () => _load(manual: true)),
    ));
  }

  Map<String, Set<String>> get _groups {
    final m = <String, Set<String>>{};
    for (final c in _cats) {
      m.putIfAbsent(c.group, () => {}).add(c.id);
    }
    return m;
  }

  /// Quick switch between "my stores" (bottom sheet), with a way to manage the list.
  void _switchStore() {
    Haptics.select();
    final s = widget.settings;
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final m in s.myStores)
            ListTile(
              leading: Icon(m.id == s.storeId ? Icons.radio_button_checked : Icons.radio_button_off),
              title: Text(m.name),
              onTap: () {
                Haptics.commit();
                s.setStore(m.id, m.name);
                Navigator.of(sheet).pop();
              },
            ),
          ListTile(
            leading: const Icon(Icons.add_business_outlined),
            title: const Text('הוספה וניהול סניפים'),
            onTap: () {
              Navigator.of(sheet).pop();
              Navigator.of(context).push(FluidRoute(builder: (_) => StorePicker(settings: s, api: widget.api)));
            },
          ),
        ]),
      ),
    );
  }

  void _openSettings() {
    ScaffoldMessenger.of(context).clearSnackBars(); // deals tips mean nothing on the settings screen
    Navigator.of(context).push(FluidRoute(
      builder: (_) => SettingsScreen(settings: s, api: widget.api, categories: _cats, updater: widget.updater),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final file = _file;
    final (:good, :complex) = _found();
    final shown = _segment == 0 ? good : complex;
    // the big cards stay as they are while a category is chosen, so the categories don't move under the finger
    final best = file == null || _segment != 0 || _query.isNotEmpty ? const <Deal>[] : goodDeals(file.deals, s, const Filter());

    final deals = ColoredBox(color: cs.surface, child: RefreshIndicator(
        onRefresh: () => _load(manual: true),
        edgeOffset: MediaQuery.paddingOf(context).top + 96,
        child: CustomScrollView(
          controller: _dealsScroll,
          physics: kScrollPhysics,
          slivers: [
            SliverAppBar(
              pinned: true,
              stretch: true,
              expandedHeight: 96,
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              scrolledUnderElevation: 0,
              // the store line lives inside the expanded header, so the first deals start higher
              flexibleSpace: Glass(
                child: _DealsHeader(
                  title: 'מבצעים',
                  subtitle: Text(
                    [
                      'סניף ${s.storeName}',
                      if (file != null) 'עודכן ${_relTime(file.generated)}',
                      if (file != null && _loading) 'מתעדכן…',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodySmall?.copyWith(
                        color: file != null && DateTime.now().difference(file.generated).inHours >= 12
                            ? cs.error // the pipeline normally publishes every 3 hours
                            : cs.onSurfaceVariant),
                  ),
                  onSubtitle: _switchStore,
                ),
              ),
              actions: [
                IconButton(
                  icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
                  tooltip: _searching ? 'סגירת החיפוש' : 'חיפוש במבצעים',
                  onPressed: _searching ? _closeSearch : _openSearch,
                ),
                IconButton(
                  // a dot while something other than the plain deals is shown
                  icon: Badge(isLabelVisible: _segment != 0, smallSize: 8, child: const Icon(Icons.tune_rounded)),
                  tooltip: 'סינון ומיון',
                  onPressed: _openFilter,
                ),
                const SizedBox(width: 4),
              ],
            ),
            if (_searching) SliverToBoxAdapter(child: _searchField(cs)),
            if (best.length >= 3) SliverToBoxAdapter(child: _hero(best)),
            SliverToBoxAdapter(key: _listTop, child: const SizedBox.shrink()),
            if (_cats.isNotEmpty)
              SliverPersistentHeader(
                pinned: true,
                delegate: _HeaderDelegate(
                  height: (MediaQuery.textScalerOf(context).scale(15) * 1.4 + 35).clamp(56.0, 96.0),
                  child: Glass(child: _groupPills()),
                ),
              ),
            if (_segment == 1)
              SliverToBoxAdapter(
                child: _Notice(
                  text: 'מתנות ומבצעים מורכבים · ${complex.length}',
                  action: 'חזרה למבצעים',
                  onAction: () => setState(() => _segment = 0),
                ),
              ),
            if (file != null && DateTime.now().difference(file.generated).inHours >= 30)
              SliverToBoxAdapter(
                child: _Notice(
                  text: 'הנתונים מעודכנים ל-${_fmtTime(file.generated)}. ייתכן שחלק מהמבצעים כבר הסתיימו.',
                  action: 'רענן',
                  onAction: _load,
                ),
              ),
            if (_fromCache)
              SliverToBoxAdapter(
                child: _Notice(
                  text: 'אין חיבור — מוצגים הנתונים האחרונים שנשמרו',
                  action: 'נסה שוב',
                  onAction: _load,
                ),
              ),
            if (_loading && file == null)
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 32),
                sliver: SliverList.builder(itemCount: 6, itemBuilder: (_, i) => const _SkeletonCard()),
              )
            else if (_error != null && file == null)
              SliverFillRemaining(hasScrollBody: false, child: _errorView())
            else if (shown.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptyView(
                  text: _segment == 0
                      ? (_query.isNotEmpty || _group != null
                          ? 'לא נמצאו מבצעים טובים שמתאימים לחיפוש.'
                          : 'אין כרגע מבצעים שעוברים את הסף שהגדרת.')
                      : 'אין מבצעים מורכבים כרגע.',
                  action: _segment != 0
                      ? null
                      : (_query.isNotEmpty || _group != null)
                          ? 'נקה חיפוש'
                          : 'שינוי הסף',
                  onAction: (_query.isNotEmpty || _group != null) ? _clearSearch : _openFilter,
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 32),
                sliver: SliverList.builder(
                  itemCount: shown.length,
                  itemBuilder: (_, i) => Appear(
                    key: ValueKey('${_segment}_${_group}_${shown[i].id}'),
                    index: i,
                    child: Builder(builder: (row) => SwipeActions(
                      startIcon: Icons.visibility_off_rounded,
                      startLabel: 'הסתר',
                      startColor: cs.brightness == Brightness.dark ? const Color(0xFF5B6270) : const Color(0xFF6B7280),
                      endIcon: Icons.add_shopping_cart_rounded,
                      endLabel: 'לרשימה',
                      endColor: const Color(0xFF2E7D32),
                      onStart: () => _hideDeal(shown[i]),
                      onEnd: () => _addToList(shown[i], _tileIn(row)),
                      child: DealCard(
                        onAdd: (button) => _addToList(shown[i], FlyToList.rectOf(button)),
                        deal: shown[i],
                        dataDate: file!.generated,
                        storeName: s.storeName,
                        query: _query,
                        perUnit: s.sort == SortBy.perUnit,
                      ),
                    )),
                  ),
                ),
              ),
          ],
        ),
      ));

    final watchCount = file == null ? 0 : Watchlist.instance.matches(liveDeals(file.deals), hiddenTags: s.hiddenTags).length;
    int listCount() => ShoppingList.instance.openCount;
    Widget tab(int i, Widget Function() build) => _visited.contains(i) ? build() : const SizedBox.shrink();

    return PopScope(
      canPop: _tab == 2, // Android back from another tab goes to the list first, and closes a search
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _tab == 0 && _searching ? _closeSearch() : _goTab(2);
      },
      child: Scaffold(
        body: TabFade(
          index: _tab,
          child: IndexedStack(index: _tab, children: [
            deals,
            tab(1, () => PricesScreen(
                settings: s, api: widget.api, file: file, loads: _loads, watchCount: watchCount, onWatch: _openWatch)),
            tab(2, () => ListScreen(settings: s, api: widget.api, file: file, loads: _loads, onSettings: _openSettings)),
          ]),
        ),
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.updater.available case final update? when !_updateLater)
            _UpdateLine(
              name: update.name,
              onUpdate: () => showUpdateSheet(context, update),
              onLater: () => setState(() => _updateLater = true),
            ),
          NavigationBar(
            selectedIndex: _bar.indexOf(_tab),
            onDestinationSelected: (i) => _goTab(_bar[i]),
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: [
              NavigationDestination(
                // one key for both: only one of them is on screen, and flights aim at it
                icon: ListBadge(key: FlyToList.target, count: listCount, icon: Icons.shopping_cart_outlined),
                selectedIcon: ListBadge(key: FlyToList.target, count: listCount, icon: Icons.shopping_cart_rounded),
                label: 'רשימה',
              ),
              const NavigationDestination(
                icon: Icon(Icons.local_offer_outlined),
                selectedIcon: Icon(Icons.local_offer_rounded),
                label: 'מבצעים',
              ),
              NavigationDestination(
                icon: Badge(
                    isLabelVisible: watchCount > 0, label: Text('$watchCount'), child: const Icon(Icons.manage_search_rounded)),
                label: 'מחירים',
              ),
            ],
          ),
        ]),
      ),
    );
  }

  /// One-time swipe tip. It waits for the threshold notice to close, and only shows while the deals tab is
  /// on screen; if the user has moved on, it stays unshown and comes back on a later load.
  Future<void> _maybeTip() async {
    if (_tipPending) return;
    _tipPending = true;
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getBool('swipeTipShown') == true) return;
      final before = _thresholdSnack;
      if (before != null) {
        await before.closed;
        _thresholdSnack = null;
      }
      if (!mounted || _tab != 0 || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      await p.setBool('swipeTipShown', true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        persist: false,
        duration: Duration(seconds: 6),
        content: Text('החלקה שמאלה מוסיפה לרשימה, ימינה מסתירה. אפשר גם ללחוץ על הפלוס.'),
      ));
    } finally {
      _tipPending = false;
    }
  }

  void _hideDeal(Deal d) {
    s.hideDeal(d.id, true);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(persist: false, 
        content: const Text('המבצע הוסתר'),
        action: SnackBarAction(label: 'בטל', onPressed: () => s.hideDeal(d.id, false)),
      ));
  }

  /// Where the product picture sits in a deal card (at its start side): a swiped card's tile takes off from there.
  Rect? _tileIn(BuildContext card) {
    final r = FlyToList.rectOf(card);
    if (r == null) return null;
    final rtl = Directionality.of(card) == TextDirection.rtl;
    final p = cardPhoto(card);
    return Rect.fromLTWH(rtl ? r.right - 20 - p : r.left + 20, r.top + (r.height - p) / 2, p, p);
  }

  Future<void> _addToList(Deal d, Rect? from) async {
    final it = d.best;
    final qty = d.buyQty > 1 ? d.buyQty.round() : 1;
    // before the add: the badge holds its number until the tile lands
    FlyToList.add(context,
        already: ShoppingList.instance.isOpen(it.name, it.code),
        from: from,
        // the card's own size: that photo is decoded already
        child: ProductImage(
            code: it.code, size: cardPhoto(context), fallback: CategoryTile.forDeal(d, size: cardPhoto(context))));
    final grown = await ShoppingList.instance.addItem(it.name, code: it.code, qty: qty);
    var weighted = false;
    if (grown != null && it.unit == 'kg' && it.regPU == it.regular) {
      // sold by weight, or a pack of one kilo: only the catalog tells
      weighted = await widget.api
          .catalogs(s.storeId)
          .first // the saved copy knows it too
          .timeout(const Duration(seconds: 2))
          .then((c) => c.byCode[it.code]?.weighted ?? false, onError: (_) => false);
    }
    if (!mounted || sayAlreadyOnList(ScaffoldMessenger.of(context), grown, weighted: weighted)) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(persist: false, 
        content: Text('נוסף לרשימה: ${it.title}${qty > 1 ? ' ×$qty' : ''}'),
        action: SnackBarAction(
          label: 'לרשימה',
          onPressed: () => _goTab(2),
        ),
      ));
  }

  Widget _searchField(ColorScheme cs) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: TextField(
          controller: _searchCtl,
          focusNode: _searchFocus,
          textInputAction: TextInputAction.search,
          onChanged: (v) => setState(() => _query = v.trim()),
          decoration: InputDecoration(
            hintText: 'חיפוש מוצר, למשל "חלב" או "שמפו"',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(tooltip: 'נקה חיפוש', icon: const Icon(Icons.close_rounded), onPressed: _clearSearch),
            filled: true,
            fillColor: cs.surfaceContainerHigh,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
      );

  Widget _groupPills() => ListView(
        scrollDirection: Axis.horizontal,
        physics: kScrollPhysics,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        children: [
          _TextPill('הכל', selected: _group == null, onTap: () => _pick(null)),
          if (_oursCount > 0 || _group == _ours)
            _TextPill('בשבילנו', selected: _group == _ours, onTap: () => _pick(_group == _ours ? null : _ours)),
          for (final g in _groups.keys)
            _TextPill(_shortGroup(g), selected: _group == g, onTap: () => _pick(_group == g ? null : g)),
        ],
      );

  /// Another category: from its first deal, not from the middle of the previous one.
  void _pick(String? group) {
    setState(() => _group = group);
    final top = _listTop.currentContext?.findRenderObject();
    if (top == null || !_dealsScroll.hasClients) return;
    final at = RenderAbstractViewport.of(top).getOffsetToReveal(top, 0).offset;
    if (_dealsScroll.offset > at) _dealsScroll.jumpTo(at);
  }

  /// What passes the settings, the search and the chosen category.
  ({List<Deal> good, List<Deal> complex}) _found() {
    final file = _file;
    if (file == null) return (good: const [], complex: const []);
    final filter = Filter(query: _query, groupCats: _group == null ? null : _groups[_group]);
    var good = goodDeals(file.deals, s, filter);
    var complex = complexDeals(file.deals, s, filter);
    final codes = _ourCodes();
    // of every category, so the word stays in its place while another one is chosen
    _oursCount = goodDeals(file.deals, s, Filter(query: _query)).where((d) => _isOurs(d, codes)).length;
    if (_group == _ours) {
      good = good.where((d) => _isOurs(d, codes)).toList();
      complex = complex.where((d) => _isOurs(d, codes)).toList();
    }
    return (good: good, complex: complex);
  }

  void _openSearch() {
    Haptics.select();
    setState(() => _searching = true);
    if (_dealsScroll.hasClients) _dealsScroll.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
  }

  void _closeSearch() {
    Haptics.select();
    _searchCtl.clear();
    setState(() {
      _searching = false;
      _query = '';
    });
  }

  /// Everything that decides which deals are shown and in what order, behind one button.
  void _openFilter() {
    Haptics.select();
    ScaffoldMessenger.of(context).clearSnackBars();
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => ListenableBuilder(
        listenable: s,
        builder: (context, _) => StatefulBuilder(builder: (context, refresh) {
          final (:good, :complex) = _found();
          final tt = Theme.of(context).textTheme;
          Widget title(String t) => Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 4), child: Text(t, style: tt.titleSmall));
          Widget pills(List<Widget> children) =>
              Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Wrap(children: children));
          void show(int segment) {
            setState(() => _segment = segment);
            refresh(() {});
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                title('מה להציג'),
                pills([
                  _TextPill('מבצעים · ${good.length}', selected: _segment == 0, onTap: () => show(0)),
                  _TextPill('מתנות ומורכבים · ${complex.length}', selected: _segment == 1, onTap: () => show(1)),
                ]),
                title('מה קודם'),
                pills([
                  for (final e in sortLabels.entries)
                    _TextPill(e.value, selected: s.sort == e.key, onTap: () => s.setSort(e.key)),
                ]),
                title('הנחה של לפחות ${s.minPct.round()}%'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Slider(
                    value: s.minPct.clamp(10, 80),
                    min: 10,
                    max: 80,
                    divisions: 14,
                    label: '${s.minPct.round()}%',
                    semanticFormatterCallback: (v) => 'הנחה של לפחות ${v.round()} אחוז',
                    onChanged: (v) {
                      if (v.round() != s.minPct.round()) Haptics.select();
                      s.setThresholds(pct: v);
                    },
                  ),
                ),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  leading: const Icon(Icons.settings_outlined),
                  title: const Text('כל ההגדרות'),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () {
                    Navigator.of(sheet).pop();
                    _openSettings();
                  },
                ),
              ]),
            ),
          );
        }),
      ),
    );
  }

  /// Short labels so tiles stay compact.
  String _shortGroup(String g) => const {
        'מוצרי חלב וביצים': 'חלב וביצים',
        'פירות וירקות': 'פירות וירקות',
        'חטיפים ומתוקים': 'מתוקים',
        'בית וטיפוח': 'בית וטיפוח',
        'לחם ומאפים': 'לחם',
        'בשר ודגים': 'בשר ודגים',
      }[g] ??
      g;

  Widget _hero(List<Deal> good) {
    // strongest deals that don't need a coupon/insurance, falling back to anything
    var top = good.where((d) => !d.tags.contains('insurance') && !d.tags.contains('coupon')).toList();
    if (top.length < 3) top = List.of(good);
    top.sort((a, b) => b.pct.compareTo(a.pct));
    top = top.take(6).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: SizedBox(
        // grows with the phone's text size so the big numbers never overflow the card; measured by a text-sized
        // number, because Android 14+ enlarges big sizes less
        height: (MediaQuery.textScalerOf(context).scale(15) * 10).clamp(150.0, 320.0),
        child: PageView.builder(
          controller: _heroCtl,
          padEnds: false,
          physics: kScrollPhysics,
          itemCount: top.length,
          itemBuilder: (_, i) => Padding(
            padding: EdgeInsetsDirectional.only(start: i == 0 ? 16 : 6, end: 6),
            child: _HeroCard(deal: top[i], storeName: s.storeName),
          ),
        ),
      ),
    );
  }

  Widget _errorView() => _EmptyView(text: _error!, action: 'נסה שוב', onAction: _load, icon: Icons.wifi_off_rounded);

  void _clearSearch() {
    Haptics.select();
    _searchCtl.clear();
    setState(() {
      _query = '';
      _group = null;
    });
  }

  String _relTime(DateTime t) {
    final l = t.toLocal();
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final hm = '${two(l.hour)}:${two(l.minute)}';
    final days = calendarDays(l, now);
    if (days == 0) return 'היום $hm';
    if (days == 1) return 'אתמול $hm';
    return '${l.day}.${l.month} $hm';
  }

  String _fmtTime(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.day}.${l.month} ${two(l.hour)}:${two(l.minute)}';
  }
}

/// The large deals title with the store line under it. While the bar collapses the title shrinks into the
/// toolbar and the store line fades out (it stays a button to switch stores while it is visible).
class _DealsHeader extends StatelessWidget {
  final String title;
  final Widget subtitle;
  final VoidCallback onSubtitle;
  const _DealsHeader({required this.title, required this.subtitle, required this.onSubtitle});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bar = context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    var t = 1.0; // 1 = expanded, 0 = collapsed
    if (bar != null && bar.maxExtent > bar.minExtent) {
      t = ((bar.currentExtent - bar.minExtent) / (bar.maxExtent - bar.minExtent)).clamp(0.0, 1.0);
    }
    final sub = ((t - 0.5) / 0.5).clamp(0.0, 1.0); // gone before the title reaches the toolbar
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Stack(children: [
      PositionedDirectional(
        start: 20,
        end: 120, // clear of the toolbar actions
        bottom: 14 + 28 * t,
        child: Align(
          alignment: AlignmentDirectional.bottomStart,
          child: Transform.scale(
            scale: 1 + 0.4 * t,
            alignment: rtl ? Alignment.bottomRight : Alignment.bottomLeft,
            child: Semantics(
              header: true,
              child: Text(title, maxLines: 1, style: display(context, 20)),
            ),
          ),
        ),
      ),
      if (sub > 0)
        PositionedDirectional(
          start: 8,
          end: 8,
          bottom: 2,
          child: IgnorePointer(
            ignoring: sub < 0.6,
            child: Opacity(
              opacity: sub,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: cs.onSurfaceVariant,
                    minimumSize: const Size(48, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  icon: const Icon(Icons.storefront_outlined, size: 18),
                  label: subtitle,
                  onPressed: onSubtitle,
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

class _HeaderDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  final double height;
  _HeaderDelegate({required this.child, this.height = 60});

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => SizedBox.expand(child: child);

  @override
  bool shouldRebuild(_HeaderDelegate old) => true;
}

/// A new version, on every tab until it is installed or put off: the app no longer opens on the deals.
class _UpdateLine extends StatelessWidget {
  final String name;
  final VoidCallback onUpdate, onLater;
  const _UpdateLine({required this.name, required this.onUpdate, required this.onLater});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ColoredBox(
      color: cs.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 20, end: 4),
        child: Row(children: [
          Expanded(child: Text('גרסה חדשה $name זמינה', style: TextStyle(color: cs.onSurface))),
          TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: onUpdate, child: const Text('עדכן')),
          IconButton(tooltip: 'אחר כך', icon: const Icon(Icons.close_rounded, size: 20), onPressed: onLater),
        ]),
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final IconData icon;
  const _EmptyView({required this.text, this.action, this.onAction, this.icon = Icons.local_offer_outlined});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(40),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, size: 48, color: cs.outline),
        const SizedBox(height: 12),
        Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
        if (action != null) ...[
          const SizedBox(height: 16),
          FilledButton.tonal(onPressed: onAction, child: Text(action!)),
        ],
      ]),
    );
  }
}

class _Notice extends StatelessWidget {
  final String text;
  final String action;
  final VoidCallback onAction;
  const _Notice({required this.text, required this.action, required this.onAction});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
      decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Expanded(child: Text(text, style: TextStyle(color: cs.onSurface))),
        TextButton(onPressed: onAction, child: Text(action)),
      ]),
    );
  }
}

/// A choice written in words: quiet until it is the chosen one.
class _TextPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _TextPill(this.label, {required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Pressable(
      selected: selected,
      pressedScale: 0.96,
      onTap: () {
        Haptics.select();
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: AnimatedContainer(
            duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
                color: cs.secondaryContainer.withValues(alpha: selected ? 1 : 0), borderRadius: BorderRadius.circular(20)),
            child: Text(label,
                softWrap: false,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? cs.onSecondaryContainer : cs.onSurfaceVariant,
                )),
          ),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  final Deal deal;
  final String storeName;
  const _HeroCard({required this.deal, required this.storeName});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final it = deal.best;
    final condition = conditionText(deal);
    // One warm surface for every card: the ink of the snackbars in light mode, a lifted step in dark mode.
    // The discount is in brand red, and the product itself has the other half.
    final bg = dark ? cs.surfaceContainerHighest : cs.inverseSurface;
    final fg = dark ? cs.onSurface : cs.onInverseSurface;
    final muted = fg.withValues(alpha: 0.68);
    const red = Color(0xFFFF6B6B); // the brand red used on dark surfaces (see pctColor)
    // large text on a narrow phone: the words need the card's width, so the photo goes back to a corner
    final roomy = roomyRow(context);
    final words = [
      FittedBox(
        fit: BoxFit.scaleDown, // "62%" never breaks in two
        child: Text('${deal.pct.round()}%',
            textDirection: TextDirection.ltr,
            semanticsLabel: '${deal.pct.round()} אחוז הנחה',
            style: display(context, 36, color: red)),
      ),
    ];
    final offer = [
      Text(deal.desc,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w600, height: 1.25)),
      const SizedBox(height: 2),
      Text(
          [
            '${offerText(deal)}, במקום ${nis(it.regular * (deal.buyQty > 1 ? deal.buyQty : 1))}',
            if (condition.isNotEmpty) condition,
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: muted, fontSize: 13)),
    ];
    Widget column(List<Widget> children) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    return Pressable(
      onTap: () => showDealSheet(context, deal, storeName),
      child: Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), color: bg),
        child: roomy
            ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 12, 14),
                    child: column([...words, const Spacer(), ...offer]),
                  ),
                ),
                // the photo has the card's whole end, edge to edge but for a thin frame
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: LayoutBuilder(
                    builder: (_, c) => ProductImage(
                      code: it.code,
                      size: 116,
                      height: c.maxHeight,
                      fallback: CategoryTile.forDeal(deal, size: 116, height: c.maxHeight),
                    ),
                  ),
                ),
              ])
            : Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: column([
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: column(words)),
                    const SizedBox(width: 12),
                    ProductImage(code: it.code, size: 56, fallback: CategoryTile.forDeal(deal, size: 56)),
                  ]),
                  const Spacer(),
                  ...offer,
                ]),
              ),
      ),
    );
  }
}

/// The shape of a deal's row while the first load runs: static, no shimmer.
class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    final block = Theme.of(context).colorScheme.surfaceContainerHigh;
    Widget bar(double w, double h) =>
        Container(width: w, height: h, decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(6)));
    final photo = cardPhoto(context);
    return Semantics(
      label: 'טוען מבצעים',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(children: [
          Container(width: photo, height: photo, decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(14))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              bar(double.infinity, 14),
              const SizedBox(height: 10),
              bar(96, 18),
            ]),
          ),
        ]),
      ),
    );
  }
}
