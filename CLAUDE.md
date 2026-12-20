# מבצעים רמי לוי

Android app (Flutter) that shows only the really good deals at Rami Levy, with a smart shopping list, for Yonatan and family. Details: `PROJECT.md` and `SPEC.md`. Decisions: `DECISIONS.md` (read before changing anything structural; add a line for every new decision). Operations: `OPERATIONS.md`. Night-shift settings and taste: `.night-shift/`.

## Working with Yonatan
- Replies in Hebrew, short and direct, step by step; often on the phone, so no walls of text and no steps that need the PC unless unavoidable (say so when they do).
- Not a full-time developer: explain a choice in one plain sentence.
- Free tools only; say the cost before anything paid.

## Commands
- App: `cd app && flutter test` · `flutter analyze` (no errors or warnings) · web build for screenshots. No local APK build: CI builds it.
- Pipeline: `python3 -m pytest -q pipeline/tests`.
- Release: push to main (`app/**`) → `.github/workflows/app.yml` builds, signs and publishes `v0.1.<run>`.

## How changes land
- Merge mode: `main` (each verified change goes straight to main and ships to the family's phones).
- Always ask first, in any mode: `.github/workflows/*`, signing, keystore, secrets, the app id (`com.bogoch.rami_sales`), stored-data formats/migrations, deleting user data, Firebase rules.
- The JSON contract read by yonatan-mcp: additive changes only (no renames/removals of files or catalog columns).
- `categories.json` changes need testing against the real catalog per category.
- Tests and analyze must pass. Never disable a test to get green.

## UI rules
- Hebrew, RTL, phone first (390px); directional widgets (start/end).
- Theme and motion tokens in `app/lib/ui.dart`; add a token rather than a raw value. Light and dark, high contrast, reduced motion.
- Touch targets at least 48px; every screen has empty, loading and error states. Version shown in settings.

## Project notes
- Android folders are generated in CI (`flutter create` + `app/tool/patch_android.py`): change the patch script, never commit `android/`.
- Stored values are read through `safe_load.dart` so corrupt data never blocks startup.
- Things only a real phone can check (widget, notifications, background, scanner, speech, install/update): `/device-test`.
