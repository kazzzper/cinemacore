# Building

`make` is the supported entry point. Every target that produces an app embeds
the version from `VERSION` (and the current commit); nothing in app code
hardcodes a release number. Run `make help` for the short list.

```bash
make help
make check                 # validate VERSION
make tag                   # tag the current commit with VERSION
make build                 # versioned Go build + versioned debug APK
make test                  # Go race, Swift core, Android unit tests
```

Every app artifact is written to `release/`, which is gitignored. `make build`
stamps the version from `VERSION` into the generated iOS inputs and into the
Android APK, then leaves `release/Cinemacore-v<version>-debug.apk` behind.

## Build caches & fast incremental loops

Keep build caches warm across every toolchain. Never run `clean` (`./gradlew clean`, `swift package clean`, `go clean -cache`) or delete `.build/` / `~/.gradle/` as a troubleshooting step — read the first compiler error instead.

| Toolchain | Fast edit-compile loop | Full verification (end of task) | Cache & flags |
|---|---|---|---|
| **Go** (`core/`, `server/`, `cmd/`) | `go test ./core/...` (targeted pkg) | `go test ./... -race` | Reuses `GOCACHE` & `GOMODCACHE`. Avoid `-count=1` during iteration unless checking for test flakiness. |
| **Android** (`mobile/android/`) | `./gradlew :app:compileDebugKotlin` | `./gradlew :app:testDebugUnitTest :app:assembleDebug :app:lintDebug` | `org.gradle.caching`, `configuration-cache`, `parallel`, and `kotlin.incremental` are enabled in `gradle.properties`. Keep the daemon alive; **never** pass `--no-daemon`, `--rerun-tasks`, or `clean`. |
| **iOS (Core)** (`mobile/ios/CinemacoreCore/`) | `swift test --filter <TestName>` | `swift test` | Reuses `.build/` incremental SwiftPM artifacts. |
| **iOS (App)** (`mobile/ios/Cinemacore/`) | `./scripts/xtool dev build` | `make ios-xtool` / `make ios-xcode` | `xtool` reuses `.build/`; `xcodebuild` reuses `DerivedData` unless `-derivedDataPath` is wiped. |

- **Version env stability**: `APP_FULL_VERSION`, `APP_BUILD_NUMBER`, and `APP_COMMIT` are inputs to Gradle's `BuildConfig` / manifest tasks. Keeping them stable (or using raw `./gradlew` defaults during tight loops, then `make android` once at the end) maximizes `FROM-CACHE` / `UP-TO-DATE` hits.
- **Diagnostics**: Pass `--console=plain` to `./gradlew` when verifying cache hits (`FROM-CACHE` / `UP-TO-DATE`).

### Multi-agent concurrency (zero lock contention)

When multiple agents build or test in parallel (e.g., `git worktree` or `/swarm` `share`/`branch` workspaces):

- **Go**: `GOCACHE` (`~/.cache/go-build`) and `GOMODCACHE` (`~/go/pkg/mod`) are content-addressed and concurrency-safe across agents. Share them freely.
- **Android**: Share `~/.gradle/caches` across workspaces, but give each worktree its own `mobile/android/.gradle/` project lock and `app/build/`. **Never** run `./gradlew --stop` or `--no-daemon` while another agent may be building.
- **iOS (SwiftPM / xtool)**: SwiftPM locks `.build/.lock`. Two agents in the **same** directory will stall or collide on `.build/.lock`. Parallel agents MUST work in separate worktrees/copies (each with its own `.build/`) or pass `--scratch-path <agent-dir>` while sharing `--cache-path ~/.cache/swiftpm` for downloaded dependencies.

### Smart cache & memory hygiene (prune cold bloat, keep hot caches)

Never run `clean` (`./gradlew clean`, `swift package clean`, `go clean -cache`) during active work — that destroys incremental speed. Instead, prune **only** cold or orphaned bloat when disk/RAM is tight:

| Cache / Artifact | Observed Footprint | Keep Hot | Smart Pruning Rule |
|---|---|---|---|
| `~/.gradle/caches` | ~2.9 GB | Active `build-cache-1` & current deps | Let Gradle's age-based retention expire entries unused for 14+ days; check `./gradlew --status` and stop only duplicate/idle daemons if RAM is low. |
| `CinemacoreCore/.build` & `Cinemacore/.build` | ~1.3 GB | `out/`, `checkouts/`, `repositories/` | Prune `index-build/` on headless Linux/CI if unused, and remove `.build/` only inside **deleted/orphaned** worktrees. |
| `~/.cache/go-build` & `~/go/pkg/mod` | ~505 MB / 1.6 GB | Always keep | Go auto-trims `GOCACHE` by age (5 days). Never wipe `go-build` mid-iteration. |
| `cinemacore/release/` | ~99 MB | Latest 2 builds | Prune old `.apk` / `.ipa` / `.app.zip` artifacts older than 7 days. |

