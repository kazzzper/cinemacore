---
name: remote-config-and-recovery
description: Implement and verify control-plane bootstrap, server migration, bounded lease caching, server-authoritative URL revocation, remote 406 header recovery, platform manifests, feature flags, and ad mediation.
---

# remote-config-and-recovery

End-to-end architecture for `cinemacore`'s remote control plane (`cinemacore-backend`) and media sessions (`MovieBoxSession`, `StreamHype`).

## 1. Control-Plane URL & Server Migration
- **No hardcoded seed URL** while in beta. `ControlPlaneConfig` (iOS) / `ControlPlaneStore` (Android) persists the user/dev-configured `cinemacore-backend` base URL and allows changing it at runtime.
- **Remote migration**: When `GET /v1/bootstrap` returns `urls.controlPlane` (valid HTTPS URL differing from current), validate and persist it so subsequent boots/requests target the new backend automatically.

## 2. Device Identity & Platform Separation
- Every request to `cinemacore-backend` sends:
  - `X-Platform`: `"ios"` or `"android"`
  - `X-App-Version`, `X-OS-Version`, `X-Locale`, `X-Region`
  - `X-Installation-Id` (UUID) and `X-Device-Secret` (stored in Keychain / `EncryptedSharedPreferences`, obtained once from `POST /v1/devices`).
- This ensures `cinemacore-backend` resolves separate `android` vs `ios` manifests (`provider.config`, `bootstrap`, `ui.*`) and `feature_flag_targets`.

## 3. Lease Cache vs. Server Revocation (Zero Demo Data)
- **No `DemoCatalogRepository` fallback.**
- `BootstrapLease` stores `{ gatewayHosts, urls, fetchedAt, ttlSeconds, maxStaleSeconds }`.
- **When backend is reachable**:
  - `200 OK` with non-empty `servers.gateway` -> persist lease & update `ServerDirectory`.
  - `200 OK` with empty `servers.gateway` or `revoked: true`, OR `403` / `410` / `451` -> **immediately purge** `ServerDirectory`, `BootstrapLease`, and `provider.config` from memory and disk. Show revoked/reconnect UI.
- **When backend is unreachable** (timeout / DNS / 5xx):
  - If `now - fetchedAt <= maxStaleSeconds`, restore `ServerDirectory` + `ManifestStore` + `CatalogCacheStore` with a subtle stale indicator.
  - If expired or no lease exists, show an honest offline/retry state.

## 4. Automatic `406` Header-Drift Recovery
- `MovieBoxSession` receives its `Identity` (`User-Agent`, `X-Client-Info`, `device_id`, `X-M-Version`, `X-Sign-Version`, `appid`, `extraHeaders`, `streamHeaders`, `retryOnStatus`) from `ManifestStore` (`provider.config`).
- On `HTTP 406` (or any status in `retryOnStatus`):
  1. Call `onHeaderReject(status)` once per request.
  2. Force-fetch `GET /v1/manifest/provider.config` (bypassing `If-None-Match` cache).
  3. Update `MovieBoxSession` `Identity` in-place, clear its GET cache, and retry the request **once**.

## 5. Feature Flags & Ads
- **Feature Flags**: `effective(f) = serverAvailable(f) && (localOverride(f) ?? default(f))`, persisted in `availability.json` separately from `features.json`.
- **Ads**: Check `flags["ads.enabled"] && !plan.capabilities["ads.free"]`. Use `AdDemandProvider` (`DirectAdProvider` via `POST /v1/ads/decision` + optional `ExternalSDKAdapter`), and batch telemetry (`impression`, `click`, `complete`, `skip`, `error`) to `POST /v1/ads/events`.
