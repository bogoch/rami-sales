import 'package:flutter/material.dart';

import 'product_photos.dart';
import 'ui.dart';

export 'product_photos.dart' show ProductPhotos, productImageUrl;

/// A product's photo, or [fallback] until (and unless) one of its addresses has it, so the layout never depends on
/// a photo.
class ProductImage extends StatefulWidget {
  final String code;
  final double size;
  final Widget fallback;

  /// Sharper, for a photo shown big: starts with the small one and swaps when the large one is in.
  final bool large;
  const ProductImage({super.key, required this.code, required this.size, required this.fallback, this.large = false});

  @override
  State<ProductImage> createState() => _ProductImageState();
}

class _ProductImageState extends State<ProductImage> {
  PhotoLoad? _load;
  Size? _box;
  ({ImageProvider photo, PhotoKind kind})? _shown;
  bool _fadeIn = false;

  void _start() {
    final box = Size.square(widget.size) * MediaQuery.devicePixelRatioOf(context);
    if (_load != null && box == _box) return;
    _box = box;
    final old = _load;
    var building = true; // a photo that is already decoded is there from the first frame
    _load = PhotoLoad(widget.code, box: box, large: widget.large, config: createLocalImageConfiguration(context),
        onPhoto: (photo, kind) {
      if (building) {
        _shown = (photo: photo, kind: kind);
      } else {
        setState(() {
          _fadeIn = _shown == null && !reduceMotion(context);
          _shown = (photo: photo, kind: kind);
        });
      }
    });
    building = false;
    old?.cancel();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _start();
  }

  @override
  void didUpdateWidget(ProductImage old) {
    super.didUpdateWidget(old);
    if (old.code != widget.code) {
      _shown = null; // another product: never its neighbour's photo
      _fadeIn = false;
    }
    if (old.code != widget.code || old.large != widget.large) {
      _load?.cancel();
      _load = null;
    }
    _start();
  }

  @override
  void dispose() {
    _load?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: shown == null
          ? widget.fallback
          : _fadeIn
              ? Stack(fit: StackFit.expand, children: [
                  widget.fallback,
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 180),
                    onEnd: () => setState(() => _fadeIn = false), // and the tile under it goes
                    builder: (_, v, child) => Opacity(opacity: v, child: child),
                    child: _photo(shown.photo, shown.kind),
                  ),
                ])
              : _photo(shown.photo, shown.kind),
    );
  }

  Widget _photo(ImageProvider photo, PhotoKind kind) => Container(
        decoration: BoxDecoration(
          color: Colors.white, // product shots are on white; keep it in dark mode too
          borderRadius: BorderRadius.circular(widget.size * 0.22),
        ),
        // the small one brings its own white around the product
        padding: EdgeInsets.all(widget.size * (kind == PhotoKind.small ? 0.06 : 0.12)),
        child: Image(image: photo, fit: BoxFit.contain, gaplessPlayback: true, excludeFromSemantics: true),
      );
}
