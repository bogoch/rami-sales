/// Turns a pasted list ("חלב, ביצים\n2 לחם\nעגבניות x3") into list lines with quantities.
/// Bullets, numbering and checkboxes from WhatsApp or notes are dropped.
List<({String name, int qty})> parsePastedList(String text) {
  final out = <({String name, int qty})>[];
  final seen = <String, int>{};
  for (var line in text.split(RegExp(r'[\n,;،]+'))) {
    line = line
        .replaceAll(RegExp(r'[\u200e\u200f\u202a-\u202e]'), '') // direction marks from copied text
        .replaceFirst(RegExp(r'^\s*(?:[-–•*·✓✔☐☑▪◦>]+|\d+[.)]\s+|\[[ xX]?\])\s*'), '')
        .trim();
    if (line.isEmpty) continue;
    var qty = 1;
    final lead = RegExp(r'^(\d{1,2})(?![.,]\d)\s*(?:[xX×*]\s*)?(?=\D)').firstMatch(line);
    final trail = RegExp(r'(?:\s+[xX×*]?|\s*[xX×*])\s*(\d{1,2})$').firstMatch(line);
    // a number glued to a unit ("1 ליטר", "3%") belongs to the product, so only take "2 לחם" / "לחם x2" / "לחם 2"
    if (lead != null && !RegExp(r'^\d{1,2}\s*(?:%|ק"ג|קג|ק״ג|גרם|ג\b|ליטר|ל\b|מ"ל|מל|יח)').hasMatch(line)) {
      qty = int.parse(lead.group(1)!);
      line = line.substring(lead.end).trim();
    } else if (trail != null && trail.start > 0) {
      qty = int.parse(trail.group(1)!);
      line = line.substring(0, trail.start).trim();
    }
    if (line.isEmpty || qty <= 0) continue;
    final key = line.toLowerCase();
    if (seen.containsKey(key)) {
      final k = seen[key]!;
      out[k] = (name: out[k].name, qty: out[k].qty + qty);
    } else {
      seen[key] = out.length;
      out.add((name: line, qty: qty));
    }
  }
  return out;
}
