// Store mode's progress as a route: a segment per department, in the order the trip reaches them.
import 'package:flutter/material.dart';

import '../category_style.dart';
import '../ui.dart';

/// One department on the route and how much of it is in the cart.
typedef RouteStop = ({String dept, int done, int total});

/// The departments of [rows] (in route order), each once, where it is first reached. A product order that goes
/// back to a department doesn't give it a second segment. Pass every row of the trip, ticked or not, so that
/// segments never change places while shopping.
List<RouteStop> routeStops<T>(Iterable<T> rows,
    {required String Function(T) dept, required bool Function(T) done}) {
  final stops = <String, RouteStop>{};
  for (final r in rows) {
    final d = dept(r);
    final s = stops[d] ?? (dept: d, done: 0, total: 0);
    stops[d] = (dept: d, done: s.done + (done(r) ? 1 : 0), total: s.total + 1);
  }
  return [...stops.values];
}

const kRouteGap = 3.0;

/// Wide enough for the tick of a finished department.
const kRouteMinSegment = 16.0;

/// Segment widths by item count, none under [kRouteMinSegment]; equal ones when even those don't fit.
List<double> routeWidths(List<int> counts, double width) {
  if (counts.isEmpty) return const [];
  final room = width - kRouteGap * (counts.length - 1);
  final spare = room - kRouteMinSegment * counts.length;
  final sum = counts.fold(0, (a, b) => a + b);
  if (spare <= 0 || sum == 0) return List.filled(counts.length, (room / counts.length).clamp(0.0, width));
  return [for (final c in counts) kRouteMinSegment + spare * c / sum];
}

String _itemCount(int n) => n == 1 ? 'פריט אחד' : '$n פריטים';

/// The AppBar's bottom: the route, and one line on what comes next. Its height depends only on the text size,
/// never on the list, so ticking can't move the rows below.
class StoreRouteBar extends StatelessWidget implements PreferredSizeWidget {
  final List<RouteStop> stops;

  /// The department to pick from next and how many are left there; null when nothing is left to pick.
  final ({String dept, int left})? next;

  /// The line when [next] is null.
  final String rest;
  final double lineHeight;
  final int lines;

  const StoreRouteBar._(
      {required this.stops, required this.next, required this.rest, required this.lineHeight, required this.lines});

  factory StoreRouteBar(BuildContext context,
          {required List<RouteStop> stops, ({String dept, int left})? next, String rest = ''}) =>
      StoreRouteBar._(
        stops: stops,
        next: next,
        rest: rest,
        lineHeight: (MediaQuery.textScalerOf(context).scale(_fontSize) * _leading).ceilToDouble(),
        // large text on a narrow phone needs a second line for the count
        lines: roomyRow(context) ? 1 : 2,
      );

  static const _fontSize = 14.0, _leading = 1.4, _barHeight = 14.0, _top = 2.0, _between = 4.0, _bottom = 6.0;

  @override
  Size get preferredSize => Size.fromHeight(_top + _barHeight + _between + lineHeight * lines + _bottom);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final move = reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 300);
    final done = stops.fold(0, (a, s) => a + s.done), total = stops.fold(0, (a, s) => a + s.total);
    final bold = TextStyle(fontWeight: FontWeight.w700, color: cs.onSurface);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, _top, 16, _bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Semantics(
          label: total == 0 ? null : 'בעגלה $done מתוך $total',
          child: SizedBox(
            height: _barHeight,
            child: LayoutBuilder(builder: (context, c) {
              if (stops.isEmpty) {
                return Center(child: Container(height: 8, color: cs.surfaceContainerHigh));
              }
              final widths = routeWidths([for (final s in stops) s.total], c.maxWidth);
              var at = 0.0;
              final segments = <Widget>[];
              for (var i = 0; i < stops.length; i++) {
                final s = stops[i];
                segments.add(AnimatedPositionedDirectional(
                  key: ValueKey(s.dept),
                  duration: move,
                  curve: Curves.easeOutCubic,
                  start: at,
                  width: widths[i],
                  top: 0,
                  bottom: 0,
                  child: RouteSegment(color: CategoryStyles.group(s.dept).color, done: s.done, total: s.total),
                ));
                at += widths[i] + kRouteGap;
              }
              return Stack(children: segments);
            }),
          ),
        ),
        const SizedBox(height: _between),
        SizedBox(
          height: lineHeight * lines,
          child: Text.rich(
            next == null
                ? TextSpan(text: rest)
                : TextSpan(children: [
                    const TextSpan(text: 'הבא: '),
                    TextSpan(text: next!.dept, style: bold),
                    TextSpan(text: ' · ${_itemCount(next!.left)}'),
                  ]),
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: _fontSize, height: _leading, color: cs.onSurfaceVariant),
            strutStyle: const StrutStyle(fontSize: _fontSize, height: _leading, forceStrutHeight: true),
          ),
        ),
      ]),
    );
  }
}

