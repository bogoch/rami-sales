# Security lens — rami-sales (read-only audit, 2026-12-19)

**Secrets:** none found. I grepped the current tree and all 51 commits of `git log --all -p` for keys, tokens, passwords, keystores, `AIza…`, `ghp_…` and private-key headers, and checked the names of every file ever committed (no .jks/.p12/.env/google-services.json). Workflows read `secrets.KEYSTORE_*` and `github.token` only through `${{ }}`. `signing-PRIVATE/` is in .gitignore. The sign step logs only the password *length* (it goes to the public `ci-logs` branch on failure). That's acceptable, but the length line could go.
**Python deps:** stdlib only, no requirements file, nothing to check. **Dart deps:** `flutter pub outdated` shows only major-version lag (cached_network_image 3→4, flutter_local_notifications 22→23, geolocator 13→14, flutter_lints 4→6). I know of no advisories against the versions in use.
**Checked and clean (no finding):** WhatsApp share links use `Uri.encodeComponent`. Untrusted strings only reach Flutter `Text` (no HTML or WebView). The pipeline's `index.html` holds only a timestamp and counts. Output file names come from `\d+` regex groups turned into int. stdlib ElementTree/expat 2.9 does not resolve external entities and limits entity amplification, so XXE and billion-laughs don't apply. No `print`/log of personal data in app/lib. Quick-action types are a fixed switch. No deep-link intent filters. The ota_update provider and receiver are `exported=false`. Workflow `inputs.*` reach the shell through env vars, so there is no script injection.

---

