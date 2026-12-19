# Round 2 bug hunt — tonight's changes (8255358..HEAD)

Three confirmed bugs (by code reading plus probe tests run in a scratch copy; the repo was not touched).

## 1. Closing the "סיימתם קנייה" dialog any way but its buttons still finishes the trip, and can lose its undo
- Where: app/lib/screens/list_screen.dart:267-269 (`final paid = ask?.paid;`) with app/lib/screens/budget_recipes.dart:25 (`barrierDismissible: !finishing`)
- Scenario: tap "סיימתי" → the paid dialog opens. `askPaid` returns null when the dialog is dismissed, and `_saveTrip` treats null the same as "דלג":
  - Android back (barrierDismissible doesn't block it) → the trip is saved with no paid amount and the cart is cleared, though the user meant to cancel.
  - A notification tap or app-shortcut while the dialog is open → `popUntil(isFirst)` closes it → same result. `_goTab()` then calls `clearSnackBars()`, so the "בטל" undo snackbar for that trip disappears at once: the cart is gone and nothing on screen brings it back.
- Fix: in `_saveTrip`, `if (ask == null) return;` (cancel = nothing saved, the cart stays). Optionally wrap the finishing dialog in `PopScope(canPop: false)`.
- Effort S · Risk low

## 2. Restoring a backup made before tonight shows the new-member coupons again
- Where: app/lib/backup.dart:198-215 (`restoreBackup`) with app/lib/settings.dart:82-85 (the one-time `newMemberDefaultApplied`)
- Scenario: the new build runs once (fresh install or update), which sets hiddenTags={insurance,newMember} and newMemberDefaultApplied=true. The user then restores an older backup (hiddenTags=[insurance], no newMemberDefaultApplied key). The restore overwrites hiddenTags, but the device's flag stays true, so `Settings.load()` never re-adds newMember. Result: the "…מצטרפים" coupons are back in deals, watch matches and notifications, and the user never chose that. Probe output: `fresh hidden: {insurance, newMember}` → `after restore hidden: {insurance}`.
- Fix: in `restoreBackup`, before `loadAll`, remove every `*DefaultApplied` key the backup doesn't contain (`newMemberDefaultApplied`, `insuranceDefaultApplied`), so the one-time defaults are applied again on top of the restored hiddenTags.
- Effort S · Risk low

## 3. List total and finished-trip estimate charge full price when a product is on two deals
- Where: app/lib/screens/list_screen.dart:411-418 (`_priceOf` → `groupQty` counts every list line whose barcode is in the deal) vs list_screen.dart:385-392 (`_dealQty` counts only lines whose *own* `_priceOf` picked that deal), used in lineCost at :255 (finish), :313 (store-mode cart) and :321 (row price)
- Scenario: X is on deal A "2 ב־10, any flavour" (X,Y) and on deal B "X ב־6". Y is on A and on C "Y ב־4". Regular price is 8. List: X×1, Y×1.
  - `_priceOf(X)` thinks the pair is complete (group=2), so it picks A at 5 instead of B at 6.
  - `_priceOf(Y)` picks C at 4.
  - `_dealQty(A)` then counts only X (1), so lineCost charges X the regular ₪8.
  - Shown total ₪12; the real best is ₪10. The trip saved to the budget is wrong in the same way. The same thing happens at "סיימתי" when Y stays open on the list: the deal is picked using open rows, but the cost is counted over the cart only.
  - Confirmed by probe: `x picks A, y picks C · x=8.0 y=4.0 total=12.0`.
  - Branch 23's live deals have 85 barcodes on two or more plain deals, so this can happen with real data.
- Fix: use one group count for both picking and costing. Either have groupQty in `_priceOf` count only lines that would take that deal, or, simplest, after picking check `lineCost(ep, qty, groupQty: _dealQty(ep.deal, among))` and fall back to `effectivePrice(p, …, qty: qty)` without groupQty when that is cheaper. At finish and in the store-mode cart, count over the same set of rows (`among: done`) when picking the deal too.
- Effort M · Risk med (touches every list price)

## Checked and found OK
- Store-mode scan → tick/undo/finish flush: toggleDone changes the list synchronously, so `onFinish` sees the flushed rows.
- Trip-count entries across clear/undo/pull.
- `tripLinesToAdd` dedupe.
- `Trip` identity in `setPaid` (the sheet rebuilds on Budget changes).
- Notification payload → tab mapping.
- liveDealsById used by every ProductSheet caller.
- Watch / free-text whole-word matching against real deals/23.json (no false hits found for common words).
- Code128 checksum.
- parsePaid round-trips with money().
