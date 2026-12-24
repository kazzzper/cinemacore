# Plan — Resource detectors: downloads section + Search screen

Status: **Phases 0–4 implemented behind a default-off setting; not committed yet.** Written 2026-12-24.
Scope: `core/resources/*`, `cmd/cinemacore`, `server/`, `contracts/openapi.yaml`,
`mobile/ios/CinemacoreCore`, `mobile/ios/Cinemacore`, `mobile/android/app`,
`docs/PARITY.md`.

Read alongside [`PARITY.md`](PARITY.md), [`ARCHITECTURE.md`](ARCHITECTURE.md) and
[`PLAN-gateway-feature-expansion.md`](PLAN-gateway-feature-expansion.md) (same
evidence-first format).

---

## 0. Problem

Cinemacore can play what MovieBox gives it. It cannot find **download files**.
Thenkiri hosts DownloadWella download pages for many titles. We want to:

1. Register resource detectors as an optional capability, not a playback provider.
2. Show detected downloads in the **Downloads section**.
3. Show more detected resources on the **Search screen** too.

A detector is a small plugin that answers one question: "which downloadable files
exist for this title?" It never returns a playable stream and never plays in the
player.

## 1. What evidence we have (from earlier probes)

| Fact | Value |
|---|---|
| Source site | `thenkiri.com` (WordPress). `/wp-json/wp/v2/posts` returns 200 and `X-WP-Total: 7541`. |
| Links in posts | 82 "Download Movie/Episode" buttons in 30 recent posts all point to `downloadwella.com`. |
| Gate page | `https://downloadwella.com/<code>/<filename>.html` (XFileSharingPro). |
| Gate form | Fields `op=download2`, `id`, `rand`, `referer`, `method_free`, `method_premium`. Sets `affiliate` cookie. |
| Final link | `https://dwbe01.downloadwella.com/d/<token>/<filename>.mkv`. |
| Final link life | "This direct link will be available for your IP next 15 hours". Bound to the client IP. |
| Final file headers | `200`, `application/octet-stream`, `Content-Disposition: attachment`, `Accept-Ranges: bytes`. Sample size 457,539,301 bytes. |
| Gate cost | POST took 1.3–4.2 s from our measurement host; the page loads 3 ad scripts. |
| Hosting | IPs in `80.82.0.0/16` (AS202425, Amsterdam NL); nameservers at Njalla; no CDN seen. |
| Not measured | Real transfer speed and free-user throttling. Needs a byte download and user approval. |

Result of these facts:

- The detector returns the **gate page URL**, never the direct link.
- The final link must be resolved **on the device**, because it is bound to the
  device IP for about 15 hours. The gateway must not resolve or proxy it.
- A device resolver reads the gate form and POSTs it. No WebView and no ad
  scripts are needed.

## 2. What ships

| # | Item | Size | Where |
|---|---|---|---|
| 0 | Contract + fixtures | S | `contracts/`, `core/resources/.../testdata/` |
| 1 | `core/resources` core + `thenkiri` detector + server route | M | `core/resources/*`, `server/`, `cmd/cinemacore` |
| 2 | Downloads section UI + device gate resolver | M | iOS + Android |
| 3 | Search screen detector results | S | iOS + Android |
| 4 | Speed policy and hardening | S | Resolver + downloader |

Order: **0 → 1 → 2 → 3 → 4**. Phase 3 reuses the Phase 1 route; it does not need a
new backend call.

## 3. Core design

### 3.1 Package layout

```
core/resources/
  detector.go        Detector interface + registry
  downloadwella/     gate page parser (form fields, direct-link page)
  thenkiri/          WordPress search -> post -> DownloadWella gate links
  thenkiri/testdata/ redacted fixtures
```

Add `CINEMACORE_RESOURCES=thenkiri` in `cmd/cinemacore/main.go`, next to
`CINEMACORE_PROVIDER`. Default empty = off. When off, the server does not mount the
route, makes no network call, and the apps show nothing new.

### 3.2 Detector interface (Go)

```go
type Request struct {
    Title   string
    Year    int
    Season  int
    Episode int
    Kind    string // "movie" | "series"
}

type Detector interface {
    ID() string
    // Find returns gate-page URLs for matching files. Empty is not an error.
    Find(ctx context.Context, req Request) ([]models.ResourceDetector, error)
}
```

Extend `ResourceDetector` in `core/models/models.go` and `contracts/openapi.yaml`:

| Field | Required | Meaning |
|---|---|---|
| `resourceId` | yes | Stable ID: detector ID + gate path. No token. |
| `name` | yes | File name or label, e.g. `1080p WEBRip mkv`. |
| `provider` | no | `thenkiri` |
| `kind` | no | `download` |
| `url` | no | Gate page URL. Never the direct link. |
| `quality` | no | `1080p`, `720p`, `480p`, … |
| `size` | no | Bytes or human label if the page gives one. |
| `season`, `episode` | no | Parsed from `SxxEyy` in the file name. |

