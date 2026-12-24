import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../aisle_order.dart';
import '../already_on_list.dart';
import '../alternatives.dart';
import '../catalog.dart';
import '../category_style.dart';
import '../data.dart';
import '../list_match.dart';
import '../logic.dart';
import '../history.dart';
import '../household_invite.dart';
import '../models.dart';
import '../notify_permission.dart';
import '../on_the_way.dart';
import '../product_image.dart';
import '../quick_add.dart';
import '../settings.dart';
import '../shopping.dart';
import '../swap_locks.dart';
import '../sync_strip.dart';
import '../total_path.dart';
import '../ui.dart';
import '../budget.dart';
import 'budget_recipes.dart';
import 'compare_sheet.dart';
import 'deal_card.dart';
import 'household_sheet.dart';
import 'prices_screen.dart';
import 'row_motion.dart';
import 'receipt_screen.dart';
import 'scan_screen.dart';
import 'store_mode_screen.dart';
import 'total_sheet.dart';
import '../voice.dart';
import '../shared_text.dart';
import 'paste_sheet.dart';
import '../weekly_deck.dart';
import 'weekly_deck_screen.dart';

/// Set by the "סריקה לרשימה" app shortcut; the list screen opens the scanner and clears it.
final listScanRequested = ValueNotifier<bool>(false);

/// Shared shopping list with catalog search, promo marks and an estimated total.
class ListScreen extends StatefulWidget {
  final Settings settings;
  final Api api;
  final DealsFile? file;
  final int loads; // goes up each time the deals came from the network
  final VoidCallback? onSettings; // the app opens here, so the settings are in this menu
  const ListScreen(
      {super.key, required this.settings, required this.api, required this.file, this.loads = 0, this.onSettings});

  @override
  State<ListScreen> createState() => _ListScreenState();
}

class _ListScreenState extends State<ListScreen> with WidgetsBindingObserver {
  final _ctl = TextEditingController();
  final _focus = FocusNode();
  Catalog? _catalog;
  bool _finishing = false;
  String _q = '';
  late Map<String, Deal> _dealsById = liveDealsById(widget.file?.deals ?? const []);

  /// The same deals for the paste sheet, which can be open while they load (a list shared to a closed app).
  late final _dealsNow = ValueNotifier(_dealsById);
  /// Goes up after the prices, deals or departments changed: store mode is another route and redraws on it.
  final _pricesNow = ValueNotifier(0);
  int _catsVersion = CategoryStyles.version;
  late String _store = widget.settings.storeId;
  late String _hiddenKey = _skipKey;

  String get _skipKey => (_skip.toList()..sort()).join(',');

  ShoppingList get sl => ShoppingList.instance;

  late final _motion = RowMotion(_changed);

  // per-catalog caches, reset in _resetCaches()
  final _dealsForText = <String, List<Deal>>{};
  final _deptOf = <String, String>{};
  final _catOfText = <String, String?>{};

  void _resetCaches() {
    _catOfText.clear();
    _dealsForText.clear();
    _deptOf.clear();
    _basketCache.clear();
  }

  /// Deals on a free-text item ("חלב"), so the list shows what is on sale even before picking a product.
  List<Deal> _textDeals(ListItem i) => i.code != null
      ? const []
      : _dealsForText.putIfAbsent(
          i.name, () => dealsMatchingText(i.name, _dealsById.values, hiddenTags: _skip));

  /// Store department of an item: its product's category group, or the best catalog match for free text.
  String _dept(ListItem i) => _deptOf.putIfAbsent(i.code ?? 'name:${i.name}', () {
        final c = _catalog;
        if (c == null) return otherDepartment;
        final p = i.code != null ? c.byCode[i.code] : (c.search(i.name, limit: 1).firstOrNull);
        for (final cat in p?.cats ?? const <String>[]) {
          final g = CategoryStyles.groupOfCat(cat);
          if (g != null) return g;
        }
        return otherDepartment;
      });

