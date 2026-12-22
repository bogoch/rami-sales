// Shared UI building blocks, following Apple's fluid-interface principles:
// instant press feedback, critically-damped springs, translucent chrome,
// meaningful-only haptics, and respect for reduced-motion settings.
import 'dart:ui';

import 'package:flutter/gestures.dart' show GestureBinding, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'logic.dart';

/// Critically damped spring (damping ratio 1.0, response ~0.35s): no overshoot.
final SpringDescription kSpring = SpringDescription.withDampingRatio(
  mass: 1,
  stiffness: 320, // (2π / 0.35)² ≈ 322
  ratio: 1.0,
);

/// Press-in is faster than release (response ~0.16s): the finger should feel the press at once.
final SpringDescription kPressSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 1500, ratio: 1.0);

/// A product flying to the list tab: eases off the finger so the arc can be followed, settles gently.
const kFlyDuration = Duration(milliseconds: 420);
const kFlyCurve = Cubic(0.45, 0.15, 0.25, 1);

/// One small bump of the list badge when something lands in it (a single visible overshoot).
final SpringDescription kBumpSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 500, ratio: 0.55);

/// The incoming bottom-bar tab: a short fade with a small rise.
const kTabFade = Duration(milliseconds: 180);

/// Shared app-wide scroll feel: soft rubber-band at the edges.
const kScrollPhysics = BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

/// Green for "cheaper" text, readable on light and dark surfaces.
Color saveGreen(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFF7BCB8A) : const Color(0xFF2E7D32);

/// The two sides of a decision by swipe: put it on the list, or not now. White text reads on both, in light and dark.
const kTakeGreen = Color(0xFF2E7D32), kPassGrey = Color(0xFF5B6270);

/// A soft shadow for cards that lie on each other.
const kCardShadow = [BoxShadow(color: Color(0x14000000), blurRadius: 20, offset: Offset(0, 6))];

/// A muted red for "dearer" (calmer than the brand red, which marks the strong deals).
Color riseRed(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFFE8A097) : const Color(0xFFAD3F32);

/// The receipt's paper: warmer than the surface it lies on, and dim enough for the dark theme.
Color receiptPaper(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFF2B2925) : const Color(0xFFFFFDF7);

bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Whether a row still has room for side columns beside its text. Large system text on a narrow phone leaves a
/// name a few letters wide: then pictures get smaller and buttons move under it. [need] is in points of normal text.
bool roomyRow(BuildContext context, {double need = 260}) =>
    MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1) >= need;

/// The plate every product picture sits on, photo or category icon: warm paper, a step off the cards and the page.
/// It stays light in dark mode, dimmed so it doesn't glare: bottles and labels are often dark themselves.
Color photoPlate(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFFC2BCB1) : const Color(0xFFECE8E0);

/// The plate's corners: in proportion while it is small, then the corners of the cards.
BorderRadius plateRadius(double side) => BorderRadius.circular((side * 0.24).clamp(0, 20));

/// The photo at the top of a product's sheet; large text on a narrow phone needs the width for the name.
double sheetPhoto(BuildContext context) => roomyRow(context) ? 116 : 72;

/// The photo on a deal card: the narrowest phones keep the price's width.
double cardPhoto(BuildContext context) => roomyRow(context, need: 340) ? 80 : 64;

/// Haptics only for meaningful moments (selection change, commit).
class Haptics {
  static void select() => HapticFeedback.selectionClick();
  static void commit() => HapticFeedback.lightImpact();
}

/// Scales down on pointer-down (not on release) and springs back from the
/// current value, so the press can be interrupted at any moment.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  /// For screen readers: a row that toggles (the list) says whether it is ticked, a tile whether it is chosen.
  final bool? checked;
  final bool? selected;
  const Pressable(
      {super.key,
      required this.child,
      this.onTap,
      this.onLongPress,
      this.pressedScale = 0.97,
      this.checked,
      this.selected});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: 1);
  Offset? _down;

  void _to(double target) {
    if (!mounted) return; // a long press can take the row away before the finger lifts
    if (reduceMotion(context)) {
      _c.value = target;
      return;
    }
    // Start from the live (presentation) value and current velocity.
    _c.animateWith(SpringSimulation(target < 1 ? kPressSpring : kSpring, _c.value, target, _c.velocity));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: widget.onTap != null,
      checked: widget.checked,
      selected: widget.selected,
      child: Listener(
      onPointerDown: (e) {
        _down = e.position;
        _to(widget.pressedScale);
      },
      // a scroll that starts on a card is not a press: let go as soon as the finger travels
      onPointerMove: (e) {
        if (_down != null && (e.position - _down!).distance > kTouchSlop) {
          _down = null;
          _to(1);
        }
      },
      onPointerUp: (_) {
        _down = null;
        _to(1);
      },
      onPointerCancel: (_) {
        _down = null;
        _to(1);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, child) => Transform.scale(scale: _c.value, child: child),
          child: widget.child,
        ),
      ),
    ),
    );
  }
}