## 1. Firestore household sync: the code is the only credential, and the rules aren't in the repo (Firebase isn't set up yet, so fix this before enabling it)
- **Where:** app/lib/shopping.dart:286-316 (unauthenticated REST GET/PATCH on `households/{code}`), :391 (`_rid(12)`), :402 (join).
- **Facts:** The code is 12 characters from a 31-character alphabet (`Random.secure`), about 59 bits, so it can't be guessed online. But the requests carry no auth, so the Firestore rules must allow anonymous `get`/`create`/`update` on `households/*`. The usual quick rule (`allow read, write: if true` or `match /{document=**}`) also allows **`list`** and **`delete`**, and puts no limit on document size or fields.
- **Exploit:** Someone pulls the project id out of the public APK (`--dart-define=FIREBASE_PROJECT` is baked in and the release is public on GitHub). They run `GET …/documents/households` (list) and get every family's list: product names, notes, and the member names in `by`. Or they write 1 MB documents and other collections into the project at the owner's cost, or delete or blank any household. Anyone who ever saw a code (see #2) gets permanent, silent read/write/wipe of that list, and there's no history or undo.
- **Fix:** Off-limits for me (Firebase rules), so the owner does it when setting up Firebase. Rules: `match /households/{code} { allow get: if code.matches('^[a-z2-9]{12}$'); allow create, update: if code.matches(...) && request.resource.data.keys().hasOnly(['data','v']) && request.resource.data.data is string && request.resource.data.data.size() < 200000; allow list, delete: if false; }` plus default deny everywhere else. Better still: Firebase Anonymous Auth + App Check. In-app (allowed): validate `code` against `^[a-z2-9]{12}$` in `joinHousehold` before building the URL. Today a pasted `x/../../other/doc` is placed into the path as-is, and `Uri.parse` resolves the `..` segments.
- **Effort:** S (rules text plus a regex) · **Risk:** low

## 2. Backup export/import carries the household code and can redirect the list
- **Where:** app/lib/backup.dart:13-21 (`household` is not in `_skipKeys`), :116-129; app/lib/screens/settings_screen.dart:188-196.
- **Exploit:** (a) The backup is made to be "pasted anywhere" (WhatsApp, notes). Whoever sees it gets the household code, a bearer credential with full read/write (#1). (b) A crafted "backup" sent to a family member and restored sets `household` to an attacker's document. From then on everything the victim adds syncs to the attacker, and `pull()` replaces their local list with the attacker's content.
- **Fix:** Add `household` (and maybe `memberName`) to `_skipKeys`, and have the user re-join with the code after a reinstall. Or keep it but show "this backup will connect you to shared list XXXX" in the restore dialog and make it an opt-in checkbox.
- **Effort:** S · **Risk:** low (the only behaviour change is that a re-join is needed after reinstall)

## 3. A malformed backup bricks the app until the user clears its data
- **Where:** app/lib/backup.dart:66-74 checks only the top-level type of each value. app/lib/main.dart:18-22 calls `settings/Watchlist/ShoppingList/Budget/Recipes.load()` with no try/catch. Those do `jsonDecode(raw) as List` / `ListItem.fromJson` with hard casts (shopping.dart:114-131, `j['id'] as String`).
- **Exploit:** Someone restores an edited or cut backup, or a crafted one, where `shoppingList` (or `watchlist`, `staples`, `boughtCounts`, …) is a valid string but bad JSON or has wrong field types. Restore writes keys one at a time, then `load()` throws. Every later cold start throws in `main()` before `runApp`, so the app shows a white screen forever and only "clear storage" fixes it, which loses everything. A truncated WhatsApp paste is enough to trigger it, no attacker needed.
- **Fix:** In `decodeBackup`, check each known JSON-valued key by running it through the real parsers (`ListItem.fromJson` etc.) and reject the whole backup if any fails. Also wrap each `load()` in main.dart in try/catch so it falls back to empty state, keeping the bad raw value under a `corrupt_<key>` key.
- **Effort:** S-M · **Risk:** low

## 4. Pipeline FTPS doesn't verify the portal's TLS certificate
- **Where:** pipeline/portal.py:36-40. `FTP_TLS(HOST, USER, "")` with no `context=` falls back to `ssl._create_stdlib_context` = `_create_unverified_context` (checked on the local Python: `True`).
- **Exploit:** Anyone in the network path of the GitHub runner (DNS spoofing, a hostile upstream) can pose as `url.retail.publishedprices.co.il` and send made-up PriceFull/PromoFull files. The pipeline publishes fake prices and deals to GitHub Pages, and they flow into the app, alerts and yonatan-mcp. The data is public, so confidentiality isn't the issue; integrity of what the family acts on is.
- **Fix:** `ctx = ssl.create_default_context(); FTP_TLS(HOST, USER, "", context=ctx, timeout=…)`. Check first that the portal's certificate chain validates. If it doesn't (some Israeli transparency portals have broken chains), pin its SHA-256 fingerprint instead.
- **Effort:** S · **Risk:** med (if the portal's certificate is broken, the whole pipeline stops; test it in CI with a fallback flag)

## 5. Unbounded decompression of portal files (gzip/zip bomb), and the portal shows signs of compromise
- **Where:** pipeline/portal.py:101-107 (`gzip.decompress(data)`, `z.read(z.namelist()[0])` with no size limit) and :150-156 (whole file read into memory). Context: portal.py:20-21 records that on 2026-12-19 the portal served `*.gz.locked` files starting `RNSMWARE`, so the upstream server looks hit by ransomware and its content should be treated as hostile.
- **Exploit:** A ~10 MB gzip that expands to tens of GB runs the runner out of memory. The process is killed before `carry_over` and before `dump(stores.json)`, so the run publishes nothing and the site goes stale. It repeats every 3 hours for as long as the file stays the "latest". (There's no code execution: ElementTree is safe, see the header.)
- **Fix:** Decompress in streaming chunks with a hard cap, e.g. `gzip.GzipFile(fileobj=…)` read in 1 MB chunks, abort above 300 MB (real PriceFull files are a few tens of MB). For zip, check `ZipInfo.file_size` before reading and read through `z.open()` with the same cap. Also cap the raw FTP download (stop after N MB in the `retrbinary` callback). Raise `NotXML`/a size error so the existing per-store failure and carry-over path handles it.
- **Effort:** S · **Risk:** low

## 6. The release build runs an unpinned third-party action while holding signing secrets and `contents: write`
- **Where:** .github/workflows/app.yml:7-8 (`permissions: contents: write`), :23 and :103 (`subosito/flutter-action@v2`, a moving tag). The same job decodes `KEYSTORE_B64` at :59. Also `actions/*@v5`/`v6` are tag-pinned.
- **Exploit:** If the maintainer account or tag of `subosito/flutter-action` is compromised (as happened with tj-actions/changed-files in 2025), the next push to main runs attacker code in the job. It can read the `KEYSTORE_B64`/`KEYSTORE_PASSWORD` env of later steps from the runner, or swap the APK before signing. A stolen signing key lets the attacker ship an APK that the in-app updater (#7) and Android will accept as a genuine update.
- **Fix:** Off-limits for me (workflows), report only. Pin every `uses:` to a full commit SHA (with a `# v2.x` comment) and let Dependabot bump them. Move signing into a separate job that has only `actions/checkout` + apksigner and receives the unsigned APK as an artifact. Use `permissions: contents: read` at the top level and `contents: write` only on the release job.
- **Effort:** S-M · **Risk:** low

## 7. The in-app updater doesn't check the APK URL host or a checksum
- **Where:** app/lib/updater.dart:58-65 (takes `browser_download_url` of the first `*.apk` asset as-is), :109 (`OtaUpdate().execute(url)`), :172 (browser fallback).
- **Exploit:** Limited today. The API is HTTPS to api.github.com, and Android refuses an *update* signed with a different key, so this mostly adds defense in depth. Real cases: an asset uploaded to the release by a compromised token or workflow (#6), or a future change of `_latestApi`, gets downloaded and handed to the installer with the app's "update now" trust. If the package name differs, it installs as a new app.
- **Fix:** Accept only `https://github.com/bogoch/rami-sales/releases/download/…` URLs (after redirect, `objects.githubusercontent.com` is fine). Pass `sha256checksum:` to `OtaUpdate().execute` from the asset's `digest` field (`"sha256:…"`, which the GitHub releases API returns for assets), and skip the update if it's missing.
- **Effort:** S · **Risk:** low

## 8. `carry_over` writes files named by ids taken from the live site's JSON
- **Where:** pipeline/build.py:143 and :156 (`out / kind / f"{sid}.json"`, where `sid = r["id"]` comes from the fetched `stores.json`).
- **Exploit:** Low likelihood. It needs a tampered `bogoch.github.io/rami-sales/stores.json`, or a restore_run artifact, with `"id": "../../.github/workflows/x"`. The runner would then write fetched content outside `site/`. That only matters if a later step in the same job reads it. Defense in depth only.
- **Fix:** `if not str(sid).isdigit(): skip` in the `rows` comprehension.
- **Effort:** S · **Risk:** low

---
Not reported as findings (checked, low value): `allowBackup` left at the default lets Android auto-backup include the household code (related to #1/#2, and fine for a family app). FINE location permission is declared though the code asks only for `LocationAccuracy.low` (patch_android.py:9-10); COARSE would be enough, a small privacy win. Remote household data with bad types is caught in `pull()`, so it doesn't brick the app (unlike #3).
