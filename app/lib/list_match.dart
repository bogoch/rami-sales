import 'alternatives.dart';
import 'catalog.dart';
import 'models.dart';
import 'search_rank.dart';
import 'shopping.dart';

/// What a written line most likely means in this store.
class LineMatch {
  /// Sure enough to put on the list: what this family buys, or the only product with that name.
  final Product? product;

  /// [product] was picked because it was bought before (or is one of the regulars).
  final bool usual;

  /// Not sure: a product to offer. The line stays as written unless it is tapped.
  final Product? suggestion;

  /// Every product the words name, to notice that one of them is already on the list.
  final Set<String> kinds;
  const LineMatch({this.product, this.usual = false, this.suggestion, this.kinds = const {}});
}

/// Finds the products behind the lines of a pasted list. Never guesses: "חלב" becomes a product only when the
/// family is known to buy one; otherwise it stays free text with a suggestion.
class ListMatcher {
  final Catalog catalog;
  final Map<String, Deal> dealsById;
  final Set<String> skipTags;

  /// How often each barcode was bought; pinned regulars count as more than any of them.
  final Map<String, int> ours;
  ListMatcher(this.catalog, this.dealsById, {this.skipTags = const {}, this.ours = const {}});

  /// [ours] from what is known on this phone.
  static Map<String, int> oursFrom(ShoppingList sl) {
    final out = <String, int>{};
    for (final b in sl.bought.values) {
      if (b.code != null) out[b.code!] = b.count;
    }
    for (final s in sl.staples) {
      if (s.code != null) out[s.code!] = (out[s.code!] ?? 0) + 1000;
    }
    return out;
  }

  LineMatch match(String name) {
    final q = searchWords(name);
    if (q.isEmpty) return const LineMatch();
    // the name exactly as the store writes it (a list this app sent)
    final plain = plainText(name).trim();
    final same = [for (final p in catalog.products) if (plainText(p.name).trim() == plain) p];
    if (same.isNotEmpty) {
      final known = _mostBought(same);
      if (known != null || same.length == 1) {
        return LineMatch(product: known ?? same.first, usual: known != null, kinds: {for (final p in same) p.code});
      }
    }
    final query = SearchQuery(q);
    final m = query.meaning(catalog.products.where(query.matches).toList());
    final kinds = {for (final p in m.kinds) p.code};
    final known = _mostBought(m.kinds);
    if (known != null) return LineMatch(product: known, usual: true, kinds: kinds);
    // the only one that is called just that, with no size to choose: עגבניה, אבוקדו
    if (m.just.length == 1 && m.just.first.nameWords.length == query.words.length) {
      return LineMatch(product: m.just.first, kinds: kinds);
    }
    return LineMatch(suggestion: _suggest(q, kinds), kinds: kinds);
  }

  Product? _mostBought(List<Product> list) {
    Product? best;
    for (final p in list) {
      final n = ours[p.code] ?? 0;
      if (n > 0 && (best == null || n > ours[best.code]!)) best = p;
    }
    return best;
  }

  /// The best search result, only when it is that kind of thing. A long description that finds nothing
  /// ("לחם פרוס של אנג׳ל מהמאפייה") is tried again without its last words.
  Product? _suggest(String q, Set<String> kinds) {
    var words = q.split(' ');
    var of = kinds;
    while (true) {
      final top = catalog.search(words.join(' '), limit: 1, dealsById: dealsById, skipTags: skipTags).firstOrNull;
      if (top != null) return of.contains(top.code) ? top : null;
      if (words.length <= 2) return null;
      words = words.sublist(0, words.length - 1);
      final query = SearchQuery(words.join(' '));
      of = {for (final p in query.meaning(catalog.products.where(query.matches).toList()).kinds) p.code};
    }
  }

  /// "חלב ביצים לחם במבה", with nothing between the words: the products it is made of, or null when it isn't
  /// clearly a row of at least three.
  List<String>? splitRun(String name) {
    final words = searchWords(name).split(' ');
    if (words.length < 3 || words.length > 40) return null;
    if (_isKind(words.join(' '))) return null;
    final out = <String>[];
    for (var i = 0; i < words.length;) {
      var n = (words.length - i).clamp(1, 3);
      while (n > 0 && !_isKind(words.sublist(i, i + n).join(' '))) {
        n--;
      }
      if (n == 0) return null;
      out.add(words.sublist(i, i + n).join(' '));
      i += n;
    }
    return out.length >= 3 ? out : null;
  }

  final _kindCache = <String, bool>{};
  bool _isKind(String q) => _kindCache.putIfAbsent(q, () {
        final query = SearchQuery(q);
        return query.meaning(catalog.products.where(query.matches).toList()).kinds.isNotEmpty;
      });
}

/// The one open row that [p], which is not on the list by its barcode, plausibly is: a row in the family's own words
/// ("חלב"), else the same kind of product in another make. Null when none fits or when it could be more than one: a
/// wrong guess is worse than none.
ListItem? rowMeaning(Product p, Iterable<ListItem> open, Catalog catalog) {
  ListItem? only(Iterable<ListItem> rows) => rows.length == 1 ? rows.first : null;
  final matcher = ListMatcher(catalog, const {});
  final written = [
    for (final i in open)
      if (i.code == null &&
          SearchQuery(searchWords(i.name)).matches(p) && // quick, before looking at the whole catalog
          matcher.match(i.name).kinds.contains(p.code))
        i
  ];
  if (written.isNotEmpty) return only(written);
  if (!open.any((i) => i.code != null)) return null;
  final alike = sameKind(p, catalog);
  return only([for (final i in open) if (alike.contains(i.code)) i]);
}

final _notWords = RegExp(r"[^\wא-ת%.'״׳" '"' r"]+");
const _small = {'של', 'את', 'או'};

/// The words of a line worth searching for, without punctuation and small words.
String searchWords(String name) => name
    .replaceAll(_notWords, ' ')
    .split(' ')
    .where((w) => RegExp(r'[\wא-ת]').hasMatch(w) && !_small.contains(w))
    .join(' ');
