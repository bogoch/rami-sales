// "Jump to the list": a copy of the product's tile arcs from where it was tapped into the list tab of the bottom
// bar, and the badge counts it in when it lands. Purely visual: the list itself changes at once.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'ui.dart';

class FlyToList {
  /// On the list tab's icon: where flights end.
  static final target = GlobalKey(debugLabel: 'list tab');

  /// Tiles still on their way: the badge doesn't count them yet.
  static final inAir = ValueNotifier<int>(0);

  /// Goes up on every landing (or repeated add), and the badge bumps.
  static final bumps = ValueNotifier<int>(0);

  /// A widget's place on screen, or null when it has none.
  static Rect? rectOf(BuildContext? context) {
    final box = context == null || !context.mounted ? null : context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Call right before adding to the list. [already] there: nothing new to carry over, so the badge only bumps.
  static void add(BuildContext context, {required bool already, required Rect? from, required Widget child}) {
    if (reduceMotion(context)) return;
    if (already) {
      bumps.value++;
    } else if (from != null) {
      launch(context, from: from, child: child);
    }
  }

  /// Flies [child] from [from] (global) to the list tab. Skipped when the tab can't be seen (keyboard over it, no
  /// bottom bar). Each flight is its own overlay entry, so quick taps don't disturb each other.
  static void launch(BuildContext context, {required Rect from, required Widget child}) {
    if (reduceMotion(context)) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final space = overlay?.context.findRenderObject();
    final to = rectOf(target.currentContext);
    if (overlay == null || space is! RenderBox || to == null) return;
    final end = space.globalToLocal(to.center);
    if (end.dy > space.size.height - MediaQuery.viewInsetsOf(overlay.context).bottom) return;
    final start = space.globalToLocal(from.center);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _Flight(
        start: start,
        end: end,
        onDone: () => entry
          ..remove()
          ..dispose(),
        child: child,
      ),
    );
    inAir.value++;
    overlay.insert(entry);
  }
}

class _Flight extends StatefulWidget {
  final Offset start, end;
  final VoidCallback onDone;
  final Widget child;
  const _Flight({required this.start, required this.end, required this.onDone, required this.child});

  @override
  State<_Flight> createState() => _FlightState();
}

class _FlightState extends State<_Flight> with SingleTickerProviderStateMixin {
  static const _size = 48.0, _endSize = 16.0, _lift = 140.0;
  late final AnimationController _c = AnimationController(vsync: this, duration: kFlyDuration);
  bool _landed = false;

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(() {
      _landed = true;
      FlyToList.inAir.value--;
      FlyToList.bumps.value++;
      widget.onDone();
    });
  }

  @override
  void dispose() {
    // torn down mid-flight: give the count back, after the tree is unlocked again
    if (!_landed) scheduleMicrotask(() => FlyToList.inAir.value--);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final a = widget.start, b = widget.end;
    // a throw: up first, then down into the basket
    final over = Offset(a.dx + (b.dx - a.dx) * 0.4, max(_size, min(a.dy, b.dy) - _lift));
    final tile = Container(
      width: _size,
      height: _size,
      // solid behind the tile: the category tints are see-through
      decoration: BoxDecoration(
        color: cs.brightness == Brightness.dark ? cs.surfaceContainerHighest : cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(_size * 0.22), // the photo plate's corners
        boxShadow: [BoxShadow(color: cs.shadow.withValues(alpha: 0.22), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: FittedBox(child: widget.child),
    );
    return Positioned(
      left: 0,
      top: 0,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, child) {
              final t = kFlyCurve.transform(_c.value);
              final p = a * ((1 - t) * (1 - t)) + over * (2 * t * (1 - t)) + b * (t * t);
              // shrinks mostly on the way down, so it can still be seen at the top of the arc
              final scale = 1 + (_endSize / _size - 1) * Curves.easeInOut.transform(_c.value);
              return Transform.translate(
                offset: p - const Offset(_size / 2, _size / 2),
                child: Transform.scale(
                  scale: scale,
                  child: Opacity(opacity: ((1 - _c.value) / 0.3).clamp(0.0, 1.0), child: child),
                ),
              );
            },
            child: tile,
          ),
        ),
      ),
    );
  }
}

/// The list tab's icon with its count. The count waits for tiles in the air, rolls up, and bumps on a landing.
class ListBadge extends StatefulWidget {
  /// Read on every rebuild, not handed over once: the list changes at once, but says so only after it is saved, and
  /// a number from before that, less the tile in the air, would dip by one.
  final ValueGetter<int> count;
  final IconData icon;
  const ListBadge({super.key, required this.count, required this.icon});

  @override
  State<ListBadge> createState() => _ListBadgeState();
}

class _ListBadgeState extends State<ListBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _scale = AnimationController.unbounded(vsync: this, value: 1);

  @override
  void initState() {
    super.initState();
    FlyToList.bumps.addListener(_bump);
  }

  void _bump() {
    if (!mounted || reduceMotion(context)) return;
    // a kick from where it is now, so landings close together keep it moving smoothly
    _scale.animateWith(SpringSimulation(kBumpSpring, _scale.value, 1, 7, snapToEnd: true));
  }

  @override
  void dispose() {
    FlyToList.bumps.removeListener(_bump);
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: FlyToList.inAir,
      builder: (context, inAir, _) {
        final shown = max(0, widget.count() - inAir);
        return AnimatedBuilder(
          animation: _scale,
          builder: (_, child) => Transform.scale(scale: _scale.value, child: child),
          child: Badge(
            isLabelVisible: shown > 0,
            label: ClipRect(
              child: AnimatedSwitcher(
                duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 200),
                // the new number comes up from below as the old one leaves through the top
                transitionBuilder: (child, anim) => SlideTransition(
                  position: Tween(begin: Offset(0, child.key == ValueKey(shown) ? 1 : -1), end: Offset.zero)
                      .animate(anim),
                  child: child,
                ),
                child: Text('$shown', key: ValueKey(shown)),
              ),
            ),
            child: Icon(widget.icon),
          ),
        );
      },
    );
  }
}
