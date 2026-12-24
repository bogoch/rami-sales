import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../category_style.dart';
import '../logic.dart';
import '../models.dart';
import '../catalog.dart';
import '../product_image.dart';
import '../swap_locks.dart';
import '../total_path.dart';
import '../ui.dart';

/// What the total is made of, and the total itself on a slider: dragging it down swaps products for cheaper makes
/// of the same thing in front of the eyes. Nothing changes on the list before "להחליף".
Future<List<({PathLine line, Product to, double amount})>?> showTotalSheet(
  BuildContext context, {
  required List<PathLine> lines,
  required Catalog catalog,
  required Map<String, Deal> dealsById,
  required Set<String> skipTags,
  required Map<String, int> bought,
  required String head,
  required List<Widget> details,
  Widget? after,
}) async {
  if (totalPath(lines, catalog, dealsById, skipTags: skipTags, bought: bought).steps.isEmpty) {
    await showPlainTotal(context, head, [...details, if (after != null) after]); // nothing to swap: only what the sum is made of
    return null;
  }
  return showModalBottomSheet<List<({PathLine line, Product to, double amount})>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => TotalSheet(
      details: details,
      after: after,
      locked: swapLocks.value,
      build: (locked) =>
          totalPath(lines, catalog, dealsById, skipTags: skipTags, bought: bought, locked: locked),
    ),
  );
}

/// The sum and what it is made of, without a slider.
Future<void> showPlainTotal(BuildContext context, String head, List<Widget> details) => showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(head, style: display(sheet, 24, weight: FontWeight.w700)),
            const SizedBox(height: 8),
            ...details,
          ]),
        ),
      ),
    );

class TotalSheet extends StatefulWidget {
  final TotalPath Function(Set<String> locked) build;
  final Set<String> locked;
  final List<Widget> details;

  /// Under the products.
  final Widget? after;
  const TotalSheet({super.key, required this.build, required this.locked, required this.details, this.after});

  @override
  State<TotalSheet> createState() => _TotalSheetState();
}

class _TotalSheetState extends State<TotalSheet> with SingleTickerProviderStateMixin {
  late final Set<String> _locked = {...widget.locked};
  late TotalPath _path = widget.build(_locked);

  /// The rows shown, in the order they swap. Fixed while the sheet is open, so a locked row stays under the finger.
  late final List<int> _rows = [for (final s in widget.build(const {}).steps) s.line];
  late final Map<int, GlobalKey> _keys = {for (final r in _rows) r: GlobalKey()};

  /// Where the thumb is: under the finger while dragging, then it settles on the sum that was reached.
  late final AnimationController _thumb = AnimationController.unbounded(vsync: this, value: 0);
  int _k = 0;

  @override
  void dispose() {
    _thumb.dispose();
    super.dispose();
  }

  void _drag(double v) {
    _thumb.value = v;
    _go(_path.nearest(v));
  }

  void _go(int k) {
    if (k == _k) return;
    final row = _path.steps[(k > _k ? k : _k) - 1].line;
    setState(() => _k = k);
    Haptics.select();
    final at = _keys[row]?.currentContext;
    if (at != null) {
      Scrollable.ensureVisible(at,
          alignment: 0.5, duration: reduceMotion(context) ? Duration.zero : kTabFade, curve: Curves.easeOut);
    }
  }

  void _settle([double velocity = 0]) {
    final to = _path.at(_k);
    if (reduceMotion(context)) {
      _thumb.value = to;
    } else {
      _thumb.animateWith(SpringSimulation(kSpring, _thumb.value, to, velocity));
    }
  }

