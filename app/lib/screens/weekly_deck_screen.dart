import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';

import '../catalog.dart';
import '../category_style.dart';
import '../logic.dart';
import '../product_image.dart';
import '../shopping.dart';
import '../ui.dart';
import '../weekly_deck.dart';

/// Opens "הסל של השבוע". The list changes only if the person ends with "הוסיפו לרשימה", in one change with one undo.
Future<void> openWeeklyDeck(BuildContext context, WeeklyDeck deck) async {
  Haptics.select();
  final messenger = ScaffoldMessenger.of(context);
  WeeklyDecks.instance.open(deck);
  final add = await Navigator.of(context).push(FluidRoute<bool>(builder: (_) => WeeklyDeckScreen(deck: deck)));
  if (add != true) return;
  final list = ShoppingList.instance;
  final asked = deck.taken.length;
  final added = deck.addTo(list);
  final back = WeeklyDecks.instance.added(deck);
  final n = added.length, there = asked - n;
  final text = n == 0
      ? 'הכל כבר ברשימה'
      : '${n == 1 ? 'מוצר אחד נוסף' : '$n מוצרים נוספו'} לרשימה'
          '${there == 0 ? '' : there == 1 ? ', אחד כבר היה בה' : ', $there כבר היו בה'}';
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      persist: false,
      content: Text(text),
      action: n == 0
          ? null
          : SnackBarAction(
              label: 'בטל',
              onPressed: () {
                WeeklyDeck.takeBack(list, added);
                back();
              },
            ),
    ));
}

String _amount(DeckCard c, double a) => c.byWeight ? kgText(a) : '${a.round()}';
String _products(int n) => n == 1 ? 'מוצר אחד' : '$n מוצרים';

Color _cardColor(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  return cs.brightness == Brightness.dark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest;
}

Widget _photo(DeckCard c, double size) {
  final tile = CategoryTile(icon: CategoryStyles.iconOfCat(c.cat), color: CategoryStyles.colorOfCat(c.cat), size: size);
  return c.code == null ? tile : ProductImage(code: c.code!, size: size, fallback: tile);
}

/// The category tile at the size of the photo, for a product without one: a calm plate with a smaller icon. As it
/// shrinks into the pile it turns into the small tile that lies there.
class _HeroTile extends StatelessWidget {
  final DeckCard card;
  final double size;
  final _Body? body;
  const _HeroTile({required this.card, required this.size, required this.body});

  @override
  Widget build(BuildContext context) {
    final color = CategoryStyles.colorOfCat(card.cat);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Color.lerp(color, Colors.white, 0.35)! : Color.lerp(color, Colors.black, 0.2)!;
    Widget tile(double small) => Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            // solid: on its way to the pile it passes over the buttons
            color: Color.alphaBlend(color.withValues(alpha: dark ? 0.22 : 0.12), _cardColor(context)),
            borderRadius: BorderRadius.circular(lerpDouble(20, size * 0.3, small)!),
          ),
          child: Transform.scale(
            scale: lerpDouble(1, 0.56 / 0.34, small)!,
            child: PIcon(CategoryStyles.iconOfCat(card.cat), size: size * 0.34, color: ink),
          ),
        );
    final b = body;
    if (b == null) return tile(0);
    return AnimatedBuilder(
        animation: b, builder: (_, __) => tile(((1 - b.scale) / (1 - _Pile.photo / size)).clamp(0.0, 1.0)));
  }
}

