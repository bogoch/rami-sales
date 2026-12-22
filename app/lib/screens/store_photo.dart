// Product photos in store mode, so whoever was sent shopping takes the right package.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../category_style.dart';
import '../product_image.dart';
import '../ui.dart';

const kStorePhoto = 56.0;

/// How many photos are fetched ahead when store mode opens: a weekly shop, not the whole cache.
const _maxAhead = 40;

/// Fetches the rows' photos on the way in, while there may still be reception. A missing one is no error.
void precachePhotos(BuildContext context, Iterable<String> codes) {
  // the same key [ProductImage] asks for, so the row finds it decoded
  final width = (kStorePhoto * MediaQuery.devicePixelRatioOf(context)).round();
  for (final code in codes.take(_maxAhead)) {
    precacheImage(
      ResizeImage.resizeIfNeeded(width, null, CachedNetworkImageProvider(productImageUrl(code))),
      context,
      onError: (_, __) {},
    );
  }
}

/// A row's picture: the photo, or the category tile until (and unless) there is one. A tap on a photo that is
/// there does [onTap]; on the tile it does [onTick], like the rest of the row. A long press is left to the row.
class StorePhoto extends StatelessWidget {
  final String? code;
  final String icon;
  final Color color;
  final VoidCallback onTap, onTick;
  const StorePhoto(
      {super.key, required this.code, required this.icon, required this.color, required this.onTap, required this.onTick});

  @override
  Widget build(BuildContext context) {
    final tile = CategoryTile(icon: icon, color: color, size: kStorePhoto);
    if (code == null) return tile; // nothing to enlarge: the tap goes to the row
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ProductImage(
        code: code!,
        size: kStorePhoto,
        // missing, on its way or failed: nothing to enlarge
        fallback: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTick, child: tile),
      ),
    );
  }
}

/// The package up close, with its full name and price. A tap anywhere closes it.
Future<void> showPhoto(BuildContext context,
    {required String code, required String name, String? price, required String icon, required Color color}) {
  final still = reduceMotion(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'סגירה',
    barrierColor: Colors.black.withValues(alpha: 0.6),
    transitionDuration: still ? Duration.zero : const Duration(milliseconds: 220),
    transitionBuilder: (_, a, __, child) {
      final curve = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
      return FadeTransition(
          opacity: curve, child: ScaleTransition(scale: Tween(begin: 0.92, end: 1.0).animate(curve), child: child));
    },
    pageBuilder: (context, _, __) {
      final cs = Theme.of(context).colorScheme;
      final size = (MediaQuery.sizeOf(context).shortestSide - 104).clamp(120.0, 320.0);
      // no photo: a modest tile in the same space, not an icon blown up to the whole card
      final none = Center(child: CategoryTile(icon: icon, color: color, size: 120));
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).pop(),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Material(
                color: cs.brightness == Brightness.dark ? cs.surfaceContainerHigh : cs.surface,
                borderRadius: BorderRadius.circular(24),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: SizedBox(
                    width: size,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      ExcludeSemantics(
                        // clipped: a photo's own white corners would poke out of the rounded plate at this size
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(size * 0.22),
                          child: ProductImage(
                            code: code,
                            size: size,
                            large: true,
                            // the small one is most likely here already
                            fallback: ProductImage(code: code, size: size, fallback: none),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(name, textAlign: TextAlign.center, style: display(context, 22, weight: FontWeight.w600)),
                      if (price != null) ...[
                        const SizedBox(height: 6),
                        Text(price,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant)),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
