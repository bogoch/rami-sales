// ignore_for_file: avoid_print
// Prints the top results of a list of everyday searches against a real catalog file, to judge the ranking by eye:
//   dart run tool/search_eval.dart <catalog/23.json> <deals/23.json> [query ...]
import 'dart:convert';
import 'dart:io';

import 'package:rami_sales/catalog.dart';
import 'package:rami_sales/models.dart';

const _queries = [
  'חלב', 'ביצים', 'לחם', 'במבה', 'קוטג', 'עגבניות', 'עגבניה', 'מלפפון', 'מלפפונים', 'אורז', 'סוכר', 'שמן', //
  'שמן זית', 'קפה', 'תה', 'מים', 'גבינה צהובה', 'גבינה לבנה', 'יוגורט', 'חזה עוף', 'טחון', 'בשר טחון', 'פסטה', //
  'קטשופ', 'נייר טואלט', 'אבקת כביסה', 'שמפו', 'חיתולים', 'יין', 'בננות', 'בננה', 'תפוחים', 'תפוח', 'בצל', //
  'תפוחי אדמה', 'תפוח אדמה', 'חומוס', 'טחינה', 'שוקולד', 'גלידה', 'קמח', 'מלח', 'חמאה', 'שמנת', 'פיתות', //
  'לחמניות', 'מרכך', 'לימון', 'גזר', 'פלפל', 'אבוקדו', 'טונה', 'ביסלי', 'קולה', 'סבון', 'נייר סופג', //
  'מגבונים', 'שוקו', 'קורנפלקס', 'חלב תנובה', 'חלב 3%', 'קפה נמס', 'ביצה', 'עוף', 'דבש', 'בירה', 'משחת שיניים', //
  'חלב סויה', 'קפה שחור', 'ריבה', 'ביצים L', '7290010154678',
];

void main(List<String> args) {
  Map<String, dynamic> read(String f) => jsonDecode(File(f).readAsStringSync()) as Map<String, dynamic>;
  final cat = Catalog.fromJson(read(args[0]));
  final deals = {for (final d in read(args[1])['deals'] as List) (d as Map)['id'] as String: Deal.fromJson(d.cast())};
  const skip = {'coupon', 'insurance', 'newMember'};
  cat.search('חימום', dealsById: deals, skipTags: skip);
  final times = <int>[];
  for (final q in args.length > 2 ? args.skip(2) : _queries) {
    final t = Stopwatch()..start();
    final hits = cat.search(q, dealsById: deals, skipTags: skip);
    times.add(t.elapsedMicroseconds);
    print('## $q');
    for (final p in hits) {
      final deal = effectivePrice(p, deals, skipTags: skip).deal != null;
      print('   ${p.name}  [${p.cats.firstOrNull ?? '-'}]${deal ? ' מבצע' : ''}');
    }
  }
  times.sort();
  print('ms per search: median ${times[times.length ~/ 2] / 1000}, max ${times.last / 1000}');
}
