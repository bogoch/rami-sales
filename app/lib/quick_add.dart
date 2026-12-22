import 'package:flutter/material.dart';

import 'already_on_list.dart';
import 'catalog.dart';
import 'category_style.dart';
import 'product_image.dart';
import 'shopping.dart';
import 'ui.dart';

/// Adding products one after another (the open scanner, the add sheet in store mode): each one is answered with a
/// card in place, which can be taken back, instead of a message that covers the next one.

enum QuickTone {
  /// It is where it should be now.
  done,

  /// The same, for a product that wasn't on the list before.
  added,

  /// Nothing changed (in the cart already, taken back).
  same,

  /// Waits for an answer: stays until it gets one.
  offer,

  /// The barcode isn't a product here.
  miss,
}

class QuickAction {
  final String label;

  /// Does it, and returns the card to show instead.
  final Future<QuickResult> Function() run;
  const QuickAction(this.label, this.run);
}

/// What became of one product.
class QuickResult {
  final String name;
  final String? code;
  final String? price;
  final String status;

  /// A second line, when there is something worth knowing.
  final String? note;
  final QuickTone tone;

  /// Category of the picture's stand-in.
  final String? cat;

  /// What it adds to the running count: 1, 0, or −1 when it was taken back.
  final int count;

  /// For an offer the first one is the main answer.
  final List<QuickAction> actions;
  const QuickResult(
      {required this.name,
      required this.status,
      required this.tone,
      this.code,
      this.price,
      this.note,
      this.cat,
      this.count = 0,
      this.actions = const []});

  /// The card after it was taken back.
  QuickResult undone() => QuickResult(
      name: name, code: code, price: price, cat: cat, status: 'בוטל', tone: QuickTone.same, count: -count);
}

/// The cards on screen, newest first, and the running count.
class QuickLog extends ChangeNotifier {
  /// Only the newest card, the offers still waiting for an answer, and the last thing done while nothing was done
  /// since (its "בטל" must survive a misread); otherwise everything stays.
  final bool brief;
  QuickLog({this.brief = false});

  final results = <QuickResult>[];
  final _busy = <QuickResult>{};
  int count = 0;
  bool _closed = false;

  void add(QuickResult r) {
    final changed = r.tone != QuickTone.miss && r.tone != QuickTone.same;
    bool stays(QuickResult x) =>
        x.tone == QuickTone.offer || !changed && (x.tone == QuickTone.done || x.tone == QuickTone.added);
    results.removeWhere((x) =>
        (brief && !stays(x)) || (x.tone == QuickTone.offer && x.code != null && x.code == r.code));
    results.insert(0, r);
    count += r.count;
    _tell();
  }

  /// Runs a card's action once, and puts its answer in the same place.
  Future<void> run(QuickResult r, QuickAction action) async {
    if (!results.contains(r) || !_busy.add(r)) return;
    try {
      final next = await action.run();
      count += next.count;
      final k = results.indexOf(r);
      if (k >= 0) results[k] = next;
      _tell();
    } finally {
      _busy.remove(r);
    }
  }

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true; // an action may still be on its way
    super.dispose();
  }
}

/// Adds one to the list. [row] is where it is now, [grown] when it was already there, [undo] takes back this one only.
Future<({ListItem? row, Grown? grown, Future<void> Function() undo})> addOne(String name, {String? code}) async {
  final sl = ShoppingList.instance;
  final before = {for (final i in sl.items) i.id};
  final adding = sl.addItem(name, code: code);
  // the row is there already, only the saving goes on: looked up now, before another add can come between
  final fresh = sl.items.where((x) => !x.done && !before.contains(x.id) && x.code == code).lastOrNull;
  final grown = await adding;
  if (grown != null) {
    final row = sl.items.where((x) => x.id == grown.id).firstOrNull;
    return (row: row, grown: grown, undo: () => sl.undoAdd(grown));
  }
  return (
    row: sl.items.where((x) => x.id == fresh?.id).firstOrNull ?? fresh,
    grown: null,
    undo: () async {
      // by id only: after a sync the partner's own row may stand for the same product, and that one stays
      final x = sl.items.where((x) => x.id == fresh?.id && !x.done).firstOrNull;
      if (x == null) return;
      x.kg != null ? await sl.remove(x.id) : await sl.setQty(x.id, x.qty - 1);
    }
  );
}

