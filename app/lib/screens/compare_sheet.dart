import 'package:flutter/material.dart';

import '../basket.dart';
import '../catalog.dart';
import '../data.dart';
import '../logic.dart';
import '../models.dart';
import '../settings.dart';
import '../shopping.dart';
import '../ui.dart';

/// Bottom sheet: what the open shopping list costs in each of "my stores".
Future<void> showCompareSheet(BuildContext context, Settings settings, Api api, Set<String> skipTags) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CompareSheet(settings: settings, api: api, skipTags: skipTags),
    );

class _CompareSheet extends StatefulWidget {
  final Settings settings;
  final Api api;
  final Set<String> skipTags;
  const _CompareSheet({required this.settings, required this.api, required this.skipTags});

  @override
  State<_CompareSheet> createState() => _CompareSheetState();
}

class _CompareSheetState extends State<_CompareSheet> {
  late final Future<_Result> _result = _load();

  Future<_Result> _load() async {
    final open = ShoppingList.instance.items.where((i) => !i.done).toList();
    final lines = [for (final i in open) if (i.code != null) (code: i.code!, qty: i.amount)];
    final names = {for (final i in open) if (i.code != null) i.code!: i.name};
    final stores = <({String id, String name, Catalog catalog, Map<String, Deal> deals})>[];
    final failed = <String>[];
    await Future.wait([
      for (final m in widget.settings.myStores)
        () async {
          try {
            final c = await widget.api.catalog(m.id);
            Map<String, Deal> deals = {};
            try {
              deals = {for (final d in (await widget.api.deals(m.id)).data.deals) d.id: d};
            } catch (_) {} // regular prices still compare
            stores.add((id: m.id, name: m.name, catalog: c, deals: deals));
          } catch (_) {
            failed.add(m.name);
          }
        }(),
    ]);
    return _Result(
      compareBaskets(lines, stores, skipTags: widget.skipTags),
      names,
      open.length - lines.length,
      lines.length,
      failed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: FutureBuilder<_Result>(
          future: _result,
          builder: (context, snap) {
            if (!snap.hasData) {
              return const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()));
            }
            final r = snap.data!;
            if (r.coded == 0) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'אין ברשימה מוצרים מהקטלוג, אז אין מה להשוות. הוסף מוצרים מהחיפוש או בסריקת ברקוד.',
                  textAlign: TextAlign.center,
                  style: tt.bodyMedium,
                ),
              );
            }
            final best = r.baskets.isEmpty ? null : r.baskets.first;
            final common = best?.priced ?? 0;
            return SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('הרשימה בסניפים שלך', style: tt.titleMedium),
                const SizedBox(height: 4),
                Text(
                  [
                    'השוואה על $common מוצרים שנמכרים בכל הסניפים',
                    if (r.uncoded > 0) '${r.uncoded} פריטים בלי מוצר מסוים לא נכללים',
                  ].join(' · '),
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                for (final b in r.baskets)
                  Card(
                    elevation: 0,
                    color: b == best ? cs.primaryContainer : cs.surfaceContainerHigh,
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text(b.storeName, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text([
                        if (b == best && r.baskets.length > 1) 'הכי זול',
                        if (b != best) '+₪${money(b.total - best!.total)}',
                        if (b.saved > 0.5) 'כולל ₪${money(b.saved)} מבצעים',
                        if (b.missing.isNotEmpty)
                          'חסר: ${b.missing.map((c) => r.names[c] ?? c).take(2).join(', ')}'
                              '${b.missing.length > 2 ? ' ועוד ${b.missing.length - 2}' : ''}',
                      ].join(' · ')),
                      trailing: Text('₪${money(b.total)}', style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      onTap: b.storeId == widget.settings.storeId
                          ? null
                          : () {
                              Haptics.commit();
                              widget.settings.setStore(b.storeId, b.storeName);
                              Navigator.of(context).pop();
                            },
                    ),
                  ),
                if (r.failed.isNotEmpty)
                  Text('לא הצלחתי לטעון: ${r.failed.join(', ')}', style: tt.bodySmall?.copyWith(color: cs.error)),
                const SizedBox(height: 4),
                Text(
                  'מחירי מבצע נכללים כשהם חלים על מוצר בודד, בלי קופונים והטבות ביטוח. לחיצה על סניף עוברת אליו.',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ]),
            );
          },
        ),
      ),
    );
  }
}

class _Result {
  final List<StoreBasket> baskets;
  final Map<String, String> names;
  final int uncoded;
  final int coded;
  final List<String> failed;
  _Result(this.baskets, this.names, this.uncoded, this.coded, this.failed);
}
