import 'package:flutter/material.dart';

import '../alternatives.dart';
import '../budget.dart';
import '../budget_chart.dart';
import '../catalog.dart';
import '../history.dart';
import '../logic.dart';
import '../models.dart';
import '../recipes.dart';
import '../shopping.dart';
import '../ui.dart';
import 'receipt_screen.dart';

// ------------------------------------------------------------------ budget

/// Asks what was paid at the till. [estimate] is what the app counted, [unpriced] the items it couldn't.
/// Returns null when dismissed or "not finished yet"; `paid` is null for "skip" (finishing) or "back to the estimate" (editing).
/// While finishing, tapping outside doesn't close it, so a typed amount isn't lost.
Future<({double? paid})?> askPaid(BuildContext context,
        {required double estimate, int unpriced = 0, double? initial, bool finishing = false, String? title}) =>
    showDialog<({double? paid})>(
      context: context,
      barrierDismissible: !finishing,
      builder: (_) => _PaidDialog(
          estimate: estimate, unpriced: unpriced, initial: initial, finishing: finishing, title: title),
    );

class _PaidDialog extends StatefulWidget {
  final double estimate;
  final int unpriced;
  final double? initial;
  final bool finishing;
  final String? title;
  const _PaidDialog(
      {required this.estimate, required this.unpriced, this.initial, required this.finishing, this.title});

  @override
  State<_PaidDialog> createState() => _PaidDialogState();
}

class _PaidDialogState extends State<_PaidDialog> {
  late final _ctl = TextEditingController(text: widget.initial == null ? '' : money(widget.initial!));

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, (paid: parsePaid(_ctl.text)));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final unpriced = widget.unpriced;
    final tight = TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8));
    return AlertDialog(
      scrollable: true, // large text with the keyboard open
      // room for the three actions in one row on a usual phone; on a narrow one they stack
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      actionsOverflowButtonSpacing: 4,
      title: Text(widget.title ?? (widget.finishing ? 'סיימתם קנייה' : 'כמה שילמתם?')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.estimate > 0 ? 'לפי המחירים באפליקציה: ${nis(widget.estimate)}' : 'לפריטים אין מחיר באפליקציה',
            style: tt.bodyLarge),
        if (unpriced > 0)
          Text(unpriced == 1 ? 'פריט אחד בלי מחיר לא נספר' : '$unpriced פריטים בלי מחיר לא נספרו',
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 14),
        TextField(
          controller: _ctl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'כמה שילמתם בקופה?', prefixText: '₪ ', hintText: 'לא חובה'),
          onSubmitted: (_) => _save(),
        ),
      ]),
      actions: [
        if (widget.finishing) ...[
          // pressed "סיימתי" by mistake: nothing is saved and the cart stays
          TextButton(style: tight, onPressed: () => Navigator.pop(context), child: const Text('עוד לא סיימנו')),
          TextButton(
              style: tight, onPressed: () => Navigator.pop(context, (paid: null)), child: const Text('בלי סכום')),
        ] else if (widget.initial != null)
          TextButton(onPressed: () => Navigator.pop(context, (paid: null)), child: const Text('לפי ההערכה'))
        else
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('ביטול')),
        FilledButton(onPressed: _save, child: const Text('שמור')),
      ],
    );
  }
}

/// [history] (the store's 30-day prices) adds "our basket" price change, when the app has it; [catalog] the
/// departments' icons for products without a photo, and [onProduct] opens a product bought a lot.
void showBudgetSheet(BuildContext context,
    {Future<PriceHistory>? history, Catalog? catalog, ValueChanged<Product>? onProduct}) {
  Haptics.select();
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _BudgetSheet(history: history, catalog: catalog, onProduct: onProduct),
  );
}

class _BudgetSheet extends StatefulWidget {
  final Future<PriceHistory>? history;
  final Catalog? catalog;
  final ValueChanged<Product>? onProduct;
  const _BudgetSheet({this.history, this.catalog, this.onProduct});

