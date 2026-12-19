## עכשיו (00:55)
הלילה הסתיים לבקשתך. הדוח: .night-shift/reports/2026-12-19.md
נכנסו: 24 · נכשלו: 0 · מחכים לך: 1 (PR 48)
בריאות: טסטים pass (188 app, 17 pipeline) · analyze 0 errors

## Log
- 22:53 setup. Defaults used while setup cards are open.
- 23:10 04 gift promos + decompress cap + carry_over ids → main 76c920e (review: FIX once, then SHIP)
- 23:15 01 one true price → main c5d4203 (review: FIX once, then SHIP)
- 23:18 02 backup safety + household code validation → main (review SHIP)
- 23:20 05 expired deals never set prices → main (review SHIP). Follow-up idea: 'promo only' filter uses stale promoId
- 23:24 10 updater URL check → main e507001 (review SHIP; I removed passing sha256 to ota_update: possible commons-codec clash on Android 7-9 can't be verified here)
- 23:26 06 watch whole words → main 6220088 (review FIX once: תה/תות, מים/מי פה)
- 23:27 08 notification taps open right tab + promo filter uses live deals → main 844e90c (review SHIP)
- 23:29 07 bought count once per trip (12h entries, never lowers a real count) → main c377437 (review FIX once, SHIP; I added _ended.clear() on pull)
- 23:31 15 wide screens centered column + share icon + 48px targets → main (review SHIP)
- 23:33 12 list honest total + less red rows → main (review FIX once: dropped overstated 'עד X%' pill)
- 23:34 14 deals hero calm dark card + tighter header + one snackbar at a time → main 25abbd6 (review FIX once: refresh offset). Taste call: show Yonatan.
- 23:45 CI: app-build for 25abbd6 passed (tests, analyze, signed APK) → release v0.1.70
- 23:47 21 "תמיד במבצע" badge + new-member coupons hidden by default → main (review SHIP)
- 23:47 27 free-text list items match deals by whole word, product first (+cuts: כנפיים עוף) → main (review FIX once)
- 23:55 MOONSHOT 'מתחיל מחר' → draft PR #48 (review SHIP + caps + conditional-tag fix; not in main: pipeline change can't be tested against the real portal)
- 23:46 20 finish trip asks 'כמה שילמתם בקופה?' (optional), budget uses paid, past trips editable → main (review FIX once: comma decimal, undo by timestamp)
- 23:50 22 store mode scan-to-tick (add+tick if not on list) → main (review SHIP + 3 follow-ups). Camera flow not run on a device.
- 23:55 24+28 chart honest while deal history fills (note, 'הכי זול מאז 19.12', no wait verdict; no false 'cheaper since added') → main (review FIX once: off-by-one)
- 00:06 23 "כמו בפעם הקודמת": trip lines back on the list, cart rows count as present, undo, lines kept on newest 30 trips → main 5ca2444 (review FIX once)
- 00:09 19 prices idle state (our products chips, count), list empty buttons equal; stepper kept, padded 48 targets → main 029f1c1 (review FIX: StepperRow reverted)
- 00:12 26 club number in store mode (big digits + Code128-B, set in Settings) → main 20abb6a (review FIX: quiet zone 32px; decoded by zxing). Till scan not tested.
- 00:14 round 2 discovery (design+bugs on tonight's changes): 8 design, 3 bugs
- 00:16 29 design polish round 2 (list rows fit, club dialog, dark tags, budget plural copy) → main 32f7255 (review SHIP)
- 00:21 30 dismissing the "כמה שילמתם" dialog (back/notification) no longer finishes the trip; restore of an older backup re-applies one-time hidden defaults → main fbffa51 (reviewed by orchestrator: 3-line diff + tests)
- 00:24 31 product on two deals: list/cart/trip pick deals over the whole basket, never above the old total (fuzz 3000 baskets in tests) → main dab2ccc (review FIX once: switch judged on basket total)
- 00:31 Yonatan: finish current work and stop. 33 ("לא היה על המדף") not started.
- 00:44 32 learned aisle order from store mode (visits <3h merge, undo removes, reset+undo in Settings) → main 8ca0616 (review FIX once: dispose notify, undo, split trips, heading layout)
- 00:53 34 best price we have seen (local memory, honest claims only) → main 8e88496 (review FIX once: flat price, reload, hidden deals)
- 00:55 night stopped; morning report written