  /// Coupons / insurance perks need extra steps, so the estimate ignores them (plus anything the user hid).
  Set<String> get _skip => {...widget.settings.hiddenTags, 'coupon', 'insurance'};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    sl.addListener(_changed);
    _focus.addListener(_changed);
    AisleOrder.instance.addListener(_changed);
    sl.pull(); // polling for household changes is started and stopped by the tab bar
    _loadCatalog();
    _maybeOfferNotify();
    listScanRequested.addListener(_onScanRequest);
    sharedListText.addListener(_onSharedText);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onScanRequest();
      _onSharedText();
    });
  }

  bool _keyboard = false;

  /// The keyboard was put away (Android's back): the field lets go too, or it would come up again on the way back
  /// from the next screen.
  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final open = View.of(context).viewInsets.bottom > 0;
    if (_keyboard && !open && _focus.hasFocus) _focus.unfocus();
    _keyboard = open;
  }

  void _onScanRequest() {
    if (!listScanRequested.value || !mounted || _scanning) return; // [_scan] looks again when the camera closes
    listScanRequested.value = false;
    _scan();
  }

  bool _offerNotify = false;

  /// Decided once, as the list opens, so the offer never pops in under a finger later on.
  Future<void> _maybeOfferNotify() async {
    final offer = await NotifyPermission.instance.takeOffer(hasList: sl.items.any((i) => !i.done));
    if (offer && mounted) setState(() => _offerNotify = true);
  }

  bool _loadingCatalog = false;
  PriceHistory? _history; // for "cheaper / dearer since you added it"

  void _loadCatalog() {
    final store = widget.settings.storeId;
    _loadingCatalog = true;
    _showCatalogs(store).whenComplete(() => _loadingCatalog = false);
    widget.api.history(store).then((h) {
      if (mounted && store == widget.settings.storeId) setState(() => _history = h);
    }).catchError((_) {});
  }

  /// The saved prices at once, then the current ones.
  Future<void> _showCatalogs(String store) async {
    try {
      await for (final c in widget.api.catalogs(store, have: _catalog)) {
        await Fingers.up(); // store mode may be open on top
        if (!mounted || store != widget.settings.storeId) return;
        if (identical(_catalog, c)) continue;
        setState(() {
          _catalog = c;
          _resetCaches();
        });
        _pricesNow.value++;
      }
    } catch (_) {}
  }

  /// The unit price moved by 5%+ since the item was put on the list (a deal started or ended, a price change).
  ({double then, bool cheaper})? _sinceAdded(ListItem i, ({double price, Deal? deal, DealItem? item})? ep) {
    final h = _history, code = i.code;
    if (h == null || code == null || ep == null || i.done) return null;
    final added = DateTime.fromMillisecondsSinceEpoch(i.added);
    if (calendarDays(added, DateTime.now()) < 1) return null;
    final ph = h.of(code);
    final then = ph == null ? null : priceOn(ph, added);
    if (then == null || then <= 0) return null;
    final now = ep.price;
    if (now <= then * 0.95) return (then: then, cheaper: true);
    if (now >= then * 1.05) return (then: then, cheaper: false);
    return null;
  }

  /// Kept alive in a tab: when the store or the day's data changes, refresh what depends on it (keeping the search).
  @override
  void didUpdateWidget(covariant ListScreen old) {
    super.didUpdateWidget(old);
    final newCats = _catsVersion != CategoryStyles.version; // departments worked out without them are wrong
    if (newCats) {
      _catsVersion = CategoryStyles.version;
      _resetCaches();
    }
    if (!identical(old.file, widget.file)) {
      _dealsById = liveDealsById(widget.file?.deals ?? const []);
      _resetCaches();
    }
    if (newCats || !identical(old.file, widget.file)) {
      // after the frame: an open sheet or store mode can't be rebuilt from here
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _dealsNow.value = _dealsById;
        _pricesNow.value++;
      });
    }
    if (_catalog == null && !_loadingCatalog && _store == widget.settings.storeId) {
      _loadCatalog(); // an earlier load failed (offline): try again when the tab is rebuilt
    }
    if (_hiddenKey != _skipKey) {
      _hiddenKey = _skipKey; // hidden deal types changed in settings: alternatives and deal marks depend on them
      _resetCaches();
    }
    final g0 = old.file?.generated, g1 = widget.file?.generated;
    // new data, or the network is back and these prices are an older saved copy (or none)
    final check = widget.loads != old.loads || (g0 != null && g1 != null && g0 != g1);
    if (_store != widget.settings.storeId || (check && (_catalog == null || _catalog!.generated != g1))) {
      if (_store != widget.settings.storeId) _catalog = null; // totals from the old store would be wrong
      _store = widget.settings.storeId;
      _loadCatalog();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    listScanRequested.removeListener(_onScanRequest);
    sharedListText.removeListener(_onSharedText);
    _dealsNow.dispose();
    _pricesNow.dispose();
    sl.removeListener(_changed);
    _motion.dispose();
    AisleOrder.instance.removeListener(_changed);
    _ctl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// True when it said that this was already on the list.
  Future<bool> _add(String name, {String? code}) async {
    if (name.trim().isEmpty) return false;
    Haptics.commit();
    _ctl.clear();
    setState(() => _q = '');
    final grown = await sl.addItem(name.trim(), code: code);
    if (!mounted) return false;
    return sayAlreadyOnList(ScaffoldMessenger.of(context), grown,
        weighted: _catalog?.byCode[code]?.weighted ?? false);
  }

  /// From the search field: it is ready for the next product.
  void _addTyped(String name, {String? code}) {
    if (name.trim().isEmpty) return;
    _add(name, code: code);
    _focus.requestFocus();
  }

  Future<void> _voice() async {
    final t = await listenOnce(context);
    if (t == null || !mounted) return;
    _ctl.text = t;
    setState(() => _q = t);
    _focus.requestFocus();
  }

  /// Item details: for a product, prices and cheaper alternatives (with "החלף"); for free text, matching deals.
  void _openItem(ListItem row) {
    final i = sl.items.where((x) => x.id == row.id).firstOrNull ?? row; // not the copy a moving row is drawn from
    final p = i.code == null ? null : _catalog?.byCode[i.code];
    if (p != null) {
      showProductSheet(context, p,
          settings: widget.settings,
          api: widget.api,
          dealsById: _dealsById,
          catalog: _catalog,
          onReplace: (q) => sl.replaceItem(i.id, q.name, q.code, weighted: q.weighted),
          controls: i.done ? null : _controls(i),
          footer: _NoteTile(item: i));
      return;
    }
    Haptics.select();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      // follows the row: renaming it here (or on the other phone) brings the deals of the new name
      builder: (_) => ListenableBuilder(
        listenable: sl,
        builder: (_, __) {
          final now = sl.items.where((x) => x.id == i.id).firstOrNull ?? i;
          return _TextItemSheet(
            item: now,
            deals: _textDeals(now),
            catalog: _catalog,
            dealsById: _dealsById,
            skip: _skip,
            storeName: widget.settings.storeName,
            controls: i.done ? null : _controls(i),
          );
        },
      ),
    );
  }

  /// What the row leaves out, at the top of the item's sheet: how many, completing a deal, what changed, delete.
  Widget _controls(ListItem item) => ListenableBuilder(
        listenable: sl,
        builder: (context, _) {
          final i = sl.items.where((x) => x.id == item.id).firstOrNull;
          if (i == null || i.done) return const SizedBox.shrink(); // the partner took it, or removed it
          final cs = Theme.of(context).colorScheme;
          final small = Theme.of(context).textTheme.bodyMedium;
          final ep = _priceOf(i);
          final need = _missingForDeal(i, ep);
          final moved = _sinceAdded(i, ep);
          final cap = _dealCap(i, ep);
          final coupon = _couponText(i, ep);
          final cost = _costOf(i)?.cost;
          void delete() {
            Navigator.of(context).pop();
            _removeWithUndo(i);
          }

          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _qty(i),
                  if (cost != null)
                    Text('ברשימה: ${nis(cost)}', style: small?.copyWith(fontWeight: FontWeight.w700)),
                  TextButton.icon(
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    label: const Text('מחיקה'),
                    onPressed: delete,
                  ),
                ],
              ),
              if (need > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 4),
                  child: FilledButton.tonal(
                    style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: () {
                      Haptics.commit();
                      sl.setQty(i.id, i.qty + need);
                    },
                    child: Text('להוסיף $need ולקבל ${offerText(ep!.deal!)}', textAlign: TextAlign.center),
                  ),
                ),
              if (cap != null && i.qty > cap)
                Text('המבצע עד $cap יח׳, השאר במחיר מלא',
                    style: small?.copyWith(color: cs.error, fontWeight: FontWeight.w600)),
              if (coupon != null) Text(coupon, style: small?.copyWith(color: cs.primary)),
              if (moved != null)
                Text(moved.cheaper ? 'ירד מ־${nis(moved.then)} מאז שהוספת' : 'עלה מ־${nis(moved.then)} מאז שהוספת',
                    style: small?.copyWith(color: moved.cheaper ? saveGreen(context) : cs.onSurfaceVariant)),
              if (_byOther(i)) Text('הוסיף/ה: ${i.by}', style: small?.copyWith(color: cs.onSurfaceVariant)),
            ]),
          );
        },
      );

  bool _byOther(ListItem i) => sl.household != null && i.by.isNotEmpty && i.by != sl.me;

  /// How many units the deal covers at most; null when it has no limit.
  int? _dealCap(ListItem i, ({double price, Deal? deal, DealItem? item})? ep) {
    final d = ep?.deal;
    return d == null || d.limit == null || i.kg != null ? null : dealUnits(d, 1 << 20);
  }

  /// The row's one line: the price with what it depends on, and the one more thing that matters most.
  /// The rest is in the item's sheet.
  ({String? price, String? more, bool deal, bool warn}) _rowInfo(ListItem i) {
    final ep = _priceOf(i), c = _costOf(i), d = ep?.deal;
    final onDeal = c != null && d != null && c.saved > 0;
    // a price that needs something from the family is never written without it
    final terms = [
      if (d != null && d.tags.contains('club')) 'לחברי מועדון',
      if (d != null && d.tags.contains('credit')) 'באשראי',
      if (d?.minBasket != null) 'בקנייה מעל ${nis(d!.minBasket!)}' else if (d != null && d.tags.contains('minBasket')) 'מותנה בסכום קנייה',
    ].join(', ');
    final price = c == null ? null : [nis(c.cost), if (onDeal && terms.isNotEmpty) terms].join(' ');
    if (i.done) return (price: price, more: null, deal: false, warn: false);
    final cap = _dealCap(i, ep);
    if (cap != null && i.qty > cap) {
      return (price: price, more: 'המבצע עד $cap יח׳, השאר במחיר מלא', deal: true, warn: true);
    }
    final need = _missingForDeal(i, ep);
    final text = _textDeals(i);
    final more = _couponText(i, ep) ??
        (need > 0
            ? ['עוד $need ומקבלים ${offerText(d!)}', if (!onDeal && terms.isNotEmpty) terms].join(' ')
            : onDeal
                ? (d.buyQty > 1 ? offerText(d) : 'במבצע')
                : text.isEmpty
                    ? null
                    : text.length == 1
                        ? 'יש מבצע על זה'
                        : '${text.length} מבצעים על זה');
    // free text matches by the name only, so it doesn't get the colour of a sure deal
    return (price: price, more: more, deal: text.isEmpty, warn: false);
  }

  /// "סיימתי": saves what is in the cart as a trip (for the monthly budget) and clears it, with undo.
  /// [from]: store mode, when finishing there; it closes once the question is answered, and stays on "not yet".
  Future<void> _finishTrip(List<ListItem> done, {Route<void>? from}) async {
    if (_finishing) return; // a second tap while the first is still saving would count the trip twice
    if (_catalog == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('המחירים עוד נטענים, נסה שוב בעוד רגע')));
      return;
    }
    _finishing = true;
    try {
      await _saveTrip(done, from);
    } finally {
      _finishing = false;
    }
  }

  Future<void> _saveTrip(List<ListItem> done, Route<void>? from) async {
    Haptics.commit();
    var total = 0.0, saved = 0.0, unpriced = 0;
    final lines = <TripLine>[]; // kept with the trip, to put it back on the list later
    // only what is in the cart was bought: items left on the list don't complete a "2 ב־X" deal
    final cart = _basket(done);
    for (final i in done) {
      final c = cart[i.id];
      if (lines.length < Trip.maxLines) {
        lines.add(TripLine(i.name, code: i.code, qty: i.qty, kg: i.kg, cost: c?.cost));
      }
      if (c == null) {
        unpriced++;
        continue;
      }
      total += c.cost;
      saved += c.saved;
    }
    // the estimate misses free-text and pasted items, so ask what the till said (one tap to skip)
    final ask = await askPaid(context, estimate: total, unpriced: unpriced, finishing: true);
    // closed without a button (back, or a notification tap that pops to the first route): cancel, the cart stays
    if (ask == null || !mounted) return;
    if (from != null && from.isCurrent) Navigator.of(context).pop();
    final paid = ask.paid;
    final trip = Trip(DateTime.now(), total, saved, done.length, paid: paid, lines: lines);
    final unsaved = total <= 0 && paid == null; // nothing to count in the budget
    if (!unsaved) await Budget.instance.addTrip(trip);
    // only what was in the cart when "סיימתי" was pressed: the partner may have ticked more since
    final cleared = await sl.removeDone([for (final i in done) i.id]);
    if (!mounted) return;
    void undo() {
      if (!unsaved) Budget.instance.removeTripAt(trip.at);
      for (final i in cleared) {
        sl.restore(i);
      }
    }

    // store mode's waiting news too: the undo must be there at once
    final messenger = ScaffoldMessenger.of(context)..clearSnackBars();
    final undone = await showNewReceipt(context,
        trip: trip, storeName: widget.settings.storeName, onUndo: undo, unsaved: unsaved);
    if (!mounted) return;
    if (undone) {
      if (from != null) _storeMode(); // "עוד לא סיימנו": back to the shopping it came from
      return;
    }
    // closed: the undo stays a moment longer, as the receipt may have been closed by mistake
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text(unsaved ? 'העגלה נוקתה' : 'נשמרה קנייה של ${nis(trip.spend)}'),
        action: SnackBarAction(label: 'בטל', onPressed: undo),
      ));
  }

  void _storeMode() {
    Haptics.select();
    late final FluidRoute<void> route;
    route = FluidRoute(
      builder: (_) => StoreModeScreen(
        prices: _pricesNow,
        department: _dept,
        lookup: (code) => _catalog?.scanned(code),
        productPrice: (p) => nis(effectivePrice(p, _dealsById, skipTags: _skip).price),
        costs: _scanCosts,
        search: _search,
        suggestion: _suggestion,
        meaning: (p, open) => _catalog == null ? null : rowMeaning(p, open, _catalog!),
        cost: (i) {
          // the cart total counts deal groups among what is in the cart, and the row asked about (just ticked)
          return _basket(sl.items.where((x) => x.done || x.id == i.id))[i.id]?.cost;
        },
        onFinish: () => _finishTrip(sl.items.where((i) => i.done).toList(), from: route),
        instead: (i, skip) {
          final c = _catalog, p = c?.byCode[i.code];
          if (c == null || p == null) return null;
          final q = shelfAlternative(p, c, _dealsById, skipTags: _skip, skip: skip);
          if (q == null) return null;
          final ep = effectivePrice(q, _dealsById, skipTags: _skip, qty: i.kg == null ? i.amount : null);
          return (name: q.name, code: q.code, weighted: q.weighted, price: nis(lineCost(ep, i.amount, byWeight: i.kg != null).cost));
        },
        onDeal: (i) => _priceOf(i)?.item != null || _textDeals(i).isNotEmpty,
        priceText: (i) {
          final p = _priceOf(i);
          if (p == null) return _textDeals(i).isEmpty ? null : 'יש מבצע על זה';
          final c = _costOf(i)!;
          return '${nis(c.cost)}${c.saved > 0 ? ' · במבצע' : p.item != null ? ' · קנו ${p.deal!.buyQty.round()} למבצע' : ''}';
        },
      ),
    );
    Navigator.of(context).push(route);
  }

  /// The open list as WhatsApp text, in store order, with prices where known.
  void _shareText(List<ListItem> open) {
    Haptics.commit();
    final items = [...open]..sort((a, b) => departmentRank(_dept(a)).compareTo(departmentRank(_dept(b))));
    final b = StringBuffer('רשימת קניות · רמי לוי ${widget.settings.storeName}\n');
    var total = 0.0;
    String? dept;
    for (final i in items) {
      if (_catalog != null && _dept(i) != dept) {
        dept = _dept(i);
        b.write('\n*$dept*\n');
      }
      final p = _priceOf(i);
      if (p != null) total += _costOf(i)!.cost;
      b.write('• ${i.title}${i.kg != null ? ' ${_kgText(i.kg!)}' : i.qty > 1 ? ' ×${i.qty}' : ''}${p?.item != null ? ' (במבצע)' : ''}${i.note.isEmpty ? '' : ' – ${i.note}'}\n');
    }
    if (total > 0) b.write('\nהערכה: ${nis(total)}');
    launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(b.toString().trim())}'),
        mode: LaunchMode.externalApplication);
  }

  /// Opens WhatsApp with the question written; the person picks who gets it and sends.
  void _askMissing(List<ListItem> open) {
    Haptics.commit();
    launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(onTheWayText(open))}'),
        mode: LaunchMode.externalApplication);
  }

  bool _scanning = false; // the app icon's shortcut can ask again while the camera is open

  /// The camera stays open: every product goes on the list as it is scanned.
  Future<void> _scan() async {
    if (_scanning) return;
    _scanning = true;
    final scans = ListScans(); // since the camera opened
    try {
      await scanMany(context,
          countText: (n) => n == 1 ? 'נוסף אחד' : 'נוספו $n', onCode: (code) => _onScanned(code, scans), costs: _scanCosts);
    } finally {
      _scanning = false;
    }
    _onScanRequest();
  }

  Future<QuickResult> _onScanned(String code, ListScans scans) async {
    final c = _catalog, p = c?.scanned(code);
    if (c == null || p == null) {
      return QuickResult(
        name: c == null ? 'הקטלוג עוד נטען' : 'המוצר לא נמצא',
        status: c == null ? 'סרקו שוב בעוד רגע' : 'הברקוד $code לא נמכר ב${widget.settings.storeName}',
        tone: QuickTone.miss,
      );
    }
    final price = nis(effectivePrice(p, _dealsById, skipTags: _skip).price);
    if (scans.has(p)) return scannedAgain(p, scans: scans, price: price);
    final alt = cheaperAlternatives(p, c, _dealsById, skipTags: _skip, limit: 1, minPct: 10).firstOrNull;
    return scanToList(p,
        scans: scans,
        price: price,
        note: alt == null ? null : 'יש דומה זול ב־${pctText(alt.pctCheaper)} ${perUnitLabel(p.unit)}');
  }

  /// "הסל של השבוע", when there is enough to build one from.
  WeeklyDeck? _week() => WeeklyDecks.instance
      .offer(catalog: _catalog, deals: _dealsById, list: sl, trips: Budget.instance.trips, skipTags: _skip);

  Future<void> _openWeek() async {
    final deck = _week();
    if (deck == null) return;
    await openWeeklyDeck(context, deck);
    if (mounted) setState(() {}); // the invitation says how far they got
  }

  /// The cost of each scanned product, counted as one basket. Null without a price.
  List<double?> _scanCosts(List<ScanLine> lines) {
    final known = [for (final l in lines) if (_catalog?.byCode[l.code] case final p?) (l: l, p: p)];
    final priced = priceBasket([
      for (final k in known) (p: k.p, amount: k.l.kg ?? k.l.qty.toDouble(), byWeight: k.l.kg != null),
    ], _dealsById, skipTags: _skip);
    final cost = {for (var i = 0; i < known.length; i++) known[i].l: priced[i].cost};
    return [for (final l in lines) cost[l]];
  }

  /// The line's real cost: full price for a single unit of a "2 ב־10" deal, or for units past the limit.
  ({double cost, double saved})? _costOf(ListItem i) {
    final b = _basket()[i.id];
    return b == null ? null : (cost: b.cost, saved: b.saved);
  }

  /// Units on the whole list (open and in the cart) that fall under the same deal: the till counts them together.
  int? _dealQty(Deal? d) {
    if (d == null || d.buyQty <= 1) return null;
    for (final b in _basket().values) {
      if (b.group != null && b.ep.deal?.id == d.id) return b.group;
    }
    return 0;
  }

  /// Units to add so the whole quantity gets the deal price ("2 ב־10" with 1 on the list → 1), 0 when complete.
  int _missingForDeal(ListItem i, ({double price, Deal? deal, DealItem? item})? p) {
    final d = p?.deal;
    if (d == null || i.kg != null || d.buyQty <= 1 || i.done) return 0;
    final buy = d.buyQty.round();
    final group = _dealQty(d) ?? i.qty; // other flavours of the same deal count too
    final rest = group % buy;
    if (rest == 0) return 0;
    final need = buy - rest;
    return dealUnits(d, group + need) > dealUnits(d, group) ? need : 0;
  }

  ({double price, Deal? deal, DealItem? item})? _priceOf(ListItem i) => _basket()[i.id]?.ep;

  final _basketCache = <String, Map<String, BasketPrice>>{};

  /// Deal and cost of every priced line among [rows] (default: the whole list), picked and costed with one group
  /// count, so a product on two deals is never charged more than its best price on its own.
  Map<String, BasketPrice> _basket([Iterable<ListItem>? rows]) {
    final c = _catalog;
    if (c == null) return const {};
    final items = [for (final x in rows ?? sl.items) if (x.code != null && c.byCode[x.code] != null) x];
    final key = '${identityHashCode(c)}|${identityHashCode(_dealsById)}|$_skipKey|'
        '${items.map((x) => '${x.id}:${x.code}:${x.qty}:${x.kg}').join(',')}';
    final hit = _basketCache[key];
    if (hit != null) return hit;
    final priced = priceBasket([
      for (final x in items) (p: c.byCode[x.code]!, amount: x.amount, byWeight: x.kg != null),
    ], _dealsById, skipTags: _skip);
    if (_basketCache.length > 8) _basketCache.clear();
    return _basketCache[key] = {for (var k = 0; k < items.length; k++) items[k].id: priced[k]};
  }

  final _leastCache = <String, double?>{};

  /// The lowest sum the draggable total can reach, null while there are no prices. Worked out once per basket.
  double? _leastTotal() {
    final c = _catalog;
    if (c == null) return null;
    final lines = _pathLines(c);
    final key = '${identityHashCode(c)}|${identityHashCode(_dealsById)}|$_skipKey|${swapLocks.value.join(',')}|'
        '${lines.map((l) => '${l.id}:${l.p.code}:${l.amount}').join(',')}';
    if (_leastCache.containsKey(key)) return _leastCache[key];
    if (_leastCache.length > 8) _leastCache.clear();
    return _leastCache[key] =
        totalPath(lines, c, _dealsById, skipTags: _skip, bought: _timesBought, locked: swapLocks.value).least;
  }

  Map<String, int> get _timesBought => {for (final b in sl.bought.values) if (b.code case final code?) code: b.count};

  List<PathLine> _pathLines(Catalog c) => [
        for (final i in sl.items)
          if (!i.done)
            if (c.byCode[i.code] case final p?) (id: i.id, p: p, amount: i.amount, byWeight: i.kg != null),
      ];

  List<Product> _search(String q) =>
      _catalog?.search(q, dealsById: _dealsById, skipTags: _skip, bought: sl.boughtCodes) ?? const [];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final open = sl.items.where((i) => !i.done).toList()..sort((a, b) => a.ts.compareTo(b.ts));
    final byDept = sl.byDepartment && _catalog != null;
    if (byDept) {
      // stable: within a department, keep the order items were added
      final order = {for (var k = 0; k < open.length; k++) open[k].id: k};
      open.sort((a, b) {
        final r = departmentRank(_dept(a)).compareTo(departmentRank(_dept(b)));
        return r != 0 ? r : order[a.id]!.compareTo(order[b.id]!);
      });
    }
    // what the rows show can lag the data while one is on its way to the cart or back; sums use the data
    _motion.sync(sl.items, animate: !reduceMotion(context));
    final shown = sl.items.where((i) => !_motion.shownDone(i)).toList()
      ..sort((a, b) => _motion.shownTs(a).compareTo(_motion.shownTs(b)));
    if (byDept) {
      final order = {for (var k = 0; k < shown.length; k++) shown[k].id: k};
      shown.sort((a, b) {
        final r = departmentRank(_dept(a)).compareTo(departmentRank(_dept(b)));
        return r != 0 ? r : order[a.id]!.compareTo(order[b.id]!);
      });
    }
    final onDeal = shown.where((i) => _priceOf(i)?.item != null || _textDeals(i).isNotEmpty).toList();
    final done = sl.items.where((i) => i.done).toList()..sort((a, b) => b.ts.compareTo(a.ts));
    final shownCart = sl.items.where(_motion.shownDone).toList()
      ..sort((a, b) => _motion.shownTs(b).compareTo(_motion.shownTs(a)));
    final suggestions = _q.length < 2
        ? const <Product>[]
        : _search(_q);

    var inCart = 0.0;
    for (final i in done) {
      inCart += _costOf(i)?.cost ?? 0;
    }
    final coupons = _couponItems(shown);
    var total = 0.0, saved = 0.0;
    var unpriced = 0;
    for (final i in open) {
      final c = _costOf(i);
      if (c == null) {
        unpriced++;
        continue;
      }
      total += c.cost;
      saved += c.saved;
    }
    // deals that only count above a basket total ("מעל 75"): how far the list is from unlocking them
    final basketGoals = <({String name, double min})>[];
    for (final i in shown) {
      final mb = _priceOf(i)?.deal?.minBasket;
      if (mb != null && mb > total + inCart && !basketGoals.any((g) => g.min == mb && g.name == i.title)) {
        basketGoals.add((name: i.title, min: mb));
      }
    }
    basketGoals.sort((a, b) => a.min.compareTo(b.min));

    final goals = _catalog == null ? const <({String name, double min})>[] : basketGoals;

    Widget inset(Widget w) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: w);
    return Scaffold(
      backgroundColor: cs.surface, // one sheet: rows are told apart by a thin line, not by cards
      appBar: AppBar(
        title: const Text('רשימת קניות'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'עוד',
            onSelected: (v) => switch (v) {
              'store' => _storeMode(),
              'order' => sl.setByDepartment(!sl.byDepartment),
              'settings' => widget.onSettings!(),
              'finish' => _finishTrip(done),
              'share' => _shareText(open),
              'onTheWay' => _askMissing(open),
              'budget' => showBudgetSheet(context,
                  history: widget.api.history(widget.settings.storeId),
                  catalog: _catalog,
                  onProduct: (p) {
                    Navigator.of(context).pop(); // the budget would cover what the product's sheet has to say
                    showProductSheet(context, p,
                        settings: widget.settings, api: widget.api, dealsById: _dealsById, catalog: _catalog);
                  }),
              'paste' => _pasteList(),
              'week' => _openWeek(),
              'claude' => _claudePrompt(open),
              _ => showRecipesSheet(context, catalog: _catalog, dealsById: _dealsById, skip: _skip),
            },
            itemBuilder: (_) => [
              if (open.isNotEmpty) ...const [
                PopupMenuItem(
                    value: 'store', child: ListTile(leading: Icon(Icons.shopping_cart_checkout_rounded), title: Text('אני בסופר'))),
                PopupMenuItem(value: 'share', child: ListTile(leading: Icon(Icons.send_rounded), title: Text('שלח בוואטסאפ'))),
              ],
              // the button beside "בעגלה" is below all the open rows
              if (done.isNotEmpty)
                const PopupMenuItem(value: 'finish', child: ListTile(leading: Icon(Icons.check_rounded), title: Text('סיימתי'))),
              if (open.length > 1)
                PopupMenuItem(
                    value: 'order',
                    child: ListTile(
                        leading: Icon(sl.byDepartment ? Icons.schedule_rounded : Icons.storefront_outlined),
                        title: Text(sl.byDepartment
                            ? 'לפי סדר ההוספה'
                            : AisleOrder.instance.isLearned
                                ? 'לפי הסדר שלכם בסופר'
                                : 'לפי מחלקות בסופר'))),
              if (_week() != null)
                const PopupMenuItem(value: 'week', child: ListTile(leading: Icon(Icons.style_outlined), title: Text('הסל של השבוע'))),
              const PopupMenuItem(
                  value: 'onTheWay',
                  child: ListTile(leading: Icon(Icons.directions_walk_rounded), title: Text('אני בדרך, חסר משהו?'))),
              const PopupMenuItem(
                  value: 'paste', child: ListTile(leading: Icon(Icons.content_paste_rounded), title: Text('הדבקת רשימה'))),
              const PopupMenuItem(
                  value: 'claude', child: ListTile(leading: Icon(Icons.auto_awesome_outlined), title: Text('תכנון עם Claude'))),
              const PopupMenuItem(value: 'recipes', child: ListTile(leading: Icon(Icons.menu_book_rounded), title: Text('מתכונים'))),
              const PopupMenuItem(
                  value: 'budget', child: ListTile(leading: Icon(Icons.account_balance_wallet_outlined), title: Text('תקציב והוצאות'))),
              if (widget.onSettings != null)
                const PopupMenuItem(
                    value: 'settings', child: ListTile(leading: Icon(Icons.settings_outlined), title: Text('הגדרות'))),
            ],
          ),
          if (sl.canShare)
            IconButton(
              tooltip: 'שיתוף עם הבית',
              icon: Icon(sl.household != null ? Icons.group_rounded : Icons.group_add_outlined),
              onPressed: () => showHouseholdSheet(context),
            ),
        ],
      ),
      body: Column(children: [
        const SyncStrip(what: 'השינויים'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
            controller: _ctl,
            focusNode: _focus,
            textInputAction: TextInputAction.done,
            // Enter adds and leaves the keyboard open for the next product; on an empty field it closes it
            onEditingComplete: () {
              if (_ctl.text.trim().isEmpty) _focus.unfocus();
            },
            onChanged: (v) => setState(() => _q = v.trim()),
            onSubmitted: _addTyped,
            decoration: InputDecoration(
              hintText: 'מה צריך לקנות?',
              prefixIcon: const Icon(Icons.add_shopping_cart_rounded),
              suffixIcon: _q.isEmpty
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      if (_focus.hasFocus)
                        IconButton(tooltip: 'הוספה בקול', icon: const Icon(Icons.mic_none_rounded), onPressed: _voice),
                      IconButton(
                          tooltip: 'סריקת ברקוד', icon: const Icon(Icons.qr_code_scanner_rounded), onPressed: _scan),
                    ])
                  : IconButton(tooltip: 'הוסף', icon: const Icon(Icons.keyboard_return_rounded), onPressed: () => _addTyped(_ctl.text)),
              filled: true,
              fillColor: cs.surfaceContainerHigh,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
        ),
        // the regulars come up with the field, and on an empty list: otherwise the list itself starts here
        if (_q.isEmpty && (_focus.hasFocus || open.isEmpty)) _staplesRow(),
        Expanded(
          child: suggestions.isNotEmpty
              ? _suggestions(suggestions)
              : (open.isEmpty && done.isEmpty)
                  ? _empty(tt, cs)
                  : ListView(
                      physics: kScrollPhysics,
                      padding: const EdgeInsets.only(top: 4, bottom: 24),
                      children: [
                        if (_offerNotify) inset(NotifyOffer(onClose: () => setState(() => _offerNotify = false))),
                        // one line for deals and coupons; without a coupon to clip it waits for the offer above
                        if (coupons.isNotEmpty || ((onDeal.isNotEmpty || goals.isNotEmpty) && !_offerNotify))
                          _dealsLine(onDeal, coupons, goals, total + inCart),
                        for (var k = 0; k < shown.length; k++) ...[
                          if (byDept && (k == 0 || _dept(shown[k]) != _dept(shown[k - 1])))
                            inset(_deptHeader(_dept(shown[k]), first: k == 0, top: k == 0)),
                          _movingRow(shown[k]),
                        ],
                        if (done.isNotEmpty || shownCart.isNotEmpty)
                          Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 16, 4),
                            // large text on a narrow phone: the button goes under the sum
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              children: [
                                Text(
                                    ['בעגלה · ${done.isEmpty ? shownCart.length : done.length}', if (inCart > 0) '${nis(inCart)} עד עכשיו'].join(' · '),
                                    style: tt.titleSmall),
                                // as in store mode: saves the trip and clears what is in the cart
                                FilledButton.tonalIcon(
                                  icon: const Icon(Icons.check_rounded, size: 18),
                                  label: const Text('סיימתי'),
                                  onPressed: done.isEmpty ? null : () => _finishTrip(done),
                                ),
                              ],
                            ),
                          ),
                        for (final i in shownCart) _movingRow(i),
                      ],
                    ),
        ),
        if (open.isNotEmpty) _totalBar(total, saved, unpriced, open.length, inCart),
      ]),
    );
  }

  static const _emptyActionSize = Size(200, 44);

  // scrolls when it doesn't fit: small phone, large text, open keyboard
  Widget _empty(TextTheme tt, ColorScheme cs) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_week() case final week?) ...[
              WeeklyDeckOffer(deck: week, onOpen: _openWeek),
            ] else ...[
              Icon(Icons.shopping_basket_outlined, size: 52, color: cs.outline),
              const SizedBox(height: 12),
              Text('הרשימה ריקה', style: tt.titleMedium),
              const SizedBox(height: 6),
              Text(
                'כתבו מוצר למעלה או הוסיפו מהמבצעים',
                textAlign: TextAlign.center,
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 20),
            // the deck is the one main action then, and the scanner is in the field above
            if (_week() != null)
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                label: const Text('הדבקה מוואטסאפ'),
                onPressed: _pasteList,
              )
            else
            // the fastest ways to fill an empty list, right where the eye is; one width, so stacked on a
            // phone they read as a pair, side by side when there is room
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: _emptyActionSize),
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                label: const Text('הדבקה מוואטסאפ'),
                onPressed: _pasteList,
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: _emptyActionSize),
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                label: const Text('סריקת ברקוד'),
                onPressed: _scan,
              ),
            ]),
            if (Budget.instance.lastWithLines case final last?) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                icon: const Icon(Icons.history_rounded, size: 18),
                label: const Text('כמו בפעם הקודמת'),
                onPressed: () async {
                  final ids = await addTripToList(last);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(SnackBar(
                      persist: false,
                      content: Text('${tripAddedText(ids.length)}, מהקנייה של ${last.at.day}.${last.at.month}'),
                      action: ids.isEmpty ? null : SnackBarAction(label: 'בטל', onPressed: () => sl.removeAll(ids)),
                    ));
                },
              ),
            ],
            if (sl.canShare && sl.household == null) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                icon: const Icon(Icons.group_add_outlined, size: 18),
                label: const Text('להצטרף לרשימה של המשפחה'),
                onPressed: () => showHouseholdSheet(context),
              ),
            ],
          ]),
        ),
      );

  Widget _suggestions(List<Product> list) {
    return ListView(
      physics: kScrollPhysics,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      children: [
        ListTile(
          leading: const Icon(Icons.edit_note_rounded),
          title: Text('הוסף "$_q"'),
          subtitle: const Text('בלי לבחור מוצר מסוים'),
          onTap: () => _addTyped(_q),
        ),
        for (final p in list) _suggestion(p, () => _addTyped(p.name, code: p.code)),
      ],
    );
  }

  /// A search result, here and in store mode's add sheet.
  Widget _suggestion(Product p, VoidCallback onTap) => Builder(builder: (context) {
        final ep = effectivePrice(p, _dealsById, skipTags: _skip);
        final c = p.cats.isEmpty ? null : p.cats.first;
        return ListTile(
          leading: ProductImage(
            code: p.code,
            size: 44,
            fallback: CategoryTile(icon: CategoryStyles.iconOfCat(c), color: CategoryStyles.colorOfCat(c), size: 44),
          ),
          title: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text([
            '${nis(ep.price)}',
            if (ep.item != null) 'במבצע (במקום ${nis(p.price)})',
            if (p.perUnit != null && unitLabel(p.unit) != null) '${nis(p.perUnit!)} ${unitLabel(p.unit)}',
          ].join(' · ')),
          trailing: ep.item != null
              ? Icon(Icons.local_offer_rounded, color: Theme.of(context).colorScheme.primary, size: 20)
              : null,
          onTap: onTap,
        );
      });

  /// A row in its place on the screen. While it holds before moving it keeps the layout it had, so nothing
  /// under the finger changes height; only the check (and the line through the name) show the new state.
  Widget _movingRow(ListItem i) {
    final held = _motion.holding(i.id);
    return FoldRow(
      key: ValueKey(i.id),
      folding: _motion.folding(i.id),
      entering: _motion.entering(i.id),
      highlight: _motion.highlight(i.id),
      child: held ? _row(ListItem.fromJson(i.toJson())..done = _motion.shownDone(i), ticked: i.done) : _row(i),
    );
  }

  /// [ticked]: the check to show, when it isn't the side of the list the row is laid out for.
  Widget _row(ListItem i, {bool? ticked}) {
    final checked = ticked ?? i.done;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final p = i.code == null ? null : _catalog?.byCode[i.code];
    final c = i.code != null
        ? ((p?.cats.isEmpty ?? true) ? null : p!.cats.first)
        // free text: the category of the best catalog match, for the row's icon
        : _catOfText.putIfAbsent(i.name, () => _catalog?.search(i.name, limit: 1).firstOrNull?.cats.firstOrNull);
    final info = _rowInfo(i);
    final amount = _weighted(i) || i.kg != null ? kgText(i.amount) : i.qty > 1 ? '×${i.qty}' : null;
    // large text on a narrow phone: the amount joins the line under the name
    final roomy = roomyRow(context);
    final small = tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant);
    return Dismissible(
      key: ValueKey(i.id),
      // not while it folds away: a swipe then would dismiss a row that is already leaving this place
      direction: _motion.folding(i.id) ? DismissDirection.none : DismissDirection.horizontal,
      // same feel as the deals swipe: a tick when it arms, quick settle
      dismissThresholds: const {DismissDirection.startToEnd: 0.35, DismissDirection.endToStart: 0.35},
      movementDuration: const Duration(milliseconds: 220),
      resizeDuration: const Duration(milliseconds: 220),
      onUpdate: (d) {
        if (d.reached && !d.previousReached) Haptics.select();
      },
      background: Container(
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        color: cs.errorContainer,
        child: Icon(Icons.delete_outline_rounded, color: cs.onErrorContainer),
      ),
      secondaryBackground: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        color: cs.errorContainer,
        child: Icon(Icons.delete_outline_rounded, color: cs.onErrorContainer),
      ),
      onDismissed: (_) => _removeWithUndo(i),
      child: ColoredBox(
        color: cs.surface, // covers the red behind it until it is swiped
        child: Pressable(
          pressedScale: 0.98,
          onTap: () => _openItem(i),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: i.done ? 0.5 : 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Row(children: [
                const SizedBox(width: 8),
                // the circle ticks, the rest of the row opens the item
                Pressable(
                  key: ValueKey('tick-${i.id}'),
                  checked: checked,
                  onTap: () {
                    Haptics.select();
                    final now = sl.items.where((x) => x.id == i.id).firstOrNull;
                    if (now == null) return;
                    if (!reduceMotion(context)) _motion.tick(now);
                    sl.setDone(i.id, !checked);
                  },
                  child: Semantics(
                    label: i.title,
                    child: SizedBox(
                      width: 48,
                      height: 56,
                      child: AnimatedSwitcher(
                        duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 160),
                        switchInCurve: Curves.easeOutCubic,
                        transitionBuilder: (c, a) => ScaleTransition(
                            scale: Tween(begin: 0.6, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: c)),
                        child: Icon(checked ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                            size: 26, key: ValueKey(checked), color: checked ? cs.primary : cs.outline),
                      ),
                    ),
                  ),
                ),
                // free-text items get a category tile too, so every name starts in the same column
                if (i.code != null)
                  ProductImage(
                    code: i.code!,
                    size: 44,
                    fallback:
                        CategoryTile(icon: CategoryStyles.iconOfCat(c), color: CategoryStyles.colorOfCat(c), size: 44),
                  )
                else
                  CategoryTile(icon: CategoryStyles.iconOfCat(c), color: CategoryStyles.colorOfCat(c), size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 64),
                    padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 20, 8),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant, width: 0.5))),
                    child: Row(children: [
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(i.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: tt.bodyLarge?.copyWith(decoration: checked ? TextDecoration.lineThrough : null)),
                              if (info.price != null || info.more != null || (!roomy && amount != null))
                                // no maxLines: a cut price or condition would mislead
                                Text.rich(
                                  TextSpan(children: [
                                    TextSpan(
                                        text: [
                                      if (!roomy && amount != null) amount,
                                      if (info.price case final p?) p,
                                    ].join(' · ')),
                                    if (info.more case final m?) ...[
                                      if (info.price != null || (!roomy && amount != null)) const TextSpan(text: ' · '),
                                      TextSpan(
                                          text: m,
                                          style: info.warn
                                              ? TextStyle(color: cs.error)
                                              : info.deal
                                                  ? TextStyle(color: cs.primary)
                                                  : null),
                                    ],
                                  ]),
                                  style: small,
                                ),
                              // a person wrote it for whoever shops: always on the row
                              if (i.note.isNotEmpty)
                                Text(i.note,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: small?.copyWith(color: cs.onSurface)),
                            ]),
                      ),
                      if (roomy && amount != null) ...[
                        const SizedBox(width: 12),
                        Text(amount,
                            textDirection: amount.startsWith('×') ? TextDirection.ltr : null, // "×2", as in store mode
                            style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      ],
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// Open items whose deal is a coupon: it only counts if clipped (Rami Levy app / club) before checkout.
  List<({ListItem item, Deal deal})> _couponItems(List<ListItem> open) {
    if (_catalog == null) return const [];
    final out = <({ListItem item, Deal deal})>[];
    for (final i in open) {
      final p = i.code == null ? null : _catalog!.byCode[i.code];
      final d = p?.promoId == null ? null : _dealsById[p!.promoId];
      if (d == null || !d.tags.contains('coupon') || isExpired(d)) continue;
      // hidden deals and deal types stay hidden here too
      final s = widget.settings;
      if (!s.hiddenDeals.contains(d.id) && !hiddenByTags(d, s.hiddenTags)) out.add((item: i, deal: d));
    }
    return out;
  }

  /// "₪1 עם קופון" on the row: why the deals show a lower price than the row does. The estimate stays without it.
  /// Says "per unit" or "per kg" when the row's price is for more than one.
  /// Null when the coupon was hidden, or is no cheaper than the price the row already counts.
  String? _couponText(ListItem i, ({double price, Deal? deal, DealItem? item})? ep) {
    if (i.done) return null;
    final d = _couponItems([i]).firstOrNull?.deal;
    if (d == null) return null;
    final it = d.items.where((x) => x.code == i.code).firstOrNull;
    if (it == null || (ep != null && it.promo > ep.price - 0.005)) return null;
    final per = _weighted(i) ? ' לק״ג' : i.qty > 1 ? ' ליחידה' : '';
    final offer = d.buyQty > 1 ? offerText(d) : '${nis(it.promo)}$per';
    return '$offer עם קופון';
  }

  /// "5 מוצרים במבצע, 2 קופונים לגזור": opens what they are.
  Widget _dealsLine(List<ListItem> onDeal, List<({ListItem item, Deal deal})> coupons,
      List<({String name, double min})> goals, double total) {
    final cs = Theme.of(context).colorScheme;
    final n = onDeal.length;
    final text = [
      if (n > 0) n == 1 ? 'מוצר אחד במבצע' : '$n מוצרים במבצע',
      if (coupons.isNotEmpty) coupons.length == 1 ? 'קופון אחד לגזור' : '${coupons.length} קופונים לגזור',
      if (goals.isNotEmpty) 'חסרים ${nis(goals.first.min - total)} לעוד מבצע',
    ].join(', ');
    return Pressable(
      onTap: () => _dealsSheet(onDeal, coupons, goals, total),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(children: [
          Expanded(child: Text(text, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600, fontSize: 15))),
          Icon(Icons.chevron_left_rounded, color: cs.primary),
        ]),
      ),
    );
  }

  void _dealsSheet(List<ListItem> onDeal, List<({ListItem item, Deal deal})> coupons,
      List<({String name, double min})> goals, double total) {
    Haptics.select();
    final save = coupons.fold<double>(0, (a, e) => a + e.deal.save * e.item.amount);
    final tt = Theme.of(context).textTheme;
    Widget head(String t) =>
        Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 4), child: Text(t, style: tt.titleMedium));
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.8),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 12), children: [
            if (goals.isNotEmpty) _basketGoal(goals, total),
            if (coupons.isNotEmpty) ...[
              head('לגזור לפני הקנייה${save >= 1 ? ' · ${nis(save)}' : ''}'),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text('באפליקציה של רמי לוי או בכרטיס המועדון'),
              ),
              for (final e in coupons)
                ListTile(
                  title: Text(e.item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(e.deal.desc, maxLines: 2, overflow: TextOverflow.ellipsis),
                  onTap: () => showDealSheet(context, e.deal, widget.settings.storeName),
                ),
            ],
            if (onDeal.isNotEmpty) ...[
              head('ברשימה ובמבצע'),
              for (final i in onDeal)
                ListTile(
                  title: Text(i.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text([
                    if (_priceOf(i)?.deal case final d?) ...[offerText(d), '${pctText(_priceOf(i)!.item!.pct)} הנחה']
                    else 'יש מבצע על זה',
                  ].join(' · ')),
                  onTap: () {
                    Navigator.of(sheet).pop();
                    _openItem(i);
                  },
                ),
            ],
          ]),
        ),
      ),
    );
  }

  /// Copies a ready prompt for Claude, which reads this store's deals through the yonatan-mcp rami tools.
  Future<void> _claudePrompt(List<ListItem> open) async {
    final s = widget.settings;
    final b = StringBuffer()
      ..writeln('אני קונה ברמי לוי, סניף ${s.storeName} (קוד סניף ${s.storeId}).')
      ..writeln('בעזרת הכלים rami_best_deals ו־rami_search, תכנן לי ארוחות ערב לארבעה ימים שמבוססות על המבצעים הכי טובים בסניף עכשיו.')
      ..writeln('תן רשימת קניות עם מחיר משוער לכל מוצר וסכום כולל, וסמן מה במבצע.')
      ..writeln('מבצע טוב בעיניי: לפחות ${s.minPct.round()}% הנחה.');
    if (open.isNotEmpty) {
      b.writeln('כבר ברשימה שלי: ${open.map((i) => i.title).join(', ')}. אל תוסיף אותם שוב.');
    }
    await Clipboard.setData(ClipboardData(text: b.toString().trim()));
    Haptics.commit();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('הבקשה הועתקה. הדבק אותה בשיחה עם Claude שמחובר לכלים של רמי לוי')));
    }
  }

  /// Paste a list from WhatsApp or notes.
  Future<void> _pasteList() async {
    final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (mounted) await _addFromText(clip.contains('rami-sales-backup') ? '' : clip);
  }

  /// A message shared to the app from WhatsApp.
  void _onSharedText() {
    final text = sharedListText.value;
    if (text == null || !mounted) return;
    sharedListText.value = null;
    if (text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('אפשר לשתף לכאן רק טקסט, למשל הודעה עם רשימה')));
      return;
    }
    _addFromText(text);
  }

  /// Shows what was found in a message; whatever is approved there is added, with undo.
  Future<void> _addFromText(String text) async {
    if (sl.canShare && isHouseholdInvite(text)) return _openInvite(text);
    final added = await showPasteSheet(context,
        text: text,
        settings: widget.settings,
        api: widget.api,
        deals: _dealsNow,
        skip: _skip,
        onInvite: sl.canShare ? _openInvite : null);
    if (added == null || added.isEmpty || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text(added.length == 1 ? 'נוסף פריט אחד' : 'נוספו ${added.length} פריטים'),
        action: SnackBarAction(label: 'בטל', onPressed: () => sl.undoLines(added)),
      ));
  }

  /// An invite to the shared list, pasted or shared here: its code must not become rows, which go on to others.
  void _openInvite(String text) {
    if (!mounted) return;
    final code = householdCodeIn(text);
    if (code != null && code == sl.household) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('אתם כבר ברשימה המשותפת הזאת')));
      return;
    }
    showHouseholdSheet(context, invite: text);
  }

  /// How far the list is from a deal that needs a minimum basket.
  Widget _basketGoal(List<({String name, double min})> goals, double total) {
    final cs = Theme.of(context).colorScheme;
    final g = goals.first;
    final more = goals.length - 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.lock_outline_rounded, size: 18, color: cs.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'עוד ${nis(g.min - total)} בסל ומקבלים את המבצע על ${g.name}${more > 0 ? ' (ועוד $more)' : ''}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (total / g.min).clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: cs.surfaceContainerHighest,
            color: saveGreen(context),
          ),
        ),
        const SizedBox(height: 4),
        Text('${nis(total)} מתוך ${nis(g.min)}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
      ]),
    );
  }

  /// [top]: the list's first heading, which also says when the order was learned from the family's trips.
  Widget _deptHeader(String dept, {bool first = false, bool top = false}) {
    final g = CategoryStyles.group(dept);
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(4, first ? 4 : 16, 4, 4),
      child: Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: g.color, shape: BoxShape.circle)),
        const SizedBox(width: 8),
        Expanded(child: Text(dept, style: tt.titleSmall, overflow: TextOverflow.ellipsis)),
        if (top && AisleOrder.instance.isLearned) ...[
          const SizedBox(width: 8),
          Text('לפי הסדר שלכם בסופר',
              style: tt.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      ]),
    );
  }

  /// One-tap chips for regular products (pinned, then often bought) that aren't on the list now.
  Widget _staplesRow() {
    // a row on its way to the cart still counts as on the list, or this strip would push it down mid-way
    final leaving = {for (final i in sl.items) if (_motion.holding(i.id)) Staple.keyOf(i.name, i.code)};
    final due = sl.due().where((s) => !leaving.contains(s.key)).toList();
    final dueKeys = {...due.map((s) => s.key), ...leaving};
    final pinned = sl.staples.where((s) => !sl.isOpen(s.name, s.code) && !dueKeys.contains(s.key)).toList();
    final freq = sl.frequent().where((s) => !sl.isOpen(s.name, s.code) && !dueKeys.contains(s.key)).toList();
    if (sl.staples.isEmpty && freq.isEmpty && due.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: kScrollPhysics,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        children: [
          _Pill(
            icon: Icons.push_pin_outlined,
            label: pinned.length > 1 ? 'קבועים · הוסף הכל' : 'קבועים',
            strong: true,
            onTap: () {
              if (pinned.length > 1) {
                Haptics.commit();
                sl.addItems([for (final s in pinned) (name: s.name, code: s.code, qty: 1)]);
              } else {
                _staplesSheet();
              }
            },
          ),
          // bought regularly and the usual gap has passed: probably running out
          for (final s in due) ...[
            const SizedBox(width: 6),
            _Pill(icon: Icons.history_rounded, label: 'נגמר? ${_short(s.title)}', onTap: () => _add(s.name, code: s.code)),
          ],
          for (final s in [...pinned, ...freq]) ...[
            const SizedBox(width: 6),
            _Pill(icon: Icons.add_rounded, label: _short(s.title), onTap: () => _add(s.name, code: s.code)),
          ],
          const SizedBox(width: 6),
          _Pill(icon: Icons.tune_rounded, label: 'עריכה', onTap: _staplesSheet),
        ],
      ),
    );
  }

  static String _short(String name) {
    final w = name.split(',').first.split(RegExp(r'\s+')); // without the size
    return w.take(3).join(' ');
  }

  void _staplesSheet() {
    Haptics.select();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _StaplesSheet(),
    );
  }

  /// Deletes an item and offers "בטל" (swipe, or from the item's sheet).
  void _removeWithUndo(ListItem row) {
    Haptics.commit();
    // a row on its way to the cart is drawn from a copy: undo must bring back what the list really holds
    final i = sl.items.where((x) => x.id == row.id).firstOrNull ?? row;
    final copy = ListItem.fromJson(i.toJson());
    sl.remove(i.id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(persist: false, 
        content: Text('"${i.title}" נמחק'),
        action: SnackBarAction(label: 'בטל', onPressed: () => sl.restore(copy)),
      ));
  }

  bool _weighted(ListItem i) => i.code != null && (_catalog?.byCode[i.code]?.weighted ?? false);

  static String _kgText(double kg) => kgText(kg);

  /// Weight stepper for products sold by weight: 250 g steps up to 1 kg, then 500 g.
  Widget _kgStepper(ListItem i) {
    final kg = i.amount;
    double step(bool up) => up ? (kg < 1 ? 0.25 : 0.5) : (kg <= 1 ? 0.25 : 0.5);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 48),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.padded, visualDensity: VisualDensity.standard),
        tooltip: 'פחות',
        icon: const Icon(Icons.remove_rounded, size: 20),
        onPressed: kg <= 0.25 ? null : () {
          Haptics.select();
          sl.setKg(i.id, kg - step(false));
        },
      ),
      Flexible(
        child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(_kgText(kg), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14))),
      ),
      IconButton(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 48),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.padded, visualDensity: VisualDensity.standard),
        tooltip: 'עוד',
        icon: const Icon(Icons.add_rounded, size: 20),
        onPressed: () {
          Haptics.select();
          sl.setKg(i.id, kg + step(true));
        },
      ),
    ]);
  }

  /// Minus stops at the smallest amount: deleting has its own button beside it.
  Widget _qty(ListItem i) => _weighted(i) ? _kgStepper(i) : Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.padded, visualDensity: VisualDensity.standard),
          tooltip: 'פחות',
          icon: const Icon(Icons.remove_rounded, size: 20),
          onPressed: i.qty <= 1 ? null : () {
            Haptics.select();
            sl.setQty(i.id, i.qty - 1);
          },
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 32),
          child: Text('${i.qty}',
              textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20)),
        ),
        IconButton(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.padded, visualDensity: VisualDensity.standard),
          tooltip: 'עוד אחד',
          icon: const Icon(Icons.add_rounded, size: 20),
          onPressed: () {
            Haptics.select();
            sl.setQty(i.id, i.qty + 1);
          },
        ),
      ]);

  /// Whether the headline fits beside the bar's buttons at its own size, not shrunk to something hard to read.
  bool _sumFits(String head, double width, int count) {
    double measure(String text, TextStyle? style) => (TextPainter(
            text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1)
          ..layout())
        .width;
    var buttons = 0.0;
    // the store-mode button: its words, plus the icon and padding around them
    if (count >= 2) buttons += measure('אני בסופר', Theme.of(context).textTheme.labelLarge) + 68;
    return measure(head, display(context, 24, weight: FontWeight.w700)) <= width - buttons;
  }

  Widget _totalBar(double total, double saved, int unpriced, int count, double inCart) {
    final cs = Theme.of(context).colorScheme;
    final lines = totalBarLines(
        total: total, saved: saved, unpriced: unpriced, count: count, inCart: inCart, loading: _catalog == null && _loadingCatalog);
    final head = lines.sum == null ? lines.head : nis(lines.sum!);
    final style = display(context, 24, weight: FontWeight.w700);
    // one sum; what it is made of opens on a tap
    final sum = Pressable(
      key: const ValueKey('total'),
      onTap: () => _totalSheet(lines, inCart),
      child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        // shrinks rather than cuts: a sum without its last digits is a wrong sum
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: lines.sum == null ? Text(head, maxLines: 1, style: style) : RollingNis(lines.sum!, style: style),
        ),
        // a sum that leaves something out says so
        Text(lines.sum == null ? lines.sub : totalHint(lines.missing, total, _leastTotal()),
            style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
      ])),
    );
    final buttons = [
      if (_catalog == null)
        Semantics(
          label: 'טוען מחירים',
          child: const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      if (count >= 2) ...[
        const SizedBox(width: 6),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          icon: const Icon(Icons.shopping_cart_checkout_rounded, size: 18),
          label: const Text('אני בסופר'),
          onPressed: _storeMode,
        ),
      ],
    ];
    return Glass(
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          // large text on a narrow phone, or a long sum: the buttons go under the total, so it is read whole
          child: LayoutBuilder(
            builder: (context, box) => roomyRow(context) && _sumFits(head, box.maxWidth, count)
                ? Row(children: [Expanded(child: sum), ...buttons])
                : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    sum,
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons),
                  ]),
          ),
        ),
      ),
    );
  }

  Future<void> _totalSheet(({String head, double? sum, String items, String sub, String? savings, String? missing}) lines, double inCart) async {
    Haptics.select();
    final c = _catalog;
    Widget line(String t, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(t, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: color)));
    final details = [
      line('${lines.items} שעוד לא בעגלה'),
      if (inCart > 0) line('${nis(inCart)} כבר בעגלה'),
      if (lines.savings case final s?) line('$s במבצעים', color: saveGreen(context)),
      if (lines.missing case final m?) line('$m, ולא נכנס לסכום', color: Theme.of(context).colorScheme.onSurfaceVariant),
    ];
    final compare = c != null && widget.settings.myStores.length > 1
        ? Builder(
            builder: (sheet) => Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                    icon: const Icon(Icons.compare_arrows_rounded),
                    label: const Text('השוואת סניפים'),
                    onPressed: () {
                      Navigator.of(sheet).pop();
                      showCompareSheet(context, widget.settings, widget.api, _skip);
                    },
                  ),
                ))
        : null;
    if (c != null) {
      final picked = await showTotalSheet(
        context,
        lines: _pathLines(c),
        catalog: c,
        dealsById: _dealsById,
        skipTags: _skip,
        bought: _timesBought,
        head: lines.head,
        details: details,
        after: compare,
      );
      if (!mounted) return;
      setState(() {}); // a product may have been locked: the line under the sum follows
      if (picked != null && picked.isNotEmpty) await _swapAll(picked);
      return;
    }
    if (!mounted) return;
    await showPlainTotal(context, lines.head, details);
  }

  /// What was picked in the draggable total goes on the list in one change, with one undo.
  Future<void> _swapAll(List<({PathLine line, Product to, double amount})> picked) async {
    ListItem? row(String id, String code) => sl.items.where((x) => x.id == id && !x.done && x.code == code).firstOrNull;
    final before = [
      for (final s in picked)
        if (row(s.line.id, s.line.p.code) case final r?)
          // other packs fit only the count they were worked out for (the partner may have changed it meanwhile)
          if (s.amount == s.line.amount || r.amount == s.line.amount)
            (to: s.to, qty: s.amount == s.line.amount ? null : s.amount.round(), was: ListItem.fromJson(r.toJson()))
    ];
    if (before.isEmpty) return; // the partner got them all meanwhile
    Haptics.commit();
    final messenger = ScaffoldMessenger.of(context);
    final saving = sl.replaceItems([
      for (final b in before)
        (id: b.was.id, from: b.was.code!, name: b.to.name, code: b.to.code, weighted: b.to.weighted, qty: b.qty),
    ]);
    // replaced already, only the saving goes on
    final done = [
      for (final b in before)
        if (row(b.was.id, b.to.code) case final r?) (before: b.was, after: ListItem.fromJson(r.toJson()))
    ];
    messenger.showSnackBar(SnackBar(
      persist: false,
      content: Text(done.length == 1 ? 'מוצר אחד הוחלף' : '${done.length} מוצרים הוחלפו'),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(label: 'בטל', onPressed: () => sl.undoReplaces(done)),
    ));
    await saving;
  }
}

