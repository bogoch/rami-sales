import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../already_on_list.dart';
import '../category_style.dart';
import '../logic.dart';
import '../product_image.dart';
import '../quick_add.dart';
import '../ui.dart';

/// Everything scanned since the camera opened: a row per product, the last one first.
class ScanList extends StatefulWidget {
  final QuickLog log;
  final ScanCosts? costs;
  final ScrollController controller;
  const ScanList({super.key, required this.log, this.costs, required this.controller});

  @override
  State<ScanList> createState() => _ScanListState();
}

class _ScanListState extends State<ScanList> {
  /// The camera keeps scanning while the list is open, and a scan moves the rows down. A tap aimed a moment
  /// before would undo the wrong product, so a touch that starts right after a move does nothing.
  static const _hold = Duration(milliseconds: 400);
  late List<String> _order;
  Timer? _moved;

  List<String> _keys() => [for (final p in widget.log.products) p.key];

  @override
  void initState() {
    super.initState();
    _order = _keys();
  }

  @override
  void didUpdateWidget(ScanList old) {
    super.didUpdateWidget(old);
    final order = _keys();
    if (listEquals(order, _order)) return;
    _order = order;
    _moved?.cancel();
    _moved = Timer(_hold, () => setState(() => _moved = null));
  }

  @override
  void dispose() {
    _moved?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final log = widget.log, costs = widget.costs;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final taken = [for (final p in log.products) if (p.taken.isNotEmpty && p.last.code != null) p];
    final each = costs?.call([for (final p in taken) (code: p.last.code!, qty: p.qty, kg: p.kg)]) ??
        List<double?>.filled(taken.length, null);
    final cost = {for (var i = 0; i < taken.length; i++) taken[i]: each[i]};
    final sum = each.nonNulls.fold(0.0, (a, b) => a + b);
    final unknown = each.where((c) => c == null).length;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
        child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 16, children: [
          Text('מה נסרק עכשיו', style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
          if (sum > 0)
            Text('${nis(sum)}${unknown > 0 ? ' + $unknown בלי מחיר' : ''}',
                style: tt.titleMedium?.copyWith(
                    color: cs.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ),
      Flexible(
        child: AbsorbPointer(
          absorbing: _moved != null,
          child: ListView(
            controller: widget.controller,
            // pulling down past the top closes the list, see [ScanManyScreen]
            physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 8),
            children: [
              for (final (i, p) in log.products.indexed)
                _Row(key: ValueKey(p.key), log: log, product: p, cost: cost[p], newest: i == 0),
            ],
          ),
        ),
      ),
    ]);
  }
}

class _Row extends StatelessWidget {
  final QuickLog log;
  final QuickProduct product;
  final double? cost;
  final bool newest;
  const _Row({super.key, required this.log, required this.product, this.cost, required this.newest});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final p = product, r = p.last;
    final taken = p.taken.isNotEmpty;
    final miss = r.tone == QuickTone.miss && !taken;
    final asks = p.waiting;
    // a repeat asks "one more?" only while it is the last scan: the camera may just have lost sight of it
    final again = newest ? p.again : null;
    final small = tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant);
    final roomy = roomyRow(context, need: 300);
    final weighted = p.taken.any((x) => x.weighted);
    final amount = taken && (p.qty > 1 || p.kg != null) ? amountText(p.qty, p.kg, weighted: weighted) : null;
    final line = [
      if (asks != null) ...[
        asks.status,
        if (asks.note ?? asks.price case final x?) x,
      ] else if (taken) ...[
        if (amount != null) amount,
        if (cost != null) nis(cost!),
        if (p.taken.last.short case final x?) x,
        if (again != null) 'נסרק שוב',
      ] else if (miss)
        if (p.barcode case final x?) 'ברקוד \u2066$x\u2069' else r.status
      else
        r.status,
    ].join(' · ');
    void act(VoidCallback f) {
      Haptics.commit();
      f();
    }

    Widget text(String label, VoidCallback f, {String? says}) => TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: () => act(f),
        child: Text(label, semanticsLabel: says, textAlign: TextAlign.center));
    // what is there to do when nothing is asked: take it back, or put it (back) on
    final other = taken ? null : r.actions.where((a) => !a.undo).firstOrNull;
    final side = asks != null
        ? null
        : taken
            ? text('בטל', () => log.takeBack(p), says: 'בטל את ${r.name}${p.taken.length > 1 ? ', כל מה שנסרק ממנו' : ''}')
            : other == null
                ? null
                : text(other.label, () => log.run(r, other));
    final answers = [
      if (asks != null)
        for (final a in asks.actions) (a.label, () => log.run(asks, a))
      else if (again != null)
        (again.label, () => log.run(r, again)),
    ];
    final tile = CategoryTile(icon: CategoryStyles.iconOfCat(r.cat), color: CategoryStyles.colorOfCat(r.cat), size: 44);
    final body = Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 8, 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant, width: 0.5))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(
            child: Semantics(
              liveRegion: newest, // read out as it comes in: the eyes are on the product
              container: true,
              child: MergeSemantics(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyLarge?.copyWith(color: taken || asks != null ? null : cs.onSurfaceVariant)),
                  Text(line,
                      style: asks == null
                          ? small
                          : small?.copyWith(color: cs.onSurface, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
          if (side != null) side,
        ]),
        if (answers.isNotEmpty)
          Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 40),
                  tapTargetSize: MaterialTapTargetSize.padded,
                  padding: const EdgeInsets.symmetric(horizontal: 16)),
              onPressed: () => act(answers.first.$2),
              child: Text(answers.first.$1, textAlign: TextAlign.center),
            ),
            for (final a in answers.skip(1)) text(a.$1, a.$2),
          ]),
      ]),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16),
      child: Row(children: [
        // large text on a narrow phone: the name needs the picture's width
        if (roomy) ...[
          if (miss)
            SizedBox(width: 44, child: Icon(Icons.search_off_rounded, color: cs.onSurfaceVariant))
          else
            Opacity(
              opacity: taken || asks != null ? 1 : 0.5,
              child: r.code == null ? tile : ProductImage(code: r.code!, size: 44, fallback: tile),
            ),
          const SizedBox(width: 12),
        ],
        Expanded(child: body),
      ]),
    );
  }
}
