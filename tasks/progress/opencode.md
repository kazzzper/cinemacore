# opencode — progress

## T-008 · Embedded Go gateway in the iOS app (in-app HTTP server + Settings source picker)

**Status:** plan phase, awaiting approval. Scope changed from the original wording: the user
wants the **real Go gateway embedded as a full REST facade**, not a `swift-nio` proxy.

### Recon evidence (all verified on this Linux host, 2026-10-17)

| Question | Verdict | Evidence |
|---|---|---|
| Can Go cross-build for iOS here? | **Yes** | `GOOS=ios GOARCH=arm64 CGO_ENABLED=1 go build -buildmode=c-archive` produced a 3.5 MB `libprobe.a`; first object magic `cffa edfe` = Mach-O 64-bit arm64; `libprobe.h` generated with `extern GoInt CinemacoreProbe(void);` |
| Is `gomobile` needed? | **No** | We built a c-archive directly. `gomobile`/`xcrun` are absent, and `plan.md` §14 + ADR-0002 assumed gomobile ⇒ macOS. That assumption is now false. |
| Is the toolchain present? | **Yes** | clang 21 (`swiftly`), `ld64.lld`, `lld`, Swift 6.4.1, Go 1.27, Darwin SDK at `~/.swiftpm/swift-sdks/darwin.artifactbundle/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk` |
| Are `core` + `server` iOS-clean? | **Yes** | pure Go, no cgo; only the *executable* link fails (expected) |
| Does the server need the spec file at startup? | **No** | `SpecPath` is read lazily inside `GET /openapi.json` (`server/server.go:65`); omit or bundle it |

### Why this is small: the seam already exists

`RemoteCatalogRepository` already speaks the exact `/v1/*` contract over HTTP, and every screen
depends only on the `CatalogRepository` protocol. Embedding the gateway is therefore a **producer
swap** — start the server on `127.0.0.1:<port>` and hand `RemoteCatalogRepository(baseURL:)` the
loopback URL. **No screen or view-model changes.**

### Decision to ratify (needs ADR-0006)

1. **Embedded scope = full Go REST facade**, overriding `plan.md` §7's ladder ("loopback proxy …
   only for what 1–3 can't do") and open decision #1 ("proxy-only (recommended)").
2. **Supersedes the gomobile-rejection clause of ADR-0002.** The rejection rested on "unproven on
   Linux with the xtool toolchain" — now disproven. The signing argument in ADR-0002 stands and is
   untouched (Swift `Signing` stays; it is already off the request path).
3. **Default source = embedded**, external gateway as the fallback/option. `plan.md` §8 already
   names the API: `backendPolicy` (`nativeOnly` / `nativeThenFallback` / `requireRemote`) +
   `enableEmbeddedServer` + `remoteServerURL`.

### Design

**Go side — new `mobile/gobind/` (`package main`, keeps `core/` pure):**
```go
//export StartGateway
func StartGateway() *C.char   // starts server.New(...) on 127.0.0.1:0, returns JSON {port,err}
//export StopGateway
func StopGateway()
```
Thread the bound port back out — `server.ListenAndServe(addr)` does not report the ephemeral port,
so the bridge listens with `net.Listen("tcp", "127.0.0.1:0")` and calls `http.Serve`.

**Build — `ci/build-ios-gobind.sh`:**
`go build -buildmode=c-archive` → hand-assembled `CinemacoreGobind.xcframework` (`ios-arm64`,
`Headers/` + `module.modulemap`) → SwiftPM `.binaryTarget` in the **app** package only, so
`CinemacoreCore` stays Linux-testable and cannot import the framework.

**Swift side:**
- `GatewayHost` protocol in `CinemacoreCore` (injectable; fake-able in tests).
- `EmbeddedGateway` in the `Cinemacore` app target (the only thing importing the framework).
- `AppModel.bootstrap()`: policy → start embedded → `RemoteCatalogRepository(loopback)` →
  else external URL → else fixtures.
- Settings: source picker + `enableEmbeddedServer` toggle (gateway URL field already exists).

### Risks

| Risk | Level | Mitigation |
|---|---|---|
| Linking the Go c-archive into the xtool/SwiftPM build (link flags, modulemap) | **HIGH** | **Gate P6.0:** link a toy archive into the real app and call it from Swift on device before any feature work |
| SwiftPM `.binaryTarget` may not be accepted by xtool on Linux | MED | fall back to `.systemLibrary` + `unsafeFlags(["-L…","-l…"])` |
| App size (+Go runtime) | LOW | measure; ~8–12 MB expected |
| Loopback listener / ATS | LOW | `127.0.0.1` only; `NSAllowsLocalNetworking` already set |
| Rule conflict: `core` is "pure, no cgo" | LOW | cgo lives only in `mobile/gobind/`; `core` unchanged |
| ADR-0002 conflict | MED | ADR-0006 supersedes the gomobile clause explicitly |

