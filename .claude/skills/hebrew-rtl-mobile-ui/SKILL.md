---
name: "hebrew-rtl-mobile-ui"
description: "Use when building or reviewing UI for a Hebrew (RTL), phone-first web app or PWA: layout, CSS, forms, admin screens, colors, screenshots."
---

# Hebrew RTL, phone-first UI

Rules learned building SGshifts (shift scheduling for guard teams). Apply them to any similar Hebrew app.

## Before you change UI
1. Read the project's CLAUDE.md and its design tokens file (e.g. `global.css` `:root`). Use existing tokens and classes; add a token rather than a raw color.
2. Find the project's reference screen (in SGshifts: the week screen). New screens should match its spacing, card style, type sizes and tone.

## RTL
- `<html lang="he" dir="rtl">`. Never set `left`/`right`, `margin-left`, `padding-right`, `text-align: left`. Use logical properties: `margin-inline-start`, `padding-inline-end`, `inset-inline-start`, `text-align: start`.
- Icons with direction (arrows, chevrons, back) flip in RTL. Numbers, phone numbers, times and Latin text inside Hebrew: wrap in `<bdi>` or `dir="ltr"` so they don't jumble.
- Dates: Hebrew day names, DD/MM, 24h times. Show Hebrew-calendar holidays where scheduling cares (e.g. @hebcal/core).
- All user-facing copy in plain, short Hebrew. Errors say what to do next, never raw codes.

## Phone first
- Design for 390px wide first, but desktop is NOT optional: admins use computers too, and a screen that is fine on phone but stretched, cramped or empty on desktop counts as broken.
- One breakpoint (e.g. 760px); side-by-side layouts only from ~1100px.
- Touch targets at least 44px. One primary action per card. No hover-only affordances. No horizontal scroll except deliberate grids.
- Forms: full-width fields on phone, correct `inputmode` (`tel`, `numeric`), labels above fields, sticky bottom action for long forms.
- Lists of records become stacked cards on phone, not tables.
- Bottom sheets for pickers and secondary actions; modals only for confirmations.

## Admin screens on phone (pattern that fixed "amateurish" screens)
- `.card-head`: title + at most one action (a tinted pill on phone).
- `.action-row` for button rows, wrapping to full-width buttons on phone.
- `.form-row` / `.form-inline` go full width; `.inset-form` for a form opened inside a card.
- `.table-stack` + a per-table class for phone list rows.
- Scope phone-only CSS to the admin container and `max-width: 759px` so the user-facing portal and desktop stay untouched.

## Desktop (equal priority to phone)
- Every screen gets a desktop pass at 1280px and 1440px, not only screens with a dedicated desktop layout.
- Cap content width (about 1100-1200px) and center it; no full-width forms or single narrow column floating in empty space.
- Use the width: cards in a 2-3 column grid, tables instead of stacked cards, settings label beside field.
- Checkboxes and toggles sit next to their text, not stretched across the row; buttons keep natural width.
- Watch for leftovers of phone CSS on desktop and vice versa.

## Color and meaning
- Status colors must be distinguishable and consistent across every screen that shows the same thing (e.g. preference levels in the guard's buttons and the coordinator's grid use the same tokens).
- A "neutral" answer needs a real color (slate), not white, or it reads as "not answered". Avoid yellow next to orange.
- Check contrast: text on colored chips at least 4.5:1.

## Verify
- Screenshot every changed screen with Playwright at 390px AND 1280px (always both), log in as each role that sees it, and look at the images before saying it's done. If the desktop one looks stretched, sparse or misaligned, fix it before reporting.
- Show before/after screenshots to the user for visual changes.