/// The invitation on an empty list: a fan of the first products, and how many are waiting.
class WeeklyDeckOffer extends StatelessWidget {
  final WeeklyDeck deck;
  final VoidCallback onOpen;
  const WeeklyDeckOffer({super.key, required this.deck, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final left = deck.length - deck.at, taken = deck.taken.length;
    final fan = deck.cards.skip(min(deck.at, max(0, deck.length - 3))).take(3).toList();
    return Container(
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      decoration: BoxDecoration(color: _cardColor(context), borderRadius: BorderRadius.circular(24)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ExcludeSemantics(
          child: SizedBox(
            width: 200,
            height: 104,
            child: Stack(alignment: Alignment.center, children: [
              // the first card in the middle, on top
              for (final (k, dx, turn) in const [(1, 60.0, 0.16), (2, -60.0, -0.16), (0, 0.0, 0.0)])
                if (k < fan.length)
                  Transform.translate(
                    offset: Offset(dx, k == 0 ? -4 : 6),
                    child: Transform.rotate(angle: turn, child: _MiniCard(child: _photo(fan[k], k == 0 ? 72 : 60))),
                  ),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        Text('הסל של השבוע בדקה', textAlign: TextAlign.center, style: display(context, 22)),
        const SizedBox(height: 6),
        Text(
          deck.at == 0
              ? '$left מוצרים שאתם קונים בדרך כלל, אחד אחרי השני. לוקחים או מדלגים, והרשימה מוכנה.'
              : left == 0
                  ? '${_products(taken)} מחכים בסל, נשאר רק להוסיף לרשימה.'
                  : 'עצרתם באמצע: ${taken == 0 ? 'הסל עוד ריק' : '${_products(taken)} בסל'}, '
                      '${left == 1 ? 'נשאר כרטיס אחד' : 'נשארו $left כרטיסים'}.',
          textAlign: TextAlign.center,
          style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(200, 48)),
          onPressed: onOpen,
          child: Text(deck.at == 0 ? 'מתחילים' : 'ממשיכים'),
        ),
      ]),
    );
  }
}

/// A photo as a small card with a hairline and a soft shadow, so that photos lying on each other stay apart.
class _MiniCard extends StatelessWidget {
  final Widget child;
  const _MiniCard({required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: _cardColor(context),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          boxShadow: kCardShadow,
        ),
        child: child,
      );
}

/// A card's place, size and tilt on four springs that share one ticker. It can be caught or sent elsewhere at any
/// moment and goes on from where it is, at the speed it has.
class _Body extends ChangeNotifier {
  _Body(TickerProvider vsync, {this.offset = Offset.zero, this.scale = 1, this.turn = 0}) {
    _ticker = vsync.createTicker(_tick);
  }

  late final Ticker _ticker;
  Offset offset;
  double scale, turn;
  List<SpringSimulation>? _springs;
  double _t = 0;
  VoidCallback? _then;

  static const _near = Tolerance(distance: 0.5, velocity: 8), _nearTurn = Tolerance(distance: 0.003, velocity: 0.03);

  void _tick(Duration d) {
    final s = _springs!;
    _t = d.inMicroseconds / 1e6;
    final done = s.every((x) => x.isDone(_t));
    offset = Offset(s[0].x(_t), s[1].x(_t));
    scale = s[2].x(_t);
    turn = s[3].x(_t);
    if (done) hold();
    notifyListeners();
    if (done) {
      final then = _then;
      _then = null;
      then?.call();
    }
  }

  void hold() {
    _springs = null;
    if (_ticker.isActive) _ticker.stop();
  }

  void place(Offset to, double tilt) {
    hold();
    _then = null;
    offset = to;
    turn = tilt;
    notifyListeners();
  }

  void springTo(Offset to,
      {double scale = 1, double turn = 0, Offset? velocity, SpringDescription? spring, VoidCallback? then}) {
    final s = _springs, k = spring ?? kSpring;
    final v = velocity ?? (s == null ? Offset.zero : Offset(s[0].dx(_t), s[1].dx(_t)));
    final (vs, vt) = s == null ? (0.0, 0.0) : (s[2].dx(_t), s[3].dx(_t));
    hold();
    _then = then;
    _t = 0;
    _springs = [
      SpringSimulation(k, offset.dx, to.dx, v.dx, tolerance: _near, snapToEnd: true),
      SpringSimulation(k, offset.dy, to.dy, v.dy, tolerance: _near, snapToEnd: true),
      SpringSimulation(k, this.scale, scale, vs, tolerance: _nearTurn, snapToEnd: true),
      SpringSimulation(k, this.turn, turn, vt, tolerance: _nearTurn, snapToEnd: true),
    ];
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// One product at a time, large: a swipe forward (left, as on the deals) takes it, back passes for now. The two
/// buttons do the same. What is taken lands in a small pile with the running total.
class WeeklyDeckScreen extends StatefulWidget {
  final WeeklyDeck deck;
  const WeeklyDeckScreen({super.key, required this.deck});

  @override
  State<WeeklyDeckScreen> createState() => _WeeklyDeckScreenState();
}

class _WeeklyDeckScreenState extends State<WeeklyDeckScreen> with TickerProviderStateMixin {
  WeeklyDeck get deck => widget.deck;

  /// How far a card travels before letting go commits it.
  static const _commit = 104.0;

  /// The softer spring of the hint on the first card.
  static final _hintSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 90, ratio: 1);

  final _bodies = <int, _Body>{}; // the card in hand, and those still on their way out
  final _landed = <int>{}; // taken cards that reached the pile
  late final _lag = AnimationController.unbounded(vsync: this); // how far the deck still has to rise after a card left
  final _areaKey = GlobalKey(), _pileKey = GlobalKey();
  Offset _heroCenter = Offset.zero;
  double _heroSize = 1;
  double _peek = 11; // how much of each card behind shows under the one before it
  double _width = 390;
  bool _summary = false;

  /// Runs just after the last card: the summary's button comes up where "לוקחים" was, and one more quick tap there
  /// must not add everything.
  late final _guard = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 500), animationBehavior: AnimationBehavior.preserve);
  bool _touched = false;

  /// +1 when "take" is to the right: forward in the reading direction, so left in Hebrew.
  double get _takeSide => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  @override
  void initState() {
    super.initState();
    _landed.addAll(deck.taken);
    _summary = deck.finished;
    _touched = deck.at > 0;
  }

  Animation<double>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_route != null) return;
    _route = ModalRoute.of(context)?.animation;
    _route?.addStatusListener(_arrived);
    if (_route?.isCompleted ?? false) _hint();
  }

  void _arrived(AnimationStatus s) {
    if (s == AnimationStatus.completed) _hint();
  }

  /// Once the screen is in, the first card leans towards "take" and back: it can be dragged, and that is the side.
  void _hint() {
    if (_touched || _summary || reduceMotion(context) || MediaQuery.accessibleNavigationOf(context)) return;
    _touched = true;
    final b = _body(deck.at);
    b.springTo(Offset(_takeSide * 58, 0),
        turn: _takeSide * 0.035, spring: _hintSpring, then: () => b.springTo(Offset.zero, spring: _hintSpring));
  }

