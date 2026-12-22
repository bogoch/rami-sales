# החלטות

שורה לכל החלטה, החדשה למעלה. כל סשן, thread ו־night-shift קוראים את זה לפני שמשנים משהו, ולא מבטלים החלטה בלי לשאול.

| תאריך | החלטה | למה | חלופות שנפסלו |
|---|---|---|---|
| 2026-12-21 | Shared list: no sign-in, the random 12-character household code is the key; Firestore rules allow get/create/update by exact code only, never list or delete | nobody outside the family can find a list, and friends' families can use the same project with their own code | anonymous auth (adds nothing while the code is the key), open rules |
| 2026-12-21 | No Stores file on the portal → take the store list from the published `stores.json` (`build.live_stores`) instead of failing | from 2026-12-20 the portal listed ~2,900 Price/Promo files but no Stores file, and `daily-build` crashed every run | failing the run until the portal fixes it |
| 2026-12-20 | Retry the APK build 3 times in CI | Gradle downloads fail intermittently on runners (failed build 2026-12-19) | manual re-runs |
| 2026-12-19 | Night-shift merges straight to main (`merge_mode: main`) | family app, every verified change should reach the phones fast | nightly branch, PR per task |
| 2026-12-19 | Night-shift feedback by taps on the report page, not md checkboxes | checkboxes are unusable on phone and Windows | editing a file |
| 2026 (spec) | One category per product, decided by the first keyword in its name | predictable categories, words after "עם/בטעם" don't count | multiple categories per product |
| 2026 (spec) | JSON contract read by yonatan-mcp: additive changes only | yonatan-mcp `rami_*` tools read the same files | versioned API |
| 2026-10 (spec) | Data from the price-transparency files (Cerberus portal, FTPS) | Rami Levy must publish them by law; free and allowed | scraping the website |
| 2026-10 (spec) | Pipeline in GitHub Actions → static JSON on GitHub Pages | free, no server to run | Render / own backend |
| 2026-10 (spec) | Flutter, Android; data local on the phone, no user accounts | family uses Android; widget, scanner, notifications | PWA (no widget/background) |
| 2026-10 (spec) | Firebase (Firestore + anonymous auth) only for the shared household list, joined by a code | real-time sharing without sign-up | own sync server |
| 2026-10 (spec) | Public repo; Android folders generated in CI + `tool/patch_android.py`, not committed | public releases for the in-app updater; no generated files in git | committing `android/` |
| 2026-12-20 | Cheaper alternative must share a "type" word with the product (or both have none); type words are learned from the catalog per kind (after the kind in ≥2 makers, or 2nd word in ≥2 products; brand words excluded) | instant coffee was offered black/Turkish coffee | hand-kept type lists per category |
| 2026-12-20 | Store mode orders rows by each product's learned place on the route (tick order over the last 8 trips), falling back to where that department's products were, then the department order; a setting switches to department-only | store departments aren't always laid out sensibly; per product fixes that and needs no setup | department order only |
| 2026-12-21 | Shared list: keep the last synced copy on the phone (`listBase`) and merge what differs from it into the remote list, field by field. Same product added by two people at once = one row with the larger quantity | changes made without reception were lost when the app was closed, and an unclear network failure could apply a change twice | storing a queue of operations (every new operation needs its own format, and replaying one twice doubles quantities) |
| 2026-12-22 | Search ranks by how the words sit in the name, then the category most of the best matches share, then bought before / on promotion / shorter name | promotion first gave egg noodles for "ביצים" and chocolate for "חלב" | a hand-kept product list per word |
| 2026-12-22 | Shared list: a row this version can't read is hidden but written back as it came, fields it doesn't know are kept on the row, and odd values are brought into range on reading. A document that isn't a list is an error, never an empty list | one bad row stopped the sync for everyone, and an older phone erased what a newer version adds | dropping unreadable rows (loses a newer version's data) |
| 2026-12-22 | What the partner changed is worked out inside the sync (list before and after the household's rows are put in place) and kept in memory only; the "no reception" strip shows after 2 failed polls in a row | this phone's own changes can never be announced as someone else's; one dropped poll in a shop is normal | comparing lists on screen, storing who ticked, a strip on every failure |
