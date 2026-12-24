import 'dart:convert';

/// Tidy names, brands and groups of substitutes by barcode, from products.json.
///
/// Only for showing, searching and suggesting: what is saved on the phone and in the shared list keeps the price
/// file's own names, and a product that isn't here is shown as the price file writes it.
class TidyProducts {
  final Map<String, ({String? name, String? brand, int? group})> byCode;
  TidyProducts(this.byCode);

  static final empty = TidyProducts(const {});

  static TidyProducts fromJson(Map<String, dynamic> j) {
    final cols = List<String>.from(j['cols'] as List);
    final code = cols.indexOf('code'), name = cols.indexOf('name'), brand = cols.indexOf('brand'), group = cols.indexOf('group');
    return TidyProducts({
      for (final r in j['rows'] as List)
        (r as List)[code] as String: (name: _whole(r[name] as String?), brand: r[brand] as String?, group: (r[group] as num?)?.toInt()),
    });
  }

  /// A size stays on one line: "750 גרם" doesn't leave "גרם" alone on the next.
  static String? _whole(String? name) =>
      name?.replaceFirstMapped(RegExp(r'(\d) (\D{1,8})$'), (m) => '${m[1]}\u00A0${m[2]}');

  /// The barcodes of each group.
  late final Map<int, List<String>> groups = () {
    final m = <int, List<String>>{};
    byCode.forEach((code, t) {
      if (t.group != null) (m[t.group!] ??= []).add(code);
    });
    return m;
  }();

  /// The barcodes that can stand in for [code], itself included; empty when none is known.
  List<String> standIns(String code) => groups[byCode[code]?.group] ?? const [];
}

TidyProducts parseTidy(String body) => TidyProducts.fromJson(jsonDecode(body) as Map<String, dynamic>);

/// What the app uses now. Empty until the file is read, and in tests.
TidyProducts tidyProducts = TidyProducts.empty;

/// The name to show for a product whose name in the price file is [name].
String shownName(String? code, String name) => tidyProducts.byCode[code]?.name ?? name;