/// One department: a thin track that fills from the reading start, and once full grows a little and is ticked.
class RouteSegment extends StatefulWidget {
  final Color color;
  final int done, total;
  const RouteSegment({super.key, required this.color, required this.done, required this.total});

  bool get complete => total > 0 && done >= total;

  @override
  State<RouteSegment> createState() => _RouteSegmentState();
}

class _RouteSegmentState extends State<RouteSegment> with SingleTickerProviderStateMixin {
  // a department already finished when the screen opens is just shown closed
  late final AnimationController _close = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 420), value: widget.complete ? 1 : 0);

  @override
  void didUpdateWidget(RouteSegment old) {
    super.didUpdateWidget(old);
    if (old.complete == widget.complete) return;
    if (reduceMotion(context)) {
      _close.value = widget.complete ? 1 : 0;
      if (widget.complete) Haptics.commit();
    } else if (widget.complete) {
      // felt as the tick lands, apart from the row's own tap; an undo meanwhile cancels it
      _close.forward().then((_) => Haptics.commit());
    } else {
      _close.reverse();
    }
  }

  @override
  void dispose() {
    _close.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: widget.total == 0 ? 0 : widget.done / widget.total),
        duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        builder: (context, fill, _) => CustomPaint(
          // on the dark background the unfilled part needs more of its colour to be seen
          painter: _SegmentPainter(widget.color, fill, _close, Directionality.of(context),
              Theme.of(context).brightness == Brightness.dark ? 0.4 : 0.24),
        ),
      );
}

class _SegmentPainter extends CustomPainter {
  final Color color;
  final double fill;
  final Animation<double> close;
  final TextDirection direction;
  final double trackAlpha;
  _SegmentPainter(this.color, this.fill, this.close, this.direction, this.trackAlpha) : super(repaint: close);

  @override
  void paint(Canvas canvas, Size size) {
    final closed = Curves.easeOutCubic.transform(close.value);
    final h = 8 + (size.height - 8) * closed;
    final track = RRect.fromRectAndRadius(
        Rect.fromLTWH(0, (size.height - h) / 2, size.width, h), Radius.circular(h / 2));
    canvas.save();
    canvas.clipRRect(track);
    canvas.drawRect(track.outerRect, Paint()..color = color.withValues(alpha: trackAlpha));
    final w = size.width * fill;
    final left = direction == TextDirection.rtl ? size.width - w : 0.0;
    canvas.drawRect(Rect.fromLTWH(left, 0, w, size.height), Paint()..color = color);
    canvas.restore();
    paintTick(canvas, Rect.fromCenter(center: size.center(Offset.zero), width: 9, height: 7),
        ((close.value - 0.35) / 0.65).clamp(0.0, 1.0), Colors.white, 1.8);
  }

  @override
  bool shouldRepaint(_SegmentPainter old) => old.color != color || old.fill != fill || old.direction != direction || old.trackAlpha != trackAlpha;
}

/// A check mark inside [box], drawn up to [progress] (0..1). Not mirrored in RTL, like the icon.
void paintTick(Canvas canvas, Rect box, double progress, Color color, double stroke) {
  if (progress <= 0) return;
  final path = Path()
    ..moveTo(box.left, box.top + box.height * 0.55)
    ..lineTo(box.left + box.width * 0.36, box.bottom)
    ..lineTo(box.right, box.top);
  final m = path.computeMetrics().first;
  canvas.drawPath(
      m.extractPath(0, m.length * progress),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round);
}

/// The done state's check: the circle settles in, then the mark draws itself.
class DrawnCheck extends StatelessWidget {
  final double size;
  const DrawnCheck({super.key, this.size = 64});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion(context) ? 1 : 0, end: 1),
      duration: const Duration(milliseconds: 450),
      builder: (_, t, __) => CustomPaint(size: Size.square(size), painter: DrawnCheckPainter(t, cs.primary, cs.onPrimary)),
    );
  }
}

class DrawnCheckPainter extends CustomPainter {
  final double t;
  final Color back, mark;
  DrawnCheckPainter(this.t, this.back, this.mark);

  @override
  void paint(Canvas canvas, Size size) {
    final grow = Curves.easeOutBack.transform((t / 0.6).clamp(0.0, 1.0));
    canvas.drawCircle(size.center(Offset.zero), size.width / 2 * (0.6 + 0.4 * grow),
        Paint()..color = back.withValues(alpha: (t * 4).clamp(0.0, 1.0)));
    paintTick(
        canvas,
        Rect.fromCenter(center: size.center(Offset.zero), width: size.width * 0.46, height: size.height * 0.34),
        Curves.easeOutCubic.transform(((t - 0.35) / 0.65).clamp(0.0, 1.0)),
        mark,
        size.width * 0.09);
  }

  @override
  bool shouldRepaint(DrawnCheckPainter old) => old.t != t || old.back != back || old.mark != mark;
}
