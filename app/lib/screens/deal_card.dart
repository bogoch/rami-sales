import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../best_seen.dart';
import '../category_style.dart';
import '../logic.dart';
import '../models.dart';
import '../product_image.dart';
import '../ui.dart';
import '../shopping.dart';
import '../watch.dart';

/// A deal in one quiet row: photo, name, the price (with how many to buy), the old price, and what it depends on.
/// The rest is in the deal's sheet.
class DealCard extends StatelessWidget {
  final Deal deal;
  final DateTime dataDate;
  final String storeName;
  /// What was searched for: the row is named after the product that matches.
  final String query;
  /// Sorted by price per kg / litre: the number the order follows is shown.
  final bool perUnit;
  /// One visible tap from a deal to the list (the swipe stays as a shortcut).
  /// It gets the button's context, for the product to take off from.
  final ValueChanged<BuildContext>? onAdd;
  const DealCard(
      {super.key,
      required this.deal,
      required this.dataDate,
      required this.storeName,
      this.query = '',
      this.perUnit = false,
      this.onAdd});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final it = deal.best;
    final pu = unitLabel(it.unit);
    final condition = conditionText(deal);
    final left = daysLeft(deal, DateTime.now());
    // the last two days are always said; earlier, only when nothing else is
    final ending = condition.isEmpty || (left != null && left <= 1) ? endingText(deal, DateTime.now()) : null;
    final more = [if (condition.isNotEmpty) condition, if (ending != null) ending].join(' · ');
    final regular = nis(it.regular * (deal.buyQty > 1 ? deal.buyQty : 1)); // "2 ב־20" vs two at full price
    final small = tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant);
    final photo = cardPhoto(context);

    return ColoredBox(
      color: cs.surface, // covers the swipe's colour until it is swiped
      child: Pressable(
        pressedScale: 0.98,
        onTap: () => showDealSheet(context, deal, storeName),
        child: Row(children: [
          const SizedBox(width: 20),
          ProductImage(code: it.code, size: photo, fallback: CategoryTile.forDeal(deal, size: photo)),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 80),
              padding: const EdgeInsetsDirectional.fromSTEB(0, 10, 12, 10),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant, width: 0.5))),
              child: Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text.rich(
                        TextSpan(children: [
                          if (Watchlist.instance.watched(deal))
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Padding(
                                padding: const EdgeInsetsDirectional.only(end: 4),
                                child: Icon(Icons.notifications_active_rounded,
                                    size: 16, color: cs.primary, semanticLabel: 'במעקב'),
                              ),
                            ),
                          TextSpan(text: deal.isComplex ? deal.desc : dealName(deal, query)),
                          if (!deal.isComplex && deal.items.length > 1)
                            TextSpan(text: ' ועוד\u00A0${deal.items.length - 1}', style: small),
                        ]),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodyLarge,
                      ),
                      if (!deal.isComplex)
                        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
                          Text(offerText(deal), style: display(context, 18, weight: FontWeight.w700).copyWith(height: 1.3)),
                          Text(regular,
                              semanticsLabel: 'במקום $regular',
                              style: small?.copyWith(decoration: TextDecoration.lineThrough)),
                        ]),
                      if (perUnit && pu != null && it.promoPU != null) Text('${nis(it.promoPU!)} $pu', style: small),
                      // never cut: a price without its condition would mislead
                      if (more.isNotEmpty)
                        Text(more, style: small?.copyWith(color: deal.isComplex ? null : cs.primary)),
                    ],
                  ),
                ),
                if (onAdd != null) ...[
                  const SizedBox(width: 8),
                  _AddButton(deal: deal, onAdd: onAdd!),
                ],
              ]),
            ),
          ),
        ]),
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
          // looks 36, but always takes a 48 tap target
          visualDensity: VisualDensity.standard,
          style: IconButton.styleFrom(
            minimumSize: const Size(36, 36),
            tapTargetSize: MaterialTapTargetSize.padded,
            backgroundColor: on ? null : cs.surfaceContainerHigh,
            foregroundColor: cs.onSurface,
            disabledForegroundColor: saveGreen(context),
          ),
          icon: AnimatedSwitcher(
            duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 180),
            child: Icon(on ? Icons.check_rounded : Icons.add_rounded, key: ValueKey(on), size: 20),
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
              ProductImage(
                code: deal.best.code,
                size: sheetPhoto(ctx),
                large: true,
                zoom: deal.best.title,
                fallback: CategoryTile.forDeal(deal, size: sheetPhoto(ctx)),
              ),
              const SizedBox(width: 14),
              Expanded(child: Text(deal.desc, style: display(ctx, 22, weight: FontWeight.w700))),
            ]),
            const SizedBox(height: 10),
            Text(
              [
                if (isNew(deal, DateTime.now())) 'חדש היום',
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
          title: Text(item.title),
          subtitle: Text('${lines.join('\n')}\n${item.code}', style: tt.bodySmall),
          isThreeLine: true,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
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
                sl.addItem(item.name, code: item.code, qty: deal.buyQty > 1 ? deal.buyQty.round() : 1);
              },
            ),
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
    if (line != null) return d.items.length > 1 ? '${it.title}: $line' : line;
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