/// The line under the sum. When the draggable total can take off a real amount it says so there, so the slider is
/// found without another button ([least] is the lowest sum; under ₪10 it isn't worth the words).
@visibleForTesting
String totalHint(String? missing, double total, double? least) {
  final less = least != null && total - least >= 10 ? 'אפשר גם ${nis(least.roundToDouble())}' : null;
  if (less == null) return ['משוער', if (missing != null) missing].join(' · ');
  return [missing ?? 'משוער', less].join(' · ');
}

/// Compact tappable pill for the regular-products row (sized to its text; chips clip Hebrew labels on web).
class _Pill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool strong;
  const _Pill({required this.icon, required this.label, required this.onTap, this.strong = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = strong ? cs.onSecondaryContainer : cs.onSurface;
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(10, 0, 14, 0),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: strong ? cs.secondaryContainer : cs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(20),
          border: strong ? null : Border.all(color: cs.outlineVariant),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 18, color: strong ? fg : cs.primary),
          const SizedBox(width: 6),
          Text(label, softWrap: false, style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w500)),
        ]),
      ),
    );
  }
}

/// The list's total bar: headline, item line, savings and what has no price (apart, so none of them is cut).
/// [sum] is the headline's amount. With no price for any open item a bold "₪0" would read as a real estimate,
/// so the headline is the item count and the line under it says prices are missing.
@visibleForTesting
({String head, double? sum, String items, String sub, String? savings, String? missing}) totalBarLines({
  required double total,
  required double saved,
  required int unpriced,
  required int count,
  required double inCart,
  bool loading = false,
}) {
  final items = count == 1 ? 'פריט אחד' : '$count פריטים';
  final cart = inCart > 0 ? '${nis(inCart)} כבר בעגלה' : null;
  if (unpriced >= count && total <= 0) {
    return (
      head: items,
      sum: null,
      items: items,
      sub: [
        if (loading) 'טוען מחירים…' else count == 1 ? 'עוד אין לו מחיר' : 'עוד אין מחיר לפריטים',
        if (cart != null) cart,
      ].join(' · '),
      savings: null,
      missing: null,
    );
  }
  return (
    head: 'הערכה: ${nis(total)}',
    sum: total,
    items: items,
    sub: [items, if (cart != null) cart].join(' · '),
    savings: saved > 0.5 ? 'חוסכים ${nis(saved)}' : null,
    missing: unpriced == 0 ? null : (unpriced == 1 ? 'אחד בלי מחיר' : '$unpriced בלי מחיר'),
  );
}

