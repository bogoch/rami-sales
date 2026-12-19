# Round 2 design review: tonight's UI (8255358..HEAD)
Read-only. Screenshots: /home/user/rami-sales/.night-shift/reports/2026-12-19/... All S size. Line numbers are at HEAD (5c0fcef).

1. **List rows: names wrap after the 48px stepper change (regression)**
   - File: app/lib/screens/list_screen.dart:730 (card padding), :743 and :753 (gaps), stepper :1134-1159
   - Problem: since 029f1c1 the stepper is ~10 logical px wider (62 to 72). Names that fit on one line now wrap and leave one word or number alone on line 2 ("חלב תנובה 3% שומן / 1", "קפה נמס 200 גרם / רמי", "קוטג' ... 250 / גר"), so rows get ~20px taller. Compare 19/after-list-rows-390.png (and -dark) with 19/before-list-rows-390.png.
   - Fix: keep the 48 tap targets and take the 10px from padding. Card padding `EdgeInsetsDirectional.fromSTEB(10, 8, 6, 8)` becomes `fromSTEB(10, 8, 0, 8)` (the + button's own padding already insets its glyph). Both `SizedBox(width: 10)` (after the radio, after the tile) become `SizedBox(width: 8)`.
   - Risk: low. The + glyph sits ~6px closer to the card edge. Recheck 390 light/dark.

2. **Settings: club-number subtitle wraps to 2 lines**
   - File: app/lib/screens/settings_screen.dart:53
   - Problem: 'לא חובה. יופיע במצב סופר, כדי שלא תחפשו בקופה' is 46 chars and wraps, leaving "בקופה" alone, and the tile is taller than the branches tile above it. See 26/after-settings-empty.png.
   - Fix: `const Text('לא חובה · יוצג בקופה במצב סופר')`
   - Risk: none (copy only).

3. **Club-number dialog: helper text has brackets and a period**
   - File: app/lib/screens/settings_screen.dart:285
   - Problem: 'נשמר רק בטלפון הזה (ובגיבוי).' Brackets and a trailing period on a short helper. See 26/after-dialog.png.
   - Fix: `'נשמר רק בטלפון הזה ובגיבוי'`
   - Risk: none.

4. **Club-number dialog: digits sit on the left under right-aligned text**
   - File: app/lib/screens/settings_screen.dart:275 (TextField)
   - Problem: the field is `textDirection: ltr` with the default start alignment, so "0501234567" hugs the left edge while the title, hint and helper are right-aligned. The alignment is mixed. See 26/after-dialog.png.
   - Fix: add `textAlign: TextAlign.right,` to the TextField (digit order stays LTR, and the hint lines up with the title).
   - Risk: low.

5. **Deal card tags are invisible in dark mode (affects the new "תמיד במבצע" tag)**
   - File: app/lib/screens/deal_card.dart:225 (`_Tag`)
   - Problem: the default tag fill is `cs.surfaceContainerHigh`, which is the dark card's own color (deal_card.dart:40). So in dark mode "קופון" and tonight's "תמיד במבצע" show as bare grey text with no pill, while light mode has pills. See 14/after-hero-dark-390.png ("קופון" under the first card) vs 14/after-top-390.png.
   - Fix: `color: color ?? (cs.brightness == Brightness.dark ? cs.surfaceContainerHighest : cs.surfaceContainerHigh),`
   - Risk: low. Check that the tag still reads at 4.5:1 (onSurfaceVariant on surfaceContainerHighest).

6. **Budget sheet: two ways of addressing the user in one sheet**
   - File: app/lib/screens/budget_recipes.dart:217 and :225 (tonight's :229 uses plural)
   - Problem: tonight's hint says 'לחצו על קנייה...' (plural), while the empty text says 'לחץ על "סיימתי"' (masculine singular) and the button says 'קבע תקציב חודשי'. The rest of the app uses plural (כתבו, הוסיפו, תחפשו, שילמתם). See 23/after-390-budget.png.
   - Fix: :217 → `budget == null ? 'קבעו תקציב חודשי' : 'שנו תקציב'`. :225 → `'כאן יופיעו הקניות. בסוף קנייה לחצו "סיימתי" ברשימה, והסכום יישמר'`
   - Risk: none.

7. **Budget sheet: the "קבע תקציב" button is indented from the column**
   - File: app/lib/screens/budget_recipes.dart:215 (TextButton.icon)
   - Problem: the default TextButton padding pushes the pencil ~14px in from the edge that the total, the forecast, "חסכת" and the trip rows (contentPadding zero) all share. The link looks off-grid. See 23/after-390-budget.png.
   - Fix: add `style: TextButton.styleFrom(padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 12, 8)),`
   - Risk: low. The tap target stays 48 high (padded tapTargetSize).

8. **List empty state: long body text with a one-word second line**
   - File: app/lib/screens/list_screen.dart:599
   - Problem: 'כתבו מוצר למעלה, או הוסיפו מבצע מסל הקניות שבכרטיס.' wraps and leaves "שבכרטיס." alone on line 2, with a trailing period. "סל הקניות שבכרטיס" is also unclear: it points at an icon on another tab. See 19/after-list-empty-390.png.
   - Fix: `'כתבו מוצר למעלה או הוסיפו מהמבצעים'`
   - Risk: none.

Also seen, not in the 8 (lower value or older code):
- The deal-summary banner on the list is inset 2px from the rows (list_screen.dart:993 `margin: fromLTRB(2, 2, 2, 8)` → `fromLTRB(0, 2, 0, 8)`).
- Prices in the trip sheet mix "₪15" with "₪13.80" in one column (money() drops ".00"), budget_recipes.dart:360.
- The "הכל" category tile uses a hard-coded #D62828, which is not the brand primary (deals_screen.dart:621, older code).
- The store-mode progress bar does not move while a ticked row is still in its "leaving" moment (store_mode_screen.dart:233, older behavior).
