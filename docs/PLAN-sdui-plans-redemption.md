# Plan — server-driven UI, feature-flag integration, plans and code redemption

Status: **server implemented, device-facing work open.** The backend half of
phases 0–4 exists in `cinemacore-backend`; see §9 for exactly what shipped and
what deviates. Nothing in `mobile/ios` or `mobile/android` has been changed.
Scope: `mobile/ios`, `mobile/android`, `cinemacore-backend`.
Written 2026-11-21 after reading both clients and the backend.

---

## 0. What the code actually does today

Facts gathered from source, not from the READMEs. Every phase below depends on them.

| Area | iOS | Android |
|---|---|---|
| Feature registry | `CinemacoreCore/FeatureTracking.swift` — 30 `Feature` cases, `Feature.Category`, `isEnabledByDefault`, local `features.json` | `data/FeatureTracker.kt` — the same 30 cases, `features.json`, `Mutex` |
| Registry network path | **none** — the type's doc comment says so explicitly | **none** |
| Installation id | **none anywhere** | **none anywhere** |
| `/v1/bootstrap`, `/v1/flags`, `/v1/manifest` | never called | never called |
| Wire client | `APIClient.swift`, hand-written paths (`/v1/home`, `/v1/search`, `/v1/detail/…`, `/v1/play`) | generated Retrofit from `contracts/openapi.yaml` |
| App contract | n/a | `contracts/openapi.yaml` — **8 paths**, no bootstrap/flags/devices/manifests |
| Backend contract | `cinemacore-backend/api/openapi.yaml` — **47 paths**, generated from `routes_*.go` | same |
| Auth / sign-in UI | none | none |
| Plans / paywall / redeem | none | none |
| Source default | `builtIn` (provider direct, no gateway) | `BUILT_IN` |

Backend pieces that already exist and should be *used*, not rebuilt:

- `feature_flags` (key, description, enabled, rollout 0–100) + in-process snapshot with pgnotify invalidation (`internal/service/flags`).
- `manifests` (key, version, status draft/published/archived, payload jsonb ≤256 KiB, checksum, ETag) + `POST /admin/v1/manifests` and `/{key}/publish` (`internal/service/manifests`).
- Seed `bootstrap` manifest v1: `{schemaVersion, theme, deeplinks, rails}` — an SDUI envelope nobody renders yet.
- `devices` with unique `installation_id`, per-device secret (hashed, returned once), platform/app-version metadata.
- OTP auth, `/v1/me`, sessions, `audit_log`, namespaced rate limiters (`ip`, `device`, `user`, `auth`, …).

Two consequences that shape everything:

1. **The app-side contract is a stale 8-route subset.** Until it is regenerated from the backend, neither the Android generated client nor a generated iOS client can call bootstrap/flags/devices. This is Phase 0 and it is not optional.
2. **The default source never contacts the backend.** Flags, SDUI and entitlements therefore need a stated rule for "no gateway configured" (see §1.3).

---

## 1. Foundations

### 1.1 One contract

`cinemacore-backend/api/openapi.yaml` is the source of truth; it is generated from `routes_*.go` and guarded by a byte-drift test and a YAML-parse test.

- Add `cinemacore/scripts/sync-contract.sh`: copy the backend spec to `contracts/openapi.yaml`, fail if the generator has not been re-run.
- Point `mobile/android/openapi/generate.sh` at the synced file (it already reads `contracts/openapi.yaml`).
- CI: run the sync, regenerate, fail on `git diff --exit-code`. A path appearing in the backend and not in the app is then a build error, not a runtime 404 discovered on a device.
- iOS: keep `APIClient` hand-written for this work, but route every new path through one `Endpoints` enum in `CinemacoreCore` so the literals live in one place until generated clients land.

**Acceptance:** app contract path count equals backend path count; `grep /v1/bootstrap contracts/openapi.yaml` matches; Android `assembleDebug` succeeds with regenerated `data/api`.

### 1.2 Installation identity (prerequisite for flags, redemption, bootstrap)

- iOS: `CinemacoreCore/Installation.swift`
  - `installationID`: UUID string, generated once, `UserDefaults`-backed.
  - Device secret: **Keychain**, not `UserDefaults` (it authorises device mutations).
  - `APIClient` gains `defaultHeaders`: `X-Installation-Id`, `X-Platform`, `X-App-Version`, `X-OS-Version`, `X-Locale`, `X-Region`, `X-Device-Secret` when present.