  void _toggleLock(int line) {
    final code = _path.lines[line].p.code;
    Haptics.commit();
    final sum = _path.totals[_k];
    setState(() {
      _locked.contains(code) ? _locked.remove(code) : _locked.add(code);
      _path = widget.build(_locked);
      _k = _path.nearestTotal(sum); // the others make up for it
    });
    saveSwapLocks(_locked);
    _settle();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final saves = _path.full - _path.totals[_k];
    final any = _path.steps.isNotEmpty;
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: 12,
        children: [
          FittedBox(
              fit: BoxFit.scaleDown,
              child: RollingNis(_path.totals[_k], style: display(context, 40))),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              saves > 0.01 ? '${nis(saves)} פחות' : 'גררו כדי לשלם פחות',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: saves > 0.01 ? FontWeight.w600 : FontWeight.w400,
                  color: saves > 0.01 ? saveGreen(context) : cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
    final slider = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: AnimatedBuilder(
        animation: _thumb,
        builder: (context, _) => SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 6,
            activeTrackColor: saveGreen(context),
            inactiveTrackColor: cs.outlineVariant,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 16),
          ),
          child: Slider(
            key: const ValueKey('total-slider'),
            value: _thumb.value.clamp(0.0, 1.0),
            onChanged: any ? _drag : null,
            onChangeEnd: (_) => _settle(),
            semanticFormatterCallback: (_) => '${nis(_path.totals[_k])}, ${_countText(_k)}',
          ),
        ),
      ),
    );
    final button = Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
      child: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: _k == 0
            ? null
            : () => Navigator.of(context).pop([
                  for (final s in _path.steps.take(_k)) (line: _path.lines[s.line], to: s.to, amount: s.amount),
                ]),
        child: Text(_k == 0 ? 'להחליף ברשימה' : _countText(_k)),
      ),
    );
    final rows = [
      ...widget.details,
      const SizedBox(height: 4),
      Text('נגיעה במוצר נועלת אותו, והוא לא יוחלף. כשרות כדאי לבדוק על האריזה.',
          style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
      const SizedBox(height: 4),
      for (final r in _rows) _row(context, r),
      if (widget.after != null) widget.after!,
    ];
    // large text or a short screen: everything scrolls together, so nothing is squeezed out
    final tall = MediaQuery.sizeOf(context).height >= 560 && roomyRow(context);
    if (!tall) {
      return SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          head,
          slider,
          button,
          Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows)),
        ]),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: rows),
        ),
      ),
      Divider(height: 1, color: cs.outlineVariant),
      head,
      slider,
      button,
    ]);
  }

  static String _countText(int k) => switch (k) { 0 => 'בלי החלפות', 1 => 'להחליף מוצר אחד', _ => 'להחליף $k מוצרים' };

  Widget _row(BuildContext context, int line) {
    final cs = Theme.of(context).colorScheme;
    final l = _path.lines[line];
    final step = _path.steps.take(_k).where((s) => s.line == line).firstOrNull;
    final locked = _locked.contains(l.p.code);
    final p = step?.to ?? l.p;
    final cat = p.cats.firstOrNull;
    final packs = step != null && step.amount != l.amount;
    String count(double n) => n > 1 ? '\u00A0\u2066×${n.round()}\u2069' : '';
    final under = locked
        ? 'נעול'
        : step != null
            ? '${step.near ? 'דומה, ' : packs ? 'אותה כמות, ' : ''}במקום ${l.p.title == p.title ? 'מוצר אחר באותו שם' : l.p.title}${packs ? count(l.amount) : ''}'
            : null;
    final content = Row(
      key: ValueKey(p.code),
      children: [
        ProductImage(
          code: p.code,
          size: 44,
          fallback: CategoryTile(icon: CategoryStyles.iconOfCat(cat), color: CategoryStyles.colorOfCat(cat), size: 44),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${p.title}${packs ? count(step.amount) : ''}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
            if (under != null)
              Text(under, style: TextStyle(fontSize: 14, color: step == null ? cs.onSurfaceVariant : saveGreen(context))),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(nis(_path.costs[_k][line]),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: step == null ? cs.onSurface : saveGreen(context))),
          if (step != null)
            Text(nis(_path.costs[0][line]),
                semanticsLabel: 'במקום ${nis(_path.costs[0][line])}',
                style: TextStyle(
                    fontSize: 14,
                    color: cs.onSurfaceVariant,
                    decoration: TextDecoration.lineThrough,
                    decorationColor: cs.onSurfaceVariant)),
        ]),
      ],
    );
    return Pressable(
      key: _keys[line],
      onTap: () => _toggleLock(line),
      checked: locked,
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)))),
        child: Row(children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 220),
              switchInCurve: const Cubic(0.23, 1, 0.32, 1),
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a), child: child),
              ),
              child: content,
            ),
          ),
          const SizedBox(width: 10),
          Icon(locked ? Icons.lock_rounded : Icons.lock_open_rounded,
              size: 20, color: locked ? cs.primary : cs.outline, semanticLabel: locked ? 'נעול' : 'אפשר להחליף'),
        ]),
      ),
    );
  }
}
