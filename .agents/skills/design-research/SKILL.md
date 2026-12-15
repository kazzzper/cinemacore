---
name: design-research
description: Verify UI/UX decisions against current platform guidance and shipped products before writing code. Use when choosing a layout, interaction or visual direction for a mobile or web surface, or when a design claim needs evidence rather than taste.
---

# design-research

The job is to replace an opinion with evidence **before** the first line of UI code changes.

## Rules

1. **Platform guidance first.** For iOS read the Apple Human Interface Guidelines page for the control or pattern
   (launching, playing video, app icons, downloads, navigation). For Android read the Material 3 and
   `SplashScreen` API guidance. Quote the sentence that constrains the decision.
2. **Then shipped products.** Find at least one real production app's documented design for the same problem
   (a case study, engineering blog, or release notes), not a dribbble shot. Prefer detail: what the control
   looks like, where it sits, which states exist.
3. **Two sources per non-obvious claim.** A pattern is only accepted when platform docs and a shipped product
   agree. If they disagree, the platform wins on behaviour, the product wins on visual treatment.
4. **Record links.** Every finding carries its URL and the date checked. No "studies show".
5. **Write the brief before coding.** Six sections, no more:
   - Decision being made
   - Platform constraints (quoted)
   - Reference patterns (app, what it does, why it works, URL)
   - What to copy
   - What to refuse (anti-patterns for this surface)
   - Open questions a device screenshot would settle

## Anti-patterns this skill exists to catch

- A branded splash screen with a tagline, a logo animation, or a minimum display time. iOS explicitly says a
  launch screen is not a branding moment; Android 12+ owns the splash. Keep the handoff under a second.
- Gradient/glass/3D logos that look like every AI-generated app icon. A mark must survive one flat colour at 20 pt.
- Controls duplicated across a screen (a download action in both the top bar and a sheet).
- A player that hides every exit or requires a back gesture to reveal itself.
- Ad-supported web embeds left able to navigate their own main frame.

## Output

A short research brief in the commit/task notes, plus links. If the evidence is thin, say so and choose the
smallest reversible change.
