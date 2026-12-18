# Design system — black canvas, red action

The visual contract for both apps. Tokens live once in
[`DesignTokens.swift`](../mobile/ios/CinemacoreCore/Sources/CinemacoreCore/DesignTokens.swift) and
[`Theme.kt`](../mobile/android/app/src/main/java/com/cinemacore/app/ui/theme/Theme.kt); surfaces
consume them and do not invent colours. Full block-component specifications (Netflix × Apple TV+ × Prime Video) live in [`DESIGN-REVAMP.md`](DESIGN-REVAMP.md).

## Palette

| Role | Hex | Use |
|---|---|---|
| Canvas | `#000000` | App background, behind every screen |
| Surface | `#141414` | Bars, sheets, cards |
| Elevated | `#1F1F1F` | Selected rows, inputs, pressed chips |
| Brand | `#E50914` | Primary CTA and progress only |
| Brand pressed | `#B20710` | Pressed CTA |
| Accent (match green) | `#46D369` | Ratings, resume and "new" state, small emphasis |
| Text primary | `#FFFFFF` | Titles and body on dark |
| Text secondary | `#B3B3B3` | Metadata, captions |
| Separator | `#333333` | Outlines, dividers |
| Poster placeholder | `#232323` | Missing art |

Red is a *signal*, not a surface: it marks Play, the primary action and watch progress. Green is the
only secondary signal and clears 4.5:1 on both the canvas and the surface, so it may carry small
type. Everything else is grey.

## Typography

One sans family carries the interface. Weight, not a second face, does the hierarchy.

- Screen title: `.largeTitle` heavy
- Section title: `.title3` bold
- Hero title: same screen title; multi-line, leading aligned
- Eyebrow: caption2 bold, +1.1 tracking, secondary, uppercase
- Metadata: caption, secondary
- Buttons: body semibold

## Canvas and depth

One `CinemaAtmosphere` (iOS) / `CinemaBackground` (Android) sits behind the whole app: flat black,
no gradient. Poster art carries the colour; a wash behind it only muddied the greys. Screens never
paint a second background. Depth comes from panels (`Surface`/`Elevated`), a scrim under text over
artwork, and nothing else.

The bottom tab bar stays opaque `Surface`; content scrolls under it without a second backdrop.

## Layout

- Screen horizontal inset: 16 pt; section gutter 16 pt.
- Poster rail: 2:3 art, 132 pt (iOS) / 124 pt (Android) wide, 8 pt gap, no card chrome.
- Hero: 300 pt tall, artwork cropped to fill, double scrim (bottom and top) for status bar legibility.
- Minimum touch target: 44 pt iOS / 48 dp Android; chips, remove buttons and icon buttons meet it.
- Safe areas: both platforms keep content inside the system bars and display cutouts. Android uses edge-to-edge with `WindowInsets.safeDrawing` on onboarding and boot, and nested management scaffolds take no second status-bar inset.
- Wide windows: Android swaps the bottom bar for a scrollable navigation rail at 600 dp and caps Settings (720 dp) and onboarding (600 dp) content width, centered. iOS uses the native size classes and safe areas.
- Continue Watching: 3 pt progress on a `Separator` track, never a filled pill.

## Components

- **Chip** — outline only (`Separator` 1 pt, transparent fill). Filled pills are reserved for the
  selected filter state.
- **Rating badge** — gold text on a black 55% scrim, never a coloured block.
- **Hero actions** — filled red Play, then 48 pt outline buttons for My List and Details. Actions sit
  below the artwork, never floating over it (ADR 0003).
- **Empty states** — editorial: subtle ambient glow, layered emblem, large display line, one sentence of guidance, then useful quick-action pills (`Browse Trending`, `Explore Top 10`, `Retry`). Never bare system `ContentUnavailableView` or centred clip art.
- **Top 10 rank numerals** — condensed heavy display (`88–104 pt`), `#000000` fill with `2 pt` `#FFFFFF`/`#B3B3B3` stroke overlapping the leading poster edge.
- **Landscape cards (`Continue Watching` / `Spotlight` / `Episode`)** — `16:9` artwork, `1 px` `white @ 12%` hairline border, `12 pt` radius, frosted Play/duration pills.

## App icon

The icon is the glass play mark from `public/icon.jpg`: a black master on iOS (1024², opaque,
mark at 82 % of the canvas) and, on Android, the same mark keyed out of its black field over the
near-black adaptive background, plus legacy square and round mipmaps. Nothing is drawn from code —
the artwork is the brand. The boot screen, onboarding header and Settings header use that same
glass artwork image (`BrandLogo.png` on iOS, `brand_logo.png` on Android), not a code-drawn mark.

## Launch and onboarding

The launch screen is the static glass logo on the canvas, on both platforms. Android 12+ owns its own
system splash and cannot play video there, and Apple's contract keeps the iOS launch screen
background-only, so the launch is short and quiet: the mark for a beat, then whatever the app has
ready. It never waits on the network.

The bundled clip (`Resources/Splash.mp4`, H.264 Main, audio stripped at encode time) belongs to the
**first-run walkthrough**, not to every launch. The walkthrough has three pages:

1. the clip, the mark and the one-line pitch;
2. what the app does — resume, downloads with captions, subtitle timing, a local watchlist;
3. the catalogue choice: **MovieBox Normal** (signed on device, plays in the player, downloadable)
   or **Stream Hype Web** (TMDB catalogue, in-app web playback, no downloads).

It is shown once, is skippable from the first frame, and finishes with a persisted flag
(`hasCompletedOnboarding`) before the chosen source resolves. Reduce Motion gets the assembled
poster instead of the clip. A source that does not answer is reported in Source & Server Hub with a
retry, never by bringing the walkthrough back.

## Loading and failure

A wait the viewer cannot see is a hang. Every full-screen load has a shape to look at: the Home
skeleton mirrors the rails it is about to replace, and a load that passes six seconds grows a
"Taking longer than usual" pill with **Retry** rather than shimmering indefinitely. A launch that
cannot resolve shows the same skeleton with *Connecting…* after one second and the Retry pill after
eight. Offline and timed-out failures name their cause ("No connection", "The server is slow") and
keep the retry; the generic "Something went wrong" is reserved for failures that have no better
explanation.

## Motion

Short and functional: 180–240 ms ease-out for chrome; opacity-only fades for controls. No looping
logo animation, no breathing glows. The one exception is the launch intro above, which is bounded,
skippable and shown once per process. Reduce Motion is respected by the system animation APIs used,
including the skeleton shimmer.

## References and rationale

- Netflix's system, captured from production: `#000000` page, `#141414` browse canvas, `#1F1F1F` /
  `#232323` surfaces, `#E50914` primary, `#B20710` pressed, `#FFFFFF` / `#B3B3B3` text, and one sans
  family (Netflix Sans, a Helvetica-lineage grotesque) at weights 400–900. Red appears on the CTA,
  the logo and progress — never as a fill; green `#46D369` marks match and new episodes.
  <https://www.shadcn.io/design/netflix>, <https://brands.nickharty.com/netflix>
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
