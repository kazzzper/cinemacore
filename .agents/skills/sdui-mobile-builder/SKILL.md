---
name: sdui-mobile-builder
description: Build, validate, and render Server-Driven UI (SDUI v1) screens across cinemacore-backend, SwiftUI (iOS), and Jetpack Compose (Android). Use when adding or modifying SDUI components, actions, screen manifests, or native escape hatches.
---

# sdui-mobile-builder

Guide for building deterministic, fast, crash-proof SDUI screens in `cinemacore` backed by `cinemacore-backend` (`GET /v1/ui/{screen}`).

## 1. Contract & Schema Limits (`cinemacore-backend/internal/service/manifests/validate.go`)
- **Key prefix**: `ui.<screen>` (e.g., `ui.home`, `ui.settings`, `ui.discover`).
- **Caps**: payload <= 256 KiB, `schemaVersion` == `1`, tree depth <= `8`, total nodes <= `300`, children per node <= `50`, string length <= `2000`, `urls` map <= `20`.
- **17 Allowed Node Types**:
  - Layout: `column`, `row`, `grid`, `spacer`, `divider`
  - Content: `text`, `image`, `badge`, `icon`
  - Composite: `rail`, `poster`, `card`, `button`, `toggle`, `field`, `banner`
  - Escape hatch: `native` (requires non-empty `name`)
- **7 Allowed Action Verbs**:
  - `navigate` (requires `screen`), `openUrl` (validated against `doc.urls`), `play`, `setSetting`, `redeem`, `refresh`, `dismiss`.

## 2. Rendering & Caching Rules (iOS & Android)
1. **Decode off the main thread.** Validate `schemaVersion`, `minAppVersion`, and node depth/count in `CinemacoreCore` (`SDUIModels.swift`) and `data/sdui/` (`SDUIModels.kt`) before passing immutable trees to SwiftUI / Compose.
2. **Stale-while-revalidate with `ETag`.** Render the cached/bundled `ui.<screen>` JSON immediately on frame 1; send `If-None-Match` in the background and swap only if `200 OK` returns a new `etag`.
3. **Never crash or render blank.**
   - Unknown `type` -> apply `doc.fallback` (`skip` by default, or `placeholder`).
   - `schemaVersion > 1` or `appVersion < minAppVersion` -> render `update_required` prompt when `fallback == "update_required"`.
   - `requiresPlan` (`standard` | `premium`) -> gate visibility or show upgrade action without dropping layout stability.
4. **URL & String Resolution.**
   - Resolve `valueKey` / `labelKey` from `doc.strings` first, falling back to literal `value` / `label`.
   - Resolve `src.url` against `doc.urls` (or verify origin matches `doc.urls`). Never hardcode CDN or web hosts in UI components.
5. **Adaptive & Responsive Rendering.**
   - Use **semantic design tokens** (`style`: `title`, `eyebrow`, `brand`, `surface`) mapped to `DesignTokens.swift` / `Theme.kt` and block specs in `docs/DESIGN-REVAMP.md` (Hero Billboard, Top 10 stroke numerals, 16:9 Continue Watching, Editorial Spotlight, X-Ray Cast, Rich Episode Cards, Editorial Empty States) — never raw hex literals or bare system placeholders.
   - Compose: assign stable `key`s + `contentType`, use `GridCells.Adaptive(minSize = 120.dp)` for `grid` nodes, and hoist `currentWindowAdaptiveInfo()`.
   - SwiftUI: assign stable `Identifiable` IDs, use `GridItem(.adaptive(minimum: 120, maximum: 180))` for `grid` nodes, and use `ViewThatFits` for responsive rows/actions under Dynamic Type.
   - Keep `native` escape hatches (`videoSurface`, `downloadQueue`, `sourcePicker`, `serverSetup`, `adSlot`) registered in one closed map on both platforms.

## 3. Checklist Before Completing an SDUI Change
- [ ] `ValidateUI` passes in `cinemacore-backend`.
- [ ] Both `SDUIRenderer.swift` and `SDUIRenderer.kt` handle the node/action identically.
- [ ] Unit tests cover valid decode, unknown node `fallback`, `minAppVersion` mismatch, and `ETag` `304` handling on both platforms.
