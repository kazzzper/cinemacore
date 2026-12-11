# Design system — Cinematic Obsidian

The visual contract for both apps. Tokens live once in
[`DesignTokens.swift`](../mobile/ios/CinemacoreCore/Sources/CinemacoreCore/DesignTokens.swift) and
[`Theme.kt`](../mobile/android/app/src/main/java/com/cinemacore/app/ui/theme/Theme.kt); surfaces
consume them and do not invent colours.

## Palette

| Role | Hex | Use |
|---|---|---|
| Canvas | `#0A0B0F` | App background, behind every screen |
| Surface | `#14171F` | Bars, sheets, cards |
| Elevated | `#1E232D` | Selected rows, inputs, pressed chips |
| Brand | `#E50914` | Primary CTA and progress only |
| Brand pressed | `#B20710` | Pressed CTA |
| Accent (marquee gold) | `#E7B46A` | Eyebrows, ratings, "live" state, small emphasis |
| Text primary | `#F5F2EC` | Titles and body on dark |
| Text secondary | `#A6AAB6` | Metadata, captions |
| Separator | `#2A2D36` | Outlines, dividers |
| Poster placeholder | `#1F222A` | Missing art |

Brand red is a *signal*, not a surface: it marks Play and watch progress. It measures roughly 4:1
against the canvas, so it never carries small text. Gold is ≥4.5:1 on the canvas and is the only
accent used for small type.

## Typography

Display and section titles are **serif** (`New York`/system serif, bold); running text, controls,
metadata and buttons are **sans**. This single contrast does the editorial work that a second accent
colour would otherwise have to do.

- Screen title: `.largeTitle` serif bold
- Section title: `.title3` serif semibold
- Hero title: same screen title; multi-line, leading aligned
- Eyebrow: caption2 semibold, +1.4 tracking, gold, uppercase
- Metadata: caption, secondary
- Buttons: subheadline semibold

## Canvas and depth

One `CinemaAtmosphere` (iOS) / `CinemaBackground` (Android) sits behind the whole app: a near-black
base, a faint warm wash at the top and a cooler fall-off at the bottom. Screens never paint a second
background or their own gradient. Depth comes from three things only: the atmosphere, a scrim under
text over artwork, and surface elevation for bars/sheets (no shadows on flat content).

The bottom tab bar stays opaque `Surface`; content scrolls under it without a second backdrop.

## Layout

- Screen horizontal inset: 16 pt; section gutter 16 pt.
- Poster rail: 2:3 art, 132 pt (iOS) / 124 pt (Android) wide, 8 pt gap, no card chrome.
- Hero: 300 pt tall, artwork cropped to fill, double scrim (bottom and top) for status bar legibility.
- Minimum touch target: 44 pt iOS / 48 dp Android; chips and icon buttons meet it.
- Continue Watching: 3 pt progress on a `Separator` track, never a filled pill.

## Components

- **Chip** — outline only (`Separator` 1 pt, transparent fill). Filled pills are reserved for the
  selected filter state.
- **Rating badge** — gold text on a black 55% scrim, never a coloured block.
- **Hero actions** — filled red Play, then 48 pt outline buttons for My List and Details. Actions sit
  below the artwork, never floating over it (ADR 0003).
- **Empty states** — editorial: large serif line, one sentence of guidance, then the useful action
  (recent searches, retry, browse). No centred magnifying-glass clip art.

## Motion

Short and functional: 180–240 ms ease-out for chrome; opacity-only fades for controls. No looping
logo animation, no breathing glows. Reduce Motion is respected by the system animation APIs used.

## References and rationale

- Netflix's canvas (`#000000` base, `#141414` surfaces) and its rule that red appears only on the CTA
  and progress rail — we warm the base to `#0A0B0F` so poster art separates from the page.
- Hulu's dark ramp and muted blue-grey text (`#0f1014`, `#e5e7eb`/`#8f98b2`): a single cinematic hue
  plus a strict text ramp reads calmer than many accents.
- Apple HIG, [Dark Mode](https://developer.apple.com/design/human-interface-guidelines/dark-mode) and
  [Typography](https://developer.apple.com/design/human-interface-guidelines/typography): avoid pure
  black for large surfaces, use dynamic text styles, keep body contrast ≥ 4.5:1.
- [Material 3 colour roles](https://m3.material.io/styles/color/roles): one primary, one secondary,
  surfaces by role; elevation as tone, not shadow.
- Letterboxd / MUBI editorial layouts: serif display over full-bleed art, metadata in small caps —
  the "film programme" voice we borrow for hero and section titles.

## Verification

`DesignTokensTests` pins the palette, text contrast and poster ratio. A screen is only "done" when it
uses the shared atmosphere, the type scale above, and no ad-hoc colour literals.
