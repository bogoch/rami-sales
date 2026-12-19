# BUGS lens — confirmed findings (read-only audit, 2026-12-19)

Baseline: `flutter test` → 40/40 pass. `pytest pipeline/tests` → 14/14 pass. `flutter analyze` → 33 infos only (deprecations), 0 errors/warnings.
Experiments ran in /tmp/ns/bugs_ws (a copy of the repo). The repo was not modified.

---

## 1. List total uses the regular price when a product's catalog promo is a hidden coupon, even though a plain deal exists
- **Why it matters:** The list estimate, the store-mode cart total, the finish-trip amount saved to the budget, the "במבצע" marks and the cheaper-alternatives check all say "no deal" for products that really are on a normal deal. With the 23 fixture that is **91 products**, mostly chocolate, snacks and cakes (שוקולד פרה, במבה, עוגות הבית).
- **Where:** pipeline/build.py:323-325 (`on_promo.setdefault(code, d["id"])` keeps only one promo per product: the highest %, which is usually the ₪1 insurance coupon). app/lib/catalog.dart:140-149 (`effectivePrice` looks at that one `promoId` only). app/lib/screens/list_screen.dart:98 always skips `coupon` and `insurance`.
- **Scenario (run):** שוקולד פרה (regular ₪8.50) is in "קופון … ב1שח-הטבת ביטוח" (the catalog promoId) and also in "טבלאות שוקולד פרה עלית 3ב20". With 3 on the list → `effectivePrice` = 8.5, deal = null, cost **₪25.50**. At the till it is **₪20**.
- **Fix:** Have `effectivePrice` pick the best usable deal from an index of every deal by item code, as `plainPrice` already does (history.dart:164-180). Do the same for the `promoId != null` sort in `Catalog.search`.
- **Effort:** S · **Risk:** low (app only, no JSON change)

## 2. Restoring a backup doesn't reload the budget or recipes, so the next finished trip wipes the restored trip history
- **Why it matters:** The scenario is a new phone or a reinstall: they paste the backup, open the budget and see nothing. The first "סיימתי" then saves the empty in-memory list over the restored trips. Months of spending history and "saved since you started" are gone for good.
- **Where:** app/lib/backup.dart:113-138 reloads Settings, Watchlist and ShoppingList, but not `Budget.instance` or `Recipes.instance`. Compare main.dart:18-22. budget.dart:105-116 `_save()` writes the in-memory `trips`.
- **Scenario (run in a test):** fresh install → `restoreBackup({'trips': [2 trips], 'monthlyBudget': 3000})` → in memory: trips=0, monthly=null → `addTrip(...)` → stored trips = **1** (the 2 restored trips are lost, and so is the budget).
- **Fix:** Add `await Budget.instance.load(); await Recipes.instance.load();` and their `notifyListeners()` calls to `restoreBackup`.
- **Effort:** S · **Risk:** low

## 3. "Buy 4, get a gift" promo is shown as a 75% deal and costed at a quarter of the price
- **Why it matters:** This is a fake top deal in the Deals tab and the widget. Adding it to the list underestimates the cost by about ₪65.
- **Where:** pipeline/deals.py:114-160. `compute_item` treats `DiscountedPrice` as "N for X" whatever the promo type. `promo_tags` adds `gift` (line 75) but the promo is not marked complex. app/lib/logic.dart:118-133 `goodDeals` doesn't hide `gift` by default.
- **Scenario (fixture + run):** "קנה 4 מארזי ארומה - קבל כוסות מתנה" (tags gift, minBasket, limit; regular ₪21.90, promo 5.47, buyQty 4, pct 75) → the card shows "4 ב־₪21.9 −75%". `lineCost` for 4 = **₪21.90**, but the till charges **₪87.60** (plus cups).
- **Fix:** In `build_deals`, mark promos as complex when they carry `gift`, or have reward_type "0" with no per-item discount, or when DiscountedPrice ≈ one unit's regular price × 1 with buyQty > 1.
- **Effort:** S · **Risk:** low-med (could drop a few real deals; check it against the fixture)

## 4. Expired deals still set prices in the list, store mode and the Prices tab
- **Why it matters:** In the store with no signal (cached file), or when a store's files were carried over after a failed build (build.py:131, which happened on 2026-12-19), the list shows "במבצע" and deal prices for promos that ended. They pay more than the estimate, and the finished trip records "saved" money that wasn't saved.
- **Where:** app/lib/screens/list_screen.dart:46 and 155, and app/lib/screens/prices_screen.dart:38 and 52 build `_dealsById` from every deal in `file.deals`. Only the Deals tab and the background check filter with `isExpired`/`liveDeals` (logic.dart:33-37).
- **Scenario:** A file generated Thursday with a deal ending Friday, opened Saturday night offline. The deal is gone from the Deals tab but the list still prices it at the deal price and store mode says "במבצע".
- **Fix:** Build `_dealsById` from `liveDeals(widget.file!.deals)`. Rebuild it when the date changes, or check `isExpired` inside `effectivePrice`.
- **Effort:** S · **Risk:** low

