# Platform parity — iOS ⇄ Android

The live matrix behind [rule 09](../rules/09-platform-parity.md). Every user-visible feature gets a
row; a change to a feature updates its row in the same commit.

Legend: **✅** shipped · **🟡** partial / different behaviour · **⬜** missing (parity task linked)

| Feature | iOS | Android | Notes |
|---|---|---|---|
| Splash + app icon | ✅ | ✅ | Icon and in-app logo are the glass mark from `public/icon.jpg` (iOS 1024² opaque; Android adaptive foreground + legacy round/square). Boot, onboarding and Settings draw the same glass logo image, never the old code-drawn mark. Launch is never gated on the network; the bundled 4 s clip belongs to onboarding, not to every launch |
| First-run onboarding | ✅ | ✅ | Three pages (clip + pitch, how the app works, catalogue choice between MovieBox Normal and Stream Hype Web). Shown once behind a persisted flag, skippable, Reduce Motion gets the poster; the chosen source resolves after the flag is written |
| Launch that cannot hang | ✅ | ✅ | Home-shaped skeleton while the catalogue resolves, *Connecting…* after 1 s, Retry after 8 s; a screen load past 6 s grows a "Still loading. This can take a moment." pill with a spinner and Retry |
| Failure copy names the cause | ✅ | ✅ | *Network isn't available* with a **Go to Downloads** button and retry, *The server is slow* with retry; the generic headline is reserved for failures with no better explanation |
| Source picker (MovieBox Normal / Stream Hype Web / Gateway) | ✅ | ✅ | The bundled demo catalog is removed on both platforms. When no source answers, the app keeps an unavailable catalog and shows the offline state + Go to Downloads. The switch lands on the chosen mode without a relaunch: the resolve runs on the app scope, an in-flight launch resolve cannot overwrite it, and a source that does not answer is reported in Source & Server Hub with a retry |
| Provider switch keeps navigation | ✅ | ✅ | Screens re-key on `repositoryGeneration` |
| Responsive layout + safe areas | ✅ | ✅ | Both respect system bars and cutouts; Android adds safe drawing insets on onboarding and boot, swaps the bottom bar for a scrollable navigation rail at ≥ 600 dp, caps Settings/onboarding width, keeps bottom-nav labels on one line at 320 dp, wraps Detail metadata chips, caps Search suggestion pills, and keeps chips and remove buttons at a 48 dp touch target |
| Home rails + featured | ✅ | ✅ | |
| Home hero (editorial art, FEATURED, Play / Save / Details) | ✅ | ✅ | One hero composition on both: 300 pt art, double scrim, serif title, red Play, outlined save and info actions |
| Search remembers recent queries | ✅ | ✅ | Device-local only (UserDefaults / SharedPreferences), newest first, de-duplicated, eight entries, clearable |
| Visual system (Netflix-style) | ✅ | ✅ | Pure black canvas, `#141414` surfaces, red reserved for CTA/progress, green for ratings/resume, white/`#B3B3B3` text, one bold sans family, flat background; `docs/DESIGN.md` |
| Season entry offers the saved episode | ✅ | ✅ | Opening a season of a series in progress shows a Continue card (`S1E4 · N min left`) that resumes the stored position; only that season is offered, and a finished title is not |
| Settings: clear watch history / recent searches | ✅ | ✅ | Both wipe device-local state and refresh the Home rail |
| Home: Continue Watching rail | ✅ | ✅ | App-owned: built from the device's resume points, newest first, one row per title, and resumable only. A provider session cannot remove it. Listed as a flag in Manage categories, so it can be hidden and re-enabled |
| Home rail order + hidden rails | ✅ | ✅ | The saved Manage categories order now applies on Home on both platforms (it used to be stored but ignored) |
| Home pull-to-refresh | ✅ | ✅ | iOS `.refreshable`; Android `PullToRefreshBox` — the reload icon is gone |
| Search + suggestions | ✅ | ✅ | |
| Detail: seasons, episodes, dub switch, download | ✅ | ✅ | Per-episode download button on both. Playback requests use the loaded detail subject (with its dub list), and iOS stored-row playbacks resolve the catalogue detail once, so movie and History dubs stay available |
| Detail: "More like this" | ✅ | ✅ | `GET /v1/detail/{id}/related`; one shared decode per surface, rail hidden on an empty list, an entry without an id is dropped |
| Rankings screen (`GET /v1/rankings`) | ✅ | ✅ | Numbered rows with the source's category chips; a late answer for another chip is dropped. Reachable from Search's idle state |
| Trending search words (`GET /v1/search/trending`) | ✅ | ✅ | Chips above Recent in Search's idle state; a failure hides the block instead of showing an error |
| Downloads: queue, pause/resume, local playback | ✅ | ✅ | Android `DownloadService` (foreground dataSync). A missing `Accept-Ranges` header on `HEAD` is no longer read as "cannot resume"; only an explicit `none` or a ranged request answered with `200` restarts from zero, so pause, network drop and relaunch keep the `.part` prefix |
| Resource detectors: Downloads "Find downloads" | ✅ | ✅ | Opt-in setting, default off (off = no panel, no request). Searches a title with optional year/season/episode, lists detector gate links, resolves the gate on the device and queues the direct file through the existing download engine. Third-party notice shown |
| Resource detectors: Search screen Downloads block | ✅ | ✅ | Same setting. Runs detectors for the top 3 search results, shows up to 3 files per title, hides the block when empty, and queues a download through the same device gate resolver |
| Downloads: library, seasons, and episodes | ✅ | ✅ | A series is one row that opens its seasons and episodes, Netflix-style; iOS shows a flat title library with an inline season picker, Android keeps its grouping menu. An old stored "ungrouped" default is migrated once. |
| Progressive playback of an in-progress download | ✅ | ✅ | iOS: loopback range server over `.part` that waits for the prefix to reach the requested range, keeps serving the finished file to a player already reading it, and grows `.part` in 8 MiB chunks; Android: segmented downloads append completed ranges into `.part` in order, a moov-aware readiness check exposes Play on the in-progress row, and a growing file source parks at the committed end, falling back to the network copy if the prefix stalls. Readiness never depends on a known total size. iOS retries a failed or moov-less metadata probe up to four times with a growing delay instead of never retrying |
| Default video quality (Auto / H.264 first / 2160p / 1080p / 720p / 480p) | ✅ | ✅ | Persisted per device (library document / `settings.json`); decides the first rendition on the next playback. A source without that rung falls back to the next best copy; resolution preferences never overshoot the wanted rung. A 2160p preference keeps the 4K rung first while Auto still opens at or below 1080 |
| A finished download starts without a provider round trip | ✅ | ✅ | Both check the queue first and open the file; Android used to ask the provider first, so a downloaded episode waited and failed offline |
| A download opens straight on the picture | ✅ | ✅ | iOS presents a downloaded title/episode as a full-screen player instead of pushing it into the tab's navigation stack, where it could sit behind the list until the viewer navigated back |
| StreamHype embeds cannot navigate to advertising | ✅ | ✅ | iOS: content-blocker rules for the ad/tracker hosts plus `window.open`/`top` stubs. Android: no popup windows, ad hosts and ad paths denied, cross-origin anchor clicks stopped in the page, and after playback starts a main-frame navigation to another site is refused |
| Download quality choice before queueing | ✅ | ✅ | iOS resolves the episode's ladder and shows it in a sheet; Android `DownloadQualityDialog` |
| StreamHype resume position | ✅ | ✅ | Both inject a seek/report script into the embed and store the position with native resume rows. The seek is re-asserted on every media event and by a short poll, because embed players create or reload their `<video>` and overwrite a single `loadedmetadata` seek |
| `hev1` container repaired before a failed item is blamed | ✅ | n/a | Media3 reads `hev1` as served, so Android needs no rename. iOS also repairs a measured `hev1` sample entry at once on a direct file, instead of waiting for the picture watchdog, so the blank picture does not appear before the reload |
| History | ✅ | ✅ | |
| Watchlist | ✅ | ✅ | Sortable by date added, title, year or rating with an ascending/descending choice; the sort is persisted in settings and ties break by title then id, with missing year/rating last |
| Manage categories | ✅ | ✅ | |
| Settings (source, TMDB key, playback prefs, about) | ✅ | ✅ | Version row: copying shows a transient "Copied" checkmark for 1.5s instead of replacing the version forever |
| Local feature flags gate the app | ✅ | ✅ | Feature tracking switches are preferences: turning off Search/Watchlist/Downloads removes the tab, History/Manage Categories leaves Settings, and downloads leaves the detail screen. A tab whose feature is switched off while open falls back to Home |
| Screen re-entry keeps loaded content | ✅ | ✅ | Detail / Watchlist / History load once per holder and only refresh on pull, so leaving and returning no longer blanks the page behind a spinner |
| Docs | ✅ | ✅ | |
| Lab: gate previews + gateway version probe | ✅ | ✅ | |
| Feature tracking (local registry + screen) | ✅ | ✅ | Same feature ids on both |
| Native playback (Media3 / AVPlayer) | ✅ | ✅ | |
| Quality, audio/dub and speed selection | ✅ | ✅ | |
| Resume position | ✅ | ✅ | |
| Picture in picture | ✅ | ✅ | Android: PiP from Playback Options; Back never enters PiP. iOS: the sheet dismisses before PiP starts, which waits for `isPictureInPicturePossible`, so PiP now starts from fullscreen too; leaving the foreground waits briefly for automatic PiP before pausing |
| Fullscreen chrome geometry (no resize on hide) | ✅ | ✅ | |
| Edge scrubbing for brightness / volume | ✅ | ✅ | |
| Double-tap seek + skip pill | ✅ | ✅ | |
| Lock (controls hidden, timed unlock) | ✅ | ✅ | |
| HTML5 fullscreen host for web streams | ✅ | ✅ | |
| StreamHype web playback | ✅ | ✅ | Android pins the embed's root height to the measured viewport (WebView reports a 0 CSS viewport height) |
| Tap toggles the web player chrome | ✅ | ✅ | Own touch listener observes without consuming |
| Provider subtitles | ✅ | ✅ | |
| CC availability indicator in the player chrome | ✅ | ✅ | A CC control and details chip show checking / available / none across provider, community and downloaded tracks, independent of whether a track is on. Tapping opens the subtitle picker (iOS opens its Subtitles tab) |
| Provider source resolution past collection page 1 | ✅ | ✅ | The UGC collection is ordered and longer than one page (One Piece: 1155 items), so page one alone stranded every episode after the fiftieth; both surfaces now follow the pager and ask the resource listing for `perPage=20`, the largest the cluster accepts (50 is HTTP 400). Shared recovery tests on both sides |
| Provider playback when `play-info` serves the update decoy | ✅ | ✅ | Three-rung ladder on both surfaces, Go core the reference: (1) a TV BFF rung — `/wefeed-tv-bff/subject/play-info/v2` on the TV host pool with the `com.community.mbox.tv`/1.2.3.1113 identity and its own visitor-login — recovers titles whose mobile play-info answers only the decoy, and replaces a mobile stream whose longest usable duration is a short preview (≤960 s) with the TV full cut; (2) the H5 web-play rung, with the domain pool now led by `h5-api.aoneroom.com` and the `movieboxhd.net` origin/referer (123moviesfree.club answers 404 for detail since 2026-12), raw-byte `x-fetc-url` (`h5sec` + `0xA0`) and `x-fetch-thief` (`everyday` + `0xA0`) headers, the slug from `/wefeed-h5api-bff/detail`, decoy clips rejected, and the domain referer carried on playback and download; (3) UGC/resource recovery unchanged as the native fallback. Live-verified: TV 40/40 and H5 40/40 on home-rail titles, including the 2026 Harry Potter series both previously failed |
| Community subtitles (keyless, OpenSubtitles v3) | ✅ | ✅ | Ported with the same fixtures: Cinemeta id lookup, episode-marker guard, ranking |
| Community captions on a playback opened from History | ✅ | ✅ | iOS stores the show title (not the composed player title) and resolves the catalog subject for the year; Android already records the detail subject |
| Downloads carry their captions | ✅ | 🟡 | iOS archives provider tracks, else the community ones the player would show, scoped per episode, and backfills after a background completion; Android archives provider tracks only — T-039 |
| Series subtitles keyed by the playing episode's resource id | ✅ | ✅ | |
| Episode-scoped subtitle cache | ✅ | ✅ | `SubtitleCache` scope `season:episode` |
| Default subtitle on start (English; community first on an episode) | ✅ | ✅ | |
| Subtitle delay (nudge ±0.1 s, ±30 s, persisted per title/language/source) | ✅ | ✅ | Applied at render time as `s = (m − offset) / rate`; the cue parser stays untimed and archived files keep their original timings. Android now draws cues itself because Media3 exposes no cue time-shift hook |
| Subtitle drift correction (two-point calibration, 0.90–1.10) | ✅ | ✅ | Nudges are recorded with the playhead; the farthest-apart pair gives `rate = span / (span − drift)`, offered as "Correct drift (±x%)" and never applied unasked. Samples under 60 s apart do not calibrate |
| Locked subtitle language + language-aware startup | ✅ | ✅ | `preferredLanguage` is now editable in Settings (it was stored but unwritable). With the lock on, a title with no track in that language starts with captions off rather than another language; without it, the preferred language still ranks the community listing |
| "More in <language>" community subtitles | ✅ | ✅ | Raises the addon read from the picker's ten to `max(existing + 15, 20)` and filters to the locked language |
| Caption overlay drawn by the app | n/a | ✅ | iOS already rendered its own cues; Android previously let Media3's `PlayerView` draw the mounted track. The Compose overlay matches the iOS spec (semibold, six lines, 62% black plate, clears the chrome) and keeps captions visible in PiP |

