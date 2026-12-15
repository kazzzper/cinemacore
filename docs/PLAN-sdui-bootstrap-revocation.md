# Plan — Full SDUI Migration, Lease-Cached Bootstrap, Server Revocation, 406 Recovery, Ads & Feature Flags

Status: **approved, ready for execution.**
Scope: `cinemacore/core/`, `cinemacore/server/`, `cinemacore/mobile/ios/`, `cinemacore/mobile/android/`, `cinemacore/contracts/`, `cinemacore-backend/`.

---

## 1. Goal Description

Re-architect `cinemacore` (`mobile/ios`, `mobile/android`, and shared Go `core/`/`server/`) and extend `cinemacore-backend` for full remote control, expert-level offline resilience, and complete Server-Driven UI (SDUI):

1. **No Hardcoded Seed URL & Changeable Control-Plane Server**:
   - Ship **no** hardcoded production seed URL while the backend is in beta. The `cinemacore-backend` control-plane URL is stored in `ControlPlaneStore` (Android) / `ControlPlaneConfig` (iOS), editable at runtime (onboarding prompt or Settings/Server switcher), and supports **remote server migration** (`urls.controlPlane` in `GET /v1/bootstrap`) so backend domains can be rotated remotely.
2. **Bounded Lease Cache & Server-Authoritative URL Revocation (Zero Demo Data)**:
   - Remove `DemoCatalogRepository` fallback completely.
   - Replace it with a **Lease-Based Cache** (`BootstrapLease` + `CatalogCacheStore`) with `fetchedAt`, `ttlSeconds` (soft refresh), and `maxStaleSeconds` (offline grace window, e.g., 24 h).
   - **Reachable Backend = Authoritative**: If `cinemacore-backend` returns empty `servers.gateway`, `revoked: true`, or `403`/`410`/`451`, the client **immediately purges** all cached gateway hosts, URLs, and `provider.config` from memory and disk.
   - **Unreachable Backend = Bounded Grace**: If the backend is unreachable (timeout/DNS/5xx), the client serves last-known-good cached `servers.gateway`, `provider.config`, `ui.*` screens, and catalog data *until* `maxStaleSeconds` expires, then shows an honest offline/reconnect state.
3. **Full-App SDUI Migration**:
   - Migrate **every screen** (`Home`, `Search`, `Discover`, `Detail`, `Library`, `Downloads`, `Manage`, `Settings`, `Splash`) to `cinemacore-backend`'s SDUI v1 engine (`GET /v1/ui/{screen}`), using `native` escape hatches only for latency-critical or OS-bound surfaces (`videoSurface`, `downloadQueue`, `sourcePicker`, `serverSetup`, `adSlot`).
4. **Remote Server/Header Updates & Automatic 406 Recovery**:
   - Serve MovieBox/StreamHype fetch headers (`X-Client-Info`, `device_id`, `User-Agent`, `X-M-Version`, `X-Sign-Version`, `appid`, `streamHeaders`, `retryOnStatus`) via a platform-aware `provider.config` manifest in `cinemacore-backend`.
   - On `HTTP 406` (or any configured status), `MovieBoxSession` force-refreshes `provider.config`, updates `Identity` in-place, clears its GET cache, and retries once automatically.
5. **Separate Device Manifests, Feature Flags, & Protocol-Driven Ad Mediation**:
   - Both Android (`X-Platform: android`) and iOS (`X-Platform: ios`) resolve independent manifests and `feature_flag_targets` overrides.
   - Integrate all 30 feature flags with `effective = serverAvailable && (localOverride ?? default)`.
   - Implement a protocol-driven `AdDemandProvider` mediation layer supporting direct/house creatives from `POST /v1/ads/decision` out of the box plus pluggable external SDK adapters (AdMob/AppLovin) behind capability hooks.

---

## 2. Architecture & State Machine

```mermaid
flowchart TD
    Boot["Launch / Foreground"] --> CheckURL{"Control-Plane URL Configured?"}
    CheckURL -->|No| Onboarding["Native Server Setup / Settings Sheet"]
    CheckURL -->|Yes| FetchBoot["GET /v1/bootstrap (3s timeout)"]

    FetchBoot -->|"200 OK (with servers.gateway)"| SaveLease["Persist BootstrapLease + Update ServerDirectory + Check urls.controlPlane"]
    FetchBoot -->|"200 OK (empty gateway / revoked:true) OR 403/410/451"| Purge["PURGE all cached hosts, URLs & provider.config -> Show Revoked/Reconnect UI"]
    FetchBoot -->|"Network Error / Timeout / 5xx"| CheckLease{"Cached Lease within maxStaleSeconds?"}

    CheckLease -->|Yes| UseCache["Restore ServerDirectory + ManifestStore + availability.json (Stale Banner)"]
    CheckLease -->|No / Expired| Offline["Show Honest Offline / Retry UI (No Demo Data)"]

    SaveLease --> RunApp["Render Full-App SDUI + MovieBoxSession"]
    UseCache --> RunApp
    RunApp -.->|"MovieBox HTTP 406"| RefreshCfg["Force-refresh GET /v1/manifest/provider.config -> Update Identity -> Retry Once"]
```

---

## 3. Component Breakdown

