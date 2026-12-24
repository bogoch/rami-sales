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
import '../product_image.dart';
import '../quick_add.dart';
import '../shopping.dart';
import '../sync_strip.dart';
import '../tidy.dart';
import '../ui.dart';
import 'scan_screen.dart';
import 'store_add_sheet.dart';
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

/// Not on the list, but the store sells it: offer to add it and tick it (or a row that means it).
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
  /// Today's price of one, for a product that isn't on the list.
  final String? Function(Product)? productPrice;
  /// What the products scanned in one go cost together, deals included.
  final ScanCosts? costs;
  /// The list's own search and the row of a result, for adding here.
  final List<Product> Function(String q)? search;
  final Widget Function(Product p, VoidCallback onTap)? suggestion;
  /// The one row of [open] that a product missing from the list probably is ("חלב" for a carton of milk), or null.
  final ListItem? Function(Product, List<ListItem> open)? meaning;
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
      this.productPrice,
      this.costs,
      this.search,
      this.suggestion,
      this.meaning,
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
    showPhoto(context, code: i.code!, name: i.title, price: widget.priceText(i), icon: t.icon, color: t.color);
  }

  /// Club number from settings, for the till; null when not set.
  String? _club;

  @override
  void dispose() {
    WakelockPlus.disable().catchError((_) {});
    sl.removeListener(_changed);
    widget.prices?.removeListener(_newPrices);
    _others.cancel();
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
  /// Rows the partner just changed, or that just came: outlined for a moment so the eye lands on them.
  final Set<String> _flash = {};
  late final StreamSubscription<ListChanges> _others;
  /// Changes from other phones not told yet: they wait for this phone's own message, which may hold an undo.
  ListChanges _news = ListChanges.none;
  /// This phone's own message, while it is on screen.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _own;
  /// The camera or the add sheet is open: a second tap doesn't open another, and news waits.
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
  void _tick(ListItem i) {
    if (_leaving.remove(i.id) != null) {
      setState(() {}); // a second tap within the moment takes it back
      return;
    }
    Haptics.commit();
    final undo = _putInCart(i);
    _showOwn(SnackBar(persist: false, 
      content: Text('${i.title} בעגלה'),
      duration: const Duration(seconds: 3),
      action: SnackBarAction(label: 'בטל', onPressed: undo),
    ));
  }

  /// Ticks a row: it stays for a moment, then leaves to the cart. Returns the undo.
  Future<void> Function() _putInCart(ListItem i) {
    // found after all: back in its place to be ticked
    if (isNotOnShelf(i.note, DateTime.now())) sl.setNotOnShelf(i.id, false);
    setState(() => _leaving[i.id] = i);
    var row = i;
    Future.delayed(const Duration(milliseconds: 450), () {
      if (!mounted || _leaving.remove(i.id) == null) return;
      row = _current(i);
      _ticked(row);
      sl.setDone(row.id, true); // the partner may have ticked it during the hold
    });
    return () async {
      if (_leaving.remove(i.id) != null) {
        if (mounted) setState(() {});
      } else if (sl.items.any((x) => x.id == row.id && x.done)) {
        _unticked(row.id);
        await sl.setDone(row.id, false);
      }
    };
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
              ? '${i.title} הועבר לסוף הרשימה'
              : 'הועבר לסוף. יש דומה:\n${shownName(other.code, other.name)}, ${other.price}'),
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
      show(SnackBar(persist: false, content: Text('${shownName(other.code, other.name)} כבר ברשימה'), duration: const Duration(seconds: 3)));
      return;
    }
    Haptics.commit();
    final before = ListItem.fromJson(row.toJson());
    sl.replaceItem(row.id, other.name, other.code, weighted: other.weighted);
    final after = ListItem.fromJson(row.toJson()); // replaced already, only the saving goes on
    if (mounted) _outline([row.id], const Duration(seconds: 2));
    show(SnackBar(
      persist: false,
      content: Text('במקומו ברשימה: ${shownName(other.code, other.name)}'),
      duration: const Duration(seconds: 4),
      action: SnackBarAction(label: 'בטל', onPressed: () => sl.undoReplace(before, after)),
    ));
  }

  void _showOwn(SnackBar bar) {
    final m = ScaffoldMessenger.of(context);
    m.clearSnackBars(); // waiting news too: an undo must be there at once
    final c = _own = m.showSnackBar(bar);
    c.closed.then((_) {
      if (!mounted || !identical(_own, c)) return;
      _own = null;
      if (!_scanning) _tellNews();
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
    if (_own == null && !_scanning) _tellNews();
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

  /// The camera stays open, and every scan means "this went into the cart".
  Future<void> _scan() async {
    if (_scanning) return;
    _scanning = true;
    Haptics.select();
    try {
      await scanMany(context, countText: (n) => n == 1 ? 'סומן אחד' : 'סומנו $n', onCode: _scanned, costs: widget.costs);
    } finally {
      _scanning = false;
    }
    if (mounted && _own == null) _tellNews(); // it waited behind the camera
  }

  Future<QuickResult> _scanned(String code) async {
    final r = _byBarcode(code);
    if (r != null) return r;
    final p = widget.lookup?.call(code);
    if (p != null) return _ask(p);
    return QuickResult(
      name: 'המוצר לא נמצא',
      status: widget.lookup == null ? 'הברקוד לא ברשימה' : 'הברקוד לא ברשימה ולא נמצא בקטלוג',
      tone: QuickTone.miss,
    );
  }

  /// The card for a barcode that is on the list (ticked now) or in the cart; null when it is neither.
  QuickResult? _byBarcode(String code) =>
      switch (scanAction(code, sl.items, leaving: _leaving.keys.toSet(), lookup: widget.lookup)) {
        ScanTick(:final item) => _tickCard(item),
        ScanAlreadyInCart(:final item) => _inCartCard(item, more: _oneMore(item.name, widget.lookup?.call(code))),
        _ => null,
      };

  QuickResult _inCartCard(ListItem i, {QuickAction? more}) => QuickResult(
      name: i.title,
      code: i.code,
      price: widget.priceText(i),
      cat: _catOf(i),
      status: 'כבר בעגלה',
      tone: QuickTone.same,
      actions: [if (more != null) more]);

  /// A second pack of what is in the cart. Null for a barcode the catalog doesn't know (yet).
  QuickAction? _oneMore(String name, Product? p) =>
      p == null ? null : QuickAction('עוד אחד', () => _addToCart(name, product: p));

  String? _catOf(ListItem i) => i.code == null ? null : widget.lookup?.call(i.code!)?.cats.firstOrNull;

  /// Ticks a row that was on the list. [scanned]: another product than the row says, which was found to be it: the
  /// row becomes that product (its amount and note stay), so the receipt and the budget know what was bought.
  QuickResult _tickCard(ListItem i, {Product? scanned}) {
    final before = ListItem.fromJson(i.toJson());
    // a row of its own for this product (the partner's, a moment ago) would swallow this one
    final swap = scanned != null && !sl.isOpen(scanned.name, scanned.code);
    if (swap) sl.replaceItem(i.id, scanned.name, scanned.code, weighted: scanned.weighted);
    final after = ListItem.fromJson(i.toJson()); // replaced already, only the saving goes on
    final undo = _putInCart(i);
    final inCart = sl.items.where((x) => x.done || _leaving.containsKey(x.id)).length;
    late final QuickResult r;
    return r = QuickResult(
      name: scanned?.title ?? i.title,
      code: scanned?.code ?? i.code,
      cat: scanned?.cats.firstOrNull ?? _catOf(i),
      price: scanned == null || swap ? widget.priceText(i) : null,
      note: scanned == null ? null : 'זה ה״${before.title}״ מהרשימה',
      status: 'סומן, $inCart מתוך ${sl.items.length}',
      short: 'סומן',
      qty: i.qty,
      kg: i.kg,
      weighted: i.kg != null,
      tone: QuickTone.done,
      count: 1,
      actions: [
        QuickAction.undo(() async {
          await undo();
          if (swap) await sl.undoReplace(before, after);
          return r.undone();
        })
      ],
    );
  }

  /// Not on the list by its barcode: never added without a tap. A row that probably means it is asked about first.
  QuickResult _ask(Product p) {
    final open = [for (final i in sl.items) if (!i.done && !_leaving.containsKey(i.id)) i];
    final row = widget.meaning?.call(p, open);
    final price = widget.productPrice?.call(p);
    // the list may have changed while the card waited
    final add = QuickAction(row == null ? 'הוסף וסמן' : 'מוצר חדש: הוסף וסמן',
        () async => _byBarcode(p.code) ?? await _addToCart(p.name, product: p));
    return QuickResult(
      name: p.title,
      code: p.code,
      cat: p.cats.firstOrNull,
      price: row == null ? price : null,
      note: row == null ? null : price,
      status: row == null ? 'לא ברשימה' : 'זה ה״${row.title}״ שברשימה?',
      tone: QuickTone.offer,
      actions: [
        if (row != null)
          QuickAction('כן, לסמן', () async {
            final now = _current(row);
            final there = sl.items.any((x) => x.id == now.id);
            if (there && !now.done && !_leaving.containsKey(now.id)) return _tickCard(now, scanned: p);
            return there ? _inCartCard(now) : _ask(p);
          }),
        add,
      ],
    );
  }

  /// Something that isn't on the list, without a scan.
  Future<void> _add() async {
    if (_scanning) return;
    _scanning = true;
    Haptics.select();
    try {
      await showStoreAddSheet(
        context,
        prices: widget.prices,
        search: widget.search ?? (_) => const [],
        tile: widget.suggestion ?? (p, onTap) => ListTile(title: Text(p.title), onTap: onTap),
        onProduct: (p) async {
          final open = [for (final i in sl.items) if (!i.done && !_leaving.containsKey(i.id)) i];
          return _onListAlready((i) => i.code != null && sameBarcode(i.code!, p.code), p.name, p) ??
              // the row it may mean is asked about, as after a scan; otherwise the tap was the answer
              (widget.meaning?.call(p, open) != null ? _ask(p) : await _addToCart(p.name, product: p, typed: true));
        },
        onText: (t) async =>
            _onListAlready((i) => i.code == null && i.name.trim() == t, t, null) ?? await _addToCart(t, typed: true),
      );
    } finally {
      _scanning = false;
    }
    if (mounted && _own == null) _tellNews();
  }

  /// The card for a row that is there: an open one is ticked, one in the cart can be taken once more.
  QuickResult? _onListAlready(bool Function(ListItem) same, String name, Product? p) {
    final rows = sl.items.where(same).toList();
    if (rows.isEmpty) return null;
    final open = rows.where((i) => !i.done && !_leaving.containsKey(i.id)).firstOrNull;
    if (open != null) return _tickCard(open);
    return _inCartCard(rows.first,
        more: QuickAction('עוד אחד', () => _addToCart(name, product: p, typed: true)));
  }

  /// A new row, straight into the cart. [typed]: it may also have been meant only for the list.
  Future<QuickResult> _addToCart(String name, {Product? product, bool typed = false}) async {
    _flushLeaving(); // a row on its way to the cart would grow instead
    final added = await addOne(name, code: product?.code);
    final row = added.row;
    final untick = row == null || !mounted ? null : _putInCart(row);
    late final QuickResult r;
    return r = QuickResult(
      name: name,
      code: product?.code,
      cat: product?.cats.firstOrNull,
      price: product == null ? null : widget.productPrice?.call(product),
      status: 'נוסף לרשימה וסומן',
      short: 'נוסף וסומן',
      weighted: product?.weighted ?? false,
      tone: QuickTone.added,
      count: 1,
      actions: [
        if (typed)
          QuickAction('רק לרשימה', () async {
            await untick?.call();
            if (mounted && row != null) _outline([row.id], const Duration(seconds: 3));
            late final QuickResult onList;
            return onList = QuickResult(
              name: name,
              code: r.code,
              cat: r.cat,
              price: r.price,
              status: 'ברשימה, עוד לא בעגלה',
              tone: QuickTone.added,
              actions: [
                QuickAction.undo(() async {
                  await added.undo();
                  return onList.undone();
                })
              ],
            );
          }),
        QuickAction.undo(() async {
          await untick?.call();
          await added.undo();
          return r.undone();
        }),
      ],
    );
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
                        title: Text(i.title,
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
  /// is the main thing to do; until then it is scanning. Without room for three the icons go, not the words.
  Widget _bar({required bool all}) {
    final cs = Theme.of(context).colorScheme;
    final canFinish = widget.onFinish != null && (_leaving.isNotEmpty || sl.items.any((i) => i.done));
    final icons = roomyRow(context, need: 240);
    // the icon above the word: three of them fit side by side
    Widget button(String label, IconData icon, VoidCallback onPressed, Color back, Color front) => FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: back,
            foregroundColor: front,
            minimumSize: const Size(0, 60),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            textStyle: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.2),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (icons) Icon(icon, size: 22),
            FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
          ]),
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
            child: Row(spacing: 8, children: [
              if (scan != null) Expanded(child: scan),
              Expanded(
                child: Tooltip(
                  message: 'הוספת מוצר שלא ברשימה',
                  child: button('הוספה', Icons.add_rounded, _add, cs.secondaryContainer, cs.onSecondaryContainer),
                ),
              ),
              if (finish != null) Expanded(child: finish),
            ]),
          ),
        ),
      ]),
    );
  }

  /// The small picture of a row at the end of the list. Without one the name has the width, as in [_row].
  Widget? _smallPhoto(String? code, ({String icon, Color color}) tile) {
    if (!roomyRow(context)) return null;
    final fallback = CategoryTile(icon: tile.icon, color: tile.color, size: 44);
    return code == null ? fallback : ProductImage(code: code, size: 44, fallback: fallback);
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
        leading: _smallPhoto(i.code, _tile(i)),
        title: Text('${i.title}${i.kg != null ? ', ${kgText(i.kg!)}' : i.qty > 1 ? ' \u2066×${i.qty}\u2069' : ''}'),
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
          contentPadding: const EdgeInsetsDirectional.only(start: 32, end: 8),
          leading: _smallPhoto(other.code, _tile(ListItem(id: '', name: other.name, code: other.code))),
          title: Text('יש דומה: ${shownName(other.code, other.name)}, ${other.price}', style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant)),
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
      key: ValueKey('row-${i.id}'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Semantics(
        button: true,
        checked: leaving,
        label: [
          i.title,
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
          // the partner just touched this row, or it is new: outline it so the eye lands on it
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
                Text(i.title,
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
