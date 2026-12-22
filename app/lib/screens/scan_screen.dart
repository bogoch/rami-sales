import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../quick_add.dart';
import '../scan_gate.dart';
import '../ui.dart';
import 'scan_list.dart';

/// Where barcodes come from: the camera, or a stand-in where there is none (tests, screenshots).
abstract class ScanSource {
  /// Every sighting of a product barcode, again and again while it is in view.
  Stream<String> get codes;

  /// What is seen, with the frame to aim at drawn on it at [frame].
  Widget view(BuildContext context, Alignment frame);
  void toggleTorch();
  void dispose();
}

/// Opens the camera; tests put their own source here.
ScanSource Function() openScanSource = _Camera.new;

class _Camera implements ScanSource {
  final _ctl = MobileScannerController(
    formats: const [BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.upcE, BarcodeFormat.code128],
  );
  final _codes = StreamController<String>();

  /// The view's size on the screen, and the middle of the frame in it.
  Size _view = Size.zero;
  Offset _aim = Offset.zero;

  @override
  Stream<String> get codes => _codes.stream;

  @override
  void toggleTorch() => _ctl.toggleTorch();

  @override
  void dispose() {
    _ctl.dispose();
    _codes.close();
  }

  void _onDetect(BarcodeCapture capture) {
    final code = aimedAt([for (final b in capture.barcodes) (code: b.rawValue, corners: b.corners)],
        inPicture(_aim, view: _view, picture: capture.size));
    if (code != null && !_codes.isClosed) _codes.add(code);
  }

  @override
  Widget view(BuildContext context, Alignment frame) => LayoutBuilder(builder: (context, box) {
        _view = box.biggest;
        _aim = frameCentre(_view, frame);
        return MobileScanner(
          controller: _ctl,
          fit: BoxFit.cover, // [inPicture] counts on it
          onDetect: _onDetect,
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                error.errorCode == MobileScannerErrorCode.permissionDenied
                    ? 'אין הרשאה למצלמה. אפשר לאשר אותה בהגדרות הטלפון.'
                    : 'המצלמה לא זמינה כרגע.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        );
      });
}

const _frameSize = Size(260, 150);

/// The middle of the frame that is drawn at [frame] in a [view] of this size.
Offset frameCentre(Size view, Alignment frame) => frame.inscribe(_frameSize, Offset.zero & view).center;

/// Full-screen camera that returns the first product barcode it reads (or null if closed).
Future<String?> scanBarcode(BuildContext context) =>
    Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _ScanScreen(), fullscreenDialog: true));

/// The camera stays open for one product after another, until "סיימתי". [onCode] handles each new scan, one at a
/// time and in order, and returns its card. [countText] is the running count, e.g. "נוספו 3".
/// Returns once the camera is really closed, so that opening it again never meets the old one.
Future<void> scanMany(BuildContext context,
    {required Future<QuickResult> Function(String code) onCode,
    required String Function(int) countText,
    ScanCosts? costs}) async {
  final route = MaterialPageRoute<void>(
      builder: (_) => ScanManyScreen(onCode: onCode, countText: countText, costs: costs), fullscreenDialog: true);
  Navigator.of(context).push(route);
  await route.completed; // it slid away
  await WidgetsBinding.instance.endOfFrame; // and was taken down
}

class _ScanScreen extends StatefulWidget {
  const _ScanScreen();

  @override
  State<_ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<_ScanScreen> {
  final _source = openScanSource();
  late final StreamSubscription<String> _sub;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _sub = _source.codes.listen(_onCode);
  }

  @override
  void dispose() {
    _sub.cancel();
    _source.dispose();
    super.dispose();
  }

  void _onCode(String code) {
    if (_done || !mounted) return;
    _done = true;
    Haptics.commit();
    Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: _scanBar('סריקת ברקוד', _source),
        body: Stack(fit: StackFit.expand, children: [
          _source.view(context, Alignment.center),
          const _Frame(),
          const Positioned(left: 24, right: 24, bottom: 48, child: _Hint()),
        ]),
      );
}

