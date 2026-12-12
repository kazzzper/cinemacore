# Plan — Gateway feature expansion + two gated add-ons

Status: **Phase 1 shipped; Phases 0, 2, 3 and both add-ons are still proposals.** Written 2026-12-12, after the T-049 identity fix
(`4ff1380 fix(source): send a 32-hex device_id so MovieBox stops answering 406`).
Scope: `core/provider/moviebox`, `core/addons/*`, `core/session`, `server/`,
`contracts/openapi.yaml`, `mobile/ios/CinemacoreCore`, `mobile/android/app`, `docs/PARITY.md`.

Read alongside [`ARCHITECTURE.md`](ARCHITECTURE.md), [`PARITY.md`](PARITY.md) and
[`PLAN-region-lockout.md`](PLAN-region-lockout.md) (same evidence-first format).

---

## 0. Why now, and what this costs

Until T-049 the content endpoints answered **406** for every request, so new catalog
surface was untestable. With the 32-hex `device_id` they answer 200. Two sibling
reference repos (`moviebox-internal-api`, `moviebox-tui`) call endpoints we never call;
this plan re-probed each one live instead of trusting their docs.

The cost model is the part that matters: **every catalog feature is implemented three
times** — `core/provider/moviebox` (gateway mode), `CinemacoreCore/MovieBoxRepository.swift`
(iOS built-in mode) and `DirectMovieBoxRepository.kt` (Android built-in mode). Only
features that justify three decoders + three test suites are below. Add-ons are kept
isolated precisely because they must not multiply the cost of the catalog path.

All probes below ran against `apig.inmoviebox.com` / `api6.aoneroom.com` with
`device_id=aabbccddeeff00112233445566778899`, `region=IN`, guest token, on 2026-12-12.

---

## 1. Evidence — what actually works

### 1.1 Verified, worth building

| Endpoint | Live result | Verdict |
|---|---|---|
| `GET /wefeed-mobile-bff/tab-operating?tabId=&page=&version=` | 200 for tabIds **1, 2, 3, 5, 8, 18, 19, 28, 37, 38, 40** (4–30 rows each) | **Build** |
| `POST /wefeed-mobile-bff/subject-api/play-related-rec` `{subjectId}` | 8 titles, correct for both a series (`634544…`) and a movie (`4179386…`) | **Build** |
| `GET /wefeed-mobile-bff/tab/ranking-list?tabId=1&categoryType=&page=&perPage=` | 20 ranked subjects; `categoryType=all` → "Trending", `1513079728666723416` → "TOP100" | **Build** |
| `GET /wefeed-mobile-bff/subject-api/search-rank` (+ `/v2`) | Hot words + hot subject cards | **Build** |
| `GET /wefeed-mobile-bff/live/tv-country-list` | 145 countries | **Add-on B** |
| `GET …/live/tv-channel-list-by-country?countryCode=&page=` | 10 channels/country (US, IN); **GB = 0** | **Add-on B** |
| `GET …/live/tv-channel?channelId=` | `streams[0]` = `urlType: hls`, direct `.m3u8` | **Add-on B** |
| `GET …/subject-api/play-info/v2`, `…/resource/v2` | 200, but see §5.2 — no proven gain | **Add-on A (spike only)** |
| `GET …/subject-api/filter-items` | Full filter schema (channels, genre/year values) | **Later** — result mapping unverified |

### 1.2 Probed and rejected

| Endpoint | Result | Why dropped |
|---|---|---|
| `subject-api/related`, `detail-rec`, `operating-module/item-list`, `live/list` | `404 page not found` | Route absent on this gateway build |
| `subject-api/search/v2` | 200 grouped results, `pager.totalCount=0` per group, `hasMore:false` | v1 returns 134 items + type counts; v2 buys nothing |
| `subject-api/season-info/v2` | Byte-identical to v1 | No gain |
| `sport/match-list`, `match-detail` | 200 (16 matches), but `match-resource-list` → `[]` on a live match | No playback; defer |
| `user-api/profile/v2`, `see-list-v2`, `want-to-see`, `have-seen` | Guest 200, lists empty | Accounts — conflicts with local-first design |
| `isVip=true` on resource calls | — | Not used; see §5.2 |

### 1.3 Home tab map (tab-operating row types)

