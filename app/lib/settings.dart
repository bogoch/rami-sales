import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'safe_load.dart';

enum SortBy { pct, save, perUnit, newest, ending }

const sortLabels = {
  SortBy.pct: 'אחוז הנחה',
  SortBy.save: 'חיסכון בשקלים',
  SortBy.perUnit: 'מחיר לק״ג/ליטר',
  SortBy.newest: 'חדשים קודם',
  SortBy.ending: 'נגמרים בקרוב',
};

/// Tags the user can choose to hide.
const hideableTags = {
  'club': 'מבצעי מועדון',
  'coupon': 'קופונים',
  'credit': 'מבצעי אשראי',
  'insurance': 'הטבות ביטוח רמי לוי',
  'newMember': 'קופונים למצטרפים חדשים למועדון',
  'minBasket': 'מותנה בקנייה מינימלית',
  'limit': 'מוגבל בכמות',
  'inflated': 'מבצעים מנופחים (המחיר הרגיל עלה לפני המבצע)',
};

/// A store the user keeps in "my stores" (id + display name).
class MyStore {
  final String id;
  final String name;
  const MyStore(this.id, this.name);
}

/// Seed for "my stores" on first run: the stores the pipeline refreshes every 3 hours.
const defaultMyStores = [
  MyStore('23', 'גוש עציון'),
  MyStore('12', 'ביתר עלית'),
  MyStore('1', 'תלפיות'),
  MyStore('22', 'כנפי נשרים'),
];

/// One-time "applied a default" flags; a restore of a backup without one makes the default apply again.
const oneTimeDefaultFlags = ['insuranceDefaultApplied', 'newMemberDefaultApplied'];

class Settings extends ChangeNotifier {
  late SharedPreferences _p;

  String storeId = '23';
  String storeName = 'גוש עציון';

  /// The user's stores, in their order. [storeId] (the store shown now) is always one of them.
  List<MyStore> myStores = [...defaultMyStores];
  double minPct = 30;
  double minSave = 3;
  Set<String> hiddenTags = {};
  Set<String> hiddenCats = {};
  Set<String> hiddenDeals = {};
  SortBy sort = SortBy.pct;

