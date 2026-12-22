import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'models.dart';
import 'ui.dart';

/// Visual identity per category group: one hue, used for icon tiles and accents.
class GroupStyle {
  final Color color;
  final String icon;
  const GroupStyle(this.color, this.icon);
}

const _groupStyles = <String, GroupStyle>{
  'מוצרי חלב וביצים': GroupStyle(Color(0xFF2F6FDB), 'cheese'),
  'לחם ומאפים': GroupStyle(Color(0xFFC77700), 'bread'),
  'בשר ודגים': GroupStyle(Color(0xFFC62828), 'cow'),
  'פירות וירקות': GroupStyle(Color(0xFF2E9447), 'carrot'),
  'קפואים': GroupStyle(Color(0xFF0E8FB0), 'snowflake'),
  'מזווה': GroupStyle(Color(0xFFD9541E), 'cooking-pot'),
  'שתייה': GroupStyle(Color(0xFF0F9488), 'coffee'),
  'חטיפים ומתוקים': GroupStyle(Color(0xFFD1356B), 'cookie'),
  'בית וטיפוח': GroupStyle(Color(0xFF7346D9), 'sparkle'),
};

const _fallback = GroupStyle(Color(0xFF64748B), 'tag');

const _catIcons = <String, String>{
  'milk': 'drop',
  'plant_milk': 'leaf',
  'choco_milk': 'drop',
  'cheese': 'cheese',
  'yogurt': 'bowl-food',
  'butter': 'cheese',
  'eggs': 'egg',
  'bread': 'bread',
  'cakes': 'cake',
  'chicken': 'bird',
  'beef': 'cow',
  'fish': 'fish',
  'deli': 'hamburger',
  'vegetables': 'carrot',
  'fruit': 'orange-slice',
  'frozen_veg': 'snowflake',
  'frozen_meals': 'pizza',
  'ice_cream': 'ice-cream',
  'rice_pasta': 'grains',
  'flour_sugar': 'grains',
  'oil': 'drop',
  'spreads': 'knife',
  'canned': 'package',
  'sauces_spices': 'pepper',
  'cereal': 'bowl-food',
  'coffee_tea': 'coffee',
  'soft_drinks': 'orange',
  'water': 'drop',
  'alcohol': 'wine',
  'snacks': 'popcorn',
  'sweets': 'cookie',
  'baby': 'baby',
  'hygiene': 'sparkle',
  'cleaning': 'broom',
  'disposables': 'fork-knife',
  'pets': 'paw-print',
  'home_textile': 't-shirt',
};

/// Global lookup filled once categories.json is loaded.
class CategoryStyles {
  static final Map<String, String> _groupOf = {};

  /// Goes up when [load] brought other groups, so what was worked out from the old ones can be redone.
  static int version = 0;

  static void load(List<ProductCategory> cats) {
    final groups = {for (final c in cats) c.id: c.group};
    if (mapEquals(groups, _groupOf)) return;
    _groupOf
      ..clear()
      ..addAll(groups);
    version++;
  }

  static String? groupOfCat(String? catId) => catId == null ? null : _groupOf[catId];

  static GroupStyle group(String group) => _groupStyles[group] ?? _fallback;

  static Color colorOfCat(String? catId) =>
      catId == null ? _fallback.color : group(_groupOf[catId] ?? '').color;

  static String iconOfCat(String? catId) => _catIcons[catId] ?? _fallback.icon;

  static String? primaryCat(Deal d) => d.cats.isEmpty ? null : d.cats.first;
}

/// A category's hue, dark enough for the photo plate it is drawn on (3:1 at least, in both themes).
Color iconOnPlate(BuildContext context, Color hue) =>
    Color.lerp(hue, Colors.black, Theme.of(context).brightness == Brightness.dark ? 0.35 : 0.2)!;

/// A product without a photo: the plate the photos sit on, with a duotone icon in the category hue.
class CategoryTile extends StatelessWidget {
  final String icon;
  final Color color;
  final double size;

  /// Taller than wide, where a photo has a whole side of a card. Null is a square.
  final double? height;
  const CategoryTile({super.key, required this.icon, required this.color, this.size = 48, this.height});

  factory CategoryTile.forDeal(Deal d, {double size = 48, double? height}) {
    final c = CategoryStyles.primaryCat(d);
    return CategoryTile(
        icon: CategoryStyles.iconOfCat(c), color: CategoryStyles.colorOfCat(c), size: size, height: height);
  }

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: height ?? size,
        decoration: BoxDecoration(color: photoPlate(context), borderRadius: plateRadius(size)),
        alignment: Alignment.center,
        // big tiles don't need an icon that shouts; the dimmer plate of dark mode needs a darker one to be read
        child: PIcon(icon, size: size > 80 ? 44 : size * 0.54, color: iconOnPlate(context, color)),
      );
}

/// Discount strength → color: only the strong deals (50%+) get the brand red, so red keeps meaning something.
Color pctColor(BuildContext context, double pct) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  if (pct >= 50) return dark ? const Color(0xFFFF6B6B) : const Color(0xFFC1121F);
  return Theme.of(context).colorScheme.onSurface;
}

/// Phosphor duotone icon from bundled SVG assets (MIT licensed).
/// srcIn keeps each path's alpha, so the 20% duotone fill is preserved.
class PIcon extends StatelessWidget {
  final String name;
  final double size;
  final Color color;
  const PIcon(this.name, {super.key, this.size = 24, required this.color});

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
        'assets/icons/$name.svg',
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      );
}