/// Manage regular products: pinned ones, often-bought suggestions, and items on the list now.
class _StaplesSheet extends StatelessWidget {
  const _StaplesSheet();

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: ShoppingList.instance,
      builder: (context, _) {
        final sl = ShoppingList.instance;
        final freq = sl.frequent(min: 2, limit: 12);
        final onList = [
          for (final i in sl.items)
            if (!sl.isStaple(i.name, i.code)) Staple(i.name, i.code),
        ];
        Widget tile(Staple s, bool pinned) => ListTile(
              dense: true,
              title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: s.count > 0 ? Text('נקנה ${s.count} פעמים') : null,
              trailing: IconButton(
                icon: Icon(pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                    color: pinned ? cs.primary : null),
                tooltip: pinned ? 'הסר מהקבועים' : 'הוסף לקבועים',
                onPressed: () {
                  Haptics.select();
                  sl.toggleStaple(s.name, s.code);
                },
              ),
            );
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.92,
          builder: (_, ctl) => ListView(
            controller: ctl,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('מוצרים קבועים', style: display(context, 22, weight: FontWeight.w700)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: Text('מה שמסומן כאן מופיע מעל הרשימה, ומוסיפים אותו בלחיצה אחת.',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ),
              if (sl.staples.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('עוד אין קבועים. סמן נעץ ליד מוצר כדי להוסיף.'),
                ),
              for (final s in sl.staples) tile(s, true),
              if (freq.isNotEmpty) ...[
                Padding(padding: const EdgeInsets.fromLTRB(8, 16, 8, 4), child: Text('קונה הרבה', style: tt.titleSmall)),
                for (final s in freq) tile(s, false),
              ],
              if (onList.isNotEmpty) ...[
                Padding(
                    padding: const EdgeInsets.fromLTRB(8, 16, 8, 4), child: Text('ברשימה עכשיו', style: tt.titleSmall)),
                for (final s in onList) tile(s, false),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// A free-text item ("חלב"): today's deals that match it, and a way to turn it into a specific product.
class _TextItemSheet extends StatelessWidget {
  final ListItem item;
  final List<Deal> deals;
  final Catalog? catalog;
  final Map<String, Deal> dealsById;
  final Set<String> skip;
  final String storeName;
  final Widget? controls;
  const _TextItemSheet({
    required this.item,
    required this.deals,
    required this.catalog,
    required this.dealsById,
    required this.skip,
    required this.storeName,
    this.controls,
  });

  Future<void> _rename(BuildContext context) async {
    var name = item.name;
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('שינוי השם'),
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onChanged: (s) => name = s,
          onFieldSubmitted: (s) => Navigator.pop(ctx, s),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('ביטול')),
          FilledButton(onPressed: () => Navigator.pop(ctx, name), child: const Text('שמור')),
        ],
      ),
    );
    if (v == null) return;
    Haptics.select();
    await ShoppingList.instance.rename(item.id, v);
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final sl = ShoppingList.instance;
    // cheapest matching products per kg / litre, to pick one
    final products = (catalog?.search(item.name, limit: 40) ?? const <Product>[])
        .where((p) => p.perUnit != null && p.unit != null)
        .map((p) => (p: p, pu: effectivePerUnit(p, dealsById, skipTags: skip)!))
        .toList()
      ..sort((a, b) => a.pu.compareTo(b.pu));
    final units = products.map((e) => e.p.unit).toSet();
    final cheapest = units.length == 1 ? products.take(5).toList() : const <({Product p, double pu})>[];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (_, ctl) => ListView(
        controller: ctl,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              Expanded(child: Text(item.title, style: display(context, 22, weight: FontWeight.w700))),
              if (item.code == null)
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: 'שינוי השם',
                  onPressed: () => _rename(context),
                ),
              ListenableBuilder(
                listenable: sl,
                builder: (_, __) {
                  final on = sl.isStaple(item.name, null);
                  return IconButton(
                    icon: Icon(on ? Icons.push_pin_rounded : Icons.push_pin_outlined, color: on ? cs.primary : null),
                    tooltip: on ? 'הסר מהקבועים' : 'מוצר קבוע',
                    onPressed: () {
                      Haptics.select();
                      sl.toggleStaple(item.name, null);
                    },
                  );
                },
              ),
            ]),
          ),
          if (controls != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: controls),
          _NoteTile(item: item),
          if (deals.isNotEmpty) ...[
            Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4), child: Text('במבצע עכשיו', style: tt.titleSmall)),
            for (final d in deals)
              ListTile(
                title: Text(d.desc, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text('${offerText(d)} · ${pctText(d.pct)} הנחה'),
                trailing: TextButton(
                  onPressed: () {
                    Haptics.commit();
                    sl.replaceItem(item.id, d.best.name, d.best.code,
                        // not in the catalog (or none loaded): a weight already on that product's row says it is weighed
                        weighted: catalog?.byCode[d.best.code]?.weighted ??
                            sl.items.any((o) => !o.done && o.code == d.best.code && o.kg != null));
                    Navigator.of(context).pop();
                  },
                  child: const Text('בחר'),
                ),
                onTap: () => showDealSheet(context, d, storeName),
              ),
          ],
          if (cheapest.isNotEmpty) ...[
            Padding(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                child: Text('הכי זול ${perUnitLabel(cheapest.first.p.unit)}', style: tt.titleSmall)),
            for (final e in cheapest)
              ListTile(
                title: Text(e.p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${nis(e.pu)} ${perUnitLabel(e.p.unit)}'),
                trailing: TextButton(
                  onPressed: () {
                    Haptics.commit();
                    sl.replaceItem(item.id, e.p.name, e.p.code, weighted: e.p.weighted);
                    Navigator.of(context).pop();
                  },
                  child: const Text('בחר'),
                ),
              ),
          ],
          if (deals.isEmpty && cheapest.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text('אין כרגע מבצע שמתאים לפריט הזה.')),
        ],
      ),
    );
  }
}