  @override
  void dispose() {
    _route?.removeStatusListener(_arrived);
    for (final b in _bodies.values) {
      b.dispose();
    }
    _lag.dispose();
    _guard.dispose();
    super.dispose();
  }

  _Body _body(int i) => _bodies[i] ??= _Body(this);

  void _drop(int i) => _bodies.remove(i)?.dispose();

  /// 0 in place, 1 far enough to be out of the next card's way.
  double _away(_Body? b) => b == null ? 0 : (b.offset.distance / _commit).clamp(0.0, 1.0);

  /// Where the photo of the [nth] taken card (from 0) lies in the pile, as an offset from its place on the card.
  ({Offset offset, double scale, double turn})? _pilePlace(int nth) {
    final area = _areaKey.currentContext?.findRenderObject() as RenderBox?;
    final pile = _pileKey.currentContext?.findRenderObject() as RenderBox?;
    if (area == null || pile == null || !area.hasSize || !pile.hasSize) return null;
    final to = pile.localToGlobal(_Pile.center(min(nth, _Pile.shown - 1)));
    return (
      offset: to - area.localToGlobal(_heroCenter),
      scale: _Pile.photo / _heroSize,
      turn: _Pile.turnOf(nth),
    );
  }

  void _raise(double from) {
    if (reduceMotion(context)) {
      _lag.value = 0;
      return;
    }
    _lag.value = from;
    _lag.animateWith(SpringSimulation(kSpring, from, 0, 0, tolerance: const Tolerance(distance: 0.002, velocity: 0.02)));
  }

  void _decide(bool take, {Offset? velocity}) {
    if (deck.finished || _summary) return;
    _touched = true;
    final i = deck.at, b = _body(i);
    final lag = _lag.value + 1 - _away(b), nth = deck.taken.length;
    final still = reduceMotion(context);
    final side = take ? _takeSide : -_takeSide;
    setState(() => deck.decide(take));
    Haptics.commit();
    _raise(lag);

    final pile = take && !still ? _pilePlace(nth) : null;
    if (still || (take && pile == null)) {
      _drop(i);
      if (take) _landed.add(i);
      _left();
    } else if (take) {
      // a press gives it a small throw, so it goes out in an arc and drops into the basket
      b.springTo(pile!.offset,
          scale: pile.scale,
          turn: pile.turn,
          velocity: velocity ?? Offset(side * 1500, -1100),
          then: () => setState(() {
                _drop(i);
                _landed.add(i);
                _left();
              }));
    } else {
      b.springTo(Offset(side * _width * 1.5, b.offset.dy * 1.4 + 24),
          turn: side * 0.3,
          velocity: velocity ?? Offset(side * 700, 0),
          then: () => setState(() {
                _drop(i);
                _left();
              }));
    }
  }

  /// A card is out of the way; after the last one comes the summary.
  void _left() {
    if (!deck.finished || _bodies.isNotEmpty) return;
    _guard.forward(from: 0);
    _showSummary();
  }

  void _showSummary() {
    setState(() => _summary = true);
  }

  /// "סיום" before the last card.
  void _finishNow() {
    Haptics.select();
    for (final i in [..._bodies.keys]) {
      _drop(i);
    }
    _landed.addAll(deck.taken);
    _lag.value = 0;
    _showSummary();
  }

  void _backToCards() {
    Haptics.select();
    setState(() => _summary = false);
    if (deck.finished) _undo();
  }

  void _undo() {
    if (deck.at == 0) return;
    Haptics.select();
    final before = deck.at, lag = _lag.value - _away(_bodies[before]);
    final took = deck.undo()!;
    final i = deck.at;
    setState(() => _landed.remove(i));
    // the one that was in hand goes back under it
    final held = _bodies[before];
    held?.springTo(Offset.zero, then: () => setState(() => _drop(before)));
    if (reduceMotion(context)) {
      _drop(i);
      _drop(before);
      _raise(0);
      return;
    }
    if (!_bodies.containsKey(i)) {
      final from = took ? _pilePlace(deck.taken.length) : null;
      _bodies[i] = from == null
          ? _Body(this, offset: Offset((took ? _takeSide : -_takeSide) * _width * 1.2, 24), turn: took ? 0 : -_takeSide * 0.25)
          : _Body(this, offset: from.offset, scale: from.scale, turn: from.turn);
    }
    final b = _bodies[i]!;
    _raise(lag - 1 + _away(b));
    b.springTo(Offset.zero);
  }

  // ------------------------------------------------------------------ the finger
  Offset _start = Offset.zero, _from = Offset.zero;
  double _grab = 1; // held above the middle it leans one way, below it the other, as a real card
  bool _armed = false;

  void _dragStart(int i, DragStartDetails e) {
    if (i != deck.at) return;
    _touched = true;
    final b = _body(i)..hold();
    _start = e.globalPosition;
    _from = b.offset;
    _grab = b.turn.abs() > 0.02 && b.offset.dx.abs() > 1
        ? (b.turn.sign * b.offset.dx.sign) // caught on its way back: keeps its lean
        : e.localPosition.dy < _heroCenter.dy * 1.6
            ? 1
            : -1;
    _armed = b.offset.dx.abs() >= _commit;
  }

