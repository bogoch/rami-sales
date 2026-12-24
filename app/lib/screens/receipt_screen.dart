import 'dart:math';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../budget.dart';
import '../logic.dart';
import '../shopping.dart';
import '../ui.dart';

const _weekdays = ['שני', 'שלישי', 'רביעי', 'חמישי', 'שישי', 'שבת', 'ראשון'];

/// Milliseconds the page takes to cover the list.
const _fadeIn = 220;

String _two(int n) => '$n'.padLeft(2, '0');

String _count(int n) => n == 1 ? 'פריט אחד' : '$n פריטים';

/// The end of a shop: the receipt comes out of the bar at the bottom, line after line. [unsaved]: nothing had a
/// price and no sum was typed, so the trip isn't in the budget. True when the person took the finish back
/// ([onUndo] has run by then).
Future<bool> showNewReceipt(BuildContext context,
        {required Trip trip, required String storeName, required VoidCallback onUndo, bool unsaved = false}) async =>
    await Navigator.of(context).push(PageRouteBuilder<bool>(
      transitionDuration: const Duration(milliseconds: _fadeIn),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, __, ___) => ReceiptScreen(trip: trip, storeName: storeName, onUndo: onUndo, unsaved: unsaved),
      transitionsBuilder: (_, anim, __, child) => FadeTransition(opacity: anim, child: child),
    )) ??
    false;

/// The receipt of a trip from the history: already printed, read from its top. The store isn't kept with a trip,
/// so it isn't named.
void showOldReceipt(BuildContext context, Trip trip) {
  Haptics.select();
  Navigator.of(context).push(FluidRoute<void>(builder: (_) => ReceiptScreen(trip: trip)));
}

/// The savings milestone that [trip] passed, counting the trips up to it.
int? milestoneOf(Trip trip, List<Trip> trips) {
  final before = trips.where((t) => t.at.isBefore(trip.at)).fold(0.0, (a, t) => a + t.saved);
  return crossedMilestone(before, before + trip.saved);
}

/// A few lines for WhatsApp; the products themselves would make it a wall of text.
String receiptText(Trip t, {String? storeName}) => [
      'קנינו ברמי לוי${storeName == null ? '' : ' $storeName'} · ${t.at.day}.${t.at.month}',
      '${_count(t.items)}${t.paid != null ? ', שילמנו ${nis(t.paid!)}' : t.total > 0 ? ', בערך ${nis(t.total)}' : ''}',
      if (t.saved >= 1) 'חסכנו ${nis(t.saved)} במבצעים',
    ].join('\n');

class ReceiptScreen extends StatefulWidget {
  final Trip trip;
  final String? storeName;
  /// Only right after finishing: takes the finish back. Its presence also makes the receipt print itself.
  final VoidCallback? onUndo;
  final bool unsaved;
  const ReceiptScreen({super.key, required this.trip, this.storeName, this.onUndo, this.unsaved = false});

  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> with SingleTickerProviderStateMixin {
  Trip get t => widget.trip;
  bool get _fresh => widget.onUndo != null;

  // One clock for the whole moment, in milliseconds: the paper feeds out, tears off, and the sums settle.
  // It starts once the page has faded in over the old list. More lines feed faster, so 80 take no longer than 12.
  late final double _fedAt = _fadeIn + min(1000, 560 + 40.0 * t.lines.length);
  late final double _length = _fedAt + 460;
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Duration(milliseconds: _length.round()));
  late final Animation<double> _feed = CurvedAnimation(
      parent: _c, curve: Interval(_fadeIn / _length, _fedAt / _length, curve: _LineFeed(min(t.lines.length + 5, 16))));
  late final Animation<double> _tear = _phase(_fedAt, 300, const Cubic(0.23, 1, 0.32, 1));
  late final Animation<double> _sums = _phase(_fedAt - 120, 440, Curves.easeOutCubic);
  late final Animation<double> _stamp = _phase(_fedAt + 270, 190, Curves.easeInCubic);

  late final int? _milestone = milestoneOf(t, Budget.instance.trips);
  bool _started = false, _torn = false;

