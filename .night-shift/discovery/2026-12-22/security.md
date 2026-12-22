# Security lens: rami-sales (read-only, 2026-12-21, main 508a107)

No critical or high findings. The most useful work is making the new shared list survive a bad document (1+2, one patch) and pipeline number checks (3).
"Reproduced" = run on a scratchpad copy with a mocked server or a fake portal file. Nothing was sent to a live service.

## Status of the 19.12 findings
| # | Then | Now |
|---|---|---|
| 1 | Firestore rules missing, code not validated | FIXED in the repo: firebase/firestore.rules (get/create/update by exact code, no list/delete, default deny, size cap); code regex before every URL (shopping.dart:92-105, 489). Whether the console has these exact rules was NOT checked |
| 2 | Backup carries household code | FIXED: backup.dart:18-22, ignored on import too |
| 3 | Bad backup bricks the app | FIXED: values validated in backup.dart, tolerant load in safe_load.dart |
| 4 | FTPS certificate not verified | OPEN: finding 4 |
| 5 | Unbounded decompression | MOSTLY FIXED: 512 MB cap on gzip/zip; raw download still uncapped: finding 5 |
| 6 | Unpinned action next to signing secrets | OPEN, off-limits: finding 6 |
| 7 | Updater URL/checksum | URL FIXED (updater.dart:36-50). SHA-256 parsed but deliberately not enforced (updater.dart:155-156, old-phone clash); Android's signature check still blocks a foreign update |
| 8 | carry_over file names | FIXED: digits only (build.py carry_over, live_stores) |

## Findings

### 1. One unreadable row stops shared-list sync for the whole family, shown as "no connection" (reproduced)
- Where: app/lib/shopping.dart:493-501 (`_fetch` parses all rows strictly), :575-576 (every error becomes "אין חיבור").
- Scenario: the document gets one bad row (`"name": 5`, a code holder writing by hand, or a future app version that changes a field type while other phones are old). `_fetch` throws before any write, so no phone can sync and none can repair it. Test: writes=0 and "אין חיבור — השינוי נשמר בטלפון" on every try. Local edits are kept.
- Severity: medium (no attacker needed in the version-skew case; needs the code otherwise).
- Fix: parse per row and skip broken ones, as `decodeListOr` does. If the whole `data` is not a JSON list, keep failing (never treat it as empty, that would wipe phones) but show a different message. Note: the next write drops the skipped rows from the server.
- Effort S · Risk low-medium (sync code; add tests to offline_sync_test.dart) · Off-limits: no

### 2. Out-of-range numbers from the shared document break saving and can break the list screen
- Where: app/lib/shopping.dart:59-70 (`ListItem.fromJson` accepts any number), :563-569, :576; app/lib/screens/list_screen.dart:142.
- Scenario (a, reproduced): `"kg": 1e999` is valid JSON and becomes Infinity. The row enters `items`, then every `jsonEncode` throws, including inside the `catch`. Until restart, a product added on that phone is not saved (storedHasNew=false).
- Scenario (b, partly reproduced): `"added": 9000000000000000000` syncs and is saved; `DateTime.fromMillisecondsSinceEpoch` throws RangeError on it (both run). From reading, `_sinceAdded` calls that during build for a catalog product once price history is loaded, so the list tab would fail to draw on every phone, also after restart. The screen itself was not rendered in a test.
- Also accepted: negative quantity (reproduced), names of any length up to the 200k document cap.
- Severity: low-medium (needs someone with the code, or a corrupt write; the effect is bad).
- Fix: sanitise in `fromJson`: qty 1..999, kg finite and >0 else null, ts/added within a sane date range else now, cap name/note/by length, strip bidi control characters. Same patch as 1.
- Effort S · Risk low (stored format unchanged) · Off-limits: no

### 3. One NaN/Infinity price makes a store's published files unreadable (reproduced)
- Where: pipeline/parse.py:22-26 (`_num` uses `float()`), :86 (`price <= 0` lets NaN through); pipeline/build.py:46-50 (`json.dumps` allows NaN).
- Scenario: one `<ItemPrice>NaN</ItemPrice>` (also `inf`, `1e999`) in store 023. The store counts as successful, so carry-over does not step in, and catalog/23.json holds bare `NaN`/`Infinity`. Dart's `jsonDecode` rejects both (run). Phones fall back to their cached copy; a new install has no prices. The value also enters the 30-day price history.
- Severity: low-medium (never seen in the data, but the portal has served hostile-looking files and is unauthenticated, see 4).
- Fix: in `_num` return the default when `not math.isfinite(v)`; add `allow_nan=False` in `dump`, so anything missed fails that store and carry-over keeps the last good files.
- Effort S · Risk low (JSON contract unchanged) · Off-limits: no

