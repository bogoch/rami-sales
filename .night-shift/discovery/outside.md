# OUTSIDE VIEW: what similar products do that מבצעי רמי doesn't (one family, one branch 023)

Products looked at: Bring! (getbring.com/en/features), AnyList (anylist.com/lists), OurGroceries (App Store page), Pricez (App Store IL page + version history). Also searched: CHP and Zap Market. Those are about comparing stores, so I skipped them.
I checked app/lib (grep) for each finding below and none of them exists yet.

Already in the app, so dropped: dark mode (main.dart darkTheme), offline cache + "updated X ago" (data.dart, deals_screen), price-drop alerts, unit-price alternatives, barcode scan, voice input, often-bought, undo on delete, wakelock in store mode, complete-the-deal (Pricez's "list item doesn't meet the deal's conditions" flag).
Blocked on the user: a real-time shared family list. Bring, AnyList, OurGroceries and Pricez all treat it as a core feature. shopping.dart already has `household` + `kFirebaseProject` and only needs Firebase setup. This is the most important missing piece compared with these products, but it can't be done overnight.

## Findings, best first

### 1. Aisle order that matches branch 023, learned from store mode
- Who has it: AnyList ("reorder categories to match your store's layout"), OurGroceries (organize by aisle), Bring (sort by aisle).
- Why it matters here: the family walks one store, so they always walk the same route. Today `departmentOrder` in alternatives.dart is a fixed constant shared by the list and store mode. A list ordered to match the real walk is the main reason people use aisle sorting.
- Where: alternatives.dart (`departmentOrder`/`departmentRank` read a saved order), settings.dart (persist it), a reorderable sheet in screens/settings_screen.dart or the list's sort menu. Cheapest version, with no UI: in screens/store_mode_screen.dart, record the order of departments as items are ticked, and after 2–3 trips use the median order.
- Effort: S (manual reorder) / M (learned order). Risk: low. Fall back to the current order if nothing is saved. Tests use `departmentRank`, so keep its signature.

### 2. Club card at the checkout, inside store mode
- Who has it: Bring ("save loyalty cards in the app").
- Why it matters here: the app already shows club-only deals ('club': 'מבצעי מועדון' in settings.dart) and tells people to clip coupons "before the till" (list_screen.dart:833). The last step in the shop is showing the Rami Levy club card / phone number. A "show my club card" button at the end of store mode (the card number big, optionally as a Code128 barcode drawn with a CustomPainter, no new package) saves digging for the card or the other app.
- Where: settings.dart (club number, local only), screens/store_mode_screen.dart (button next to the finish / total area), small painter in ui.dart.
- Effort: S (big number) / M (barcode painter). Risk: low. It's personal data, so keep it in shared_preferences only and include it in backup export only if the user opts in (backup.dart).

### 3. "You're at the branch" → offer store mode
- Who has it: AnyList Complete (location reminders near a store).
- Why it matters here: there's only one store, so the check is a single distance test against branch 023. geolocator is already a dependency (store_picker.dart uses it in the foreground). Real geofencing needs background location permission, which brings permission friction and battery cost, so I don't recommend it. Light version: when the app opens and the phone is within ~150 m of branch 023, show a one-tap banner on the List tab: "נראה שאתם ברמי לוי, להיכנס למצב קנייה?".
- Where: screens/list_screen.dart (banner), reuse the location code from store_picker.dart. Branch coordinates come from stores.json if it has them, otherwise a constant in settings.dart.
- Effort: S–M. Risk: medium (permission prompt). Only run it if location permission is already granted. Never ask for it just for this.

### 4. Re-add from recent trips ("what we bought last time")
- Who has it: AnyList (recently crossed-off/deleted items you can add back), OurGroceries (search past items as you type).
- Why it matters here: `Trip` in budget.dart stores only date/total/saved/count. Once a trip is finished, the item names are gone, apart from what the often-bought logic keeps. Keeping item names and codes per trip enables "add last week's basket" and a trip detail view in the budget screen. It also gives the budget's forecast and the receipt-OCR work real data later.
- Where: budget.dart (`Trip` gains an optional items list, as a backward-compatible JSON field), screens/list_screen.dart `_saveTrip` (already builds `copies`), screens/budget_recipes.dart (trip detail + "הוסף הכל לרשימה").
- Effort: S–M. Risk: low if the field is optional. Watch the shared_preferences size: cap it at the last ~10 trips.

### 5. Import a recipe from a link
- Who has it: Bring ("save recipes from the internet", ingredients straight to the list), AnyList, OurGroceries.
- Why it matters here: recipes.dart has built-in recipes plus a recipe of the week, but the family's own recipes live on Hebrew sites and in WhatsApp. Most recipe sites publish schema.org `Recipe` JSON-LD (`recipeIngredient`). Fetch the page, parse the JSON-LD, then send the ingredient lines through the existing paste-from-WhatsApp parser (list_paste.dart) and catalog matching.
- Where: recipes.dart (custom recipes persisted), list_paste.dart (reuse), screens/budget_recipes.dart (paste-a-link field). The Android share intent ("share to מבצעי רמי") would be a later step and needs a manifest change.
- Effort: M. Risk: medium. Sites vary and some have no JSON-LD. Fall back to "paste the ingredient text".

### 6. "Wasn't on the shelf" in store mode
- Who has it: no product I looked at shows this exactly. It's my own idea, built from the Pricez "flags on list items" pattern and the AnyList item states.
- Why it matters here: with one branch, stock gaps repeat (the same product is often missing). A third swipe or button in store mode marks the item "לא היה". It stays on the list for next time, and after 2 misses the list shows "לא היה בפעמיים האחרונות, אולי חלופה?" linking to the existing cheaper-alternatives sheet.
- Where: shopping.dart (`ListItem.missCount`), screens/store_mode_screen.dart, screens/list_screen.dart (hint → alternatives.dart).
- Effort: S–M. Risk: low.

### 7. Large-text pass / in-app text size
- Who has it: Pricez (enlarged-font option in its version history).
- Why it matters here: deals_screen.dart already clamps some heights with `textScalerOf`, but list_screen, store_mode_screen and deal_card have fixed-size rows. Store mode is used one-handed while walking, often by an older family member. Either test at system font scale 1.3/1.6 and fix the overflows, or add a "טקסט גדול במצב קנייה" toggle that wraps store mode in `MediaQuery(textScaler: …)`.
- Where: screens/store_mode_screen.dart, screens/deal_card.dart, screens/list_screen.dart. Add a widget test that pumps at textScaleFactor 1.6 and checks for no overflow.
- Effort: S. Risk: low.

### 8. "Urgent / must today" flag on a list item
- Who has it: Bring (urgency labels on items).
- Why it matters here: on a quick weekday trip only some items matter. A ⚑ flag puts urgent items at the top of store mode and in the widget, and the WhatsApp share could say "חובה: …".
- Where: shopping.dart (`ListItem.urgent`), screens/list_screen.dart (long-press menu), store_mode_screen.dart (sort first), home_widget.dart.
- Effort: S. Risk: low. Lower value than 1–7 because pins and notes already partly cover it.

## Skills guidance that applies (hebrew-rtl-mobile-ui, text only)
- Touch targets ≥ 44px and one primary action per card. This applies to new store-mode buttons (#2, #6): keep them as large tap rows, and keep the "wasn't there" action secondary.
- Wrap numbers and Latin text inside Hebrew in LTR (`<bdi>`/dir=ltr). In Flutter, show the club card number (#2) and prices in a `Directionality(ltr)` / `textDirection: TextDirection.ltr` so they don't jumble.
- Use bottom sheets for pickers and secondary actions and modals only for confirmations. This fits the aisle reorder (#1) and the recipe-link import (#5).
- Errors say what to do next in plain Hebrew. For #5 when a site has no recipe data: "לא הצלחנו לקרוא את המתכון, הדביקו את רשימת המצרכים".
(SearchSkills found nothing specific for Flutter, Android, grocery or accessibility besides hebrew-rtl-mobile-ui. The installed yonatan-skills:break-ui is relevant to the #7 test.)
