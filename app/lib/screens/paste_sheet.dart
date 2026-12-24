import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../catalog.dart';
import '../category_style.dart';
import '../data.dart';
import '../household_invite.dart';
import '../list_match.dart';
import '../list_paste.dart';
import '../logic.dart';
import '../models.dart';
import '../product_image.dart';
import '../search_rank.dart' show plainText;
import '../settings.dart';
import '../shopping.dart';
import '../ui.dart';
import 'deal_card.dart';

/// What was found in a message ("חלב, ביצים, 2 לחם ועגבניות"), to check and put on the list in one tap.
/// With no [text] it starts with a box to write or paste in. Returns what was added, for undo.
/// An invite to the shared list pasted in the box closes the sheet and goes to [onInvite].
Future<List<LineAdded>?> showPasteSheet(
  BuildContext context, {
  required String text,
  required Settings settings,
  required Api api,
  required ValueListenable<Map<String, Deal>> deals,
  Set<String> skip = const {},
  void Function(String text)? onInvite,
}) =>
    showModalBottomSheet<List<LineAdded>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => PasteSheet(text: text, catalog: api.catalogs(settings.storeId).first, deals: deals, skip: skip, onInvite: onInvite),
    );

/// One line of the message and what is chosen for it.
class _Row {
  final PastedLine line;
  String name; // free text; can be rewritten in the product search
  LineMatch? match; // null until it was looked up
  Product? product;
  bool byHand = false; // the product (or none) was chosen here: a late lookup leaves it alone
  bool? ticked; // null = decided by the app
  int qty;
  double? kg; // products sold by weight
  bool counted = false; // the amount was changed here
  _Row(this.line)
      : name = line.name,
        qty = line.qty;

  void pick(Product? p) {
    product = p;
    final weighed = p?.weighted ?? false;
    if (weighed != (kg != null)) counted = false; // kilos and units don't translate
    if (counted) return;
    kg = weighed ? line.kg ?? 1 : null;
    qty = weighed ? 1 : line.qty;
  }

  /// The remark that goes on the list: what the message said that the amount doesn't show.
  String get note => joinNotes(
      product?.weighted ?? false
          ? (line.qty > 1 ? '${line.qty} יחידות' : '')
          : (line.kg == null ? '' : kgText(line.kg!)),
      line.note);

  double get amount => kg ?? qty.toDouble();
}

class PasteSheet extends StatefulWidget {
  final String text;
  final Future<Catalog> catalog;
  final ValueListenable<Map<String, Deal>> deals;
  final Set<String> skip;
  final void Function(String text)? onInvite;
  const PasteSheet(
      {super.key, required this.text, required this.catalog, required this.deals, this.skip = const {}, this.onInvite});

  @override
  State<PasteSheet> createState() => _PasteSheetState();
}

class _PasteSheetState extends State<PasteSheet> {
  late final _ctl = TextEditingController(text: widget.text);
  List<_Row> _rows = [];
  bool _cut = false;
  bool _editing = false;
  bool _adding = false;
  String? _readText; // what [_rows] came from
  Catalog? _catalog;
  bool _failed = false; // no prices to be had now
  int _run = 0; // moves with every new text: an older lookup stops

  ShoppingList get sl => ShoppingList.instance;
  Map<String, Deal> get _deals => widget.deals.value;