## 5. Finish trip saves only the priced items to the budget, silently, and the amount can't be corrected
- **Why it matters:** Items typed, spoken or pasted from WhatsApp ("חלב", "לחם") have no barcode, so they get no price. A ₪600 shop can be saved as "נשמרה קנייה של ₪85". The monthly budget, the forecast and "נשארו X החודש" are then far too optimistic, and nothing says the amount is incomplete.
- **Where:** app/lib/screens/list_screen.dart:246-278 (`_priceOf` returns null when `code == null`, line 394-396, and those lines are skipped). The budget sheet can only delete a trip (budget_recipes.dart:166), not edit it.
- **Scenario:** Cart has 3 barcoded items (₪85) and 12 free-text items → the trip is saved as ₪85 with 15 items.
- **Fix:** Count the unpriced items. Say so in the snackbar ("+12 בלי מחיר") and offer "הזן סכום מהקבלה", which edits `Trip.total`. Tapping a trip in the budget sheet could edit it too.
- **Effort:** M · **Risk:** low

## 6. Text watches match inside words, so notifications fill with unrelated deals
- **Why it matters:** The point of watches is fewer, relevant alerts. A watch on "יין" (wine) alerts for סנסודיין toothpaste, קלווין קליין underwear and a מעיין pot set. A watch on "חלב" matches 84 deals, including סחלב and chocolate.
- **Where:** app/lib/watch.dart:24-28 does a plain substring `contains` on `searchText`.
- **Scenario (fixture):** watch "יין" → 45 matches, several of them not wine. The notification reads "N מבצעים על דברים שאתה עוקב אחריהם".
- **Fix:** Match at a word start, allowing a one-letter Hebrew prefix: `RegExp('(^|[\\s/(\\-])[והבלמשכ]?' + RegExp.escape(w))`.
- **Effort:** S · **Risk:** low

## 7. Undo or re-tick in store mode counts a product as bought again, so "often bought" fills with false entries
- **Why it matters:** After a few mis-taps in one trip, a product reaches count 3. It then shows up in "often bought" chips and in the Thursday "ממה שאתם קונים" summary (count ≥ 3).
- **Where:** app/lib/shopping.dart:177-187. `toggleDone` calls `_countBought` on every un-done → done change, and un-checking never decrements. Lines 252-257 skip the gap within 12 hours but still do `count + 1`. The paths are store_mode_screen.dart:76, 89 and 219 (tick, then בטל, then tick again; or "החזר" then tick).
- **Scenario:** tick חלב → בטל → tick → החזר → tick gives count +3 in one visit, so it becomes "frequent".
- **Fix:** In `_countBought`, if `days < 0.5` don't increment (same trip). Or decrement when un-checking within the same session.
- **Effort:** S · **Risk:** low

## 8. "Above ₪75" deals are priced at the deal price even when the basket is below the minimum
- **Why it matters:** This is minor for this family (their shops are usually above ₪75), but a small top-up trip ends up with too low an estimate, and the trip saved to the budget includes fake savings. There are 62 such deals in the fixture (58 at ₪75, 3 at ₪99).
- **Where:** app/lib/catalog.dart:125-149. `lineCost` and `effectivePrice` ignore `minBasket`. list_screen.dart:434-440 only shows a banner. `_saveTrip` (list_screen.dart:246-258) never checks the threshold.
- **Scenario (run):** a cart of just קולגייט אופטיק "ב8.90 מעל 75" → cost ₪8.90. The till charges ₪22.90.
- **Fix:** In `_saveTrip` and the total bar, compute the total twice: first without minBasket deals, then apply each one only if that subtotal is at least its `minBasket`.
- **Effort:** S · **Risk:** low

---
Checked and OK (no finding): deal dates and ends (date-only, local midnight, `calendarDays` is safe across daylight saving); generated time `.toLocal()`; Israel timezone in the pipeline (build.py:40, 377); the snap for buy-N totals (6.67×3 → 20); limit smaller than pack size; atomic cache write; the double-tap guard on finish trip; mounted checks in the list and store mode; the leftover `_leaving` flush on dispose.
