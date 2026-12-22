# Design lens (review only, web build of current main, 390px, fixed Hebrew fonts)
Shots folder D = /tmp/claude-0/-home-user/3a3cf84c-e732-5e3a-a54f-ec0a080c37ed/scratchpad/design/shots
Overall: calm and consistent, little to change visually. The weak spot is the new shared-list flow. 9 findings, by impact.
(A = app/lib/screens)

## 1. [Broken] Joining with no internet shows a raw English error with the server URL
- Shot: D/join-off.png. Code: A/list_screen.dart:1259-1261 (`_err = e.toString()`).
- For family: "ClientException: Failed to fetch, uri=https://firestore..." reads as a crashed app.
- Fix: `_err = e is String ? e : 'אין חיבור לאינטרנט. בדקו ונסו שוב';` (our own throws are Strings). Same path serves "צור רשימה". Also give _err `color: cs.error`.
- Effort S · Risk none.

## 2. [Broken] Changing your name while already sharing is silently lost
- Shot: D/name-typed.png (typed "סבתא" + Enter), D/name-reopen.png (back to "יונתן").
- Code: A/list_screen.dart:1276-1279; setMe runs only inside _run (create/join/leave, :1256).
- Fix: on the name TextField add `onChanged: (v) => sl.setMe(v)`. Items already added keep the old name.
- Effort S · Risk low (add a widget test).

## 3. [Fragile] "הפסק לשתף בטלפון הזה" disconnects on one tap, and the code disappears with it
- Shot: D/share-in.png then D/leave-after.png. Code: A/list_screen.dart:1300.
- For family: a stray tap stops syncing; rejoining needs a 12-char code they no longer see.
- Fix: AlertDialog first: title 'להפסיק לשתף?', text 'הרשימה תישאר בטלפון, אבל לא תתעדכן יותר. כדי לחזור צריך את הקוד $code', buttons 'ביטול' / 'הפסק לשתף'.
- Effort S · Risk none.

## 4. [Broken] Store mode never says it is offline
- Shot: D/storeoff-x.png (server unreachable for 8s, item ticked, no notice). The list screen does show a banner (D/err-offline.png).
- Code: A/store_mode_screen.dart:344 (body); banner exists only at A/list_screen.dart:527-533.
- For family: in the shop (weak signal) they think the person at home sees the ticks / additions.
- Fix: same secondaryContainer strip with `sl.syncError` at the top of the store-mode body when `sl.household != null` (the screen already listens to sl). Both the open list and the "הכל בעגלה" state.
- Effort S · Risk low.

## 5. [Ugly] The floating "סריקה" button covers the quantity of the row under it
- Shots: D/storew-top.png, D/storew-end.png (×2 / ×3 badge and name hidden), D/stored-top.png.
- Code: A/store_mode_screen.dart:301-311, :370.
- For family: ×3 hidden = buys one; a tap there opens the camera instead of ticking.
- Fix: move it to `bottomNavigationBar: SafeArea(child: Padding(16,8,16,8, FilledButton.icon(minimumSize: Size.fromHeight(56), inverseSurface colours)))`; list bottom padding 104 → 16. Snackbars then sit above it.
- Effort S · Risk low (a test may look for FloatingActionButton).

## 6. [Nice, high value] No way to send the household code from the sheet
- Shot: D/share-in.png. Code: A/list_screen.dart:1283-1299.
- For family: must copy, leave the app, find WhatsApp, paste; the copy icon shows nothing on screen.
- Fix: under the code, `FilledButton.tonalIcon(Icons.share_rounded, 'שליחה בוואטסאפ')` with launchUrl wa.me (as :343) and text 'הצטרפו לרשימת הקניות: באפליקציה, לשונית רשימה, כפתור השיתוף, והקלידו את הקוד $code'. Swap the copy icon to check_rounded for 2s after copy. Change 'שלח' to 'שלחו'.
- Effort S · Risk low (sends the code only where the user chooses).

## 7. [Ugly] "הוסיף/ה: אמא" is on every row, wraps, and turns brand red on deal rows
- Shots: D/err-offline.png, D/worst-listend.png (red two-line meta). Code: A/list_screen.dart:783-800.
- For family: red looks like a warning about the person; own items are labelled too.
- Fix: show only when `i.by != sl.me`; put it in its own TextSpan with `color: cs.onSurfaceVariant` so only price/offer stays red.
- Effort S · Risk none.

## 8. [Ugly] "עוד 5 ומקבלים 6 ב־₪20 · הוסף" leaves "הוסף" alone on line 2 and doesn't look tappable
- Shot: D/err-offline.png (במבה row), D/worst-list.png. Code: A/list_screen.dart:832-848.
- For family: unclear that tapping adds 5 units.
- Fix: action first: 'הוסיפו $need וקבלו ${offerText(d)} ‹' (same chevron as the "יש דומה זול" line).
- Effort S · Risk none (check tests matching the string).

## 9. [Ugly] Price rows say "לא ידוע" as if it were the brand
- Shot: D/prices-search.png ("לא ידוע · ₪66 לק״ג", 3 of 10 rows). Code: A/prices_screen.dart:320 and :562.
- Fix: treat `manuf == 'לא ידוע'` as empty in both places (display only, no data change).
- Effort S · Risk none.

## Checked, fine
Deals/prices/settings layout, empty and no-result states, dark store mode, 1280px list (scratchpad/shots/before/wide-list.png), 60 items with qty 99 and ₪5,944 total (no overflow). Cut-off product names ("…נייר אינ") come from the price files, not the layout.