### Phases

- **P6.0** Spike: link toy `libprobe.a` into the app, call `CinemacoreProbe()` from Swift, run on
  device. *Gate — do not start P6.1 until green.*
- **P6.1** `mobile/gobind/` bridge + `ci/build-ios-gobind.sh`.
- **P6.2** Swift `GatewayHost` + `EmbeddedGateway` + `AppModel` wiring.
- **P6.3** Settings source picker + `LibrarySettings` fields (tolerant decode already added, so no
  migration break).
- **P6.4** Tests (`swift test` unchanged; bridge covered by a Go test), ADR-0006, docs, DoD.

### Open questions

1. Should the embedded server bind **loopback only** (safe, app-only) or also `0.0.0.0` so Android/TUI
   can use the phone as a gateway? T-008's title mentions "TUI repoint".
2. Is the swift-nio proxy dropped entirely, or kept for the HLS-cookie case `plan.md` §7 describes?
3. CI: is a Mac ever in the loop, or is Linux-only the permanent target? (Only affects whether we
   keep gomobile as an alternative.)
- 2026-10-20T10:26:11.028Z — registered (opencode)
- 2026-10-20T10:27:44.585Z — claimed T-009 — P0: download container model, persistence, decoy and manifest correctness

## T-009 · P0 container model, persistence, decoy and manifest correctness

**Status:** implementation complete; tests and app build green. Commit deferred because the tree also
contains uncommitted built-in-provider work that must not be swept into a task commit.

### Landed

- `MediaContainer` classifies MP4 / HLS / DASH / unknown by content type first, then extension; a
  manifest is never a direct download.
- `DownloadItem` persists `container` and a one-time `layoutVersion`; old documents decode
  tolerantly (`container` inferred from the URL, layout `1`).
- Legacy completed manifest rows are repaired on load: playlist bytes dropped, row paused, user
  metadata kept. A manifest URL is rejected with HTTP 415 before any `.part` is created.
- `StreamRendition.container` exposes the same classification for enqueue-time gating.
- Both signed `signCookie` decoys and CloudFront `Resource` decoys are rejected in Swift and Go;
  `notice.mp4` and the `macdn.aoneroom.com/other/` shape remain covered.
- `fileSize` recurses into directory assets, so HLS/DASH working trees will account correctly.
- `CatalogResolver` gained an injectable reachability probe; the resolver tests no longer need a
  live gateway, and production still uses the four-second probe.
- The two catalog test suites are nested under one serialized suite so they cannot reset each
  other's stub routes.

### Verification

- `swift test` — **234 tests, 39 suites, 0 failures**.
- `go build ./... && go test ./... -race` — green.
- `xtool dev build` — `Build complete!`, app written to `xtool/Cinemacore.app`.

## T-010 · P1 background URLSession transfer engine

**Status:** implementation complete; tests and app build green. Commit deferred because the tree also
contains uncommitted built-in-provider work that must not be swept into a task commit.

### Landed

- One stable background session (`com.cinemacore.app.downloads`) with `sessionSendsLaunchEvents`,
  a serial delegate queue, and an app-delegate completion-handler handoff.
- `.part` stays the contiguous committed prefix; daemon bodies land in
  `.staging/<item>/<epoch>/chunk-N`. Absolute chunk indices survive relaunch, and a launch drains
  every contiguous staged chunk before re-enqueueing only missing ranges.
- A 10 GB item fits the default 32 MB × 512-task window, so suspension does not leave most of the
  file without a daemon task. The session's six-connection limit bounds actual network concurrency.
- Launch reconciliation reattaches only rows a process death demoted; user pauses cancel their
  stale task, orphan tasks are cancelled, and rows whose daemon work vanished stay paused.
- Pause keeps the epoch and staged bytes. Cancel rotates the epoch, cancels tasks, and deletes
  staging. Success and terminal failure also stop daemon work; terminal failure keeps staging for a
  later retry.
- Range-ignoring servers restart from zero and fall back to one whole-file daemon task. Short bodies,
  wrong `Content-Range`, non-2xx bodies, and cancelled tasks never enter the committed prefix.
- 258 Swift tests and the full Go suite are green; `xtool dev build` writes the device app.

### Remaining risk

- The daemon contract is exercised against fakes, not a live suspended device. T-017 owns the
  on-device suspend/relaunch/force-quit proof.
- HLS/DASH segment ingestion still belongs to T-012/T-014; this task provides the container-agnostic
  request/staging seam they will use.
- 2026-10-20T11:10:42.329Z — updated T-009: container model + manifest gates + signed-decoy fix; swift test 234 green, go test -race green, xtool build green
- 2026-10-20T11:10:42.378Z — done T-009
- 2026-10-20T11:11:56.608Z — claimed T-010 — P1: background URLSession transfer engine for MP4/HLS/DASH
- 2026-10-20T11:53:36.197Z — updated T-010: background URLSession engine, staged chunk resume, reattach reconciliation, app delegate wiring; 258 Swift tests green, Go suite green, xtool build green
- 2026-10-20T11:53:36.249Z — done T-010
- 2026-10-20T11:53:57.009Z — claimed T-011 — P1: progressive local asset server and play-while-downloading for MP4

