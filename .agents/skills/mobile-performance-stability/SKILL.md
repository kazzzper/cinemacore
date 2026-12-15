---
name: mobile-performance-stability
description: Ensure 100x mobile engineering quality for iOS (SwiftUI/Swift 6.4) and Android (Kotlin/Compose/Media3). Use when designing or reviewing startup paths, scrolling lists, networking, caching, media playback, or memory/lifecycle management.
---

# mobile-performance-stability

Operational checklist for keeping `cinemacore` fast, responsive (60/120fps), and crash-free on both iOS and Android.

## 1. Cold Start (< 300 ms to Interactive Cached UI)
- **Never block launch on network.** `BootstrapClient` uses a bounded **3 s** timeout off the main thread. Render cached SDUI + cached catalog immediately if a valid `BootstrapLease` exists.
- **No main-thread disk/crypto spikes.** Load `InstallationStore`, `BootstrapLease`, and `availability.json` asynchronously; never run `Data(contentsOf:)` or blocking `SharedPreferences` reads inside `App.init` / `Application.onCreate` / `body`.

## 2. Frame-Time Budget & Adaptive Responsiveness (No Jank)
- **Compose**:
  - Rely on Strong Skipping Mode (Kotlin 2.0+) and pass `kotlinx.collections.immutable` (`ImmutableList` / `ImmutableMap`) for rail/SDUI state.
  - Pass `key = { ... }` and `contentType = { ... }` to every `LazyColumn` / `LazyRow` / `LazyVerticalGrid`.
  - Use deferred state reads (`Modifier.offset { ... }`, `graphicsLayer { ... }`, `derivedStateOf`) for scroll/scrubbing.
  - Use `currentWindowAdaptiveInfo()`, `NavigationSuiteScaffold`, `ListDetailPaneScaffold`, and `GridCells.Adaptive` for tablets/foldables.
  - Use Coil `ImageRequest` with explicit target dimensions (`size(w, h)`) and disk/memory caching; maintain Baseline Profiles + R8 release profiling.
- **SwiftUI**:
  - Extract small `struct` subviews; avoid `AnyView` inside lazy containers.
  - Use `LazyVStack` / `LazyHStack` / `LazyVGrid` (`GridItem(.adaptive(...))`) with stable `Identifiable` IDs.
  - Use `ViewThatFits`, `NavigationSplitView`, and `.onGeometryChange(for:of:)` instead of `GeometryReader` or device-guessing.
  - Use `@Observable` for fine-grained property tracking; downsample images and decode JSON off `@MainActor`.

## 3. Networking & Cache Hygiene
- **Single shared client.** Reuse one `OkHttpClient` (Android) and one `URLSession` (iOS) per timeout/trust profile to keep HTTP/2 connection pools warm.
- **Bounded caches.** Every in-memory LRU cache (`MovieBoxSession` GET cache, `ManifestStore`, `CatalogCacheStore`) must enforce an explicit entry count and byte limit.
- **Structured cancellation.** Propagate `CancellationError` / `CancellationException`. Cancel in-flight `Task`s / `Job`s when views disappear or the user switches tabs/servers.

## 4. Media & Service Lifecycle
- **iOS (`AVPlayer`)**: Remove periodic time observers (`removeTimeObserver`) and clear `AVPlayerItem` on teardown; keep `ProgressiveAssetServer` (`swift-nio`) bound only while active.
- **Android (`Media3`)**: Release `ExoPlayer` in `onStop` when not playing in `PlaybackService` (PiP/background); avoid holding `Activity` or `Context` references in `AppContainer` singletons.

## 5. Verification & Build Cache Discipline
- Keep caches warm: iterate with `swift test --filter ...` / `./gradlew :app:compileDebugKotlin`, then run `swift test` (`CinemacoreCore`) and `./gradlew :app:testDebugUnitTest :app:lintDebug` (Android) at the end. Never run `clean`, `--no-daemon`, or `--rerun-tasks`.
- Verify zero Swift 6 concurrency warnings and zero Compose stability/lint regressions.