  @override
  State<_BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<_BudgetSheet> with SingleTickerProviderStateMixin {
  /// The bars grow from nothing, once, when the sheet opens.
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
  late final _grow = CurvedAnimation(parent: _open, curve: Curves.easeOutCubic);
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  Budget get b => Budget.instance;
  DateTime? _from; // the months chart's first month, so it doesn't slide under the finger

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _open.value = 1;
    } else if (_open.value == 0 && !_open.isAnimating) {
      _open.forward();
    }
  }

  @override
  void dispose() {
    _grow.dispose();
    _open.dispose();
    super.dispose();
  }

  Future<void> _editBudget() async {
    final ctl = TextEditingController(text: b.monthly == null ? '' : money(b.monthly!));
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('תקציב חודשי לקניות'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(prefixText: '₪ ', hintText: 'למשל 3000'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('בלי תקציב')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('שמור')),
        ],
      ),
    );
    if (v == null) return;
    await b.setMonthly(double.tryParse(v.replaceAll(',', '').trim()));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: b,
      builder: (context, _) {
        final trips = b.inMonth(_month);
        final spent = b.spent(_month), saved = b.savedIn(_month);
        final budget = b.monthly;
        final now = DateTime.now();
        final isThisMonth = _month.year == now.year && _month.month == now.month;
        final f = isThisMonth && trips.isNotEmpty ? b.forecast(now) : null;
        final top = topBought(trips);
        // as many columns as stay wide enough to tap (large text shows rows, so all six)
        final columns = MediaQuery.textScalerOf(context).scale(10) > 13
            ? 6
            : ((MediaQuery.sizeOf(context).width - 40) / 48).floor().clamp(2, 6);
        _from = windowStart(b.trips, held: _from, selected: _month, now: now, count: columns);
        final months = monthSeries(b.trips, from: _from!, now: now, count: columns);
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.95,
          builder: (_, ctl) => ListView(
            controller: ctl,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            children: [
              Row(children: [
                IconButton(
                  tooltip: 'החודש הקודם',
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
                ),
                Expanded(
                  child: Text('${monthNames[_month.month - 1]} ${_month.year}',
                      textAlign: TextAlign.center, style: display(context, 22, weight: FontWeight.w700)),
                ),
                IconButton(
                  tooltip: 'החודש הבא',
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: isThisMonth ? null : () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
                ),
              ]),
              const SizedBox(height: 12),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text('${nis(spent)}', style: display(context, 40)),
              ),
              Text(
                budget == null
                    ? (trips.isEmpty ? 'עוד אין קניות בחודש הזה' : trips.length == 1 ? 'בקנייה אחת' : 'ב־${trips.length} קניות')
                    : spent <= budget
                        ? 'נשארו ${nis(budget - spent)} מתוך ${nis(budget)}'
                        : 'חרגת ב־${nis(spent - budget)} מתקציב של ${nis(budget)}',
                style: tt.bodyLarge?.copyWith(color: budget != null && spent > budget ? cs.error : cs.onSurfaceVariant),
              ),
              if (budget != null) ...[
                const SizedBox(height: 10),
                BudgetBar(
                  spent: spent,
                  budget: budget,
                  forecast: f,
                  today: isThisMonth ? now.day / DateTime(now.year, now.month + 1, 0).day : null,
                  grow: _grow,
                ),
              ],
              if (f != null && f > spent + 1)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    // already over: the line above said so, so only where it is heading
                    budget != null && f > budget && spent <= budget
                        ? 'בקצב הזה החודש ייגמר בערך ב־${nis(f.roundToDouble())}, ${nis((f - budget).roundToDouble())} מעל התקציב'
                        : 'בקצב הזה החודש ייגמר בערך ב־${nis(f.roundToDouble())}',
                    style: tt.bodyMedium?.copyWith(
                        color: budget != null && f > budget ? cs.error : cs.onSurfaceVariant),
                  ),
                ),
              if (saved > 0.5) ...[
                const SizedBox(height: 10),
                Text('חסכת ${nis(saved)} במבצעים', style: TextStyle(color: saveGreen(context), fontWeight: FontWeight.w700)),
              ],
              if (b.savedTotal > saved + 0.5)
                Text('ומאז שהתחלת: ${nis(b.savedTotal)}', style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text(budget == null ? 'קבעו תקציב חודשי' : 'שנו תקציב'),
                  onPressed: _editBudget,
                  style: TextButton.styleFrom(padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 12, 8)),
                ),
              ),
              if (hasTwoMonths(b.trips) && months.length > 1) ...[
                const SizedBox(height: 8),
                MonthBars(
                  months: months,
                  selected: _month,
                  now: now,
                  budget: budget,
                  grow: _grow,
                  onPick: (m) => setState(() => _month = m),
                ),
              ],
              if (top.isNotEmpty) ...[
                const SizedBox(height: 16),
                TopBought(items: top, catalog: widget.catalog, onProduct: widget.onProduct),
              ],
              if (widget.history != null) _BasketChange(history: widget.history!),
              const Divider(height: 24),
              if (trips.isEmpty)
                Text(
                  'כאן יופיעו הקניות. בסוף קנייה לחצו "סיימתי" ליד "בעגלה" ברשימה, והסכום יישמר',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              if (trips.isNotEmpty)
                Text('לחצו על קנייה כדי לראות מה נקנה ולעדכן כמה שילמתם',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              for (final t in trips)
                Dismissible(
                  key: ValueKey(t.at.millisecondsSinceEpoch),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: AlignmentDirectional.centerEnd,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    color: cs.errorContainer,
                    child: Icon(Icons.delete_outline_rounded, color: cs.onErrorContainer),
                  ),
                  onDismissed: (_) => b.removeTrip(t),
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${t.at.day}.${t.at.month} · ${t.items == 1 ? 'פריט אחד' : '${t.items} פריטים'}'),
                    subtitle: _tripNote(t),
                    trailing: Text(nis(t.spend), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    onTap: () async {
                      // trips that kept their lines open a detail sheet first; older ones go straight to "how much"
                      if (t.lines.isNotEmpty) {
                        final edit = await showTripSheet(context, t, catalog: widget.catalog);
                        if (edit != true || !context.mounted) return;
                      }
                      final r = await askPaid(context,
                          estimate: t.total, initial: t.paid, title: 'הקנייה מ־${t.at.day}.${t.at.month}');
                      if (r != null) await b.setPaid(t, r.paid);
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// What a past trip bought, with "add it all to the list". Returns true when "how much was paid" was tapped.
Future<bool?> showTripSheet(BuildContext context, Trip t, {Catalog? catalog}) {
  Haptics.select();
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _TripSheet(trip: t, catalog: catalog),
  );
}

/// Adds [t]'s lines to the shopping list (skipping what is already on it) and returns the ids of the rows added.
Future<List<String>> addTripToList(Trip t) async {
  Haptics.commit();
  return ShoppingList.instance.addTripLines(t.lines);
}

String tripAddedText(int n) => n == 0
    ? 'הכל כבר ברשימה'
    : n == 1
        ? 'פריט אחד נוסף לרשימה'
        : '$n פריטים נוספו לרשימה';

class _TripSheet extends StatefulWidget {
  final Trip trip;
  final Catalog? catalog;
  const _TripSheet({required this.trip, this.catalog});

  @override
  State<_TripSheet> createState() => _TripSheetState();
}

class _TripSheetState extends State<_TripSheet> {
  int? _added; // how many lines the last tap added

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final t = widget.trip;
    return ListenableBuilder(
      listenable: ShoppingList.instance,
      builder: (context, _) {
        final open = ShoppingList.instance.items;
        final missing = tripLinesToAdd(open, t.lines).toSet();
        // ticked in the cart only (not open on the list)
        final inCart = tripLinesToAdd(open.where((i) => !i.done).toList(), t.lines).toSet().difference(missing);
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.95,
          builder: (_, ctl) => Column(children: [
            Expanded(
              child: ListView(
                controller: ctl,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                children: [
                  Text('הקנייה מ־${t.at.day}.${t.at.month}', style: display(context, 22, weight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      t.items == 1 ? 'פריט אחד' : '${t.items} פריטים',
                      t.paid != null ? 'שולם ${nis(t.paid!)}' : 'בערך ${nis(t.total)}',
                      if (t.saved > 0.5) 'חסכת ${nis(t.saved)}',
                    ].join(' · '),
                    style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      icon: const Icon(Icons.receipt_long_rounded, size: 20),
                      label: const Text('הקבלה שלנו'),
                      onPressed: () => showOldReceipt(context, t),
                      style: TextButton.styleFrom(padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 12, 8)),
                    ),
                  ),
                  for (final l in t.lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(children: [
                        if (roomyRow(context)) ...[productPicture(widget.catalog, l.code, 40), const SizedBox(width: 12)],
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text.rich(
                              TextSpan(children: [
                                TextSpan(text: l.title),
                                if (l.kg != null || l.qty > 1)
                                  TextSpan(
                                      text: '  ${l.kg != null ? kgText(l.kg!) : '\u2066×${l.qty}\u2069'}',
                                      style: TextStyle(color: cs.onSurfaceVariant)),
                              ]),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: tt.bodyLarge,
                            ),
                            if (!missing.contains(l))
                              Text(inCart.contains(l) ? 'בעגלה' : 'ברשימה',
                                  style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                          ]),
                        ),
                        if (l.cost != null)
                          Container(
                            constraints: const BoxConstraints(minWidth: 64),
                            padding: const EdgeInsetsDirectional.only(start: 8),
                            child: Text(nis(l.cost!),
                                textAlign: TextAlign.end,
                                softWrap: false,
                                style: tt.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                          ),
                      ]),
                    ),
                  if (t.items > t.lines.length)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('ועוד ${t.items - t.lines.length} פריטים שלא נשמרו',
                          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                    ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  FilledButton.icon(
                    icon: Icon(missing.isEmpty ? Icons.check_rounded : Icons.playlist_add_rounded, size: 20),
                    label: Text(missing.isEmpty
                        ? (_added != null ? tripAddedText(_added!) : 'הכל כבר ברשימה')
                        : 'להוסיף את כל הקנייה לרשימה'),
                    onPressed: missing.isEmpty
                        ? null
                        : () async {
                            final ids = await addTripToList(t);
                            if (mounted) setState(() => _added = ids.length);
                          },
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(t.paid == null ? 'כמה שילמתם בקופה?' : 'לעדכן כמה שילמתם'),
                  ),
                ]),
              ),
            ),
          ]),
        );
      },
    );
  }
}

