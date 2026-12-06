# Plan — provider region lock-out

Status: **proposal only, no code.** Written 2026-12-06 after the T-043 source-loss
investigation.
Scope: `core/session`, `core/provider/moviebox`, `mobile/ios`, `mobile/android`.
Read alongside [`streamhype-network-map.md`](streamhype-network-map.md).

---

## 0. What happens today

The provider identity is a spoofed Android client with a **hardcoded region**, and
nothing distinguishes "this title is not licensed for your region" from "this title
has no source":

| Layer | Region today | Failure path |
|---|---|---|
| Go `core/session` | `Config.Region` defaults to `"IN"` (`session.go:82`); `cmd/cinemacore` also hardcodes `"region":"IN"` in `X-Client-Info` | no region-specific error |
| Go `core/provider/moviebox` | inherits the session | all four rungs fail → generic `no playable source` |
| iOS `MovieBoxSession.Identity` | `region = "IN"` and `"region":"IN"` inside `X-Client-Info` | `playInfo` throws generic `No playback source` / `not playable in your region` |
| iOS `APIClient` | n/a (talks to `/v1`) | HTTP 403/451 → `.locked`, but only for the gateway, not the provider |
| Android `MovieBoxSession` | `region = "IN"` + the same `X-Client-Info` | same generic message |

Two real problems follow:

1. **Wrong message, wrong retry.** A genuine lock-out reaches the user as
   `"The provider returned no playable source for this title."` — a retryable
   `.failed`, so the app invites a retry that can never succeed. The existing
   `.locked` state (`CinemacoreError.locked`, `requiresGate`, `StateView` "Not
   available" + lock glyph) already models the right UX and is under-used.
2. **No escape hatch.** Region is a constant, so a user who is travelling (or
   whose account is genuinely in another region) cannot get a truthful answer,
   and support cannot tell them why. The region header and the region inside
   `X-Client-Info` are also two separate literals that can drift apart.

The provider's anti-piracy decoy makes detection non-trivial: `/play-info`
answers a locked series with the same 23-second clip it uses for every unofficial
client, so "locked" and "no source" look identical unless the provider says so
explicitly.

## 1. Goal

Make a region refusal **honest and actionable** without pretending to defeat it:

- a lock-out is reported as a lock-out, not as a missing source;
- the identity region is **configurable and internally consistent**, defaulting
  to today's `IN`;
- no relay, no egress proxy, no fabricated device fingerprint — only the region
  the user actually asks to be treated as.

## 2. Recommended approach

### 2.1 Detect the refusal where the provider states it

Only treat a failure as `.locked` when the provider (or gateway) actually says so:

- a typed error envelope whose `code`/`message` names a region/licence refusal
  (the same signal `APIClient` already maps for 403/451);
- an HTTP 403/451 from the provider, not a timeout or a decoy;
- **not** the decoy clip. The decoy must keep its current meaning: unplayable,
  never "locked". `StreamRecovery.isDecoy` stays the gate.

Add one classifier in `core/provider/moviebox` and mirror it in the iOS/Android
`MovieBoxRepository` mirrors, so a lock-out crosses the rung ladder once and
fails with a distinct, non-retryable error. This matches the prime directive: the
rule lives in `core/`, surfaces only translate it.

### 2.2 Carry the region as configuration, resolved once

- `core/session.Config.Region` already exists; stop defaulting it in two places.
  Resolve it in one function that also rewrites `X-Client-Info.region` and the
  `timezone` field so the header and the JSON can never disagree.
- iOS/Android: `MovieBoxSession.Identity` gains a region value from the same
  source instead of a stored literal, and the client-info JSON is built from it.
- Validate as ISO-3166 alpha-2; reject anything else before it reaches the wire.
- Default stays `IN`, so behaviour is unchanged for everyone who does not opt in.

### 2.3 Surface it as a gate, not an error

- Map the classified lock-out to `.locked(reason:)` on both surfaces, with a
  reason that names the region and points at the setting.
- Add a Settings row ("Provider region") beside the existing advanced options;
  changing it invalidates the guest session (`X-Client-Token` is region-bound)
  and re-resolves on the next request.
- Keep the retry button off the `.locked` screen; offer "Change region" instead.

### 2.4 Contract + parity

- If the region must cross `/v1` (e.g. a `region` query or a `409`/`451` typed
  envelope), update `contracts/openapi.yaml` first and regenerate clients.
- iOS and Android land together (`rules/09-platform-parity.md`), each with the
  same lock-out tests.

## 3. Rejected options

| Option | Why not |
|---|---|
| Relay/egress proxy so every request leaves from another country | Circumvents the licence rather than reporting it; the provider's ToS forbid it and `rules/00` forbids doing it silently. Out of scope. |
| Present the decoy as "available in another region" and auto-retry elsewhere | The decoy is not evidence of a lock; it would convert real source gaps into bogus region errors. |
| Silently spoof a richer device fingerprint with the new region | Not needed: the header region is the only field the provider filters on. Extra fabrication is risk without benefit. |
| Hardcoding a second fallback region | Same as a relay in spirit and untestable offline; a user-chosen region is honest and bounded. |

## 4. Phases

| Phase | Work | Acceptance |
|---|---|---|
| P0 | Classifier in `core/provider/moviebox` + mirrored in the two `MovieBoxRepository`s | A provider 403/451 or region envelope yields a distinct non-retryable error; the decoy still yields "no source"; golden tests cover both |
| P1 | Single region resolver (header + `X-Client-Info` + timezone) | A test asserts one value reaches both fields; invalid codes are rejected |
| P2 | `.locked` mapping + Settings row + session invalidation | iOS/Android show "Not available" (no retry), region change re-resolves; parity tests |
| P3 | Contract field (only if a region crosses `/v1`) + docs | `contracts/openapi.yaml` updated, clients regenerated, `docs/PARITY.md` row |

## 5. Open questions

1. Does the provider expose any machine-readable "not licensed here" signal, or
   must we infer it from the envelope? A live probe with a deliberately wrong
   region (e.g. `US`) would settle this before P0.
2. Should the user-facing region be a country picker (derived list) or a free
   two-letter field? A picker is safer but needs a bundled list.
3. Does changing region need to invalidate cached catalog rows or downloads whose
   URLs were signed under the old region? Likely yes for streams, no for files.
4. Is a lock-out ever worth caching, or should every play attempt re-ask?
