import 'dart:math';

import 'package:flutter/material.dart';

import 'budget.dart';
import 'category_style.dart';
import 'catalog.dart';
import 'logic.dart';
import 'product_image.dart';
import 'ui.dart';

/// The budget sheet's pictures: the month's bar, the last months side by side and what was bought most.

const monthNames = ['ינואר', 'פברואר', 'מרץ', 'אפריל', 'מאי', 'יוני', 'יולי', 'אוגוסט', 'ספטמבר', 'אוקטובר', 'נובמבר', 'דצמבר'];

// ------------------------------------------------------------------ data

typedef MonthSum = ({DateTime month, double spent, double saved, int trips});

/// The first month the chart shows. It begins at the first trip's month (at most [count] back from [now]) and
/// stays where it was ([held]) until the [selected] month falls outside, then moves just enough to take it in.
DateTime windowStart(List<Trip> trips,
    {required DateTime? held, required DateTime selected, required DateTime now, int count = 6}) {
  var start = held;
  if (start == null) {
    start = DateTime(now.year, now.month);
    for (final t in trips) {
      if (t.at.isBefore(start!)) start = DateTime(t.at.year, t.at.month);
    }
    final oldest = DateTime(now.year, now.month - count + 1);
    if (start!.isBefore(oldest)) start = oldest;
  }
  if (selected.isBefore(start)) return DateTime(selected.year, selected.month);
  final earliest = DateTime(selected.year, selected.month - count + 1);
  return earliest.isAfter(start) ? earliest : start;
}

/// Up to [count] months from [from], oldest first, never past [now]'s month.
List<MonthSum> monthSeries(List<Trip> trips, {required DateTime from, required DateTime now, int count = 6}) => [
      for (var i = 0; i < count && !DateTime(from.year, from.month + i).isAfter(now); i++)
        _sum(trips, DateTime(from.year, from.month + i)),
    ];

MonthSum _sum(List<Trip> trips, DateTime m) {
  var spent = 0.0, saved = 0.0, n = 0;
  for (final t in trips) {
    if (t.at.year != m.year || t.at.month != m.month) continue;
    spent += t.spend;
    saved += t.saved;
    n++;
  }
  return (month: m, spent: spent, saved: saved, trips: n);
}

/// Whether there is anything to compare: trips in two different months.
bool hasTwoMonths(List<Trip> trips) => {for (final t in trips) (t.at.year, t.at.month)}.length >= 2;

typedef Bought = ({String name, String? code, int count});

/// The products bought more than once in [trips], most first: units, where a weighed product counts once per trip.
/// Ties go to what was in more trips, then to the order met.
List<Bought> topBought(List<Trip> trips, {int max = 5}) {
  final by = <String, ({String name, String? code, int count, int trips, int order})>{};
  for (final t in trips) {
    final seen = <String>{};
    for (final l in t.lines) {
      final key = l.code ?? 'name:${l.name.trim()}';
      final old = by[key];
      by[key] = (
        name: old?.name ?? l.title,
        code: l.code,
        count: (old?.count ?? 0) + (l.kg != null ? 1 : l.qty),
        trips: (old?.trips ?? 0) + (seen.add(key) ? 1 : 0),
        order: old?.order ?? by.length,
      );
    }
  }
  final all = by.values.where((e) => e.count >= 2).toList()
    ..sort((a, b) => b.count != a.count
        ? b.count - a.count
        : b.trips != a.trips
            ? b.trips - a.trips
            : a.order - b.order);
  return [for (final e in all.take(max)) (name: e.name, code: e.code, count: e.count)];
}

/// The photo, or the department's tile (also for free text).
Widget productPicture(Catalog? catalog, String? code, double size) {
  final cat = catalog?.byCode[code]?.cats.firstOrNull;
  final tile = CategoryTile(icon: CategoryStyles.iconOfCat(cat), color: CategoryStyles.colorOfCat(cat), size: size);
  return code == null ? tile : ProductImage(code: code, size: size, fallback: tile);
}

// ------------------------------------------------------------------ the month's bar

/// Amounts the bar shows; lerped so it glides when another month is picked.
class _Amounts {
  final double spent, ahead, budget;
  const _Amounts(this.spent, this.ahead, this.budget);

  @override
  bool operator ==(Object other) =>
      other is _Amounts && other.spent == spent && other.ahead == ahead && other.budget == budget;
  @override
  int get hashCode => Object.hash(spent, ahead, budget);
}

