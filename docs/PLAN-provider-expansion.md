# Plan — provider expansion probe (T-061)

Status: **probe complete, 2026-12-15.** Throwaway probes lived in `/tmp` (not in the
repo). No app code was written. Decision per provider:

| Provider | Session bootstrap | Catalog page | Play-info with streams | Captions | Signed request buildable from public code | Verdict |
|---|---|---|---|---|---|---|
| AniFam | not required (public JSON API) | **200** — `GET https://anifam.net/api/v1/app/home` returns 9 rails (`spotlight`, `trending`, `latest`, …); `/api/v1/app/browse?page=1` returns items | **yes** — detail `/api/v1/app/anime/9062`, episodes `/api/v1/app/anime/9062/episodes`, `POST /api/v1/app/episodes/135414/play` returned an HLS `master.m3u8` with 1080/720/360 qualities and media headers | **yes** — the same play payload carries `subtitles[]` (`lang`, `label`, `url`, English included) | yes — only static headers (`x-app-version: 20`, `x-app-platform: android`, `accept: application/json`); no signature or account needed for catalog/play | **BUILD** |
| MX Player | not required for catalog | **200** — `GET https://api.mxplayer.in/v1/web/home/tab/87c3ddc974dcf12294e9412bec44b097?device-density=2&platform=com.mxplay.desktop&content-languages=hi,en&kids-mode-enabled=false&userid=<uuid>` returns `sections[].items[]` (Campus Beats, Campus Diaries, …) | **no** — `GET /v1/web/detail/video?type=episode&id=baa7c3cc…` answered 200 with a title but `stream: null`; `type=tvshow/movie/video` returned HTTP 400/null data. Anonymous web play-info is not exposed | not reachable — `stream` is null; the client parses captions from the HLS manifest only after a stream exists | yes — public web API, no signature, but the play response does not carry a playable source anonymously | **DENY** (re-probe if an authenticated web play path is found) |
| Castle | **200** — `GET /v0.1/system/getSecurityKey/1?channel=IndiaA&clientType=1&lang=en-US` returns `{"code":200,"data":"ZkpBVG0qa2dmSg=="}` on `api.hwnou.com` and `api.castlemov.in` | **yes** — the security key + public JNI suffix (`T!BgJB`) derives a 16-byte AES key; `film-api/v0.1/category/home?locationId=1001&mode=1&page=1&size=30&…` decrypted to 25 rows | **not proven** — the row id is a shelf id, not a movie id; the movie detail (`film-api/v1.9.9/movie?movieId=…`) answered `Movie doesn't exist` for the id tried, and `getVideo2` needs a movie/episode id plus the APK sign key. No playable source was captured in this probe | unproven (only returned inside `getVideo2`) | yes — the AnyFilm client source contains the key derivation, `APK_SIGN_KEY` and the MD5 query signing used by library calls; but the play chain needs a further movie-id probe | **DENY for now** (gate not passed: play-info not proven) |

## Evidence details

### AniFam (2026-12-15, live)

- `GET https://anifam.net/api/v1/app/home` (`accept: application/json`,
  `x-app-version: 20`, `x-app-platform: android`, `user-agent: okhttp/4.12.0`)
  → 200, keys `spotlight, trending, latest, new_releases, top_airing, most_popular,
  completed, top_movies, top10`.
- `GET /api/v1/app/browse?page=1` → 200, items start `{id:5974, slug:"wushen-zhuzai", …}`.
- `GET /api/v1/app/anime/9062` → 200 detail (`Cyberpunk: Edgerunners 2`, genres, synopsis).
- `GET /api/v1/app/anime/9062/episodes` → 200 episode list (`id:135414, number:1, …`).
- `POST /api/v1/app/episodes/135414/play` with `{}` → 200:
  `sources[0] = {kind:"hls", server:"AniFam", url:"https://hls.dramahot.top/…/master.m3u8",
  qualities:[{height:1080},{height:720},{height:360}], subtitles:[{lang:"en",label:"English",url:…}]}`.
- No registration/login was required for any of the steps above; catalog, play and
  captions are anonymous. DRM/ClearKey is not part of this provider's response.

### MX Player (2026-12-15, live)

- `GET https://api.mxplayer.in/v1/web/home/tab/87c3ddc974dcf12294e9412bec44b097?…`
  with `Referer: https://www.mxplayer.in/` → 200, ~318 KB, `sections[].items[]`
  with `id`, `type:"tvshow"`, `title`, `firstVideo`.
- `GET /v1/web/detail/video?type=episode&id=baa7c3cc4c06563656bb7b2a8081fbf8` → 200,
  `title:"The Return"`, `type:"episode"`, **`stream:null`**.
- `GET /v1/web/detail/video?type=tvshow&id=d146c3f5…` → 400 with null fields.
- One DNS lookup for `api.mxplayer.in` failed transiently during the probe; the
  successful call above is the recorded result.

### Castle (2026-12-15, live)

- `GET https://api.hwnou.com/v0.1/system/getSecurityKey/1?channel=IndiaA&clientType=1&lang=en-US`
  → `{"code":200,"msg":"OK","data":"ZkpBVG0qa2dmSg=="}` (same on `api.castlemov.in`).
- Derived key: `base64(data)` = `fJATm*kgfJ`, append public `JNI_SUFFIX = "T!BgJB"`,
  take first 16 bytes → `fJATm*kgfJT!BgJB`; AES-128-CBC with the same 16 bytes as IV
  decrypted `film-api/v0.1/category/home?locationId=1001&mode=1&page=1&size=30&channel=IndiaA&clientType=1&lang=en-US&packageName=com.external.castle`
  into `{"code":200,"data":{"page":1,"pages":1,"size":30,"total":25,"rows":[…]}}`.
- Row `id`s are shelf ids (e.g. `5661125979266048`); asking
  `film-api/v1.9.9/movie?movieId=5661125979266048` answered
  `{"code":500,"msg":"Movie doesn't exist"}`. The AnyFilm client reads item ids from
  each row's `content` list, which was not extracted before the probe stopped.
- `ClearKeyHelper.kt` exists in AnyFilm for other providers; no DRM was observed in
  the Castle catalog response. The client's `getVideo2` POST needs
  `APK_SIGN_KEY = "ED0955EB04E67A1D9F3305B95454FED485261475"` and a real movie/episode id.

## Outcome

- Register an implementation task for **AniFam only** (catalog, detail/episodes, play,
  captions; plain public API, no signing constant copied).
- **MX Player** and **Castle** stay denied until a probe records one play-info with a
  playable stream and caption availability. Do not write adapters for them.
