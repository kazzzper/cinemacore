<p align="center">
  <img src="public/icon.jpg" alt="Cinemacore glass play logo" width="280">
</p>

<h1 align="center">Cinemacore</h1>

<p align="center">
  <b>Movies, series, and live TV — native on iOS, Android, and Desktop (Linux & Windows), powered by one Go core.</b><br>
  A content-first streaming experience with first-class playback, offline downloads, and a contract-driven gateway.
</p>

<p align="center">
  <a href="https://github.com/kazzzper/cinemacore/actions/workflows/ci.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/kazzzper/cinemacore/ci.yml?branch=main&style=for-the-badge&label=ci" alt="CI status">
  </a>
  <a href="https://github.com/kazzzper/cinemacore/tags">
    <img src="https://img.shields.io/github/v/tag/kazzzper/cinemacore?include_prereleases&sort=semver&style=for-the-badge&label=version&color=E50914" alt="Latest version tag">
  </a>
  <img src="https://img.shields.io/badge/platform-iOS%20%7C%20Android%20%7C%20Linux%20%7C%20Windows-141414?style=for-the-badge" alt="Platforms: iOS, Android, Linux, Windows">
  <img src="https://img.shields.io/badge/Go-1.27-00ADD8?style=for-the-badge&logo=go&logoColor=white" alt="Go 1.27">
  <img src="https://img.shields.io/badge/Swift-6.4-F05138?style=for-the-badge&logo=swift&logoColor=white" alt="Swift 6.4">
  <img src="https://img.shields.io/badge/Kotlin-Compose-7F52FF?style=for-the-badge&logo=kotlin&logoColor=white" alt="Kotlin Compose">
  <img src="https://img.shields.io/badge/Flutter-Desktop-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter Desktop">
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="#install-on-a-device">Install</a> ·
  <a href="#platform-status">Status</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="#releases">Releases</a> ·
  <a href="#documentation">Docs</a>
</p>

## Why Cinemacore

Streaming apps often end up as thin web wrappers with duplicated logic on every platform. Cinemacore takes the opposite route: a pure Go core owns the hard parts, native clients own the experience, and a versioned contract keeps them honest. The result is a media app that feels fast on a phone, keeps working offline, and adapts when providers change.

## Features

- **Native on both platforms** — SwiftUI + AVPlayer on iOS, Jetpack Compose + Media3 on Android, sharing a dark, content-first design language.
- **Discovery that feels instant** — Hero rails, featured titles, trending and recent searches, filters, person pages, rankings, related titles, and a curated discovery feed.
- **A player built for phones** — Quality ladders, audio/dub tracks, playback speed, resume, picture-in-picture, fullscreen, edge gestures for brightness and volume, double-tap seek, and lock mode.
- **Offline when you need it** — Resumable progressive downloads with pause/resume, queue management, and local playback with captions saved beside the media.
- **Subtitles without the guesswork** — Provider, community (OpenSubtitles v3), and downloaded subtitle tracks; per-episode cache, delay nudges, drift correction, and language lock.
- **Sources that adapt** — MovieBox direct, StreamHype web, or Gateway modes, switchable in place. Provider play-info decoys fall back through H5 and native ladders automatically.
- **More than movies** — Opt-in Live TV, Stremio add-ons, an OTT hub, and community subtitle search.
- **One source of truth** — Signing, sessions, providers, catalog, and cache logic live once in `core/`; OpenAPI and golden signing vectors keep Go, Swift, and Kotlin on the same contract.

## Quick start

```bash
# Build and run the gateway
go build ./...
go test ./... -race
go run ./cmd/cinemacore        # http://localhost:8080
curl -s localhost:8080/health

# Test the mobile shared cores
(cd mobile/ios/CinemacoreCore && swift test)
(cd mobile/android && ./gradlew :app:testDebugUnitTest)
```

The gateway serves MovieBox by default. Set `CINEMACORE_PROVIDER` to `moviebox`, `streamhype` (TMDB catalog, needs `TMDB_API_KEY`), or `all` (merged search).

```bash
# One-shot verification across every surface
make test

# Build release artifacts into release/
make ios-release
make android-release
make desktop-build ARGS=release
```

<details>
<summary><b>Toolchain requirements</b></summary>

