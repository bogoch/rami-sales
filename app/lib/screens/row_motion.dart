import 'dart:async';

import 'package:flutter/material.dart';

import '../shopping.dart';
import '../ui.dart';

/// Where each list row shows while it is on its way between the list and the cart. The data changes at once;
/// only the picture lags: a row ticked here holds for a moment with its check, folds, and unfolds in its new
/// place. Rows that arrive by themselves (added, or moved on the partner's phone) just unfold.
class RowMotion {
  RowMotion(this._changed);
  final VoidCallback _changed;

  static const holdTime = Duration(milliseconds: 250);
  static const _enterTime = Duration(milliseconds: 900);

  Map<String, bool>? _seen; // id → in the cart, as last shown; null before the first build
  final _held = <String, ({bool done, int ts})>{}; // ticked here, not moved yet: where it still shows
  final _folding = <String>{};
  final _entering = <String, bool>{}; // id → with the "new" highlight
  final _stayed = <String, int>{}; // ticked and taken back before it moved: keeps its place
  final _timers = <String, Timer>{};
  Timer? _hold;

  bool holding(String id) => _held.containsKey(id);
  bool folding(String id) => _folding.contains(id);
  bool entering(String id) => _entering.containsKey(id);
  bool highlight(String id) => _entering[id] ?? false;

  /// Which side of the list the row shows on, and its place there.
  bool shownDone(ListItem i) => _held[i.id]?.done ?? i.done;
  int shownTs(ListItem i) => _held[i.id]?.ts ?? _stayed[i.id] ?? i.ts;

  /// A tick or an un-tick by this phone's user, called before the data changes.
  void tick(ListItem i) {
    final held = _held[i.id];
    if (held != null) {
      // taken back before it moved
      _timers.remove(i.id)?.cancel();
      _held.remove(i.id);
      _folding.remove(i.id);
      _stayed[i.id] = held.ts;
      return;
    }
    _stopEntering(i.id);
    _held[i.id] = (done: i.done, ts: shownTs(i));
    _stayed.remove(i.id);
    // ticking several in a row: nothing moves until the finger rests, then they all go together
    _hold?.cancel();
    _hold = Timer(holdTime, () => _fold(0));
  }

  void _fold(int waited) {
    // a finger on the screen: what it is about to touch stays where it is (not forever, a release can get lost)
    if (Fingers.touching && waited < 40) {
      _hold = Timer(const Duration(milliseconds: 100), () => _fold(waited + 1));
      return;
    }
    for (final id in _held.keys.toList()) {
      if (!_folding.add(id)) continue;
      _timers[id] = Timer(FoldRow.time, () {
        _timers.remove(id);
        final was = _held.remove(id)?.done;
        _folding.remove(id);
        if (was != null) {
          _seen?[id] = !was;
          _enter(id, highlight: false);
        }
        _changed();
      });
    }
    _changed();
  }

  void _enter(String id, {required bool highlight}) {
    _timers.remove(id)?.cancel();
    _entering[id] = highlight;
    _timers[id] = Timer(_enterTime, () {
      _timers.remove(id);
      _entering.remove(id);
      _changed();
    });
  }

  void _stopEntering(String id) {
    if (_entering.remove(id) != null) _timers.remove(id)?.cancel();
  }

  void _forget(String id) {
    _timers.remove(id)?.cancel();
    _held.remove(id);
    _folding.remove(id);
    _entering.remove(id);
    _stayed.remove(id);
  }

  /// Called on every build with the rows as they are now. [animate] false (reduced motion): everything is final.
  void sync(List<ListItem> items, {required bool animate}) {
    final seen = _seen;
    if (seen == null || !animate) {
      dispose();
      _seen = {for (final i in items) i.id: i.done};
      return;
    }
    final ids = {for (final i in items) i.id};
    for (final id in seen.keys.toList()) {
      if (ids.contains(id)) continue;
      seen.remove(id);
      _forget(id);
    }
    // a whole list arriving (joining a household) is not news row by row
    final few = items.where((i) => !seen.containsKey(i.id)).length <= 8;
    for (final i in items) {
      if (_held.containsKey(i.id)) continue;
      final was = seen[i.id];
      if (was == null) {
        if (few) _enter(i.id, highlight: true);
      } else if (was != i.done) {
        _stayed.remove(i.id);
        _enter(i.id, highlight: false);
      }
      seen[i.id] = i.done;
    }
  }

  void dispose() {
    _hold?.cancel();
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    _held.clear();
    _folding.clear();
    _entering.clear();
    _stayed.clear();
  }
}

/// A row that folds away or unfolds in place, from wherever it is now, so it can turn around at any moment.
class FoldRow extends StatefulWidget {
  static const time = Duration(milliseconds: 220);

  final bool folding, entering, highlight;
  final Widget child;
  const FoldRow(
      {super.key, required this.folding, required this.entering, required this.highlight, required this.child});

  @override
  State<FoldRow> createState() => _FoldRowState();
}

class _FoldRowState extends State<FoldRow> with TickerProviderStateMixin {
  late final _open = AnimationController(vsync: this, duration: FoldRow.time, value: 1);
  late final _size = CurvedAnimation(parent: _open, curve: Curves.easeInOutCubic);
  late final _glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 900), value: 1);

  @override
  void initState() {
    super.initState();
    if (widget.folding) _open.reverse();
    if (widget.entering) _unfold(from: 0);
  }

  void _unfold({double? from}) {
    _open.forward(from: from);
    if (widget.highlight) _glow.forward(from: 0);
  }

  @override
  void didUpdateWidget(FoldRow old) {
    super.didUpdateWidget(old);
    if (widget.folding) {
      if (!old.folding) _open.reverse();
    } else if (widget.entering && !old.entering) {
      // moved here: from closed (the same element carries on after folding), or new to this place
      _unfold(from: 0);
    } else if (old.folding) {
      _unfold(); // taken back half way
    } else if (!widget.entering && old.entering) {
      _open.value = 1; // also when it had no chance to run (a hidden tab)
      _glow.value = 1;
    }
  }

  @override
  void dispose() {
    _size.dispose();
    _open.dispose();
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: _size,
      // the same widgets when open and when moving, so the row keeps its state; nothing is cut while it is open
      builder: (_, child) => ClipRect(
        clipBehavior: _open.value < 1 ? Clip.hardEdge : Clip.none,
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: _size.value,
          child: Opacity(opacity: _size.value, child: child),
        ),
      ),
      child: Stack(children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: FadeTransition(
                opacity: _glow.drive(Tween(begin: 0.55, end: 0.0).chain(CurveTween(curve: Curves.easeInQuad))),
                child: DecoratedBox(
                    decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(16))),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