Widget? _tripNote(Trip t) {
  final parts = [
    if (t.paid != null) 'שולם בקופה · הערכה ${nis(t.total)}',
    if (t.saved > 0.5) 'חסכת ${nis(t.saved)}',
  ];
  return parts.isEmpty ? null : Text(parts.join(' · '));
}

// ------------------------------------------------------------------ recipes

/// Departments where a kilo is a normal amount to buy, so a price per kg is a fair guess for an ingredient.
const _byTheKilo = {'vegetables', 'fruit', 'chicken', 'beef', 'fish'};

/// The product a free-text ingredient is priced by: the best match. Spices, nuts and the like sold by weight would
/// price it as a whole kilo ("קינמון" ₪59), so a pack of the same kind is taken instead, or no price at all.
Product? _ingredientMatch(String name, Catalog c) {
  final hits = c.search(name, limit: 40);
  final best = hits.firstOrNull;
  if (best == null || !best.weighted || best.cats.any(_byTheKilo.contains)) return best;
  final kind = kindWord(best.name);
  return kind == null ? null : hits.where((p) => !p.weighted && kindWord(p.name) == kind).firstOrNull;
}

/// Estimated price of an ingredient: its product, or the best catalog match for its name.
({double price, bool onDeal})? priceIngredient(
    Ingredient i, Catalog? c, Map<String, Deal> dealsById, Set<String> skip) {
  if (c == null) return null;
  final p = i.code != null ? c.byCode[i.code] : _ingredientMatch(i.name, c);
  if (p == null) return null;
  final ep = effectivePrice(p, dealsById, skipTags: skip);
  return (price: ep.price * i.qty, onDeal: ep.item != null);
}