  Animation<double> _phase(double from, double length, Curve curve) => CurvedAnimation(
      parent: _c, curve: Interval(from / _length, min(1, (from + length) / _length), curve: curve));

  @override
  void initState() {
    super.initState();
    if (!_fresh) return;
    // one tick, when the last thing lands
    final lands = (_milestone == null ? _fedAt : _length) / _length;
    _c.addListener(() {
      if (_torn || _c.value < lands) return;
      _torn = true;
      Haptics.commit();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!_fresh || reduceMotion(context) || MediaQuery.accessibleNavigationOf(context)) {
      _torn = true;
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// A touch brings the end at once.
  void _skip() {
    if (_c.value < 1) _c.animateTo(1, duration: const Duration(milliseconds: 160));
  }

  void _undo() {
    Haptics.commit();
    widget.onUndo!();
    Navigator.of(context).pop(true);
  }

  void _share() {
    Haptics.commit();
    launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(receiptText(t, storeName: widget.storeName))}'),
        mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final paper = RepaintBoundary(
      child: _Paper(
        trip: t,
        storeName: widget.storeName,
        unsaved: widget.unsaved,
        budget: _fresh && !widget.unsaved,
        milestone: _milestone,
        sums: _sums,
        stamp: _stamp,
      ),
    );
    // messages of the screens below (the partner's news) stay there: here they would cover the undo
    return ScaffoldMessenger(
      child: Scaffold(
        body: Column(children: [
          SizedBox(height: MediaQuery.paddingOf(context).top), // a long receipt doesn't run behind the clock
          Expanded(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => _skip(),
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  // a new receipt rests at its end, where the sums are; an old one is read from the top
                  reverse: _fresh,
                  physics: kScrollPhysics,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight, minWidth: box.maxWidth),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20, 20, 20, 24),
                      child: AnimatedBuilder(
                        animation: _c,
                        // comes up from behind the bar; once torn off it drifts to a little above the middle when it is short
                        builder: (_, child) => Align(
                          alignment: Alignment(0, 1 - 1.25 * _tear.value),
                          child: Transform.translate(
                            offset: Offset(0, 24 * (1 - _tear.value)),
                            child: FractionalTranslation(translation: Offset(0, 1 - _feed.value), child: child),
                          ),
                        ),
                        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 400), child: paper),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          _bar(context),
        ]),
      ),
    );
  }

  Widget _bar(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const size = Size(0, 52);
    final share = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: size, padding: const EdgeInsets.symmetric(horizontal: 12)),
      icon: const Icon(Icons.send_rounded, size: 20),
      label: const FittedBox(fit: BoxFit.scaleDown, child: Text('שלחו בוואטסאפ')),
      onPressed: _share,
    );
    final close = FilledButton.tonal(
      style: FilledButton.styleFrom(minimumSize: size),
      onPressed: () => Navigator.of(context).pop(),
      child: const Text('סגירה'),
    );
    return Material(
      color: cs.surface,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        // the slot the paper comes out of, gone once it is torn off
        if (_fresh)
          FadeTransition(
            opacity: ReverseAnimation(_tear),
            child: Container(
              height: 5,
              margin: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: cs.onSurface, borderRadius: BorderRadius.circular(3)),
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (roomyRow(context))
                Row(children: [Expanded(child: share), const SizedBox(width: 10), Expanded(child: close)])
              else ...[close, const SizedBox(height: 4), share],
              if (_fresh)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: cs.onSurfaceVariant),
                  onPressed: _undo,
                  child: const Text('עוד לא סיימנו, להחזיר לעגלה', textAlign: TextAlign.center),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Moves on in small steps, like a till printer: a line, a breath, a line.
class _LineFeed extends Curve {
  final int lines;
  const _LineFeed(this.lines);

  @override
  double transformInternal(double t) {
    final x = t * lines, line = x.floorToDouble();
    final stepped = (line + Curves.easeInOutCubic.transform(x - line)) / lines;
    return t * 0.35 + stepped * 0.65;
  }
}

/// Paper cut by a till's teeth at both ends.
class TornPaper extends ShapeBorder {
  final BorderSide side;
  const TornPaper({this.side = BorderSide.none});

  static const _tooth = 11.0, depth = 6.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final n = max(1, (rect.width / _tooth).round()), w = rect.width / n;
    final path = Path()..moveTo(rect.left, rect.top + depth);
    for (var i = 0; i < n; i++) {
      path
        ..lineTo(rect.left + (i + 0.5) * w, rect.top)
        ..lineTo(rect.left + (i + 1) * w, rect.top + depth);
    }
    path.lineTo(rect.right, rect.bottom - depth);
    for (var i = n; i > 0; i--) {
      path
        ..lineTo(rect.left + (i - 0.5) * w, rect.bottom)
        ..lineTo(rect.left + (i - 1) * w, rect.bottom - depth);
    }
    return path..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style != BorderStyle.none) canvas.drawPath(getOuterPath(rect), side.toPaint());
  }

  @override
  ShapeBorder scale(double t) => TornPaper(side: side.scale(t));
}