Row types are stable and the existing `homeRow` decoder already renders `BANNER`,
`CUSTOM` and `SUBJECTS_MOVIE` (that is today's Home, tabId 1). Two row types are new:

| tabId | Content (verified) | Row types |
|---|---|---|
| 1 | Main / today's Home | BANNER 1, SUBJECTS_MOVIE 23 |
| 2 | Movies | BANNER, FILTER (`filters[5]`), CUSTOM 4 |
| 3 | Learning | BANNER, FILTER (`filters[9]`), CUSTOM 9 |
| 5 | Classic / K-Drama / Shorts | BANNER, FILTER (`filters[3]`), CUSTOM 3 |
| 8 | Anime | BANNER, FILTER (`filters[2]`), CUSTOM 11 |
| 18 | Asian Drama | FILTER (`filters[2]`), CUSTOM 2, SUBJECTS_MOVIE 22 |
| 19 | Trending / New Releases / Hot Returnings | FILTER (`filters[2]`), CUSTOM 1, SUBJECTS_MOVIE 21 |
| 28 | Nollywood | SUBJECTS_MOVIE 30 (no banner) |
| 37 | Combat / Wrestling | BANNER, CUSTOM 3 |
| 38 | Food / Recipes | FILTER (`filters[4]`), CUSTOM 3, **MUSIC_CHARTS 1** |
| 40 | Education | BANNER, CUSTOM 4, **RANKING 2** (`rankings[6]` each) |
| 100 | Alias of tabId 1 | same 24 rows |

New row types to handle:

- **`RANKING`** — subjects nest under `rankings[]`, not `subjects[]`. `homeRow` does not
  read that key today, so tab 40 would render an empty rail. One small parser addition.
- **`MUSIC_CHARTS`** — only seen on tab 38 (Food). Ignore it in v1; it is not a catalog rail.
- **`FILTER`** — carries `filters[]` chips (genres / years) and **no subjects**. Safe to
  skip: the existing decoder already drops rows that yield zero subjects. Do not invent a
  filter UI from it in this plan; that is the Browse workstream.

---

## 2. What ships

| # | Item | Size | Core or add-on |
|---|---|---|---|
| 0 | Identity + transport hardening | S | Core (infra) |
| 1 | "More like this" rail | S | Core |
| 2 | Home verticals (tab chips) | M | Core |
| 3 | Rankings + hot searches | M | Core |
| A | Playback v2 spike | S–M | **Add-on** |
| B | Live TV | L | **Add-on** |

Phases 1–3 are independent of A and B: they ship even if both add-ons are deleted.

---

## 3. Add-on contract (A and B must satisfy all five)

1. **Own package.** `core/addons/<name>`, `server/addons/<name>`,
   `mobile/ios/CinemacoreCore/Sources/CinemacoreCore/Addons/<Name>/`,
   `mobile/android/app/src/main/java/com/cinemacore/app/data/direct/addons/<name>/` plus
   `ui/<name>/`. No edits to `CatalogRepository`, catalog models, or the existing
   `play-info`/`resource` ladder.
2. **Own endpoints.** Same `contracts/openapi.yaml`, paths under `/v1/addons/…`, own tag.
   Additive only; no existing schema changes.
3. **Own flag.** Default **off**, exposed in the existing Lab settings row. Flag off ⇒ no
   tab in the UI, no network call, no code path (assert it in a test).
4. **Own tests.** Separate suites; the core suites stay green with the add-on disabled.
5. **Removal story.** Delete the four folders + the flag + the contract tag; the app still
   builds and behaves exactly as today. Write that deletion list into the PR body.

---

## 4. Phases

### Phase 0 — Identity + transport hardening (S, not an add-on)

Same failure class as T-049; do it before the catalog work so a future deployment change
does not take the new surfaces down.

| Change | Where | Acceptance |
|---|---|---|
| Persist a per-install 32-hex `device_id` instead of one shared constant | `cmd/cinemacore/main.go`, `MovieBoxSession.swift`, `MovieBoxSession.kt` | First run writes it; subsequent runs reuse it; shape asserted as 32 hex |
| Expand the host pool to the reference set (`api4`, `api4sg`, `api5`, `api6`, `api6sg`, `api`, `api.inmoviebox`, `apig.inmoviebox`) | `defaultHosts`, Swift/Kotlin host lists | Failover test: first host 5xx/406 → second host answers |
| Retry 406/407 like 403/429/5xx | `core/session/session.go` `retryable()` | Table test; 406 no longer surfaces to the caller on a healthy pool |
| Send `X-Client-Build` (`stamp + "." + md5(certSHA256 + "oneroom" + stamp)`) | all three identity definitions | Golden test against the value the reference client produces |

Do **not** add `X-Forwarded-For`, region spoofing, or a relay — see
[`PLAN-region-lockout.md`](PLAN-region-lockout.md) §3.

### Phase 1 — "More like this" (S, best first win)

- `core/provider/moviebox`: `Related(ctx, subjectID) ([]models.Subject, error)` →
  `POST /wefeed-mobile-bff/subject-api/play-related-rec` body `{"subjectId":"…"}`,
  decode `data.items[].subject` (items may be flat for some types — accept both shapes,
  the same tolerance `cards()` already applies).
- Contract: `GET /v1/detail/{id}/related` (`title` tag), additive.
- iOS `MovieBoxRepository.related(subjectID:)` + Android
  `DirectMovieBoxRepository.related(subjectId)`; one rail on Detail under the episodes
  ("More like this"), tappable to the existing detail route.
- Optional, same decoder, no extra endpoint: a post-play "Up next" strip. Not required for
  Phase 1 acceptance.
- Acceptance: fixture captured from the live call renders 8 cards in Go, Swift and Kotlin;
  an empty array renders no rail; a title with no relation does not error.

### Phase 2 — Home verticals (M)

- `Home(ctx, tabID, page)` in the provider; `GET /v1/home?tab=&page=` with `tab` defaulting
  to `1` so today's behaviour is byte-identical when the param is absent.
- Reuse the existing section renderer. Two edits only:
  1. `homeRow` reads `rankings[]` in addition to `subjects[]`/`items[]` (tab 40).
  2. Drop rows that yield zero subjects (already true) so `FILTER` rows are inert.
- UI: a horizontal chip bar above Home. Ship six defaults on phones —
  **Main (1), Movies (2), Series (18), Anime (8), Nollywood (28), Education (40)** —
  horizontally scrollable, no new settings screen. Chip order is a constant in one place
  per surface so it can move to remote config later without a rewrite.
- Cache: reuse the existing per-request GET cache; tabs are separate keys.
- Acceptance: each of the six tabs renders at least one row on both platforms; tab 40
  renders its two `RANKING` rails; switching tabs preserves scroll position of the previous
  tab (both clients already keep per-screen state — do not regress it).

### Phase 3 — Rankings + hot searches (M)

- `Rankings(ctx, categoryType, page)` → `GET …/tab/ranking-list?tabId=1&categoryType=…`;
  decode category chips + ranked subjects.
- `HotSearches(ctx)` → `GET …/subject-api/search-rank` (words) with `/v2` cards as an
  enhancement if its shape proves stable in the fixture.
- Contract: `GET /v1/rankings?category=&page=`, `GET /v1/search/trending`.
- UI: a Ranking screen reachable from Home's hero area or a rail header; Search's **empty
  state** shows hot chips instead of a blank page. Search with a query is unchanged.
- Acceptance: Ranking screen shows ≥1 chip and 20 entries; Search empty state shows hot
  words; tapping a hot word runs today's search path unchanged.

---

## 5. Add-ons

### 5.1 Add-on A — Playback v2 spike (S–M)

**Purpose:** decide, with evidence, whether `play-info/v2` + `resource/v2` should join the
recovery ladder. Not to change what users watch.

- `core/addons/playbackv2`: calls both endpoints, decodes `displayResolutions` (`"480,720,1080"`),
  `cdnThrottleLevel` (`1`), and `resource/v2`'s `list`/`position`/`collectionResolutions`.
- **Shadow first:** `CINEMACORE_ADDONS=playback-v2` mounts a server route that runs v2
  *alongside* v1 and logs counts/resolutions only — never URLs, never response-changing.
- Clients (Lab toggle, default off): v2 is appended **after** v1 fails, never replacing a
  working rung.

**What the probe already shows (evidence for the gate):**

| Observation | Meaning |
|---|---|
| `play-info/v2` on the decoy subject returns the same 23-second, 824 KB clip as v1 | **v2 is not a decoy bypass.** It does not unlock anything. |
| `play-info/v2?se=0&ep=0` returns `streams: []` on four tab-1 subjects, same as v1 | Callers must pass real `se`/`ep`; no free win |
| `resource/v2` with `epTo=100` → **400**; narrow ranges only | Finicky parameter contract, needs its own fixture set |
| `resource/v2` returns `collectionResolutions`, `position`, `totalEpisode` that our ladder lacks | The only plausible gain: **position + per-episode mirrors** |

**Decision gate (write it into `docs/adr/00xx` before coding further):** adopt only if v2
yields additional playable streams or resolutions where v1 returns a single copy, **and**
never regresses the decoy path. Otherwise delete the add-on and record why. Start **without**
`isVip=true`; revisit only if the quality gap is real.

### 5.2 Add-on B — Live TV (L)

- `core/addons/livetv`: `Countries()` (145), `Channels(country, page)` (10/page),
  `Channel(id)` → HLS URL.
- Server routes, mounted only when enabled:
  `GET /v1/addons/live/countries`, `/v1/addons/live/channels?country=&page=`,
  `/v1/addons/live/channels/{id}`.
- UI: flag-gated Live tab — country picker, channel grid, player through the existing HLS
  path. **No downloads, no resume rows, no Continue Watching entries**.
- Guardrails: cap paging; treat `0` channels as a designed empty state ("Not available in
  this region"), not an error; **never send MovieBox auth headers to third-party HLS
  hosts**; log channel ids, not stream URLs.
- Live shape: `streams[]` entries carry `{streamId, streamType, url, urlType:"hls"}`;
  some channels list multiple streams — take the first `urlType == "hls"` and keep the rest
  as alternates.
- Acceptance: US and IN each render 10 channels and play; GB shows the empty state with no
  error toast; flag off removes the tab and issues zero requests.

---

## 6. Contract additions (all additive)

| Path | Tag | Notes |
|---|---|---|
| `GET /v1/detail/{id}/related` | `title` | Phase 1 |
| `GET /v1/home?tab=&page=` | `browse` | Param optional; default `1` preserves today's response |
| `GET /v1/rankings?category=&page=` | `browse` | Phase 3 |
| `GET /v1/search/trending` | `browse` | Phase 3 |
| `GET /v1/addons/live/countries` | `addon-live-tv` | Mounted only when enabled |
| `GET /v1/addons/live/channels` | `addon-live-tv` | |
| `GET /v1/addons/live/channels/{id}` | `addon-live-tv` | |

Regenerate the Android Retrofit client (`mobile/android/openapi/generate.sh`) in the same
commit as the contract change, per `rules/05-api-contract.md`.

---

## 7. Fixtures — capture once, assert three times

There is one captured-payload convention today: `core/provider/moviebox/testdata/*.json`
(17 files, incl. `tab-operating.json`). iOS and Android tests inline their JSON.

For each new endpoint, capture **one** real response and reuse it verbatim:

- Go: `core/provider/moviebox/testdata/<name>.json`.
- Swift/Kotlin: paste the same bytes into the suite (`MovieBoxWireTest.kt` is the precedent).
  Do not hand-edit field names to fit a model — fix the model.

New captures needed:

| Fixture | Source |
|---|---|
| `play-related-rec-series.json`, `play-related-rec-movie.json` | Phase 1 |
| `tab-operating-{2,8,18,28,40}.json` | Phase 2 (40 must include `RANKING`) |
| `ranking-list-all.json`, `search-rank.json` | Phase 3 |
| `tv-country-list.json`, `tv-channel-list-IN.json`, `tv-channel.json`, `tv-channel-list-GB-empty.json` | Add-on B |
| `play-info-v2-*.json`, `resource-v2-*.json` | Add-on A spike |

**Redact before committing:** strip `signCookie`, absolute CDN URLs → `https://cdn.invalid/…`,
tokens. The decoy fixture (`play-info-decoy.json`) is the precedent for keeping a real
shape with a fake URL.

---

## 8. Parity rows (`docs/PARITY.md`, same commit as the feature)

| Feature | iOS | Android | Notes |
|---|---|---|---|
| Detail: "More like this" | ⬜→✅ | ⬜→✅ | Phase 1 |
| Home vertical chips | ⬜→✅ | ⬜→✅ | Six defaults, scrollable |
| Ranking screen + category chips | ⬜→✅ | ⬜→✅ | Phase 3 |
| Search empty state: hot searches | ⬜→✅ | ⬜→✅ | Phase 3 |
| Add-on: Live TV (flag-gated) | ⬜→🟡 | ⬜→🟡 | Only when the flag ships |
| Add-on: playback v2 shadow | ⬜→🟡 | ⬜→🟡 | Lab toggle, after the gate |

`🟡` while an add-on is behind a default-off flag; `✅` only if it becomes always-on.

---

## 9. Explicitly out of scope

Account/VIP sync, watch-party/rooms, comments, messages, games, lottery, P2P seeding,
`X-Forwarded-For` or any egress spoofing, sports playback (no streams proven), and any
filter UI built from `FILTER` rows. Each is either a different product (social), a
contract risk (spoofing), or unproven (sports, filters).

---

## 10. Risks and honesty list

1. **Three implementations.** Phase 1–3 triple the decode surface. Mitigation: one fixture
   per endpoint, and the shared-shaped `models.Subject` already carries the fields.
2. **Undocumented gateway.** TabIds and row types are inferred from live responses, not a
   spec. A deployment can change them. Mitigation: unknown row types are skipped, never
   fatal; a tab that returns zero rows shows an inline empty state.
3. **Live TV streams are third-party** (Google DAI, smartplaytv, …). Playback is unproven on
   a real device, and some countries are empty by design. Add-on B is the only item that
   needs a product/geo decision — and it is deletable.
4. **`filter-items`** returns a filter schema whose result mapping is unverified. Do not
   build Browse on it in this plan.
5. **`search/v2`** looks newer but returns grouped empties; v1 stays. If v2 starts returning
   `totalCount > 0` with better grouping, revisit as a separate change.

---

## 11. Open questions

1. Live TV: ship it at all once the flag exists, or keep it as a spike-only add-on that
   never reaches users until a device playback check passes?
2. Should the Home chip list be a compile-time constant (recommended for v1) or immediately
   server-driven, since the backend already serves UI config?
3. Does the v2 spike write an ADR before or after the shadow run? Recommendation: after —
   the ADR needs the shadow numbers.
4. `MUSIC_CHARTS` on tab 38: ignore forever, or map to a "soundtracks" rail later?
5. Where does "Rankings" live in navigation — a Home entry point, or a Search tab? Affects
   both surfaces equally.

---

## 12. Execution order

`Phase 0 → Phase 1 → Add-on A (spike + ADR gate) → Phase 2 → Phase 3 → Add-on B`

Phase 1 first because it is the cheapest visible win and exercises the three-way decode
with one new endpoint. Add-on A early because its result may improve every playback surface.
Add-on B last because it is the only item that needs a product call.

Per `AGENTS.md` §2, before starting: `node tasks/bin/tasks.mjs register …`, one task per
phase (plus one per add-on), and `docs/PARITY.md` updated in the same commit as each phase.

---

## 13. Implementation notes — tightened against `rules/`

Phase 1 shipped (`GET /v1/detail/{id}/related`, both surfaces). These are the points where the
plan above was changed to satisfy the repo's rules rather than lifted literally.

| Plan wording | Change | Rule |
|---|---|---|
| "`Related(ctx, subjectID)` in `core/provider/moviebox`" | Also declared `catalog.Relateder` as an **optional** capability instead of a new `provider.Provider` method | Adding to `Provider` forces StreamHype and the demo catalog to grow a method they cannot honour. `rules/00` (no speculative surface) and "no loss" |
| "accept both shapes, the same tolerance `cards()` already applies" | One decoder per surface, reused: Go `tabSubject`, Swift `HomeSubject.cards`, Kotlin `MovieBoxWire.searchItems` | `rules/00` DRY; a second tolerant decoder is a second place to drift |
| "a title with no relation does not error" | The **catalog** answers `[]` when no provider models relations; a failing provider falls through to the next. Only when every capable provider errors does the call fail | `rules/00` fail loud; an absent feature is not an error and an error is not an absence |
| (not stated) | An entry without a `subjectId` is dropped — the live list contains one. Pinned by fixtures on all three decoders, and by a Swift test that first caught the bug | `rules/06`; the fixture is the smallest failing case |
| (not stated) | The rail is fetched after the page is usable (`load` → `loadRelated`); a failure hides the rail | Trade-off, stated: the rail is secondary, so it never blanks the title. It is not retried on the same visit |
| "Regenerate the Android Retrofit client in the same commit" | Done (`mobile/android/openapi/generate.sh`); the generator maps the response to the existing `Search200Response` shape | `rules/05` contract-first |
| "capture one real response" | **Not done here.** `testdata/play-related-rec-series.json` is transcribed from the shapes recorded in §1.1 (nine entries: wrapped, flat, and one id-less) with CDN URLs redacted to `cdn.invalid`. It pins the parser, not the live contract | Honesty: a fixture must not be presented as a capture it is not |

Still open, in plan order: Phase 0 (identity hardening), Phase 2 (Home verticals), Phase 3
(rankings + hot searches), Add-on A (playback v2 spike), Add-on B (Live TV). Tasks are registered;
none of them has code yet.