AppBar _scanBar(String title, ScanSource source, {Widget? leading}) => AppBar(
      leading: leading,
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text(title),
      actions: [
        IconButton(
          tooltip: 'פנס',
          icon: const Icon(Icons.flashlight_on_outlined),
          onPressed: source.toggleTorch,
        ),
      ],
    );

class _Frame extends StatelessWidget {
  final Alignment alignment;
  const _Frame({this.alignment = Alignment.center});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Align(
          alignment: alignment,
          child: Container(
            width: _frameSize.width,
            height: _frameSize.height,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 2.5),
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
      );
}

class _Hint extends StatelessWidget {
  const _Hint();

  @override
  Widget build(BuildContext context) => const Text(
        'כוונו את הברקוד של המוצר למסגרת',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.white, fontSize: 16),
      );
}

class ScanManyScreen extends StatefulWidget {
  final Future<QuickResult> Function(String code) onCode;
  final String Function(int) countText;

  /// Prices the list of what was scanned.
  final ScanCosts? costs;

  /// Time since the screen opened; tests bring their own clock.
  final Duration Function()? clock;
  const ScanManyScreen({super.key, required this.onCode, required this.countText, this.costs, this.clock});

  @override
  State<ScanManyScreen> createState() => _ScanManyScreenState();
}

class _ScanManyScreenState extends State<ScanManyScreen> with SingleTickerProviderStateMixin {
  /// Above the middle: the cards come up from below.
  static const _frame = Alignment(0, -0.6);
  final _source = openScanSource();
  final _gate = ScanGate();
  final _log = QuickLog(brief: true);
  final _scroll = ScrollController();
  final _watch = Stopwatch()..start();

  /// The list of what was scanned: 0 closed, 1 open.
  late final _open = AnimationController(vsync: this);
  final _listScroll = ScrollController();
  final _listKey = GlobalKey();

  /// Where it is or is going to.
  bool _listOpen = false;
  late final StreamSubscription<String> _sub;

  /// Scans wait here for the one before them.
  Future<void> _queue = Future.value();

  @override
  void initState() {
    super.initState();
    _sub = _source.codes.listen(_onCode);
  }

  @override
  void dispose() {
    _sub.cancel();
    _source.dispose();
    _scroll.dispose();
    _listScroll.dispose();
    _open.dispose();
    _log.dispose();
    super.dispose();
  }

  void _onCode(String code) {
    if (!_gate.see(code, widget.clock?.call() ?? _watch.elapsed)) return;
    Haptics.commit(); // at once: the product can be put down
    _queue = _queue.then((_) => _handle(code));
  }

  Future<void> _handle(String code) async {
    try {
      final r = await widget.onCode(code);
      if (!mounted) return;
      _log.add(r, barcode: code);
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e, s) {
      // one bad scan must not stop the ones after it
      FlutterError.reportError(FlutterErrorDetails(exception: e, stack: s, library: 'scan'));
    }
  }