class _Paper extends StatelessWidget {
  final Trip trip;
  final String? storeName;
  final bool unsaved, budget;
  final int? milestone;
  final Animation<double> sums, stamp;
  const _Paper(
      {required this.trip,
      required this.storeName,
      required this.unsaved,
      required this.budget,
      required this.milestone,
      required this.sums,
      required this.stamp});

  @override
  Widget build(BuildContext context) {
    final t = trip;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant);
    final unpriced = t.lines.where((l) => l.cost == null).length;
    final at = t.at;
    final hc = MediaQuery.highContrastOf(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: receiptPaper(context),
        shape: TornPaper(side: hc ? BorderSide(color: cs.outline) : BorderSide.none),
        shadows: [
          BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.35 : 0.05), blurRadius: 2, offset: const Offset(0, 1)),
          BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.35 : 0.10), blurRadius: 24, offset: const Offset(0, 10)),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 30, 22, 32),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('הקבלה שלנו', textAlign: TextAlign.center, style: muted),
          const SizedBox(height: 4),
          Semantics(
            header: true,
            child: Text('רמי לוי${storeName == null ? '' : ' $storeName'}',
                textAlign: TextAlign.center, style: display(context, 24)),
          ),
          const SizedBox(height: 6),
          Text(
            'יום ${_weekdays[at.weekday - 1]} · ${at.day}.${at.month}.${at.year} · ${_two(at.hour)}:${_two(at.minute)}',
            textAlign: TextAlign.center,
            style: muted?.copyWith(fontFeatures: _tabular),
          ),
          const _Perforation(),
          for (final l in t.lines) _Line(l),
          if (t.items > t.lines.length)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(t.lines.isEmpty ? _count(t.items) : 'ועוד ${_count(t.items - t.lines.length)}', style: muted),
            ),
          const _Perforation(),
          if (unsaved)
            Text('לא היה מחיר לפריטים, אז הקנייה לא נשמרה בתקציב', textAlign: TextAlign.center, style: muted)
          else ...[
            if (t.paid case final paid?) ...[
              _Sum('שילמתם בקופה', paid, big: true),
              if (t.total > 0) _Sum('לפי המחירים באפליקציה', t.total),
            ] else
              _Sum('סה״כ בערך', t.total, big: true),
            if (unpriced > 0 && t.total > 0 && t.items == t.lines.length)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(unpriced == 1 ? 'פריט אחד בלי מחיר לא נספר' : '$unpriced פריטים בלי מחיר לא נספרו',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ),
            // the same floor as the message it replaces: a few agorot aren't news
            if (t.saved >= 1) ...[
              const SizedBox(height: 26),
              _Saved(t.saved, sums, estimated: t.paid != null),
            ],
            if (milestone case final m?) ...[
              const SizedBox(height: 18),
              Center(child: _Stamp(m, stamp)),
            ],
            if (Budget.instance.monthly case final monthly? when budget) ...[
              const SizedBox(height: 10),
              const _Perforation(),
              _BudgetBar(monthly: monthly, spent: Budget.instance.spent(at), trip: t.spend, grow: sums),
            ],
          ],
        ]),
      ),
    );
  }
}

