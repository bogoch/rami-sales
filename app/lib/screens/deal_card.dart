import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../best_seen.dart';
import '../category_style.dart';
import '../fly_to_list.dart';
import '../logic.dart';
import '../models.dart';
import '../product_image.dart';
import '../ui.dart';
import '../shopping.dart';
import '../watch.dart';

class DealCard extends StatelessWidget {
  final Deal deal;
  final DateTime dataDate;
  final String storeName;
  /// One visible tap from a deal to the list (the swipe stays as a shortcut).
  /// It gets the button's context, for the product to take off from.
  final ValueChanged<BuildContext>? onAdd;
  const DealCard({super.key, required this.deal, required this.dataDate, required this.storeName, this.onAdd});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final it = deal.best;
    final ending = endingText(deal, DateTime.now());
    final fresh = isNew(deal, dataDate);
    // running for months: a calm hint that there's no rush (an ending date wins when it's close)
    final steady = ending == null && isAlwaysOn(deal, dataDate);
    final pu = unitLabel(it.unit);
    final showPU = pu != null && it.promoPU != null && it.regPU != it.regular;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Pressable(
        onTap: () => showDealSheet(context, deal, storeName),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cs.brightness == Brightness.dark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(color: cs.shadow.withValues(alpha: 0.06), blurRadius: 16, offset: const Offset(0, 4)),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // large text on a narrow phone: the prices need the picture's width, or "₪129.90" breaks in two
              if (roomyRow(context)) ...[
                ProductImage(code: deal.best.code, size: 64, fallback: CategoryTile.forDeal(deal, size: 64)),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                        TextSpan(children: [
                          if (Watchlist.instance.watched(deal))
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Padding(
                                padding: const EdgeInsetsDirectional.only(end: 4),
                                child: Icon(Icons.notifications_active_rounded, size: 15, color: cs.primary),
                              ),
                            ),
                          TextSpan(text: deal.desc),
                        ]),
                        style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600, height: 1.25),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    // the count is the useful part, so only the name gets cut
                    Row(children: [
                      Flexible(
                        child: Text(it.name,
                            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                      if (deal.items.length > 1)
                        Text(' ועוד ${deal.items.length - 1}', style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                    ]),
                    if (!deal.isComplex) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.end,
                        spacing: 8,
                        children: [
                          Text(offerText(deal), style: display(context, 18, weight: FontWeight.w700)),
                          Text(
                            '${nis(it.regular * (deal.buyQty > 1 ? deal.buyQty : 1))}', // "2 ב־20" vs two at full price
                            style: tt.bodyMedium?.copyWith(
                              decoration: TextDecoration.lineThrough,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      if (showPU)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text('${nis(it.promoPU!)} $pu · במקום ${nis(it.regPU!)}',
                              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                        ),
                    ],
                    if (fresh || ending != null || steady || deal.tags.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(spacing: 6, runSpacing: 4, children: [
                        if (fresh) _Tag('חדש היום', color: cs.tertiaryContainer, fg: cs.onTertiaryContainer),
                        if (ending != null) _Tag(ending, color: cs.errorContainer, fg: cs.onErrorContainer),
                        if (steady) const _Tag('תמיד במבצע'),
                        for (final t in tagTexts(deal)) _Tag(t),
                      ]),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 76), child: _PctBadge(deal: deal)),
                if (onAdd != null) _AddButton(deal: deal, onAdd: onAdd!),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// Adds the deal to the list; turns into a tick once it is there.
class _AddButton extends StatelessWidget {
  final Deal deal;
  final ValueChanged<BuildContext> onAdd;
  const _AddButton({required this.deal, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sl = ShoppingList.instance;
    return ListenableBuilder(
      listenable: sl,
      builder: (context, _) {
        final on = sl.isOpen(deal.best.name, deal.best.code);
        return IconButton(
          tooltip: on ? 'כבר ברשימה' : 'הוסף לרשימה',
          // looks 36 like before (44 with compact density), but always takes a 48 tap target
          visualDensity: VisualDensity.standard,
          style: IconButton.styleFrom(
            minimumSize: const Size(36, 36),
            tapTargetSize: MaterialTapTargetSize.padded,
            backgroundColor: on ? null : cs.secondaryContainer,
            foregroundColor: cs.onSecondaryContainer,
            disabledForegroundColor: saveGreen(context),
          ),
          icon: AnimatedSwitcher(
            duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 180),
            child: Icon(on ? Icons.playlist_add_check_rounded : Icons.add_shopping_cart_rounded,
                key: ValueKey(on), size: 20),
          ),
          onPressed: on
              ? null
              : () {
                  Haptics.commit();
                  onAdd(context);
                },
        );
      },
    );
  }
}

class _PctBadge extends StatelessWidget {
  final Deal deal;
  const _PctBadge({required this.deal});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (deal.isComplex) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(16)),
        child: Icon(deal.tags.contains('gift') ? Icons.card_giftcard_rounded : Icons.help_outline_rounded,
            color: cs.onSecondaryContainer),
      );
    }
    // one spoken phrase instead of four separate nodes
    return Semantics(
      label: 'הנחה ${deal.pct.round()} אחוז, חיסכון ${money(deal.best.save * deal.buyQty)} שקל',
      excludeSemantics: true,
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('${deal.pct.round()}%',
              textDirection: TextDirection.ltr,
              style: display(context, 26, weight: FontWeight.w700, color: pctColor(context, deal.pct))),
        ),
        Text('הנחה', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, fontWeight: FontWeight.w500)),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('${nis(deal.best.save * deal.buyQty)}',
              textDirection: TextDirection.ltr,
              style: display(context, 14, weight: FontWeight.w700, color: cs.onSurface)),
        ),
        Text('חיסכון', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
      ],
    ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  final Color? color;
  final Color? fg;
  const _Tag(this.text, {this.color, this.fg});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color ?? (cs.brightness == Brightness.dark ? cs.surfaceContainerHighest : cs.surfaceContainerHigh),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text,
          style: TextStyle(fontSize: 11.5, letterSpacing: 0.1, fontWeight: FontWeight.w500, color: fg ?? cs.onSurfaceVariant)),
    );
  }
}