## T-011 · P1 progressive local asset server

**Status:** implementation in progress. Three workers own disjoint files:

- loopback NIO server + range responses + socket tests (`ProgressiveAssetServer.swift`,
  `ProgressiveAsset.swift`, `ProgressiveAssetServerTests.swift`);
- MP4 box parser and bounded `moov` prefetch (`MP4Progressive.swift`,
  `MP4ProgressiveTests.swift`);
- app wiring: progressive asset registry, player source, background pause/PiP, minimal Downloads
  play gating (`ProgressiveDownloads.swift`, player/app screens).

The server is a real HTTP/1.1 endpoint bound to `127.0.0.1:0` with an unguessable path token. It
serves the growing `.part` as a clamped `206` prefix, retries a not-yet-written range with `503`,
and serves a prefetched `moov` from a separate cache file when the atom sits at the end of the MP4.
The player starts once the committed prefix reaches the readiness threshold; until then it streams
remotely while the background download continues. Leaving the foreground pauses playback unless PiP
is already active.

SwiftNIO 2.104 was added to `CinemacoreCore`; the stub API builds on Linux and the Darwin app.
- 2026-10-21T09:21:33.437Z — claimed T-021 — Player fullscreen surface stability and controls declutter
- 2026-10-21T09:21:33.493Z — done T-021: Stable single-surface fullscreen; safe-area chrome; orientation policy helper; options sheet declutter; xtool build green (21.09s); 352/354 Swift tests pass, 2 pre-existing HEVC failures

## T-021 · Player fullscreen surface stability and controls declutter

**Status:** implementation complete; `xtool dev build` green. On-device rotation, safe-area bleed and
PiP behaviour remain unverified because this host has no simulator or device.

### Landed

- `PlayerScreen` keeps one `VStack` with `playerBox` first and conditionally hides the details, so
  toggling fullscreen no longer moves `PlayerLayerView` in the view tree or rebuilds its
  `AVPlayerLayer` / PiP controller.
- `surfaceCanvas` owns `.ignoresSafeArea()`; the chrome stays in the safe-area-sized stage, so
  fullscreen fills the display without putting controls under the notch or home indicator.
- `PlayerOrientation` centralises the iOS 16+ path: the `AppDelegate` mask reads
  `supportedOrientations`, `setNeedsUpdateOfSupportedInterfaceOrientations()` refreshes it, and
  `requestGeometryUpdate` asks for landscape/portrait. No `UIDevice.setValue` anywhere.
- `PlayerModel.enterTerminalState` resets fullscreen and orientation for `.empty`, `.failed` and
  `.locked`, so an error screen never stays sideways.
- Display, Output (PiP/AirPlay) and Download moved into `PlayerOptionsSheet`; transport and
  fullscreen stay on the picture. Download runs from the sheet's `onDismiss` to avoid presenting an
  alert over a sheet.

### Verification

- `xtool dev build` — `Build complete! (21.09 secs)`, app written to `xtool/Cinemacore.app`.
- `swift test` — 354 tests / 55 suites; 352 passed. The two failures are the pre-existing
  `HEVCRewriteTests.swift` HTTP cases at lines 134 and 164, unrelated to this task.
- 2026-10-25T08:14:28.507Z — registered (opencode)
- 2026-10-25T08:17:59.955Z — claimed T-028 — StreamHype works without a hand-pasted TMDB key
- 2026-10-25T08:18:00.031Z — updated T-028 -> review: TMDB_API_KEY > Info.plist > StreamHype public key; Settings/README/ADR updated; 411 Swift tests, go test, xtool build green; live /configuration returns 200; device not available
- 2026-10-25T08:18:54.409Z — done T-028: TMDB_API_KEY > Info.plist > StreamHype public key; Settings/README/ADR updated; live /configuration 200; 411 Swift tests, go test, xtool build green; device catalog load unverified
- 2026-10-25T09:33:14.425Z — claimed T-029 — Hiding the player chrome must not resize the landscape picture
- 2026-10-25T09:33:14.467Z — updated T-029 -> review: player box now uses a custom Layout: fullscreen takes the whole proposal, portrait stays 16:9, and overlays can no longer drive the surface's ideal ratio; xtool build green; device tap test pending
- 2026-10-30T12:59:00.263Z — registered (opencode)
- 2026-10-30T12:59:00.335Z — claimed T-030 — Android parity: iOS splash/icon, StreamHype web playback, edge levels and player lock

## T-030 · Android parity with iOS (player, StreamHype, subtitles)