### Component 1: Contract Sync, Device Identity, & Changeable Control-Plane Server
- **`scripts/sync-contract.sh` & `contracts/openapi.yaml`**: Sync the full 47+ route spec from `../cinemacore-backend/api/openapi.yaml` and regenerate Android Retrofit clients via `mobile/android/openapi/generate.sh`.
- **`ControlPlaneConfig.swift` (iOS) / `ControlPlaneStore.kt` (Android)**: Nullable runtime-changeable `controlPlaneURL` (no hardcoded seed URL), validated on user input and updated automatically when `GET /v1/bootstrap` returns `urls.controlPlane`.
- **`Installation.swift` (iOS) / `InstallationStore.kt` (Android)**: Persist `installationId` (UUID) and `deviceSecret` (iOS Keychain / Android `EncryptedSharedPreferences`). Attach `X-Installation-Id`, `X-Device-Secret`, `X-Platform` (`ios`/`android`), `X-App-Version`, `X-OS-Version`, `X-Locale`, `X-Region` to every control-plane request; register via `POST /v1/devices`.

### Component 2: `cinemacore-backend` — `provider.config` Manifest, Revocation Signal, & Migration Field
- **`internal/service/manifests/validate.go`**: Add `IsProviderConfigKey` (`provider.config`) and `ValidateProviderConfig` supporting `moviebox` (`userAgent`, `appId`, `region`, `lang`, `os`, `appVersion`, `signVersion`, `playMode`, `referer`, `accept`, `contentType`, `clientInfo`, `extraHeaders`, `streamHeaders`, `retryOnStatus`) and `streamhype`.
- **`internal/transport/httpapi/dto_system.go` & `system.go`**: Add `leaseTtlSeconds`, `maxStaleSeconds`, `revoked`, and `urls.controlPlane` to `BootstrapResponse`.
- **`internal/transport/httpapi/ads.go` & `api/components.yaml`**: Extend `AdsDecision` with optional `creative` (`id`, `format`, `imageUrl`, `videoUrl`, `clickUrl`, `title`, `cta`, `width`, `height`).
- **`migrations/0010_provider_and_device_manifests.sql`**: Seed separate `android` and `ios` published manifests for `provider.config` and initial `ui.*` screens.

### Component 3: Lease-Cached `ServerDirectory`, Revocation, & 406 Header Recovery
- **`ServerDirectory.swift` / `ServerDirectory.kt`**: Manage `BootstrapLease` (`gatewayHosts`, `urls`, `fetchedAt`, `ttlSeconds`, `maxStaleSeconds`, `revoked`). Purge on revocation/403/410/451; serve bounded stale cache on unreachable backend.
- **`MovieBoxSession.swift` / `MovieBoxSession.kt`**: Remove `defaultHosts`. Inject `ProviderIdentity` from `ManifestStore` (`provider.config`). On `HTTP 406` (or `retryOnStatus`), force-refresh `provider.config`, update `Identity` in-place, clear GET cache, and retry once.
- **`CatalogResolver.swift` / `CatalogResolver.kt`**: Remove `DemoCatalogRepository` fallback. Add `CatalogCacheStore` for bounded offline catalog reads.
- **`core/session/session.go` & `cmd/cinemacore/main.go`**: Add `UpdateConfig(cfg Config)`, `ExtraHeaders`, and optional `CINEMACORE_BACKEND_URL` 406 refresh.

### Component 4: Full-App SDUI Migration & Separate Device Manifests
- **`ManifestStore.swift` / `ManifestStore.kt`**: Fetch `GET /v1/manifest/{key}` and `GET /v1/ui/{screen}` with `X-Platform` and `If-None-Match` (`ETag`), respecting `maxStaleSeconds` and revocation purges.
- **`SDUIModels.swift` / `SDUIModels.kt`**: Decode and validate SDUI v1 (`schemaVersion: 1`, depth <= 8, nodes <= 300, 17 node types, 7 action verbs, `urls`, `strings`, `minAppVersion`, `requiresPlan`, `fallback`).
- **`SDUIRenderer.swift` / `SDUIRenderer.kt`**: Render all 17 node types and handle all 7 action verbs across every screen (`Home`, `Search`, `Discover`, `Detail`, `Library`, `Downloads`, `Manage`, `Settings`, `Splash`) with `native` escape hatches for `videoSurface`, `downloadQueue`, `sourcePicker`, `serverSetup`, and `adSlot`. Block styling follows [`DESIGN-REVAMP.md`](DESIGN-REVAMP.md) (Hero Billboard, Top 10 stroke-numeral rail, 16:9 Continue Watching, Apple TV+ Editorial Spotlight, Prime Video X-Ray & Rich Episode Cards, and Editorial Empty States).

### Component 5: Feature Flags & Protocol-Driven Ad Mediation (Android & iOS)
- **`FeatureTracking.swift` / `FeatureTracker.kt`**: Persist `RemoteAvailability` (`availability.json`) from `/v1/bootstrap`, enforcing `effective(f) = serverAvailable(f) && (localOverride(f) ?? default(f))`.
- **`AdMediation.swift` / `AdMediation.kt` & `AdSlotView.swift` / `AdSlotView.kt`**: `AdDemandProvider` mediation (`DirectAdProvider` via `/v1/ads/decision` + pluggable `ExternalSDKAdapter` hook), `AdManager` gating (`ads.enabled` & `!plan.capabilities["ads.free"]`) + `/v1/ads/events` batching, and `AdSlotView` for `home.banner`, `search.inline`, and `player.preroll`.

---

## 4. Verification Plan
- **Backend**: `go test ./internal/service/manifests/... ./internal/transport/httpapi/...`
- **Go Core**: `go test ./core/... ./server/... ./cmd/cinemacore/...`
- **iOS**: `swift test` in `mobile/ios/CinemacoreCore` and `scripts/xtool dev build`
- **Android**: `./gradlew testDebugUnitTest assembleDebug` in `mobile/android`
- **Manual**: Verify no-seed-URL onboarding, separate `android`/`ios` `POST /v1/devices` registration, offline lease grace without demo data, instant purge on `revoked: true`, automatic `406` recovery via `provider.config`, and `urls.controlPlane` migration.
