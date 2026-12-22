# BUGS lens, 2026-12-21/22 (after v0.1.88)
Repo untouched. Probe tests: scratchpad/bugs/app/test/probe_test.dart and probe2_test.dart (a copy of app/, with the mock server from offline_sync_test.dart). "Test" = reproduced there; "trace" = read in code only. No fix changes a stored-data format or the Firestore rules.

## 1. Adding a product the partner already bought silently loses the add
- Why: a needed item vanishes with no message. This is the core promise of the shared list.
- Where: app/lib/shopping.dart:302-306 (`_addTo` raises qty on the locally known open row) + :113-126 (`mergeLists`: row missing remotely = gone; `done` comes from remote). Polling runs only on the list tab (deals_screen.dart:137-142), so on the deals/prices tabs the local copy can be many minutes old, or older when offline.
- Scenario (test): B's phone still shows milk open. A bought it and pressed "סיימתי". B adds milk from the deals tab ("נוסף לרשימה") → remote list is empty and B's row disappears. If A only ticked it: the result is one row, qty 2, DONE, so A never sees that another is needed.
- Fix: in `mergeLists`, when a base row is open here with qty above base, and remote removed or ticked it, add an open row with the difference (deterministic id such as `<id>-2`, so a repeated merge stays idempotent). Refines the "removed on either side is gone" rule: update that comment and DECISIONS.
- Effort S-M · Risk med (merge core; needs tests for repeat/lost answer) · Format: no

## 2. With weak reception, the scan button and the finish-trip undo hang up to ~15 s or more
- Why: happens inside the store, exactly where reception is weak. Only when the list is shared, so new in 0.1.88.
- Where: shopping.dart:262-267 (`_apply` awaits `_sync`, 15 s timeout for GET and again for PATCH). Waiting callers: store_mode_screen.dart `_scanOnce` (`await sl.addItem`, `_scanning` stays true), list_screen.dart `_saveTrip` (`await sl.clearDone()` before the snackbar with "בטל"), list `_scan`, "כמו בפעם הקודמת", paste.
- Scenario (test, server that never answers): `addItem` and `clearDone` each complete after 15 s. In store mode: scan an item not on the list → "הוסף וסמן" → row appears but isn't ticked, and further scan taps do nothing until the timeout. After "סיימתי" the cart empties with no confirmation or undo until then. (UI consequence: trace.)
- Fix: in `_apply`, `unawaited(_sync())` after the local save (`_sync` catches its own errors). Existing sync tests that rely on the await need `await sl.pull()`, which joins the running sync.
- Effort S · Risk low-med (test changes) · Format: no

## 3. "סיימתי" deletes items the partner ticked while the "כמה שילמתם" dialog is open
- Why: they leave the list, are missing from the trip/budget, and "בטל" doesn't restore them.
- Where: list_screen.dart `_finishTrip(done)` / `_saveTrip`: `done` is captured before `askPaid`; then `sl.clearDone()` removes everything ticked by then (shopping.dart:368). Polling continues behind the dialog.
- Scenario (test at list level; dialog by trace): cart = A. Dialog open, partner ticks B, poll brings it. Save → both removed, trip has 1 line, undo brings back only A.
- Fix: replace `clearDone()` with `sl.removeAll([for (final i in done) i.id])`. B stays in the cart.
- Effort S · Risk low · Format: no

## 4. Idle polling rebuilds the whole app and rewrites the home widget every 8 seconds
- Why: battery and possible jank with the screen kept on for a whole shop.
- Where: shopping.dart:577-580 (`finally` always notifies) → deals_screen.dart `_onSettings`: `setState` (recomputes all deals) + `updateHomeWidget` (`goodDeals` again + up to 12 platform writes + a widget update).
- Scenario (test): 10 polls with no change → 10 notifications. The chain after it is by trace; jank/battery not measured.
- Fix: notify at the end only if items, `syncError` or `syncing` changed; and give the deals screen a separate list listener that doesn't call `updateHomeWidget` (the widget doesn't use the list).
- Effort S · Risk low · Format: no

