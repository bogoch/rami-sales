---
name: ideas
description: Brainstorm and audit the current project - new features, bugs and edge cases, creative "wow" ideas, UX improvements - ranked by value vs effort. Use when the user types /ideas, optionally with a focus (e.g. "/ideas signup screen", "/ideas bugs only").
---

# /ideas — make this project better

Focus from the user (may be empty): $ARGUMENTS

If a focus is given, keep every lens on that area or topic only. If it names a single lens ("bugs only", "רק באגים"), run only that lens.

## 1. Understand the project (do this yourself, quickly)

- Read README, CLAUDE.md, package.json / manifest, the main entry points and the folder layout.
- Work out: what it does, who uses it, on which device, what the core flow is, and what the stack is.
- Check git log for recent work and any TODO / FIXME notes.
- Write a 3–5 line summary of this. Every agent below gets it in its brief.

## 2. Look from four angles, in parallel

Start four subagents in one message (Explore or general-purpose). Give each the project summary, the paths to read, the focus, and ask for at most 8 concrete findings, each with: title, why it matters, file:line where relevant, effort (S/M/L).

1. **Bugs and edge cases** — read the actual code, don't guess. Empty or huge input, no network / slow network, double clicks and races, two users at once, dates, time zones and DST, Hebrew / RTL and mixed text, permissions and auth expiry, error paths that swallow errors, mobile vs desktop, first run with no data. Each finding needs a concrete scenario: "do X → Y happens instead of Z".
2. **New features** — what is missing for the real user? What do they still do by hand or outside the app? What would save them time every day? Think of similar products and what users expect from them.
3. **Wow ideas** — creative things nobody asked for that would delight: smart defaults, automation, small moments of joy, using data the app already has in a new way, integrations (calendar, WhatsApp, notifications), AI where it truly helps. Bold is fine; nonsense isn't.
4. **UX and polish** — where users get confused, slowed down or stuck: number of taps for the core flow, empty states, loading and error states, accessibility, RTL layout, mobile ergonomics, speed.

## 3. Filter and rank (yourself)

- Drop duplicates, vague items ("improve performance") and anything you could not tie to the code or the user.
- For each bug a lens reported, check the code yourself before keeping it. Mark it confirmed or suspected.
- Score each item: value (1–5) and effort (S/M/L). Sort by value/effort; quick wins first.

## 4. Report

Write in the user's language (Hebrew for this user, RTL-friendly: short lines, English terms in `code`).

- One line: what the project is, as you understood it.
- **Top 5 to do first** — the best value-for-effort items across all lenses.
- Then sections: 🐛 באגים ומקרי קצה · ✨ פיצ'רים · 🤯 רעיונות וואו · 🎨 חוויית משתמש. Each item: title, one-two sentences, file:line if relevant, value/effort.
- If there are more than ~15 items, also publish the full list as an artifact/doc and give the link.

End by asking which items to implement. Implement nothing until the user picks.

## When run unattended (scheduled)

Do steps 1–4, don't change any code, and don't repeat ideas from earlier runs: if `IDEAS.md` exists in the project root, read it first and skip what is already there, then append this run's results to it under a dated heading.
