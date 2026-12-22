import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../aisle_order.dart';
import '../catalog.dart';
import '../category_style.dart';
import '../club_card.dart';
import '../list_changes.dart';
import '../logic.dart';
import '../not_on_shelf.dart';
import '../shopping.dart';
import '../sync_strip.dart';
import '../ui.dart';
import 'scan_screen.dart';
import 'store_photo.dart';
import 'store_route.dart';

/// What a barcode scanned in the shop means for the list.
sealed class ScanAction {
  const ScanAction();
}

/// An open row with this barcode: tick it.
class ScanTick extends ScanAction {
  final ListItem item;
  const ScanTick(this.item);
}

/// The row is already in the cart (or just ticked).
class ScanAlreadyInCart extends ScanAction {
  final ListItem item;
  const ScanAlreadyInCart(this.item);
}

/// Not on the list, but the store sells it: offer to add it and tick it.
class ScanAddNew extends ScanAction {
  final Product product;
  const ScanAddNew(this.product);
}

/// Not on the list and not in the catalog (or the catalog is still loading).
class ScanUnknown extends ScanAction {
  const ScanUnknown();
}

/// Same barcode, with or without leading zeros (a UPC-A on the pack is the EAN "0…" in the price files).
bool sameBarcode(String a, String b) {
  if (a == b) return true;
  final x = a.replaceFirst(RegExp(r'^0+'), ''), y = b.replaceFirst(RegExp(r'^0+'), '');
  return x.isNotEmpty && x == y;
}

/// Matches a scanned [code] against the list. Free-text rows (no code) never match.
/// [leaving] are rows ticked a moment ago that haven't left yet: they count as in the cart.
/// [lookup] is the catalog lookup, null while it loads.
ScanAction scanAction(String code, List<ListItem> items,
    {Set<String> leaving = const {}, Product? Function(String code)? lookup}) {
  final product = lookup?.call(code);
  bool hit(ListItem i) =>
      i.code != null && (sameBarcode(i.code!, code) || (product != null && sameBarcode(i.code!, product.code)));
  final matches = items.where(hit).toList();
  final open = matches.where((i) => !i.done && !leaving.contains(i.id));
  if (open.isNotEmpty) return ScanTick(open.first);
  if (matches.isNotEmpty) return ScanAlreadyInCart(matches.first);
  return product == null ? const ScanUnknown() : ScanAddNew(product);
}

/// "אני בסופר": the open list in store order, big rows to tick with a thumb, and the screen stays on.
class StoreModeScreen extends StatefulWidget {
  /// Notifies when the answers of the functions below may have changed (fresh prices, deals or departments).
  final Listenable? prices;
  final String Function(ListItem) department;
  final String? Function(ListItem) priceText; // e.g. "₪12.90 · במבצע"
  final bool Function(ListItem) onDeal;
  /// "סיימתי": save what is in the cart as a trip and clear it. It closes this screen once the trip is really
  /// finished; until then the shopping goes on here.
  final VoidCallback? onFinish;
  /// Estimated cost of one list line, for the running cart total; null when unknown.
  final double? Function(ListItem)? cost;
  /// Catalog lookup for a scanned barcode (null result while the catalog loads or the store doesn't sell it).
  final Product? Function(String code)? lookup;
  /// A similar product to take when this one isn't on the shelf, with the line's price; not one of the [skip] barcodes.
  final ({String name, String code, bool weighted, String price})? Function(ListItem, Set<String> skip)? instead;
  const StoreModeScreen(
      {super.key,
      this.prices,
      required this.department,
      required this.priceText,
      required this.onDeal,
      this.onFinish,
      this.cost,
      this.lookup,
      this.instead});

  @override
  State<StoreModeScreen> createState() => _StoreModeScreenState();
}