void showRecipesSheet(BuildContext context,
    {required Catalog? catalog, required Map<String, Deal> dealsById, required Set<String> skip}) {
  Haptics.select();
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _RecipesSheet(catalog: catalog, dealsById: dealsById, skip: skip),
  );
}

class _RecipesSheet extends StatelessWidget {
  final Catalog? catalog;
  final Map<String, Deal> dealsById;
  final Set<String> skip;
  const _RecipesSheet({required this.catalog, required this.dealsById, required this.skip});

  /// Estimated total, how many ingredients are on deal right now, and how many the total couldn't count.
  ({double total, int onDeal, int unpriced}) _price(Recipe r) {
    var t = 0.0, n = 0, u = 0;
    for (final i in r.items) {
      final p = priceIngredient(i, catalog, dealsById, skip);
      if (p == null) u++;
      t += p?.price ?? 0;
      if (p?.onDeal ?? false) n++;
    }
    return (total: t, onDeal: n, unpriced: u);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final sl = ShoppingList.instance;
    return ListenableBuilder(
      listenable: Recipes.instance,
      builder: (context, _) {
        // recipe of the week: the ones with the most ingredients on deal come first
        final all = Recipes.instance.items;
        final pos = {for (var k = 0; k < all.length; k++) all[k].id: k};
        // ties keep the saved order (List.sort isn't stable)
        final rs = [for (final r in all) (r: r, p: _price(r))]
          ..sort((a, b) => b.p.onDeal != a.p.onDeal ? b.p.onDeal.compareTo(a.p.onDeal) : pos[a.r.id]!.compareTo(pos[b.r.id]!));
        final best = rs.isNotEmpty && rs.first.p.onDeal >= 2 ? rs.first.r : null;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.95,
          builder: (_, ctl) => ListView(
            controller: ctl,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            children: [
              Text('מתכונים', style: display(context, 22, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('שומרים מתכון פעם אחת, ומוסיפים את כל המצרכים לרשימה בלחיצה.',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('מתכון חדש'),
                    onPressed: () => _edit(context, null),
                  ),
                ),
                if (sl.openCount > 0) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.bookmark_add_outlined),
                      label: const Text('שמור את הרשימה'),
                      onPressed: () => _edit(
                          context,
                          Recipe('r${DateTime.now().millisecondsSinceEpoch}', '', [
                            for (final i in sl.items.where((i) => !i.done)) Ingredient(i.name, code: i.code, qty: i.qty),
                          ])),
                    ),
                  ),
                ],
              ]),
              const SizedBox(height: 8),
              for (final (:r, :p) in rs)
                Card(
                  elevation: 0,
                  color: r == best ? cs.secondaryContainer : cs.surfaceContainerHigh,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text([
                      if (r == best) 'שווה השבוע',
                      '${r.items.length} מצרכים',
                      if (p.onDeal > 0) '${p.onDeal} במבצע',
                      if (catalog != null && p.total > 0) 'בערך\u00A0${nis(p.total)}',
                      if (catalog != null && p.unpriced > 0) '${p.unpriced}\u00A0בלי\u00A0מחיר',
                    ].join(' · ')),
                    onTap: () => _edit(context, r),
                    trailing: FilledButton(
                      onPressed: () {
                        Haptics.commit();
                        sl.addItems([for (final i in r.items) (name: i.name, code: i.code, qty: i.qty)]);
                        Navigator.of(context).pop();
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text('המצרכים של "${r.name}" נוספו לרשימה')));
                      },
                      child: const Text('לרשימה'),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  void _edit(BuildContext context, Recipe? r) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: _RecipeEditor(recipe: r),
      ),
    );
  }
}