// the sheet's row icons get a 48 tap target on every platform (desktop/web default to 32-ish)
final _rowIconStyle = IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.padded);

void showDealSheet(BuildContext context, Deal deal, String storeName) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      final tt = Theme.of(ctx).textTheme;
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.95,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ProductImage(code: deal.best.code, size: 72, large: true, fallback: CategoryTile.forDeal(deal, size: 72)),
              const SizedBox(width: 14),
              Expanded(child: Text(deal.desc, style: display(ctx, 22, weight: FontWeight.w700))),
            ]),
            const SizedBox(height: 4),
            Text(
              [
                if (isAlwaysOn(deal, DateTime.now())) 'תמיד במבצע, מאז ${deal.start!.day}.${deal.start!.month}.${deal.start!.year}',
                if (deal.end != null) 'בתוקף עד ${deal.end!.day}.${deal.end!.month}.${deal.end!.year}',
                ...tagTexts(deal),
              ].join(' · '),
              style: tt.bodySmall,
            ),
            for (final n in dealNotes(deal)) _Note(n),
            if (_stockUp(deal) case final n?) _Note(n),
            if (_bestSeen(deal) case final seen?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(seen, style: tt.bodySmall?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
              ),
            const SizedBox(height: 12),
            // adding to the list is what a shopper does most here; sharing moves to the icons beside it
            Row(children: [
              Expanded(
                child: ListenableBuilder(
                  listenable: ShoppingList.instance,
                  builder: (ctx, _) {
                    final it = deal.best;
                    final qty = deal.buyQty > 1 ? deal.buyQty.round() : 1;
                    final on = ShoppingList.instance.isOpen(it.name, it.code);
                    return FilledButton.icon(
                      icon: Icon(on ? Icons.playlist_add_check_rounded : Icons.add_shopping_cart_rounded),
                      label: Text(on ? 'ברשימה · הוסף עוד' : qty > 1 ? 'הוסף $qty לרשימה' : 'הוסף לרשימה'),
                      onPressed: () {
                        Haptics.commit();
                        FlyToList.add(ctx,
                            already: on,
                            from: FlyToList.rectOf(ctx),
                            child: ProductImage(
                                code: it.code, size: 72, large: true, fallback: CategoryTile.forDeal(deal, size: 72)));
                        ShoppingList.instance.addItem(it.name, code: it.code, qty: qty);
                      },
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'שתף בוואטסאפ',
                icon: const Icon(Icons.share_rounded),
                onPressed: () {
                  Haptics.commit();
                  launchUrl(
                    Uri.parse('https://wa.me/?text=${Uri.encodeComponent(shareText(deal, storeName))}'),
                    mode: LaunchMode.externalApplication,
                  );
                },
              ),
              const SizedBox(width: 4),
              _CopyButton(text: shareText(deal, storeName)),
            ]),
            const SizedBox(height: 16),
            Text('מוצרים במבצע (${deal.items.length})', style: tt.titleSmall),
            for (final it in deal.items.take(60)) _ItemRow(item: it, deal: deal),
            if (deal.items.length > 60)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('ועוד ${deal.items.length - 60} מוצרים במבצע הזה. חפש אותם במסך המחירים.', style: tt.bodySmall),
              ),
          ],
        ),
      );
    },
  );
}

