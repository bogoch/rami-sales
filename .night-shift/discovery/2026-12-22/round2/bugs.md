# BUGS lens, round 2 (origin/main 9fca176)
Probe: disc2/bugs_probe_test.dart (ran on a throwaway worktree, both reproduced).

## 1. A tick made while the sync write is on its way is lost, when the row is joined with the partner's
- Why: you tick milk in the shop, the reception is weak, and a moment later milk is open again. Nothing says it was unticked.
- Where: app/lib/shopping.dart, the post-write `take(mergeLists(sent, items, merged, onTop: true))` in `_syncLoop`. The row is not in `merged` (folded into the partner's row), so it counts as "removed there", and `_stillNeeded` returns null for a done row.
- Scenario (ran): I add "חלב" without reception, partner already added "חלב". Reception returns, the PATCH is slow (up to 15 s), I tick my row. After the answer there is one row, open, on this phone and remote.
- Limits: needs both adding the same product before seeing each other's row, plus a tick inside the write window. Commit d5bb8b1 covers only the 450/1100 ms hold before the tick (`_current`), not a tick already made.
- Fix: after a successful write, for each row in `sent` that `merged` folded away but is done in `items`, mark the row it was folded into as done (same key and open). Add the probe as a test. Note/remove made in the same window are dropped too (note worth keeping via joinNotes).
- Effort S-M, risk med (merge core). No format change.

## 2. Coming back to the app doesn't refresh deals if it was opened without reception
- Why: opened in a dead spot (or the first load failed), the app stays on the saved (days old) or error screen after reception returns, for as long as Android keeps it alive. Old prices also feed the list totals and widget.
- Where: app/lib/screens/deals_screen.dart `didChangeAppLifecycleState`: `if (!_loading && at != null && …1h) _load()`. `_loadedAt` is set only on a non-cache load, so after a cache-only or failed start it is null and never reloads.
- Scenario (ran): cold start with a cached file, go to background, reception back, resume: 1 load before, 1 after. A banner with "נסה שוב" shows (read), so there is a manual way out.
- Fix: reload when `_fromCache || at == null || older than 1h`.
- Effort S, risk low.

Build first: 2 (tiny, every family phone can hit it), then 1.
Read and found nothing worth a change: backup/restore (incl. in a household), updater, budget/trips/undo, background reminders, watch matching, widget data, scanner, paste-sheet add/undo, not-on-shelf notes.
