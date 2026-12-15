# Plan — sibling-repo backlog (T-061 → T-072)

Status: **tasks registered, nothing built.** Written 2026-12-12 while surveying the
four sibling repos in `~/Desktop/Projects/mov/`. Read this before claiming any `T-06x`/`T-07x`.

Scope: `core/provider/*`, `core/addons/*`, `server/`, `contracts/openapi.yaml`,
`mobile/ios`, `mobile/android`, `docs/PARITY.md`.

Read alongside [`PLAN-gateway-feature-expansion.md`](PLAN-gateway-feature-expansion.md),
[`PLAN-region-lockout.md`](PLAN-region-lockout.md), [`PARITY.md`](PARITY.md) and
[`rules/00-senior-doctrine.md`](../rules/00-senior-doctrine.md).

---

## 0. Where the ideas came from

Four local repos, all outside this one. **Reimplement from their behaviour, never copy
code**: `moviebox-tui` is MIT/Apache, `Genga-World` is MIT, `moviebox-internal-api` and
`cinemacore-backend` are first-party. Copying a reverse-engineered signing constant into
anything other than `core/sign` is forbidden (`AGENTS.md` §6).

| Repo | What it is | What it contributes here |
|---|---|---|
| `~/Desktop/Projects/mov/Genga-World` | AnyFilm v4.7, Kotlin/Compose Android client | Castle/AniFam/MX Player providers, region selector, OTT hub, Live TV screen, Cast/DLNA, configurable segmented downloads |
| `~/Desktop/Projects/mov/moviebox-tui` | Rust terminal client | Stremio addons, IPTV (M3U + EPG), BDIX/Dramachi/4KHDHub providers, batch downloader, pre-play pickers |
| `~/Desktop/Projects/mov/moviebox-internal-api` | Python reference server | `get_discovery`, `subtitle-search`, per-tab verticals, ops dashboard |
| `~/Desktop/Projects/mov/cinemacore-backend` | Go control plane (ours) | Bootstrap, manifests, flags, OTP, ads, plans/redemption, telemetry |

Files worth opening first, per task:

| Task | Look at |
|---|---|
| T-061 probe | `Genga-World/app/src/main/java/com/example/data/network/{CastleNetworkClient,AniFamApi,MxPlayerNetworkClient}.kt`, `ClearKeyHelper.kt`, `LocalMovieBoxServer.kt` |
| T-062 discovery | `moviebox-internal-api/moviebox_api_server.py` → `get_discovery()` (`/discovery`) |
| T-063 caption search | same file → `subtitle_search()` (`/subtitles/search`), `OFFICIAL_API_DOCUMENTATION.md` |
| T-064 season batch | `moviebox-tui/src/download.rs`, `docs/downloads.md` |
| T-065 concurrency | `Genga-World/.../data/preferences/PreferencesManager.kt:191-197`, `.../ui/screens/SettingsScreen.kt` |
| T-066 region | `Genga-World/.../ui/viewmodel/MovieViewModel.kt:292` (`moviebox_${region}`), our `PLAN-region-lockout.md` |
| T-067 filters + people | `moviebox-internal-api` `/search`, `OFFICIAL_API_DOCUMENTATION.md` filter schema |
| T-068 OTT hub | `Genga-World/.../ui/screens/OttHubScreen.kt`, `.../data/network/TmdbOttService.kt` |
| T-069 Stremio | `moviebox-tui/src/providers/addons/*`, `docs/addons-mode.md` |
| T-070 Live TV | `Genga-World/.../ui/screens/LiveTvScreen.kt`, `moviebox-tui/src/providers/tv/*`, `docs/tv-mode.md` |
| T-071 playback v2 | `PLAN-gateway-feature-expansion.md` §5.1 |
| T-072 Cast | `Genga-World/app/build.gradle.kts:127-128` (`play-services-cast-framework`, `mediarouter`) |

---

## 1. Ground rules (non-negotiable)

1. **Parity first.** Every task lands on iOS *and* Android, or registers a counterpart
   task in the same commit (`rules/09`, `docs/PARITY.md`).
2. **Contract first** if the wire API changes: `contracts/openapi.yaml`, then
   `mobile/android/openapi/generate.sh` (`rules/05`).
3. **Add-ons stay isolated** per `PLAN-gateway-feature-expansion.md` §3: own package, own
   `/v1/addons/…` routes, own default-off flag, own tests, deletion list in the PR body.
4. **Evidence before code** for anything the gateway has not answered live (T-061
   especially). A probe lives in `/tmp/opencode`, never in the repo.
5. **Out of bounds:** account/VIP sync, social/rooms/messages/games/lottery/P2P,
   `X-Forwarded-For` or any egress spoofing, and anything that weakens `core/sign`.
6. **Comments say why, not what** (`rules/08`). Smallest correct diff (`rules/00`).

---

## 2. Task sheets

### T-061 — Probe Castle, AniFam and MX Player (S, gate)

AnyFilm ships three extra providers behind a 12-hour support unlock. Before writing an
adapter, prove each provider still answers: guest/session bootstrap, one catalog page, one
`play-info` with streams, captions, and whether a signed request is buildable from public
code. Their clients are `CastleNetworkClient`, `AniFamApi`, `MxPlayerNetworkClient`, and
`ClearKeyHelper` (DRM — flag it, do not implement).

**Deliverable:** `docs/PLAN-provider-expansion.md` with per-provider build/deny and the raw
evidence. **No app code.** Implementation tasks are registered only for the providers the
probe passes.

### T-062 — Discovery feed (S)

The reference server exposes a curated 20-item list (`get_discovery`) that our Home never
shows. Add `Discovery(ctx)` to `core/provider/moviebox` behind an optional
`catalog.Discoverer` capability (the `Relateder` precedent), `GET /v1/discovery`, and one
Home rail on both surfaces. Empty list ⇒ no rail, not an error.

