# Design Revamp — Netflix × Apple TV+ × Prime Video Block Components

Status: **spec ready for iOS (SwiftUI) and Android (Jetpack Compose) + SDUI v1.**
References: `Chaintech-Network/Netflix-Clone-Swift-UI`, `hamdalaa/tvhome`, `android/adaptive-apps` (`JetStream`), Apple HIG, Material 3 Adaptive, and `docs/DESIGN.md`.

Every block component is designed to look **cinematic, tactile, and finished** — not bare text on black — while keeping `#000000` canvas, `#141414` surfaces, `#E50914` primary Play/progress, and `#46D369` match/new accent.

---

## 1. Hero Billboard (Netflix × Apple TV+ Hybrid)
- **Anatomy**:
  - Full-bleed `16:9` / `4:5` adaptive hero artwork (`ViewThatFits` / `WindowSizeClass` responsive height: `380–460 pt` compact, `520 pt` regular) with a **triple scrim**: subtle top status-bar vignette, soft radial edge vignette, and deep bottom fade into `#000000`.
  - **Floating category pills** at top (`Movies`, `Series`, `Top 10`, `Genres`) using frosted translucent capsules (`#1F1F1F` @ 75% + `1px` `white @ 12%` hairline border).
  - **Title lockup**: Stylized display title + eyebrow badge (`FEATURED`, `NEW SEASON`, or `TOP 10`), plus compact metadata strip (`98% Match` in `#46D369` · `2025` · `4K` · `HDR` pill).
  - **Action bar**: `Play` (solid `#E50914` or crisp white high-contrast CTA), `+ My List` (frosted glass outline), and `Info` (`i` button), arranged via `ViewThatFits` so large Dynamic Type never clips.
- **SDUI Mapping**: `banner` / `card(variant: "hero")` with `native` fallback if video preview loop is active.

## 2. Top 10 Ranked Rail (Netflix Signature)
- **Anatomy**:
  - Horizontal `LazyHStack` / `LazyRow` of `2:3` posters (`132 pt` / `124 dp`) shifted slightly right (`+22 pt`) to make room for an oversized **rank numeral (`1`–`10`)** anchored bottom-leading.
  - Numeral styling: heavy condensed display font (`88–104 pt`), `#000000` fill with `2 pt` `#B3B3B3`/`#FFFFFF` stroke outline + soft drop shadow so it stays legible over any poster art.
- **SDUI Mapping**: `rail(style: "top10")` + `poster(rank: 1..10)`.

## 3. Continue Watching Rail (Netflix × Apple TV+ Up Next)
- **Anatomy**:
  - Landscape **`16:9`** cards (`220 pt` wide compact, `260 pt` regular) with `1px` `white @ 10%` hairline border and `12 pt` corner radius.
  - Centered translucent circular **Play** button (`44 pt` target, frosted glass backdrop).
  - Bottom **3 pt** progress bar (`#E50914` on `#333333` track) flush with the card edge.
  - Below card: title + episode/remaining-time caption (`S2 · E4 · 18m left`) and a `44 pt` `···` quick-menu button (Details, Remove from History, Download).
- **SDUI Mapping**: `rail(style: "continueWatching")` + `card(variant: "landscapeProgress")`.

## 4. Apple TV+ Editorial Spotlight Cards & Shelves
- **Anatomy**:
  - Wide `16:9` editorial feature cards (`280–340 pt` wide) with bottom-left gradient scrim, uppercase tracked eyebrow (`EDITOR'S PICK`, `NEW ARRIVAL`), bold serif/display title, and one-line hook.
  - Subtle `1px` `white @ 12%` inner stroke so dark artwork separates cleanly from `#000000` canvas.
- **SDUI Mapping**: `rail(style: "spotlight")` + `card(variant: "editorial")`.

## 5. Prime Video X-Ray & Rich Episode Cards (Detail & Player)
- **Detail Screen**:
  - **Cast & Crew X-Ray Strip**: Horizontal row of circular actor avatars (`56 pt`) with name + character subtitle, plus micro-badges (`4K`, `HDR`, `SUB`, `DUB`, `PG-13`).
  - **Rich Episode Cards**: Replace plain text episode rows with `16:9` still thumbnail + duration pill (`42m`), inline progress bar, episode title, 2-line synopsis, and a **circular download-progress ring** / checkmark button (`44 pt` target).
- **Player Pause Overlay (X-Ray)**:
  - When paused (and metadata is present), surface a collapsible **"In This Scene / Cast"** glass pill row at the top-leading edge without blocking the frame. Collapses cleanly when no cast data exists.

## 6. Aesthetic Empty Parts & Missing-Art Polish
Never leave a blank screen, bare icon, or generic `ContentUnavailableView`:
- **Empty Watchlist / History / Downloads**:
  - Centered editorial composition: subtle ambient radial `#E50914 @ 8%` spotlight glow behind a custom layered film/bookmark emblem, editorial headline (`"Your programme is empty"`), one-sentence guidance, and **quick-action pills** (`Browse Trending`, `Explore Top 10`, or `Offline Downloads`).
- **Search Before Typing (Zero-Query State)**:
  - Show **Recent Searches** chips (removable) + **Trending Searches** visual list with `16:9` mini-thumbnails and genre chips (`Action`, `Sci-Fi`, `Thriller`, `Anime`) instead of an empty screen.
- **Missing Poster Artwork (`RemoteImage`)**:
  - Branded dark `#1A1A1A -> #232323` subtle diagonal sheen with a centered title monogram/initials + `film` mark and `1px` `#333333` hairline border — deliberate, never broken.
- **Aspect-Ratio Locked Shimmers**:
  - `2:3` poster skeletons, `16:9` Continue Watching skeletons, and full-width Hero skeleton so async data never causes layout shift.