  void _dragUpdate(int i, DragUpdateDetails e) {
    if (i != deck.at) return;
    final to = _from + e.globalPosition - _start;
    _body(i).place(to, _grab * to.dx / _width * 0.24);
    final armed = to.dx.abs() >= _commit;
    if (armed != _armed) {
      _armed = armed;
      if (armed) Haptics.select();
    }
  }

  void _dragEnd(int i, Offset v) {
    if (i != deck.at) return;
    _armed = false;
    final b = _body(i);
    // where it would coast to: a short flick counts, and one thrown back doesn't
    final coast = b.offset.dx + v.dx * 0.16;
    if (coast.abs() >= _commit && (b.offset.dx == 0 || coast.sign == b.offset.dx.sign)) {
      return _decide(coast.sign == _takeSide, velocity: v);
    }
    if (reduceMotion(context)) return b.place(Offset.zero, 0);
    b.springTo(Offset.zero, velocity: v);
  }

  /// The system took the gesture away: never a decision.
  void _dragCancel(int i) {
    if (i != deck.at) return;
    _armed = false;
    final b = _body(i);
    if (b.offset == Offset.zero) return;
    reduceMotion(context) ? b.place(Offset.zero, 0) : b.springTo(Offset.zero);
  }

  // ------------------------------------------------------------------ building
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          child: _summary
              ? _Summary(
                  key: const ValueKey('summary'),
                  deck: deck,
                  onAdd: () {
                    if (_guard.isAnimating) return;
                    Haptics.commit();
                    Navigator.of(context).pop(true);
                  },
                  onClose: () {
                    if (!_guard.isAnimating) Navigator.of(context).pop();
                  },
                  onBack: () {
                    if (!_guard.isAnimating) _backToCards();
                  },
                )
              : ClipRect(key: const ValueKey('cards'), child: _cards()),
        ),
      ),
    );
  }

  Widget _cards() {
    // painted from the bottom up, so a card on its way to the pile passes over the bar and not under it
    return Column(verticalDirection: VerticalDirection.up, children: [
      _BasketBar(deck: deck, landed: [for (final i in deck.taken) if (_landed.contains(i)) i], pileKey: _pileKey, heroSize: _heroSize),
      _controls(),
      Expanded(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, _undoBelow ? 34 : 14),
          child: LayoutBuilder(key: _areaKey, builder: (context, box) => _stack(box.biggest)),
        ),
      ),
      _header(),
    ]);
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          IconButton(
            tooltip: 'סגירה',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).pop(),
          ),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('הסל של השבוע', maxLines: 1, style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
          if (!_undoBelow) _undoButton(),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: deck.taken.isEmpty ? null : _finishNow,
            child: const Text('סיום'),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: ExcludeSemantics(child: _Progress(deck: deck)),
        ),
      ]),
    );
  }

  /// Between the two buttons, in reach of the thumb; with large text on a narrow phone they need all the width.
  bool get _undoBelow => roomyRow(context, need: 300);

  Widget _undoButton() => IconButton(
        tooltip: 'ביטול הכרטיס האחרון',
        icon: const Icon(Icons.undo_rounded),
        onPressed: deck.at == 0 ? null : _undo,
      );

  Widget _controls() {
    final top = deck.finished ? null : _body(deck.at);
    // each button swells as the card nears its side: the swipe and the button are one action
    Widget swell(double side, Widget child) => Expanded(
          child: AnimatedBuilder(
            animation: top ?? kAlwaysDismissedAnimation,
            builder: (_, c) {
              final x = top == null ? 0.0 : (top.offset.dx * side / _commit).clamp(-1.0, 1.0);
              return Transform.scale(scale: 1 + (x > 0 ? 0.05 * x : 0.04 * x), child: c);
            },
            child: child,
          ),
        );
    final cs = Theme.of(context).colorScheme;
    final roomy = roomyRow(context, need: 340);
    Widget label(IconData icon, String text) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (roomy) ...[Icon(icon, size: 22), const SizedBox(width: 8)],
          Flexible(
            // shrinks rather than breaks inside a word
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(text, maxLines: 1, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
        ]);
    ButtonStyle style(Color bg, Color fg) => FilledButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          minimumSize: const Size(48, 56),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Row(children: [
        swell(
          -_takeSide,
          FilledButton(
            style: style(cs.surfaceContainerHighest, cs.onSurface),
            onPressed: deck.finished ? null : () => _decide(false),
            child: label(Icons.close_rounded, 'לא עכשיו'),
          ),
        ),
        _undoBelow
            ? Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: _undoButton())
            : const SizedBox(width: 8),
        swell(
          _takeSide,
          FilledButton(
            style: style(kTakeGreen, Colors.white),
            onPressed: deck.finished ? null : () => _decide(true),
            child: label(Icons.shopping_basket_rounded, 'לוקחים'),
          ),
        ),
      ]),
    );
  }

  Widget _stack(Size size) {
    _width = size.width + 40;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    // the photo takes what the words leave; with large text on a small phone the words scroll under a smaller one
    final forPhoto = size.height - 16 - 236 * scale;
    // words that scroll run to the card's edge, and those of the next cards would show under it
    _peek = _undoBelow && forPhoto >= 96 ? 11 : 0;
    _heroSize = min(size.width - 32, max(96.0, forPhoto));
    _heroCenter = Offset(size.width / 2, 16 + _heroSize / 2);
    final top = deck.at;
    final shown = [
      for (var i = min(deck.length - 1, top + 3); i >= top; i--) i, // the one furthest back is only fading in
      for (final i in _bodies.keys.toList()..sort((a, b) => b.compareTo(a)))
        if (i < top) i,
    ];
    return Stack(clipBehavior: Clip.none, children: [
      for (final i in shown) Positioned.fill(key: ValueKey(i), child: _slot(i, size)),
    ]);
  }

  Widget _slot(int i, Size size) {
    final top = deck.at, hand = i == top;
    final body = hand ? _body(i) : _bodies[i];
    final front = deck.finished ? null : _body(top);
    final card = _Card(
      deck: deck,
      index: i,
      heroSize: _heroSize,
      body: body,
      takeSide: _takeSide,
      commit: _commit,
      hand: hand,
      onStep: (up) => setState(() => deck.step(i, up)),
      onComplete: (n) => setState(() => deck.amounts[i] += n),
      onTake: () => _decide(true),
      onSkip: () => _decide(false),
    );
    return AnimatedBuilder(
      animation: Listenable.merge([_lag, body, front]),
      builder: (_, child) {
        // how deep in the deck: the cards behind rise as the front one is drawn away
        final depth = i < top ? 0.0 : max(0.0, i - top - (hand ? 0 : _away(front)) + _lag.value);
        final b = body;
        return Opacity(
          opacity: (3 - depth).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, _peek * depth),
            child: Transform.scale(
              scale: 1 - 0.05 * depth,
              alignment: Alignment.bottomCenter,
              child: Transform(
                origin: _heroCenter,
                transform: Matrix4.translationValues(b?.offset.dx ?? 0, b?.offset.dy ?? 0, 0)
                  ..rotateZ(b?.turn ?? 0)
                  ..scaleByDouble(b?.scale ?? 1, b?.scale ?? 1, 1, 1),
                child: child,
              ),
            ),
          ),
        );
      },
      child: IgnorePointer(
        ignoring: !hand,
        child: ExcludeSemantics(
          excluding: !hand,
          child: GestureDetector(
            onHorizontalDragStart: (e) => _dragStart(i, e),
            onHorizontalDragUpdate: (e) => _dragUpdate(i, e),
            onHorizontalDragEnd: (e) => _dragEnd(i, e.velocity.pixelsPerSecond),
            onHorizontalDragCancel: () => _dragCancel(i),
            child: RepaintBoundary(child: card),
          ),
        ),
      ),
    );
  }
}