| Discovery feed (`GET /v1/discovery`) | ✅ | ✅ | Curated list from `daily-movie-rec`; one Home rail hidden when empty. One shared fixture (`contracts/fixtures/discovery.json`) read by Go, Swift and Kotlin tests |
| Provider caption search (`GET /v1/subtitles/search`) | ✅ | ✅ | Go route + shared fixture + iOS/Android decoders, repository methods and subtitle-picker search field; provider hits become ordinary tracks (T-063 done) |
| Browse filters and person pages (`GET /v1/filters`, `/v1/browse`, `/v1/person`) | ✅ | ✅ | Go routes + shared fixture + Swift/Kotlin matchers, filter chips and person screens (T-067 done) |
| Region lock-out (HTTP 451/403 → Locked) | ✅ | ✅ | Go classifier + single region resolver (`CINEMACORE_REGION`), server 451 `region_locked`; Settings region pill grid, session re-bootstrap, Locked message and Change region gate on both (T-066 done) |
| Live TV add-on (server) | ✅ | ✅ | Go addon + gated `/v1/addons/live/*` routes, contract and fixtures; default-off Live tab on both with country list, US paging, GB empty state and plain-HLS playback through the gateway or built-in provider; flag-off tab test and fixture decoders green (T-070 done) |
| OTT hub (T-068) | ✅ | ✅ | Settings entry opens one row per TMDB streaming service on StreamHype; empty services hidden and failed queries skipped; cards open the existing detail route |
| Stremio add-ons | ✅ | ✅ | Device-side protocol decoders and tests (`core/addons/stremio` + shared fixtures), Settings add-on store (Cinemeta preinstalled), catalog browsing and labelled streams; broken add-ons skipped and streams play via the direct-URL path with no gateway traffic (T-069 done) |
| Playback v2 shadow spike | n/a | n/a | Gate failed on live evidence; add-on deleted (ADR-0008) |
| Provider expansion probe (Castle/AniFam/MX Player) | n/a | n/a | Probe only, no app code; AniFam build, MX Player and Castle deny (`docs/PLAN-provider-expansion.md`) |

## Open parity work

| Gap | Task | Note |
|---|---|---|
| Community caption fallback when bundling a download on Android | T-039 | Provider-less titles download with an empty subtitle sheet offline |

## How to update this file

1. Change a feature on either platform.
2. Update its row here (status + note) in the same commit as the code.
3. If the other platform does not have it, register a parity task (`node tasks/bin/tasks.mjs add`)
   and leave the row **⬜** with the id.
4. On-device verification belongs in `tasks/progress/<agent>.md`; a row is not a substitute for it.
