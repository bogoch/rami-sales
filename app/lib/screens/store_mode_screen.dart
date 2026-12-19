import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../alternatives.dart';
import '../category_style.dart';
import '../shopping.dart';
import '../ui.dart';

/// "אני בסופר": the open list in store order, big rows to tick with a thumb, and the screen stays on.
class StoreModeScreen extends StatefulWidget {
  final String Function(ListItem) department;
  final String? Function(ListItem) priceText; // e.g. "₪12.90 · במבצע"
  final bool Function(ListItem) onDeal;
  const StoreModeScreen({super.key, required this.department, required this.priceText, required this.onDeal});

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
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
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
    final done = sl.items.where((i) => i.done).length;
    final total = open.length + done;
    return Scaffold(
      appBar: AppBar(
        title: const Text('אני בסופר'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(6),
          child: LinearProgressIndicator(
            value: total == 0 ? 0 : done / total,
            minHeight: 6,
            backgroundColor: cs.surfaceContainerHigh,
          ),
        ),
      ),
      body: open.isEmpty
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.check_circle_rounded, size: 64, color: cs.primary),
                const SizedBox(height: 12),
                Text('הכל בעגלה', style: display(context, 26)),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('סיימתי')),
              ]),
            )
          : ListView(
              physics: kScrollPhysics,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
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
              ],
            ),
    );
  }

  Widget _row(ListItem i) {
    final cs = Theme.of(context).colorScheme;
    final price = widget.priceText(i);
    final deal = widget.onDeal(i);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Pressable(
        pressedScale: 0.98,
        onTap: () {
          Haptics.commit();
          sl.toggleDone(i.id);
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 76),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: cs.brightness == Brightness.dark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(18),
            border: deal ? Border.all(color: cs.primary, width: 2) : null,
          ),
          child: Row(children: [
            Icon(Icons.radio_button_unchecked_rounded, size: 32, color: cs.outline),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(i.name, style: display(context, 21, weight: FontWeight.w600)),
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
                decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(10)),
                child: Text(i.kg != null ? kgText(i.kg!) : '×${i.qty}',
                    textDirection: i.kg != null ? TextDirection.rtl : TextDirection.ltr,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: cs.onSecondaryContainer)),
              ),
          ]),
        ),
      ),
    );
  }
}
