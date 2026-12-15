---
name: design-review
description: Review a mobile or web UI change against a concrete product-design rubric and reject AI-slop patterns. Use after implementing a screen, player or brand asset, before calling the work done.
---

# design-review

A review is a verdict with evidence, not encouragement. For every screen changed, answer all ten rows.

## Rubric (pass / fail, with the reason)

| # | Dimension | What passes |
|---|---|---|
| 1 | Hierarchy | One primary action per view; the eye lands on artwork/title before chrome. Nothing competes with playback. |
| 2 | Spacing rhythm | Spacing comes from the existing scale (4/8/12/16/20/24/32). No one-off gaps. |
| 3 | Typography | Uses the theme's type ramp and Dynamic Type. No fixed point sizes for body text. |
| 4 | Colour and contrast | Text ≥ 4.5:1, large text ≥ 3:1. Scrims only where the picture needs them. Brand colour is an accent, not a wash. |
| 5 | Affordances | Every tappable thing looks tappable and every glyph that looks tappable is. Targets ≥ 44 pt (iOS) / 48 dp (Android). |
| 6 | States | Loading, empty, error, offline and in-progress each have a designed presentation. A spinner is not an empty state. |
| 7 | Motion | Motion explains a change (reveal, state) and respects Reduce Motion. No permanent loops, no splash choreography. |
| 8 | Platform fit | Uses the platform's navigation, sheets, back behaviour and safe areas. No fake system chrome. |
| 9 | Brand | The mark and palette appear where they help recognition. Brand never displaces content. |
| 10 | Distinctiveness | At least one deliberate choice that is not the default template (a custom scrubber, a real poster treatment, a type detail). |

## AI-slop red flags (any one fails the review)

- Glossy 3D or glass orb logos; emoji as iconography; gradient soup.
- A splash screen with wordmark + tagline + glow + minimum display time.
- Extra decoration on a player: duplicate download buttons, floating badges over the picture, unrequested overlays.
- Unbounded corner-radius variety, arbitrary shadows, "glassmorphism" applied to every surface.
- Copy that narrates the implementation ("Secure your experience") instead of naming the action.
- A control that appears in two places because it was easier than deciding.

## Evidence required

- Cite the file and line for each failed row.
- For visual claims that need a device (colour on real glass, letterboxing, gesture conflicts), mark the row
  **unverified — needs a device screenshot** instead of guessing.
- Verification must include the build/test command actually run.

## Verdict

`SHIP` only when every row passes and no red flag is present. Otherwise `CHANGES REQUESTED` with the smallest
list of concrete fixes, ordered by user impact.
