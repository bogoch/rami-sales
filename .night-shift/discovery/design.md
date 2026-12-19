# Design lens — rami-sales (main), 2026-12-19

Screens shot with the web build (390x844 @2x, 1280x900, plus dark mode). Copies are in
/home/user/rami-sales/.night-shift/reports/2026-12-19/before/ :
deals-390, deals-cards-390, deal-sheet-390, prices-390, list-390, watch-390, settings-390, deals-dark-390, deals-1280, deals-cards-1280, list-empty-1280.

Overall: a calm, mostly well-made app. Warm neutral surfaces, Pressable springs, reduced-motion handling, static skeletons, and the RTL of prices is right (₪ is on the correct side, `textDirection: ltr` on percent signs, "2 ב־10" reads correctly). No gradients or glows. The findings below are polish plus one structural gap (desktop). There is nothing broken on the phone.

## 1. The "הכי שווים היום" hero cards are saturated category slabs (green, teal…) that drown out the brand red
- Why: these are the loudest things on the main screen, and the color changes from card to card (green carrot, teal coffee, and so on). That goes against the settled taste: warm neutrals with brand red only as an accent. In dark mode the bright green #23703A-ish slab on #1C1B1A is glaring. Each card also has a big empty middle: the 176px height is mostly a `Spacer`.
- Where: app/lib/screens/deals_screen.dart:812-818 (bg = category color darkened by 0.1), :649 (height 176).
- Screens: deals-390.png, deals-dark-390.png, deals-1280.png.
- Change: give all hero cards one surface, the warm ink already used for snackbars (`cs.inverseSurface`, #2B2927 light / keep the light #E6E3DF variant or surfaceContainerHigh in dark). Make the % `display 36` in brand red (#FFB3AE on ink, i.e. `cs.inversePrimary` in light). Keep the category color only in a 44px tinted tile holding the icon or product image, the same `CategoryTile` the list uses. Lower the height to about 150 so the empty band goes.
- Effort S · Risk: low (visual only). Taste call, so show the user before and after.

## 2. At 1280px the app is a stretched phone
- Why: the search field is 1950px wide, deal cards stretch edge to edge with the % 1700px from the product name, the hero is about 1650px wide, and the empty list floats in the middle. The bottom nav's 4 items spread across the full width.
- Where: app/lib/main.dart:87 (MaterialApp, no `builder`), app/lib/screens/deals_screen.dart:498-505 (Scaffold/NavigationBar), deal_card.dart:43.
- Screens: deals-1280.png, deals-cards-1280.png, list-empty-1280.png.
- Change (S quick win): in `MaterialApp.builder`, wrap the child as `ColoredBox(surfaceContainer) > Center > ConstrainedBox(maxWidth: 640)` so every screen, sheet and the bottom nav become a centered column. (M, better): from 1000px, put `NavigationRail` on the start side in place of the NavigationBar, cap the content at 1100, show deal cards in a 2-column `SliverGrid` (mainAxisExtent about 170), and cap the hero `viewportFraction` so each card is about 420px wide.
- Effort S (cap) / M (rail + grid) · Risk: low. The phone layout is unchanged below the breakpoint.

## 3. List: red "מבצע · N מבצעים על זה" on every row, plus a red banner, is red overload
- Why: with 7 items, all 7 rows carry a red pill and a red line of text, and a pink banner above says "7 פריטים במבצע". Red stops meaning anything, and the row's key info (the name, and a price if there is one) loses weight. "6 מבצעים על זה" is also vague: it counts matching deals, not what you save.
- Where: app/lib/screens/list_screen.dart:722-741 (pill + text in `cs.primary`).
- Screen: list-390.png.
- Change: keep the small `_DealPill` and change its text to the best % ("עד ‎−40%") in place of "מבצע". Show the "N מבצעים" count in `onSurfaceVariant`, not primary. Use primary text only when an exact matched price exists (`ep?.item != null`). Optionally hide the top banner when every open item already shows a pill.
- Effort S · Risk: low.

## 4. The list total says "הערכה: ₪0" in 20px bold when nothing has a price
- Why: a bold ₪0 reads as a real estimate. The real state ("7 בלי מחיר") sits in small grey text below it.
- Where: app/lib/screens/list_screen.dart:1116-1127.
- Screen: list-390.png.
- Change: when `total == 0 && unpriced > 0`, show the headline "$count פריטים" and the subline "אין עדיין מחיר לפריטים. לחיצה ארוכה מקשרת למוצר". When some items are priced, show "הערכה: ₪X+" (a trailing + means some items are unpriced).
- Effort S · Risk: low.

## 5. First-run snackbars stack and follow you to every tab and to Settings
- Why: on first load, the threshold notice (6s) appears, then the swipe tip (6s). The swipe tip ("החלקה שמאלה מוסיפה לרשימה…") then shows over Prices, Watch, List and even the Settings route, where it means nothing. It covers about 70px of content each time, and at 1280 it is a 1950px black bar.
- Where: app/lib/screens/deals_screen.dart:229-240 (_maybeSmartThreshold), :539-547 (_maybeTip). Theme: main.dart:74-78.
- Screens: deals-390.png, prices-390.png, watch-390.png, settings-390.png, deals-1280.png.
- Change: (a) Show the swipe tip only after the threshold snackbar closes (`.closed.then`), and only while `_tab == 0`. Better: make it a one-time inline hint row above the first deal card that hides on the first swipe. (b) Call `hideCurrentSnackBar()` in `_goTab` and before pushing Settings. (c) Set `snackBarTheme.width: 560` for wide screens (Flutter does not allow `width` together with insetPadding, so pick one by screen width).
- Effort S · Risk: low.

## 6. The top of Deals uses about 70% of the first screen before the first real deal
- Why: on 390x844 the first deal card starts at y≈585. Above it sit a 116px expanded title at 1.7x ("מבצעי רמי" at about 34px), then the store line, search, category tiles (92px), the hero (176+40) and the segment control. The main job (scan today's deals) needs a scroll.
- Where: app/lib/screens/deals_screen.dart:316-323 (expandedHeight 116, expandedTitleScale 1.7), :345-370 (separate store row), :649.
- Screen: deals-390.png.
- Change: set expandedHeight to 96 and expandedTitleScale to 1.4. Move "סניף גוש עציון · עודכן 17:43" into the expanded title area as a 12px subtitle under the title, which saves the 40px row. With the hero at 150 (finding 1), the first card lands at about y≈470.
- Effort S · Risk: low. Watch that the pinned collapsed bar still doesn't show the search field peeking under the glass (visible in deals-cards-390.png: a cut edge of the search pill under the title bar).

## 7. Deal sheet: the WhatsApp button shows a mirrored paper plane that reads as a "back <" chevron
- Why: `Icons.send_rounded` auto-mirrors in RTL and points left, so inside the pink tonal circle it looks like navigation, not sharing. The copy button next to it is an outlined circle in a different style, so the three actions don't read as one group.
- Where: app/lib/screens/deal_card.dart:281-283, :409.
- Screen: deal-sheet-390.png.
- Change: use `Icons.share_rounded` (or a WhatsApp glyph if one exists in assets) and give both secondary buttons the same style (`IconButton.outlined`, size 48). Keep the filled red "הוסף לרשימה" as the only filled control.
- Effort S · Risk: none.

## 8. Touch targets under 48: deal-card add button (44), list stepper (40 wide), sheet star/cart
- Why: the brief asks for at least 48. The add-to-list circle on every deal card is the most-tapped control in the app, and it is 44.
- Where: app/lib/screens/deal_card.dart:145 (`minimumSize: Size(44,44)` + `VisualDensity.compact`), list_screen.dart:1083,1095 (`minWidth: 40`), and the kg stepper around :1058-1072.
- Screens: deals-cards-390.png, list-390.png.
- Change: use `Size(48,48)` and drop `compact` on the card. Set the stepper buttons to `minWidth: 48`. The trash and + icons in a row are already 64px apart, so they still fit at 390.
- Effort S · Risk: none.

## 9. Prices screen: weak empty state and the chip row is misaligned
- Why: the idle screen is one grey sentence floating mid-screen, with no cue that you can scan a barcode or speak, and nothing useful to start from. The "רק במבצע" chip row is padded 12 while the search field above is 16, so the chip sticks out 4px. "13091 מוצרים בסניף" has no thousands separator.
- Where: app/lib/screens/prices_screen.dart:132 (padding 12 → 16), :157 (format with `NumberFormat.decimalPattern('he')` → "13,091"), :186-196 (empty state).
- Screen: prices-390.png.
- Change: build the empty state like the list's (icon + title + two tonal buttons "סריקת ברקוד" / "חיפוש קולי"), or show a few recent searches or "המוצרים שלכם" chips. Fix the padding and the number format.
- Effort S · Risk: none.

## 10. List empty state: the two actions have mismatched widths and stack unevenly
- Why: "הדבקה מוואטסאפ" (tonal) and "סריקת ברקוד" (outlined) center at different widths, one above the other at 390. It looks unfinished next to an otherwise tidy screen.
- Where: app/lib/screens/list_screen.dart:581-590 (Wrap).
- Screen: list-390.png (before adding items; see also list-empty-1280.png, where they sit side by side).
- Change: on phone, use a `Column` with both buttons at the same fixed width (`SizedBox(width: 240)`) or both `minimumSize: Size(240, 48)`, keeping Wrap above 600px.
- Effort S · Risk: none.

Not proposed (already good): bottom nav, the warm neutral palette, category tile tints, the deal-card RTL number formatting, the static skeleton, the spring Pressable, Watch screen layout, the Settings structure.

Minor, not ranked: the free-text list item "חלב" got the generic tag tile, not the dairy tile (category guess); dark-mode Settings switches in the off state are low contrast (M3 default).
