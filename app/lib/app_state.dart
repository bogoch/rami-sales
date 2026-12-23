import 'package:flutter/foundation.dart';

import 'aisle_order.dart';
import 'best_seen.dart';
import 'budget.dart';
import 'recipes.dart';
import 'settings.dart';
import 'shopping.dart';
import 'swap_locks.dart';
import 'watch.dart';

/// Loads every model that keeps stored state in memory: at startup, and again after a backup is restored.
/// Add new stored models here.
///
/// Each load is on its own, so one that fails still leaves the app starting with the others loaded
/// (a white screen on every launch is the worst outcome; a model on defaults is a small one).
Future<void> loadAll(Settings settings, {bool notify = false}) async {
  final models = <(String, ChangeNotifier, Future<void> Function())>[
    ('settings', settings, settings.load),
    ('watchlist', Watchlist.instance, Watchlist.instance.load),
    ('shopping list', ShoppingList.instance, ShoppingList.instance.load),
    ('budget', Budget.instance, Budget.instance.load),
    ('recipes', Recipes.instance, Recipes.instance.load),
    ('swap locks', swapLocks, loadSwapLocks),
    ('aisle order', AisleOrder.instance, AisleOrder.instance.load),
    ('best seen', bestSeenMemory, loadBestSeen),
  ];
  for (final (name, model, load) in models) {
    try {
      await load();
    } catch (e) {
      debugPrint('loading $name failed: $e');
    }
    // load() reads state without notifying; the screens listen to these objects.
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    if (notify) model.notifyListeners();
  }
}
