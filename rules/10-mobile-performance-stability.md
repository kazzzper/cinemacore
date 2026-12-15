# 10 — Mobile Performance, Stability, Caching & Resilience

Scope: `mobile/ios/`, `mobile/android/`. Applies to every UI, networking, storage, media, and SDUI change.

## 1. Cold Launch & Main-Thread Budget
- **Zero blocking I/O on the main thread.** Never run `Data(contentsOf:)`, synchronous `UserDefaults` migrations, Keychain bulk reads, or JSON decoding on `MainActor` / Android main looper during launch.
- **First frame < 300 ms.** Render cached SDUI layouts (`ManifestStore`) and cached catalog state immediately (stale-while-revalidate), while `BootstrapClient` runs in the background with a bounded **3 s** timeout.
- **No startup waterfalls.** Run `POST /v1/devices`, `GET /v1/bootstrap`, and `GET /v1/ads/config` concurrently in a non-blocking launch coordinator, never sequentially blocking tabs.
- **Android Baseline Profiles & R8.** Maintain a Baseline Profile (`baseline-prof.txt`) + Macrobenchmark for Compose hot paths (30–40% faster cold start and zero first-scroll jank). Always profile performance on R8-minified release builds, never debug builds.

## 2. 60/120fps Rendering Discipline
- **Android (Jetpack Compose)**:
  - Rely on **Strong Skipping Mode** (Kotlin 2.0+), and use `kotlinx.collections.immutable` (`ImmutableList` / `ImmutableMap`) for high-frequency rail/SDUI state so collections never trigger redundant recompositions.
  - Every `LazyColumn` / `LazyRow` / `LazyVerticalGrid` item MUST have a stable, unique `key` and `contentType`.
  - **Defer state reads**: read rapidly changing state (scroll offsets, scrub progress, animations) inside lambda modifiers (`Modifier.offset { ... }`, `graphicsLayer { ... }`) and `derivedStateOf` rather than reading in the outer composable scope.
  - Size images explicitly at the request boundary (Coil `size(...)` + memory/disk cache); never decode full-resolution posters into small thumbnails.
- **iOS (SwiftUI)**:
  - Keep `body` pure and cheap; extract small `struct` subviews and avoid `AnyView` inside lazy containers so SwiftUI diffs minimal value-type trees.
  - Use `LazyVStack` / `LazyHStack` / `LazyVGrid` with stable `Identifiable` IDs; never build eager `VStack`s for unbounded rails.
  - Use `@Observable` for fine-grained property tracking; avoid broad `ObservableObject` broadcasts that invalidate unrelated tabs.
  - Decode JSON and downsample images off `@MainActor`; use `.onGeometryChange(for:of:)` instead of `GeometryReader`.

## 3. Networking, Caching, & Server Authority
- **Connection reuse.** Share one `OkHttpClient` (Android) and one `URLSession` (iOS) per trust/timeout profile so HTTP/2 connection pools and TLS sessions are reused. Never instantiate `OkHttpClient()` or `URLSession(configuration:)` per request.
- **Conditional requests.** Always send `If-None-Match` (`ETag`) on `GET /v1/manifest/{key}` and `GET /v1/ui/{screen}` and handle `304 Not Modified` without re-parsing or rewriting disk cache.
- **Bounded Lease Cache (never infinite, never fake data)**:
  - Persist `BootstrapLease` (`fetchedAt`, `ttlSeconds`, `maxStaleSeconds`) and `CatalogCacheStore` on disk.
  - If the control-plane server is **unreachable** (timeout/DNS/5xx), serve cached state only while `now - fetchedAt <= maxStaleSeconds`. Beyond `maxStaleSeconds`, transition to an explicit offline/reconnect state — **never** fabricate or fall back to demo data.
  - If the control-plane server is **reachable** and signals revocation (`revoked: true`, empty `servers.gateway`, `403`, `410`, or `451`), **purge** all cached gateway hosts, URLs, and `provider.config` immediately from memory and disk.
- **Remote 406 / Header-Drift Recovery.** `MovieBoxSession` must not hardcode immutable headers; on configured rejection statuses (`406`), force-refresh `provider.config`, clear the in-memory GET cache, and retry **at most once** (no retry storms).

## 4. Structured Concurrency, Lifecycle, & Memory
- **Cancellation is mandatory.** Never swallow `CancellationError` (Swift) or `CancellationException` (Kotlin). Tie background fetches to `.task` / `viewModelScope` so disappearing screens cancel in-flight work.
- **Bounded caches.** Every in-memory cache (responses, images, decoded SDUI trees) MUST have an explicit entry/byte cap.
- **Media player hygiene.** Release `AVPlayer` time observers and `Media3` `ExoPlayer` instances/surfaces deterministically on `onStop` / `onDisappear` (unless background audio/PiP is active). Never leak player references in singletons.
- **Secrets.** `deviceSecret` and auth tokens live exclusively in iOS **Keychain** and Android **`EncryptedSharedPreferences`**, never in `UserDefaults`, plain `SharedPreferences`, or logs.

## 5. SDUI Safety & Graceful Degradation (Netflix/Airbnb/DoorDash Standard)
- **Design the fallback first.** Every SDUI payload is strictly declarative JSON (`schemaVersion == 1`, depth <= 8, nodes <= 300). No eval, no JS, no arbitrary URL schemes.
- **Defensive parsing.** Unknown component `type`, malformed fields, unsupported `schemaVersion`, or `appVersion < minAppVersion` must apply `fallback` (`skip`, `placeholder`, or `update_required`) — never crash and never render a blank screen.
- **Capability negotiation.** Always send `X-Platform` and `X-App-Version` so `cinemacore-backend` can tailor manifests and SDUI responses per device.
- **Both platforms together.** Every SDUI node type, action verb, and `native` escape hatch must ship on both iOS and Android (`09-platform-parity.md`).
