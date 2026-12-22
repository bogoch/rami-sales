# Security / data-safety lens, round 2 (read-only, origin/main 9fca176)
Two findings, no critical. "Ran" = in a scratch worktree with fake files / mock preferences and a made-up code; nothing live was contacted.

## 1. A valid but empty (or nearly empty) portal file replaces the store's good data, and leaves lasting damage (build first)
- Why: all the family's prices and deals disappear at once, and two things don't come back when the next good file arrives.
- Where: pipeline/build.py `process_store`: only `promo_file is None` is refused ("would be published with zero deals and replace good data"); an empty file that parses passes. `hist["promos"] = {... if k in active}` then forgets every deal's first-seen date. App: settings.dart:174 `pruneHiddenDeals`, called at deals_screen.dart:235 for whoever follows one store.
- Scenario: the portal serves store 023 a well-formed PromoFull with no promotions (it already served .locked files on 19.12 and no Stores file on 20.12). The store counts as successful, so carry-over doesn't step in.
  - Deals tab is empty until the next good build. After it, every deal has firstSeen = that day, so all are marked new.
  - A phone that opened the app meanwhile has permanently forgotten all deals the user hid.
  - Same with PriceFull: 0 items gives an empty catalog; a file with 1 item gives a 1-product catalog.
- Confirmed: ran process_store with an empty promo file (0 deals published, saved first-seen dates {}; next good run: all 2026-10-20 instead of 2026-10-01), an empty price file (0 items, 0 deals) and a one-item price file (1 item). The app part is by reading.
- Not seen on the portal so far; an XML file cut in the middle should already fail in the parser (read, not run).
- Fix: before touching history, raise if items or promos are empty, or far below what this store's history holds (e.g. under 20% of the last day's products / known promos). The existing retry and carry-over then keep the last good files. In the app, skip pruneHiddenDeals when the file has no deals.
- Needs a test that a new store without history still builds, and a replay on real files to choose the threshold.
- Effort S. Risk low-med: too high a threshold would freeze a store on old data, so keep it low. JSON contract and stored formats unchanged.

## 2. The WhatsApp invite pasted in the list's own "הדבקה מוואטסאפ" puts the household code on the list, and from there into shared texts and the backup
- Why: the code is the only key to the family's list, and the backup removes it on purpose (backup.dart `_skipKeys`). It's also the likely mistake of someone joining: on an empty list the visible button says "הדבקה מוואטסאפ", and the join box is behind the people icon.
- Where: list_screen.dart:1017 `_pasteList` / `_addFromText` (guards only against a pasted backup); list_paste.dart has no notion of an invite or a code.
- Scenario: Mom copies the invite, opens the empty list, taps "הדבקה מוואטסאפ" and confirms. She gets 8 rows ("לוחצים על הקישור", ..., and the code itself), all ticked by default, and hasn't joined.
  - Later she joins and chooses "להוסיף": the 8 rows go to everyone.
  - Anyone who then sends "אני בדרך לסופר", the list on WhatsApp or the Claude request to someone outside the family sends the code too. That gives lasting read/write access to the list.
  - Same after "העתקה" of the code followed by a paste into the list: one row, the code.
- Confirmed: ran the parser on the real invite text, then addLines, onTheWayText and exportBackup: 8 rows, code present in both outputs. Ticked-by-default, the list's WhatsApp text and the Claude request are by reading. The preview sheet does give a chance to notice.
- Fix: in `_addFromText`, when the text holds the invite's "קוד הבית" line with a code (`householdCodeIn`), or is nothing but a code with letters and digits, open the household sheet with the code filled in. If already in a household, say so and add nothing. M1 (share to list, PR #51) uses the same function, so it's covered too.
- Effort S. Risk low: an ordinary list with a stray 12-character token must still paste normally; add that test.

## Checked, no finding
- Hostile paste: 20 worst-case patterns at 10,000 characters: at most 0.46 s in the list parser, 0.03 s in the code finder (desktop VM; a phone is slower). The list parser is capped at 10,000 characters and 100 lines; the code finder has no cap. Product matching not timed.
- Code leakage elsewhere: householdError and syncError show only the app's Hebrew text; no log line prints the code or URL. The invite necessarily carries the code through wa.me.
- Unknown fields / unreadable rows: merging only unites keys, so nothing grows by itself. Someone holding the code can fill the 200,000-character document with rows no phone shows or can delete, after which every write is refused; local lists stay. Needs an insider and clears by creating a new list, so not worth code now.
- Merge rules: found no new path where one phone's corrupt, missing or partly read storage deletes the family's rows. A document emptied to [] still empties the phones (first round, 7).
- Backup restore inside a household: the family's list wins (backup.dart resets listBase).
- Note mark: the text is bounded to 300 characters and the pattern is simple; no abuse found.
- Links: fixed hosts, user text is URL-encoded; product image codes only change the path on Rami Levy's image host.
- Pipeline download cap drops the cut connection; history is saved after the store's files, so a failed store leaves none of its values behind.