**Status:** implementation complete on Android; unit tests green; on-device re-check of the last two
tweaks (tap-to-hide chrome) blocked — the phone dropped off USB (`lsusb` shows no Samsung) and the
user asked to ship without it.

### Landed this pass

- **StreamHype black picture fixed.** The embed lays every level out with `html,body{height:100%}`;
  this WebView resolves percentages and `vh` against a 0 px layout viewport (width is fine,
  `window.innerHeight` reports the real height). The page therefore collapsed to 0 px: audio played,
  the video element had no height. A document-start script pins the root to
  `window.innerHeight` px when the computed height is 0 and re-pins on resize; the frame chain
  recovers and the picture renders in portrait and landscape. Verified on device before the
  tap-to-hide change.
- **Web chrome tap-to-hide.** `WebStreamView` gains an `onTap` that observes ACTION_UP without
  consuming it, so the embed still gets play/pause; `PlayerScreen` toggles `webChromeVisible` and
  auto-hides after `CONTROLS_HIDE_DELAY_MS`, matching the native HUD.
- **Community subtitles ported** (`data/FreeSubtitles.kt`): Cinemeta id lookup, OpenSubtitles v3
  addon listing, ISO-639-2/B aliases, episode-marker guard, release labels, ranking; `SubtitleTrack`
  gains `source` + `provider`; `SubtitleTracks` holds the merge/default rules; the player hydrates
  community tracks after load, starts on English (community first for a numbered episode), never
  replaces a viewer's pick, and the sheet shows searching / found / none-with-retry.
- `DetailScreen` was missing the `IconButton` import for the per-episode download button; build was
  red, fixed.

### Verification

- `./gradlew --offline :app:testDebugUnitTest` — green.
- `:app:assembleDebug` — green.
- `:app:lintDebug` — cannot resolve `material-icons-extended-desktop` offline in this environment
  (dependency resolution, not a code finding).

### Parity process

- Added `rules/09-platform-parity.md`, `docs/PARITY.md` (live matrix) and wired both into
  `AGENTS.md`, `rules/README.md` and `tasks/README.md`. New gap registered as **T-032**
  (Android progressive playback of an in-progress download).
- 2026-11-14T06:44:37.905Z — updated T-030 -> review: Android port complete: StreamHype viewport fix, web chrome tap-to-hide, community subtitles (Cinemeta + OpenSubtitles v3) with ported tests, per-episode downloads. Unit tests and assembleDebug green; device re-check blocked (no phone on USB).
- 2026-11-14T06:44:37.983Z — updated T-032: Registered by the parity rule: iOS ships progressive playback over a loopback range server; Android still plays only finished files.

## Hot fix · Home pull-to-refresh + StreamHype build repair

**Status:** done on Android; `:app:testDebugUnitTest` and `:app:assembleDebug` green. Device was
disconnected before the gesture could be checked on the SM-G960F.

- Home now refreshes by pulling the page down, matching iOS `.refreshable`. `HomeViewModel.refresh()`
  keeps the loaded page on screen while the new one loads; `PullToRefreshBox` owns the indicator.
- The reload `IconButton` (and its `home_action_refresh` string) is removed, so the header is just
  the wordmark and no control sits beside it.
