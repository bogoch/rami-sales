# תפעול

For future-you, `/portfolio` and night-shift. Never write a secret's value here, only where it lives.

## איך מריצים
- App: `cd app && flutter pub get && flutter test && flutter analyze`. The Android build runs only in CI (Gradle can't reach Google Maven from some sandboxes). Web build for screenshots: `flutter create --platforms=web . && flutter build web`.
- Pipeline: `python3 -m pytest -q pipeline/tests`; a full run is `pipeline/build.py` (downloads from the portal).

## איך משחררים
- App: push to `main` touching `app/**` or `.github/workflows/app.yml` → `app.yml` tests, builds, signs and publishes release `v0.1.<run>` with `rami-sales.apk`. The app's updater offers it to the family. Rollback: delete the bad release so the previous one is latest again, or revert and push.
- Data: `daily.yml` runs nightly (01:23 UTC) and every 3 hours (04:23-22:23 UTC), publishes JSON to GitHub Pages; history kept on the `history` branch.
- Tidy names for new products: the build writes `tidy-requests.json`; the Cloudflare Worker `rami-tidy` (code `pipeline/ai/tidy_worker.js`, uploaded by hand, cron 05:40 UTC, D1 `rami-tidy`) sends them through `claude-gateway`, names daily and groups on Sundays, at most $3 in 30 days, and the next build takes the answers from its `/answers`. If the Worker is down the build keeps the last published names. To stop paying: remove its cron; the names already made stay. To redo an answer: delete its row in the D1 table `answers`.
- CI logs on failure: `ci-logs` branch. Screenshots: `screenshots` branch.

## תקלות שתוקנו
- 2026-12-21, `daily-build` red since 2026-12-20: the Cerberus portal had no `Stores…` file in its listing (and on some runs DNS errors, timeouts or 0 files), so `build.py` crashed on `max()` of an empty list. Fix: with no Stores file the store list comes from the live `stores.json` (`live_stores`), the log line `listed N files {kinds}` shows what the portal had, and the test `test_main_without_stores_file_uses_live_list` covers it. Timeouts / 0 files are the portal itself; those runs still fail and the site keeps the last good data. Don't redo this.
- 2026-12-19, `app-build` android job: Maven Central answered 429 (rate limit) while Gradle downloaded Kotlin. Already fixed on 2026-12-20 by retrying the APK build 3 times (`c78b013`); green since.

## שירותים וחשבונות
| שירות | למה | חשבון / פרויקט | עלות חודשית | הערות |
|---|---|---|---|---|
| GitHub Actions | CI, APK build, data pipeline | bogoch/rami-sales (public) | 0 | |
| GitHub Pages | JSON data | https://bogoch.github.io/rami-sales/ | 0 | read by the app and yonatan-mcp |
| GitHub Releases | APK distribution + in-app updates | bogoch/rami-sales | 0 | must stay public |
| Cerberus portal | source data | url.retail.publishedprices.co.il, user `RamiLevi` (public, no password) | 0 | FTPS |
| Firebase | shared household list | project `rami-sales` in Yonatan's Google account, `vars.FIREBASE_PROJECT` | 0 | Spark plan (no billing), Firestore `(default)` in me-west1. Rules: `firebase/firestore.rules`, published by hand in the console after Yonatan approves; check with `firebase/check_rules.py` |
| Cloudflare Worker + D1 `rami-tidy` | tidy names and groups for new products | Yonatan's Cloudflare account, through his `claude-gateway` (holds the API key) | about $1.5 of API credit, capped at $3 | app `rami-sales` in the gateway's usage page |
| yonatan-mcp | `rami_*` chat tools | bogoch/yonatan-mcp | 0 | additive JSON changes only |

## סודות
| שם | איפה שמור | משמש ל | תוקף / סיבוב |
|---|---|---|---|
| KEYSTORE_B64 | GitHub secrets | APK signing (alias `ramisales`) | never expires; **backup outside the repo is required** (`signing-PRIVATE/`, git-ignored, on the PC; confirm a second copy) |
| KEYSTORE_PASSWORD | GitHub secrets | APK signing | same |

## כתובות
- Releases: https://github.com/bogoch/rami-sales/releases/latest
- Data: https://bogoch.github.io/rami-sales/

## כיבוי (אם מקפיאים)
1. Disable `daily.yml` (Actions → disable workflow) so the data stops updating.
2. Leave the latest release in place (installed apps keep working on old data).
3. Archive the repo. Remove the `rami_*` tools from yonatan-mcp or mark them stale.
