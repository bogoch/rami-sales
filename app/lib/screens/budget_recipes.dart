import 'dart:math';

import 'package:flutter/material.dart';

import '../budget.dart';
import '../catalog.dart';
import '../logic.dart';
import '../models.dart';
import '../recipes.dart';
import '../shopping.dart';
import '../ui.dart';

const _months = ['ינואר', 'פברואר', 'מרץ', 'אפריל', 'מאי', 'יוני', 'יולי', 'אוגוסט', 'ספטמבר', 'אוקטובר', 'נובמבר', 'דצמבר'];

// ------------------------------------------------------------------ budget

void showBudgetSheet(BuildContext context) {
  Haptics.select();
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _BudgetSheet(),
  );
}

class _BudgetSheet extends StatefulWidget {
  const _BudgetSheet();

  @override
  State<_BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<_BudgetSheet> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  Budget get b => Budget.instance;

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
                  child: Text('${_months[_month.month - 1]} ${_month.year}',
                      textAlign: TextAlign.center, style: display(context, 22, weight: FontWeight.w700)),
                ),
                IconButton(
                  tooltip: 'החודש הבא',
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: isThisMonth ? null : () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
                ),
              ]),
              const SizedBox(height: 12),
              Text('${nis(spent)}', style: display(context, 40)),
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
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: min(1, spent / budget),
                    minHeight: 10,
                    color: spent > budget ? cs.error : cs.primary,
                    backgroundColor: cs.surfaceContainerHigh,
                  ),
                ),
              ],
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
                  label: Text(budget == null ? 'קבע תקציב חודשי' : 'שנה תקציב'),
                  onPressed: _editBudget,
                ),
              ),
              const Divider(height: 24),
              if (trips.isEmpty)
                Text(
                  'כאן יופיעו הקניות שלך. בסוף קנייה לחץ על "סיימתי" ברשימה, והסכום של מה שבעגלה יישמר.',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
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
                    subtitle: t.saved > 0.5 ? Text('חסכת ${nis(t.saved)}') : null,
                    trailing: Text('${nis(t.total)}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------------ recipes

/// Estimated price of an ingredient: its product, or the best catalog match for its name.
({double price, bool onDeal})? priceIngredient(
    Ingredient i, Catalog? c, Map<String, Deal> dealsById, Set<String> skip) {
  if (c == null) return null;
  final p = i.code != null ? c.byCode[i.code] : c.search(i.name, limit: 1).firstOrNull;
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

  double? _total(Recipe r) {
    if (catalog == null) return null;
    var t = 0.0;
    for (final i in r.items) {
      t += priceIngredient(i, catalog, dealsById, skip)?.price ?? 0;
    }
    return t;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final sl = ShoppingList.instance;
    return ListenableBuilder(
      listenable: Recipes.instance,
      builder: (context, _) {
        final rs = Recipes.instance.items;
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
              for (final r in rs)
                Card(
                  elevation: 0,
                  color: cs.surfaceContainerHigh,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text([
                      '${r.items.length} מצרכים',
                      if (_total(r) case final t? when t > 0) 'בערך ${nis(t)}',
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