/// A thin segment per card: green when taken, grey when passed.
class _Progress extends StatelessWidget {
  final WeeklyDeck deck;
  const _Progress({required this.deck});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(children: [
      for (var i = 0; i < deck.length; i++)
        Expanded(
          child: AnimatedContainer(
            duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 220),
            height: 4,
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            decoration: BoxDecoration(
              color: i < deck.at
                  ? (deck.choices[i] ? saveGreen(context) : cs.outline)
                  : i == deck.at
                      ? cs.onSurface
                      : cs.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
    ]);
  }
}

class _Card extends StatelessWidget {
  final WeeklyDeck deck;
  final int index;
  final double heroSize;
  final _Body? body;
  final double takeSide, commit;
  final bool hand;
  final void Function(bool up) onStep;
  final void Function(int n) onComplete;
  final VoidCallback onTake, onSkip;
  const _Card(
      {required this.deck,
      required this.index,
      required this.heroSize,
      required this.body,
      required this.takeSide,
      required this.commit,
      required this.hand,
      required this.onStep,
      required this.onComplete,
      required this.onTake,
      required this.onSkip});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final c = deck.cards[index], amount = deck.amounts[index];
    final price = deck.priceOf(index);
    final deal = price?.ep.deal, saving = realSaving(price);
    final need = deck.missingForDeal(index, price);
    final many = c.byWeight ? amount != 1 : amount > 1;
    final per = price == null
        ? null
        : deal != null && deal.buyQty > 1
            ? (need > 0 ? null : offerText(deal)) // the line below says it
            : c.byWeight
                ? '${nis(price.ep.price)} לק״ג'
                : many
                    ? '${nis(price.ep.price)} ליחידה'
                    : null;
    final off = saving == null ? null : '−${pctText(saving.pct)}';

    // the words and the card itself dissolve as it shrinks into the pile; the photo is what lands there
    Widget chrome(Widget child) => body == null
        ? child
        : AnimatedBuilder(
            animation: body!,
            builder: (_, child) => Opacity(opacity: (1 - (1 - body!.scale) * 2.2).clamp(0.0, 1.0), child: child),
            child: child,
          );

