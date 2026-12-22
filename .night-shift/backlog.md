# Backlog · night 2026-12-22 (mode: main, until stopped)
Order: bugs+security → design → features → polish. Theme: the shared list must be dependable for the family (v0.1.88 released 22.12, before two real phones tried it).
Leftovers of 19.12 re-checked: 25 (ETag) dropped again (can't verify, small win); "location opens store mode", "recipe from link", "דחוף היום", "in-app text size" dropped (low value; note field and system font scale cover them); "לא היה על המדף" kept as 11.

## Bugs & security
01 [v5 S low] Two people: a late tick must not un-tick the partner's; finishing a trip removes only the rows in that trip. (bugs 3,5)
02 [v4 S-M] One broken row / wild number in the shared list must not stop sync or break the screen; unknown fields survive; a corrupt local list never empties the family's. (sec 1,2; bugs 10; ideas 10)
03 [v3 S low] Pipeline: NaN price can't make a store's file unreadable; cap raw download. (sec 3,5)
04 [v5 S low-med] Weak reception: adding/scanning/finishing never waits for the network; idle polling doesn't redraw the app and widget every 8 s. (bugs 2,4)
05 [v3 S low] Replacing a weighed product with a packaged one clears the weight. (bugs 6)
06 [v4 S-M med] Adding a product the partner just bought isn't lost. (bugs 1)
07 [v5 S-M low] Invite by WhatsApp, join by pasting the whole message, ask before adding my old items, Hebrew errors, confirm before leaving. (bugs 7,8; ideas 5-7; outside 4,5; sec 7)
10 [v3 M med] Background reminders read the shared list fresh (read-only) before building a message. (ideas 8)

## Features (≤ ~1/3)
08 [v4 M low] Store mode: say when the other person adds or ticks something. (ideas 3, outside 2)
09 [v3 S low] Quiet sync state on list and store mode ("לא נשלח עדיין"). (ideas 4, outside 3)
11 [v3 S-M low] "לא היה על המדף" in store mode. (leftover, ideas 9)
12 [v2 S low] "אני בדרך לסופר, חסר משהו?" WhatsApp. (outside 7)

18 [v3 S low] Recipe total says how many ingredients have no price (like the list does). (from 15)

## Design / polish
13 [v3 S-M low] Accessibility guideline tests (targets, labels, contrast), large text. (outside 8)
14 [v3 S low] Calmer rows: who added it only when it's someone else, no lonely wrapped words, no "לא ידוע" brand. (design 7-9)
15 [v5 S-M low] Search finds the product you typed: "חלב" → milk, "ביצים" → eggs; fixes the store-mode department of free-text items too. (user test 1)
16 [v3 S low] Store mode: scan button no longer covers a row; "סיימתי" as a real button. (design 5, user test 7)
17 [v2 S low] List row says "₪1 עם קופון" when a coupon exists. (user test 6)

## Moonshot
M1 Share a WhatsApp message ("חלב, ביצים, 2 לחם") straight into the shared list, with a preview. Own draft PR (needs a real phone). (ideas)

## Report only
Portal TLS certificate not verified (needs a check against the portal first); workflow actions not pinned; pubspec.lock not committed; Firestore quota can be used up by strangers; a lost server answer can bring a bought item back (rare, no clean fix).

## Round 2 (01:05-)
20 [done] sync leftovers. 21 [v4 M med] Cached prices first in weak reception, and refresh on resume. (ideas 2, bugs 1)
22 [v3 S low] Ask for notification permission also from the list and settings. (ideas 1)
23 [v3 S low] An empty portal file never replaces good data. (security 1)
24 [v3 S-M med] A tick made during a slow sync isn't lost. (bugs 2)
25 [v3 S-M low] List screen: invite pasted into the paste sheet opens the join sheet; "כבר ברשימה" with undo; rename a free-text row; partner's changes marked on the list. (security 2, ideas 3,5,6)
Report only: open the app on the list if that was last used (ideas 4, his taste call).

## Left after 2026-12-22 (all small)
- undoLines doesn't follow a row a sync joined or split (undoAdd does). - Renaming a free-text row to an existing name leaves two rows. - "נסו שוב" vs "נסה שוב": one wording pass. - Partner's changes are shown only in store mode, not on the list screen. - ☆ doesn't ask for notification permission. - Similar product matches on first words (toothbrush → toothpaste). - shared_text.dart is unused until PR 51 lands; remove if it is dropped.