  @override
  void initState() {
    super.initState();
    _read();
    if (!_rows.any((r) => r.line.likely)) _editing = true;
    sl.addListener(_changed);
    widget.deals.addListener(_changed);
    widget.catalog.then((c) {
      if (!mounted) return;
      setState(() => _catalog = c);
      _match();
    }).catchError((_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    sl.removeListener(_changed);
    widget.deals.removeListener(_changed);
    _ctl.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Reads the text again; lines that are still there keep what was chosen for them.
  void _read() {
    if (_ctl.text == _readText) return;
    _readText = _ctl.text;
    final was = {for (final r in _rows) '${r.line}': r};
    final p = parsePastedList(_ctl.text);
    _rows = [for (final l in p.lines) was['$l'] ?? _Row(l)];
    _cut = p.cut;
    _run++;
  }

  /// Looks the lines up one by one, letting the screen draw in between.
  Future<void> _match() async {
    final c = _catalog;
    if (c == null) return;
    final run = _run;
    final m = ListMatcher(c, _deals, skipTags: widget.skip, ours: ListMatcher.oursFrom(sl));
    for (final r in [..._rows]) {
      if (r.match != null) continue;
      await Future<void>.delayed(Duration.zero);
      if (!mounted || run != _run) return;
      if (!_rows.contains(r)) continue; // split or read again meanwhile
      final found = m.match(r.name);
      final parts = found.product == null && !r.byHand && r.ticked == null ? m.splitRun(r.name) : null;
      setState(() {
        if (parts != null) {
          final at = _rows.indexOf(r);
          _rows.replaceRange(at, at + 1, [
            for (final (k, name) in parts.indexed)
              _Row(k == 0 ? PastedLine(name, qty: r.line.qty, kg: r.line.kg, note: r.line.note) : PastedLine(name))
                ..match = m.match(name),
          ]);
          for (final x in _rows.skip(at).take(parts.length)) {
            x.pick(x.match!.product);
          }
          return;
        }
        r.match = found;
        // talk stays talk, even when a word in it is also a product
        if (!r.byHand && r.line.likely) r.pick(found.product);
      });
    }
  }

  /// The open row of the shopping list that already covers this line.
  ListItem? _onList(_Row r) {
    final code = r.product?.code;
    final open = sl.items.where((i) => !i.done);
    return open.where((i) => code != null ? i.code == code : i.code == null && i.name == r.name).firstOrNull ??
        (r.byHand
            ? null
            : open
                .where((i) => i.code == null
                    ? i.name == r.name || i.name == r.line.name
                    // "חלב" when the list has a certain milk; a product chosen here is compared exactly
                    : code == null && (r.match?.kinds.contains(i.code) ?? false))
                .firstOrNull);
  }

  bool _ticked(_Row r) => r.ticked ?? (r.line.likely && _onList(r) == null);

  void _toggle(_Row r) {
    Haptics.select();
    setState(() => r.ticked = !_ticked(r));
  }

  Future<void> _choose(_Row r) async {
    Haptics.select();
    final c = _catalog;
    if (c == null) return;
    final picked = await showModalBottomSheet<_Choice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ProductPicker(name: r.name, current: r.product, catalog: c, deals: _deals, skip: widget.skip),
    );
    if (picked == null || !mounted) return;
    Haptics.commit();
    setState(() {
      if (picked.product == null) r.name = picked.name;
      r.byHand = true;
      r.pick(picked.product);
      r.ticked = true;
    });
  }

  void _add() {
    final rows = _rows.where(_ticked).toList();
    if (rows.isEmpty || _adding) return;
    _adding = true;
    Haptics.commit();
    final added = sl.addLines([
      for (final r in rows)
        (
          name: r.product?.name ?? r.name,
          code: r.product?.code,
          qty: r.qty,
          kg: r.kg == 1 ? null : r.kg, // one kilo is what the list takes a weighed product for
          note: r.note,
        ),
    ]);
    Navigator.of(context).pop(added);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: _editing ? _editor() : _preview(),
      );

  // ---------------------------------------------------------------- the text itself
  Widget _editor() {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final found = parsePastedList(_ctl.text).lines.where((l) => l.likely).length;
    final invite = widget.onInvite != null && isHouseholdInvite(_ctl.text);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(header: true, child: Text('הדבקת רשימה', style: display(context, 22))),
          const SizedBox(height: 6),
          Text('כמו שכותבים בוואטסאפ: פסיקים, שורות, כמויות',
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 14),
          TextField(
            controller: _ctl,
            autofocus: _ctl.text.isEmpty,
            minLines: 5,
            maxLines: 9,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'חלב, ביצים\n2 לחם\nחצי קילו גבינה צהובה',
              filled: true,
              fillColor: cs.brightness == Brightness.dark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: invite
                ? () {
                    Haptics.select();
                    Navigator.of(context).pop();
                    widget.onInvite!(_ctl.text);
                  }
                : parsePastedList(_ctl.text).lines.isEmpty
                ? null
                : () {
                    Haptics.select();
                    FocusManager.instance.primaryFocus?.unfocus();
                    setState(() {
                      _read();
                      _editing = false;
                    });
                    _match();
                  },
            child: Text(invite
                ? 'הצטרפות לרשימה המשותפת'
                : found == 0
                ? 'המשך'
                : found == 1
                    ? 'המשך עם פריט אחד'
                    : 'המשך עם $found פריטים'),
          ),
        ]),
      ),
    );
  }

  // ---------------------------------------------------------------- what was found
  Widget _preview() {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final items = _rows.where((r) => r.line.likely).toList();
    final talk = _rows.where((r) => !r.line.likely).toList();
    final chosen = _rows.where(_ticked).toList();
    final priced = [for (final r in chosen) if (r.product != null) r];
    final basket = priceBasket([
      for (final r in priced) (p: r.product!, amount: r.amount, byWeight: r.kg != null),
    ], _deals, skipTags: widget.skip);
    final prices = {for (final (k, r) in priced.indexed) r: basket[k]};
    final total = basket.fold<double>(0, (a, b) => a + b.cost);
    final have = items.where((r) => _onList(r) != null).length;
    final looking = _catalog == null && !_failed;

    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 8, 8),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(header: true, child: Text('מה שכתוב בהודעה', style: display(context, 22))),
              const SizedBox(height: 6),
              Text(
                [
                  items.length == 1 ? 'פריט אחד' : '${items.length} פריטים',
                  if (have > 0) have == 1 ? 'אחד כבר ברשימה' : '$have כבר ברשימה',
                ].join(' · '),
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ]),
          ),
          IconButton(
            tooltip: 'עריכת הטקסט',
            icon: const Icon(Icons.edit_note_rounded),
            onPressed: () {
              Haptics.select();
              setState(() => _editing = true);
            },
          ),
        ]),
      ),
      Flexible(
        child: ListView(
          shrinkWrap: true,
          physics: kScrollPhysics,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
          children: [
            if (_failed) _hint(Icons.cloud_off_rounded, 'אין כרגע מחירים. אפשר להוסיף את הפריטים כמו שנכתבו'),
            if (_cut) _hint(Icons.content_cut_rounded, 'ההודעה ארוכה מאוד, מוצג רק החלק הראשון שלה'),
            for (final r in items) _item(r, prices[r], looking: looking),
            if (talk.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 16, 8, 2),
                child: Text('כנראה לא לקנייה', style: tt.titleSmall?.copyWith(color: cs.onSurfaceVariant)),
              ),
              for (final r in talk) _ticked(r) ? _item(r, prices[r], looking: looking) : _talk(r),
            ],
          ],
        ),
      ),
      _bar(chosen.length, total, chosen.length - priced.length, looking: looking),
    ]);
  }

  Widget _hint(IconData icon, String text) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: cs.onSurfaceVariant),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
      ]),
    );
  }

  /// A greeting or a question: quiet, one tap away if it was something to buy after all.
  Widget _talk(_Row r) {
    final cs = Theme.of(context).colorScheme;
    return Pressable(
      pressedScale: 0.98,
      checked: false,
      onTap: () => _toggle(r),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(children: [
          SizedBox(width: 48, child: Icon(Icons.add_rounded, size: 20, color: cs.onSurfaceVariant)),
          Expanded(
            child: Text(r.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          ),
          const SizedBox(width: 12),
        ]),
      ),
    );
  }

  Widget _item(_Row r, BasketPrice? price, {required bool looking}) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final on = _ticked(r);
    final p = r.product;
    final have = _onList(r);
    final shown = p ?? r.match?.suggestion;
    final cat = shown?.cats.firstOrNull;
    final tile = CategoryTile(icon: CategoryStyles.iconOfCat(cat), color: CategoryStyles.colorOfCat(cat), size: 40);
    final quiet = tt.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    final deal = price?.ep.item;
    // large text: the amount moves to its own line, so the name keeps the width
    final large = MediaQuery.textScalerOf(context).scale(16) > 21;
    final suggestion = p == null && !r.byHand && on ? r.match?.suggestion : null;
    final note = r.note;
    // said only when the product isn't plainly what was written: something else was chosen by hand
    final written = p != null && !(r.match?.kinds.contains(p.code) ?? false) && !plainText(p.name).contains(plainText(r.line.name))
        ? 'כתוב "${r.line.name}"'
        : null;

    final texts = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(p?.title ?? r.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: tt.bodyLarge?.copyWith(color: on ? null : cs.onSurfaceVariant)),
      if (price != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text.rich(
            TextSpan(children: [
              if (deal != null)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: DealPill(text: '−${pctText(deal.pct)}', ltr: true),
                ),
              TextSpan(
                text: [nis(price.cost), if (deal != null && price.ep.deal!.buyQty > 1) offerText(price.ep.deal!)]
                    .join(' · '),
              ),
            ]),
            style: tt.bodySmall?.copyWith(color: deal != null ? cs.primary : cs.onSurfaceVariant),
          ),
        ),
      if (written != null)
        Text(written, maxLines: 2, overflow: TextOverflow.ellipsis, style: quiet)
      else if (p != null && !r.byHand && (r.match?.usual ?? false))
        Text('קניתם בעבר', style: quiet),
      if (note.isNotEmpty)
        Text(note,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: tt.bodySmall?.copyWith(color: cs.onSurface, fontStyle: FontStyle.italic)),
      if (have != null)
        Text(
            on
                ? 'כבר ברשימה, הכמות תתווסף'
                : have.name == (p?.name ?? r.name)
                    ? 'כבר ברשימה'
                    : 'כבר ברשימה: ${have.title}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: tt.bodySmall?.copyWith(color: saveGreen(context), fontWeight: FontWeight.w600)),
      if (looking && r.match == null) Text('מחפש מחיר…', style: quiet),
    ]);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
        child: Container(
          decoration: BoxDecoration(
            color: cs.brightness == Brightness.dark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(16),
          ),
          padding: EdgeInsets.only(top: 4, bottom: suggestion == null ? 4 : 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Semantics(
                label: 'להוסיף ${p?.title ?? r.name}',
                child: Pressable(
                  pressedScale: 0.9,
                  checked: on,
                  onTap: () => _toggle(r),
                  child: SizedBox(
                    width: 48,
                    height: suggestion == null ? 56 : 48,
                    child: Icon(on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                        color: on ? cs.primary : cs.outline),
                  ),
                ),
              ),
              Expanded(
                child: Pressable(
                  pressedScale: 0.98,
                  onTap: _catalog == null ? null : () => _choose(r),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: suggestion == null ? 56 : 48),
                    child: Row(children: [
                      AnimatedOpacity(
                        duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 160),
                        opacity: on ? 1 : 0.5,
                        child: p != null ? ProductImage(code: p.code, size: 40, fallback: tile) : tile,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: texts),
                      if (large || !on) const SizedBox(width: 12),
                    ]),
                  ),
                ),
              ),
              if (on && !large) _amount(r),
            ]),
            if (suggestion != null) _suggestion(r, suggestion),
            if (on && large) Align(alignment: AlignmentDirectional.centerEnd, child: _amount(r)),
          ]),
        ),
    );
  }

  /// "אולי חלב תנובה 3%?": one tap takes it.
  Widget _suggestion(_Row r, Product p) {
    final cs = Theme.of(context).colorScheme;
    final ep = effectivePrice(p, _deals, skipTags: widget.skip);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 98, end: 12),
      child: Pressable(
        onTap: () {
          Haptics.commit();
          setState(() {
            r.byHand = true;
            r.pick(p);
          });
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: AlignmentDirectional.topStart, // close to the name; the rest of the 48 is only to tap
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                border: Border.all(color: cs.outlineVariant),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: 'אולי ', style: TextStyle(color: cs.onSurfaceVariant)),
                  TextSpan(text: p.title),
                  TextSpan(
                      text: '\u200F · ${nis(ep.price)}',
                      style: TextStyle(color: ep.item != null ? cs.primary : cs.onSurfaceVariant)),
                ]),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurface),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Plus never moves; minus appears only when there is something to take off (the tick drops the line).
  Widget _amount(_Row r) {
    final kg = r.kg;
    final least = kg == null ? r.qty <= 1 : kg <= 0.25;
    void step(bool up) {
      Haptics.select();
      setState(() {
        r.counted = true;
        if (kg == null) {
          r.qty = (r.qty + (up ? 1 : -1)).clamp(1, 99);
        } else {
          // like on the list: quarter kilos up to one, then halves
          final by = kg < 1 || (!up && kg <= 1) ? 0.25 : 0.5;
          r.kg = (kg + (up ? by : -by)).clamp(0.25, 99).toDouble();
        }
      });
    }

    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (!least)
        IconButton(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          padding: EdgeInsets.zero,
          tooltip: 'פחות',
          icon: const Icon(Icons.remove_rounded, size: 20),
          onPressed: () => step(false),
        ),
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 18),
        child: Text(kg == null ? '${r.qty}' : kgText(kg),
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: kg == null ? 15 : 14)),
      ),
      IconButton(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        padding: EdgeInsets.zero,
        tooltip: 'עוד',
        icon: const Icon(Icons.add_rounded, size: 20),
        onPressed: () => step(true),
      ),
    ]);
  }

  Widget _bar(int count, double total, int unpriced, {required bool looking}) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: cs.outlineVariant))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (count > 0 && total > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  [
                    'הערכה: ${nis(total)}',
                    if (unpriced > 0) unpriced == 1 ? 'לאחד עוד לא נבחר מוצר' : 'ל־$unpriced עוד לא נבחר מוצר',
                  ].join(' · '),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: count == 0 ? null : _add,
              child: Text(
                count == 0
                    ? 'לא סומן כלום'
                    : count == 1
                        ? 'להוסיף פריט אחד'
                        : 'להוסיף $count פריטים',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

typedef _Choice = ({Product? product, String name});

/// Another product for a line, or none.
class _ProductPicker extends StatefulWidget {
  final String name;
  final Product? current;
  final Catalog catalog;
  final Map<String, Deal> deals;
  final Set<String> skip;
  const _ProductPicker(
      {required this.name, required this.current, required this.catalog, required this.deals, required this.skip});

  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  late final _ctl = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = _ctl.text.trim();
    final hits = widget.catalog.search(searchWords(q),
        limit: 20, dealsById: widget.deals, skipTags: widget.skip, bought: ShoppingList.instance.boughtCodes);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _ctl,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'איזה מוצר?',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: q.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'ניקוי', icon: const Icon(Icons.close_rounded), onPressed: () => setState(_ctl.clear)),
              filled: true,
              fillColor: cs.surfaceContainerHigh,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            physics: kScrollPhysics,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            children: [
              if (q.isNotEmpty)
                ListTile(
                  leading: const SizedBox(width: 44, child: Icon(Icons.edit_note_rounded)),
                  title: Text('רק "$q"'),
                  subtitle: const Text('בלי לבחור מוצר מסוים'),
                  onTap: () => Navigator.of(context).pop((product: null, name: q)),
                ),
              if (q.isNotEmpty && hits.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text('לא מצאתי מוצר כזה בסניף. אפשר לנסות מילה אחרת',
                      textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
                ),
              for (final p in hits) _product(p),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _product(Product p) {
    final cs = Theme.of(context).colorScheme;
    final ep = effectivePrice(p, widget.deals, skipTags: widget.skip);
    final c = p.cats.firstOrNull;
    final current = p.code == widget.current?.code;
    return ListTile(
      selected: current,
      leading: ProductImage(
        code: p.code,
        size: 44,
        fallback: CategoryTile(icon: CategoryStyles.iconOfCat(c), color: CategoryStyles.colorOfCat(c), size: 44),
      ),
      title: Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text([
        nis(ep.price),
        if (ep.item != null) 'במבצע (במקום ${nis(p.price)})',
        if (p.perUnit != null && unitLabel(p.unit) != null) '${nis(p.perUnit!)} ${unitLabel(p.unit)}',
      ].join(' · ')),
      trailing: current
          ? const Icon(Icons.check_rounded)
          : ep.item != null
              ? Icon(Icons.local_offer_rounded, color: cs.primary, size: 20)
              : null,
      onTap: () => Navigator.of(context).pop((product: p, name: p.name)),
    );
  }
}