    final tile = _HeroTile(card: c, size: heroSize, body: body);
    final words = Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ExcludeSemantics(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(c.name,
                maxLines: roomyRow(context, need: 300) ? 2 : 5, // the card scrolls then: the whole name
                overflow: TextOverflow.ellipsis,
                style: tt.titleLarge?.copyWith(fontSize: 24, fontWeight: FontWeight.w700, height: 1.2)),
            const SizedBox(height: 6),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                    switch (c.why) {
                      DeckWhy.due => Icons.history_rounded,
                      DeckWhy.deal => Icons.local_offer_outlined,
                      DeckWhy.usual => Icons.repeat_rounded,
                    },
                    size: 18,
                    color: cs.onSurfaceVariant),
              ),
              const SizedBox(width: 6),
              Expanded(child: Text(c.reason, style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant))),
            ]),
          ]),
        ),
        const Spacer(),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            ExcludeSemantics(
              child: price == null
                  ? Text('בלי מחיר', style: tt.bodyLarge?.copyWith(color: cs.onSurfaceVariant))
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
                        FittedBox(fit: BoxFit.scaleDown, child: RollingPrice(price.cost, style: display(context, 36))),
                        if (saving != null)
                          Text(nis(price.cost + saving.saved),
                              style: TextStyle(
                                  fontSize: 16,
                                  color: cs.onSurfaceVariant,
                                  decoration: TextDecoration.lineThrough,
                                  decorationColor: cs.onSurfaceVariant)),
                      ]),
                      if (per != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(per, style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                        ),
                    ]),
            ),
            _Stepper(
              text: _amount(c, amount),
              spoken: '${_amount(c, amount)}${price == null ? '' : ', ${nis(price.cost)}'}',
              onLess: amount <= (c.byWeight ? 0.25 : 1) ? null : () => onStep(false),
              onMore: () => onStep(true),
            ),
          ],
        ),
        if (need > 0)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: saveGreen(context),
                minimumSize: const Size(48, 48),
                padding: EdgeInsets.zero,
              ),
              onPressed: () {
                Haptics.commit();
                onComplete(need);
              },
              child: Text('הוסיפו $need וקבלו ${offerText(deal!)}\u00A0‹', // as on the list
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
      ]),
    );

    final spoken = [
      'כרטיס ${index + 1} מתוך ${deck.length}',
      c.name,
      c.reason,
      if (price == null) 'בלי מחיר' else '${many || c.byWeight ? '${_amount(c, amount)}, ' : ''}${nis(price.cost)}',
      if (saving != null) 'במבצע, הנחה ${saving.pct.round()} אחוז, במקום ${nis(price!.cost + saving.saved)}',
      if (deal != null && deal.buyQty > 1) offerText(deal),
    ].join('. ');

    return Semantics(
      container: true,
      explicitChildNodes: true,
      // the next card is read out as it comes up; a new amount is read by the stepper alone
      liveRegion: hand && amount == c.usual,
      label: spoken,
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'לוקחים'): onTake,
        const CustomSemanticsAction(label: 'לא עכשיו'): onSkip,
      },
      child: Stack(children: [
        Positioned.fill(
          child: chrome(DecoratedBox(
            decoration: BoxDecoration(
              color: _cardColor(context),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                  color: MediaQuery.highContrastOf(context) ? cs.outline : cs.outlineVariant.withValues(alpha: 0.6)),
              boxShadow: kCardShadow,
            ),
          )),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: CustomScrollView(
          primary: false,
          physics: const ClampingScrollPhysics(), // moves only when large text doesn't fit
          slivers: [
            SliverToBoxAdapter(
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Stack(children: [
                    Center(
                        child: c.code == null
                            ? tile
                            : ProductImage(code: c.code!, size: heroSize, large: true, fallback: tile)),
                    if (off != null)
                      PositionedDirectional(
                        top: 0,
                        start: 16,
                        child: chrome(Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(14)),
                          child: Text(off,
                              textDirection: TextDirection.ltr,
                              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3), // large already
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: cs.onSecondaryContainer)),
                        )),
                      ),
                  ]),
                ),
              ),
            ),
            SliverFillRemaining(hasScrollBody: false, child: chrome(words)),
          ],
          ),
        ),
        if (body case final b?) ...[
          _Stamp(body: b, side: takeSide, commit: commit, color: kTakeGreen, icon: Icons.shopping_basket_rounded, text: 'לוקחים'),
          _Stamp(body: b, side: -takeSide, commit: commit, color: kPassGrey, icon: Icons.close_rounded, text: 'לא עכשיו'),
        ],
      ]),
    );
  }
}

/// What letting go would do, on the edge of the card that stays in view. It grows with the drag and is solid once
/// the card is far enough.
class _Stamp extends StatelessWidget {
  final _Body body;
  final double side, commit;
  final Color color;
  final IconData icon;
  final String text;
  const _Stamp(
      {required this.body,
      required this.side,
      required this.commit,
      required this.color,
      required this.icon,
      required this.text});

