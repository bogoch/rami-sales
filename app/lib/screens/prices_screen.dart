import 'package:flutter/material.dart';

import '../already_on_list.dart';
import '../alternatives.dart';
import '../best_seen.dart';
import '../catalog.dart';
import '../category_style.dart';
import '../data.dart';
import '../fly_to_list.dart';
import '../history.dart';
import '../logic.dart';
import '../price_chart.dart';
import '../price_moves.dart';
import '../models.dart';
import '../product_image.dart';
import '../search_rank.dart';
import '../settings.dart';
import '../shopping.dart';
import '../ui.dart';
import '../watch.dart';
import 'deal_card.dart';
import 'price_moves_view.dart';
import 'scan_screen.dart';
import '../voice.dart';

/// Every product in the store with its full price (from the PriceFull transparency file), not only deals.
class PricesScreen extends StatefulWidget {
  final Settings settings;
  final Api api;
  final DealsFile? file;
  final int loads; // goes up each time the deals came from the network
  final int watchCount; // followed things on sale now
  final VoidCallback? onWatch; // "מעקב" lives here
  const PricesScreen(
      {super.key,
      required this.settings,
      required this.api,
      required this.file,
      this.loads = 0,
      this.watchCount = 0,
      this.onWatch});

  @override
  State<PricesScreen> createState() => _PricesScreenState();
}

class _PricesScreenState extends State<PricesScreen> {
  Catalog? _catalog;
  final _ctl = TextEditingController();
  String? _error;
  String _q = '';
  bool _promoOnly = false;
  bool _newOnly = false;
  bool _moved = false; // "מה זז השבוע"
  PriceHistory? _history; // asked for only once the chip is tapped
  bool _historyFailed = false;
  ({PriceHistory h, Catalog c, PriceMoves moves})? _movesMemo;
  final _drawn = <String>{}; // rows whose price line has already drawn itself
  late Map<String, Deal> _dealsById = liveDealsById(widget.file?.deals ?? const []);
  late String _store = widget.settings.storeId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Kept alive in a tab: when the store or the day's data changes, refresh what depends on it (keeping the search).
  @override
  void didUpdateWidget(covariant PricesScreen old) {
    super.didUpdateWidget(old);
    if (!identical(old.file, widget.file)) {
      _dealsById = liveDealsById(widget.file?.deals ?? const []);
    }
    final g0 = old.file?.generated, g1 = widget.file?.generated;
    // new data, or the network is back and these prices are an older saved copy (or none)
    final check = widget.loads != old.loads || (g0 != null && g1 != null && g0 != g1);
    if (_store != widget.settings.storeId || (check && (_catalog == null || _catalog!.generated != g1))) {
      if (_store != widget.settings.storeId) {
        _catalog = null; // don't show the old store's prices meanwhile
        _history = null;
      }
      _store = widget.settings.storeId;
      _load();
      if (_moved) _loadHistory();
    }
  }

  Future<void> _loadHistory() async {
    final store = widget.settings.storeId;
    setState(() => _historyFailed = false);
    try {
      final h = await widget.api.history(store);
      if (mounted && store == widget.settings.storeId) setState(() => _history = h);
    } catch (_) {
      if (mounted && store == widget.settings.storeId && _history == null) setState(() => _historyFailed = true);
    }
  }