class _StoreModeScreenState extends State<StoreModeScreen> {
  ShoppingList get sl => ShoppingList.instance;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable().catchError((_) {});
    sl.addListener(_changed);
    widget.prices?.addListener(_newPrices);
    _others = sl.fromOthers.listen(_fromOthers);
    // set in settings; read straight from storage so this screen needs nothing new from the list
    SharedPreferences.getInstance().then((p) {
      final n = p.getString('clubNumber') ?? '';
      if (mounted && n.isNotEmpty) setState(() => _club = n);
    }).catchError((_) {});
  }

  bool _fetched = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_fetched || !roomyRow(context)) return;
    _fetched = true;
    precachePhotos(context, [for (final i in sl.items) if (!i.done && i.code != null) i.code!]);
  }

  /// The picture's stand-in: the product's category, or its department's for free text.
  ({String icon, Color color}) _tile(ListItem i) {
    final cat = i.code == null ? null : widget.lookup?.call(i.code!)?.cats.firstOrNull;
    if (cat != null) return (icon: CategoryStyles.iconOfCat(cat), color: CategoryStyles.colorOfCat(cat));
    final g = CategoryStyles.group(widget.department(i));
    return (icon: g.icon, color: g.color);
  }

  void _showPhoto(ListItem i) {
    Haptics.select();
    final t = _tile(i);
    showPhoto(context, code: i.code!, name: i.name, price: widget.priceText(i), icon: t.icon, color: t.color);
  }

  /// Club number from settings, for the till; null when not set.
  String? _club;

  @override
  void dispose() {
    WakelockPlus.disable().catchError((_) {});
    sl.removeListener(_changed);
    widget.prices?.removeListener(_newPrices);
    _others.cancel();
    _scroll.dispose();
    _flushLeaving();
    // after the frame: recordTrip notifies listeners, which can't rebuild while the tree is being torn down
    final walk = [for (final (_, d, _) in _walk) d];
    final items = [for (final (_, d, k) in _walk) (k, d)];
    Future.microtask(() => AisleOrder.instance.recordTrip(walk, items: items).catchError((_) {}));
    super.dispose();
  }

  bool _showCart = false;
  /// Ticked rows stay in place with a check for a moment before they leave, so the row under the thumb doesn't jump.
  final Map<String, ListItem> _leaving = {}; // by row id
  /// Row keys, to scroll to the row a scan just ticked.
  final Map<String, GlobalKey> _rowKeys = {};
  /// Rows a scan just found, or the partner just changed: outlined for a moment so the eye lands on them.
  final Set<String> _flash = {};
  late final StreamSubscription<ListChanges> _others;
  /// Changes from other phones not told yet: they wait for this phone's own message, which may hold an undo.
  ListChanges _news = ListChanges.none;
  /// This phone's own message, while it is on screen.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _own;
  final _scroll = ScrollController();
  /// Open rows in the order last drawn, to estimate where a row that isn't built yet sits.
  List<String> _shown = const [];
  /// A scan is under way: a second tap doesn't open a second camera.
  bool _scanning = false;
  /// The rows ticked this trip, in tick order, to learn the family's walk by department and by product
  /// (aisle_order.dart).
  final List<(String id, String dept, String product)> _walk = [];

  /// A tick that went into the cart: note its department and product for the learned order.
  void _ticked(ListItem i) => _walk.add((i.id, widget.department(i), productKey(i.code, i.name)));

  /// What was ticked before the departments were known is learned under the right one.
  void _newPrices() {
    if (!mounted) return;
    for (var k = 0; k < _walk.length; k++) {
      final (id, _, product) = _walk[k];
      final row = sl.items.where((x) => x.id == id).firstOrNull;
      if (row != null) _walk[k] = (id, widget.department(row), product);
    }
    setState(() {});
  }

  /// An undone tick doesn't count toward the walk.
  void _unticked(String id) => _walk.removeWhere((e) => e.$1 == id);

  /// The learned product route, worked out once per visit (what is ticked now is learned when the visit ends).
  ItemRoute? _route;

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Ticks still in their half-second "leaving" moment count as in the cart.
  void _flushLeaving() {
    final rows = [for (final i in _leaving.values) _current(i)];
    _leaving.clear();
    for (final i in rows) {
      if (i.done || !sl.items.any((x) => x.id == i.id)) continue;
      _ticked(i);
      sl.setDone(i.id, true);
    }
  }

  /// The row to tick for [i]. A sync may have joined it with the partner's row of the same product meanwhile
  /// ([mergeLists]), and then that open row is the one.
  ListItem _current(ListItem i) {
    final same = sl.items.where((x) => x.id == i.id).firstOrNull;
    if (same != null) return same;
    final key = Staple.keyOf(i.name, i.code);
    return sl.items
            .where((x) => !x.done && !_leaving.containsKey(x.id) && Staple.keyOf(x.name, x.code) == key)
            .firstOrNull ??
        i;
  }

  void _finish() {
    _flushLeaving();
    widget.onFinish?.call();
  }

  /// Tick with a thumb in a moving aisle: easy to hit the wrong row, so every tick can be undone.
  /// [hold]: how long the ticked row stays before it leaves (longer after a scan, so it can be seen).
  void _tick(ListItem i, {Duration hold = const Duration(milliseconds: 450)}) {
    if (_leaving.remove(i.id) != null) {
      setState(() {}); // a second tap within the moment takes it back
      return;
    }
    // a scan found it after all: back in its place to be ticked
    if (isNotOnShelf(i.note, DateTime.now())) sl.setNotOnShelf(i.id, false);
    Haptics.commit();
    setState(() => _leaving[i.id] = i);
    var row = i;
    Future.delayed(hold, () {
      if (!mounted || _leaving.remove(i.id) == null) return;
      row = _current(i);
      _ticked(row);
      sl.setDone(row.id, true); // the partner may have ticked it during the hold
    });
    _showOwn(SnackBar(persist: false, 
      content: Text('${i.name} בעגלה'),
      duration: const Duration(seconds: 3),
      action: SnackBarAction(
        label: 'בטל',
        onPressed: () {
          if (_leaving.remove(i.id) != null) {
            if (mounted) setState(() {});
          } else if (sl.items.any((x) => x.id == row.id && x.done)) {
            _unticked(row.id);
            sl.setDone(row.id, false);
          }
        },
      ),
    ));
  }

  /// Barcodes that weren't on the shelf during this visit: never offered instead of something else.
  final Set<String> _gone = {};

  ({String name, String code, bool weighted, String price})? _instead(ListItem i) =>
      widget.instead?.call(i, {..._gone, for (final x in sl.items) if (x.code != null) x.code!});

  /// "לא היה על המדף": the row moves to the end of the list, and something similar is offered while still here.
  void _notOnShelf(ListItem i) {
    if (_leaving.containsKey(i.id)) return; // just ticked
    Haptics.commit();
    if (i.code != null) _gone.add(i.code!);
    sl.setNotOnShelf(i.id, true);
    final other = _instead(i);
    final messenger = ScaffoldMessenger.of(context);
    final front = Theme.of(context).colorScheme.inversePrimary;
    Widget button(String label, VoidCallback onPressed) => TextButton(
          style: TextButton.styleFrom(foregroundColor: front, minimumSize: const Size(48, 48)),
          onPressed: () {
            messenger.hideCurrentSnackBar();
            onPressed();
          },
          child: Text(label),
        );
    _showOwn(SnackBar(
      persist: false,
      duration: Duration(seconds: other == null ? 4 : 8),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 8, 6),
      content: Row(children: [
        Expanded(
          child: Text(other == null
              ? '${i.name} הועבר לסוף הרשימה'
              : 'הועבר לסוף. יש דומה:\n${other.name}, ${other.price}'),
        ),
        if (other != null) button('החלף', () => _replace(i, other, messenger)),
        button('בטל', () => _backOnShelf(i)),
      ]),
    ));
  }

  void _backOnShelf(ListItem i) {
    _gone.remove(i.code);
    sl.setNotOnShelf(i.id, false);
  }

  /// The message with "החלף" may outlive this screen: [messenger] shows the undo on the list then.
  void _replace(ListItem i, ({String name, String code, bool weighted, String price}) other,
      ScaffoldMessengerState messenger) {
    final row = sl.items.where((x) => x.id == i.id && !x.done && x.code == i.code).firstOrNull;
    if (row == null) return; // the partner got it meanwhile
    void show(SnackBar bar) => mounted ? _showOwn(bar) : messenger.showSnackBar(bar);
    if (sl.isOpen(other.name, other.code)) {
      show(SnackBar(persist: false, content: Text('${other.name} כבר ברשימה'), duration: const Duration(seconds: 3)));
      return;
    }
    Haptics.commit();
    final before = ListItem.fromJson(row.toJson());
    sl.replaceItem(row.id, other.name, other.code, weighted: other.weighted);
    final after = ListItem.fromJson(row.toJson()); // replaced already, only the saving goes on
    if (mounted) _outline([row.id], const Duration(seconds: 2));
    show(SnackBar(
      persist: false,
      content: Text('במקומו ברשימה: ${other.name}'),
      duration: const Duration(seconds: 4),
      action: SnackBarAction(label: 'בטל', onPressed: () => sl.undoReplace(before, after)),
    ));
  }

  void _say(String text) =>
      _showOwn(SnackBar(persist: false, content: Text(text), duration: const Duration(seconds: 3)));

  void _showOwn(SnackBar bar) {
    final m = ScaffoldMessenger.of(context);
    m.clearSnackBars(); // waiting news too: an undo must be there at once
    final c = _own = m.showSnackBar(bar);
    c.closed.then((_) {
      if (!mounted || !identical(_own, c)) return;
      _own = null;
      _tellNews();
    });
  }

  /// A sync brought changes from another phone: outline what is new or different, and say so once.
  void _fromOthers(ListChanges c) {
    if (!mounted) return;
    final rows = [for (final i in c.toNotice) i.id];
    if (rows.isNotEmpty) {
      Haptics.commit();
      _outline(rows, const Duration(seconds: 3));
    }
    _news = joinChanges(_news, c);
    if (_own == null) _tellNews();
  }

  void _tellNews() {
    final c = _news;
    _news = ListChanges.none;
    // as things are now: it may have waited, and some of it may be done here meanwhile
    final open = {for (final i in sl.items) if (!i.done && !_leaving.containsKey(i.id)) i.id};
    List<ListItem> still(List<ListItem> l) => [for (final i in l) if (open.contains(i.id)) i];
    final text = changesText(
        ListChanges(
          added: still(c.added),
          updated: still(c.updated),
          missing: still(c.missing),
          returned: still(c.returned),
          // ticked on both phones within the same moment: this one already said it
          ticked: [for (final i in c.ticked) if (!open.contains(i.id) && !_mine(i.id)) i],
          removed: [for (final i in c.removed) if (!sl.items.any((x) => x.id == i.id)) i],
          finished: c.finished,
        ),
        me: sl.me);
    if (text == null) return;
    // waits its turn: what is on screen may be the list's undo (messages are shared by all screens)
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(persist: false, content: Text(text), duration: const Duration(seconds: 4)));
  }

  /// Ticked on this phone during this visit.
  bool _mine(String id) => _leaving.containsKey(id) || _walk.any((w) => w.$1 == id);

  void _outline(List<String> ids, Duration time) {
    setState(() => _flash.addAll(ids));
    Future.delayed(time, () {
      if (mounted) setState(() => _flash.removeAll(ids));
    });
  }

  /// Scan what just went into the cart: tick its row, or offer to add it.
  Future<void> _scan() async {
    if (_scanning) return;
    _scanning = true;
    try {
      await _scanOnce();
    } finally {
      _scanning = false;
    }
  }

  Future<void> _scanOnce() async {
    Haptics.select();
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    switch (scanAction(code, sl.items, leaving: _leaving.keys.toSet(), lookup: widget.lookup)) {
      case ScanTick(:final item):
        _found(item);
      case ScanAlreadyInCart(:final item):
        _say('${item.name} כבר בעגלה');
      case ScanAddNew(:final product):
        final add = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(product.name),
            content: const Text('לא ברשימה. להוסיף לרשימה ולסמן?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('לא')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('הוסף וסמן')),
            ],
          ),
        );
        if (add != true || !mounted) return;
        await sl.addItem(product.name, code: product.code);
        if (!mounted) return;
        final item = sl.items.where((x) => !x.done && x.code == product.code).lastOrNull;
        if (item != null) _found(item);
      case ScanUnknown():
        _say(widget.lookup == null ? 'הברקוד לא ברשימה' : 'הברקוד לא ברשימה ולא נמצא בקטלוג');
    }
  }

  /// A scanned row: scroll it into view, outline it, and tick it the same way a tap does.
  void _found(ListItem i) {
    _outline([i.id], const Duration(milliseconds: 1100));
    void reveal({required bool retry}) {
      if (!mounted) return;
      final c = _rowKeys[i.id]?.currentContext;
      if (c != null && c.mounted) {
        Scrollable.ensureVisible(c,
            alignment: 0.3, duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 280));
      } else if (retry && _scroll.hasClients) {
        // far down a long list the row isn't built yet: jump near it (rows ~84, a heading every few), then settle on it
        final k = _shown.indexOf(i.id);
        if (k < 0) return;
        final pos = _scroll.position;
        _scroll.jumpTo((k * 96.0 - pos.viewportDimension * 0.3).clamp(0, pos.maxScrollExtent));
        WidgetsBinding.instance.addPostFrameCallback((_) => reveal(retry: false));
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => reveal(retry: true));
    _tick(i, hold: const Duration(milliseconds: 1100));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final aisle = AisleOrder.instance;
    final now = DateTime.now();
    final missing = sl.items.where((i) => !i.done && isNotOnShelf(i.note, now)).toList();
    // the whole trip in route order, ticked and missing rows too: the segments keep their places
    final trip = storeOrder(sl.items,
        dept: widget.department,
        key: (i) => productKey(i.code, i.name),
        byProduct: aisle.byProduct,
        route: _route ??= aisle.route);
    final open = [for (final i in trip) if (!i.done && !isNotOnShelf(i.note, now)) i];
    final stops = routeStops(trip, dept: widget.department, done: (i) => i.done || _leaving.containsKey(i.id));
    final stopOf = {for (final s in stops) s.dept: s};
    // the row to pick next, past the ones just ticked
    final toPick = [for (final i in open) if (!_leaving.containsKey(i.id)) widget.department(i)];
    _shown = [for (final i in open) i.id];
    final inCart = sl.items.where((i) => i.done).toList();
    final done = inCart.length;
    final total = open.length + done;
    // running total of what is already in the cart (rows still in their "leaving" moment count too)
    var cartSum = 0.0, unknown = 0;
    if (widget.cost != null) {
      for (final i in sl.items.where((i) => i.done || _leaving.containsKey(i.id))) {
        final c = widget.cost!(i);
        if (c == null) {
          unknown++;
        } else {
          cartSum += c;
        }
      }
    }
    return Scaffold(
      bottomNavigationBar: _bar(all: open.isEmpty),
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          const Text('אני בסופר'),
          if (cartSum > 0)
            Text('בעגלה: ${nis(cartSum)}${unknown > 0 ? ' + $unknown בלי מחיר' : ''}',
                style: tt.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
        actions: [
          if (_club != null)
            IconButton(
              icon: const Icon(Icons.credit_card_rounded),
              tooltip: 'כרטיס מועדון',
              onPressed: () {
                Haptics.select();
                showClubCardSheet(context, _club!);
              },
            ),
          const SizedBox(width: 4),
        ],
        bottom: StoreRouteBar(
          context,
          stops: stops,
          // only the run ahead: a learned product order may leave the department and come back
          next: toPick.isEmpty
              ? null
              : (dept: toPick.first, left: toPick.takeWhile((d) => d == toPick.first).length),
          rest: missing.isNotEmpty
              ? 'נשאר רק מה שלא היה על המדף'
              : total > 0
                  ? 'עברתם את כל המסלול'
                  : '',
        ),
      ),
      body: open.isEmpty && missing.isEmpty
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const DrawnCheck(),
                const SizedBox(height: 12),
                // the partner finished and cleared the cart: nothing is in it
                Text(done > 0 ? 'הכל בעגלה' : 'הרשימה ריקה', style: display(context, 26)),
                if (widget.onFinish != null && done > 0) ...[
                  const SizedBox(height: 6),
                  Text('נשמור את הסכום בתקציב ונפנה את הרשימה', style: TextStyle(color: cs.onSurfaceVariant)),
                ],
              ]),
            )
          : ListView(
              controller: _scroll,
              physics: kScrollPhysics,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                for (var k = 0; k < open.length; k++) ...[
                  if (k == 0 || widget.department(open[k]) != widget.department(open[k - 1]))
                    Padding(
                      padding: EdgeInsets.fromLTRB(8, k == 0 ? 4 : 18, 8, 6),
                      child: Row(children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                              color: CategoryStyles.group(widget.department(open[k])).color, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(widget.department(open[k]), style: tt.titleMedium)),
                        Text(
                            '${stopOf[widget.department(open[k])]!.done} מתוך '
                            '${stopOf[widget.department(open[k])]!.total}',
                            style: tt.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()])),
                      ]),
                    ),
                  _row(open[k]),
                ],
                // at the end of the list, where the eye is when something can't be found
                if (missing.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
                    child: Text('לא מוצאים מוצר? לחיצה ארוכה עליו מעבירה אותו לסוף',
                        textAlign: TextAlign.center, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  )
                else ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(8, open.isEmpty ? 4 : 18, 8, 0),
                    child: Text('$notOnShelfText · ${missing.length}',
                        style: tt.titleMedium?.copyWith(color: cs.onSurfaceVariant)),
                  ),
                  for (final i in missing) ..._missingRow(i),
                ],
                if (inCart.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Semantics(
                    button: true,
                    expanded: _showCart,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _showCart = !_showCart),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                        child: Row(children: [
                          Icon(Icons.shopping_cart_rounded, size: 20, color: cs.onSurfaceVariant),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Text('בעגלה · $done', style: tt.titleMedium?.copyWith(color: cs.onSurfaceVariant))),
                          Icon(_showCart ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: cs.onSurfaceVariant),
                        ]),
                      ),
                    ),
                  ),
                  if (_showCart)
                    for (final i in inCart)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                        leading: Icon(Icons.check_circle_rounded, color: cs.primary),
                        title: Text(i.name,
                            style: TextStyle(color: cs.onSurfaceVariant, decoration: TextDecoration.lineThrough)),
                        trailing: Text('החזר', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
                        onTap: () {
                          Haptics.select();
                          _unticked(i.id);
                          sl.setDone(i.id, false);
                        },
                      ),
                ],
              ],
            ),
    );
  }

  /// Under the thumb, and below the list so no row hides behind it. [all]: nothing is left to pick, so finishing
  /// is the main thing to do; until then it is scanning.
  Widget _bar({required bool all}) {
    final cs = Theme.of(context).colorScheme;
    final canFinish = widget.onFinish != null && (_leaving.isNotEmpty || sl.items.any((i) => i.done));
    Widget button(String label, IconData icon, VoidCallback onPressed, Color back, Color front) => FilledButton.icon(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: back,
            foregroundColor: front,
            minimumSize: const Size(0, 56),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            textStyle: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          icon: Icon(icon, size: 24),
          label: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
        );
    // an extra item can still be scanned and added when all is ticked, if the catalog can be searched
    final scan = all && widget.lookup == null
        ? null
        : Tooltip(
            message: 'סריקת מוצר כדי לסמן אותו',
            child: button('סריקה', Icons.qr_code_scanner_rounded, _scan, all ? cs.secondaryContainer : cs.inverseSurface,
                all ? cs.onSecondaryContainer : cs.onInverseSurface),
          );
    final finish = !all && !canFinish
        ? null
        : button('סיימתי', Icons.check_rounded, canFinish ? _finish : () => Navigator.of(context).pop(),
            all ? cs.primary : cs.secondaryContainer, all ? cs.onPrimary : cs.onSecondaryContainer);
    return Material(
      color: cs.surface,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        // here and not above the list: rows must not move under the thumb when reception comes and goes
        const SyncStrip(what: 'הסימונים'),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 8),
            child: Row(children: [
              if (scan != null) Expanded(flex: 3, child: scan),
              if (scan != null && finish != null) const SizedBox(width: 12),
              if (finish != null) Expanded(flex: all ? 3 : 2, child: finish),
            ]),
          ),
        ),
      ]),
    );
  }

  /// Still to buy, but out of the way: one tap brings it back, another takes something similar instead.
  List<Widget> _missingRow(ListItem i) {
    final cs = Theme.of(context).colorScheme;
    final own = clearNotOnShelf(i.note);
    final other = _instead(i);
    Text action(String t) => Text(t, style: TextStyle(fontSize: 14, color: cs.primary, fontWeight: FontWeight.w600));
    return [
      ListTile(
        key: ValueKey('missing-${i.id}'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        leading: Icon(Icons.remove_shopping_cart_outlined, color: cs.onSurfaceVariant),
        title: Text('${i.name}${i.kg != null ? ', ${kgText(i.kg!)}' : i.qty > 1 ? ' \u2066×${i.qty}\u2069' : ''}'),
        subtitle: own.isEmpty ? null : Text(own),
        trailing: action('החזר'),
        onTap: () {
          Haptics.select();
          _backOnShelf(i);
        },
      ),
      if (other != null)
        ListTile(
          key: ValueKey('instead-${i.id}'),
          contentPadding: const EdgeInsetsDirectional.only(start: 48, end: 8),
          title: Text('יש דומה: ${other.name}, ${other.price}', style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant)),
          trailing: action('החלף'),
          onTap: () => _replace(i, other, ScaffoldMessenger.of(context)),
        ),
    ];
  }

  Widget _row(ListItem i) {
    final cs = Theme.of(context).colorScheme;
    final price = widget.priceText(i);
    final deal = widget.onDeal(i);
    final leaving = _leaving.containsKey(i.id);
    final flash = _flash.contains(i.id);
    final fast = reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 180);
    final roomy = roomyRow(context);
    final tile = _tile(i);
    final amount = i.kg == null && i.qty <= 1
        ? null
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            // a quantity, not a deal tag: neutral
            decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
            child: Text(i.kg != null ? kgText(i.kg!) : '×${i.qty}',
                textDirection: i.kg != null ? TextDirection.rtl : TextDirection.ltr,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: cs.onSurface)),
          );
    return Padding(
      key: _rowKeys.putIfAbsent(i.id, GlobalKey.new),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Semantics(
        button: true,
        checked: leaving,
        label: [
          i.name,
          if (i.kg != null) kgText(i.kg!) else if (i.qty > 1) 'כמות ${i.qty}', // how many to take
          if (price != null) price,
          if (i.note.isNotEmpty) i.note,
        ].join(', '),
        onTap: () => _tick(i),
        // the long press, by name, in the screen reader's actions menu
        customSemanticsActions: {
          const CustomSemanticsAction(label: notOnShelfText): () => _notOnShelf(i),
          if (roomy && i.code != null) const CustomSemanticsAction(label: 'הגדלת התמונה'): () => _showPhoto(i),
        },
        excludeSemantics: true,
        child: Pressable(
        pressedScale: 0.98,
        onTap: () => _tick(i),
        onLongPress: () => _notOnShelf(i),
        child: AnimatedContainer(
          duration: fast,
          constraints: const BoxConstraints(minHeight: 76),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: cs.brightness == Brightness.dark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(18),
          ),
          // a scan or the partner just touched this row: outline it so the eye lands on it
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: flash ? cs.primary : Colors.transparent, width: 2.5),
          ),
          child: AnimatedOpacity(
            duration: fast,
            opacity: leaving ? 0.5 : 1,
            child: Row(children: [
            AnimatedSwitcher(
              duration: fast,
              switchInCurve: Curves.easeOutCubic,
              transitionBuilder: (c, a) => ScaleTransition(
                  scale: Tween(begin: 0.6, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: c)),
              child: leaving
                  ? Icon(Icons.check_circle_rounded, key: const ValueKey(1), size: 32, color: cs.primary)
                  : Icon(Icons.radio_button_unchecked_rounded, key: const ValueKey(0), size: 32, color: cs.outline),
            ),
            SizedBox(width: roomy ? 10 : 14),
            // large text on a narrow phone: the name needs the picture's width
            if (roomy) ...[
              StorePhoto(
                  code: i.code,
                  icon: tile.icon,
                  color: tile.color,
                  // during the hold a tap takes the tick back, on the photo too
                  onTap: () => leaving ? _tick(i) : _showPhoto(i),
                  onTick: () => _tick(i)),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(i.name,
                    style: display(context, 21, weight: FontWeight.w600)
                        .copyWith(decoration: leaving ? TextDecoration.lineThrough : null)),
                // the quantity sits with the price: beside the picture, a column of its own left the name too narrow
                Padding(
                  padding: EdgeInsets.only(top: amount == null ? 0 : 4), // the badge would touch the name
                  child: Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (amount != null) amount,
                    if (price != null)
                      Text(price,
                          style: TextStyle(
                              fontSize: 15, color: deal ? cs.primary : cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
                  ]),
                ),
                if (i.note.isNotEmpty)
                  Text(i.note, style: TextStyle(fontSize: 16, fontStyle: FontStyle.italic, color: cs.onSurface)),
              ]),
            ),
          ]),
          ),
        ),
      ),
      ),
    );
  }
}

