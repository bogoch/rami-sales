# Backlog · evening 2026-12-22 (mode: main, until 22:00). Focus: design and feel, new features, wow.
Discovery: ideas 10, design 10, outside 6. Skipped: security and bugs (no code changed since last night's whole-night review), user test (5/5 last night).
01 [v5 M med] The receipt: end of trip prints a paper receipt, savings count up, share, reopen from history. (ideas 1, design 1, outside 2)
02 [v4 S-M] Store mode route: a segment per department, "הבא:", drawn ticks. (ideas 4, outside 6)
03 [v4 S] Product photos in store mode. (outside 1)
04 [v4 M] "מה זז השבוע": shelf prices that moved. (ideas 2)
05 [v4 M] Added product flies to the list tab; calm tab change; dark snackbar. (ideas 5, design 5,8,9)
06 [v4 M] List feel: total never cut and rolls, ticked/added rows move instead of jumping. (design 3,4)
07 [v4 S] Multi-buy slots on the list + real price bars on the deal sheet. (ideas 3, design 7)
08 [v3 M] Budget made visual: months, trips, forecast. (ideas 8, design 6)
09 [v4 M med] "שווה עכשיו?": one-glance verdict on the product sheet. (ideas 6, outside 4)
10 [v3 S-M] Empty list offers today's best deals. (design 10)
11 [v3 S-M] Store mode: ticked row folds away. (design 2)
12 [v5 M med] FROM YONATAN 19:17: photos for ~90% of products (today ~57%), incl. fruit and veg, and one plate so photo and icon look alike; every design judged with photos.
M1 Moonshot: "הסל של השבוע בדקה", swipe through what you usually buy with a running total. Draft PR. (ideas 9)
Later: ₪/kg strip against similar products (ideas 7, wrong matches risk); month recap cards (outside 3); usuals as photo grid (outside 5).

## Leftovers from last night (still small)
- undoLines doesn't follow a row a sync joined or split (undoAdd does). - Renaming a free-text row to an existing name leaves two rows. - "נסו שוב" vs "נסה שוב": one wording pass. - Partner's changes are shown only in store mode, not on the list screen. - ☆ doesn't ask for notification permission. - Similar product matches on first words (toothbrush → toothpaste). - shared_text.dart is unused until PR 51 lands; remove if it is dropped.

## Status at the end of 2026-12-22 evening
Done: 01, 02, 03, 04, 05, 06, 08, 12, 13 (from Yonatan: open scanner, add in store mode, keyboard stays), 15 (night review fixes). Dropped: 07 slots (clutter, false "קיבלתם" with a min basket). M1 = draft PR 53.
Not started: 09 (dropped for now: Yonatan finds the app crowded), 10, 11. Deal-sheet price bars from 07.
Leftovers: two full-size photo views (photo_view.dart, screens/store_photo.dart); budget bar and receipt bar redden differently over budget; ProductPhotos.known/knownNone used only by tests; receipt feed can take 1.68s; the list's −% uses the regular price and the weekly deck uses the 30-day low.
The calmer design (list rows, bottom bar, deals) belongs to the design thread, PR 54.
