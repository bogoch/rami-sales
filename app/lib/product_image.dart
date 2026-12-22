import 'package:flutter/material.dart';

import 'photo_view.dart';
import 'product_photos.dart';
import 'ui.dart';

export 'product_photos.dart' show ProductPhotos, productImageUrl;

/// A product's photo, or [fallback] until (and unless) one of its addresses has it, so the layout never depends on
/// a photo. The photo is multiplied onto the plate the category tile has too, so its white background is gone and a
/// row with a photo and one without look like one list.
class ProductImage extends StatefulWidget {
  final String code;
  final double size;

  /// Taller than wide, where the photo has a whole side of a card. Null is a square.
  final double? height;
  final Widget fallback;

  /// Sharper, for a photo shown big: starts with the small one and swaps when the large one is in.
  final bool large;

  /// The product's name, when a tap should open the photo full size. Without a photo there is nothing to open.
  final String? zoom;
  const ProductImage(
      {super.key,
      required this.code,
      required this.size,
      required this.fallback,
      this.height,
      this.large = false,
      this.zoom});

  @override
  State<ProductImage> createState() => _ProductImageState();
}

class _ProductImageState extends State<ProductImage> {
  PhotoLoad? _load;
  Size? _box;
  ({ImageProvider photo, PhotoKind kind})? _shown;
  bool _fadeIn = false;

  void _start() {
    final box = Size(widget.size, widget.height ?? widget.size) * MediaQuery.devicePixelRatioOf(context);
    if (_load != null && box == _box) return;
    _box = box;
    final old = _load;
    var building = true; // a photo that is already decoded is there from the first frame
    // a list flung past doesn't ask for every row on the way
    _load = PhotoLoad(widget.code, scrolling: DisposableBuildContext(this), box: box, large: widget.large, config: createLocalImageConfiguration(context),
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
    final picture = SizedBox(
      width: widget.size,
      height: widget.height ?? widget.size,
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
    final name = widget.zoom;
    if (name == null || shown == null) return picture;
    return Semantics(
      label: 'הגדלת התמונה',
      child: Pressable(
        onTap: () => showPhoto(context, code: widget.code, name: name, photo: shown.photo, kind: shown.kind),
        child: picture,
      ),
    );
  }

  Widget _photo(ImageProvider photo, PhotoKind kind) =>
      PhotoPlate(photo: photo, kind: kind, side: widget.size);
}

/// A photo on its plate.
class PhotoPlate extends StatelessWidget {
  final ImageProvider photo;
  final PhotoKind kind;

  /// The plate's width: the corners and the room around the product follow it.
  final double side;
  const PhotoPlate({super.key, required this.photo, required this.kind, required this.side});

  @override
  Widget build(BuildContext context) {
    final plate = photoPlate(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: plate, borderRadius: plateRadius(side)),
      child: Padding(
        // The small photo brings its own room around the product, the others are cut close. No less than 0.07: the
        // photo's square corners would stick out of the round ones.
        padding: EdgeInsets.all(side * (kind == PhotoKind.small ? 0.075 : 0.13)),
        // white × plate = plate. A colour filter on the image itself, so a long list has no extra layers
        child: Image(
          image: photo,
          fit: BoxFit.contain,
          color: plate,
          colorBlendMode: BlendMode.multiply,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}
