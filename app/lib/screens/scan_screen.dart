import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../quick_add.dart';
import '../scan_gate.dart';
import '../ui.dart';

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
    {required Future<QuickResult> Function(String code) onCode, required String Function(int) countText}) async {
  final route = MaterialPageRoute<void>(
      builder: (_) => ScanManyScreen(onCode: onCode, countText: countText), fullscreenDialog: true);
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

AppBar _scanBar(String title, ScanSource source) => AppBar(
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

  /// Time since the screen opened; tests bring their own clock.
  final Duration Function()? clock;
  const ScanManyScreen({super.key, required this.onCode, required this.countText, this.clock});

  @override
  State<ScanManyScreen> createState() => _ScanManyScreenState();
}

class _ScanManyScreenState extends State<ScanManyScreen> {
  /// Above the middle: the cards come up from below.
  static const _frame = Alignment(0, -0.6);
  final _source = openScanSource();
  final _gate = ScanGate();
  final _log = QuickLog(brief: true);
  final _scroll = ScrollController();
  final _watch = Stopwatch()..start();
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
      _log.add(r);
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e, s) {
      // one bad scan must not stop the ones after it
      FlutterError.reportError(FlutterErrorDetails(exception: e, stack: s, library: 'scan'));
    }
  }

  @override
  Widget build(BuildContext context) {
    // its own messages: what the screens below have to say would cover the cards
    return ScaffoldMessenger(
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: _scanBar('סריקת מוצרים', _source),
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
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: box.maxHeight * 0.5),
                      child: _cards(),
                    ),
                  _bar(context),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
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
    final count = _log.count <= 0
        ? null
        : Text(widget.countText(_log.count),
            style: tt.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]));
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
                  if (count != null) ...[count, const SizedBox(width: 16)],
                  Expanded(child: done),
                ])
              : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (count != null) Center(child: count),
                  done,
                ]),
        ),
      ),
    );
  }
}