  PriceMoves _moves(PriceHistory h, Catalog c) {
    final m = _movesMemo;
    if (m != null && identical(m.h, h) && identical(m.c, c)) return m.moves;
    final moves = priceMoves(h, c);
    _movesMemo = (h: h, c: c, moves: moves);
    return moves;
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  /// Runs a search as if it was typed (example chips, voice).
  void _search(String q) {
    _ctl.value = TextEditingValue(text: q, selection: TextSelection.collapsed(offset: q.length));
    setState(() => _q = q.trim());
  }

  static const _examples = ['חלב', 'ביצים', 'קפה'];

  /// Before the first search, when the household has no regular products yet: what the screen does,
  /// a few searches to start from, and the scanner for a product in hand.
  Widget _idle(TextTheme tt, ColorScheme cs) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.manage_search_rounded, size: 48, color: cs.outline),
            const SizedBox(height: 12),
            Text('כל מוצר בסניף, עם המחיר שלו', style: tt.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(
              'מחיר רגיל, מחיר במבצע ומחיר לק״ג או לליטר',
              textAlign: TextAlign.center,
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              for (final q in _examples)
                ActionChip(
                  avatar: Icon(Icons.search_rounded, size: 18, color: cs.onSurfaceVariant),
                  label: Text(q),
                  tooltip: 'חיפוש $q',
                  onPressed: () {
                    Haptics.select();
                    _search(q);
                  },
                ),
            ]),
            const SizedBox(height: 12),
            TextButton.icon(
              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
              label: const Text('או סריקת ברקוד'),
              onPressed: _scan,
            ),
          ]),
        ),
      );

  Future<void> _voice() async {
    final t = await listenOnce(context);
    if (t == null || !mounted) return;
    _search(t);
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final store = widget.settings.storeId;
    try {
      await for (final c in widget.api.catalogs(store, have: _catalog)) {
        if (_catalog != null) await Fingers.up();
        if (!mounted || store != widget.settings.storeId) return;
        if (!identical(_catalog, c)) setState(() => _catalog = c);
      }
    } catch (_) {
      if (mounted && store == widget.settings.storeId && _catalog == null) setState(() => _error = 'לא הצלחתי לטעון את המחירים. בדוק את החיבור ונסה שוב.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final cat = _catalog;
    final newList = cat?.newProducts ?? const <Product>[];
    final showNew = _newOnly && newList.isNotEmpty && !_moved;
    final query = SearchQuery(_q);
    final hits = cat == null
        ? const <Product>[]
        : showNew
            ? newList
                .where((p) =>
                    (!_promoOnly || effectivePrice(p, _dealsById, skipTags: widget.settings.hiddenTags).deal != null) &&
                    (_q.length < 2 || query.matches(p)))
                .toList()
            : _q.length < 2
                ? const <Product>[]
                : cat.search(_q,
                    limit: 80, onPromoOnly: _promoOnly, dealsById: _dealsById, skipTags: widget.settings.hiddenTags,
                    bought: ShoppingList.instance.boughtCodes);
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(title: Text('מחירים · ${widget.settings.storeName}'), actions: [
        if (widget.onWatch != null)
          TextButton.icon(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            icon: Badge(
                isLabelVisible: widget.watchCount > 0,
                label: Text('${widget.watchCount}'),
                child: const Icon(Icons.notifications_none_rounded)),
            label: const Text('מעקב'),
            onPressed: widget.onWatch,
          ),
        const SizedBox(width: 4),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
            controller: _ctl,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'שם מוצר, חברה או ברקוד',
              filled: true,
              fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'חיפוש קולי', icon: const Icon(Icons.mic_none_rounded), onPressed: _voice),
                IconButton(
                  tooltip: 'סריקת ברקוד',
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  onPressed: _scan,
                ),
              ]),
            ),
            onChanged: (v) => setState(() => _q = v.trim()),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  FilterChip(
                    label: const Text('רק במבצע'),
                    selected: _promoOnly,
                    onSelected: (v) {
                      Haptics.select();
                      setState(() => _promoOnly = v);
                    },
                  ),
                  // "new" and "moved" are two different lists: choosing one leaves the other
                  if (newList.isNotEmpty)
                    FilterChip(
                      label: Text('חדש על המדף · ${newList.length}'),
                      selected: showNew,
                      onSelected: (v) {
                        Haptics.select();
                        setState(() {
                          _newOnly = v;
                          if (v) _moved = false;
                        });
                      },
                    ),
                  if (cat != null)
                    FilterChip(
                      label: const Text('מה זז השבוע'),
                      selected: _moved,
                      onSelected: (v) {
                        Haptics.select();
                        FocusManager.instance.primaryFocus?.unfocus(); // the keyboard would hide the news
                        setState(() {
                          _moved = v;
                          if (v) _newOnly = false;
                        });
                        if (v) _loadHistory();
                      },
                    ),
                ]),
                if (cat != null && newList.isEmpty && !_moved)
                  Text('${grouped(cat.products.length)} מוצרים בסניף',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ],
            ),
          ),
        ),
        Expanded(
          child: cat == null
              ? Center(
                  child: _error == null
                      ? Column(mainAxisSize: MainAxisSize.min, children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 14),
                          Text('טוען מחירים מ${widget.settings.storeName}…',
                              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                        ])
                      : Column(mainAxisSize: MainAxisSize.min, children: [
                          Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)),
                          FilledButton.tonal(onPressed: _load, child: const Text('נסה שוב')),
                        ]),
                )
              : _moved
                  ? _movedBody(cat, query)
              : _q.length < 2 && !showNew
                  ? _ourProducts(cat).isNotEmpty
                      ? ListView(
                          physics: kScrollPhysics,
                          padding: const EdgeInsets.only(bottom: 24),
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                              child: Text('המוצרים שלכם', style: tt.titleSmall?.copyWith(color: cs.onSurfaceVariant)),
                            ),
                            for (final p in _ourProducts(cat)) _row(p),
                          ],
                        )
                      : _idle(tt, cs)
                  : hits.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text('לא נמצאו מוצרים', style: tt.titleMedium),
                              const SizedBox(height: 6),
                              Text(
                                _promoOnly ? 'אולי אין עליו מבצע עכשיו. נסו בלי הסינון.' : 'נסו מילה קצרה יותר, או ברקוד.',
                                textAlign: TextAlign.center,
                                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                              ),
                              if (_q.length >= 2) ...[
                                const SizedBox(height: 16),
                                // its own context: the flight takes off from the button
                                Builder(
                                  builder: (context) => FilledButton.tonalIcon(
                                    icon: const Icon(Icons.playlist_add_rounded, size: 20),
                                    label: Text('הוסף "$_q" לרשימה', maxLines: 1, overflow: TextOverflow.ellipsis),
                                    onPressed: () async {
                                      Haptics.commit();
                                      final q = _q, messenger = ScaffoldMessenger.of(context);
                                      FlyToList.add(context,
                                          already: ShoppingList.instance.isOpen(q, null),
                                          from: FlyToList.rectOf(context),
                                          child: CircleAvatar(
                                              backgroundColor: cs.secondaryContainer,
                                              child: Icon(Icons.playlist_add_rounded, color: cs.onSecondaryContainer)));
                                      final grown = await ShoppingList.instance.addItem(q);
                                      if (!messenger.mounted || sayAlreadyOnList(messenger, grown)) return;
                                      messenger
                                        ..hideCurrentSnackBar()
                                        ..showSnackBar(SnackBar(content: Text('נוסף לרשימה: $q')));
                                    },
                                  ),
                                ),
                              ],
                            ]),
                          ),
                        )
                      : ListView.builder(
                          physics: kScrollPhysics,
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: hits.length,
                          itemBuilder: (_, i) => _row(hits[i]),
                        ),
        ),
      ]),
    );
  }

  Widget _movedBody(Catalog cat, SearchQuery query) {
    final h = _history;
    if (h == null) {
      return Center(
        child: _historyFailed
            ? SingleChildScrollView( // the keyboard may be open
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('לא הצלחתי לטעון את שינויי המחירים. בדקו את החיבור ונסו שוב.',
                          textAlign: TextAlign.center)),
                  FilledButton.tonal(onPressed: _loadHistory, child: const Text('נסו שוב')),
                ]),
              )
            : const CircularProgressIndicator(semanticsLabel: 'טוען את שינויי המחירים'),
      );
    }
    final all = _moves(h, cat);
    final filtered = _promoOnly || _q.length >= 2;
    return PriceMovesView(
      moves: [
        for (final m in all.moves)
          if ((!_promoOnly ||
                  effectivePrice(m.product, _dealsById, skipTags: widget.settings.hiddenTags).deal != null) &&
              (_q.length < 2 || query.matches(m.product)))
            m,
      ],
      asOf: all.asOf,
      suspicious: all.suspicious,
      filtered: filtered,
      dealsById: _dealsById,
      skipTags: widget.settings.hiddenTags,
      drawn: _drawn,
      onTap: _sheet,
    );
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    final p = _catalog?.scanned(code);
    if (p != null) {
      _sheet(p);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_catalog == null
            ? 'המחירים עוד נטענים, נסה שוב בעוד רגע'
            : 'הברקוד $code לא נמכר ב${widget.settings.storeName}'),
      ));
    }
  }

  /// Before a search: the products this household pins or buys most, with today's price at this branch.
  List<Product> _ourProducts(Catalog cat) {
    final sl = ShoppingList.instance;
    final codes = <String>{
      for (final st in sl.staples)
        if (st.code != null) st.code!,
      for (final b in (sl.bought.values.where((b) => b.code != null && b.count >= 2).toList()
        ..sort((a, b) => b.count.compareTo(a.count))))
        b.code!,
    };
    return [
      for (final c in codes)
        if (cat.byCode[c] case final p?) p,
    ].take(15).toList();
  }

  Widget _row(Product p) {
    final cs = Theme.of(context).colorScheme;
    final ep = effectivePrice(p, _dealsById, skipTags: widget.settings.hiddenTags);
    final c = p.cats.isEmpty ? null : p.cats.first;
    final ul = unitLabel(p.unit);
    return ListTile(
      leading: ProductImage(
        code: p.code,
        size: 48,
        fallback: CategoryTile(icon: CategoryStyles.iconOfCat(c), color: CategoryStyles.colorOfCat(c), size: 48),
      ),
      title: Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text([
        if (p.brand.isNotEmpty) p.brand,
        if (p.perUnit != null && ul != null) '${nis(effectivePerUnit(p, _dealsById, skipTags: widget.settings.hiddenTags)!)} $ul',
        if (p.shrink != null) 'האריזה קטנה, יקר ב־${pctText(p.shrink!.pct)}',
        if (p.newSince != null)
          'חדש מ־${int.parse(p.newSince!.substring(8))}.${int.parse(p.newSince!.substring(5, 7))}',
      ].join(' · ')),
      // the row's height comes from the name, so two large prices shrink a little rather than spill out of it
      trailing: FittedBox(
       fit: BoxFit.scaleDown,
       child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(nis(ep.price),
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: ep.item != null ? cs.primary : cs.onSurface)),
          if (ep.item != null)
            Text(nis(p.price),
                style: TextStyle(
                  fontSize: 13,
                  decoration: TextDecoration.lineThrough,
                  color: cs.onSurfaceVariant,
                )),
        ],
       ),
      ),
      onTap: () => _sheet(p),
    );
  }

  void _sheet(Product p) => showProductSheet(context, p,
      settings: widget.settings, api: widget.api, dealsById: _dealsById, catalog: _catalog);
}

