import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../alternatives.dart';
import '../category_style.dart';
import '../logic.dart';
import '../shopping.dart';
import '../ui.dart';

/// "אני בסופר": the open list in store order, big rows to tick with a thumb, and the screen stays on.
class StoreModeScreen extends StatefulWidget {
  final String Function(ListItem) department;
  final String? Function(ListItem) priceText; // e.g. "₪12.90 · במבצע"
  final bool Function(ListItem) onDeal;
  /// "סיימתי": save what is in the cart as a trip and clear it (runs after this screen closes).
  final VoidCallback? onFinish;
  /// Estimated cost of one list line, for the running cart total; null when unknown.
  final double? Function(ListItem)? cost;
  const StoreModeScreen(
      {super.key, required this.department, required this.priceText, required this.onDeal, this.onFinish, this.cost});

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
  }

  @override
  void dispose() {
    WakelockPlus.disable().catchError((_) {});
    sl.removeListener(_changed);
    _flushLeaving();
    super.dispose();
  }

  bool _showCart = false;
  /// Ticked rows stay in place with a check for a moment before they leave, so the row under the thumb doesn't jump.
  final Set<String> _leaving = {};

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Ticks still in their half-second "leaving" moment count as in the cart.
  void _flushLeaving() {
    for (final id in _leaving.toList()) {
      if (sl.items.any((x) => x.id == id && !x.done)) sl.toggleDone(id);
    }
    _leaving.clear();
  }

  void _finish() {
    _flushLeaving();
    Navigator.of(context).pop();
    widget.onFinish?.call();
  }

  /// Tick with a thumb in a moving aisle: easy to hit the wrong row, so every tick can be undone.
  void _tick(ListItem i) {
    if (_leaving.remove(i.id)) {
      setState(() {}); // a second tap within the moment takes it back
      return;
    }
    Haptics.commit();
    setState(() => _leaving.add(i.id));
    Future.delayed(const Duration(milliseconds: 450), () {
      if (!mounted || !_leaving.remove(i.id)) return;
      sl.toggleDone(i.id);
    });
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(persist: false, 
      content: Text('${i.name} בעגלה'),
      duration: const Duration(seconds: 3),
      action: SnackBarAction(
        label: 'בטל',
        onPressed: () {
          if (_leaving.remove(i.id)) {
            if (mounted) setState(() {});
          } else if (sl.items.any((x) => x.id == i.id && x.done)) {
            sl.toggleDone(i.id);
          }
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final open = sl.items.where((i) => !i.done).toList();
    final order = {for (var k = 0; k < open.length; k++) open[k].id: k};
    open.sort((a, b) {
      final r = departmentRank(widget.department(a)).compareTo(departmentRank(widget.department(b)));
      return r != 0 ? r : order[a.id]!.compareTo(order[b.id]!);
    });
    final inCart = sl.items.where((i) => i.done).toList();
    final done = inCart.length;
    final total = open.length + done;
    // running total of what is already in the cart (rows still in their "leaving" moment count too)
    var cartSum = 0.0, unknown = 0;
    if (widget.cost != null) {
      for (final i in sl.items.where((i) => i.done || _leaving.contains(i.id))) {
        final c = widget.cost!(i);
        if (c == null) {
          unknown++;
        } else {
          cartSum += c;
        }
      }
    }
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          const Text('אני בסופר'),
          if (cartSum > 0)
            Text('בעגלה: ${nis(cartSum)}${unknown > 0 ? ' + $unknown בלי מחיר' : ''}',
                style: tt.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
        actions: [
          if (done > 0 && widget.onFinish != null)
            TextButton(onPressed: _finish, child: const Text('סיימתי')),
          const SizedBox(width: 4),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(6),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: total == 0 ? 0 : done / total),
            duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 6, backgroundColor: cs.surfaceContainerHigh),
          ),
        ),
      ),
      body: open.isEmpty
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: reduceMotion(context) ? 1 : 0.85, end: 1),
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeOutBack,
                  builder: (_, v, child) => Transform.scale(scale: v, child: child),
                  child: Icon(Icons.check_circle_rounded, size: 64, color: cs.primary),
                ),
                const SizedBox(height: 12),
                Text('הכל בעגלה', style: display(context, 26)),
                if (widget.onFinish != null && done > 0) ...[
                  const SizedBox(height: 6),
                  Text('נשמור את הסכום בתקציב ונפנה את הרשימה', style: TextStyle(color: cs.onSurfaceVariant)),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: widget.onFinish != null && done > 0 ? _finish : () => Navigator.of(context).pop(),
                  child: const Text('סיימתי'),
                ),
              ]),
            )
          : ListView(
              physics: kScrollPhysics,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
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
                        Text(widget.department(open[k]), style: tt.titleMedium),
                      ]),
                    ),
                  _row(open[k]),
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
                          Text('בעגלה · $done', style: tt.titleMedium?.copyWith(color: cs.onSurfaceVariant)),
                          const Spacer(),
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
                          sl.toggleDone(i.id);
                        },
                      ),
                ],
              ],
            ),
    );
  }

  Widget _row(ListItem i) {
    final cs = Theme.of(context).colorScheme;
    final price = widget.priceText(i);
    final deal = widget.onDeal(i);
    final leaving = _leaving.contains(i.id);
    final fast = reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 180);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Semantics(
        button: true,
        checked: leaving,
        label: [i.name, if (price != null) price].join(', '),
        excludeSemantics: true,
        child: Pressable(
        pressedScale: 0.98,
        onTap: () => _tick(i),
        child: Container(
          constraints: const BoxConstraints(minHeight: 76),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: cs.brightness == Brightness.dark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(18),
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
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(i.name,
                    style: display(context, 21, weight: FontWeight.w600)
                        .copyWith(decoration: leaving ? TextDecoration.lineThrough : null)),
                if (price != null)
                  Text(price,
                      style: TextStyle(fontSize: 15, color: deal ? cs.primary : cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
                if (i.note.isNotEmpty)
                  Text(i.note, style: TextStyle(fontSize: 16, fontStyle: FontStyle.italic, color: cs.onSurface)),
              ]),
            ),
            if (i.kg != null || i.qty > 1)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                // a quantity, not a deal tag: neutral
                decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(10)),
                child: Text(i.kg != null ? kgText(i.kg!) : '×${i.qty}',
                    textDirection: i.kg != null ? TextDirection.rtl : TextDirection.ltr,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: cs.onSurface)),
              ),
          ]),
          ),
        ),
      ),
      ),
    );
  }
}