  @override
  Widget build(BuildContext context) {
    final edge = side < 0 ? Alignment.topRight : Alignment.topLeft;
    return Positioned(
      top: 16,
      left: side < 0 ? null : 16,
      right: side < 0 ? 16 : null,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: body,
            builder: (_, child) {
              final t = (body.offset.dx * side / commit).clamp(0.0, 1.0);
              // gone before the card is small
              final o = (t * 5).clamp(0.0, 1.0) * (1 - (1 - body.scale) * 2.2).clamp(0.0, 1.0);
              if (o == 0) return const SizedBox.shrink();
              return Opacity(
                opacity: o,
                child: Transform.scale(scale: 0.6 + 0.4 * t, alignment: edge, child: child),
              );
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(18)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, color: Colors.white, size: 26),
                const SizedBox(width: 8),
                Text(text,
                    textScaler: TextScaler.noScaling, // already large
                    style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  final String text, spoken;
  final VoidCallback? onLess;
  final VoidCallback onMore;
  const _Stepper({required this.text, required this.spoken, required this.onLess, required this.onMore});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(16)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'פחות',
          icon: const Icon(Icons.remove_rounded),
          onPressed: onLess == null
              ? null
              : () {
                  Haptics.select();
                  onLess!();
                },
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 32),
          child: Semantics(
            liveRegion: true,
            label: spoken,
            excludeSemantics: true,
            child: Text(text,
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
        ),
        IconButton(
          tooltip: 'עוד',
          icon: const Icon(Icons.add_rounded),
          onPressed: () {
            Haptics.select();
            onMore();
          },
        ),
      ]),
    );
  }
}

/// A sum that counts up or down to its new value, from wherever it is now.
class RollingPrice extends StatelessWidget {
  final double value;
  final TextStyle style;
  final double? from; // where it starts when it first appears; null = no roll
  const RollingPrice(this.value, {super.key, required this.style, this.from});

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    final text = nis(value);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: still ? value : from ?? value, end: value),
      duration: still ? Duration.zero : const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => Text(
        // whole shekels on the way, agorot only when it stops: the digits that matter are the ones that move
        (v - value).abs() < 0.005 ? text : nis(v.roundToDouble()),
        semanticsLabel: text,
        maxLines: 1,
        style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}

/// The last few photos taken, lying on each other.
class _Pile extends StatelessWidget {
  static const shown = 4, photo = 42.0, _step = 20.0, _pad = 5.0;
  static const width = photo + _step * (shown - 1) + _pad * 2, height = photo + _pad * 2;

  /// In physical coordinates, so the flight and the pile agree in both directions.
  static Offset center(int slot) => Offset(_pad + photo / 2 + slot * _step, height / 2);
  static double turnOf(int nth) => const [-0.10, 0.07, -0.04, 0.11][nth % 4];

  final List<DeckCard> cards;

  /// The photos are the ones just seen large, scaled down: they are loaded already, so nothing blinks on landing.
  final double heroSize;
  const _Pile({super.key, required this.cards, required this.heroSize});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final first = max(0, cards.length - shown);
    final still = reduceMotion(context);
    return SizedBox(
      width: width,
      height: height,
      child: cards.isEmpty
          ? Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: photo,
                height: photo,
                margin: const EdgeInsets.only(left: _pad),
                decoration:
                    BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(photo * 0.3)),
                child: Icon(Icons.shopping_basket_outlined, size: 22, color: cs.onSurfaceVariant),
              ),
            )
          : Stack(clipBehavior: Clip.none, children: [
              for (var k = first; k < cards.length; k++)
                AnimatedPositioned(
                  key: ValueKey(cards[k].key),
                  duration: still ? Duration.zero : const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  left: _pad + (k - first) * _step,
                  top: _pad,
                  child: Transform.rotate(
                    angle: turnOf(k),
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(photo * 0.3),
                        color: _cardColor(context),
                      ),
                      // the edge keeps white photos apart from each other and from the bar
                      foregroundDecoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(photo * 0.3),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: _tile(cards[k]),
                    ),
                  ),
                ),
            ]),
    );
  }

  Widget _tile(DeckCard c) => c.code == null || heroSize < photo
      ? _photo(c, photo)
      : SizedBox.square(
          dimension: photo,
          child: FittedBox(
            child: ProductImage(
                code: c.code!,
                size: heroSize,
                large: true,
                fallback: CategoryTile(
                    icon: CategoryStyles.iconOfCat(c.cat), color: CategoryStyles.colorOfCat(c.cat), size: heroSize)),
          ),
        );
}

/// The running basket: the sum, what it saves, and the pile the cards land in.
class _BasketBar extends StatelessWidget {
  final WeeklyDeck deck;
  final List<int> landed;
  final GlobalKey pileKey;
  final double heroSize;
  const _BasketBar({required this.deck, required this.landed, required this.pileKey, required this.heroSize});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final b = deck.basket, n = b.rows.length;
    final quiet = TextStyle(fontSize: 14, color: cs.onSurfaceVariant);
    return Container(
      color: _cardColor(context),
      padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 16, 10),
      child: Row(children: [
        Expanded(
          child: n == 0
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('הסל עוד ריק', maxLines: 1, style: Theme.of(context).textTheme.titleMedium)),
                  if (deck.at == 0 && roomyRow(context, need: 300))
                    Text(
                      Directionality.of(context) == TextDirection.rtl
                          ? 'מחליקים שמאלה ולוקחים'
                          : 'מחליקים ימינה ולוקחים',
                      style: quiet),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: RollingPrice(b.total, from: 0, style: display(context, 24)),
                  ),
                  const SizedBox(height: 3),
FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: _products(n)),
                      if (b.saved > 0.004)
                        TextSpan(
                            text: ' · חוסכים ${nis(b.saved)}',
                            style: TextStyle(color: saveGreen(context), fontWeight: FontWeight.w600)),
                    ]),
                    style: quiet,
                  )),
                ]),
        ),
        const SizedBox(width: 12),
        ExcludeSemantics(child: _Pile(key: pileKey, heroSize: heroSize, cards: [for (final i in landed) deck.cards[i]])),
      ]),
    );
  }
}