const _tabular = [FontFeature.tabularFigures()];

/// A dashed rule across the paper.
class _Perforation extends StatelessWidget {
  const _Perforation();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: CustomPaint(
          size: const Size(double.infinity, 1),
          painter: _Dashes(Theme.of(context).colorScheme.outline, dash: 5, gap: 4, thick: 1),
        ),
      );
}

class _Dashes extends CustomPainter {
  final Color color;
  final double dash, gap, thick;
  /// How far down the box, 0 to 1.
  final double at;
  const _Dashes(this.color, {required this.dash, required this.gap, required this.thick, this.at = 0.5});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = thick
      ..strokeCap = dash == 0 ? StrokeCap.round : StrokeCap.butt;
    final y = size.height * at, room = size.width - dash - thick;
    if (room < 0) return;
    // the last one ends exactly at the edge
    final n = max(1, (room / (dash + gap)).round()), step = room / n;
    for (var k = 0; k <= n; k++) {
      final x = thick / 2 + k * step;
      canvas.drawLine(Offset(x, y), Offset(x + max(dash, 0.01), y), p);
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => old.color != color;
}

/// Name, quantity, a row of dots, and what the line cost. Text only, as print is: the photos are in the trip sheet.
class _Line extends StatelessWidget {
  final TripLine line;
  const _Line(this.line);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodyLarge!.copyWith(height: 1.3, letterSpacing: 0);
    final roomy = roomyRow(context);
    final l = line;
    final name = Text.rich(
      TextSpan(children: [
        TextSpan(text: l.title),
        if (l.kg != null || l.qty > 1)
          TextSpan(
              text: '  ${l.kg != null ? kgText(l.kg!) : '\u2066×${l.qty}\u2069'}', style: TextStyle(color: cs.onSurfaceVariant)),
      ]),
      maxLines: roomy ? 2 : 3,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final cost = l.cost == null
        ? Text('בלי מחיר', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant))
        : Text(nis(l.cost!), style: style.copyWith(fontFeatures: _tabular));
    final dots = Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: CustomPaint(
          painter: _Dashes(cs.outline, dash: 0, gap: 5, thick: 1.4, at: 0.74),
          // an empty line of the same text, so the dots stand on the line the words stand on
          child: ExcludeSemantics(child: Text('', style: style)),
        ),
      ),
    );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: roomy
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    // the name takes what the sum leaves, but for a few dots
                    child: LayoutBuilder(
                      builder: (context, box) => Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          ConstrainedBox(constraints: BoxConstraints(maxWidth: max(0, box.maxWidth - 28)), child: name),
                          dots,
                        ],
                      ),
                    ),
                  ),
                  cost,
                ],
              )
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                name,
                Row(children: [dots, cost]),
              ]),
      ),
    );
  }
}

class _Sum extends StatelessWidget {
  final String label;
  final double value;
  final bool big;
  const _Sum(this.label, this.value, {this.big = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final style = big
        ? display(context, 20)
        : tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        // the sum goes to a line of its own when large text leaves no room beside the label
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text(label, style: big ? style.copyWith(fontSize: 18, height: 1.3) : style),
            Text(nis(value), style: style.copyWith(fontFeatures: _tabular)),
          ],
        ),
      ),
    );
  }
}

/// What the deals saved, counting up.
class _Saved extends StatelessWidget {
  final double saved;
  final Animation<double> grow;
  /// The sum above is the till's, so say that this one isn't.
  final bool estimated;
  const _Saved(this.saved, this.grow, {required this.estimated});