### T-063 — Provider caption search (S)

We read captions attached to a resource (`get-ext-captions`, `moviebox.go:181`) but never
search by text. Add `subtitle-search?q=` to the provider + a search field in the subtitle
picker; picking a hit downloads through the existing caption path, so `SubtitleTiming`
applies unchanged. Hide the field when the call is empty or fails.

### T-064 — Download a whole season (M) · deps T-065

Detail's season sheet gets **Download season**. Queued episodes obey the concurrency cap
from T-065, the season row shows aggregate progress, and cancelling stops the queue without
deleting finished files. No new engine primitives — this is queue + UI.

### T-065 — Configurable concurrency and segmented connections (M–L)

Android is fixed at `Semaphore(2)` (`DownloadEngine.kt:54`); iOS opens one transfer per
item. AnyFilm exposes *simultaneous downloads 1–10* (default 3) and *connections per file
1–32* (default 10). iOS needs real HTTP `Range` segmentation; Android can reuse the
existing growing-file source. Persist both on both surfaces, park work at a low cap instead
of failing, and pin the cap logic with unit tests.

### T-066 — Region setting + honest lock-out (M) · deps T-061

Merges `PLAN-region-lockout.md` P0–P2 with AnyFilm's region selector. One resolver feeds
header, `X-Client-Info` and timezone; 403/451 (or a typed envelope) becomes
`Not available in <region>` with **Change region**, never Retry; the decoy still reads as
"no source". Android today maps 403 to a generic `Http` error — fix that here.

### T-067 — Browse filters and person pages (M)

`filter-items` returns a full genre/year schema whose result mapping is unverified. Verify
it, map chips to catalogue queries, and add a person page for cast taps. Unknown filter
values are skipped, never fatal. Do not build the Browse screen on the raw schema.

### T-068 — OTT hub (M–L) · deps T-056

AnyFilm's `OttHubScreen` curates Netflix / Prime / Disney+ / Apple TV+ / HBO Max /
Crunchyroll / MX Player rows from TMDB (`TmdbOttService`). We already hold a TMDB key for
StreamHype, so this is a mapping + screen task, not a new source. Hide services with no
titles; a card opens the existing detail route. Depends on Home verticals (T-056) for the
chip/row host.

### T-069 — Stremio addons (L)

The protocol is public: install a manifest URL, list catalogs, browse one, resolve streams.
Keep addon traffic on the device (no gateway), preinstall Cinemeta, label streams with the
quality tags the TUI parses, and skip a broken addon instead of failing the screen. If any
part must cross `/v1`, it goes under `/v1/addons/stremio` with its own flag.

### T-070 — Add-on B: Live TV (L)

Already specified in `PLAN-gateway-feature-expansion.md` §5.2. Probe results that must be
honoured (2026-12-12, live):

- 145 countries; US 616 channels (62 pages of 10), IN 286, BR 89, NG 9, JP 3, **GB 0**.
- Page on `hasMore`/`totalCount`, **not** `nextPage` (GB says `nextPage: 2` with `hasMore:false`).
- Channel detail is unnecessary — the list entry already carries `streams[]`; take the
  first `urlType == "hls"` and keep the rest as alternates.
- HLS plays with **no MovieBox headers** (verified segment fetches). US/IN serve MPEG-TS,
  NHK serves **fMP4** — both must play.
- GB empty state is designed, not an error: "Not available in this region", no toast.
- Flag off ⇒ no tab, no request, no code path — assert it.

### T-071 — Add-on A: playback-v2 shadow (S–M)

Spec in `PLAN-gateway-feature-expansion.md` §5.1. The gate: adopt only if v2 yields extra
streams/resolutions where v1 returns one, and never regress the decoy. Shadow logs counts
and resolutions only — never URLs. Write the ADR *after* the shadow run; delete the add-on
if the gate fails.

### T-072 — Cast and DLNA (L)

AnyFilm wires `play-services-cast-framework` + `mediarouter`. Show a cast affordance only
when a receiver is discovered, hand the stream URL **and headers** to the receiver, pause
local playback, resume on disconnect. PiP and the existing chrome must not change. This is
the only task that needs a physical receiver for acceptance.

---

## 3. Sequence

```
T-061 (gate)
  → T-062, T-063            (cheap, no new provider)
  → T-064 → T-065           (queue UI, then the engine)
  → T-066                    (region; unblocks honest copy)
  → T-067 → T-068            (filters, then the hub on top)
  → T-069 → T-070 → T-071 → T-072
```

T-071 is independent and can run at any point. T-068 needs T-056 to land first.

---

## 4. Verification (every task)

| Layer | Command |
|---|---|
| Go | `go test ./... -race` |
| iOS core | `swift test` (CinemacoreCore) |
| iOS app | `./scripts/xtool dev build` |
| Android | `:app:testDebugUnitTest :app:assembleDebug :app:lintDebug` |
| Contract | `make check` after `contracts/openapi.yaml` edits |

A feature is not `done` until `docs/PARITY.md` has its row and the task is closed with the
DoD in `AGENTS.md` §5.

---

## 5. Explicitly not registered

| Item | Why |
|---|---|
| BDIX / Dramachi / 4KHDHub adapters | TUI scrapers; regional and legal risk, no probe evidence |
| Rust TUI client | XL; `tools/tui` is a README only, and it is not a parity feature |
| Accent themes | Conflicts with ADR 0003 (dark-only); change the ADR first |
| Flags/bootstrap/manifests/ads/plans | Another agent's untracked SDUI plans; do not double-own |
| Account sync, cloud resume, rooms, games, analytics | Your existing boundary |