  /// Rami Levy club number (digits), shown big in store mode for the till. Empty when not set.
  String clubNumber = '';

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    storeId = loadOr('storeId', null, () => _p.getString('storeId')) ?? storeId;
    storeName = loadOr('storeName', null, () => _p.getString('storeName')) ?? storeName;
    final ids = loadOr('myStoreIds', null, () => _p.getStringList('myStoreIds'));
    final names = loadOr('myStoreNames', null, () => _p.getStringList('myStoreNames'));
    if (ids != null && names != null && ids.length == names.length && ids.isNotEmpty) {
      myStores = [for (var i = 0; i < ids.length; i++) MyStore(ids[i], names[i])];
    }
    if (!myStores.any((m) => m.id == storeId)) myStores.insert(0, MyStore(storeId, storeName));
    minPct = loadOr('minPct', null, () => _p.getDouble('minPct')) ?? minPct;
    minSave = loadOr('minSave', null, () => _p.getDouble('minSave')) ?? minSave;
    hiddenTags = (loadOr('hiddenTags', null, () => _p.getStringList('hiddenTags')) ?? []).toSet();
    // Rami Levy insurance perks (mostly "₪1 coupon") flooded the top of the list; hidden by default (Dec 2026).
    // One-time, so a user who turns them back on in settings keeps them.
    if (loadOr('insuranceDefaultApplied', null, () => _p.getBool('insuranceDefaultApplied')) != true) {
      hiddenTags.add('insurance');
      await _p.setStringList('hiddenTags', hiddenTags.toList());
      await _p.setBool('insuranceDefaultApplied', true);
    }
    // coupons only for brand-new club members ("…מצטרפים") don't apply to the family; hidden by default, once.
    if (loadOr('newMemberDefaultApplied', null, () => _p.getBool('newMemberDefaultApplied')) != true) {
      hiddenTags.add('newMember');
      await _p.setStringList('hiddenTags', hiddenTags.toList());
      await _p.setBool('newMemberDefaultApplied', true);
    }
    hiddenCats = (loadOr('hiddenCats', null, () => _p.getStringList('hiddenCats')) ?? []).toSet();
    hiddenDeals = (loadOr('hiddenDeals', null, () => _p.getStringList('hiddenDeals')) ?? []).toSet();
    clubNumber = loadOr('clubNumber', null, () => _p.getString('clubNumber')) ?? '';
    sort = SortBy.values[(loadOr('sort', null, () => _p.getInt('sort')) ?? 0).clamp(0, SortBy.values.length - 1)];
  }

  void _save() {
    _p.setString('storeId', storeId);
    _p.setString('storeName', storeName);
    _p.setStringList('myStoreIds', [for (final m in myStores) m.id]);
    _p.setStringList('myStoreNames', [for (final m in myStores) m.name]);
    _p.setDouble('minPct', minPct);
    _p.setDouble('minSave', minSave);
    _p.setStringList('hiddenTags', hiddenTags.toList());
    _p.setStringList('hiddenCats', hiddenCats.toList());
    _p.setStringList('hiddenDeals', hiddenDeals.toList());
    _p.setInt('sort', sort.index);
    notifyListeners();
  }

  /// Show this store now (and keep it in "my stores").
  void setStore(String id, String name) {
    storeId = id;
    storeName = name;
    if (!myStores.any((m) => m.id == id)) myStores.add(MyStore(id, name));
    _save();
  }

  /// Saves the club number, keeping only digits; empty removes it.
  void setClubNumber(String value) {
    clubNumber = value.replaceAll(RegExp(r'[^0-9]'), '');
    clubNumber.isEmpty ? _p.remove('clubNumber') : _p.setString('clubNumber', clubNumber);
    notifyListeners();
  }

  bool isMine(String id) => myStores.any((m) => m.id == id);

  void addMyStore(String id, String name) {
    if (isMine(id)) return;
    myStores.add(MyStore(id, name));
    _save();
  }

  /// Remove a store from "my stores". The last store can't be removed; removing the current one switches to the first.
  void removeMyStore(String id) {
    if (myStores.length <= 1) return;
    myStores.removeWhere((m) => m.id == id);
    if (id == storeId) {
      storeId = myStores.first.id;
      storeName = myStores.first.name;
    }
    _save();
  }

  /// Nothing chosen yet (first run): the app may pick a threshold that shows a useful number of deals.
  bool get thresholdsUntouched => !_p.containsKey('minPct');

  void setThresholds({double? pct, double? save}) {
    if (pct != null) minPct = pct;
    if (save != null) minSave = save;
    _save();
  }

  void setSort(SortBy s) {
    sort = s;
    _save();
  }

  void toggleTag(String tag, bool hidden) {
    hidden ? hiddenTags.add(tag) : hiddenTags.remove(tag);
    _save();
  }

  void toggleCat(String cat, bool hidden) {
    hidden ? hiddenCats.add(cat) : hiddenCats.remove(cat);
    _save();
  }

  void hideDeal(String id, bool hidden) {
    hidden ? hiddenDeals.add(id) : hiddenDeals.remove(id);
    _save();
  }

  /// Forgets hidden deals that are no longer published (ended), so "show N hidden deals" counts real ones.
  /// A file without any deal is more likely a fault than the end of every deal, so it forgets nothing.
  void pruneHiddenDeals(Iterable<String> liveIds) {
    final live = liveIds.toSet();
    if (live.isEmpty) return;
    final before = hiddenDeals.length;
    hiddenDeals.removeWhere((id) => !live.contains(id));
    if (hiddenDeals.length != before) _save();
  }

  void clearHiddenDeals() {
    hiddenDeals.clear();
    _save();
  }

  void setCats(Iterable<String> cats, bool hidden) {
    hidden ? hiddenCats.addAll(cats) : hiddenCats.removeAll(cats);
    _save();
  }
}
