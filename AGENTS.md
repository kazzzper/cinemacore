# AGENTS.md — Cinemacore

Operating contract for **every** agent and harness (Claude Code, OpenCode, Codex, Cursor). Read this first.
Rules live in [`rules/`](rules/README.md). Work is tracked in [`tasks/`](tasks/README.md). Architecture in [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

## 0. Repository map

| Path | What | Stack |
|---|---|---|
| `core/` | Shared logic: signing, sessions, providers, catalog, cache, download | Go 1.27 (pure, no cgo) |
| `server/` `cmd/cinemacore/` | REST API — source of truth + provider gateway | Go stdlib `net/http` |
| `mobile/ios/` | iOS app | Swift 6.4 · SwiftUI · SwiftData · swift-nio |
| `mobile/android/` | Android app | Kotlin · Compose · Retrofit · Room |
| `tools/tui/` | Terminal client | Rust |
| `web/` | **Future web surface** — every web app lives here, never at the root | TBD |
| `contracts/openapi.yaml` | **Single source of truth** for the wire API | OpenAPI 3.1 |
| `rules/` | Coding + process rules (follow these) | Markdown |
| `tasks/` | Board, registry, harness-agnostic CLI | Node |

**Prime directive:** provider / signing / cache / download / history logic exists **once**, in `core/`. Surfaces are thin. `core/` imports nothing from `server/`, `mobile/`, or `tools/`.

**Web placement:** create every web front end under `web/`. Do not add root-level HTML/JS bundles or a second web root. Web builds must read `VERSION` through `scripts/version --env` and inject `__APP_VERSION__`, `__BUILD_NUMBER__`, `__APP_COMMIT__` — never a hardcoded release number.

## 1. Bootstrap (run these)

```bash
# Go core + server (works now)
go build ./... && go test ./... -race
go run ./cmd/cinemacore                      # :8080; override with CINEMACORE_ADDR=:8971

# Every surface through make (see docs/BUILDING.md)
make help
make version                                 # VERSION -> iOS Generated/*
make ios-xtool ARGS="--configuration release --ipa"
make ios-xcode                               # unsigned simulator build
make ios-release                             # exact CI: unsigned .ipa + simulator zip
make android

# Raw iOS build: use the wrapper, not raw xtool, or the version is dev fallback
scripts/xtool dev build

# Work tracking (any harness)
node tasks/bin/tasks.mjs status

# Enable repo git hooks (once per clone) — enforces Conventional Commits
git config core.hooksPath .githooks
```

Missing toolchain? `go` ✅ · `swift` ✅ (6.4.1) · `xtool` ✅. Android setup (JDK 17, Android CLI, SDK) is in [`ANDROID.md`](ANDROID.md). Build recipes live in [`docs/BUILDING.md`](docs/BUILDING.md); releases in [`RELEASING.md`](RELEASING.md).

### Build caches — never throw work away

Both toolchains (plus Go) keep their outputs between runs; a clean is the exception, not the loop. Full table in [`docs/BUILDING.md`](docs/BUILDING.md#build-caches--fast-incremental-loops).

- **Go**: `go test` caches passing package results via `GOCACHE`. Run targeted packages (`go test ./core/session/...`) while iterating, then `go test ./... -race` once at the end. Avoid `-count=1` unless verifying non-flakiness.
- **Android**: `org.gradle.caching`, the configuration cache, `kotlin.incremental`, and parallel execution are on in
  [`mobile/android/gradle.properties`](mobile/android/gradle.properties). Run `./gradlew` through the
  daemon (the Makefile does); do **not** add `--no-daemon`, `--rerun-tasks`, or `clean` unless a stale
  output is the suspected cause. Prefer the narrowest task: `:app:compileDebugKotlin` while editing,
  then `:app:testDebugUnitTest :app:assembleDebug :app:lintDebug` once at the end.
- **iOS**: `CinemacoreCore` (`swift test --filter ...`) and `xtool` reuse `.build` automatically; `xcodebuild` reuses `DerivedData`. Keep using `./scripts/xtool dev build` for UI
  checks; it reuses the SwiftPM cache and the versioned Info.plist wrapper. Never delete `.build` or run `swift package clean` to
  "fix" a failure — read the first error instead.
- CI keeps `~/.gradle` and `.build` cached; local runs should mirror that. Report the cache state when
  a timing claim matters (`--console=plain` prints whether tasks were `FROM-CACHE`).
- **Multi-agent builds**: Go (`GOCACHE`/`GOMODCACHE`) and `~/.gradle/caches` are safe to share across parallel agents. SwiftPM locks `.build/.lock`, so parallel iOS agents must use separate worktrees (or `--scratch-path` per agent) and never run `./gradlew --stop` or `clean` while peers are active.
- **Smart memory/disk hygiene**: Never wipe hot caches (`~/.gradle/caches`, `.build/out`, `GOCACHE`). Only prune cold bloat (`release/` artifacts > 7d, unused `index-build/` on headless Linux, orphaned worktree `.build/`s, or duplicate idle Gradle daemons via `./gradlew --status`).

## 2. Agent + harness workflow (required)

Every agent registers and tracks its own work. Never edit `tasks/registry.json` by hand.

```bash
node tasks/bin/tasks.mjs register --agent <name> --harness <claude-code|opencode|codex|cursor>
node tasks/bin/tasks.mjs claim T-001
node tasks/bin/tasks.mjs update T-001 -m "signing golden vectors green"
node tasks/bin/tasks.mjs done T-001
node tasks/bin/tasks.mjs board            # regenerate BOARD.md
```

- Register **before** claiming. One owner per task.
- Update on every meaningful step. `done` requires the DoD (§5).
- Cross-harness handoff: leave state in `tasks/progress/<agent>.md`, not in your head.
- **Parity:** a feature lands on iOS *and* Android. When one ships first, register the counterpart
  task and update [`docs/PARITY.md`](docs/PARITY.md) in the same session — see
  [`rules/09-platform-parity.md`](rules/09-platform-parity.md).

### Versioning and the changelog (never hand-edit)

- [`VERSION`](VERSION) is canonical and only `scripts/release` writes it. `make check` validates the
  format; tags are `v<version>` and must match, or CI refuses the release.
- An increment is *recorded once*, by `make release ARGS="patch --channel beta"`
  ([`scripts/release`](scripts/release)): it bumps `VERSION`, prepends the section generated from the
  Conventional Commits since the last reachable tag, commits `chore(release): vX.Y.Z[-channel.N]`,
  and creates the annotated tag locally. It never pushes.
- `CHANGELOG.md` is generated output. Never edit it by hand — fix the commit message instead.
  `feat`/`fix`/`perf`/`refactor`/`docs`/`build`/`ci`/`test`/`style` and their scopes are what the
  changelog stores; `chore(tasks)` and `chore(release)` are hidden. `!` or a `BREAKING CHANGE:`
  footer creates the breaking-note section.
- Preview before bumping: `make changelog` prints what the next section would record, and
  `make release-dry-run ARGS="patch --channel beta"` shows the version, tag, build number and
  changelog preview without writing anything.
- Install the current build on a connected iPhone with `make dev-ios ARGS="--usb"` (build only:
  `make ios-xtool`; unsigned `.ipa`: `make ios-ipa`). Record the installed version and commit in
  `tasks/progress/<agent>.md`. Full scheme and artifact rules: [`RELEASING.md`](RELEASING.md).

## 3. Rules (follow or the change is rejected)

| File | Domain |
|---|---|
| [`rules/00-senior-doctrine.md`](rules/00-senior-doctrine.md) | **King rule** — minimal diffs, no loss |
| [`rules/01-go.md`](rules/01-go.md) | Go |
| [`rules/02-kotlin-android.md`](rules/02-kotlin-android.md) | Kotlin / Compose |
| [`rules/03-swift-ios.md`](rules/03-swift-ios.md) | Swift / SwiftUI |
| [`rules/04-rust-tui.md`](rules/04-rust-tui.md) | Rust TUI |
| [`rules/05-api-contract.md`](rules/05-api-contract.md) | Contract-first API |
| [`rules/06-testing.md`](rules/06-testing.md) | Tests, golden vectors |
| [`rules/07-git-commits.md`](rules/07-git-commits.md) | Conventional Commits (**enforced by hook**) |
| [`rules/08-comments.md`](rules/08-comments.md) | Comments: the *why*, never the *what* |
| [`rules/09-platform-parity.md`](rules/09-platform-parity.md) | iOS ⇄ Android parity — one feature, two surfaces |
| [`rules/10-mobile-performance-stability.md`](rules/10-mobile-performance-stability.md) | Mobile performance, caching, leases & SDUI safety |
| [`rules/11-responsive-adaptive-usability.md`](rules/11-responsive-adaptive-usability.md) | Responsive/adaptive layouts, Dynamic Type & usability |

Provenance for every rule: [`rules/sources.md`](rules/sources.md).

## 3.1 Agent Skills (`.agents/skills/`)

Read the relevant `SKILL.md` before implementing UI, SDUI, remote config, or performance-critical mobile work:
- [`design-research`](.agents/skills/design-research/SKILL.md) — evidence-based UI/UX decisions before coding
- [`design-review`](.agents/skills/design-review/SKILL.md) — post-implementation visual & accessibility audit
- [`sdui-mobile-builder`](.agents/skills/sdui-mobile-builder/SKILL.md) — SDUI v1 schema, validation, iOS/Android renderers & `native` escape hatches
- [`mobile-performance-stability`](.agents/skills/mobile-performance-stability/SKILL.md) — cold start, 60/120fps rendering, bounded caches & lifecycle hygiene
- [`remote-config-and-recovery`](.agents/skills/remote-config-and-recovery/SKILL.md) — bootstrap, server migration, lease revocation, 406 recovery, flags & ads
- [`cross-platform-parity`](.agents/skills/cross-platform-parity/SKILL.md) — simultaneous iOS + Android delivery & verification

## 4. Style in one breath

Smallest correct change. **One-line fix beats a 100-line rewrite.** Code over prose. No dead code, no
filler comments, no speculative abstraction. **Comment the *why*, never the *what*** — see
[`rules/08-comments.md`](rules/08-comments.md). **No loss** — behaviour, types, tests, and error paths
preserved; shorter never means fewer cases handled.

## 5. Definition of done

1. Builds (`go build ./...`, app target compiles).
2. Tests green, including the signing **golden vectors** (`core/sign`).
3. Contract updated + clients regenerated if the wire API changed.
4. `tasks` updated (`done`).
5. Diff reviewed against `rules/00-senior-doctrine.md`.
6. Commit follows [Conventional Commits](rules/07-git-commits.md) — enforced by `.githooks/commit-msg`.

## 6. Guardrails

- Never hand-roll HTTP. Use stdlib/`swift-nio`/Ktor.
- Never write narration comments — comment the *why* (`rules/08-comments.md`).
- Never bypass the `commit-msg` hook with `--no-verify`.
- Never commit secrets, tokens, or `release-key.jks`.
- Never edit generated code (`*.gen.go`, generated clients, `mobile/ios/Cinemacore/Generated/`) by hand.
- Never hardcode an app version; inject it from `VERSION`/the tag (see `RELEASING.md`).
- Never weaken the signing contract; `core/sign` is versioned and frozen.
- Keep the reverse-engineered signing constant isolated in `core/sign` only.