/// Bottom sheet for the till: the club number big, and as a barcode on a white card.
Future<void> showClubCardSheet(BuildContext context, String number) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => _ClubCardSheet(number: number),
    );

class _ClubCardSheet extends StatelessWidget {
  final String number;
  const _ClubCardSheet({required this.number});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final modules = code128BWidths(number).fold<int>(0, (a, b) => a + b);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('כרטיס מועדון', style: tt.titleLarge),
          const SizedBox(height: 4),
          Text('להקריא או להראות בקופה', style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 20),
          Semantics(
            label: 'מספר מועדון ${number.split('').join(' ')}',
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                groupDigits(number),
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                  color: cs.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          // scanners read dark bars on light; keep the card white in dark mode too
          ExcludeSemantics(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: cs.brightness == Brightness.light ? Border.all(color: cs.outlineVariant) : null,
              ),
              child: LayoutBuilder(builder: (context, c) {
                // at most 3 logical px per module, so short numbers don't become a wall of thick bars
                final w = (modules * 3.0).clamp(0.0, c.maxWidth);
                return Center(
                  child: SizedBox(
                    width: w,
                    height: 96,
                    child: CustomPaint(painter: Code128Painter(number)),
                  ),
                );
              }),
            ),
          ),
        ]),
      ),
    );
  }
}