/// Note on a list item, edited in place from the item's sheet.
class _NoteTile extends StatelessWidget {
  final ListItem item;
  const _NoteTile({required this.item});

  @override
  Widget build(BuildContext context) {
    final sl = ShoppingList.instance;
    return ListenableBuilder(
      listenable: sl,
      builder: (context, _) {
        final note = sl.items.where((x) => x.id == item.id).firstOrNull?.note ?? item.note;
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: const Icon(Icons.sticky_note_2_outlined),
          title: Text(note.isEmpty ? 'הוספת הערה' : note),
          subtitle: note.isEmpty ? const Text('למשל "3% בלבד" או "של תנובה"') : null,
          onTap: () async {
            final ctl = TextEditingController(text: note);
            final v = await showDialog<String>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text('הערה ל${item.title}', maxLines: 2, overflow: TextOverflow.ellipsis),
                content: TextField(
                  controller: ctl,
                  autofocus: true,
                  maxLength: 110, // room for "לא היה על המדף" after a full note
                  textInputAction: TextInputAction.done,
                  onSubmitted: (t) => Navigator.pop(ctx, t),
                  decoration: const InputDecoration(hintText: 'מה חשוב לדעת בסופר'),
                ),
                actions: [
                  if (note.isNotEmpty) TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('מחק')),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('ביטול')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('שמור')),
                ],
              ),
            );
            ctl.dispose();
            if (v != null) {
              Haptics.select();
              sl.setNote(item.id, v);
            }
          },
        );
      },
    );
  }
}