MovieBox output does not change: it still fills only `resourceId` and `name`.
`kind` is `"download"`; this is different from `KindWeb = "web"` for embeds.

### 3.3 New endpoint

```
GET /v1/resources?title=&year=&season=&episode=&kind=
```

Response:

```json
{ "items": [ ResourceDetector, ... ] }
```

Rules:

- Empty `items` is a normal answer, not an error.
- A failing detector is logged and skipped; only an all-detector failure is a 5xx.
- Matching: clean the title, search WordPress, verify title and year in the post,
  parse `SxxEyy` from the file name, cap at 20 results, cache for 10 minutes,
  timeout 8 s per upstream call (a live search plus post page took 3.6 s).
- The server does not follow the `downloadwella.com` gate and does not request
  the direct file.
- Contract-first: regenerate the Android client with
  `mobile/android/openapi/generate.sh` in the same commit.

### 3.4 Device gate resolver (Phase 2)

Shared algorithm, ported to Swift and Kotlin:

1. GET the gate page with a browser-like User-Agent and the gate page as Referer.
2. Read the form inputs: `op=download2`, `id`, `rand`, `referer`.
3. POST those fields with the cookie the gate set (`affiliate`).
4. Parse the "download" link from the answer page.
5. Check that it points at `*.downloadwella.com/d/…` and has the expected file
   extension.
6. Hand the direct URL plus Referer and User-Agent to the existing download
   engine. Never store the direct URL across app restarts (it expires).

Gate parsing lives in `core/resources/downloadwella` and has fixtures for both
pages (gate HTML and direct-link HTML). Swift and Kotlin ports share the same
test vectors.

## 4. Where it shows in the app

### 4.1 Downloads section (Phase 2)

The Downloads screen keeps the local queue as it is today. Add one new area:

- **"Find downloads"** entry at the top of the Downloads screen (behind the flag).
- It has a small search field: title, optional year, optional season/episode.
- Results show one row per resource: name, quality, size, and a **Download**
  button. The button resolves the gate on the device and then starts the
  existing download engine.
- A result tap opens the title detail if we can match it; this is optional for
  Phase 2.
- Empty result: "No download files found for this title." This is a normal
  state, not an error toast.
- If a download URL expires, the row offers **Refresh link** (runs the resolver
  again). Do not auto-retry in a loop.

The existing queue, sort, grouping and storage footer do not change.

### 4.2 Search screen (Phase 3)

Search keeps its current results. Behind the same flag, add a second result
area under the poster grid:

- Header: **"Downloads"** with a count.
- When a search returns titles, run one `GET /v1/resources` for the top result
  (or for each top-N result, capped at 3) and show matching rows.
- Each row shows the title it belongs to, the file name, quality, and a
  **Download** action. The action can jump to the Downloads screen with the
  resource preselected, or start the download directly.
- Tapping a row's title opens the existing detail screen.
- If the query has no detector hits, the area is hidden (no empty box under
  every search).
- Search with an empty query is unchanged: trending and recent stays as today.
- One more detector can be added later by registering it in
  `core/resources`; the Search screen and the Downloads screen both list every
  enabled detector's results with no UI change.

### 4.3 Flag and Lab toggle

The feature ships behind a default-off flag. When the flag is off:

- no `/v1/resources` call,
- no "Find downloads" entry,
- no Downloads area on Search.

Add an assertion test for zero network calls with the flag off, per the add-on
contract in `PLAN-gateway-feature-expansion.md` §3.

## 5. Phases and acceptance

### Phase 0 — Contract + fixtures (S)

- Add the new `ResourceDetector` fields and `GET /v1/resources` to
  `contracts/openapi.yaml`, additive only.
- Regenerate the Android client.
- Capture and redact fixtures: WordPress search JSON, one post HTML, one gate
  page, one direct-link page. Strip tokens, cookies and query signatures.
- Acceptance: `openapi` validates; Android generation succeeds; fixtures contain
  no real tokens.

### Phase 1 — Core detector (M)

- `core/resources` registry + `thenkiri` + `downloadwella` parser.
- Wire `CINEMACORE_RESOURCES=thenkiri` in `cmd/cinemacore/main.go`.
- Add `GET /v1/resources` in `server/server.go`.
- Acceptance: with a fixture server / recorded responses, the route returns the
  expected file list for a movie and for one series episode; unknown titles
  return `[]` with 200; flag off means the route is not mounted.

### Phase 2 — Downloads section + device resolver (M)