- Android: `data/InstallationStore.kt` built on the existing `JsonStateStore` + an OkHttp `Interceptor` in `AppContainer` that adds the same headers.
- Call `POST /v1/devices` on first launch and when `appVersion` changes; store `deviceSecret` from the 201 exactly once (the service returns it only on creation).
- Backend already validates: `installationId` 8–128 chars, platform enum, secret hashed with `secure.HashToken`.

**Acceptance:** a fresh install shows an `installationId` in the Lab screen, sends it on `/v1/home`, and `select installation_id from devices` has one row per install; uninstall/reinstall produces a second row (documented, see §4.4).

### 1.3 When there is no gateway

The default source is provider-direct. Rule:

- Config surfaces (`/v1/bootstrap`, `/v1/ui/*`, `/v1/entitlements`, `/v1/redeem`) are attempted **only** when `effectiveGatewayUrl` answers `/healthz`.
- If it does not answer within the existing 4 s probe, the app uses: bundled default flags, bundled default layouts, `plan = standard`, and records `FeatureEvent.failed` with `detail = "control-plane offline"`.
- Never invent "enabled" for a feature or a screen the server never sent: fall back to the bundled document, which is versioned in the binary and reviewed like UI.

This keeps the built-in source honest (works with no server) while making the backend authoritative whenever it is present.

---

## 2. Feature flags — integrate the 30 existing features

### 2.1 Two axes, one rule

| Axis | Owner | Meaning |
|---|---|---|
| **Availability** | server (`feature_flags`) | may this build offer the feature at all? |
| **Preference** | device (`features.json`) | has this user hidden something available? |

```
effective(feature) = serverAvailable(feature) && (localOverride(feature) ?? default(feature))
```

A local toggle can never turn on what the server disabled. This is the single line the whole phase exists to enforce, and it is one function with one test table.

### 2.2 Key mapping

One flag per `Feature` case, stable, prefixed: `feature.playback`, `feature.offline_playback`, `feature.background_downloads`, `feature.picture_in_picture`, `feature.airplay`, `feature.chromecast`, … (30 keys, generated from the enum so iOS and Android cannot drift).

- Migration `0005_features_and_plans.sql` seeds all 30 with `enabled = true, rollout = 100`, so **day-one behaviour is byte-identical** and the flags are then usable as kill switches.
- Extend `flags.clientVisible` with the 30 keys. Keep the existing 7.
- `chromecast` stays seeded `false` — it is the one feature both registries already ship off.

### 2.3 Transport

`/v1/bootstrap` already returns `flags` evaluated for the installation. Add `features` as a *derived* map (`feature.*` keys, prefix stripped) so the client does not string-slice, and add `flagsFetchedAt` + `ttlSeconds` (default 300) for cache age.

Client work:

- `RemoteAvailability` value type: `[Feature: Bool]` + `fetchedAt`, persisted beside `features.json` (new `availability.json`, separate file so a corrupt remote blob cannot destroy local overrides — the same failure-hygiene the tracker already applies per key).
- `FeatureTracker.isEnabled(_:)` takes the remote map (argument, not a stored singleton) so `swift test` and JVM tests stay pure.
- Bootstrap failure/staleness: keep last-known-good; if none, use registry defaults (today's behaviour).
- Report: the existing `FeatureReport` gains a `server` column so "off because the server said so" is distinguishable from "off by user" — this is what the tracker was built to answer.

**Acceptance:** flipping `feature.picture_in_picture` to `enabled=false` via `PATCH /admin/v1/flags/{key}` removes PiP from the player and shows it disabled (not hidden-and-silently-broken) on the next bootstrap, with the local override preserved; both test suites stay green.

---

## 3. Server-driven UI ("UI builder"), URLs from the server

### 3.1 Principle

The server describes **composition**; the client owns **rendering**. The client never hardcodes a host, endpoint or asset base — the payload carries a `urls` map and components reference logical keys into it.

### 3.2 Storage: reuse manifests, add a validator

Documents live in the existing `manifests` table under `ui.<screen>` (`ui.home`, `ui.settings`, `ui.discover`, …). This buys versioning, draft/publish, checksum, ETag, pgnotify refresh and the admin create/publish endpoints for free.

New in `internal/service/manifests` (or a sibling `internal/service/uidocs`): `Validate(key, payload)` run on `Create` for any `ui.` key:

- `schemaVersion` integer ≤ server-supported.
- closed component registry (below); unknown `type` at publish time is a **publish error**, not a client surprise.
- depth ≤ 8, nodes ≤ 300, string length ≤ 2000, list length ≤ 50.
- every `url` reference resolves: either `{"url": "<key>"}` where `<key>` ∈ payload `urls`, or an absolute URL whose origin ∈ `urls`.
- actions limited to the allowlisted verbs; `navigate` targets validated against known routes.

### 3.3 Payload shape

```json
{
  "schemaVersion": 1,
  "screen": "settings",
  "minAppVersion": "1.4.0",
  "ttlSeconds": 900,
  "urls": {
    "imageBase": "https://image.tmdb.org/t/p/",
    "support": "https://cinemacore.app/support",
    "webBase": "https://cinemacore.app",
    "deeplinkScheme": "cinemacore",
    "deeplinkHost": "cinemacore.app"
  },
  "fallback": "skip",
  "root": {
    "type": "column",
    "children": [
      { "type": "text", "style": "title", "valueKey": "settings.title" },
      { "type": "image", "src": { "url": "imageBase", "path": "/w342/abc.jpg" }, "aspect": "2:3" },
      { "type": "button", "labelKey": "settings.redeem", "action": { "verb": "navigate", "screen": "redeem" } },
      { "type": "native", "name": "sourcePicker" }
    ]
  }
}
```

Rules that matter:

- **Every string is a key or a literal the server owns.** Copy comes from the payload (`value`/`valueKey` resolved against a `strings` map in the same payload) so no new copy requires an app release — while staying off an open-ended template language.
- `native` is the escape hatch: a closed list of names (`player`, `downloads`, `homeFeed`, `sourcePicker`) that existing screens register. This is how the player stays native (research is unambiguous: SDUI is for composition, not for gesture-heavy or latency-critical surfaces).

### 3.4 Component registry v1 (closed)

| Group | Types |
|---|---|
| Layout | `column`, `row`, `grid`, `spacer`, `divider` |
| Content | `text`, `image`, `badge`, `icon` |
| Composite | `rail`, `poster`, `card`, `button`, `toggle`, `field`, `banner` |
| Escape | `native` |

Actions: `navigate | openUrl | play | setSetting | redeem | refresh | dismiss`. `openUrl` only through the `urls` map + `http/https/cinemacore` schemes. No JavaScript, no expressions, no remote code — this payload is data and must be reviewable as data.

### 3.5 Endpoint

```
GET /v1/ui/{screen}          → 200 payload | 304 (If-None-Match) | 404 unknown screen
GET /v1/bootstrap            → existing flags + urls + ui index {screen: {version, etag, minAppVersion}}
```

Both `no-store` (they already are, via `respond.go`) with ETag for conditional revalidation. `screen` validated against `^[a-z][a-z0-9._-]{0,63}$`.

### 3.6 Client renderers

- iOS: `CinemacoreCore/SDUIModels.swift` (decode + validate, no SwiftUI) and `Cinemacore/Components/SDUIRenderer.swift` (registry of `type → View`), `SDUIActionDispatcher.swift`.
- Android: `data/sdui/SDUIModels.kt` + `ui/sdui/SDUIRenderer.kt`, `SDUIActionBus.kt`, wired into `AppRoot.kt`'s `when (selectedTab)` — a tab renders a server layout when one is available and valid, otherwise the existing composable.
- Unknown `type` or `schemaVersion` newer than the build: apply `fallback` (`skip` default; `update_required` renders a native "update the app" screen). Never crash, never render a blank tab.
- Data binding is deliberately absent in v1: `rail` composes catalog data the client already fetches through `CatalogRepository` (`{"type":"rail","source":"home","railId":…}`), so layout and business data stay separate and the offline path keeps working.
- Cache: bundled default for `home` + `settings` in the binary; last-good JSON per screen with `fetchedAt`; render cache first, refresh in background.

### 3.7 Order of adoption

1. **Settings** (low risk, composition-heavy, the research's recommended starting point) — including the plan card and "Redeem code" entry point from §4/§5.
2. **Discover** (new tab, server-only content) — proves a *new* surface can ship without an app release.
3. **Home rails** — highest value, highest risk; only after 1–2 are stable, because a broken home is a dead app.

The player, downloads and detail stay native. Not negotiable in this plan.

### 3.8 Authoring

V1 authoring is JSON through the existing admin manifest endpoints plus:

- `POST /admin/v1/manifests/validate` (dry-run the validator, return node-level errors).
- `GET /admin/v1/ui/screens` (screens, versions, status, last publish).

A visual drag-and-drop builder is a later, separate piece of work: a JSON editor with validation and a device preview earns more than a canvas that can only emit the same JSON. Explicitly out of scope here.

---

## 4. Plans: standard and premium

### 4.1 Model

```sql
plans            (key pk, name, rank int)                    -- 'standard' rank 0, 'premium' rank 10
plan_capabilities(plan_key fk, capability text, value jsonb, pk (plan_key, capability))
entitlements     (id, device_id, user_id, plan_key, source, granted_at, expires_at, revoked_at, code_id)
```

Capabilities are **data**, not a Go enum, so the premium matrix can change without a deploy. Proposed vocabulary: `downloads.offline`, `downloads.background`, `playback.max_height`, `ads.free`, `devices.max`, `subtitles.community`, `playback.offline_hours`.

### 4.2 Resolution and expiry

- Effective plan = highest-`rank` entitlement with `revoked_at is null and (expires_at is null or expires_at > now())`; otherwise `standard`.
- Resolved **at request time**. No cron is needed for correctness — "cancel features on expiry" is a property of the query, not of a job. A nightly job is for reporting and the D-3 reminder only.
- Responses that carry it: `/v1/bootstrap` (`plan`, `capabilities`, `expiresAt`, `serverTime`) and `/v1/entitlements`. The client compares against `serverTime` offset (bootstrap already returns `serverTime`) so a wrong device clock cannot extend a plan.
- Client: `Plan` + `Capabilities` in Core/domain, persisted with `expiresAt`; a local timer turns premium off at expiry even with no network, and foreground/launch re-syncs.

### 4.3 Proposed matrix — **decision needed**

Default proposal (chosen so nothing that works today regresses):

| Capability | standard | premium |
|---|---|---|
| Everything currently shipped (playback, search, watchlist, history, provider subtitles, PiP, AirPlay, edge gestures, all sources) | ✅ | ✅ |
| Offline downloads (`downloads.offline`, existing queue) | ✅ | ✅ |
| Background downloads | ✅ | ✅ |
| 4K/HDR rungs in `/v1/play` | ❌ | ✅ |
| Ad-free (`ads.free`; `ads.enabled` is `false` today) | ❌ | ✅ |
| Simultaneous devices (`devices.max`) | 1 | 3 |

The alternative — moving downloads behind premium — is the obvious commercial choice and the obvious support-burden risk because downloads exist today for free. Flagged as the one product decision this plan cannot make.

### 4.4 Enforcement, stated honestly

This backend does **not** serve media; the app downloads provider URLs directly. So:

- **Enforced server-side:** which qualities `/v1/play` returns, ads on/off, SDUI nodes marked `requiresPlan`, manifest access, `/v1/entitlements` truth.
- **Enforced client-side only:** the local download queue, PiP, gesture toggles. A modified client can bypass these. Document it; do not pretend otherwise.
- When user accounts arrive, entitlements also bind to `user_id`, so premium follows the person across devices; device-bound entitlements (from a code redeemed before sign-in) can be promoted on first login.

### 4.5 UI

One `PlanScreen` (iOS `Screens/PlanScreen.swift`, Android `ui/plans/PlanScreen.kt`) reachable from Settings: current plan, expiry date, capability list, "Redeem code" field, and a disabled "Upgrade" placeholder until a store integration exists (out of scope — no IAP in this plan).

---

## 5. Code redemption, bound to the installation

### 5.1 Code format

- Crockford Base32 alphabet `0123456789ABCDEFGHJKMNPQRSTVWXYZ` (no I, L, O, U), **20 characters = 100 bits**, displayed `XXXX-XXXX-XXXX-XXXX-XXXX`.
- Why 100 bits: the security question for a code is guessability. At 100 bits, an attacker guessing at 10⁶/s needs ~10¹⁴ years. The realistic threat is a *leaked* code, which length does not fix — binding, single use and revocation do.
- Input normalisation: uppercase, strip `-`, space, and map `O→0`, `I/L→1` on input only. Same normalisation on create and redeem.
- Storage: `HMAC-SHA256(normalised_code, REDEEM_CODE_SECRET)` in `code_hash bytea unique`. Plaintext is never stored; the admin response is the only time a code is readable. This mirrors the existing `secure.HashToken` reasoning for refresh tokens (high-entropy random token, not a password → no bcrypt/KDF cost).
- `code_prefix` (first 4 chars) stored separately for support conversations and admin listing, never enough to reconstruct a code.

### 5.2 Tables (migration `0006_redemption.sql`)

```sql
redemption_codes(
  id bigint pk, code_hash bytea not null unique, code_prefix text not null,
  plan_key text not null references plans(key), duration_seconds bigint not null,
  max_redemptions int not null default 1, redeemed_count int not null default 0,
  valid_from timestamptz not null default now(), valid_until timestamptz,
  revoked_at timestamptz, note text, created_by text not null, created_at timestamptz not null default now()
);
redemptions(
  id bigint pk, code_id bigint not null references redemption_codes(id),
  device_id bigint references devices(id), user_id bigint references users(id),
  installation_id text not null, entitlement_id bigint references entitlements(id),
  redeemed_at timestamptz not null default now(), request_ip_hash text,
  unique (code_id, device_id)
);
```

`valid_until` is the **code's** validity (how long the admin lets the code be redeemed); `duration_seconds` is the **plan's** length once redeemed. Both are needed and conflating them is the classic bug in this feature.

### 5.3 API

```
POST /v1/redeem          AuthOptional + X-Installation-Id + X-Device-Secret
  { "code": "XXXX-XXXX-XXXX-XXXX-XXXX" }
  → 200 { plan, capabilities{}, expiresAt, redeemedAt, codePrefix }
  → 404 invalid_code           (no hash match — one generic body)
  → 409 code_already_redeemed  (hash matched, this device already used it)
  → 410 code_expired           (hash matched, valid_until passed / revoked)
  → 429 rate limited
```

The split is deliberate: an unknown code and an expired code are indistinguishable *until the hash matches*, so an enumeration attempt cannot measure what exists. Once the hash matches, the caller already holds the code, so telling them "expired" is UX, not an oracle.

Redemption is one transaction: lock the code row (`select … for update`), check `valid_until`/`revoked_at`/`redeemed_count < max_redemptions`, insert `redemptions`, insert `entitlements` with `expires_at = now() + duration`, bump `redeemed_count`, write `audit_log`. Idempotency: a repeat from the same device returns the existing redemption with its `expiresAt` rather than a second entitlement.

### 5.4 Rate limiting and abuse

- New limiter namespace `redeem`: 5/hour per installation, 20/hour per IP (existing `rateLimit(...)` helper and Postgres-backed buckets).
- Consecutive-failure lockout: 10 failures per installation → 15-minute lock, stored in the existing bucket table's namespace (`redeem:fail:<installation>`).
- Alert signal: `redemptions` carries `request_ip_hash` (existing `secure.HashIP`) so a burst from one IP across many installations is visible without storing an IP.
- Never log the submitted code. Add `code=` to the redaction rule set next to the existing `api_key` scrub rule, with the same canary test.

### 5.5 Devices, reinstall and the support path

A code is bound to `device_id` (the installation), not to a phone or an email. Reinstalling produces a new installation id, so the code has already been redeemed.

- Documented answer: redeem while signed in binds `user_id` as well; after reinstall the entitlement is restored from the account, not the code.
- Signed-out users get one device per code. This is the trade-off of "tied to device identifier" as asked, and it must be in the README and in the error copy.

### 5.6 Admin

```
POST   /admin/v1/redemption-codes        { plan, count (1–500), durationDays, validUntil?, note }
GET    /admin/v1/redemption-codes        filter: plan, status, limit/offset — masked prefixes only
POST   /admin/v1/redemption-codes/{id}/revoke
```

- Create returns the plaintext batch **once** in the response body, with `Cache-Control: no-store`; it is never retrievable again. Losing the response means revoking the batch and issuing another.
- Every mutation writes `audit_log` with actor, count, plan and duration.
- `count` > 1 generates inside one transaction with per-code uniqueness retry (bounded attempts, partial unique index does the work).

---

## 6. Lookup design: is a Bloom filter the right call?

Researched rather than assumed; sources at the end.

**What a Bloom filter gives you:** "definitely absent" or "probably present". False positives are possible, false negatives are not. It is an *index*, never a source of truth — the authoritative lookup still has to happen on a positive (AWS's correctness-safe pattern is exactly this: BF → exact-match cache → database, with the database making the final call).

**What it would cost here:** a second system to populate, rebuild and invalidate, which cannot represent revocation or expiry, and which adds a failure mode (stale filter after a code is revoked) that has no equivalent in a plain indexed lookup.

**What it would save:** the difference between a unique-btree point lookup and an in-memory bit test. Published numbers: PostgreSQL primary-key `SELECT` 1–5 ms p50, ElastiCache `BF.EXISTS` 150–300 µs p50. Under 5 ms per redemption, on an endpoint already capped at 5/hour per installation and 20/hour per IP.

**Why security is not the argument:** with 100-bit codes, enumeration is not feasible at any request rate a rate-limited endpoint will serve. A Bloom filter does not help with leaked codes, which is the realistic attack.

**Verdict:** no Bloom filter in v1. Use `unique (code_hash)` and let the rate limiter bound misses.

**When to revisit (with a trigger, not a vibe):** if measured redemption traffic exceeds roughly 5 k lookups/s with the overwhelming majority invalid, or the deployments span regions behind one Postgres primary. Then add a Valkey/Redis Bloom prefilter with a false-positive rate ≤ 0.1 %, populated on code creation through the existing `CacheBus`/pgnotify path (which this repo already has), always falling through to Postgres on a positive — and never letting the filter alone decide a redemption.

Note for completeness: PostgreSQL's `bloom` extension is the wrong tool here. It accelerates multi-column equality on wide tables; it does nothing for a single-column unique lookup.

**How we will know:** a k6 scenario in `cinemacore-backend/k6/` (`redeem.js`): N installations redeeming valid, invalid and expired codes, reporting p50/p99 and DB QPS. That number is the trigger above, measured instead of guessed.

---

## 7. Phases, in dependency order

| Phase | Work | Acceptance |
|---|---|---|
| **0. Contract + identity** | sync script, regenerate Android client, `Installation.swift` / `InstallationStore.kt`, header interceptor, `POST /v1/devices` on launch | app contract = backend contract; device row per install; secret stored in Keychain/private file |
| **1. Flags** | seed 30 `feature.*` flags, extend allowlist, bootstrap `features` + TTL, `RemoteAvailability`, `isEnabled` takes the map, report `server` column | one admin flip changes one feature on both platforms; suites green |
| **2. SDUI** | `ui.*` manifests + validator, `/v1/ui/{screen}`, bootstrap ui index, bundled defaults, models + renderer + action dispatcher, Settings first | Settings renders from payload; unknown type falls back; offline uses bundled layout; no hardcoded host in any new file |
| **3. Plans** | plans/capabilities/entitlements tables, resolution, `/v1/entitlements`, bootstrap plan, client plan model + expiry timer, PlanScreen, `/v1/play` quality gating | expired entitlement removes premium qualities on the next request and on-device at the timestamp |
| **4. Redemption** | code tables, HMAC hashing, `POST /v1/redeem`, limiter namespace + lockout, admin create/list/revoke, audit, redaction rule | valid code grants premium once; second attempt 409; expired 410; revoked 410; 6th attempt in an hour 429 |
| **5. Hardening** | k6 `redeem.js`, docs (`docs/API.md`, `docs/SECURITY.md`, both mobile READMEs), ADR for SDUI shape and for plan enforcement limits | numbers recorded; docs match code; ADR merged |

Migrations are `0005` (flags + plans) and `0006` (redemption). Both must be applied before Phase 1/4 land; the local database is still at `0002`.

---

## 8. Risks and open decisions

| Risk | Mitigation |
|---|---|
| Stale app contract hides new endpoints until runtime | Phase 0 CI drift check |
| SDUI ships a broken layout to old builds | publish-time validator, `minAppVersion`, `fallback`, bundled default, ETag rollback by publishing the previous version |
| Premium enforcement is client-side for downloads | stated explicitly; server-side levers limited to `/v1/play` qualities, ads and manifest access |
| Device-bound codes strand reinstallers | signed-in redemption also binds `user_id`; documented support path |
| Codes leak through logs | never log the code; add `code` to the redaction rules with a canary test |
| Flag flip kills a feature with no local recourse | kill switch is authoritative by design; admin `rollout` gives a ramp for the softer cases |

**Decisions needed before Phase 3:**

1. **Premium matrix** — keep everything free and make 4K/HDR/ad-free premium (§4.3 proposal), or move existing downloads behind premium?
2. **Gateway optionality** — is it acceptable that flags/SDUI/plans only apply when a gateway is configured (§1.3), or should the control plane be reachable independently of the catalog source?
3. **Code length** — 20 chars / 100 bits as proposed, or shorter for read-aloud support at a lower security margin?
4. **Sign-in** — build the OTP UI as part of Phase 3 (needed for cross-device restore), or ship device-bound codes first?

---

## 9. Server implementation status

The backend half of phases 0–4 is implemented in `cinemacore-backend`
(`feat(plans): add entitlements, redemption codes and UI documents`). The device
half is untouched: this section is the boundary between the two.

| Area | State | Where |
| --- | --- | --- |
| 30 feature flags | seeded `feature.*`, `enabled=true rollout=100` except `chromecast` | `migrations/0005_*.sql`, `service/flags` |
| Derived feature map | `features` on bootstrap | `system.go`, `flags.go` |
| SDUI transport | `GET /v1/ui/{screen}`, strong ETag + 304 | `transport/httpapi/ui.go` |
| SDUI admission | closed registry, depth/node/child caps, origin-bound URLs, dry-run endpoint | `service/manifests/validate.go` |
| Plans | `plans`, `plan_capabilities`, `entitlements`; expiry read at request time | `migrations/0005_*.sql`, `service/entitlements` |
| Redemption | 20-char Crockford codes, keyed-hash storage, installation-bound, one transaction | `migrations/0006_*.sql`, `service/redeem` |
| Admin | issue/list/revoke codes, list plans and screens, validate a payload | `httpapi/admin_codes.go` |
| Bootstrap | `features`, `plan`, `urls`, `ui` index and freshness metadata | `dto_system.go` |
| Contract | 6 new paths, documented error codes | `api/openapi.yaml`, `docs/API.md` |

Deviations from the rest of this document, all deliberate:

1. **A repeat redemption answers `409`; it does not replay the entitlement.**
   §5.3 proposed replaying the grant so a reinstall could recover it. Binding the
   grant to the user at sign-in already covers recovery, and replaying would turn
   a code into a permanent credential for anyone who saw the response.
2. **No `/v1/play` quality filter yet.** The entitlement exposes
   `playback.max_height`, but no route gates on it, because gating would change
   existing playback behaviour. Enforcement is part of the device-facing work.
3. **No Bloom filter**, as argued in §6: false positives only, revocation cannot
   be represented, and rate limiting already bounds misses.
4. **Thirty features, not 29.** Both client registries hold 30 distinct entries.

Still open, device-facing: installation identity on both platforms, consuming
`features`/`plan`/`ui` from bootstrap, the renderer plus its unknown-component
fallback, the plan and redeem screens, and quality enforcement in the player.

## Sources

- Bloom filter guarantees and false-positive model: <https://redis.io/docs/latest/develop/data-types/probabilistic/bloom-filter/>
- Correctness-safe three-tier pattern (BF → cache → Postgres), with p50/p99 figures: <https://aws.amazon.com/blogs/database/implement-a-correctness-safe-bloom-filter-lookup-with-amazon-elasticache-for-valkey-and-amazon-aurora-postgresql/>
- PostgreSQL bloom index is a multi-column equality index, not a point-lookup accelerator: <https://www.postgresql.org/docs/current/bloom.html>
- Code entropy, CSPRNG generation, uniqueness and typo handling: <https://codemia.io/knowledge-hub/path/algorithm_for_gift_card_codes>, <https://less-code.com/glossary/gift-card-code>
- Keyspace-to-issued ratio and brute-force economics: <https://reyrodrigues.github.io/TalonSMS/security.html>
- Redemption throttling and per-IP/session limits: <https://www.magedelight.com/blog/magento-2-gift-card-fraud-brute-force-draining-chargebacks>
- Keyed hash + last-four storage for redeemable values: <https://encore.dev/articles/ecommerce-gift-card-backend>
- SDUI: closed component registry, versioned payload, unknown-component fallback: <https://vladblajovan.github.io/articles/server-driven-ui-mobile-guide>
- SDUI scope (composition vs. gesture-heavy screens) and safe fallback: <https://sph.sh/en/posts/server-driven-ui-mobile/>
- Start with one low-risk screen; cache last good; validate before render: <https://frenchydigital.com/blog/server-driven-ui-mobile-apps-2026>
