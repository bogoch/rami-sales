# Backlog · night 2026-12-19 (mode: main)
Order: bugs+security → design → features → polish. v=value 1-5, effort, risk.

## Bugs & security
01 [v5 S low] One true price: `effectivePrice` picks the best eligible deal for the product (all deals, respects hidden tags), used by list, store mode, prices, Thursday summary. (bugs#1, ideas#1)
02 [v4 S low] Backup: restore reloads Budget/Recipes (trips lost today); app survives a corrupt stored value (try/catch around load); household code not exported in backup. (bugs#2, sec#2, sec#3)
03 [v3 S low] Household code: reject codes not matching the generated format before building the Firestore URL. (sec#1 app part)
04 [v4 S low-med] Pipeline: "buy N get a gift" promos priced as N-for-price → mark complex, no fake 75%. (bugs#3)
05 [v4 S low] Expired deals (end < now) ignored for prices in list / store mode / prices tab. (bugs#4)
06 [v3 S low] Text watches match whole words (יין ≠ סנסודיין). (bugs#6)
07 [v3 S low] Undo / re-tick doesn't count a product as bought twice. (bugs#7)
08 [v3 S low] Notification taps open the right tab (list alerts → list). (ideas#2)
09 [v3 S low] Pipeline: cap decompressed size (gzip/zip bomb). (sec#5)
10 [v2 S low] Updater: accept only this repo's GitHub release asset URLs. (sec#7)
11 [v2 S low] Pipeline carry_over: skip non-digit store ids. (sec#8)

## Design (taste calls get before/after screenshots)
12 [v4 S low] List: "הערכה ₪0" → honest total (item count + "N without price"). (design#4)
13 [v3 S low] List rows: one pill with best %, deal count in grey, less red. (design#3)
14 [v4 S med] Hero cards: one warm surface, % in brand red, category colour only in icon tile; calmer in dark. (design#1)
15 [v3 S low] 1280px: centered max-width column. (design#2)
16 [v3 S low] First-run snackbars: one at a time, only on the deals tab. (design#5)
17 [v2 S low] Deals header shorter, first deal higher. (design#6)
18 [v2 S low] WhatsApp share icon not a mirrored chevron; touch targets ≥48. (design#7,#8)
19 [v2 S low] Prices idle empty state + thousands separator; list empty buttons equal width. (design#9,#10)

## Features (≤ ~1/3)
20 [v4 S-M low] Finish trip: optional "paid at the till" amount, priced vs unpriced shown. (ideas#4, bugs#5)
21 [v3 S low] "Always on" badge for deals running >90 days; new-member coupons (מצטרפים) hidden by default. (ideas#3)
22 [v3 S-M low] Store mode: scan barcode to tick an item. (ideas#5)
23 [v3 S-M low] Save items of each finished trip + "add last trip back to the list". (ideas#8, outside#4)
24 [v3 S low] Price chart: "deal prices collected since 19.12" honesty line. (ideas#10a)
25 [v2 S-M low] Conditional download (ETag/If-None-Match) instead of forcing full 3.7MB. (ideas#6) — web can't verify 304; careful.
26 [v2 S-M low] Club card number big in store mode. (outside#2)

27 [v4 S-M low] Free-text list items match deals by whole word (reuse watch.dart textWatchMatches): "חלב" shouldn't match אמיצלי chocolate, "ביצים" not egg noodles. (review of 12)

28 [v3 S low] 'cheaper/dearer since you added it' (priceOn in history.dart) must not compare against days before dealSince for deal prices. (from 24)

## Moonshot
M1 "מתחיל מחר": pipeline keeps promos starting in the next 1-3 days under new top-level key `upcoming` (additive), app shows "goes on deal tomorrow" on list items + deals section. Own draft PR. (ideas#7)

## Report only (off-limits / needs Yonatan)
- Firestore rules when Firebase is set up (sec#1); FTPS cert not verified (sec#4, can't test portal from here); workflow actions pinned by tag in the signing job (sec#6); FINE→COARSE location.
