import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../ui.dart';

/// How far a "6 ב־₪20" deal is on the list, on one line: a slot per unit (a bar for big packs) and one tap that
/// adds the missing ones. When the last one goes in while the row is on screen it turns into a check that says
/// what was got; a row that was already complete says nothing, so the list stays light. The caller decides the
/// numbers from the basket, so this never claims a deal the estimate doesn't count.
class DealProgress extends StatefulWidget {
  /// [filled] of [total] units are on the list; [filled] == [total] is complete.
  final int filled, total;

  /// "6 ב־₪20".
  final String offer;

  /// Adds the missing units.
  final VoidCallback onComplete;
  const DealProgress(
      {super.key, required this.filled, required this.total, required this.offer, required this.onComplete});

  static const maxSlots = 8;

  @override
  State<DealProgress> createState() => _DealProgressState();
}

class _DealProgressState extends State<DealProgress> {
  /// Past the first frame: what appears from now on was just reached, and springs in. What was already there
  /// when the row was built (opening the list, scrolling back) is just there.
  bool _live = false;

  /// Something was missing while this row was on screen: only then is completing it worth saying.
  bool _wasMissing = false;

  @override
  void initState() {
    super.initState();
    _wasMissing = widget.filled < widget.total;
    WidgetsBinding.instance.addPostFrameCallback((_) => _live = true);
  }

  @override
  void didUpdateWidget(DealProgress old) {
    super.didUpdateWidget(old);
    if (widget.filled < widget.total) _wasMissing = true;
  }

  @override
  Widget build(BuildContext context) {
    final DealProgress(:filled, :total, :offer, :onComplete) = widget;
    final complete = filled >= total;
    final green = saveGreen(context);
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: green, fontWeight: FontWeight.w600);
    final still = reduceMotion(context);
    final missing = total - filled;
    final child = complete && !_wasMissing
        ? const SizedBox.shrink()
        : complete
        ? Semantics(
            key: const ValueKey(true),
            container: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text.rich(
                TextSpan(children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 4),
                      child: _Pop(live: _live, child: Icon(Icons.check_circle_rounded, size: 16, color: green)),
                    ),
                  ),
                  TextSpan(text: 'קיבלתם $offer'),
                ]),
                style: style,
              ),
            ),
          )
        : Semantics(
            key: const ValueKey(false),
            container: true,
            button: true,
            label: 'הוסיפו $missing וקבלו $offer. יש $filled מתוך $total',
            excludeSemantics: true,
            onTap: onComplete,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onComplete,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  heightFactor: 1,
                  widthFactor: 1,
                  child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    total <= DealProgress.maxSlots ? _Slots(filled: filled, total: total, live: _live) : _Bar(filled / total),
                    // the offer itself is on the price line above; the chevron never wraps alone
                    Text('הוסיפו $missing\u00A0‹', style: style),
                  ]),
                ),
              ),
            ),
          );
    return AnimatedSize(
      duration: still ? Duration.zero : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: AlignmentDirectional.topStart,
      child: child,
    );
  }
}

/// The units as small circles; a newly filled one springs in.
class _Slots extends StatelessWidget {
  final int filled, total;
  final bool live;
  const _Slots({required this.filled, required this.total, required this.live});

  @override
  Widget build(BuildContext context) {
    final green = saveGreen(context);
    final empty = Theme.of(context).colorScheme.outline;
    return Wrap(spacing: 4, runSpacing: 4, children: [
      for (var k = 0; k < total; k++)
        Container(
          key: ValueKey(k),
          width: 10,
          height: 10,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: k < filled ? green : empty)),
          child: k < filled
              ? _Pop(live: live, child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: green)))
              : null,
        ),
    ]);
  }
}

class _Bar extends StatelessWidget {
  final double value;
  const _Bar(this.value);

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 64,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: value),
          duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => LinearProgressIndicator(
            value: v,
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
            backgroundColor: Theme.of(context).colorScheme.outlineVariant,
            color: saveGreen(context),
          ),
        ),
      );
}

/// Springs in once, when it appears on a row that was already on screen.
class _Pop extends StatefulWidget {
  final bool live;
  final Widget child;
  const _Pop({required this.live, required this.child});

  @override
  State<_Pop> createState() => _PopState();
}

class _PopState extends State<_Pop> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: 1);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.live && !reduceMotion(context)) {
      _c.value = 0.3;
      _c.animateWith(SpringSimulation(kPopSpring, 0.3, 1, 0));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(scale: _c, child: widget.child);
}