## 5. Both people tick the same row at once: it goes back to "not bought"
- Why: the item looks still missing, so it may be bought twice.
- Where: store_mode_screen.dart `_tick`: after the hold (450 ms, 1100 ms after a scan) it calls `sl.toggleDone(id)` without checking the row is still open. `_flushLeaving` does check.
- Scenario (test at list level): partner's tick arrives during the hold → `toggleDone` flips it to open for everyone. Narrow window.
- Fix: in the delayed callback, toggle only if the row exists and is `!done` (same check as `_flushLeaving`).
- Effort S · Risk low · Format: no

## 6. Replacing a weighed product with a packaged one keeps the weight: wrong price
- Why: list total, cart total and the budget estimate are too low, and the row can't be corrected (its stepper edits qty, but the price uses kg).
- Where: shopping.dart:471-485 (`replaceItem` keeps `kg`), list_screen.dart:215, :418 (`byWeight: x.kg != null`), :1112/:1148. Older than 0.1.88.
- Scenario (test for the kept kg; price by trace): cheese at 0.5 kg → "החלף" to a ₪18.90 pack → counted as ₪9.45, store mode shows "500 גר׳". In today's branch 23 catalog, 95 of 670 weighed products have a packaged product as the top alternative (119 anywhere in the sheet; deals ignored). Only when the weight was set on the row.
- Fix: pass the new product's `weighted` to `replaceItem`; when false, set `kg = null`.
- Effort S · Risk low · Format: no

## 7. Joining a household pushes this phone's old rows to everyone, without asking
- Why: a phone that restored a backup, or left and rejoined, brings back things the family already bought.
- Where: shopping.dart:630-639 (only rows whose id is still remote are skipped); backup.dart restores `shoppingList` but not the code. Merging local items is intended; the missing part is the choice.
- Scenario (test: leave → family clears the row → rejoin → the row is back for all). Restore on a new phone, then join: same path, by trace.
- Fix: when the local list isn't empty, ask on join: "להוסיף גם את N הפריטים שבטלפון?" yes/no.
- Effort S · Risk low (No replaces the local list, so say it in the text) · Format: no

## 8. Creating or joining without a connection shows a raw English error
- Why: the first thing a family member sees of the feature.
- Where: list_screen.dart `_ShareHouseholdState._run`: `_err = e.toString()`; shopping.dart `_fetch`/`_write` throw `HTTP 403`, `TimeoutException…`, `ClientException… uri=…/households/<code>`.
- Scenario (trace): no reception → tap "הצטרף" → English exception text with a long URL that includes the code.
- Fix: show the text only when `e is String` and isn't "HTTP …"; otherwise "אין חיבור, נסו שוב".
- Effort S · Risk low · Format: no

## 9. A bought item can come back when the answer to the add was lost
- Why: "ghost" items on everyone's list. Rare.
- Where: shopping.dart:533-539: a lost write is recognised only if the remote list still equals it exactly; :115-117/:128-136 otherwise treat the row as new.
- Scenario (test): A adds milk, the write lands but the answer is lost (phone locked, dead spot). Partner buys and finishes. A's next sync adds milk again.
- Fix: no clean small one. If any row that was new in the lost write is present remotely, the write landed, so use `lost.merged` as base; that doesn't cover this single-row case. I'd leave it and note it.
- Effort M · Risk med · Format: no

## 10. An unreadable stored list would empty the family's list
- Why: very unlikely (needs corrupt storage) but the damage is for everyone and can't be undone.
- Where: shopping.dart:203-214: a corrupt `shoppingList` loads as [] while `listBase` stays valid, so the merge reads it as "deleted everything here". A single unreadable row is likewise treated as deleted.
- Scenario (test): corrupt list + valid base → remote list becomes empty.
- Fix: if `shoppingList` doesn't decode fully, set `_base = _copy(items)` (the existing "nothing changed here" fallback).
- Effort S · Risk low · Format: no

## Minor
- store_mode_screen.dart build: during the hold the ticked row isn't in the cost basket yet, so the header flashes "+ 1 בלי מחיר" on each tick (trace).

## Read, nothing found
- firestore.rules vs. the app's writes: fields, types, code alphabet; the 200,000-character limit is roughly 1,000 rows. Not run against live Firestore.
- Wrong code, conflict retry, sync during leave/join, backup restore inside a household, undo of finish while a sync runs.
- background.dart doesn't write the list. Clock differences affect only row order and the lost-answer case.
- aisle_order.dart, alternatives.dart, build.py `live_stores`.
- 429/5xx are retried on the next poll and shown as "אין חיבור".