class _AmountsTween extends Tween<_Amounts> {
  _AmountsTween({super.end});
  @override
  _Amounts lerp(double t) => _Amounts(begin!.spent + (end!.spent - begin!.spent) * t,
      begin!.ahead + (end!.ahead - begin!.ahead) * t, begin!.budget + (end!.budget - begin!.budget) * t);
}

/// Spent against the budget: solid so far, lighter up to the [forecast], a thin line where an even pace would be
/// today ([today] is day / days in the month), and the budget's own mark once the bar has to reach past it.
class BudgetBar extends StatelessWidget {
  final double spent, budget;
  final double? forecast, today;
  final Animation<double> grow;
  const BudgetBar(
      {super.key, required this.spent, required this.budget, this.forecast, this.today, required this.grow});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant);
    final ahead = max(spent, forecast ?? 0.0);
    final over = max(spent, ahead) > budget + 0.5;
    return Semantics(
      label: 'נוצלו ${(spent / budget * 100).round()}% מהתקציב',
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<_Amounts>(
          tween: _AmountsTween(end: _Amounts(spent, ahead, budget)),
          duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 400),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) {
            final scale = max(v.budget, max(v.spent, v.ahead));
            final mark = v.budget / scale;
            Widget at(double f, String text) => Align(
                alignment: AlignmentDirectional(f.clamp(0.0, 1.0) * 2 - 1, 0),
                child: Text(text, style: small));
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (over) at(mark, 'תקציב'),
              SizedBox(
                height: 18,
                child: AnimatedBuilder(
                  animation: grow,
                  builder: (context, _) => CustomPaint(
                    painter: _BarPainter(
                      spent: v.spent / scale * grow.value,
                      ahead: v.ahead / scale * grow.value,
                      mark: over ? mark : null,
                      today: today == null ? null : today! * mark,
                      over: v.spent > v.budget + 0.5,
                      rtl: Directionality.of(context) == TextDirection.rtl,
                      fill: cs.primary,
                      overFill: cs.error,
                      track: cs.surfaceContainerHighest,
                      ink: cs.onSurface,
                      surface: Theme.of(context).bottomSheetTheme.backgroundColor ?? cs.surfaceContainerLow,
                    ),
                  ),
                ),
              ),
              if (today != null) at(today! * mark, 'היום'),
            ]);
          },
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  final double spent, ahead; // fractions of the width, from the start side
  final double? mark, today;
  final bool over, rtl;
  final Color fill, overFill, track, ink, surface;
  const _BarPainter(
      {required this.spent,
      required this.ahead,
      required this.mark,
      required this.today,
      required this.over,
      required this.rtl,
      required this.fill,
      required this.overFill,
      required this.track,
      required this.ink,
      required this.surface});

  @override
  void paint(Canvas canvas, Size size) {
    const h = 12.0;
    final top = (size.height - h) / 2, w = size.width;
    final whole = RRect.fromLTRBR(0, top, w, top + h, const Radius.circular(h / 2));
    canvas.save();
    if (rtl) {
      canvas.translate(w, 0);
      canvas.scale(-1, 1);
    }
    canvas.save();
    canvas.clipRRect(whole);
    canvas.drawRRect(whole, Paint()..color = track);
    void part(double to, Color c) =>
        canvas.drawRRect(RRect.fromLTRBR(-h, top, to * w, top + h, const Radius.circular(h / 2)), Paint()..color = c);
    if (ahead > spent) part(ahead, (over || mark != null ? overFill : fill).withValues(alpha: 0.32));
    if (spent > 0) part(spent, over ? overFill : fill);
    canvas.restore();
    // a line with a gap of the background around it, so it shows on the filled part and the empty one alike
    void line(double f, double width, double reach) {
      final x = (f * w).clamp(width / 2, w - width / 2);
      canvas.drawRect(Rect.fromLTRB(x - width / 2 - 1.5, top, x + width / 2 + 1.5, top + h), Paint()..color = surface);
      canvas.drawRect(Rect.fromLTRB(x - width / 2, top - reach, x + width / 2, top + h + reach), Paint()..color = ink);
    }

    if (mark != null) line(mark!, 3, 3);
    if (today != null) line(today!, 1.5, 3);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BarPainter o) =>
      o.spent != spent ||
      o.ahead != ahead ||
      o.mark != mark ||
      o.today != today ||
      o.over != over ||
      o.rtl != rtl ||
      o.fill != fill ||
      o.surface != surface;
}

