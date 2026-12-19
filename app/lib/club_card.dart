import 'package:flutter/widgets.dart';

/// Code 128 bar/space widths for symbol values 0..106 (103-105 are Start A/B/C, 106 is Stop).
/// Each string alternates bar, space, bar, …; every symbol is 11 modules wide (Stop is 13).
const code128Patterns = [
  '212222', '222122', '222221', '121223', '121322', '131222', '122213', '122312', '132212', '221213', //
  '221312', '231212', '112232', '122132', '122231', '113222', '123122', '123221', '223211', '221132',
  '221231', '213212', '223112', '312131', '311222', '321122', '321221', '312212', '322112', '322211',
  '212123', '212321', '232121', '111323', '131123', '131321', '112313', '132113', '132311', '211313',
  '231113', '231311', '112133', '112331', '132131', '113123', '113321', '133121', '313121', '211331',
  '231131', '213113', '213311', '213131', '311123', '311321', '331121', '312113', '312311', '332111',
  '314111', '221411', '431111', '111224', '111422', '121124', '121421', '141122', '141221', '112214',
  '112412', '122114', '122411', '142112', '142211', '241211', '221114', '413111', '241112', '134111',
  '111242', '121142', '121241', '114212', '124112', '124211', '411212', '421112', '421211', '212141',
  '214121', '412121', '111143', '111341', '131141', '114113', '114311', '411113', '411311', '113141',
  '114131', '311141', '411131', '211412', '211214', '211232', '2331112',
];

const _startB = 104, _stop = 106;

/// Code 128-B symbol values for [text]: Start B, one value per character, checksum (mod 103), Stop.
/// Only printable ASCII (space to '~') can be encoded; anything else throws [ArgumentError].
List<int> code128BValues(String text) {
  final values = [_startB];
  for (final c in text.codeUnits) {
    if (c < 32 || c > 126) throw ArgumentError.value(text, 'text', 'only printable ASCII');
    values.add(c - 32);
  }
  var sum = _startB;
  for (var i = 1; i < values.length; i++) {
    sum += values[i] * i;
  }
  return [...values, sum % 103, _stop];
}

/// Module widths for [text] as Code 128-B, starting with a bar and alternating bar/space. No quiet zone.
List<int> code128BWidths(String text) => [
      for (final v in code128BValues(text))
        for (final ch in code128Patterns[v].codeUnits) ch - 48,
    ];

/// The club number in groups of three for reading aloud at the till ("050 123 4567");
/// a lone last digit joins the group before it.
String groupDigits(String digits) {
  final groups = <String>[];
  var i = 0;
  while (i < digits.length) {
    final left = digits.length - i;
    final n = left == 4 ? 4 : (left < 3 ? left : 3);
    groups.add(digits.substring(i, i + n));
    i += n;
  }
  return groups.join(' ');
}

/// Draws Code 128-B bars for [text] in [color], filling the width (quiet zones are left to the caller's padding).
class Code128Painter extends CustomPainter {
  final String text;
  final Color color;
  Code128Painter(this.text, {this.color = const Color(0xFF000000)}) : _widths = code128BWidths(text);
  final List<int> _widths;

  @override
  void paint(Canvas canvas, Size size) {
    final modules = _widths.fold<int>(0, (a, b) => a + b);
    // whole device pixels per module would be crisper, but the canvas is in logical pixels; keep bars aligned to the module grid
    final m = size.width / modules;
    final paint = Paint()
      ..color = color
      ..isAntiAlias = false;
    var x = 0;
    for (var i = 0; i < _widths.length; i++) {
      if (i.isEven) canvas.drawRect(Rect.fromLTWH(x * m, 0, _widths[i] * m, size.height), paint);
      x += _widths[i];
    }
  }

  @override
  bool shouldRepaint(Code128Painter old) => old.text != text || old.color != color;
}