  @override
  Widget build(BuildContext context) {
    final green = saveGreen(context);
    final by = estimated ? 'במבצעים, לפי המחירים באפליקציה' : 'במבצעים';
    final whole = money(saved) == money(saved.roundToDouble());
    return Semantics(
      label: 'חסכתם ${nis(saved)} $by',
      excludeSemantics: true,
      child: Column(children: [
        Text('חסכתם', style: TextStyle(fontSize: 17, height: 1.2, fontWeight: FontWeight.w600, color: green)),
        AnimatedBuilder(
          animation: grow,
          builder: (context, _) {
            final v = saved * grow.value;
            // the agorot stay on while it counts, so the number doesn't change its width
            final text = grow.value >= 1
                ? nis(saved)
                : whole
                    ? nis(v.floorToDouble())
                    : '${nis(v.floorToDouble())}.${_two(((v - v.floor()) * 100).floor())}';
            return FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(text, style: display(context, 60, color: green).copyWith(fontFeatures: _tabular)),
            );
          },
        ),
        Text(by, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.3, color: green)),
      ]),
    );
  }
}

/// A round sum of savings since the first trip, stamped on the paper by hand.
class _Stamp extends StatelessWidget {
  final int milestone;
  final Animation<double> press;
  const _Stamp(this.milestone, this.press);

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.primary;
    final sum = nis(milestone.toDouble());
    return Semantics(
      label: 'כל הכבוד! עברתם $sum של חיסכון מאז שהתחלתם',
      excludeSemantics: true,
      child: FadeTransition(
        opacity: press,
        child: ScaleTransition(
          scale: Tween(begin: 1.5, end: 1.0).animate(press),
          child: Transform.rotate(
            angle: 0.07,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                  border: Border.all(color: ink, width: 2.5), borderRadius: BorderRadius.circular(10)),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                decoration: BoxDecoration(border: Border.all(color: ink), borderRadius: BorderRadius.circular(6)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('כל הכבוד! עברתם $sum',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: ink, fontSize: 18, height: 1.25, fontWeight: FontWeight.w800)),
                  Text('של חיסכון מאז שהתחלתם',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: ink, fontSize: 13, height: 1.3, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The month's budget: what was spent before, and what this trip added. Past the budget the bar is all that was
/// spent, with a line where the budget ended and the rest in the error colour.
class _BudgetBar extends StatelessWidget {
  final double monthly, spent, trip;
  final Animation<double> grow;
  const _BudgetBar({required this.monthly, required this.spent, required this.trip, required this.grow});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final left = monthly - spent;
    final scale = max(monthly, spent), end = monthly / scale;
    final before = ((spent - trip) / scale).clamp(0.0, 1.0), now = spent / scale;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ExcludeSemantics(
        child: SizedBox(
          height: 16,
          child: Stack(alignment: Alignment.center, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: SizedBox(
                width: double.infinity, // the whole track, also where nothing is spent
                height: 10,
                child: ColoredBox(
                  color: cs.surfaceContainerHighest,
                  child: AnimatedBuilder(
                    animation: grow,
                    builder: (_, __) {
                      final shown = before + (now - before) * grow.value;
                      return Stack(children: [
                        // both start where the grey ends: red painted under it shows as a hairline
                        if (left < 0) _part(min(before, end), shown, cs.error),
                        _part(min(before, end), min(shown, end), cs.primary),
                        _part(0, min(before, end), cs.outline),
                      ]);
                    },
                  ),
                ),
              ),
            ),
            if (left < 0)
              Align(
                key: const ValueKey('budget line'),
                alignment: AlignmentDirectional(end * 2 - 1, 0),
                child: Container(
                  width: 6,
                  color: receiptPaper(context),
                  alignment: Alignment.center,
                  child: Container(width: 2, color: cs.onSurface),
                ),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        left >= 0 ? 'נשארו ${nis(left)} מתוך ${nis(monthly)} החודש' : 'חריגה של ${nis(-left)} מתקציב של ${nis(monthly)}',
        style: tt.bodyMedium?.copyWith(color: left < 0 ? cs.error : cs.onSurface),
      ),
    ]);
  }

  Widget _part(double from, double to, Color color) {
    final width = (to - from).clamp(0.0, 1.0);
    return FractionallySizedBox(
        // a box narrower than the track sits at [from] of it
        alignment: AlignmentDirectional(width < 1 ? from / (1 - width) * 2 - 1 : -1, 0),
        widthFactor: width,
        heightFactor: 1,
        child: ColoredBox(color: color),
      );
  }
}