// ------------------------------------------------------------------ the last months

/// The last months as bars against the budget line, newest on the left like the price chart; tapping one
/// picks it. With large text they are rows, newest first.
class MonthBars extends StatelessWidget {
  final List<MonthSum> months;
  final DateTime selected, now;
  final double? budget;
  final Animation<double> grow;
  final ValueChanged<DateTime> onPick;
  const MonthBars(
      {super.key,
      required this.months,
      required this.selected,
      required this.now,
      required this.budget,
      required this.grow,
      required this.onPick});

  static const _barArea = 72.0;

  bool _on(MonthSum m) => m.month.year == selected.year && m.month.month == selected.month;

  /// The current month isn't over, so it is not to be compared with the full ones as is.
  bool _unfinished(MonthSum m) => m.month.year == now.year && m.month.month == now.month;

  Color _barColor(ColorScheme cs, MonthSum m) => !_on(m)
      ? cs.outlineVariant
      : budget != null && m.spent > budget!
          ? cs.error
          : cs.primary;

  Widget _tappable(MonthSum m, Widget child) {
    final label = '${monthNames[m.month.month - 1]} ${m.month.year}: ${[
      m.trips == 0 ? 'אין קניות' : 'הוצאתם ${nis(m.spent)}',
      if (m.saved > 0.5) 'חסכתם ${nis(m.saved)}',
      if (budget != null && m.spent > budget!) 'מעל התקציב',
      if (_unfinished(m)) 'עד היום',
    ].join(', ')}';
    void pick() {
      if (!_on(m)) Haptics.select();
      onPick(m.month);
    }

    return Semantics(
      container: true,
      button: true,
      selected: _on(m),
      label: label,
      onTap: pick,
      excludeSemantics: true,
      child: Pressable(onTap: pick, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final top = max(budget ?? 0, months.fold(0.0, (a, m) => max(a, m.spent)));
    double part(double v) => top <= 0 ? 0 : v / top;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Text('החודשים שלנו', style: tt.titleSmall),
          if (budget != null)
            Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(width: 18, height: 2, child: CustomPaint(painter: _Dashes(cs.onSurfaceVariant))),
              const SizedBox(width: 6),
              Flexible(
                  child: Text('תקציב', style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant))),
            ]),
        ],
      ),
      const SizedBox(height: 8),
      MediaQuery.textScalerOf(context).scale(10) > 13 ? _rows(context, part) : _columns(context, part),
    ]);
  }

  Widget _columns(BuildContext context, double Function(double) part) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final bg = Theme.of(context).bottomSheetTheme.backgroundColor ?? cs.surfaceContainerLow;
    final label = MediaQuery.textScalerOf(context).scale(13) * 1.6;
    Widget fit(double height, Widget child) =>
        SizedBox(height: height, child: FittedBox(fit: BoxFit.scaleDown, child: child));
    return Stack(children: [
      if (budget != null)
        PositionedDirectional(
          start: 0,
          end: 0,
          top: label + _barArea * (1 - part(budget!)) - 1,
          height: 2,
          child: CustomPaint(painter: _Dashes(cs.onSurfaceVariant)),
        ),
      // oldest first: at the start, which is the right
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final m in months)
          Expanded(
            child: _tappable(
              m,
              Column(children: [
                SizedBox(
                  height: label + _barArea,
                  child: AnimatedBuilder(
                    animation: grow,
                    builder: (context, _) {
                      final h = _barArea * part(m.spent) * grow.value;
                      return Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                        // only the picked month says its amount; it sits on the bar, over the budget line
                        if (_on(m))
                          Container(
                            color: m.spent > 0 ? bg : null,
                            height: label,
                            alignment: Alignment.center,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(nis(m.spent),
                                  style: tt.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: const [FontFeature.tabularFigures()])),
                            ),
                          ),
                        Container(
                          height: h,
                          width: 36, // the same bar whether there are two months or six
                          decoration: BoxDecoration(
                            color: _barColor(cs, m),
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                          ),
                        ),
                      ]);
                    },
                  ),
                ),
                Container(height: 1, color: cs.outlineVariant),
                const SizedBox(height: 4),
                fit(
                  MediaQuery.textScalerOf(context).scale(11) * 1.6,
                  Text(monthNames[m.month.month - 1],
                      style: tt.labelSmall?.copyWith(
                          color: _on(m) ? cs.onSurface : cs.onSurfaceVariant,
                          fontWeight: _on(m) ? FontWeight.w700 : null)),
                ),
                fit(
                  MediaQuery.textScalerOf(context).scale(11) * 1.6,
                  Text(_unfinished(m) ? 'עד היום' : '', style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                ),
              ]),
            ),
          ),
      ]),
    ]);
  }

  Widget _rows(BuildContext context, double Function(double) part) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Column(children: [
      // a list needs no empty places: only months with trips, and the picked one
      for (final m in months.reversed.where((m) => m.trips > 0 || _on(m)))
        _tappable(
          m,
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, children: [
                  Text(monthNames[m.month.month - 1],
                      style: tt.bodyMedium?.copyWith(fontWeight: _on(m) ? FontWeight.w700 : null)),
                  Text(nis(m.spent), style: tt.bodyMedium?.copyWith(fontWeight: _on(m) ? FontWeight.w700 : null)),
                  if (_unfinished(m)) Text('עד היום', style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  if (m.saved > 0.5)
                    Text('חסכתם ${nis(m.saved)}', style: tt.bodySmall?.copyWith(color: saveGreen(context))),
                ]),
                const SizedBox(height: 4),
                SizedBox(
                  height: 8,
                  child: AnimatedBuilder(
                    animation: grow,
                    builder: (context, _) => Stack(children: [
                      Positioned.fill(
                        child: DecoratedBox(
                            decoration: BoxDecoration(
                                color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(4))),
                      ),
                      FractionallySizedBox(
                        widthFactor: part(m.spent) * grow.value,
                        heightFactor: 1,
                        child: DecoratedBox(
                            decoration:
                                BoxDecoration(color: _barColor(cs, m), borderRadius: BorderRadius.circular(4))),
                      ),
                      // the budget's place, as a short mark in each row
                      if (budget != null)
                        Align(
                          alignment: AlignmentDirectional(part(budget!) * 2 - 1, 0),
                          child: Container(width: 2, color: cs.onSurfaceVariant),
                        ),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
    ]);
  }
}

class _Dashes extends CustomPainter {
  final Color color;
  const _Dashes(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    final y = size.height / 2;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, y), Offset(min(x + 4, size.width), y), p);
    }
  }

  @override
  bool shouldRepaint(_Dashes o) => o.color != color;
}