  @override
  Widget build(BuildContext context) {
    // its own messages: what the screens below have to say would cover the cards
    return PopScope(
      canPop: !_listOpen, // back closes the list first
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _slide(false);
      },
      child: ScaffoldMessenger(
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: _scanBar('סריקת מוצרים', _source, leading: CloseButton(onPressed: () => Navigator.of(context).pop())),
        body: LayoutBuilder(
          builder: (context, box) => Stack(fit: StackFit.expand, children: [
            _source.view(context, _frame),
            const _Frame(alignment: _frame),
            Align(
              alignment: Alignment.bottomCenter,
              child: ListenableBuilder(
                listenable: _log,
                builder: (context, _) => Column(mainAxisSize: MainAxisSize.min, children: [
                  if (_log.results.isEmpty)
                    const Padding(padding: EdgeInsets.fromLTRB(24, 0, 24, 24), child: _Hint())
                  else
                    Flexible(child: _panel(context, box.maxHeight)),
                  _bar(context),
                ]),
              ),
            ),
          ]),
        ),
      ),
      ),
    );
  }

  /// The cards, or the list in their place, sliding up from behind the bar.
  Widget _panel(BuildContext context, double height) => AnimatedBuilder(
        animation: _open,
        child: _sheet(context, height * 0.5),
        builder: (context, sheet) => _open.value == 0 && !_listOpen
            ? ConstrainedBox(constraints: BoxConstraints(maxHeight: height * 0.5), child: _cards())
            : ClipRect(
                child: Align(alignment: Alignment.topCenter, heightFactor: _open.value.clamp(0, 1), child: sheet)),
      );

  Widget _sheet(BuildContext context, double maxHeight) => GestureDetector(
        onVerticalDragUpdate: (d) => _drag(d.delta.dy),
        onVerticalDragEnd: (d) => _release(d.velocity.pixelsPerSecond.dy),
        onVerticalDragCancel: () => _release(0),
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n is OverscrollNotification && n.dragDetails != null && n.overscroll < 0) _drag(-n.overscroll);
            if (n is ScrollEndNotification && _open.value < 1 && _listOpen && !_open.isAnimating) {
              _release(n.dragDetails?.velocity.pixelsPerSecond.dy ?? 0);
            }
            return false;
          },
          child: Material(
            key: _listKey,
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Container(
                    width: 32,
                    height: 4,
                    decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.outline, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                Flexible(child: ScanList(log: _log, costs: widget.costs, controller: _listScroll)),
              ]),
            ),
          ),
        ),
      );

  /// Opens or closes the list from where it is now.
  void _slide(bool open, {double velocity = 0}) {
    setState(() => _listOpen = open);
    if (reduceMotion(context)) {
      _open.value = open ? 1 : 0;
    } else {
      _open.animateWith(SpringSimulation(kSpring, _open.value, open ? 1 : 0, velocity, snapToEnd: true));
    }
  }

  double get _listHeight => (_listKey.currentContext?.findRenderObject() as RenderBox?)?.size.height ?? 1;

  void _drag(double dy) => _open.value -= dy / _listHeight;

  void _release(double speed) {
    if (!_listOpen || _open.value == 1) return;
    final v = -speed / _listHeight;
    _slide(speed.abs() > 300 ? speed < 0 : _open.value > 0.6, velocity: v);
  }

  /// Newest on top, so an offer that waits below it stays where the thumb is.
  Widget _cards() => ListView(
        controller: _scroll,
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        children: [
          for (final r in _log.results)
            Padding(
              key: ObjectKey(r),
              padding: const EdgeInsets.only(bottom: 8),
              child: QuickRise(child: QuickCard(result: r, onAction: (a) => _act(r, a))),
            ),
        ],
      );

  void _act(QuickResult r, QuickAction a) {
    Haptics.commit();
    _log.run(r, a);
  }

  Widget _bar(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final waiting = _log.waiting;
    final asks = waiting == 0 ? null : waiting == 1 ? 'אחד מחכה לתשובה' : '$waiting מחכים לתשובה';
    final title = _log.count > 0 ? widget.countText(_log.count) : asks == null ? 'מה נסרק' : null;
    final count = _log.products.isEmpty
        ? null
        : Semantics(
            expanded: _listOpen,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 56),
                padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 10, 6),
                foregroundColor: cs.onSurface,
                side: BorderSide(color: cs.outlineVariant),
              ),
              onPressed: () {
                Haptics.select();
                _slide(!_listOpen);
              },
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (title != null)
                      Text(title,
                          style: tt.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                    if (asks != null)
                      Text(asks, style: tt.bodySmall?.copyWith(color: cs.primary, fontWeight: FontWeight.w600)),
                  ]),
                ),
                const SizedBox(width: 6),
                Icon(_listOpen ? Icons.expand_more_rounded : Icons.expand_less_rounded, size: 24),
              ]),
            ),
          );
    final done = FilledButton.tonalIcon(
      style: FilledButton.styleFrom(
          minimumSize: const Size(0, 56), textStyle: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
      onPressed: () => Navigator.of(context).pop(),
      icon: const Icon(Icons.check_rounded),
      label: const Text('סיימתי'),
    );
    return Material(
      color: cs.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: roomyRow(context, need: 300)
              ? Row(children: [
                  if (count != null) ...[count, const SizedBox(width: 12)],
                  Expanded(child: done),
                ])
              : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (count != null) ...[count, const SizedBox(height: 8)],
                  done,
                ]),
        ),
      ),
    );
  }
}
