# 11 — Responsive, Adaptive Design & Usability

Scope: `mobile/ios/`, `mobile/android/`, and SDUI schemas. Grounded in Apple HIG Adaptive Layouts, Material 3 Adaptive (`androidx.compose.material3.adaptive`), and `docs/DESIGN.md`.

## 1. Content-Driven & Window-Adaptive Layouts (No Device Guessing)
Never branch on hardware model names or hardcoded screen widths. Adapt to the **available viewport** (phones, foldables, tablets, Split View, Stage Manager, landscape):

- **iOS (SwiftUI)**:
  - **Component level**: Use `ViewThatFits(in: .horizontal)` so rows/hero actions automatically stack vertically under tight widths or large Dynamic Type sizes instead of truncating.
  - **Structural level**: Use `NavigationSplitView` for multi-column navigation on regular widths (auto-collapsing to a stack on compact widths) and `horizontalSizeClass` only for top-level chrome switching.
  - **Grids**: Use `LazyVGrid` with `GridItem(.adaptive(minimum: 120, maximum: 180))` instead of hardcoded column counts.
  - **Geometry**: Prefer `.onGeometryChange(for:of:)` over wrapping screens in `GeometryReader`.
- **Android (Jetpack Compose / Material 3 Adaptive)**:
  - **Structural level**: Use `currentWindowAdaptiveInfo()` hoisted at the screen/scaffold boundary. Use `NavigationSuiteScaffold` (bottom bar on compact -> navigation rail on medium/expanded) and `ListDetailPaneScaffold` for two-pane tablet/foldable layouts.
  - **Grids**: Use `LazyVerticalGrid(columns = GridCells.Adaptive(minSize = 120.dp))` instead of fixed column counts.
  - **Edge-to-Edge**: Respect `WindowInsets` (`safeDrawing` / `navigationBars` / `ime`) on every screen; never let content hide behind gesture bars or cutouts.

## 2. Zero Layout Shift & Honest State Presentation
- **Aspect-ratio locked skeletons**: Loading placeholders (`Poster` 2:3, `Hero` 16:9) MUST reserve their exact aspect ratio so async artwork never causes layout jumps.
- **Cover all 6 states**: Loading (shimmer), Empty (editorial guidance + action), Error (actionable retry), Partial (stale-lease banner when backend is unreachable), Success, and Permission/Revoked (honest reconnect/server-setup prompt — never fake demo data).
- **Optimistic & non-blocking feedback**: Toggle actions (watchlist, settings) update local UI immediately with rollback on failure.

## 3. Typography, Accessibility & Touch Ergonomics
- **Dynamic Type & Font Scaling**: Never disable font scaling or lock text containers to fixed heights. Allow multi-line wrapping and use `ViewThatFits` / adaptive stacking when text scales up.
- **Touch targets**: Minimum **44×44 pt** (iOS) and **48×48 dp** (Android) for all interactive controls, including chips and icon buttons.
- **Contrast & Motion**: Body text contrast >= 4.5:1 (`#FFFFFF` / `#B3B3B3` on `#000000` / `#141414`). Respect Reduce Motion (`accessibilityReduceMotion` / `animatorDurationScale`).
- **Keyboard & Focus**: Search, Redeem, and Server Setup forms must auto-scroll above the IME/keyboard and support hardware keyboard / D-pad focus order.

## 4. SDUI Design-Token Contract
- SDUI payloads specify **semantic tokens** (`style`: `title`, `body`, `eyebrow`, `brand`, `surface`) mapped to `DesignTokens.swift` and `Theme.kt` — never raw hex colors or platform-specific pixel values.