// ------------------------------------------------------------------ bought most

/// Up to five products as picture tiles with how many were bought. [onProduct] makes the ones the catalog
/// knows open their sheet.
class TopBought extends StatelessWidget {
  final List<Bought> items;
  final Catalog? catalog;
  final ValueChanged<Product>? onProduct;
  const TopBought({super.key, required this.items, this.catalog, this.onProduct});

  Widget _tappable(Bought b, Widget child) {
    final p = catalog?.byCode[b.code];
    final open = p == null || onProduct == null ? null : () => onProduct!(p);
    return Semantics(
      container: true,
      button: open != null,
      label: '${b.name}, ${b.count == 1 ? 'נקנה פעם אחת' : 'נקנו ${b.count}'}',
      onTap: open,
      excludeSemantics: true,
      child: open == null ? child : Pressable(onTap: open, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final count = tt.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()]);
    // large text leaves a tile's name a letter or two wide: then each product takes a row
    final tiles = MediaQuery.textScalerOf(context).scale(10) <= 13;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('קנינו הכי הרבה', style: tt.titleSmall),
      const SizedBox(height: 10),
      if (tiles)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < 5; i++)
            Expanded(
              child: i >= items.length
                  ? const SizedBox.shrink()
                  : _tappable(
                      items[i],
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Column(children: [
                          productPicture(catalog, items[i].code, 56),
                          const SizedBox(height: 4),
                          Text('×${items[i].count}', textDirection: TextDirection.ltr, style: count),
                          Text(items[i].name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                        ]),
                      ),
                    ),
            ),
        ])
      else
        for (final b in items)
          _tappable(
            b,
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(children: [
                productPicture(catalog, b.code, 40),
                const SizedBox(width: 10),
                Expanded(child: Text(b.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: tt.bodyMedium)),
                const SizedBox(width: 8),
                Text('×${b.count}', textDirection: TextDirection.ltr, style: count),
              ]),
            ),
          ),
    ]);
  }
}