| Tool | Version | Notes |
|---|---|---|
| Go | 1.27+ | `core/` and `server/` |
| Swift | 6.4 | via [swiftly](https://www.swift.org/swiftly/); not on `PATH` by default |
| xtool | 1.22+ | cross-platform build/sign/install for iOS |
| Xcode SDK | 27.x | `xtool sdk install` needs the Apple SDK |
| JDK | 17 | Android build; AGP 9.1 needs 17+ |
| Android CLI | 1.1+ | SDK packages via `android sdk`; see [`ANDROID.md`](ANDROID.md) |
| Gradle | 9.1+ | wrapper checked in |
| Node | 20+ | only for the `tasks/` CLI |
| Rust | 1.8x | only for the TUI (not started) |

Swift is installed by swiftly but is not on `PATH` by default:

```bash
export PATH="$HOME/.local/share/swiftly/bin:$PATH"
```

xtool ships as an AppImage; on a host without FUSE, extract it once:

```bash
xtool --appimage-extract        # -> squashfs-root/usr/bin/xtool
export XTOOL="$PWD/squashfs-root/usr/bin/xtool"
```

If `$HOME` is read-only, redirect caches:

```bash
export XTL_TMPDIR="$PWD/.tmp" TMPDIR="$PWD/.tmp" XDG_CACHE_HOME="$PWD/.cache"
export GOCACHE="$PWD/.gocache" GOPATH="$PWD/.gopath"
```

</details>

## Install on a device

```bash
make dev-ios ARGS="--usb"   # build, install and launch on a paired iPhone
make dev-android            # install the debug APK on an adb device/emulator
```

`make ios-release` writes an unsigned device `.ipa` and a simulator `.app.zip` to `release/`. `make android-release` writes an installable APK signed with the debug key unless `CINEMACORE_KEYSTORE*` is configured. See [`docs/IOS-CI.md`](docs/IOS-CI.md) for sideloading.

## Platform status

| Surface | What ships | Verified by |
|---|---|---|
| `core/` + `server/` | Go core, REST gateway, live catalog | `go build ./...` + `go test ./... -race` |
| `mobile/ios/` | Native SwiftUI app, AVPlayer, PiP, downloads, offline library | Swift core tests, simulator tests, and a physical iPhone |
| `mobile/android/` | Direct MovieBox source, Media3 player, downloads | `:app:testDebugUnitTest`, `:app:assembleDebug`, and a physical Samsung SM-G960F |
| `desktop/` | Flutter desktop app (Linux & Windows; `desktop/VERSION`), `libmpv` player, `KindWeb`, downloads | `flutter analyze`, 19 unit/widget tests, Linux release bundle |
| `tools/tui/` | Placeholder | — |

The iOS app has been tested on a physical iPhone, and Android has been verified on a physical Samsung SM-G960F (home feed, detail, seasons, episodes, and HEVC playback).

## Architecture

```
             contracts/  OpenAPI 3.1 + signing vectors
                 │
core/ (Go, pure) ┴─► server/ (HTTP gateway) ──► iOS / Android / TUI
```

`core/` imports nothing from `server/`, `mobile/`, or `tools/`. Everything flows inward: provider, signing, session, cache, and download logic lives once in `core/`; every surface is thin.

| Path | What lives there | Stack |
|---|---|---|
| `core/` | Signing, sessions, providers, catalog, cache, download primitives | Go 1.27 |
| `server/`, `cmd/cinemacore/` | REST API and provider gateway | Go stdlib `net/http` |
| `contracts/` | OpenAPI spec + shared fixtures and signing vectors | YAML / JSON |
| `mobile/ios/` | `CinemacoreCore` package (pure Foundation) + SwiftUI app | Swift 6.4, SwiftUI, AVPlayer |
| `mobile/android/` | Jetpack Compose app + generated API client | Kotlin, Compose, Media3 |
| `desktop/` | Flutter desktop client + local Go sidecar (`desktop/VERSION`) | Flutter 3.47+, `media_kit` (`libmpv`) |
| `tools/tui/` | Terminal client (planned) | Rust |
| `web/` | Future web surface | TBD |

iOS is split into two packages because there is no iOS Simulator on Linux: a single package's `swift test` would build the SwiftUI target and fail. Splitting makes the boundary compiler-enforced, so models, signing, networking, and view models stay testable on the host. See [`docs/adr/0004`](docs/adr/0004-split-cinemacorecore-swiftpm-package.md).

## Gateway API

`contracts/openapi.yaml` is the source of truth.

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/health` | Liveness |
| `GET` | `/version` | Build version |
| `GET` | `/v1/home` | Landing rails |
| `GET` | `/v1/search?q=` | Free-text search |
| `GET` | `/v1/detail/{id}` | One title |
| `GET` | `/v1/detail/{id}/seasons` | Season/episode tree |
| `GET` | `/v1/play?subjectId=&season=&episode=` | Resolved streams + subtitles |

## Configuration

| Variable | Used by | Purpose |
|---|---|---|
| `CINEMACORE_ADDR` | server | Listen address (default `:8080`) |
| `CINEMACORE_PROVIDER` | server | `moviebox` (default), `streamhype`, or `all` |
| `CINEMACORE_HOSTS` | server | Override gateway host pool |
| `CINEMACORE_SPEC` | server | OpenAPI spec path (default `contracts/openapi.yaml`) |
| `TMDB_API_KEY` | server / clients | TMDB key for StreamHype (required for `streamhype`) |

## Releases

`VERSION` is the single source of truth for the core and mobile apps, while [`desktop/VERSION`](desktop/VERSION) tracks the desktop client mini-version (`0.0.1`). Tags are `v<version>`, and pushing a tag runs `.github/workflows/release.yml` to build and publish Android, iOS, Desktop Linux (`x64`), and Desktop Windows (`x64`) artifacts. Local release cuts are previewed first:

```bash
make release-dry-run ARGS="patch --channel rc"
make release ARGS="patch --channel rc"
```

Release artifacts land in `release/` (gitignored) with the version, build number, and commit embedded. `make release` bumps `VERSION`, prepends the generated changelog section, commits `chore(release): v<version>`, and creates the annotated tag locally; it never pushes.

See [`RELEASING.md`](RELEASING.md) for channels, build numbers, tags, and hotfixes.

## Testing

```bash
go test ./... -race
(cd mobile/ios/CinemacoreCore && swift test)
(cd mobile/android && ./gradlew :app:testDebugUnitTest)
```

Both Go (`core/sign`) and Swift load `contracts/signing-vectors.json`, including 53 `resourceVectors` cases generated from the Go reference.

## Documentation

- [`AGENTS.md`](AGENTS.md) — operating contract for all agents and harnesses.
- [`ANDROID.md`](ANDROID.md) — Android toolchain setup (JDK 17, Android CLI, SDK 37).
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — architecture and design direction.
- [`docs/BUILDING.md`](docs/BUILDING.md) — make targets for iOS (xtool/Xcode) and Android.
- [`docs/PARITY.md`](docs/PARITY.md) — iOS ⇄ Android feature parity matrix.
- [`RELEASING.md`](RELEASING.md) — versions, channels, pinning and hotfixes.
- [`docs/IOS-CI.md`](docs/IOS-CI.md) — unsigned iOS CI and the sideload notes.
- [`docs/adr/`](docs/adr/) — architecture decision records.
- [`mobile/ios/README.md`](mobile/ios/README.md) — iOS source of truth.
- [`mobile/android/README.md`](mobile/android/README.md) — Android source of truth.
- [`mobile/android/PLATFORM_NOTES.md`](mobile/android/PLATFORM_NOTES.md) — Android platform/API traps.
- [`contracts/openapi.yaml`](contracts/openapi.yaml) — wire API source of truth.

## Contributing

Read [`AGENTS.md`](AGENTS.md) first, then [`rules/00-senior-doctrine.md`](rules/00-senior-doctrine.md) and [`rules/07-git-commits.md`](rules/07-git-commits.md). Enable the commit hook once per clone:

```bash
git config core.hooksPath .githooks
```

## Known gaps

- Downloads are direct progressive files only; HLS/DASH downloads are deliberately refused.
- `core/store/library` is empty — watchlist and history live in each app's store.
- iOS uses hand-written request paths; Android uses the generated OpenAPI client for the gateway source and a hand-written client for the default built-in source.
- `Subject.kind` is inconsistent between the contract (`1`/`2`) and live responses (`"series"`).
- The Rust TUI is a placeholder, and the web surface does not exist yet.
- Broader device/OS coverage is still welcome beyond the verified iPhone and Samsung SM-G960F.

## License

Not yet specified. Third-party components keep their own licences; Apple's Developer Program License Agreement governs where the Apple SDKs may be used.