- `WebStreamView` was red on the shared tree (another harness's in-flight web-message listener):
  `WebMessageCompat` and `JavaScriptReplyProxy` are top-level `androidx.webkit` types, not nested in
  `WebViewCompat`. Corrected the references and imports; no behaviour change.
- 2026-12-06T13:41:18.997Z — registered (opencode)
- 2026-12-06T13:41:31.014Z — claimed T-043 — iOS + core: episodes past the first provider collection page resolve

## T-043 · "some series: no available source" after the HEVC fix

**Reported:** after the `hev1` → `hvc1` work, some series report no playable source.

**Not HEVC.** Two live provider bugs starve the recovery ladder for series; the play-info rung
answers with the 23-second decoy for every series sampled (120 of them), so UGC is the only path:

1. `ugc/collection/download-list` was read **page 1 only** (`perPage=50`). Collections are ordered
   by episode and longer than 50 items (One Piece: 1155), so every episode past the fiftieth — and
   every later season whose exact `S{se}EP{ep}` marker sat on page 2+ — resolved to nothing (or, via
   the bare-`E` fallback, to season one's episode).
   Live proof: `/v1/play?subjectId=398...&season=1&episode=60` answered
   `502 stream_unavailable` before the fix; it now returns 4 renditions.
2. `subject-api/resource` was asked for `perPage=50`. The live cluster rejects anything above
   **20** with HTTP 400, so the page never arrived: episode durations were always empty, the
   per-episode caption id fell back to the title's detector (episode 3 showed episode 1's
   subtitles), and rung 4 was dead. Fixed to `perPage=20` on Go, iOS (Android still T-044).

**Changed**
- `core/provider/moviebox/recovery.go`: `ugcCollection` follows the pager until the marker is found
  or `hasMore` is false (bounded by `ugcPageLimit`), keeping the exact-beats-bare ranking; the first
  page with no marker is still treated as a single-video collection. `resources` now sends
  `perPage=20`.
- `mobile/ios/CinemacoreCore`: same two rules (`StreamRecovery.ugcPageLimit/resourcePageSize`,
  `UGCDownload.pager`).
- Tests: Go `TestStream_PagesTheUGCCollection`, `TestStream_ResourceListingUsesAcceptedPageSize`;
  iOS two paging tests + the `perPage=20` assertion (stub gained page-aware routes).

**Verified**
- `go build ./...`, `go test ./core/provider/moviebox/`, full `swift test` (452) green.
- Live, via the local server: Black-ish S1E1 vs S5E1 now return different renditions (S5E1 used to
  fall back to S1's bare `E1`), S8E1 resolves with its own subtitle tracks, durations are back
  (1291s…), One Piece S1E60 and S1E900 resolve.
- Device not checked (no phone attached); the app target is unchanged apart from Core.

**Cost note:** a collection request now walks pages until the marker. Episodes 1–50 are one request;
S1E900 is ~18 sequential requests (~13s in this environment). Only the UGC rung pays it, and it is
the rung every series uses. A binary search over the ordered listing is the follow-up if the wait is
felt on device.

**Parity:** Android had both bugs (`DirectMovieBoxRepository.kt:269`, `:349`) — fixed in T-044
in the same session, row flipped in `docs/PARITY.md`.
- 2026-12-06T13:41:54.645Z — updated T-043 -> review: Go+iOS green (452 swift tests), live One Piece S1E60/900 + Black-ish S5E1/S8E1 resolve; device check pending; Android parity T-044

**Android (T-044) same session:** `DirectMovieBoxRepository.ugcCollection` now follows the
download-list pager (`MovieBoxWire.ugcCollectionPage` exposes the pager flag) and `resources` asks
`perPage=20`. `MovieBoxWireTest` gained the pager-parse case. `:app:testDebugUnitTest` and
`:app:assembleDebug` green offline; Android was not run on a device.

**T-044 verified:** `:app:testDebugUnitTest` (MovieBoxWireTest 39 tests, 0 failures) and
`:app:assembleDebug` green offline. Device not run.

**Region lock-out:** written up as a proposal only — `docs/PLAN-region-lockout.md`. No code. It
recommends classifying a real 403/451/region envelope as `.locked` (never the decoy), resolving one
configurable identity region into both the `region` header and `X-Client-Info`, and landing iOS +
Android together. Relays/proxies are explicitly rejected.
- 2026-12-11T14:07:23.076Z — registered (opencode)
- 2026-12-11T14:07:28.514Z — claimed T-049 — MovieBox gateway 406: IMEI-shaped device_id breaks search/detail/play (iOS, Android, Go)
- 2026-12-11T14:07:28.754Z — updated T-049: root cause: gateway answers 406 on content endpoints for 15-digit IMEI-shaped device_id; 32-hex id verified live

## T-049 — MovieBox gateway 406 (2026-12-11)

**Symptom:** both apps in direct MovieBox mode, and the Go `/v1` proxy, failed on search, detail and
play with `406 Not Acceptable / "find no content"`. `tab-operating`, `season-info`, `search-rank` and
`visitor-login` still answered 200, so signing and the guest token were fine.

**Root cause:** the gateway now rejects the IMEI-shaped 15-digit `device_id`
(`868203051234567`) carried in `X-Client-Info`. Content endpoints answer 406 for it; the same
request with any 32-hex Android id answers 200. Reproduced with otherwise identical signatures,
hosts, UA and region, and across the host pool (`apig`, `api3/4/5/6`, `api4sg`, `api6sg`), so it is
identity-shaped, not host- or endpoint-specific. Empty searches on the fixed identity answer 200
with an empty result set, so 406 is never a legitimate "no results" signal.

**Fix (one value, three identity definitions):**
- `cmd/cinemacore/main.go` `clientInfo()`: `device_id` -> 32-hex Android id.
- `MovieBoxSession.swift` / `MovieBoxSession.kt`: same value in `X-Client-Info`.
- Guard tests: `cmd/cinemacore/main_test.go` (JSON shape), Swift `MovieBox identity` suite, Kotlin
  header-contract case in `MovieBoxSessionTest`.

**Verified live** through the local server on the new identity: `/v1/home`,
`/v1/search` (incl. a no-match query), `/v1/search/suggestions`, `/v1/detail/{id}`,
`/v1/detail/{id}/seasons` and `/v1/play` all 200. `go build ./...`, `go test ./... -race`,
`swift test` (453), and `:app:testDebugUnitTest` green.

**Not done:** no device run. Android/iOS only change a constant in the identity they already send.
- 2026-12-11T14:11:14.191Z — done T-049: 32-hex device_id fixed in Go/Swift/Kotlin; live /v1 search, suggestions, detail, seasons, play 200; go+swift+android tests green
- 2026-12-11T14:36:47.817Z — registered (opencode)
- 2026-12-11T14:36:54.952Z — claimed T-050 — iOS/core: repair HEVC whose moov is larger than the 1 MB scan prefix
- 2026-12-11T14:36:55.000Z — claimed T-051 — iOS + Android: play a download before it finishes
- 2026-12-11T14:36:55.040Z — claimed T-052 — iOS + Android: let the viewer choose the default video format/quality
- 2026-12-11T14:36:55.083Z — updated T-050: Reproduced with Grown-ish S1E1: 198 MB HEVC, moov at offset 28 but 1,220,252 bytes, so HEVCRewrite.head's 1 MB scan rejects it; every rendition then falls through to the 'HEVC in a format this device will not draw' terminal state
- 2026-12-11T16:02:57.995Z — updated T-051: Android: moov-aware prefix readiness (ProgressivePlayback) and GrowingFileDataSource park at the committed end and resume as bytes arrive; PlayerViewModel opens a downloading episode's .part and falls back to the network copy on a stalled prefix; iOS path re-verified (swift test 461, xtool build green). No device run: deploy blocked on Apple provisioning 409
- 2026-12-11T16:02:58.045Z — done T-051
- 2026-12-11T16:02:58.097Z — updated T-052: VideoQualityPreference (Auto / H.264 first / 1080p / 720p / 480p) persisted in LibrarySettings and AppSettings; Android domain rendition carries codec from MovieBox recovery; both players start on the preferred rendition and settings expose it; JVM + Swift parity tests green
- 2026-12-11T16:02:58.142Z — done T-052
- 2026-12-11T16:06:35.791Z — updated T-052: Installed on iPhone (00008101-000530913442001E): Cinemacore 0.0.1-beta.3, build 133, commit e10b3f0; make dev-ios ARGS=--usb succeeded after two provisioning retries (transient 409/reset)

## 2026-12-12 — gateway feature expansion plan (proposal only)

Plan-mode work after T-049. Re-probed every candidate endpoint from `moviebox-internal-api` and
`moviebox-tui` live with the 32-hex identity and wrote the result up as
[`docs/PLAN-gateway-feature-expansion.md`](../../docs/PLAN-gateway-feature-expansion.md). No code and
no contract change: Phase 0 (identity/transport), Phase 1 (related rail), Phase 2 (home tabs),
Phase 3 (rankings + hot searches), plus two default-off add-ons (playback v2 spike, Live TV).
Dropped after probing: `related`, `detail-rec`, `operating-module/item-list`, `live/list` (404),
`search/v2`, `season-info/v2` (no gain), sports (no streams), account lists. Not started.

**Subtitle sync:** vetted both caption pipelines (iOS renders its own cues from a parsed VTT at
4 Hz; Android hands the track to Media3, which has no time-offset hook) and wrote the proposal to
[`docs/PLAN-subtitle-timing.md`](../../docs/PLAN-subtitle-timing.md) — P0 unify the Android
renderer, P1 delay, P2 drift calibration, P3 language lock + "more in this language". Found that
`preferredLanguage` is read by the community lookup on both platforms but has no settings UI.
Proposal only; not started.
- 2026-12-12T11:11:36.781Z — claimed T-060 — iOS + Android: subtitle delay, drift correction, language lock and more-in-language

## 2026-12-12 — subtitle sync implemented (T-060)

Built the plan in `docs/PLAN-subtitle-timing.md`, both surfaces in one pass.

**Core (`CinemacoreCore` / Kotlin `domain`)**
- `SubtitleTiming` (`s = (m − offset) / rate`, ±30 s, rate 0.90–1.10, two-point
  `rate = span / (span − drift)` with a 60 s minimum span, clamped, identity-aware) on both.
- `SubtitleLanguages` — curated codes + ISO-639-2 aliases, tokenised matching.
- `SubtitleDocument` ported to Kotlin (`domain/SubtitleDocument.kt`) so Android can draw cues
  itself; the WebVTT edge cases mirror the Swift parser and are covered by a JVM test.
- `contracts/subtitle-timing-vectors.json` read by `SubtitleTimingVectorsTests` (Swift) and
  `SubtitleTimingVectorsTest` (JVM), so the two implementations cannot drift.
- Persistence: `LibrarySettings.subtitleTiming` / `lockSubtitleLanguage` and
  `AppSettings.subtitleTiming` / `lockSubtitleLanguage`, defaults on decode.
- `defaultTrack(...)` takes `language` + `locked`; a locked picker answers with the language or
  nothing, an unlocked preference only ranks.

**iOS**
- `PlayerModel`: `subtitleTiming`, `subtitleSyncSuggestion`, nudge/reset/apply-suggestion,
  samples keyed to the playhead, persisted per title/language/source; the cue lookup applies the
  mapping; community request factored out; `loadMoreCommunitySubtitles()` asks for
  `max(existing + 15, 20)` and filters to the preference.
- Options sheet: Sync section (−0.1 / +0.1, "Correct drift (±x%)", "Reset sync") and a
  "More in <language>" row when the community list is at the ten-track page.
- Settings: subtitle language picker + "Always start on this language" (previously
  `preferredLanguage` had no UI at all).

**Android**
- `PlayerViewModel`: stopped mounting the caption on the `MediaItem` (Media3 cannot shift a cue),
  parses the cached VTT, draws `state.activeCue` on a 250 ms ticker that runs only while a track
  is loaded, and reads the live playhead (not the 500 ms polled copy) for both the cue and the
  nudge sample.
- `PlayerScreen`: `CaptionOverlay` matching the iOS spec (semibold, six lines, 62% black plate,
  clears the chrome, stays in PiP because it is picture content).
- Options sheet: same Sync rows and "More in <language>"; Settings: language pills + lock switch.

**Verification**
- `go test ./... -race` green; `swift test` 484 tests green; `:app:testDebugUnitTest`
  `:app:assembleDebug` `:app:lintDebug` green; `scripts/xtool dev build` green (binary carries
  the new strings).
- On-device pass **not** run in this session (no handset attached). Android PiP captions should now
  come from the Compose overlay; that is the first thing to check on a device, since the old path
  was Media3's `SubtitleView`.
- Not touched: `MovieBoxSession.kt`, which a concurrent agent (T-055) is editing.
- 2026-12-12T11:18:03.819Z — updated T-060: Implemented on both platforms; Go/Swift/JVM suites green; on-device pass pending
- 2026-12-12T11:26:35.209Z — updated T-060 -> review: Both platforms implemented; Go/Swift/JVM suites, Android lint and xtool build green; on-device caption/PiP pass still to do
- 2026-12-15T09:15:50.815Z — registered (opencode)
- 2026-12-15T09:15:57.495Z — claimed T-073 — Rebrand: glass-mark icon and a 4 s launch intro on both surfaces
- 2026-12-15T09:15:57.643Z — claimed T-074 — Loading that cannot hang: boot skeleton, slow-load notice, offline copy
- 2026-12-15T09:15:57.717Z — updated T-073: ios+android: AppIcon from public/icon.jpg, Splash.mp4 trimmed to 4 s (no audio) and bundled; IntroSplashView (AVPlayerLayer) and SplashOverlay (Media3) play once per cold start with tap-to-skip and a poster fallback; SplashLogo refs removed from the xcodeproj so the release build stops failing on Copy Root Resources
- 2026-12-15T09:15:57.795Z — updated T-074: ios: BootView skeleton with Connecting/Retry replaces the blank wait; StateView gained a 6 s SlowLoadNotice and named offline/timeout copy. android: HomeSkeleton + SlowLoadNotice in StateView, ErrorView names Offline/TimedOut. Both compile; device pass outstanding
- 2026-12-15T11:13:16.336Z — registered (opencode)
- 2026-12-15T11:13:16.638Z — updated T-073: Final scope: the clip is onboarding-only (launch is the frozen static mark on both platforms); AppIcon from public/icon.jpg ships on iOS and Android
- 2026-12-15T11:13:16.792Z — updated T-074: ios: BootView skeleton replaces the blank wait. android: BootScreen (HomeSkeleton + retry notice) until the catalogue resolves; HomeSkeleton and a 6 s SlowLoadNotice in StateView; offline/timeout copy named
- 2026-12-15T11:13:26.101Z — claimed T-075 — First-run onboarding with the brand clip, and a source switch that applies without a relaunch
- 2026-12-15T11:13:26.249Z — updated T-075: ios: OnboardingView (3 pages, TabView paging), SplashVideoView (AVPlayerLayer, muted, Reduce Motion poster), hasCompletedOnboarding in LibrarySettings; source switch now always installs the chosen mode, guards the in-flight launch resolve, 10 s resolve cap, and ServerHub shows a retry notice. android: OnboardingScreen (HorizontalPager, Media3 clip), hasCompletedOnboarding in AppSettings, completeOnboarding/switch on viewModelScope, bootstrap generation guard, ServerHub/ Settings drive the ViewModel, BootScreen while the catalogue resolves. swift test 490 green; :app:testDebugUnitTest and :app:lintDebug green; scripts/xtool dev build green
- 2026-12-15T11:13:26.419Z — done T-073
- 2026-12-15T11:13:26.587Z — done T-074
- 2026-12-15T11:13:26.713Z — done T-075

## 2026-12-15 — rebrand, loading states, onboarding, source switch

- **Branch:** `dev` (from `main`), work uncommitted.
- **Launch:** static mark only on both platforms (the video no longer plays on every cold start).
  The bundled 4 s clip (`Splash.mp4` / `res/raw/splash_intro.mp4`, audio stripped) is used by the
  first-run walkthrough instead. iOS launch screen stays background-only.
- **Onboarding:** iOS `Onboarding/OnboardingView.swift` + `SplashVideoView.swift`; Android
  `ui/onboarding/OnboardingScreen.kt`. Three pages: clip + pitch, how it works, catalogue choice
  (MovieBox Normal vs Stream Hype Web). Persisted as `hasCompletedOnboarding` in the library
  document / `settings.json`; skippable; Reduce Motion shows the poster.
- **Source switch fix:** iOS `AppModel.switchSource` now always installs the chosen mode (the old
  `!isLive` guard kept the previous repository, so Settings said MovieBox while screens still
  served StreamHype), guards the in-flight launch resolve by mode, caps the resolve at 10 s, and
  Source & Server Hub shows a retry notice. Android does the same with a bootstrap generation
  guard; the switch runs on `viewModelScope` instead of `rememberCoroutineScope`, so navigating
  away cannot cancel it after the mode was persisted.
- **Loading:** iOS `BootView` skeleton; Android `BootScreen` (`HomeSkeleton` + retry notice) until
  the catalogue resolves; `SlowLoadNotice` after 6 s on both; offline/timeout failures are named.
- **CI fix:** removed the stale `SplashLogo.png` references from `project.pbxproj`.
- **Verified:** `swift test` (490), `:app:testDebugUnitTest`, `:app:lintDebug`, `:app:compileDebugKotlin`,
  `./scripts/xtool dev build`. On-device pass **not** run in this session (no Android handset
  attached; iOS handset available but not installed to).
- 2026-12-15T13:21:55.489Z — registered (opencode)
- 2026-12-15T13:21:55.649Z — claimed T-076 — Publish beta tags as GitHub pre-releases, never as Latest
- 2026-12-15T13:21:55.708Z — updated T-076: scripts/version --github now emits prerelease and make_latest from info.version.channel (not a hyphen in the string); release.yml passes make_latest to softprops/action-gh-release@v3; RELEASING.md documents it. Verified: node scripts/version --github prints prerelease=true/make_latest=false for 0.1.0-beta.2, YAML parses, action majors checked current (checkout v7, setup-java v6, upload-artifact v7, download-artifact v8, gradle/actions v6, setup-android v4, action-gh-release v3)
- 2026-12-15T13:21:55.754Z — done T-076
- 2026-12-18 — deployed debug build to iPhone (00008101-000530913442001E) with `make dev-ios ARGS="--usb"`: 0.1.0-beta.4 (10034), commit 8d49e57 with uncommitted local changes. Install and verify completed; USB link dropped before launch, so the app was not auto-launched.
- 2026-12-18 — fixed iOS `BrandLogo` to load the bundle-root PNG with `UIImage(contentsOfFile:)` (SwiftUI `Image("BrandLogo")` only reads asset catalogs; `xtool.yml` copies the PNG to the app root). Audited Android against iOS layout rules: onboarding/boot now use `WindowInsets.safeDrawing`; shell swaps bottom bar for a scrollable `NavigationRail` at ≥ 600 dp; nested Server Hub / Playback Preferences scaffolds no longer add a second status-bar inset; Settings capped at 720 dp and onboarding at 600 dp; PosterGrid remove button, Home top pills, watchlist chips and Settings speed pills meet the 48 dp Android touch target. Verified: `./scripts/xtool dev build` (pass), `./gradlew --offline :app:testDebugUnitTest -q` (pass). UI not viewed on a device.
- 2026-12-27T09:38:25.868Z — registered (opencode)
- 2026-12-27T09:38:49.197Z — claimed T-086 — P0: recover MovieBox decoy playback via TV BFF rung and live H5 edge
- 2026-12-27T09:38:49.249Z — updated T-086: TV BFF rung + H5 domain/referer fix landed on Go core, iOS Swift, Android Kotlin (a17322d); Go core H5 rung added with host-aware domain pool; go test -race green; swift test 528 green; testDebugUnitTest green; debug build 0.1.1-beta.4 (10134) installed on iPhone
- 2026-12-27T09:42:42.487Z — done T-086: Ladder: TV BFF play-info/v2 rung (tv.aoneroom.com, com.community.mbox.tv/1.2.3.1113, own visitor-login) + H5 web rung on h5-api.aoneroom.com with movieboxhd.net referer (123moviesfree.club detail now 404) + host-aware domain pools so tests stay offline. Parity on Go core, iOS Swift, Android Kotlin. Verified: go test ./... -race green; swift test 528 green; :app:testDebugUnitTest green; live server /v1/play resolves HP2026 S1E1 (206 video/mp4 on Range), Avatar 2009, Wicked, Batman, Avengers Doomsday. Released v0.1.1-beta.4 (build 10134); debug build installed on iPhone 00008101-000530913442001E