## Run on a device

```bash
make dev-ios ARGS="--usb"  # xtool: build, install and launch on the iPhone
make dev-android           # gradlew :app:installDebug on the attached device
```

`dev-ios` goes through `scripts/xtool`, so the on-device app reports the real
`VERSION` and commit. xtool needs a paired device (and macOS); pass `--udid`,
`--usb`, `--network` or `--all` through `ARGS`. `dev-android` uses `adb`, so
the device must be authorised and visible in `adb devices`.

## iOS with xtool

```bash
make ios-xtool ARGS="--configuration release --ipa"
make ios-ipa               # unsigned device .ipa -> release/Cinemacore-v<version>-unsigned.ipa
```

xtool does not expand `$(BUILD_SETTINGS)` in Info.plist. The committed
`Info.plist` is therefore the `0.0.0-dev` / `local` fallback, and
`scripts/xtool` swaps in a concrete plist with the real version for the build,
restoring it on exit (even on failure). Use the wrapper, not raw
`xtool dev build`, when you need the version embedded. `make ios-ipa` also
copies the result into `release/`, named from `VERSION`, so the tag travels
with the artifact on every build without extra flags.

## iOS release

```bash
make ios-xcode             # simulator build of the committed Xcode project
make ios-test              # iOS unit tests on a simulator
make ios-release           # exact CI pipeline: unsigned .ipa + simulator .app.zip
```

`make ios-release` calls `scripts/ios-build`, the same script the tag workflow
runs. The app target is committed at
`mobile/ios/Cinemacore/Cinemacore.xcodeproj`, so the script is pure
`xcodebuild`: no xtool, no project generation. It builds the device and
simulator app, writes the concrete version into the target's `Info.plist` for
the lifetime of the build, verifies `AppFullVersion`, `CFBundleVersion`,
`AppCommit` and `CFBundleShortVersionString` inside the outputs, and writes
`release/Cinemacore-v<version>-unsigned.ipa` and
`release/Cinemacore-v<version>-simulator.app.zip`. The device app is unsigned;
the simulator app is ad-hoc signed so an arm64 Mac can launch it. There is no
Apple account involved. See [`IOS-CI.md`](IOS-CI.md) for sideloading.

`Generated/` (from `make version`) is only used by the Android/web paths and by
`scripts/xtool`; the Xcode build does not read it.

## Android

```bash
make android               # debug APK -> release/Cinemacore-v<version>-debug.apk
make android-release       # release APK -> release/Cinemacore-v<version>.apk
make dev-android           # install the debug build on a device
```

`make android` and `make android-release` export `APP_FULL_VERSION`,
`APP_BUILD_NUMBER` and `APP_COMMIT` from `scripts/version`, so Gradle writes the
tag version into `versionName`, `versionCode` and `BuildConfig.GIT_COMMIT`. A raw
Gradle build stays on the `0.0.0-dev` / build `1` / `local` fallbacks.

No keystore is committed, so release APKs are signed with the debug key and stay
installable. Set `CINEMACORE_KEYSTORE`, `CINEMACORE_KEYSTORE_PASSWORD`,
`CINEMACORE_KEY_ALIAS` and `CINEMACORE_KEY_PASSWORD` to sign with a real key.

## Web

There is no web app yet. Future web build systems must inject
`__APP_VERSION__`, `__BUILD_NUMBER__` and `__APP_COMMIT__` from
`scripts/version --env`; see [`../web/README.md`](../web/README.md).

## Versions at a glance

| Build path | Version source |
|---|---|
| `make ios-xtool` / `scripts/xtool` | concrete plist generated from `VERSION` |
| `make ios-xcode` / `make ios-release` / CI | concrete plist written from `VERSION` into the app target's `Info.plist` |
| `make android` / `make android-release` / `dev-android` / CI | `APP_*` env into Gradle + `BuildConfig` |
| raw local build without make/wrapper | `0.0.0-dev`, build `0`/`1`, `local` |