/// Puts a scanned product on the list, as a card.
Future<QuickResult> scanToList(Product p, {String? price, String? note}) async {
  final added = await addOne(p.name, code: p.code);
  final grown = added.grown;
  late final QuickResult r;
  return r = QuickResult(
    name: p.name,
    code: p.code,
    price: price,
    note: note,
    cat: p.cats.firstOrNull,
    status: grown == null ? 'נוסף' : alreadyOnListText(grown, weighted: p.weighted),
    tone: QuickTone.done,
    count: 1,
    actions: [
      QuickAction('בטל', () async {
        await added.undo();
        return r.undone();
      })
    ],
  );
}

/// A product scanned again while the camera is still open. The camera may just have lost sight of it for a moment, so
/// nothing changes without a tap.
QuickResult scannedAgain(Product p, {String? price}) {
  final row = ShoppingList.instance.items.where((x) => !x.done && x.code == p.code).firstOrNull;
  return QuickResult(
    name: p.name,
    code: p.code,
    price: price,
    cat: p.cats.firstOrNull,
    status: row == null ? 'לא ברשימה' : 'כבר ברשימה, ${amountText(row.qty, row.kg, weighted: p.weighted)}',
    tone: QuickTone.same,
    actions: [QuickAction(row == null ? 'הוסף' : 'עוד אחד', () => scanToList(p, price: price))],
  );
}

class QuickCard extends StatelessWidget {
  final QuickResult result;
  final void Function(QuickAction) onAction;
  const QuickCard({super.key, required this.result, required this.onAction});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final r = result;
    final offer = r.tone == QuickTone.offer;
    final roomy = roomyRow(context, need: 300);
    final beside = roomy && !offer && r.actions.length == 1;
    final (icon, color) = switch (r.tone) {
      QuickTone.done => (Icons.check_circle_rounded, saveGreen(context)),
      QuickTone.added => (Icons.add_circle_rounded, saveGreen(context)),
      QuickTone.same => (Icons.info_outline_rounded, cs.onSurfaceVariant),
      QuickTone.offer => (Icons.help_outline_rounded, cs.onSurface),
      QuickTone.miss => (Icons.search_off_rounded, riseRed(context)),
    };
    Widget text(QuickAction a) => TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: () => onAction(a),
        child: Text(a.label, textAlign: TextAlign.center));
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: cs.brightness == Brightness.dark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          if (roomy && r.tone != QuickTone.miss) ...[
            if (r.code != null) ProductImage(code: r.code!, size: 60, fallback: _tile(60)) else _tile(60),
            const SizedBox(width: 12),
          ],
          Expanded(
            // read out as it appears: the eyes are on the product
            child: Semantics(
              liveRegion: true,
              container: true,
              child: MergeSemantics(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text.rich(
                      TextSpan(children: [
                        WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                                padding: const EdgeInsetsDirectional.only(end: 4),
                                child: Icon(icon, size: 18, color: color))),
                        TextSpan(text: r.status, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
                        if (r.price != null) TextSpan(text: ' · ${r.price}'),
                      ]),
                      style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                  if (r.note != null) Text(r.note!, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ]),
              ),
            ),
          ),
          if (beside) text(r.actions.single),
        ]),
        if (offer) ...[
          const SizedBox(height: 10),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => onAction(r.actions.first),
            child: Text(r.actions.first.label, textAlign: TextAlign.center),
          ),
          for (final a in r.actions.skip(1)) text(a),
        ] else if (!beside && r.actions.isNotEmpty)
          Wrap(alignment: WrapAlignment.end, children: [for (final a in r.actions) text(a)]),
      ]),
    );
  }

  Widget _tile(double size) => CategoryTile(
      icon: CategoryStyles.iconOfCat(result.cat), color: CategoryStyles.colorOfCat(result.cat), size: size);
}

/// A new card comes up from the bottom edge.
class QuickRise extends StatelessWidget {
  final Widget child;
  const QuickRise({super.key, required this.child});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: reduceMotion(context) ? 1 : 0, end: 1),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        builder: (_, v, child) =>
            Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 16 * (1 - v)), child: child)),
        child: child,
      );
}
