# IDEAS lens, 2026-12-21 (read-only; nothing was run or changed, findings are from reading code)
Paths are under /home/user/rami-sales/app/lib. None needs a stored-data format change unless said. Order = do first.

1. BUG (confirmed by reading): store-mode tick can UN-tick what the partner just ticked.
   screens/store_mode_screen.dart:174-177: the delayed callback calls sl.toggleDone without checking done (_flushLeaving:149-154 does check).
   Scenario: A taps "חלב"; within 450ms (1100ms after a scan) the 8s poll brings B's tick; the toggle returns milk to the open list, for both.
   Fix: toggle only if the row is still !done. Effort S, risk low. Test: tick, inject remote done, pump.

2. "סיימתי" can delete items that were never saved in the trip.
   screens/list_screen.dart:269 (askPaid dialog waits, polling goes on) then :278 sl.clearDone() removes ALL done rows, not the `done` captured earlier.
   Scenario: A presses סיימתי; while typing the sum B ticks two items; they vanish for both, not in A's trip or undo.
   Fix: sl.removeAll(done ids). Also when shared, say in the dialog that the cart is cleared for everyone. Effort S, risk low.

3. Store mode: say what the other person changed.
   screens/store_mode_screen.dart:92 (_changed just rebuilds); shopping.dart:560-567 (remote list replaces items silently).
   Scenario: at home someone adds "חיתולים" while you are two departments past: it appears mid-list unnoticed. Items partner ticks just disappear.
   Fix: diff ids on pull, keep in memory only: haptic + snackbar "נוסף: חיתולים (דנה)", a "חדש" mark on the row, show `by` in store mode. Effort M, risk low (cover the merge branch at :548 too, not only the plain remote branch).

4. Sync status is invisible in the shop, and vague on the list.
   store_mode_screen.dart has no syncError at all; list_screen.dart:527 shows errors only; lastSync (shopping.dart:157) is never shown.
   Scenario: no reception in the store: you think your partner sees the ticks, they buy the same things.
   Fix: thin line in both: "לא נשלח עדיין" / "מסונכרן לפני 2 דק׳". Also a 403 shows as "אין חיבור". Effort S, risk low.

5. Inviting a family member: make it one WhatsApp message.
   list_screen.dart:1282-1298 offers only copy (silent, no "הועתק"); shopping.dart:97 normalizeHouseholdCode rejects a pasted message.
   Fix: "שלח הזמנה בוואטסאפ" (code + steps + releases/latest link, updater.dart:16 has the repo); join field extracts the 12-char code from any pasted text; on the empty list show "יש לכם קוד בית? הצטרפו" (sharing is now behind one icon, :512). Effort S-M, risk low.

6. Joining pushes the whole old local list (cart rows too) to the family, without asking.
   shopping.dart:622-642; list_screen.dart:1320. Name is optional, so rows show no "הוסיף/ה".
   Scenario: mom tried the app last week with 15 items, joins, everyone's list fills with them; only fix is deleting one by one.
   Fix: if local list non-empty ask "להוסיף את 15 הפריטים שלך / להתחיל מהרשימה המשפחתית"; require a name. Effort S, risk low-med (discard choice must say it removes local rows; default = keep them).

7. Create/join errors are raw English, and leaving is one tap.
   list_screen.dart:1260 `_err = e.toString()` (ClientException/SocketException/TimeoutException/"HTTP 403"); :1300 leave has no confirm, and the code is not in backup (by design), so it can be lost.
   Fix: Hebrew messages with what to do; confirm leave and show the code there. Effort S, risk low.

8. Background notifications use a stale shared list.
   background.dart:235 and :283 read local 'shoppingList' only; nothing pulls in the background.
   Scenario: partner bought/removed coffee yesterday; you still get "המבצע על קפה נגמר מחר, הוא ברשימה"; Thursday summary misses their additions.
   Fix: fetch the household doc read-only before building these two (don't write prefs from the background isolate). Effort M, risk medium.

9. "לא היה על המדף" (leftover, still valid, now better with sharing).
   store_mode_screen.dart:483+ (_row has only tap). Long-press → "לא היה" writes it into the existing `note` (already synced, shown in list and store mode) and moves the row to the bottom for this visit; "חלופה?" opens the existing alternatives sheet. No new field. Effort S-M, risk low (don't overwrite a user's note; append).

10. Protect future list fields now, while only v0.1.88 shares.
   shopping.dart:59-71 fromJson/toJson drop unknown keys, so an older phone erases any field a newer one adds (e.g. doneBy "מי סימן") on its next write.
   Fix: keep unknown keys and write them back. Additive, existing data unchanged. It is a change to the stored-item code, so flag it to Yonatan if "format" is read strictly. Effort S, risk low-med (must round-trip mergeLists and _unsent string compare).

## Leftovers re-checked
- "לא היה על המדף": keep (9).
- "בסניף? לפתוח מצב סופר": not now; needs location permission prompt/battery, store mode is two taps.
- Recipe link import: not now (gadget, sites vary).
- "דחוף היום": not now; the note field covers it.
- In-app text size: not now; no evidence; better test system font 1.3/1.6 on list and store mode (break-ui).

## Moonshot
"שתף לרשימה" from WhatsApp: family member long-presses a message ("חלב, ביצים, 2 לחם") → Share → מבצעי רמי → preview (existing list_paste.dart parser + paste sheet) → added to the shared list. Non-technical people never need to learn the add screen. Needs a SEND intent-filter in app/tool/patch_android.py (not committed android/) and receiving code/plugin; can only be verified on a real phone. Effort M, risk medium, no format change.

## Live data
deals/23 (1,794 deals), catalog/23 (13,098 rows), history/23 (28 days, dealSince 2026-12-19) fetched fine, generated 2026-12-21 23:42. None of the findings depends on them.
