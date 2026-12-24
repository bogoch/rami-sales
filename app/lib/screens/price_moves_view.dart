import 'package:flutter/material.dart';

import '../catalog.dart';
import '../category_style.dart';
import '../logic.dart';
import '../models.dart';
import '../price_moves.dart';
import '../product_image.dart';
import '../shopping.dart';
import '../ui.dart';
import '../watch.dart';

/// "מה זז השבוע": the week's shelf price changes, the family's own products first.
class PriceMovesView extends StatelessWidget {
  final List<PriceMove> moves;
  final DateTime? asOf;
  final int suspicious;
  final bool filtered; // a search or "רק במבצע" narrowed the list
  final Map<String, Deal> dealsById;
  final Set<String> skipTags;
  final Set<String> drawn;
  final void Function(Product) onTap;
  const PriceMovesView(
      {super.key,
      required this.moves,
      required this.asOf,
      required this.suspicious,
      required this.filtered,
      required this.dealsById,
      required this.skipTags,
      required this.drawn,
      required this.onTap});

  /// Bought, on the list, a regular product or followed.
  static Set<String> _ours() {
    final sl = ShoppingList.instance;
    return {
      ...sl.boughtCodes,
      for (final i in sl.items)
        if (i.code != null) i.code!,
      for (final s in sl.staples)
        if (s.code != null) s.code!,
      for (final w in Watchlist.instance.items)
        if (w.type == 'product') w.value,
    };
  }

  Widget _empty(BuildContext context, String title, String hint) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(title, style: tt.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(hint, textAlign: TextAlign.center, style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (asOf == null) {
      return _empty(context, 'עוד אין שבוע של מחירים', 'אחרי כמה ימים יופיע כאן מה הוזל ומה התייקר.');
    }
    if (moves.isEmpty) {
      return filtered
          ? _empty(context, 'אין שינוי מחיר שמתאים', 'נסו בלי החיפוש או הסינון.')
          : _empty(context, 'המחירים לא זזו השבוע', '${suspicious == 0 ? 'אף' : 'חוץ ממה שנראה כטעות בקובץ, אף'} מחיר רגיל לא השתנה ב־2% או יותר.');
    }
    return ListenableBuilder(
      listenable: Listenable.merge([ShoppingList.instance, Watchlist.instance]),
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        final tt = Theme.of(context).textTheme;
        final ours = _ours();
        final mine = [for (final m in moves) if (ours.contains(m.product.code)) m];
        final rest = [for (final m in moves) if (!ours.contains(m.product.code)) m];
        // section titles are strings, rows are moves
        final items = <Object>[
          if (mine.isNotEmpty) ...['המוצרים שלכם', ...mine],
          if (rest.any((m) => m.down)) ...['הוזלו', ...rest.where((m) => m.down)],
          if (rest.any((m) => !m.down)) ...['התייקרו', ...rest.where((m) => !m.down)],
        ];
        return ListView.builder(
          physics: kScrollPhysics,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: items.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) return _Headline(moves: moves, asOf: asOf!);
            if (i == items.length + 1) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(
                  'מחיר רגיל בלבד (לא מבצעים), שינוי של 2% ומעלה.'
                  '${suspicious == 0 ? '' : suspicious == 1 ? ' שינוי חריג אחד לא מוצג, כנראה טעות בקובץ.' : ' $suspicious שינויים חריגים לא מוצגים, כנראה טעות בקובץ.'}',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              );
            }
            final item = items[i - 1];
            if (item is String) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Semantics(
                  header: true,
                  child: Text(item, style: tt.titleSmall?.copyWith(color: cs.onSurfaceVariant)),
                ),
              );
            }
            final m = item as PriceMove;
            final ep = effectivePrice(m.product, dealsById, skipTags: skipTags);
            return _MoveRow(
              key: ValueKey(m.product.code),
              move: m,
              dealPrice: ep.item == null ? null : ep.price,
              drawn: drawn,
              onTap: () => onTap(m.product),
            );
          },
        );
      },
    );
  }
}

/// The week in one sentence.
class _Headline extends StatelessWidget {
  final List<PriceMove> moves;
  final DateTime asOf;
  const _Headline({required this.moves, required this.asOf});

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final down = moves.where((m) => m.down).length, up = moves.length - down;
    // an old saved copy: "this week" would be untrue
    final when = calendarDays(asOf, DateTime.now()) > 2 ? 'בשבוע שעד ${asOf.day}.${asOf.month}' : 'השבוע';
    TextSpan part(String text, Color color) => TextSpan(text: text, style: TextStyle(color: color));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Text.rich(
        TextSpan(children: [
          if (down > 0) part(movedCount(down, down: true), saveGreen(context)),
          if (down > 0 && up > 0) TextSpan(text: up == 1 ? ' ו' : ' ו־'),
          // the second half doesn't repeat "מוצרים"
          if (up > 0)
            part(down == 0 ? movedCount(up, down: false) : up == 1 ? 'אחד התייקר' : '$up התייקרו', riseRed(context)),
          TextSpan(text: ' $when'),
        ]),
        style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.25),
      ),
    );
  }
}

