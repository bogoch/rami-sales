import 'package:flutter/material.dart';

import 'history.dart';
import 'logic.dart';
import 'ui.dart';

/// 30-day step chart: what the product cost each day (deal included) and, dashed, the regular price.
/// Touch and drag to read a day's price.
class PriceChart extends StatefulWidget {
  final ProductHistory history;
  const PriceChart({super.key, required this.history});

  @override
  State<PriceChart> createState() => _PriceChartState();
}

class _PriceChartState extends State<PriceChart> {
  int? _hover;

  void _pick(Offset local, double width) {
    final n = widget.history.days.length;
    if (n == 0) return;
    // RTL: the newest day is on the left, like the rest of the app reads (start = right = oldest)
    final frac = 1 - (local.dx / width).clamp(0.0, 1.0);
    final d = (frac * (n - 1)).round();
    if (d != _hover) {
      Haptics.select();
      setState(() => _hover = d);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final h = widget.history;
    final hv = _hover;
    final eff = hv == null ? null : h.effective[hv];
    final reg = hv == null ? null : h.regular[hv];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: MediaQuery.textScalerOf(context).scale(11) * 2,
        width: double.infinity,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: hv == null || eff == null
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                _legend(cs.primary, 'מחיר בפועל', dashed: false),
                const SizedBox(width: 14),
                _legend(cs.outline, 'מחיר רגיל', dashed: true),
              ])
            : Text(
                '${h.days[hv].day}.${h.days[hv].month} · ${nis(eff)}'
                '${reg != null && reg - eff > 0.005 ? ' (רגיל ${nis(reg)})' : ''}',
                style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
        ),
      ),
      const SizedBox(height: 6),
      LayoutBuilder(builder: (context, c) {
        // the drawing itself says nothing to a screen reader
        return Semantics(
         label: 'גרף המחיר ב־${h.days.length} הימים האחרונים',
         child: GestureDetector(
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onTapDown: (e) => _pick(e.localPosition, c.maxWidth),
          onHorizontalDragUpdate: (e) => _pick(e.localPosition, c.maxWidth),
          onTapUp: (_) => Future.delayed(const Duration(seconds: 2), () {
            if (mounted) setState(() => _hover = null);
          }),
          onHorizontalDragEnd: (_) => setState(() => _hover = null),
          child: CustomPaint(
            size: Size(c.maxWidth, 110),
            painter: _ChartPainter(
              h,
              hover: hv,
              line: cs.primary,
              regular: cs.outline,
              grid: cs.outlineVariant,
              surface: Theme.of(context).bottomSheetTheme.backgroundColor ?? cs.surfaceContainerLow,
              label: tt.bodySmall!.copyWith(color: cs.onSurfaceVariant, fontSize: 11),
            ),
          ),
         ),
        );
      }),
      const SizedBox(height: 4),
      Row(children: [
        Text('${h.days.first.day}.${h.days.first.month}', style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        const Spacer(),
        Text('היום', style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
      ]),
    ]);
  }

  Widget _legend(Color color, String text, {required bool dashed}) => Row(mainAxisSize: MainAxisSize.min, children: [
        CustomPaint(size: const Size(16, 8), painter: _LegendPainter(color, dashed)),
        const SizedBox(width: 6),
        Text(text, style: Theme.of(context).textTheme.bodySmall),
      ]);
}

class _LegendPainter extends CustomPainter {
  final Color color;
  final bool dashed;
  _LegendPainter(this.color, this.dashed);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    if (dashed) {
      for (double x = 0; x < size.width; x += 6) {
        canvas.drawLine(Offset(x, y), Offset((x + 3).clamp(0, size.width), y), p);
      }
    } else {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant _LegendPainter old) => old.color != color;
}

class _ChartPainter extends CustomPainter {
  final ProductHistory h;
  final int? hover;
  final Color line, regular, grid, surface;
  final TextStyle label;
  _ChartPainter(this.h,
      {required this.hover,
      required this.line,
      required this.regular,
      required this.grid,
      required this.surface,
      required this.label});

  @override
  void paint(Canvas canvas, Size size) {
    final n = h.days.length;
    final vals = [...h.effective, ...h.regular].whereType<double>();
    if (n == 0 || vals.isEmpty) return;
    var lo = vals.reduce((a, b) => a < b ? a : b), hi = vals.reduce((a, b) => a > b ? a : b);
    if (hi - lo < 0.01) {
      lo -= 1;
      hi += 1;
    }
    final pad = (hi - lo) * 0.15;
    lo = (lo - pad).clamp(0, double.infinity);
    hi += pad;
    const labelW = 0.0;
    final w = size.width - labelW, ht = size.height;
    // RTL time axis: oldest day on the right, today on the left
    double x(int d) => n == 1 ? w / 2 : w - d * w / (n - 1);
    double y(double v) => ht - (v - lo) / (hi - lo) * ht;

    // recessive grid: min and max reference lines with their values
    final gp = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final lowest = h.lowest, highest = h.highest;
    for (final v in {if (highest != null) highest, if (lowest != null) lowest}) {
      canvas.drawLine(Offset(0, y(v)), Offset(w, y(v)), gp);
      final tp = TextPainter(text: TextSpan(text: '${nis(v)}', style: label), textDirection: TextDirection.ltr)
        ..layout();
      final ty = (y(v) - tp.height - 1).clamp(0.0, ht - tp.height);
      tp.paint(canvas, Offset(w - tp.width, ty));
    }

    Path step(List<double?> s) {
      final p = Path();
      var open = false;
      for (var d = 0; d < n; d++) {
        final v = s[d];
        if (v == null) {
          open = false;
          continue;
        }
        if (!open) {
          p.moveTo(x(d), y(v));
          open = true;
        } else {
          p.lineTo(x(d), y(s[d - 1]!));
          p.lineTo(x(d), y(v));
        }
      }
      return p;
    }

    // regular price, dashed
    final rp = Paint()
      ..color = regular
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final metric in step(h.regular).computeMetrics()) {
      for (double t = 0; t < metric.length; t += 7) {
        canvas.drawPath(metric.extractPath(t, (t + 4).clamp(0, metric.length)), rp);
      }
    }
    // what it cost that day
    canvas.drawPath(
        step(h.effective),
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round);
    // today's point
    final last = h.effective.lastIndexWhere((v) => v != null);
    if (last >= 0) {
      final c = Offset(x(last), y(h.effective[last]!));
      canvas.drawCircle(c, 6, Paint()..color = surface);
      canvas.drawCircle(c, 4, Paint()..color = line);
    }
    // crosshair
    final hv = hover;
    if (hv != null && h.effective[hv] != null) {
      canvas.drawLine(Offset(x(hv), 0), Offset(x(hv), ht), Paint()..color = regular.withValues(alpha: 0.6));
      final c = Offset(x(hv), y(h.effective[hv]!));
      canvas.drawCircle(c, 6, Paint()..color = surface);
      canvas.drawCircle(c, 4, Paint()..color = line);
    }
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => old.h != h || old.hover != hover || old.line != line;
}
