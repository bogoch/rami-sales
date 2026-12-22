// A product's photo up close: the thumbnail grows out of its place to the width of the screen, and back.
import 'package:flutter/material.dart';

import 'product_image.dart';
import 'product_photos.dart';
import 'ui.dart';

/// Opens the photo of [code] from where [context] shows it. [photo] is the one on screen now; a sharper one takes
/// over when it is in. Pinch zooms, a tap closes.
Future<void> showPhoto(BuildContext context,
    {required String code, required String name, required ImageProvider photo, required PhotoKind kind}) {
  Haptics.select();
  final box = context.findRenderObject() as RenderBox;
  final navigator = Navigator.of(context, rootNavigator: true);
  final from = box.localToGlobal(Offset.zero, ancestor: navigator.context.findRenderObject()) & box.size;
  final still = reduceMotion(context);
  return navigator.push(PageRouteBuilder<void>(
    opaque: false,
    barrierDismissible: true,
    barrierLabel: 'סגירה',
    barrierColor: Colors.black.withValues(alpha: 0.94),
    transitionDuration: Duration(milliseconds: still ? 0 : 320),
    reverseTransitionDuration: Duration(milliseconds: still ? 0 : 240),
    pageBuilder: (_, anim, __) =>
        _PhotoView(code: code, name: name, photo: photo, kind: kind, from: from, anim: anim),
  ));
}

class _PhotoView extends StatelessWidget {
  final String code, name;
  final ImageProvider photo;
  final PhotoKind kind;
  final Rect from;
  final Animation<double> anim;
  const _PhotoView(
      {required this.code,
      required this.name,
      required this.photo,
      required this.kind,
      required this.from,
      required this.anim});

  @override
  Widget build(BuildContext context) {
    void close() => Navigator.of(context).pop();
    return Material(
      type: MaterialType.transparency,
      child: LayoutBuilder(builder: (context, c) {
        final pad = MediaQuery.paddingOf(context);
        // room for the close button above and two lines of the name below, also with large text
        final below = MediaQuery.textScalerOf(context).scale(17) * 2.8 + 24;
        final side = [c.maxWidth - 32, c.maxHeight - pad.vertical - 64 - below, 560.0]
            .reduce((a, b) => a < b ? a : b)
            .clamp(120.0, 560.0);
        final to = Rect.fromLTWH(
            (c.maxWidth - side) / 2, pad.top + 64 + (c.maxHeight - pad.vertical - 64 - below - side) / 2, side, side);
        final curve = CurvedAnimation(parent: anim, curve: const Cubic(0.32, 0.72, 0, 1), reverseCurve: Curves.easeInCubic);
        return Stack(children: [
          Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: close, excludeFromSemantics: true)),
          Positioned.fromRect(
            rect: to,
            child: AnimatedBuilder(
              animation: curve,
              builder: (_, child) {
                final r = Rect.lerp(from, to, curve.value)!;
                return Transform.translate(
                  offset: r.topLeft - to.topLeft,
                  child: Transform.scale(
                      scaleX: r.width / to.width, scaleY: r.height / to.height, alignment: Alignment.topLeft, child: child),
                );
              },
              child: Semantics(
                image: true,
                label: name,
                child: GestureDetector(
                  onTap: close,
                  excludeFromSemantics: true,
                  child: InteractiveViewer(
                    maxScale: 4,
                    clipBehavior: Clip.none,
                    child: ProductImage(
                      code: code,
                      size: side,
                      large: true,
                      fallback: PhotoPlate(photo: photo, kind: kind, side: side),
                    ),
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            start: 24,
            end: 24,
            top: to.bottom + 16,
            child: FadeTransition(
              opacity: curve,
              child: ExcludeSemantics(
                child: Text(name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600, height: 1.3)),
              ),
            ),
          ),
          PositionedDirectional(
            end: 8,
            top: pad.top + 8,
            child: FadeTransition(
              opacity: curve,
              child: IconButton(
                  tooltip: 'סגירה',
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: close),
            ),
          ),
        ]);
      }),
    );
  }
}
