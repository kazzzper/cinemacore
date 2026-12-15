---
name: cross-platform-parity
description: Ship every feature, bug fix, SDUI component, and test identically across iOS (Swift) and Android (Kotlin). Use when implementing or reviewing any client-facing change in cinemacore.
---

# cross-platform-parity

Enforces `rules/09-platform-parity.md` so iOS and Android never drift.

## 1. Workflow
1. **Shared contract first**: Sync `contracts/openapi.yaml` from `cinemacore-backend/api/openapi.yaml` via `scripts/sync-contract.sh` before touching client models.
2. **Mirror domain types & tests**:
   - `CinemacoreCore` (pure Foundation SwiftPM) <-> `mobile/android/app/.../data/` (pure Kotlin/JVM).
   - Keep identical state machines, error cases, and test vectors (`ServerDirectory`, `BootstrapLease`, `SDUIModels`, `FeatureTracker`, `MovieBoxSession` 406 recovery, `AdMediation`).
3. **Mirror UI surfaces**:
   - SwiftUI (`mobile/ios/Cinemacore/`) <-> Jetpack Compose (`mobile/android/app/.../ui/`).
   - Both must handle all 6 states: loading, empty, error, partial, success, permission/revoked.
4. **Update `docs/PARITY.md`** in the same commit as the feature.

## 2. Verification Gate (Run Both Before Done)
- **Fast incremental loop while editing** (reuse caches, never `clean` / `--no-daemon` / `--rerun-tasks`):
  - **iOS**: `cd mobile/ios/CinemacoreCore && swift test --filter <TestName>`
  - **Android**: `cd mobile/android && ./gradlew :app:compileDebugKotlin`
  - **Go**: `go test ./core/...` (without `-count=1`)
- **Final gate before `done`**:
  - **iOS**: `cd mobile/ios/CinemacoreCore && swift test` and `./scripts/xtool dev build` (or `make ios-xtool`).
  - **Android**: `cd mobile/android && ./gradlew :app:testDebugUnitTest :app:assembleDebug :app:lintDebug`.
  - **Go**: `go test ./core/... ./server/... ./cmd/cinemacore/... -race`.
