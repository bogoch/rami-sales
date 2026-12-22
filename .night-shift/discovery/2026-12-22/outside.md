# OUTSIDE VIEW (shared list on two real phones), 2026-12-21
Checked against app/lib by reading; nothing was run. No stored-data, Firebase-rules or workflow change in any item. Paths are under app/lib/.

## 1. BUG: "סיימתי" can delete rows the partner ticked while the dialog was open
- Source (expectation: a shared list stays live and consistent for two shoppers): https://help.anylist.com/articles/share-list
- Why: screens/list_screen.dart:236-278 takes `done`, waits on askPaid (:269) while the 8s polling keeps running, then `sl.clearDone()` (:278) removes EVERY done row, as it is then.
- Scenario: Dad presses finish and types the till sum; Mom ticks "חלב" meanwhile. It is removed for everyone, is not in the trip total/lines, and undo (copies of `done` only) doesn't bring it back.
- Fix: `sl.removeAll(...)` (shopping.dart, exists) with only the ids from `done` that are still done. Failing test first.
- Effort S · risk low · data change: none.

## 2. Store mode says nothing when the other person changes the list
- Source: https://apps.apple.com/app/grocery-shopping-list-listonic/id331302745 (notify on updates), https://getbring.com/blog-posts/your-activities-at-a-glance (who added / who bought)
- Why: screens/store_mode_screen.dart:144 `_changed` only rebuilds; rows are ordered by walking route, so a new item can land above the scroll position, in an aisle already passed. `by` is not shown in _row (:429).
- Scenario: at the dairy shelf, home adds "ביצים"; the shopper reaches the till without seeing it.
- Fix: diff ids in `_changed` (exclude own adds/scan), snackbar "נוסף: ביצים (אמא)" + reuse the `_flash` outline and reveal; "הוסר" for vanished rows. Memory only.
- Effort S-M · risk low · data: none.

## 3. Store mode shows no sync state (no reception inside the shop)
- Source: https://docs.flutter.dev/app-architecture/design-patterns/offline-first (track what is unsynced), https://apps.apple.com/app/grocery-shopping-list-listonic/id331302745 (offline then sync)
- Why: the `syncError` banner exists only at screens/list_screen.dart:527; store mode (store_mode_screen.dart:312 app bar) has none. `lastSync` (shopping.dart:157) is shown nowhere.
- Scenario: reception drops; the shopper thinks the list is current, the one at home thinks ticks are arriving. Phone goes in a pocket (polling stops on pause) and the ticks stay unsent.
- Fix: small line under the app bar when household != null and syncError != null (same text); in the share sheet "סונכרן לאחרונה ב־HH:MM".
- Effort S · risk low · data: none.

## 4. Joining: copy-a-code only; no WhatsApp invite, pasted message is rejected
- Source: https://help.anylist.com/articles/share-list (invite is sent to the person), https://getbring.com/en/features/collaborative (WhatsApp invitation image)
- Why: screens/list_screen.dart:1283-1300 offers only a copy icon; shopping.dart:97 normalizeHouseholdCode accepts only the bare code.
- Scenario: first setup with family: they send a bare 12-char string with no explanation; if the receiver pastes a whole message they get "הקוד לא נראה נכון".
- Fix: "שלח בוואטסאפ" (wa.me, as list_screen.dart:343) with short instructions + code; join field extracts the one 12-char token from pasted text (keep isHouseholdCode strict). Also confirm before "הפסק לשתף" (:1300): one tap removes the code from the phone. A deep link would be nicer but needs a manifest patch; not proposed.
- Effort S · risk low · data: none.

## 5. Create/join with no network shows a raw English exception
- Source: https://docs.flutter.dev/app-architecture/design-patterns/offline-first
- Why: screens/list_screen.dart:1260 `_err = e.toString()`: "ClientException…/TimeoutException…/HTTP 403" reaches the user.
- Scenario: joining in a weak-signal kitchen or in the shop; the relative sees English and gives up.
- Fix: keep the app's own Hebrew strings, map everything else to "אין חיבור, נסו שוב"; error colour.
- Effort S · risk very low · data: none.

## 6. A tick can flip back if the partner ticked the same row in the same second
- Source: https://help.anylist.com/articles/share-list (both see changes instantly)
- Why: screens/store_mode_screen.dart:174-177 calls `toggleDone` after 450ms (1100ms after scan) without checking the row is still open (`_flushLeaving` :151 does check).
- Scenario: two people in the shop; a poll brings her tick during the delay, his delayed toggle UNticks it, and the milk is bought twice or looks missing.
- Fix: in the delayed callback, skip unless `sl.items` still has that id with !done.
- Effort S · risk low · data: none. Narrow window.

## 7. "אני בדרך לסופר, חסר משהו?" one-tap message
- Source: https://getbring.com/blog-posts/your-activities-at-a-glance (quick message to all members)
- Why: there is no server push; WhatsApp is how the family is already reached. Weekly moment.
- Where: screens/store_mode_screen.dart app bar (:312) or list menu, only when household != null; wa.me text, no list contents needed.
- Scenario: at the shop entrance one tap; partner adds items, which appear (and with #2 are announced).
- Effort S · risk very low · data: none.

## 8. Quality: Flutter's built-in accessibility guideline tests are unused
- Source: https://docs.flutter.dev/ui/accessibility/accessibility-testing
- Why: no `meetsGuideline` anywhere in app/test, while CLAUDE.md requires 48px targets and contrast.
- Where: a new app/test/a11y_test.dart pumping list, store mode and share sheet with androidTapTargetGuideline, labeledTapTargetGuideline, textContrastGuideline (RTL, 390px, light+dark).
- Scenario: a small icon or unlabeled button added at night fails a test instead of reaching a parent's phone.
- Effort S-M · risk none (tests only; may reveal existing failures to fix) · data: none.

## Considered and dropped
Real push notifications and background household sync (needs server/FCM, or a background isolate writing the same prefs: risky); who-ticked field and item photos (stored format change). RTL grep found no directional-padding problems worth listing. Found no public Flutter/RTL skill adding anything beyond the official docs above.