class _RecipeEditor extends StatefulWidget {
  final Recipe? recipe;
  const _RecipeEditor({this.recipe});

  @override
  State<_RecipeEditor> createState() => _RecipeEditorState();
}

class _RecipeEditorState extends State<_RecipeEditor> {
  late final _name = TextEditingController(text: widget.recipe?.name ?? '');
  late final _items = TextEditingController(
      text: widget.recipe?.items.map((i) => i.qty > 1 ? '${i.qty} ${i.name}' : i.name).join('\n') ?? '');

  @override
  void dispose() {
    _name.dispose();
    _items.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final old = widget.recipe;
    final parsed = parseIngredients(_items.text);
    // keep the barcode of lines that didn't change
    final codes = {for (final i in old?.items ?? const <Ingredient>[]) i.name: i.code};
    final items = [for (final i in parsed) Ingredient(i.name, code: codes[i.name], qty: i.qty)];
    if (items.isEmpty) return;
    Haptics.commit();
    await Recipes.instance.upsert(Recipe(old?.id ?? 'r${DateTime.now().millisecondsSinceEpoch}', name, items));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isSaved = widget.recipe != null && Recipes.instance.items.any((r) => r.id == widget.recipe!.id);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _name,
            autofocus: widget.recipe == null || widget.recipe!.name.isEmpty,
            decoration: const InputDecoration(labelText: 'שם המתכון', hintText: 'למשל שקשוקה', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _items,
            minLines: 5,
            maxLines: 12,
            decoration: const InputDecoration(
              labelText: 'מצרכים, אחד בכל שורה',
              hintText: '6 ביצים\nעגבניות\nפלפל אדום\nרסק עגבניות',
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            if (isSaved)
              TextButton(
                onPressed: () {
                  Recipes.instance.remove(widget.recipe!.id);
                  Navigator.of(context).pop();
                },
                child: const Text('מחק מתכון'),
              ),
            const Spacer(),
            FilledButton(onPressed: _save, child: const Text('שמור')),
          ]),
        ]),
      ),
    );
  }
}