/// Product details: prices, cheaper alternatives, other stores, add to list / follow / pin as a regular product.
/// [onReplace] (from the shopping list) swaps the list item for an alternative instead of adding it.
void showProductSheet(
  BuildContext context,
  Product p, {
  required Settings settings,
  required Api api,
  required Map<String, Deal> dealsById,
  Catalog? catalog,
  void Function(Product)? onReplace,
  Widget? controls,
  Widget? footer,
}) {
  Haptics.select();
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => ProductSheet(
        product: p,
        settings: settings,
        api: api,
        dealsById: dealsById,
        catalog: catalog,
        onReplace: onReplace,
        controls: controls,
        footer: footer),
  );
}

class ProductSheet extends StatefulWidget {
  final Product product;
  final Settings settings;
  final Api api;
  final Map<String, Deal> dealsById;
  final Catalog? catalog;
  final void Function(Product)? onReplace;

  /// For a product opened from its row on the list: how many, delete. Replaces the add button.
  final Widget? controls;

  /// Extra controls at the bottom (the shopping list puts the item's note there).
  final Widget? footer;
  const ProductSheet(
      {super.key,
      required this.product,
      required this.settings,
      required this.api,
      required this.dealsById,
      this.catalog,
      this.onReplace,
      this.controls,
      this.footer});