/// A sum that rolls to its new value, so a change is seen. Screen readers get the final amount only.
class RollingNis extends StatelessWidget {
  final double value;
  final String prefix;
  final TextStyle style;
  const RollingNis(this.value, {super.key, this.prefix = '', required this.style});

  @override
  Widget build(BuildContext context) {
    final end = '$prefix${nis(value)}';
    final agorot = nis(value).contains('.');
    Widget text(double v) {
      var s = nis(v);
      if (agorot && !s.contains('.')) s = '$s.00'; // the same digits all the way, so nothing jitters
      return Text(v == value ? end : '$prefix$s',
          semanticsLabel: end,
          maxLines: 1,
          style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]));
    }

    if (reduceMotion(context)) return text(value);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => text(v),
    );
  }
}

/// Translucent material: blurred backdrop with a semi-transparent tint.
/// Falls back to a solid surface when the user asks for high contrast.
class Glass extends StatelessWidget {
  final Widget child;
  final double blur;
  const Glass({super.key, required this.child, this.blur = 24});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    if (highContrast) {
      return ColoredBox(color: cs.surface, child: child);
    }
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: ColoredBox(color: cs.surface.withValues(alpha: 0.72), child: child),
      ),
    );
  }
}

/// Size-specific tracking: tighten large display text, leave body alone.
TextStyle display(BuildContext context, double size, {Color? color, FontWeight weight = FontWeight.w700}) =>
    TextStyle(
      fontSize: size,
      fontWeight: weight,
      height: 1.05,
      letterSpacing: size >= 20 ? -0.02 * size : 0,
      color: color ?? Theme.of(context).colorScheme.onSurface,
    );

/// A short, critically damped route transition (cross-fade when motion is reduced).
class FluidRoute<T> extends PageRouteBuilder<T> {
  FluidRoute({required WidgetBuilder builder})
      : super(
          transitionDuration: const Duration(milliseconds: 300),
          reverseTransitionDuration: const Duration(milliseconds: 260),
          pageBuilder: (context, _, __) => builder(context),
          transitionsBuilder: (context, anim, secondary, child) {
            if (reduceMotion(context)) return FadeTransition(opacity: anim, child: child);
            // Enter and exit along the same path (mirrored for RTL); the page underneath drifts a little the
            // other way, so the new one reads as on top of it rather than pasted over it.
            const ease = Cubic(0.32, 0.72, 0, 1);
            final curve = CurvedAnimation(parent: anim, curve: ease, reverseCurve: Curves.easeInCubic);
            final under = CurvedAnimation(parent: secondary, curve: ease, reverseCurve: Curves.easeInCubic);
            final rtl = Directionality.of(context) == TextDirection.rtl;
            return SlideTransition(
              position: Tween(begin: Offset.zero, end: Offset(rtl ? 0.25 : -0.25, 0)).animate(under),
              child: SlideTransition(
                position: Tween(begin: Offset(rtl ? -1 : 1, 0), end: Offset.zero).animate(curve),
                child: child,
              ),
            );
          },
        );
}

/// Staggered entrance: fade + small rise, delayed by list position.
/// Only the first screenful animates; reduced-motion users get no motion.
class Appear extends StatefulWidget {
  final int index;
  final Widget child;
  const Appear({super.key, required this.index, required this.child});

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 280));
  bool _started = false;
  // a lazy list rebuilds rows scrolled back into view: they should just be there, not enter again
  static final Set<Key> _seen = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final k = widget.key;
    final seen = k != null && !_seen.add(k);
    if (_seen.length > 2000) _seen.clear();
    if (seen || reduceMotion(context) || widget.index > 6) {
      _c.value = 1;
    } else {
      Future.delayed(Duration(milliseconds: 40 * widget.index), () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _c, curve: const Cubic(0.23, 1, 0.32, 1));
    return FadeTransition(
      opacity: curve,
      child: AnimatedBuilder(
        animation: curve,
        builder: (_, child) => Transform.translate(offset: Offset(0, 8 * (1 - curve.value)), child: child),
        child: widget.child,
      ),
    );
  }
}

/// Softens the change of bottom-bar tab: [child] (the IndexedStack, whose tabs keep their state and are not
/// rebuilt for this) fades and rises in whenever [index] changes. Taps work from the first frame.
class TabFade extends StatefulWidget {
  final int index;
  final Widget child;
  const TabFade({super.key, required this.index, required this.child});

  @override
  State<TabFade> createState() => _TabFadeState();
}

class _TabFadeState extends State<TabFade> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: kTabFade, value: 1);
  late final Animation<double> _in = CurvedAnimation(parent: _c, curve: const Cubic(0.23, 1, 0.32, 1));

  @override
  void didUpdateWidget(TabFade old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    reduceMotion(context) ? _c.value = 1 : _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _in,
        alwaysIncludeSemantics: true,
        child: AnimatedBuilder(
          animation: _in,
          builder: (_, child) => Transform.translate(offset: Offset(0, 8 * (1 - _in.value)), child: child),
          child: widget.child,
        ),
      );
}

