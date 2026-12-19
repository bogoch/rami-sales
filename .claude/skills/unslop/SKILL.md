---
name: "unslop"
description: "Turns vibecoded, AI-looking UI into a designed interface with its own character. Use when asked to unslop, polish or redesign a screen so it stops looking AI-generated (gradients, glows, emoji labels, uneven spacing)."
---

# Unslop

unslop was created by Damir Sokolovsky ([@heydamir](https://x.com/heydamir)), who started the Unslopping series on X. It is licensed under CC BY 4.0, so keep this credit in any copy or adaptation. Source: https://github.com/heydamir/unslop (the references/ and scripts/ files mentioned below live there).

Vibecoded UI fails in the same predictable ways. Every surface glows, every label has an emoji, spacing is whatever the model typed that day, and the copy shouts. Unslopping fixes the craft and keeps the product. The features, content and order of sections stay. What changes is that every size, color, word and image becomes deliberate.

Removing slop is only half the job. A screen that is clean but could belong to any product is the next template. Every run ends with a screen that only this product could have.

The difference between slop and craft is where the richness goes. Slop spreads color and effects over the chrome, the backgrounds, buttons, borders and labels. Craft keeps the chrome quiet and puts the richness into one or two moments of content that people remember, like a rendered object, a beautiful chart or an image from the product's world.

Work like a designer doing a redline pass, one layer at a time, across the whole screen.

## What good looks like

- **One bright element.** Each screen has one polished thing that carries the color and the craft, a rendered object, a painted scene or a rich chart. Everything around it is quiet, so it reads instantly.
- **Quiet chrome.** Navigation, buttons and text use the tinted neutrals and one accent. Nothing glows, nothing competes with the bright element.
- **A clear idea.** You can say in one sentence what the visual shows and why it belongs to this product.
- **Text on calm space.** The headline sits on a part of the image or layout that was left empty for it, short and specific, with one primary and one secondary action and nothing stacked under them.
- **Real product, real material.** Previews look like the real app with plausible data, and objects look like real things with weight, light and shadow.

Which visual styles tend to work, and which fail, is in references/visuals.md. Finished examples are in references/refs.md, and code treatments are in references/effects.md (fetch from the source repo if not present).

## Run it

1. **Look at the screen.** Find the files that render it. If you can run the app or open the file in a browser and take a screenshot, do it, so you judge what people see and not only the code.
   - Only a link to a live site, no code? Save the page with `node <skill folder>/scripts/snapshot.mjs <url> unslop/original.html` and work on a copy. Add `--dark` or `--light` to match the theme. It also saves `original.live.png`; render the saved copy and compare before starting.
   - Only a screenshot? Rebuild the screen as one static HTML file first, matching it closely, and treat that as the original.
   - In both cases the result is a redesigned page in code that the user can hand to whoever owns the real site, so say that in the report.
2. **Audit.** Go through references/signs.md and list every sign you find, one line each with where it lives. If the screen is in Arabic, Persian, Urdu or Hebrew, or should be, read references/rtl.md first. Its rules win where they differ from the passes. If it is in Korean, Japanese or Chinese, read references/cjk.md first.
3. **Decide how much to change.**
   - **Heavy slop**, many signs across color, type, icons and copy. Run the full process below.
   - **Light slop**, mostly designed with a few signs left. Polish mode. Fix only what the audit found, take the direction from the existing brand, keep the palette, type, layout and visual. Bigger ideas go into the report as suggestions.
   - **No slop.** Say so plainly and suggest two or three small refinements at most, with exact values. Apply them only if the user agrees. Never change a good screen just to make it different.
4. **Set the direction and stop.** Write the five lines described below. Show the audit and the direction to the user and wait for their answer before editing. Skip the wait only when the user already said to just do it.
5. **Fix in nine passes, in order.** Finish a pass across the whole screen before starting the next. Spacing first, copy before type and layout, visuals and motion last.
6. **Check.** Run the checklist at the end, render again and compare with the audit list. Anything still on the list gets fixed.
7. **Report** the direction, a few lines per pass about what changed, and any image prompt you wrote.
8. **Record, when asked.** Build the story file and render the video described in Story video.

Keep a run quick. Render the screen to check it at most three times. Exact values for every pass live in references/tokens.md.

## Direction

Before touching anything, write five short lines derived from what the product does and who it is for, never from what is trending.

- **Product.** What it does and for whom, in one plain sentence.
- **Character.** Two or three concrete words, like `calm, exact, a little warm`. Not clean, modern, sleek, minimal or premium.
- **World.** The place or material the product naturally belongs to. It sets the tint of the neutrals, the accent and the visual.
- **Moments.** One or two places where the screen gets rich color, material and detail, chosen from what the product shows.
- **Signature.** One small detail only this product would have, used consistently.

If the product already has a real brand (logo, color, typeface that is not slop), keep it and build around it. Violet-to-blue gradients, sparkles and glow are slop even in a logo unless the user says otherwise.

## 1. Spacing

- Everything on a 4px grid. 2px nudges inside small controls are fine.
- Same thing, same size: rows share one height and gap, cards in a row share one padding.
- Space inside a group is smaller than space between groups.
- Icons in one column, labels on one line, numbers right-aligned in one column.
- Padding follows density: compact panels ~16, cards 20 to 24, page edges 24 to 32.
- Navigation rows 32 to 36 tall with 2 to 4 between them; section labels closer to their items (24 above, 8 below).
- Remove one-off values like `mt-[13px]`.

## 2. Color

- One neutral ramp tinted toward the world for background, surfaces, borders and text.
- In apps and dashboards surfaces stay neutral; the world shows in the accent, charts and moments.
- Three text roles: primary, secondary, muted.
- One accent in the chrome, used rarely.
- Moments may use rich color, as long as each color means something.
- A real brand color becomes the accent and leaves the surfaces.
- Accent with text on it reaches 4.5:1 contrast.
- On dark themes the primary button can be off-white with dark text.
- Semantic colors only carry meaning and are toned down.
- Remove hue gradients on surfaces, gradient text, colored glows/shadows, color washes, neon borders.
- Borders are hairlines: text color at 6 to 10% opacity.
- Dark themes get depth from surface steps and hairlines; light themes use small neutral shadows.
- Gradients only as a small tone shift inside one neutral.

## 3. Icons

- Every emoji icon becomes a line icon from one set (the project's, otherwise lucide).
- One size and stroke: 16 or 18px, 1.5 stroke.
- Icons take their text role's color.
- Fixed icon box width and gap (8 or 10).
- Drop icons that add nothing; categories get a small status dot.

## 4. Copy

- Headlines say what the product does for whom, using facts on the page.
- No exclamation marks.
- No greeting headlines; title names the context (e.g. `October 2026`).
- Short labels: `Search`, not `Search anything...`.
- Changes say what they compare to: `+12% vs last month`.
- Short strings end without a period.
- No hype words (supercharge, seamless, unlock, magic, AI-powered...).
- Unverifiable claims are removed unless the user confirms them; list them in the report.
- Mock data looks real.
- Badges like `PRO`, `New ✨` go away unless needed, then quiet text.

## 5. Type

- Choose type for the character. Keep a real brand font; a default nobody chose may be swapped. One family plus at most one partner (mono or display).
- A few sizes, weights 400 and 500, 600 at most. No 700 to 900, no gradient text.
- Hierarchy from size and color, not weight.
- Sentence case; no uppercase tracked labels.
- No negative letter spacing on small text.
- `tabular-nums` and one number format.
- No italic for emphasis.

## 6. Layout

- Keep sections and their order.
- Apps keep real proportions: full viewport shell, 240 to 280 sidebar, fluid content capped ~1440 to 1600.
- Strongest landing hero is a full-bleed scene with the headline on its calm part and the product view rising from the bottom.
- Without a scene, an asymmetric split, visual at least half the width.
- Long headlines align left.
- One primary action, at most one secondary.
- Navigation quiet: logo, links, one button; log in as a text link.
- Compose the first screen as a whole, no dead band.
- On mobile, stack in reading order; simplify dense previews; no text under 11px.

## 7. Details

- Nested radius: inner = outer minus padding, min 4. Controls 8 to 10, cards 12 to 16, panels 14 to 20.
- Counts and meta as quiet muted (often mono) text.
- Shortcuts as small keycaps.
- Charts on a muted grid with muted mono labels; no rainbow or glowing bars.
- One main chart is clearly biggest; other data smaller and different in kind.
- One accent per chart; several hues only to separate series.
- Stat cards are numbers: label, figure, change with comparison. No sparklines or filler icons.
- Vary card sizes; avoid equal-width template grids.
- Pick chart type for the data: trend=line, comparison=bars, share=stacked bar/list, goal=progress bar.
- Active state: small surface step with hairline highlight.
- Hover and focus states inside the palette, visible focus ring.
- Logo: product name in the main family, no gradient wordmark or sparkle tile.
- Signature detail appears where it belongs and nowhere else.

## 8. Visuals

- Decorative filler goes (blobs, orbs, nebulas, cubes, glowing grids, brains, robots).
- A landing hero gets a visual that shows something true.
- Dashboards rarely need generated images; moments come from the product (charts, figures, real content). Physical things like a payment card are best built in code.
- Generate images for apps only for empty states, onboarding, marketing, or on request.
- With an image tool, a landing hero's first choice is a wide scene from the world with calm space for text.
- Otherwise show the product: a preview in code with plausible data, carrying a moment.
- Look at references/refs.md before this pass; take qualities, not subjects.
- Without an image tool, build in code, write prompts for the rest, leave correctly sized slots.
- Subject choice and prompt recipe are in references/visuals.md.

## 9. Motion

- Remove looping motion on non-live things (pulse, ping, shimmer, breathing glows, floating, parallax).
- Remove `transition-all`, bouncy springs, `hover:scale` on cards.
- Keep motion that explains: quick color hover, tiny press scale, menus fade and rise a few px, numbers tween.
- Transition named properties only; never animate width, height, top, left, margins or big blurs.
- One easing curve and a few durations.
- At most one entrance on load, short fade and rise with small stagger.

## Story video

A short (~10s, square) video where the screen unslops itself step by step with red redlines. Make it only when the user wants it.

1. Build `unslop-story/story.html`, a standalone copy of the original screen (step 0).
2. Three to five steps, listed as `<meta name="unslop-steps" content="Spacing, Color and icons, Type and copy, Details">`.
3. Each step is CSS on top under `.s1`, `.s2`... (cumulative). Change values, never structure.
4. Non-tweenable: put gradients/glows on their own layer and fade opacity; pill radius as half-height px; at most eight text swaps via `<span class="swap" data-at="3"><span class="from">old</span><span class="to">new</span></span>`; emoji→icon by crossfading stacked elements; `data-out="2"` collapses, `data-in="4"` fades in.
5. Redlines: `data-gap` on 4 to 6 blocks per stack (named per stack), `data-radius` on 2 to 4 elements, optional `data-slop="Gradient text"` on at most five.
6. Only the screen and its background; page renders 1440 wide, at least 900 tall; no `100vh`.
7. Camera: `<meta name="unslop-frame" content="0 0 960">` (x, y, width).
8. Render: `node <skill folder>/scripts/story.mjs unslop-story/story.html unslop-story.mp4` (`--wide` for 16:9, `--play` to preview). Needs Playwright and ffmpeg. Check a few frames before handing over.
9. The clean result ships as normal project code. Every video carries a small `unslop by @heydamir` credit.

## Do not

- Do not rename the product. Keep a real logo; redraw a slop logo flat.
- Do not change what the product is, its features, content or section order.
- Do not replace removed decoration with new decoration or another trend (glass, grain, neon, bento).
- Do not invent features, claims or data.
- Do not fall back to the same look for every product.

## Checklist

- [ ] Direction written and followed
- [ ] Spacing on the 4px scale, equal things equal
- [ ] Icons, labels, numbers aligned in columns
- [ ] One tinted neutral ramp, three text roles, one accent with contrast
- [ ] No hue gradients, gradient text, glows, colored shadows, blobs
- [ ] No emoji in the interface
- [ ] One icon set, one size and stroke
- [ ] Type fits the character, weights 400 to 600, no uppercase tracked labels, no italic, no negative tracking on small text
- [ ] RTL screens follow references/rtl.md: `dir` and `lang` set, logical properties, mirrored layout, flipped directional icons, isolated mixed text, one digit system
- [ ] CJK screens follow references/cjk.md
- [ ] No exclamation marks, no trailing periods on short strings, no greeting headline, no unverified claims
- [ ] Numbers in one format with tabular figures
- [ ] Nested radii add up
- [ ] Table row states read apart
- [ ] Buttons share the control radius
- [ ] Hero has a real visual or product preview with a moment
- [ ] First screen composed as a whole
- [ ] No looping or bouncy motion, one easing curve, no animated layout properties
- [ ] Template check: if another product's name fit, push the direction harder