### 4. The pipeline does not verify the portal's TLS certificate (open since 19.12)
- Where: pipeline/portal.py:37 (`FTP_TLS(...)` without `context`; confirmed verify_mode=CERT_NONE, check_hostname=False).
- Scenario: someone on the network path between the GitHub runner and the portal serves invented price files; the family sees false deals and alerts.
- Severity: low-medium (integrity only; that position is hard to get).
- Fix: `context=ssl.create_default_context()`. First check that the portal's certificate validates; I did not connect to it. If it does not, log it and leave this open.
- Effort S · Risk medium (a broken portal certificate would stop all data updates) · Off-limits: no, but don't ship it unattended without that check

### 5. Raw portal downloads have no size cap
- Where: pipeline/portal.py:173 (`retrbinary(..., buf.write)`), and `decompress` returns non-gzip data without applying the limit.
- Scenario: a multi-GB plain file named like a PriceFull fills the runner's memory; the run dies before publishing, every 3 hours while that file is the latest.
- Severity: low (data goes stale, nothing leaks).
- Fix: a write callback that raises `TooLarge` past e.g. 100 MB, and drop the FTP connection afterwards (the `NotXML` branch does not call `_drop`, and an aborted transfer leaves it unusable).
- Effort S · Risk low · Off-limits: no

### 6. The signed APK is built from unpinned actions and unpinned packages
- Where: .github/workflows/app.yml `subosito/flutter-action@v2` (both jobs), `contents: write` for the whole workflow, signing secrets in the same job; .gitignore:9 ignores app/pubspec.lock, so CI resolves the newest matching package versions on every build.
- Scenario: a hijacked action tag or a malicious minor release of a pub package runs in the job or ships inside the family's signed app.
- Severity: low likelihood, high impact.
- Fix: workflow part (pin to commit SHAs, separate signing job, narrower permissions) is REPORT ONLY. Committing pubspec.lock is outside the workflow, but it was ignored on purpose on 20.12 and could clash with the moving `channel: stable`, so ask first.
- Correction to the 19.12 audit, which said there is no script injection: daily.yml's Build step expands `${{ steps.scope.outputs.args }}`, which contains `inputs.stores`, straight into the shell. Only people who can already dispatch workflows can use it, so low.
- Effort S-M · Risk low-medium · Off-limits: yes for workflows

### 7. No explained way to shut out someone who has the code (lost phone, old member)
- Where: app/lib/shopping.dart:643-652 (`leaveHousehold` is local only), app/lib/screens/list_screen.dart, share sheet (:1299-1300).
- Scenario: a phone is lost; whoever has the code can read, change or empty the list indefinitely. The old document (product names, notes, member names) stays, since the rules forbid delete. A document emptied to `[]` empties every phone that has no unsent changes (reproduced), with no undo.
- Severity: low.
- Fix: the mechanism exists: stop sharing, then create a new list, which copies the items under a new code. Add one line saying so in the sheet. Deleting the old document is done in the Firebase console.
- Effort S (text only) · Risk low · Off-limits: no (deletion or rule changes: yes)

### 8. Anyone can use up the free Firestore quota
- Where: firebase/firestore.rules (open get/create for any well-formed code); the project id is public (OPERATIONS.md:25, firebase/check_rules.py:13).
- Scenario: a script reads or creates random 12-character codes until the daily free quota runs out; sharing stops until the reset. No bill (Spark plan, no billing per OPERATIONS.md) and no family data exposed. Limits not looked up.
- Severity: low (needs someone to bother).
- Fix: none in the app; the list keeps working locally. App Check would be the real fix. REPORT ONLY.
- Effort M · Risk medium (could lock out sideloaded phones) · Off-limits: yes

## Checked, no finding
- Secrets: pattern scan of added text lines across all refs in git history (Google/GitHub/AWS/`sk-` keys, private-key headers) gave 0 hits; no keystore, .env or google-services file name in history. Pattern-based, so not proof.
- Code generator: `Random.secure`, 31^12, about 59 bits; not guessable online. "The code is the key" is a settled decision.
- Sent to Firestore: product names, barcodes, quantity/weight, notes, ticked state, member name, timestamps. Not sent by this code: club number, budget, location.
- Bidi characters in names: display confusion only; covered by the clean-up in 2.
- Deep links: none added by the patch script. ota_update provider and receiver are exported=false; the exported widget receiver only redraws stored text.
- Cleartext: no `usesCleartextTraffic` added; app URLs seen are https.
- XML bomb: expat 2.10.0 here rejected an entity-expansion test. The runner's version was not checked.
- Dependencies: `flutter pub outdated` shows cached_network_image 3→4, flutter_local_notifications 22→23, geolocator 13→14, flutter_lints 4→6 behind. No advisory database was consulted. The pipeline imports I read are stdlib; there is no requirements file.
- Minor, unchanged: `allowBackup` is not set, so Android cloud backup may include the household code; FINE location is requested where COARSE may do (patch_android.py:9-10).