/// Knows when a finger is on the screen, so data that arrives by itself doesn't move things under it.
class Fingers {
  static final _down = <int>{};

  static void _onPointer(PointerEvent e) {
    if (e is PointerDownEvent) _down.add(e.pointer);
    if (e is PointerUpEvent || e is PointerCancelEvent) _down.remove(e.pointer);
  }

  static bool get touching => _down.isNotEmpty;

  static void watch() => GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);

  static void unwatch() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    _down.clear();
  }

  /// Returns once nothing touches the screen (at most ten seconds, in case a release was never reported).
  static Future<void> up() async {
    for (var i = 0; i < 40 && _down.isNotEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }
}

/// Horizontal swipe with two actions, following the fluid-interface rules:
/// 1:1 tracking, rubber-band past the commit point, a haptic tick when the action
/// arms, and a critically damped spring back from the live position on release.
/// Swiping towards the reading start (right in RTL) triggers [onStart],
/// towards the end (left in RTL) triggers [onEnd].
class SwipeActions extends StatefulWidget {
  final Widget child;
  final IconData startIcon, endIcon;
  final String startLabel, endLabel;
  final Color startColor, endColor;
  final VoidCallback onStart, onEnd;
  const SwipeActions({
    super.key,
    required this.child,
    required this.startIcon,
    required this.endIcon,
    required this.startLabel,
    required this.endLabel,
    required this.startColor,
    required this.endColor,
    required this.onStart,
    required this.onEnd,
  });

  @override
  State<SwipeActions> createState() => _SwipeActionsState();
}

class _SwipeActionsState extends State<SwipeActions> with SingleTickerProviderStateMixin {
  late final AnimationController _x = AnimationController.unbounded(vsync: this);
  static const _commit = 96.0;
  double _raw = 0;
  bool _armed = false;

  double _rubber(double d) {
    final a = d.abs();
    if (a <= _commit) return d;
    final over = a - _commit;
    return d.sign * (_commit + over * 140 / (140 + over)); // progressive resistance
  }

  void _update(DragUpdateDetails e) {
    _raw += e.delta.dx;
    _x.value = _rubber(_raw);
    final armed = _raw.abs() >= _commit;
    if (armed != _armed) {
      _armed = armed;
      if (armed) Haptics.select();
    }
  }

  void _end(DragEndDetails e) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    if (_armed) {
      // dx > 0 moves right: that is towards the start edge in RTL
      final towardsStart = rtl ? _raw > 0 : _raw < 0;
      Haptics.commit();
      towardsStart ? widget.onStart() : widget.onEnd();
    }
    // A committed swipe settles without carrying its fling; a cancelled one springs back with it.
    final v = _armed ? 0.0 : e.velocity.pixelsPerSecond.dx;
    _raw = 0;
    _armed = false;
    if (reduceMotion(context)) {
      _x.value = 0;
    } else {
      _x.animateWith(SpringSimulation(kSpring, _x.value, 0, v));
    }
  }

  @override
  void dispose() {
    _x.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // swipes have no screen-reader equivalent; expose them as actions
    return Semantics(
      customSemanticsActions: {
        CustomSemanticsAction(label: widget.endLabel): widget.onEnd,
        CustomSemanticsAction(label: widget.startLabel): widget.onStart,
      },
      child: GestureDetector(
      // grabbing the card while it springs back continues from where it is
      onHorizontalDragStart: (_) {
        _x.stop();
        _raw = _x.value;
      },
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: () {
        _armed = false; // a cancelled gesture never commits
        _end(DragEndDetails());
      },
      child: AnimatedBuilder(
        animation: _x,
        builder: (context, child) {
          final dx = _x.value;
          final towardsStart = rtl ? dx > 0 : dx < 0;
          final progress = (dx.abs() / _commit).clamp(0.0, 1.0);
          final color = towardsStart ? widget.startColor : widget.endColor;
          final icon = towardsStart ? widget.startIcon : widget.endIcon;
          final label = towardsStart ? widget.startLabel : widget.endLabel;
          return Stack(children: [
            if (dx.abs() > 1)
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Container(
                    decoration: BoxDecoration(
                      // solid from the first pixel so the white label is always readable; only the content grows
                      color: color,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    alignment: dx > 0 ? Alignment.centerLeft : Alignment.centerRight,
                    child: Transform.scale(
                      scale: 0.75 + 0.25 * progress,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(icon, color: Colors.white, size: 26),
                        const SizedBox(height: 2),
                        Text(label, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ),
                ),
              ),
            Transform.translate(offset: Offset(dx, 0), child: child),
          ]);
        },
        child: widget.child,
      ),
    ),
    );
  }
}
