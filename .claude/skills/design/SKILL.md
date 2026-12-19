---
name: design
description: Full design pass on a screen, page or whole app - visual craft, de-slop, Apple-style motion and feel, accessibility and UX rules, worst-case data, Hebrew RTL and phone+desktop. Combines apple-design, unslop, frontend-design, hebrew-rtl-mobile-ui, web-design-guidelines, break-ui and review-animations. Use when the user types /design, optionally with a target and a mode (e.g. "/design login screen", "/design fix", "/design new settings page").
---

# /design — make it look and feel designed

Request from the user (may be empty): $ARGUMENTS

## Modes

Read the request and pick one:

- **review** (default): audit and report. Change nothing.
- **fix** ("fix", "תקן", "polish", "שפר"): review, show the plan, then apply after the user agrees (or right away if they said "just do it" / "בלי לשאול").
- **new** ("new", "חדש", "build", "תבנה"): design and build a new screen or component.

Target: whatever the request names (a screen, route, component, file). If none, take the main user-facing screens of the current project (at most 5; say which).

## The lenses

| Lens | Skill | Where it lives |
|---|---|---|
| Direction and character | `frontend-design` | plugin skill |
| De-slop and craft | `unslop:unslop` | plugin skill |
| Feel and motion | `apple-design:apple-design` | plugin skill |
| Motion review | `review-animations` | `review-animations/` (SKILL.md + STANDARDS.md) |
| Accessibility and UX rules | `web-design-guidelines` | `web-design-guidelines/` (SKILL.md + references/command.md); left out of public repos |
| Worst-case data | `break-ui` | `break-ui/` (SKILL.md + CATALOG.md) |
| Hebrew RTL, phone + desktop | `hebrew-rtl-mobile-ui:hebrew-rtl-mobile-ui` | plugin skill |

Before starting, find each skill's SKILL.md path with Glob, in this order: the project's own `.claude/skills/<name>/` (this is where they are in cloud sessions), then `~/.claude/skills/<name>/`, then the desktop app's plugin cache (`**/Claude-Data/**/skills/<name>/SKILL.md` under the user's local app data). Subagents get these paths and read the files themselves. If one is missing, say so and continue without it.

Skip a lens that doesn't apply: no RTL lens for an English-only LTR product, no motion lenses if the target has no motion and the mode isn't new.

## 1. Understand (yourself)

- Read README / CLAUDE.md, the design tokens (CSS variables, Tailwind config, theme file) and the files that render the target.
- Write 3–5 lines: what the product is, who uses it, on which device, its current visual character, and the tokens in use.
- If the app can run, screenshot the target at **390px and 1280px** (built-in browser or Playwright). Judge what people see, not only the code. If it can't run, say the review is from code only.

## 2. Review in parallel (review and fix modes)

Start these subagents in one message. Each gets: the product summary, the target files, the screenshot paths if any, its skill paths (tell it to read those files fully first and follow their rules), and this output contract: at most 10 findings, each with severity (Broken / Ugly / Fragile / Nice), `file:line`, what's wrong, the exact fix (values, not adjectives). Read only; no edits.

1. **Craft and de-slop** — reads `frontend-design` + `unslop`. Runs unslop's audit and writes its five-line Direction (product, character, world, moments, signature). Judges hierarchy, spacing, type, color, copy.
2. **Feel and motion** — reads `apple-design` + `review-animations`. Response latency, press feedback, interruptibility, easing, durations, reduced motion; plus where a little motion would help.
3. **Rules and accessibility** — reads `web-design-guidelines` + `hebrew-rtl-mobile-ui`. Focus, labels, forms, contrast, touch targets, RTL logical properties, `<bdi>` for numbers/times, phone and desktop layout.
4. **Worst-case data** — reads `break-ui`. Maps every rendered value and tries plausible worst cases (long Hebrew names, mixed Hebrew/English, empty, one, huge lists, missing fields). Reports breaks only; no toggle unless the user asks.

## 3. Merge and decide (yourself)

- Remove duplicates and conflicts. When lenses disagree, the product's brief and existing brand win, then accessibility, then taste.
- Check every Broken finding in the code yourself before keeping it.
- Decide the scale like unslop does: heavy slop → full redesign direction; light → polish only what was found; already good → say so and suggest at most three refinements. Never change a good screen just to make it different.

## 4. Report

In the user's language (Hebrew for this user; short lines, terms in `code`):

- One line on what the screen is and its current state.
- The Direction (five lines), only if a redesign is proposed.
- **Top 5 fixes** by impact for effort.
- Then by lens: 🎨 עיצוב ומלאכה · ✋ תחושה ותנועה · ♿ נגישות ו־RTL · 💥 מקרי קצה. Each: severity, `file:line`, the fix.
- Screenshots used (paths).

Review mode: end by asking which to apply. Fix mode: ask for the go-ahead unless already given.

## 5. Apply (fix mode, after the go-ahead)

- Follow unslop's pass order: spacing → color → copy → type → layout → icons → components → visuals → motion. Finish a pass across the whole target before the next.
- Use existing tokens and classes; add a token rather than a raw value. Logical CSS properties only.
- Motion follows apple-design and review-animations: respond on press, `transform`/`opacity`, custom ease-out, under 300ms for UI, interruptible, reduced-motion variant.
- Keep features, content and order unless the user agreed to change them.

## New mode

1. Do step 1, then write a short plan as `frontend-design` describes: 4–6 named colors, typefaces and roles, layout with an ASCII wireframe, principles; plus unslop's five-line Direction. Check it against the AI-default list in frontend-design and revise anything generic.
2. Show the plan and wait for the user's OK (unless they said to just build).
3. Build it to the hebrew-rtl-mobile-ui and web-design-guidelines rules, with motion from apple-design.
4. Then run step 2 on what you built (lenses 2–4 at least), fix what they find, and continue to Verify.

## 6. Verify (fix and new modes)

- Screenshot at 390px and 1280px again (and in dark mode / with a long Hebrew name if relevant). Compare with the audit list; anything still on it gets fixed. At most three render rounds.
- Show before/after screenshots to the user.
- Report what changed per pass and anything left as a suggestion. Don't commit unless asked.