  @override
  State<ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends State<ProductSheet> {
  /// Regular price of this product in the user's other stores (null = not sold there / failed to load).
  late final Future<Map<String, double?>> _others = _loadOthers();

  Product get p => widget.product;

  /// 30-day history of this store; null while loading, or when the file isn't published (older site).
  ProductHistory? _history;
  bool _historyLoaded = false;

  @override
  void initState() {
    super.initState();
    widget.api
        .history(widget.settings.storeId)
        .then((h) {
          if (mounted) setState(() => _history = h.of(p.code));
        })
        .catchError((_) {})
        .whenComplete(() {
          if (mounted) setState(() => _historyLoaded = true);
        });
  }

  Widget _historySection() {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final h = _history;
    if (!_historyLoaded) return const SizedBox(height: 8);
    if (h == null || h.chartDays < 2) {
      // min30 is the lowest *regular* price of the month (that series goes back the full 30 days)
      return p.min30 != null ? _line('מחיר רגיל הכי נמוך ב־30 יום', '${nis(p.min30!)}') : const SizedBox.shrink();
    }
    final now = plainPrice(p, widget.dealsById, skipTags: widget.settings.hiddenTags).price;
    final lo = h.lowest, day = h.lowestDay;
    final today = DateTime.now();
    // "lowest" claims use deal prices, which are only known since dealSince: name the real window
    final note = h.fillingNote(today);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: Text('המחיר ב־${h.chartDays} הימים האחרונים', style: tt.titleSmall)),
        if (h.isLowest(now))
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(8)),
            child: Text(h.lowestLabel(today),
                style: TextStyle(color: cs.onSecondaryContainer, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
      ]),
      const SizedBox(height: 8),
      PriceChart(history: h),
      if (note != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(note, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ),
      const SizedBox(height: 6),
      if (h.waitHint(onDealNow: now < p.price - 0.005, today: today) case final hint?)
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.schedule_rounded, size: 18, color: cs.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(child: Text(hint, style: tt.bodyMedium)),
          ]),
        ),
      // while the window fills the badge already says "הכי זול מאז …": don't say it twice
      if (lo != null && h.knownDays >= 2 && !(h.isLowest(now) && !h.dealWindowFull(today)))
        _line(
          h.lowestLabel(today, full: 'הכי זול בתקופה'),
          '${nis(lo)}${day != null && now > lo + 0.005 ? ' (${day.day}.${day.month})' : ''}',
        ),
    ]);
  }

  /// Coupons and insurance perks need extra steps, so they don't make a product "cheaper".
  late final List<Alternative> _alts = widget.catalog == null
      ? const []
      : cheaperAlternatives(p, widget.catalog!, widget.dealsById, skipTags: _altSkip);
  late final _altSkip = {...widget.settings.hiddenTags, 'coupon', 'insurance'};

  Widget _altRow(Alternative a) {
    final cs = Theme.of(context).colorScheme;
    final q = a.product;
    final ep = effectivePrice(q, widget.dealsById, skipTags: _altSkip);
    final c = q.cats.isEmpty ? null : q.cats.first;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: ProductImage(
        code: q.code,
        size: 40,
        fallback: CategoryTile(icon: CategoryStyles.iconOfCat(c), color: CategoryStyles.colorOfCat(c), size: 40),
      ),
      title: Text(q.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${nis(a.perUnit)} ${perUnitLabel(q.unit)} · זול ב־${pctText(a.pctCheaper)}',
          style: TextStyle(color: saveGreen(context), fontWeight: FontWeight.w600)),
      trailing: widget.onReplace != null
          ? TextButton(
              onPressed: () {
                Haptics.commit();
                widget.onReplace!(q);
                Navigator.of(context).pop();
              },
              child: const Text('החלף'),
            )
          : Text('${nis(ep.price)}',
              style: TextStyle(fontWeight: FontWeight.w700, color: ep.item != null ? cs.primary : null)),
      // opens on top of this sheet; replacing from there closes both
      onTap: () => showProductSheet(context, q,
          settings: widget.settings,
          api: widget.api,
          dealsById: widget.dealsById,
          catalog: widget.catalog,
          onReplace: widget.onReplace == null
              ? null
              : (x) {
                  widget.onReplace!(x);
                  if (mounted) Navigator.of(context).pop();
                }),
    );
  }

  Future<Map<String, double?>> _loadOthers() async {
    final s = widget.settings;
    final out = <String, double?>{};
    await Future.wait([
      for (final m in s.myStores.where((m) => m.id != s.storeId))
        widget.api.catalog(m.id).then((c) => out[m.id] = c.byCode[p.code]?.price).catchError((_) => out[m.id] = null),
    ]);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final s = widget.settings;
    final ep = effectivePrice(p, widget.dealsById, skipTags: s.hiddenTags);
    final ul = unitLabel(p.unit);
    final c = p.cats.isEmpty ? null : p.cats.first;
    final alts = _alts;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            ProductImage(
              code: p.code,
              size: sheetPhoto(context),
              large: true,
              zoom: p.title,
              fallback: CategoryTile(
                  icon: CategoryStyles.iconOfCat(c), color: CategoryStyles.colorOfCat(c), size: sheetPhoto(context)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.title, style: tt.titleMedium),
                if (p.brand.isNotEmpty) Text(p.brand, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                Text('ברקוד ${p.code}', style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ]),
            ),
          ]),
          if (widget.controls != null) widget.controls!,
          const SizedBox(height: 16),
          _line('מחיר רגיל', '${nis(p.price)}'),
          // the long memory of what this family paid at best (bought or followed products only)
          if (bestSeenLine(s.storeId, p.code, ep.price, perKg: p.weighted) case final seen?)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(seen, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
          if (ep.item != null) _line('במבצע', '${nis(ep.price)} ליחידה', color: cs.primary),
          if (p.perUnit != null && ul != null)
            if (ep.item != null && p.price > 0)
              _line('מחיר ליחידת מידה', '${nis(ep.item!.promoPU ?? p.perUnit! * ep.price / p.price)} $ul במבצע',
                  color: cs.primary)
            else
              _line('מחיר ליחידת מידה', '${nis(p.perUnit!)} $ul'),
          if (p.shrink != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  'האריזה קטנה מ־${_qty(p.shrink!.from)} ל־${_qty(p.shrink!.to)} '
                  'ב־${int.parse(p.shrink!.at.substring(8))}.${int.parse(p.shrink!.at.substring(5, 7))}, '
                  'בלי ירידה מקבילה במחיר. בפועל זה יקר ב־${pctText(p.shrink!.pct)} ${unitLabel(p.unit) ?? 'ליחידה'}.',
                  style: TextStyle(color: cs.onErrorContainer),
                ),
              ),
            ),
          _historySection(),
          if (ep.deal != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TextButton.icon(
                icon: const Icon(Icons.local_offer_outlined),
                label: Text(ep.deal!.desc, maxLines: 1, overflow: TextOverflow.ellipsis),
                onPressed: () => showDealSheet(context, ep.deal!, s.storeName),
              ),
            ),
          if (alts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('זול יותר ${perUnitLabel(p.unit)}', style: tt.titleSmall),
            const SizedBox(height: 4),
            for (final a in alts) _altRow(a),
          ],
          if (s.myStores.length > 1)
            FutureBuilder<Map<String, double?>>(
              future: _others,
              builder: (_, snap) {
                if (!snap.hasData) {
                  return const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator());
                }
                // Only stores that actually sell it; a list of "no data" rows is noise.
                final rows = [
                  (s.storeName, p.price as double?),
                  for (final m in s.myStores.where((m) => m.id != s.storeId))
                    if (snap.data![m.id] != null) (m.name, snap.data![m.id]),
                ];
                if (rows.length < 2) return const SizedBox.shrink();
                final cheapest =
                    rows.map((r) => r.$2).whereType<double>().fold<double?>(null, (a, b) => a == null || b < a ? b : a);
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SizedBox(height: 12),
                  Text('בסניפים שלך (מחיר רגיל)', style: tt.titleSmall),
                  for (final r in rows)
                    _line(r.$1, nis(r.$2!), color: r.$2 == cheapest ? Colors.green.shade700 : null),
                ]);
              },
            ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: widget.controls != null ? const SizedBox.shrink() : Builder(builder: (context) {
                // already on the list: say so, and the tap adds one more instead of looking like a duplicate
                final onList =
                    ShoppingList.instance.items.where((i) => !i.done && i.code == p.code).firstOrNull;
                return FilledButton.icon(
                  icon: Icon(onList == null ? Icons.add_shopping_cart : Icons.add_rounded),
                  label: Text(onList == null ? 'לרשימת הקניות' : 'ברשימה ${amountText(onList.qty, onList.kg, weighted: p.weighted)} · עוד אחד'),
                  onPressed: () async {
                    Haptics.commit();
                    final messenger = ScaffoldMessenger.of(context);
                    // before the sheet closes, while the button is still where it was tapped
                    FlyToList.add(context,
                        already: onList != null,
                        from: FlyToList.rectOf(context),
                        child: ProductImage(
                            code: p.code,
                            size: sheetPhoto(context), // as in the sheet: decoded already
                            large: true,
                            fallback:
                                CategoryTile(
                                    icon: CategoryStyles.iconOfCat(c),
                                    color: CategoryStyles.colorOfCat(c),
                                    size: sheetPhoto(context))));
                    final added = ShoppingList.instance.addItem(p.name, code: p.code);
                    Navigator.of(context).pop();
                    final grown = await added;
                    if (!messenger.mounted || sayAlreadyOnList(messenger, grown, weighted: p.weighted)) return;
                    messenger.showSnackBar(SnackBar(content: Text('${p.title} נוסף לרשימה')));
                  },
                );
              }),
            ),
            const SizedBox(width: 8),
            ListenableBuilder(
              listenable: ShoppingList.instance,
              builder: (_, __) {
                final on = ShoppingList.instance.isStaple(p.name, p.code);
                return IconButton.filledTonal(
                  icon: Icon(on ? Icons.push_pin_rounded : Icons.push_pin_outlined),
                  tooltip: on ? 'הסר ממוצרים קבועים' : 'מוצר קבוע (הוספה בלחיצה אחת)',
                  onPressed: () {
                    Haptics.select();
                    ShoppingList.instance.toggleStaple(p.name, p.code);
                  },
                );
              },
            ),
            const SizedBox(width: 8),
            ListenableBuilder(
              listenable: Watchlist.instance,
              builder: (_, __) {
                final on = Watchlist.instance.has('product', p.code);
                return IconButton.filledTonal(
                  icon: Icon(on ? Icons.star_rounded : Icons.star_outline_rounded),
                  tooltip: on ? 'הפסק מעקב' : 'עקוב: התראה על מבצע או ירידת מחיר',
                  onPressed: () {
                    Haptics.select();
                    Watchlist.instance.toggle(WatchItem('product', p.code, p.name));
                  },
                );
              },
            ),
          ]),
          if (widget.footer != null) widget.footer!,
        ]),
      ),
    );
  }

  static String _qty(double v) => v == v.roundToDouble() ? '${v.round()}' : money(v);

  Widget _line(String label, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, children: [
            Text(label),
            Text(value, style: TextStyle(fontWeight: FontWeight.w600, color: color)),
          ]),
        ),
      );
}