class _MoveRow extends StatelessWidget {
  final PriceMove move;
  final double? dealPrice; // on promotion now: say so, the row itself is about the shelf price
  final Set<String> drawn;
  final VoidCallback onTap;
  const _MoveRow({super.key, required this.move, required this.dealPrice, required this.drawn, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final p = move.product;
    final color = move.down ? saveGreen(context) : riseRed(context);
    final since = '${move.since.day}.${move.since.month}';
    final roomy = roomyRow(context, need: 300);
    final c = p.cats.isEmpty ? null : p.cats.first;
    final muted = tt.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    const figures = [FontFeature.tabularFigures()];

    final line = ExcludeSemantics(
      child: _Sparkline(move: move, color: color, drawn: drawn),
    );
    final pct = Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(move.down ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
          size: MediaQuery.textScalerOf(context).scale(14), color: color),
      const SizedBox(width: 2),
      Text(pctText(move.pct),
          style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: figures)),
    ]);
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: tt.bodyLarge),
      const SizedBox(height: 2),
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
        Text(nis(move.from), style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant, fontFeatures: figures)),
        // mirrors in Hebrew, so it points from the old price to the new one
        Icon(Icons.arrow_forward_rounded, size: 14, color: cs.onSurfaceVariant),
        Text(nis(move.to), style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700, fontFeatures: figures)),
      ]),
      Text('מ־$since${p.weighted ? ' · לק״ג' : ''}${dealPrice == null ? '' : ' · במבצע ${nis(dealPrice!)}'}', style: muted),
    ]);

    return Semantics(
      button: true,
      onTap: onTap,
      label: '${p.title}. ${move.down ? 'הוזל' : 'התייקר'} ב־${pctText(move.pct)}, מ־${nis(move.from)} '
          'ל־${nis(move.to)}${p.weighted ? ' לק״ג' : ''}, מ־$since'
          '${dealPrice == null ? '' : '. במבצע ${nis(dealPrice!)}'}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: roomy
              ? Row(children: [
                  ProductImage(
                    code: p.code,
                    size: 56,
                    fallback:
                        CategoryTile(icon: CategoryStyles.iconOfCat(c), color: CategoryStyles.colorOfCat(c), size: 56),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: text),
                  const SizedBox(width: 12),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    line,
                    const SizedBox(height: 6),
                    pct,
                  ]),
                ])
              // large text on a narrow phone: the words get the width, the line and the change go under them
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  text,
                  const SizedBox(height: 6),
                  Row(children: [pct, const SizedBox(width: 12), line]),
                ]),
        ),
      ),
    );
  }
}

/// The shelf price over the history's days as a step line, oldest on the right like the price graph.
/// Draws itself the first time its product is shown.
class _Sparkline extends StatefulWidget {
  final PriceMove move;
  final Color color;
  final Set<String> drawn;
  const _Sparkline({required this.move, required this.color, required this.drawn});

  @override
  State<_Sparkline> createState() => _SparklineState();
}

class _SparklineState extends State<_Sparkline> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      widget.drawn.add(widget.move.product.code);
      _c.value = 1;
    } else if (!_started) {
      widget.drawn.add(widget.move.product.code) ? _c.forward() : _c.value = 1;
    }
    _started = true;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: const Size(64, 28),
        painter: _SparkPainter(widget.move, widget.color, CurvedAnimation(parent: _c, curve: Curves.easeOutCubic)),
      );
}

class _SparkPainter extends CustomPainter {
  final PriceMove move;
  final Color color;
  final Animation<double> t;
  _SparkPainter(this.move, this.color, this.t) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    final s = move.series, days = move.days;
    final first = s.indexWhere((v) => v != null);
    if (first < 0 || days.length < 2) return;
    final vals = s.whereType<double>();
    var lo = vals.reduce((a, b) => a < b ? a : b), hi = vals.reduce((a, b) => a > b ? a : b);
    // a span of at least a quarter of the price, so a small change doesn't look like a cliff
    final span = hi - lo < hi * 0.25 ? hi * 0.25 : hi - lo;
    final mid = (hi + lo) / 2;
    const r = 3.0; // the dot's radius, kept inside the box
    final total = calendarDays(days.first, days.last);
    double x(int d) => size.width - r - (size.width - 2 * r) * calendarDays(days.first, days[d]) / total;
    double y(double v) => size.height / 2 - (v - mid) / span * (size.height - 2 * r);
    var last = s[first]!;
    final path = Path()..moveTo(x(first), y(last));
    for (var d = first + 1; d < days.length; d++) {
      final v = s[d] ?? last;
      path
        ..lineTo(x(d), y(last))
        ..lineTo(x(d), y(v));
      last = v;
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    for (final m in path.computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * t.value), paint);
    }
    if (t.value >= 1) canvas.drawCircle(Offset(x(days.length - 1), y(last)), r, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => old.move != move || old.color != color;
}