/// "Our basket": the regular prices of what this family buys, now vs. a month ago.
class _BasketChange extends StatelessWidget {
  final Future<PriceHistory> history;
  const _BasketChange({required this.history});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return FutureBuilder<PriceHistory>(
      future: history,
      builder: (context, snap) {
        final h = snap.data;
        if (h == null) return const SizedBox.shrink();
        final products = [
          for (final s in ShoppingList.instance.bought.values)
            if (s.code != null && s.count >= 2) (code: s.code!, name: s.title, weight: s.count),
          for (final s in ShoppingList.instance.staples)
            if (s.code != null && (ShoppingList.instance.bought[s.code]?.count ?? 0) < 2)
              (code: s.code!, name: s.title, weight: 1),
        ];
        final r = basketInflation(h, products);
        if (r == null) return const SizedBox.shrink();
        final up = r.pct >= 0.5, down = r.pct <= -0.5;
        return Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cs.brightness == Brightness.dark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('הסל שלנו, לעומת לפני חודש', style: tt.titleSmall),
            const SizedBox(height: 4),
            Text(
              up
                  ? 'יקר יותר ב־${pctText(r.pct)}'
                  : down
                      ? 'זול יותר ב־${pctText(-r.pct)}'
                      : 'כמעט בלי שינוי',
              style: display(context, 22, weight: FontWeight.w700, color: up ? cs.error : down ? saveGreen(context) : null),
            ),
            Text('לפי המחיר הרגיל של מה שאתם קונים בדרך כלל, בלי מבצעים',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            if (r.up.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final m in r.up)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(children: [
                    Expanded(child: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.bodyMedium)),
                    Text('+${pctText(m.pct)}',
                        textDirection: TextDirection.ltr,
                        style: tt.bodyMedium?.copyWith(color: cs.error, fontWeight: FontWeight.w600)),
                  ]),
                ),
            ],
          ]),
        );
      },
    );
  }
}
