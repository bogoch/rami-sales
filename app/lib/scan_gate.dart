import 'dart:math';
import 'dart:ui';

/// Decides which barcode sightings are a new scan. The camera reports a barcode again and again (about four times
/// a second) while it is in view, so one that is still there isn't scanned twice; once it has been out of view for
/// [away], showing it again is on purpose.
class ScanGate {
  static const away = Duration(milliseconds: 1500);
  final _lastSeen = <String, Duration>{};

  /// True when [code], seen [at] (time since the camera opened), is a new scan. Every sighting counts as being in
  /// view, so call it for each one.
  bool see(String code, Duration at) {
    // the same pack can be read as UPC-A and as EAN "0…"
    final key = code.replaceFirst(RegExp(r'^0+'), '');
    final last = _lastSeen[key];
    _lastSeen[key] = at;
    return last == null || at - last >= away;
  }
}

/// Product barcodes are digits only; anything else in view isn't one.
bool isProductCode(String? v) => v != null && RegExp(r'^\d{6,14}$').hasMatch(v);

/// The barcode the camera is aimed at when a few are in the same picture: the one nearest [aim], a point in that picture.
/// Without positions, the first.
String? aimedAt(List<({String? code, List<Offset> corners})> seen, Offset? aim) {
  final codes = [for (final s in seen) if (isProductCode(s.code)) s];
  if (codes.length > 1 && aim != null && codes.every((s) => s.corners.isNotEmpty)) {
    double far(List<Offset> c) => (c.reduce((a, b) => a + b) / c.length.toDouble() - aim).distanceSquared;
    codes.sort((a, b) => far(a.corners).compareTo(far(b.corners)));
  }
  return codes.firstOrNull?.code;
}

/// Where the point [at] of the screen's camera [view] is in the camera's [picture], which fills the view and is cut
/// at the sides or the ends. Null while either size isn't known.
Offset? inPicture(Offset at, {required Size view, required Size picture}) {
  if (view.isEmpty || picture.isEmpty) return null;
  final scale = max(view.width / picture.width, view.height / picture.height);
  return picture.center(Offset.zero) + (at - view.center(Offset.zero)) / scale;
}