- Gate resolver in Swift and Kotlin, sharing test vectors with Go.
- "Find downloads" area in the Downloads screen on both platforms.
- Wire the resolved URL into the existing download engines.
- Acceptance: a real gate page resolves on both devices to a URL whose HEAD
  returns 200 with `Content-Disposition: attachment`; a download starts, pauses
  and resumes; an expired link shows **Refresh link**; no WebView is involved.

### Phase 3 — Search screen area (S)

- Downloads block under search results, capped to top 3 results.
- Hidden when there are no hits.
- Acceptance: a search with a known title shows the same rows as the Downloads
  screen for that title; a search with no hits shows no Downloads box; flag off
  removes it entirely.

### Phase 4 — Speed policy and hardening (S)

- Measure transfer speed with a small range request (needs user approval,
  e.g. 8 MB). Decide single-stream vs. ranged segments from that data only.
- Cap concurrent detector calls and retries. Add rate-limit backoff for 429/403.
- Never log final direct URLs or gate cookies. Log only detector ID, resource
  ID and status.
- Acceptance: a 5-minute soak with the flag on does not exceed the upstream
  call cap; logs contain no direct URLs.

## 6. Guardrails

1. Detector returns gate pages only. No direct link leaves the gateway.
2. No gateway download proxy. All file bytes go from the file host to the device.
3. Do not play these links in the player. Emit `kind: "download"`; the playback
   policy keeps rejecting web embeds and download-only rows as streams.
4. Legal review is required before this ships to users. The site hosts full
   movie files without a clear licence. Until then the flag stays off.
5. Show a short notice in the Downloads area: files come from a third-party site
   and may be slow or unavailable.
6. No bypass of the gate's ads or timers. We only read the form the page already
   serves to a normal browser.
7. Deleting the feature = remove `core/resources`, the flag, the route and its
   contract tag. The app returns to today's behavior.

## 7. Parity and tests

| Feature | iOS | Android | Notes |
|---|---|---|---|
| Downloads: "Find downloads" + results | ⬜ | ⬜ | Phase 2, flag off = hidden |
| Device gate resolver | ⬜ | ⬜ | Shared vectors with Go parser |
| Search: Downloads block | ⬜ | ⬜ | Phase 3, capped at 3 titles |

- Shared vectors: `contracts/resource-gate-vectors.json` (gate form fields + answer
  link, redacted) asserted by Go, Swift and Kotlin, like `signing-vectors.json`.
- Unit tests: title cleaning, year match, `SxxEyy` parse, 20-result cap, 10-minute
  cache, empty result, failing detector skipped, flag-off zero calls.
- Update `docs/PARITY.md` in the same commit as each phase.
- Register tasks with `node tasks/bin/tasks.mjs register`, one per phase.

## 8. Risks

| Risk | Mitigation |
|---|---|
| Direct links are IP-bound and expire (~15 h) | Resolve on the device at download time; store only the gate URL; Refresh link on failure |
| Site changes its HTML or gate script | Parser is fixture-pinned; failure returns empty with a log line, never a crash; resolver stops with a clear message |
| Slow or throttled downloads | Do not promise speed; measure first (Phase 4); show real progress and ETA from the existing engine |
| Legal and content risk | Flag off by default; legal review before release; third-party notice in the UI |
| Detector adds load on a small host | 10-minute cache, 3 s timeout, 20-result cap, call cap and backoff |
| More detectors make Search noisy | Search block is capped to 3 titles and hidden when empty; Downloads screen is the full list |

## 9. Open questions

1. In the Downloads section, should "Find downloads" be a separate entry at the top
   of the screen, or a button on each empty title page that jumps to Downloads?
2. On the Search screen, should a Download row start the download right away, or
   open the Downloads screen with the row preselected?
3. On Search, should detectors run for the top 3 titles automatically, or only
   after the user taps a "Find downloads" chip?
4. Do we have the legal review result, or do we build Phase 1 behind the flag now
   and keep it internal?
5. Is the 8 MB range speed test approved for Phase 4?

## 10. Implementation notes (2026-12-24)

- Flag lives in the existing settings documents: `resourceDetectorsEnabled` (AppSettings / LibrarySettings), default false, toggled in Playback preferences on both platforms. Off means the panels are absent and `findResources` returns early.
- The DownloadWella parser and the Swift/Kotlin resolver share `contracts/resource-gate-vectors.json` (redacted gate code/token). Go, Swift and Kotlin tests all read that file.
- Upstream timeout is 8 s, not 3 s: a live WordPress search plus post page took 3.6 s.
- Phase 4 hardening: at most 2 concurrent upstream calls per detector and one bounded retry after 429/403 (`retryWait`, 1 s). No logs contain direct URLs.
- The 8 MB range speed test was **not** run: it downloads media bytes and needs explicit approval. The download stays a single stream until that test is done.
- Device checks (real gate resolve, queued download, UI layout) are still pending; unit tests and builds cover the parsers and compile paths.
