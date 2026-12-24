import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'safe_load.dart';
import 'tidy.dart';

class Ingredient {
  final String name;
  final String? code;
  final int qty;
  const Ingredient(this.name, {this.code, this.qty = 1});

  /// The name to show; [name] is what is saved and compared.
  String get title => shownName(code, name);

  Map<String, dynamic> toJson() => {'name': name, 'code': code, 'qty': qty};
  factory Ingredient.fromJson(Map<String, dynamic> j) =>
      Ingredient(j['name'] as String, code: j['code'] as String?, qty: (j['qty'] as num?)?.toInt() ?? 1);
}

class Recipe {
  final String id;
  String name;
  List<Ingredient> items;
  Recipe(this.id, this.name, this.items);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'items': items.map((e) => e.toJson()).toList()};
  factory Recipe.fromJson(Map<String, dynamic> j) => Recipe(j['id'] as String, j['name'] as String,
      (j['items'] as List).map((e) => Ingredient.fromJson(e as Map<String, dynamic>)).toList());
}

/// "2 ביצים" / "ביצים x2" / "ביצים" → (ביצים, 2). One ingredient per line (names may contain commas).
/// A number at the end only counts as a quantity with "x"/"×", because product names end in numbers ("שמנת 15").
List<Ingredient> parseIngredients(String text) {
  final out = <Ingredient>[];
  for (var line in text.split('\n')) {
    line = line.replaceAll(RegExp(r'^[\s•\-*]+'), '').trim();
    if (line.isEmpty) continue;
    var qty = 1;
    final lead = RegExp(r'^(\d{1,2})\s*(?:x|×)?\s+(.+)$').firstMatch(line);
    final trail = RegExp(r'^(.+?)\s*(?:x|×)\s*(\d{1,2})$').firstMatch(line);
    if (lead != null) {
      qty = int.parse(lead[1]!);
      line = lead[2]!;
    } else if (trail != null) {
      qty = int.parse(trail[2]!);
      line = trail[1]!;
    }
    out.add(Ingredient(line.trim(), qty: qty.clamp(1, 99)));
  }
  return out;
}

/// Saved recipes: their ingredients go into the shopping list in one tap. Kept on this phone only.
class Recipes extends ChangeNotifier {
  static final Recipes instance = Recipes();

  List<Recipe> items = [];
  SharedPreferences? _p;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    items = decodeListOr('recipes', loadOr('recipes', null, () => _p!.getString('recipes')), Recipe.fromJson);
  }

  Future<void> _save() async {
    await _p?.setString('recipes', jsonEncode(items.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  Future<void> upsert(Recipe r) async {
    final i = items.indexWhere((x) => x.id == r.id);
    i < 0 ? items.add(r) : items[i] = r;
    await _save();
  }

  Future<void> remove(String id) async {
    items.removeWhere((x) => x.id == id);
    await _save();
  }
}
