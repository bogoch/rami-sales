# Ideas + outside view, round 2 (2026-12-22, origin/main 9fca176). Read only; nothing was run or tested.
Paths under app/lib. None needs a new stored format beyond one optional local pref. Order = build order.

## 1. Notification permission is never asked unless someone adds a watch
- Why: the weekly Thursday summary (on by default) is the one thing that brings the family back; also "מבצע נגמר מחר, הוא ברשימה". A relative who only uses the list never sees either.
- Where: the only call of requestNotificationPermission is screens/watch_screen.dart:61 (background.dart:60); patch_android.py:12 declares POST_NOTIFICATIONS. The settings switch (screens/settings_screen.dart:137, _PrefSwitch ~:395) shows ON and asks nothing.
- Scenario: mom installs from the invite, joins, shops for weeks. Android 13+: zero notifications, settings says the summary is on.
- Fix: ask once at a meaningful moment (after joining the household or first finished trip; one Hebrew line why first), and when the switch is turned on; in settings show "ההתראות חסומות בטלפון" when denied. Pref "asked" is local/additive.
- Confirmed: read (grep over lib and tool). Needs a real phone to confirm the OS dialog. Effort S, risk low.

## 2. Show the saved prices/deals at once, refresh behind
- Why: in the shop with weak reception, the app waits for the network before using data it already has.
- Where: data.dart:37-39 `_getJson` is network-first, 25 s timeout, cache only after failure; used by deals (screens/deals_screen.dart `_load`, ~:209) and catalog (screens/list_screen.dart:133 `_loadCatalog`).
- Scenario: cold start in the aisle: deals are skeletons and the list has no prices/departments, "אני בסופר" order is off, scan says "הקטלוג עוד נטען", "סיימתי" says "המחירים עוד נטענים" (list_screen.dart:256) for up to 25 s. Each cold start also re-downloads the whole catalog.
- Fix: when a cached file exists, return it first and fetch in the background, swapping in if `generated` is newer (or minimal version: 4 s timeout when a cache exists). Keep catalogFresh (background check) network-first. Keep the existing "data is from X" notice for old cache.
- Confirmed: read. Effort M (short-timeout variant S), risk low-med (stale shown as current; invalidateCatalogs path).

## 3. Adding what is already on the list silently doubles it
- Why: with two people this is the everyday duplicate: partner added milk, you add milk, it becomes ×2 and you buy two.
- Where: shopping.dart:558 `_addTo` raises qty; screens/list_screen.dart:207 `_add` shows no message; suggestions (:695) don't mark what is on the list; deal card says "נוסף לרשימה" (deals_screen.dart:588-600) even when it only raised the amount.
- Fix (keep the behaviour, say it): suggestion subtitle "כבר ברשימה" (+ "אמא הוסיפה"), and after such an add a snackbar "כבר היה ברשימה, עכשיו ×2 · בטל".
- Confirmed: read. Effort S, risk low.

## 4. Open where you left off (usually the list)
- Why: removes a tap on every weekly use; the widget and a plain icon tap always land on deals.
- Where: screens/deals_screen.dart:72 `_tab = 0` on every cold start (long-press shortcuts exist at :107, few people find them).
- Fix: keep last tab (local pref, deals/list only); shortcuts, notification taps and shared text still win. Must go through _goTab so polling starts.
- Confirmed: read. Effort S, risk low (a taste call: Yonatan may want deals first; alternative: only when household is set and the list has open rows).

## 5. List screen: mark what the others changed
- Why: store mode announces partner changes, the list at home doesn't; rows just appear, so you can't tell what is new and re-check the whole list.
- Where: shopping.dart:344/:864 already publishes each sync's news (list_changes.dart); only store mode listens.
- Fix: in list_screen, outline + small "חדש" on toNotice ids for this session (memory only).
- Confirmed: read. Effort S-M, risk low.

## 6. A typo in a free-text row can't be fixed
- Why: voice and pasted WhatsApp lines produce odd names; the only fix is delete and retype. A common complaint in shared-list apps (OurGroceries reviews: fixing a typo makes a duplicate).
- Where: screens/list_screen.dart:1477 `_TextItemSheet` shows the name as plain Text; only the note is editable (:1583).
- Fix: tap the name to rename the same row (id kept; `name` is already merged field by field). Free-text rows only.
- Confirmed: read. Effort S, risk low.

## Outside view
Reviews of shared-list apps praise instant sync and simplicity and complain about lost or duplicated items and ads; nothing points to a missing big feature here. Sources: https://justuseapp.com/en/app/325851015/our-groceries-shopping-list/reviews , https://apps.apple.com/app/bring-shopping-list-recipes/id580669177 , https://apps.apple.com/app/grocery-shopping-list-listonic/id331302745 (small samples of reviews).

Build first: 1, then 2.