/// The end: how many, how much, what is on deal, and the one button that writes to the list.
class _Summary extends StatelessWidget {
  final WeeklyDeck deck;
  final VoidCallback onAdd, onClose, onBack;
  const _Summary({super.key, required this.deck, required this.onAdd, required this.onClose, required this.onBack});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final b = deck.basket, n = b.rows.length, left = deck.length - deck.at;
    final onDeal = [for (final r in b.rows) if (realSaving(r.$2) != null) r];
    final rest = [for (final r in b.rows) if (realSaving(r.$2) == null) r];
    final quiet = tt.bodyLarge?.copyWith(color: cs.onSurfaceVariant);
    return Column(children: [
      Expanded(
        child: ListView(
          physics: kScrollPhysics,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Transform.translate(
                offset: Offset(Directionality.of(context) == TextDirection.rtl ? 12 : -12, 0),
                child: IconButton(tooltip: 'סגירה', icon: const Icon(Icons.close_rounded), onPressed: onClose),
              ),
            ),
            const SizedBox(height: 8),
            Text(n == 0 ? 'הסל נשאר ריק' : 'הסל מוכן', style: tt.titleMedium),
            const SizedBox(height: 6),
            if (n == 0)
              Text('לא בחרתם מוצרים הפעם, והרשימה לא השתנתה.', style: quiet)
            else ...[
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: RollingPrice(b.total, from: 0, style: display(context, 52, weight: FontWeight.w800)),
              ),
              const SizedBox(height: 8),
              Text(
                  '${_products(n)}, הערכה לפי מחירי היום'
                  '${b.unpriced == 0 ? '' : b.unpriced == 1 ? ' (אחד בלי מחיר)' : ' (${b.unpriced} בלי מחיר)'}',
                  style: quiet),
              if (onDeal.isNotEmpty) ...[
                const SizedBox(height: 24),
                _head(context, 'במבצע עכשיו', 'חוסכים ${nis(b.saved)}'),
                _Tiles(deck: deck, rows: onDeal, from: 0),
              ],
              if (rest.isNotEmpty) ...[
                const SizedBox(height: 24),
                if (onDeal.isNotEmpty) _head(context, 'שאר הסל', null),
                _Tiles(deck: deck, rows: rest, from: onDeal.length),
              ],
            ],
          ],
        ),
      ),
      Container(
        width: double.infinity,
        color: _cardColor(context),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 56),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, fontFamily: 'Roboto'),
            ),
            onPressed: n == 0 ? onClose : onAdd,
            child: Text(n == 0 ? 'חזרה לרשימה' : 'הוסיפו לרשימה', textAlign: TextAlign.center),
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: onBack,
            child: Text(
                left == 0
                    ? 'חזרה לכרטיס האחרון'
                    : left == 1
                        ? 'עוד כרטיס אחד'
                        : 'עוד $left כרטיסים',
                textAlign: TextAlign.center),
          ),
        ]),
      ),
    ]);
  }

  Widget _head(BuildContext context, String title, String? green) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          if (green != null)
            Text(green,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(color: saveGreen(context), fontWeight: FontWeight.w700)),
        ]),
      );
}

/// The basket as small cards, photo first, three to a row (fewer with large text).
class _Tiles extends StatelessWidget {
  final WeeklyDeck deck;
  final List<(int, BasketPrice?)> rows;
  final int from; // how many tiles come before these, for the entrance
  const _Tiles({required this.deck, required this.rows, required this.from});

  @override
  Widget build(BuildContext context) {
    const gap = 10.0;
    return LayoutBuilder(builder: (context, box) {
      final per = (box.maxWidth / (108 * MediaQuery.textScalerOf(context).scale(14) / 14)).floor().clamp(1, 5);
      return Column(children: [
        for (var r = 0; r < rows.length; r += per)
          Padding(
            padding: EdgeInsets.only(top: r == 0 ? 0 : gap),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var k = r; k < r + per; k++) ...[
                  if (k > r) const SizedBox(width: gap),
                  Expanded(
                    child: k >= rows.length
                        ? const SizedBox.shrink()
                        : Appear(index: from + k, child: _tile(context, rows[k].$1, rows[k].$2)),
                  ),
                ],
              ]),
            ),
          ),
      ]);
    });
  }

  Widget _tile(BuildContext context, int i, BasketPrice? price) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final c = deck.cards[i], a = deck.amounts[i];
    final saved = realSaving(price) != null;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: _cardColor(context), borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: ExcludeSemantics(child: _photo(c, 72))),
          const SizedBox(height: 8),
          Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: tt.bodySmall?.copyWith(height: 1.25)),
          const Spacer(),
          const SizedBox(height: 4),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
            if (price != null)
              Text(nis(price.cost),
                  style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700, color: saved ? saveGreen(context) : null)),
            if (c.byWeight || a > 1)
              Text(c.byWeight ? kgText(a) : '×${a.round()}',
                  textDirection: c.byWeight ? null : TextDirection.ltr,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ]),
        ]),
      ),
    );
  }
}