class _ItemRow extends StatelessWidget {
  final DealItem item;
  final Deal deal;
  const _ItemRow({required this.item, required this.deal});

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final pu = unitLabel(item.unit);
    final lines = <String>[
      if (!item.complex) '${nis(item.regular)} ← ${nis(item.promo)} ליחידה (${pctText(item.pct)})'
      else 'מחיר רגיל ${nis(item.regular)}',
      if (pu != null && item.regPU != null && item.regPU != item.regular)
        item.promoPU != null
            ? '${nis(item.regPU!)} ← ${nis(item.promoPU!)} $pu'
            : '${nis(item.regPU!)} $pu',
      if (item.min30 != null) 'המחיר הרגיל היה ${nis(item.min30!)} בחודש האחרון',
    ];
    final wl = Watchlist.instance;
    final sl = ShoppingList.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([wl, sl]),
      builder: (context, _) {
        final on = wl.has('product', item.code);
        // a snackbar would open behind this sheet, so the button itself shows that the item is on the list
        final inList = sl.items.any((i) => !i.done && i.code == item.code);
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: ProductImage(code: item.code, size: 48, fallback: CategoryTile.forDeal(deal, size: 48)),
          title: Text(item.name),
          subtitle: Text('${lines.join('\n')}\n${item.code}', style: tt.bodySmall),
          isThreeLine: true,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Builder(builder: (button) => IconButton(
              tooltip: inList ? 'ברשימה. לחיצה מוסיפה עוד' : 'הוסף לרשימת הקניות',
              visualDensity: VisualDensity.standard,
              style: _rowIconStyle,
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: Icon(inList ? Icons.playlist_add_check_rounded : Icons.add_shopping_cart_rounded,
                    key: ValueKey(inList), color: inList ? Theme.of(context).colorScheme.primary : null),
              ),
              onPressed: () {
                Haptics.commit();
                FlyToList.add(button,
                    already: inList,
                    from: FlyToList.rectOf(button),
                    child: ProductImage(code: item.code, size: 48, fallback: CategoryTile.forDeal(deal, size: 48)));
                sl.addItem(item.name, code: item.code, qty: deal.buyQty > 1 ? deal.buyQty.round() : 1);
              },
            )),
            IconButton(
              tooltip: on ? 'הפסק לעקוב' : 'עקוב אחרי המוצר',
              visualDensity: VisualDensity.standard,
              style: _rowIconStyle,
              icon: Icon(on ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: on ? const Color(0xFFF2A900) : null),
              onPressed: () {
                Haptics.select();
                wl.toggle(WatchItem('product', item.code, item.name));
              },
            ),
          ]),
        );
      },
    );
  }
}

/// A short explanation box in the deal sheet (inflated deal, what "buy N" really costs).
class _Note extends StatelessWidget {
  final ({String title, String body, bool warn}) note;
  const _Note(this.note);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = note.warn ? cs.errorContainer : cs.surfaceContainerHigh;
    final fg = note.warn ? cs.onErrorContainer : cs.onSurface;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(note.title, style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(note.body, style: TextStyle(color: fg, fontSize: 13.5, height: 1.3)),
      ]),
    );
  }
}

/// Copy button that turns into a check: a snackbar would open behind the sheet.
class _CopyButton extends StatefulWidget {
  final String text;
  const _CopyButton({required this.text});

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) => IconButton.outlined(
        icon: Icon(_copied ? Icons.check_rounded : Icons.copy),
        tooltip: _copied ? 'הועתק' : 'העתק',
        onPressed: () {
          Haptics.commit();
          Clipboard.setData(ClipboardData(text: widget.text));
          setState(() => _copied = true);
        },
      );
}

({String title, String body, bool warn})? _stockUp(Deal d) {
  final b = ShoppingList.instance.bought;
  for (final it in d.items) {
    final st = b[it.code];
    if (st != null) return stockUpNote(d, gapDays: st.gap, count: st.count);
  }
  return null;
}

/// "The best price we've seen" for the first product of the deal that the memory knows (bought or followed).
String? _bestSeen(Deal d) {
  final store = shownDealsStore;
  if (d.isComplex || store == null) return null;
  // the memory skips deals with hidden tags (perks, coupons the user hid): comparing one with it would mislead
  final hidden = shownDealsSettings?.hiddenTags ?? const {'coupon', 'insurance', 'newMember'};
  if (d.tags.any(hidden.contains)) return null;
  for (final it in d.items) {
    if (it.complex) continue;
    final perKg = it.unit == 'kg' && it.regPU == it.regular; // weighed: the prices are per kg
    final line = bestSeenLine(store, it.code, it.promo, perKg: perKg);
    if (line != null) return d.items.length > 1 ? '${it.name}: $line' : line;
  }
  return null;
}

/// Small solid tag on list rows that are on deal now.
class DealPill extends StatelessWidget {
  final String text;
  final bool ltr;
  const DealPill({super.key, required this.text, this.ltr = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsetsDirectional.only(end: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(8)),
      child: Text(text,
          textDirection: ltr ? TextDirection.ltr : null,
          textScaler: TextScaler.noScaling, // the line it sits in already enlarges it
          style: TextStyle(color: cs.onSecondaryContainer, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}
