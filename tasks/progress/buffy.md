# buffy

- 2026-10-23 — registered (freebuff)
- 2026-10-23 — added + claimed T-022 — StreamHype source: TMDB catalog + web-embed playback
- 2026-10-23 — added + claimed T-023 — captions must not resize the picture; downloads must queue a video rung

## T-027 — a slim picture in landscape, and a 720p pick that went blank

**Reported:** turning the phone sideways squashes the video into a thin band instead of filling the screen;
switching quality mid-episode to 720p gives a blank picture and then "falls to 360p".

### Root causes
1. Fullscreen was the *button's* state alone. Turning the phone rotated the window but left
   `isFullscreen == false`, so the screen kept the portrait stack — a 16:9 box sharing a `VStack` with the
   details scroll. In landscape there is no height left for that box, and the picture was squeezed into
   whatever remained.
2. `PlayerOrientation.supportedOrientations` narrowed the mask to `.landscape` while fullscreen, so once a
   rotation had happened the app could not turn portrait again. Turning the phone back was refused, which is
   the other way to end up with a player that will not sit right.
3. A quality pick can select a **DASH** rendition. The gateway builds `index.mpd` whenever its signed prefix
   is a `/dash/` tree (`core/provider/moviebox/recovery.go`), and the Go core keeps that rung for the
   terminal client, which renders it through mpv. iOS has no DASH support: the item fails after it is
   already on screen, the picture goes blank, and recovery moves on to the next URL — the HLS rung, usually
   a lower label. That is the "720p blank, falls to 360p" sequence.

### Changes
- `PlayerScreen` watches `verticalSizeClass` (with `initial: true`, so a player opened sideways starts wide)
  and calls `setFullscreen(_, requestRotation: false)` — the phone has already turned, and asking again is
  how a rotation ends up half-applied. Turning back to portrait leaves fullscreen again, but only when the
  rotation is what entered it; the button clears that flag so an explicit pick is not undone.
- `PlayerOrientation` returns `.allButUpsideDown` in both modes. The geometry request is what turns the
  picture, not the mask, and a mask that forbids portrait traps the app sideways. The stored `isFullscreen`
  and the `setNeedsUpdateOfSupportedInterfaceOrientations` call went with it: neither had a job left.
- `PlaybackSourcePolicy.isUnplayableContainer(url:)` drops `.mpd` at both gates — the provider-side
  `isVideoStream` and `isVideoCapable` — so a DASH rung never reaches the quality sheet, the preferred
  source, or the fallback ladder.
- `PlayerModel.bitrateHint` only caps an HLS ladder. The gateway repeats one URL under every label, so a
  pick on a progressive file was a `preferredPeakBitRate` ceiling above the file's own bitrate, which is a
  stall rather than a quality change.

### Also fixed
- `streamhype.Health` reported "TMDB request error" for a refused key: `get` returns an error for every
  non-200, so the 401 branch below it was unreachable. The status is now inspected first.

### Verification
- `go build ./... && go test ./... -race`: green (`streamhype` 401 test asserts the note, not the dump).
- `swift test`: **411 tests / 62 suites green** (new: a DASH manifest is never a candidate, never preferred,
  never reached through fallback, and is rejected at the provider gate).
- `xtool dev build`: **BUILD OK, no warnings**.
- **Not device-verified.** The rotation behaviour and the 720p rung are only settleable on a phone; the DASH
  filter is exercised by tests but whether *this* episode's 720p was the DASH tree is inferred from the
  provider's construction, not from a captured URL.

## T-026 — captions saved with a download, edge-swipe levels, and a way into the season

**Asked:** downloaded episodes should come with their subtitles; the volume slider belongs on the right of
the picture (auto-hiding, raised by swiping up) with brightness on the left; tapping a downloaded episode
should open its season so more can be queued.

### Captions with the download
- `SubtitleArchive` fetches each provider track with the media cookie, converts it to WebVTT through the
existing cache and writes it beside the media file; `DownloadedSubtitle` records language + file name +
release label on the row. Best effort per track, capped at twelve: a dead caption host costs the subtitles,
never the episode that finished.
- `DownloadItem.subtitles` decodes tolerantly (an older queue has none). The engine takes an injected caption
  provider (`setCaptionProvider`), runs it after the media completes, re-emits the row so the tracks appear
  without a relaunch, and deletes the files with the episode on remove / remove-completed.
- `AppModel` injects the resolver (current catalog → captions → archive); the player seeds its picker from
  the row and reads `file:` URLs directly, because URLSession will not serve them and the whole point is to
  avoid a round trip. New `SubtitleSource.downloaded` names it honestly in the picker.

### Player levels
- The volume slider is gone from the bottom bar. A vertical drag on the right third sets volume, the left
  third sets screen brightness, and the middle keeps the downward fullscreen-exit swipe. Each shows a small
  rail on its own edge that hides itself 700 ms after the finger lifts.
- `PlayerModel.setBrightness` remembers what the display was set to and `stop()` puts it back, so the phone
  is not left dimmed after the film. Volume gained `revealsControls: false` so a level swipe does not flash
  the whole chrome over the picture it is adjusting.

### Downloads → season catalogue
- A row's poster and text are a `NavigationLink` to `Route.catalog(subject, season:)`, which opens
  `DetailScreen` at that season. `DetailViewModel` now keeps an explicitly requested season through the
  load instead of resetting to the first one; only a season the title does not have falls back.
- Rows with saved captions show a caption count, so the feature is visible before playback.

### Verification
- `swift test`: **409 tests / 62 suites green** (new: archive conversion, partial failure, headers, dedupe
  and cap, empty body; engine stores captions after completion and removes them with the episode; a row
  without the `subtitles` key still decodes).
- `xtool dev build`: **BUILD OK, no warnings**.
- **Not device-verified.** The gesture zones and the HUD's feel need a phone; the archive, engine and season
  selection are covered by tests.

## T-025 — a completed download would not play, and "offline" was the wrong reason

**Reported:** the episode shows as downloaded/completed, but playing it says the connection is offline.

### Root cause
A finished download is tried first, so the network is not what stopped it. When the copy is rejected —
the track probe finds no video, or the picture watchdog sees sound without a frame —
`recoverFromInvalidSource` deliberately abandons it and re-enters `load()` with the local paths skipped.
Offline, that request is the one that fails, and `playStream`'s catch reported *that* error. The file on
disk never appeared in the message. Two separate defects sit behind the symptom:
1. the local copy was rejected, and the provider fallback turned that into "you appear to be offline";
2. the local copy had no way to be repaired. The `hev1` → `hvc1` fix existed for remote streams only, and
the provider serves HEVC in that layout, so a downloaded copy this device will not draw had no path back.

### Changes
- `HEVCRewrite.repairInPlace(at:)`: patches a file already on disk. The `moov` is located by walking the
top-level boxes with seeks (the media data is never read), and only the sample-entry fourccs are written —
the box keeps its size, so nothing moves and the file is not re-fetched. It reads the `moov` back before
reporting success, refuses a file whose parameter sets are in band (`hvcC` check), and returns `false`
leaving the file byte-for-byte untouched otherwise. Unlike the fetch path it works with the index after
`mdat`, which is a property of editing in place.
- `PlayerModel.repairLocalHEVCSource()` runs that repair before abandoning a rejected download, then
reopens the same file at the same clock. One attempt per file.
- `PlayerModel.localRejection` remembers why the copy was abandoned, and `playStream`'s catch prefers it
over a transport failure — "the downloaded copy has no video" / "could not be drawn" instead of "offline".
- A copy the queue row itself declined (a soundtrack queued by an older build) is named too, instead of the
network that was never the problem.

### Verification
- `swift test`: **401 tests / 60 suites green** (new suite `HEVC rewrite on disk`: patches in place with no
  size change, is idempotent, patches an index behind `mdat`, leaves `hvc1`/in-band/`avc1` and non-MP4
  files untouched).
- `xtool dev build`: **BUILD OK, no warnings**.
- **Not device-verified.** Whether this specific episode was `hev1`, a soundtrack, or truncated cannot be
  settled off-device; the player now repairs the first case, and names the other two instead of the network.

## T-024 — a play failure printed an NSError dump and offered no retry

**Reported:** on-device play of Black-ish S1E1 fails with a "Something went wrong" screen whose body is a
whole `NSError` description — `Error Domain=NSURLErrorDomain Code=-1009 … _NSURLErrorNWPathKey=unsatisfied`
— and the only controls are "Back" and "Back to details".

### Root causes
1. `MovieBoxSession.attempt` caught every thrown error on the wire and stored it as
   `.http(status: -1, body: String(describing: error))`. A transport failure became a fake HTTP response
   whose "body" was the NSError dump.
2. `CinemacoreError.userMessage` repeated `.http`'s `message` verbatim and `.upstream`'s detail verbatim, so
   that dump was rendered as the reason, URL and task id included.
3. `isRetryable` treats a status outside 408/429/5xx as permanent, so status `-1` — "no response at all" —
   was classed as unfixable and the retry button was suppressed.

### Changes
- `SessionError.transport(code: URLError.Code)`; the session classifies the code instead of stringifying the
  error (cancellation returns immediately rather than rotating hosts). `MovieBoxRepository.map` forwards it.
- `CinemacoreError.transport(_:)` (code or `any Error`) → `.offline` for a lost route/DNS, `.timedOut`,
  `.cancelled`, otherwise a fixed "couldn't reach the provider" sentence — never `describing:` output.
  The download engine's two remaining `String(describing: error)` catch-alls use it too.
- `userMessage` gained `isPresentable(_:)`: short, single-line, no `domain=`/`nserror`/`nwpath` markers,
  and not a raw JSON envelope (`.http` keeps a provider body verbatim). Anything that fails it is replaced
  with "The provider is unavailable right now.", and a status below 100 is reported that way instead of
  `An error (-1)`.
- `isRetryable` treats a status below 100 as transient, so the -1009 case offers "Try Again".

### Verification
- `swift test`: **397 tests / 59 suites green** (new: raw dump is not a message; transport classification;
  a dead route through the real repository is `.offline` and retryable).
- `xtool dev build`: **BUILD OK, no warnings**.
- **Not device-verified.** Whether the phone had no route or only failing DNS for the provider hosts is a
  runtime fact only the device can settle; the screen now names neither, and offers a retry either way.

## T-023 — captions resizing the player, and downloads that would not play

**Reported:** subtitles "mess up the player"; a long cue makes the picture overshoot its frame; a downloaded
Black-ish S1E1 reports "the internet connection appears to be off" / "no playback source".

### Root causes
1. `PlayerScreen` had the caption as a **sibling** of `surfaceCanvas` in the player `ZStack`. A `Text` that
   wraps into more lines than the 16:9 box is tall returns that taller height, a `ZStack` takes the union of
   its children, and `.aspectRatio(16:9, .fit)` reports what the child returned — so the picture's box grew
   with the cue. The `controlsVisible ? 96 : …` bottom padding made it worse: every chrome toggle changed
   the caption's height and therefore the player's size.
2. `AppModel.enqueueDownload(subject:targets:)` queued `info.preferredStream`, which takes the first `Auto`
   entry on the wire with **no video-capability check**. The provider lists a title's soundtracks beside its
   video, so a download could be an audio-only rung: it completes, it plays sound over a black surface, the
   track probe rejects it, and the player falls through to the network — offline, that is the connectivity
   error the user saw.
3. `playStream` never cleared `isPlayingLocal`/`isPlayingProgressive`, so after a rejected local copy the
   player kept the "Downloaded" badge, blamed the download in errors, and `retry()` (which sets
   `ignoresDownload = isPlayingLocal`) stopped trying the file for the rest of the session.

### Changes
- Captions are now `.overlay(alignment: .bottom)` on the surface canvas: an overlay is measured against the
  picture and cannot change its size. Capped at six lines so a malformed cue cannot paint the frame.
- Both enqueue paths use `PlaybackSourcePolicy` (video-capable) instead of `preferredStream`. That
  convenience now delegates to `PlaybackSourcePolicy.preferred(_:)` itself, so it cannot pick a soundtrack
  either.
- `downloadedItem()` ignores a completed row whose rendition is not video-capable (a queue written by the
  previous build can hold one).
- `playStream` clears the local flags on entry, and its failure path takes one last look at the download
  queue before reporting the provider unreachable.

### Verification
- `swift test`: **394 tests / 59 suites green** (new: audio-only `Auto` is never the preferred source).
- `xtool dev build`: **BUILD OK, no warnings**.
- **Not device-verified.** The layout fix is structural (an overlay cannot affect its base's size) but the
  caption's position against real chrome still needs a phone, and the download diagnosis is inferred from
  the reported error chain — if a *completed video* download is still skipped, the next step is to log
  `downloadedItem()`'s predicate values on device.

## T-022 — StreamHype as a second source

**Goal:** make StreamHype selectable on both surfaces without letting its embed pages reach the media
stack. The research is `docs/streamhype-network-map.md`: catalog is all TMDB, playback is third-party
embeds behind single-use tokens, WASM response crypto and host rotation.

### What changed

Go core

- `core/models`: `Stream.Kind`, `Quality.Kind`, `StreamRendition.Kind` + `KindWeb`.
- `core/provider/streamhype` (new): TMDB home rails, multi-search, detail, per-season episode tree, and
  `Stream()` answering the vidsrc-family embed with `kind: web`. Subject ids are `tmdb-movie-<id>` /
  `tmdb-tv-<id>`, so the media type comes back from the id alone and cannot collide in merged search.
- `core/catalog`: `renditions()` carries the kind through the flatten (per-quality, falling back to the
  stream, including the bare-URL branch).
- `cmd/cinemacore`: `CINEMACORE_PROVIDER=moviebox|streamhype|all`; `streamhype` fails fast without
  `TMDB_API_KEY`, `all` degrades to MovieBox with a warning.
- `contracts/openapi.yaml`: `kind` on `Stream`, `Quality` and `StreamRendition` (enum `[web]`).

iOS

- `CinemacoreCore`: `StreamRendition.kind` + `isWebEmbed`; `StreamHypeCatalogRepository` (port of the Go
  adapter: same ids, embed URL, title preference, season handling); `CatalogResolver.SourceMode.streamHype`,
  which reports a missing TMDB key instead of serving an empty catalog.
- App: Settings source picker + footer; `AppModel` refuses a web rendition in both download paths;
  `PlayerModel.webStreamURL` swaps the surface; `WebStreamView` renders the embed with ad/tracker domains
  blocked and pop-under entry points stubbed, and no media chrome on top.

### Verification

- `go build ./... && go test ./... -race`: green (`streamhype`, `catalog`, `server` incl. spec load).
- `swift test` (CinemacoreCore): **393 tests / 59 suites green**, incl. `StreamHypeRepositoryTests`.
- `xtool dev build` (app target): **BUILD OK, no warnings**; `xtool/Cinemacore.app` written.
- Gateway config guards exercised by hand: unknown provider and `streamhype` without a key both exit 1
  with a named error.
- **Not device-verified.** The embed pages, the content rule list and the app-review posture of a
  third-party web player all need a real device and a real TMDB key.

### Decisions worth remembering

- **No bundled TMDB key.** `TMDB_API_KEY` (env) then `TMDBAPIKey` (`Info.plist`); missing → demo catalog
  plus an explicit Settings sentence. A committed key cannot be rotated and is not ours to ship.
- **Web embeds are never media.** The `kind` marker exists so a client cannot hand a player page to
  `AVPlayer` or save it as a download; that is why it is asserted at the catalog, the wire and the
  download queue rather than only in the provider.
- **No native replay of the embed chains** — recorded in `docs/adr/0007`.
- 2026-10-23T08:07:39.715Z — done T-022: provider + iOS source mode green: go test -race, swift test 393, xtool build clean
- 2026-10-23T08:40:33.727Z — claimed T-023 — Player: captions must not resize the picture; downloads must queue a video rung
- 2026-10-23T08:40:33.795Z — updated T-023 -> review: caption overlay is layout-neutral; downloads pick video rungs; player retries local file before blaming network. swift test 394 green, xtool build clean; device check pending
- 2026-10-23T09:17:52.576Z — claimed T-024 — Play failures must show a readable reason and offer a retry
- 2026-10-23T09:17:52.640Z — updated T-024 -> review: transport failures classified at the session; raw NSError never reaches userMessage; -1 sentinel is retryable. swift test 397 green, xtool build clean
- 2026-10-23T09:33:32.133Z — claimed T-025 — A completed download must play offline, and never be reported as a network failure
- 2026-10-23T09:33:48.754Z — updated T-025 -> review: local hev1 repair in place + rejected-copy wording; swift test 401 green, xtool build clean
- 2026-10-23T10:05:04.548Z — claimed T-026 — Downloads carry their captions, and the player's levels live on the edges
- 2026-10-23T10:05:54.237Z — updated T-026 -> review: captions stored with downloads, edge-swipe volume/brightness with auto-hiding readout, download row opens its season. swift test 409 green, xtool build clean
- 2026-10-25T08:12:56.516Z — claimed T-027 — Landscape must play, and a DASH rung must never blank a quality pick
- 2026-10-25T08:12:56.611Z — updated T-027: player takes the wide layout when the phone turns; mask no longer forbids portrait; DASH rungs dropped for AVPlayer; streamhype 401 health fixed
- 2026-10-25T08:12:56.687Z — done T-027
- 2026-11-25T14:52:25.603Z — registered (freebuff)
- 2026-11-25T15:34:04.254Z — claimed T-036 — Release tracking, version embedding and tag CI
- 2026-11-25T15:34:04.297Z — updated T-036: VERSION baseline, shared version scripts, make targets, iOS/Android embedding and settings rows, unsigned xcodebuild tag release, docs, dry-run verified
- 2026-11-25T15:34:04.347Z — done T-036
- 2026-11-25T16:01:57.000Z — T-036 follow-up: make build stamps VERSION; artifacts now go to gitignored release/; added make tag, dev-ios, dev-android, android-release (debug-signed fallback verified, versionCode 131/0.0.1-beta.1); tagged v0.0.1-beta.1 at 1560e4b (not pushed)
- 2026-11-25T19:17:00.167Z — registered (freebuff)
- 2026-11-25T19:17:07.852Z — claimed T-037 — iOS release builds with the checked-in Xcode project, no xtool on the runner
- 2026-11-25T19:17:07.903Z — updated T-037 -> review: checked-in Cinemacore.xcodeproj + shared scheme; scripts/ios-build is xcodebuild-only (unsigned device IPA, ad-hoc simulator app); scripts/ios-test runs CinemacoreCore tests on an iOS Simulator; release.yml drops xtool. Not yet run on a mac: waiting on a tag.
- 2026-11-25T19:23:34.388Z — updated T-037: release.yml: ios-verify job on xcode-27 for main/PR/manual runs (list, destinations, ios-test, ios-build, artifact 7d); tag-gated verify/android/ios/publish.
- 2026-11-25T19:50:22.774Z — updated T-037: Simulator run: 53 assertion failures. Root cause for the download/progressive cluster = URL.resourceValues caching stale sizes on Darwin; both size helpers now stat. Debounce cluster = main-actor starvation, wait budget raised. 443/443 green on Linux before and after.
- 2026-11-26T13:16:46.222Z — updated T-037: split the iOS test lanes: linux ios-core job is the gate, simulator suite is tags-only and uploads its xcresult

## Decision 2026-11-26 — where the iOS tests run

Question was xtool or Xcode, and whether to test where we are conversant. Answer: **both,
for different jobs, plus Linux where the logic actually lives.**

- xtool cannot run tests at all (no Simulator off macOS; xtool#177 says keep testable logic in a
  cross-platform target and test it on Linux). It stays local build/device only.
- `CinemacoreCore` is pure Foundation, so the 443 tests are platform-neutral: **7 s and green on
  Linux** (Swift 6.4.1) vs a paid macOS simulator run.
- New `ios-core` job (`ubuntu-24.04`, preinstalled Swift 6.4) is the gate and `publish` needs it.
- Simulator suite moved to the tag job only, where it validates the artifact being shipped, and now
  writes an `.xcresult` that is uploaded on failure — the next red run is diagnosable.
- `ios-verify` (every push/PR) keeps `xcodebuild -list` + `ios-build`: compile proof, no second copy
  of the suite on a paid runner.

Open: the tag lane has never run green; that needs a push (or a tag) and the uploaded bundle.
- 2026-11-26T13:44:23.257Z — updated T-037: ios-build: ship CFBundleIdentifier/CFBundleExecutable/CFBundlePackageType in Info.plist; xcodebuild never injected them, only xtool did
- 2026-11-26T14:37:13.661Z — claimed T-038 — iOS: community captions from Continue Watching and bundled with downloads
- 2026-11-26T14:37:13.708Z — updated T-038: diagnosed: History rows stored PlaybackRequest.title ("Show · S1 E2"), so the Cinemeta lookup from Continue Watching searched a non-title and found nothing; stored-row playbacks also carry no year. Downloads archived provider tracks only and without an episode scope, and never archived at all when the media finished in the background URLSession.

## T-038 — captions from Continue Watching, and captions inside a download

**Reported:** subtitles do not load unless playback starts from the browse/detail page (e.g. from
Continue Watching), and a finished download does not carry its subtitles.

### Root causes
- `PlayerModel.record()` wrote `PlaybackRequest.title`, which composes `"Show · S1 E2"` for the
  now-playing card. History then rebuilt its subject from that string, so `hydrateFreeSubtitles`
  asked Cinemeta for a title that is not a title and got no IMDb id → no community tracks. The
  rebuilt subject also has no year, which is the tie-breaker between a remake and its original.
- Downloads archived only `PlayInfo.subtitles` (provider). For the titles where the player is showing
  community captions, that list is empty, so the archive saved nothing and the file played offline
  with an empty subtitle sheet.
- `SubtitleArchive.store` was called without `scope`. The provider keys captions on a title-level
  resource id, so two episodes can answer with one URL; the second `prepare` then handed back the
  first episode's file.
- A direct download can complete inside the background `URLSession` while the process is suspended or
  relaunched, so `complete()` ran with no caption provider installed and nothing ever asked again.

### Change
- History stores the show title; playbacks rebuilt from a stored row resolve the catalog subject once
  (`captionLookupSubject`) for the community lookup (title + year + kind).
- A community merge no longer takes the default away from an archived `.downloaded` track.
- `AppModel.captions(for:)` archives provider captions, else the community tracks the player would
  have offered, and passes the `season:episode` scope.
- `DownloadEngine.start()` backfills captions for completed items that have none (once per item per
  launch).
- Core test: two episodes sharing one caption URL get distinct files under their own scope.

### Verification
- `swift test` (CinemacoreCore, Linux): 444 tests / 66 suites green.
- `xtool dev build` (iOS app): `Build complete!`.
- Android already resolves the detail subject and scopes the archive, but archives provider captions
  only → T-039.
- Device check pending (no iOS device/simulator here): the History list from older builds keeps the
  old composed title; the caption lookup recovers through the detail request.
- 2026-11-26T14:37:36.388Z — updated T-038: ios: history stores the show title + stored rows resolve the catalog subject for the community lookup; downloads archive provider captions or the community fallback, scoped per episode, with a launch backfill after a background completion; core 444 green, xtool build clean
- 2026-11-26T14:37:36.434Z — updated T-038 -> review
- 2026-11-26T14:48:26.855Z — claimed T-040 — Version system: changelog preview + agent contract, and a correct since-last-tag range
- 2026-11-26T14:48:26.900Z — updated T-040: found and fixed --range <tag> being passed to git log verbatim, which re-listed the whole previous release; added make changelog preview and the AGENTS.md versioning/install contract

## T-040 — version increments recorded in the changelog

The release path already wrote `VERSION`, prepended a generated `CHANGELOG.md` section, committed
`chore(release)` and tagged. Two gaps made it unreliable as the record:

- `scripts/changelog --range <tag>` passed the tag to `git log` unchanged, which lists history *up to*
  that tag, so the next section re-recorded the previous release. It now means `tag..HEAD`, while an
  explicit `a..b` is honoured.
- Nothing told agents the contract. `AGENTS.md` now says: `VERSION` is written only by
  `scripts/release`, `CHANGELOG.md` is generated (fix the commit, not the file), `make changelog`
  previews, `make release` records once and tags locally, and `make dev-ios ARGS="--usb"` installs on
  a connected iPhone with the installed version recorded in `tasks/progress/<agent>.md`.

Verification: `make changelog` after the fix lists the nine commits since `v0.0.1-beta.2` instead of
the entire prior history; `make release-dry-run` shows the same section.
- 2026-11-26T15:57 — recorded `v0.0.1-beta.3` (build 133) with `make release ARGS="patch --channel beta"`; `CHANGELOG.md` got exactly one new section. Installed that build on the connected iPhone (`00008101-000530913442001E`) with `make dev-ios ARGS="--usb"` — signed, verified and launched by xtool. The version tag is local only; push is left to the user.
- 2026-11-26T14:50:55.133Z — updated T-040: make changelog preview + AGENTS.md contract + range fix; beta.3 recorded (build 133) and installed on iPhone 00008101-000530913442001E via make dev-ios
- 2026-11-26T14:50:55.180Z — done T-040
- 2026-11-26T14:50:55.227Z — updated T-038: installed 0.0.1-beta.3 (133, 9734005) on the connected iPhone with make dev-ios --usb; subtitle behaviour on device still to be confirmed
- 2026-11-26T16:11:01.113Z — claimed T-041 — Fix beta.3 UI regressions: episode download grouping, stuck Copied label, app-owned Continue Watching rail, cached screen loads (iOS + Android)
- 2026-11-26T16:11:01.163Z — updated T-041: iOS: episode grouping, transient copy checkmark, app-owned Continue Watching (hidden/ordered), loadIfNeeded on Detail/Watchlist/History; 449 core tests green, xtool build clean
- 2026-11-26T16:11:01.213Z — updated T-041: Android parity: EPISODE grouping, Continue Watching rail + Manage Categories flag, saved rail order applied on Home; unit tests + assembleDebug green
- 2026-11-26T16:11:01.288Z — done T-041

## 2026-11-26 — beta.3 UI regressions (T-041)

Reported: downloads lost grouping, Settings version row stuck on "Copied", Home lost Continue
Watching, and every screen re-entry refetched the catalogue behind a spinner.

- Downloads: `DownloadGrouping` gained `.episode` on both platforms — one section per show,
  episodes in S/E order, the chosen sort only breaking ties inside an episode.
- Settings (iOS): copying the version now shows a checkmark for 1.5s and leaves the version in
  place; the label used to be swapped for "Copied" and never restored. Android already toasted.
- Continue Watching is app-owned on both platforms: built from the device's resume points
  (newest first, one row per title, resumable only), titled with the same string Manage Categories
  stores as the flag. Neither platform ever synthesised it before — it only existed when a provider
  happened to return it, which is why it vanished.
- Rail order: `visibleSections` filtered hidden rails but ignored the saved order, so reordering in
  Manage Categories did nothing. Both now apply it, appending rails the order does not know.
- Re-entry: Detail / Watchlist / History now `loadIfNeeded()` and only blank the page when there is
  no content yet; pull-to-refresh still forces a reload. Home already did this.

Verification: iOS `swift test` 449 tests / 67 suites green, `xtool dev build` clean; Android
`:app:testDebugUnitTest :app:assembleDebug` green (new `ContinueWatchingTest`). Device behaviour
still needs a look on the connected iPhone.
- 2026-11-26T16:59:07.793Z — claimed T-042 — Home/Downloads/flags follow-up: Continue Watching below hero, downloads show→season→episode browser, copy feedback, feature flags gate the shell
- 2026-11-26T16:59:07.840Z — updated T-042: iOS: Continue Watching moved under hero; grouped downloads drill into DownloadShowScreen (seasons/episodes); animated Copied checkmark; tabs/Settings entries/detail download gated by local feature flags. xtool build clean
- 2026-11-26T16:59:07.887Z — updated T-042: Android parity: hero-first rail, DownloadShowScreen + TITLE/EPISODE grouping cards, transient Copied label, tabs/Settings/detail download gated, feature toggles refresh the shell. testDebugUnitTest + assembleDebug green
- 2026-11-26T16:59:07.935Z — done T-042

### Follow-up on the same report (T-042)

- Continue Watching now sits *under* the hero banner on both platforms; it was above it.
- Grouped downloads are a library, not a longer list: with Title/Episode grouping each show is one card, and opening it goes show → season → episode (new `DownloadShowScreen` on iOS and Android) with play/pause/retry/remove per episode.
- Version copy feedback is visible again: a "Copied" checkmark animates in for 1.5 s, leaving the version in place (iOS; Android switched its toast to the same inline confirmation).
- Local feature flags now gate the shell: turning off Search/Watchlist/Downloads removes that tab, History/Manage Categories disappears from Settings, downloads leaves the detail screen, and a tab whose feature is switched off while open falls back to Home. Toggling a flag refreshes the shell immediately.

Verified: iOS `xtool dev build` clean; Android `:app:testDebugUnitTest :app:assembleDebug` green.
- 2026-12-11T14:04:53.405Z — registered (freebuff)
- 2026-12-11T14:05:16.823Z — claimed T-045 — iOS: downloaded playback opens the player immediately, and the Downloads library reads like a streaming service
- 2026-12-11T14:05:17.340Z — claimed T-046 — Android: block StreamHype ad navigations and tighten the player chrome
- 2026-12-11T14:05:17.992Z — claimed T-047 — Brand: a real Cinemacore mark and an honest launch/splash on iOS and Android
- 2026-12-11T14:05:18.768Z — claimed T-048 — Design review and research agents for UI work

## 2026-12-11 — UI foundation pass (T-045…T-048)

Research brief (design-research skill):
- Both platforms: Apple HIG `Launching` — a launch screen "isn't a splash screen and isn't an opportunity for
  artistic expression"; if branding is wanted, show it after launch, briefly. App icons: "embrace simplicity…
  minimal number of shapes", prefer a simple background. Android `Splash screens` — the system owns the splash
  from Android 12; brand icon ≤ 1,000 ms, hand off when the first frame draws.
- Playing video (HIG): use the system player's behaviour as the reference; custom chrome that diverges breaks
  habitual interactions. Exit playback into a contextually relevant screen (here: the library/title), never into
  a second stacked copy.
- Downloads reference (DAZN downloads case study): each tile states what the user can do ("Ready to watch",
  "Resume", "Watch again"); in-progress shows time left and a bar; destructive actions live behind the tile.
- Refused: glossy 3D/glass logos, wordmark + tagline splash with a minimum duration, duplicate player controls,
  and any embed allowed to navigate its own main frame to an ad page.
- 2026-12-11T14:08:09.147Z — updated T-048: design-research + design-review skills written and used for the UI foundation brief

### Implementation (T-045…T-048)

- **Brand (T-047).** Replaced the glossy glass-orbit raster with a flat mark: an aperture ring closed around a
  play core, defined once in a 100-unit space and mirrored by `scripts/brand-assets`, `CinemacoreMark.swift`
  and `CinemacoreMark.kt`. Regenerated the 1024 iOS icon, all five Android legacy/round densities and the
  adaptive foreground (drawn inside the 66/108 safe zone). Splash is now the mark only: no wordmark, tagline,
  glow, spinner or choreographed keyframes. iOS launch screen is background-only and the app hides the mark as
  soon as bootstrap and a 220 ms floor are both done; Android's overlay does the same over the system splash.
- **iOS downloads (T-045).** A downloaded title or episode now presents `PlayerScreen` as a `fullScreenCover`
  instead of pushing it into the downloads tab's stack. The exact mechanism behind the report ("you have to go
  back to see the play screen") was not reproducible without a device; a modal player removes the whole class of
  failure where a pushed player sits behind the tab it was opened from. The library was rebuilt around what a viewer can do:
  "Ready to watch · 1.2 GB", "Downloading · 45% · 1.1 GB", series progress as "3 of 5 downloaded", progress
  pinned to the poster, a real circular play control, inset separators, and a storage summary that counts titles.
- **Android StreamHype (T-046).** Popups are denied (`onCreateWindow` false), `.cfd` rotating hosts and known
  ad networks/paths are blocked for every resource, cross-origin anchor clicks are stopped in the page, and once
  the page reports a playing video a main-frame navigation to another site is refused. The native player chrome
  now fades instead of popping and shows the remaining time, not the total.

### design-review verdict: SHIP (device screenshots outstanding)

| Row | Verdict |
|---|---|
| Hierarchy | Pass — storage summary is supporting; row leads with title + action state; transport owns the player. |
| Spacing | Pass — Layout tokens; separator inset = poster + spacing + margin. |
| Typography | Pass — Typography roles and Dynamic Type only. |
| Colour/contrast | Pass after changing the failure line from brand red (~4.0:1) to accent amber; ready green and secondary text clear 4.5:1 on #090A10. |
| Affordances | Pass — 44 pt row targets, 38 pt glyph in a 44 pt frame, all player icons 44. |
| States | Pass — empty/loading/error via StateView; queued/paused/downloading/completed/failed each have copy and a control. |
| Motion | Pass — 160 ms chrome fade, 220 ms splash fade, Reduce Motion honoured in downloads. |
| Platform fit | Pass — iOS large title + modal player + safe areas; Android Material 3 + BackHandler + system splash. |
| Brand | Pass — mark appears on the icon and launch handoff only, never over content. |
| Distinctiveness | Pass — custom mark, poster progress, status-first rows. |

Known exceptions / unverified:
- The player's top-bar download shortcut (opens the offline quality sheet) coexists with per-quality download rows
  in the options sheet; kept deliberately as a shortcut, not an identical duplicate.
- No simulator/device here: the download→player presentation, the splash handoff and the ad containment need a
  device look (the Android click-overlay path in particular).
- Android unit tests + `assembleDebug` green; iOS `scripts/xtool dev build` green. No UI automation was run.
- 2026-12-11T14:35:25.050Z — updated T-047: flat geometric mark + regenerated icons; mark-only splash handoff on both platforms
- 2026-12-11T14:35:25.095Z — updated T-045: downloads present the player full screen; library rebuilt around ready/in-progress state and storage
- 2026-12-11T14:35:25.140Z — updated T-046: StreamHype popups/ad hosts/ad paths/cross-site navigation blocked after playback; player chrome fades and shows remaining time
- 2026-12-11T14:35:25.200Z — done T-048
- 2026-12-11T14:35:25.313Z — done T-045
- 2026-12-11T14:35:25.364Z — done T-046
- 2026-12-11T14:35:25.415Z — done T-047
- 2026-12-11T15:27:33.193Z — claimed T-053 — Design system pass: Cinematic Obsidian palette, shared atmosphere, editorial hero/search/settings (iOS + Android)
- 2026-12-11T15:27:45.888Z — done T-043: reviewed: collection pager followed, perPage=20 pinned; 455 core tests green
- 2026-12-11T15:27:45.939Z — done T-044: reviewed: Android pager + perPage=20 parity; unit tests green
- 2026-12-11T15:27:45.991Z — done T-029: reviewed: single player surface, chrome hide does not resize; xtool dev build green (no device available)
- 2026-12-11T15:27:46.044Z — done T-030: reviewed: splash, web embed containment, edge levels, lock; assembleDebug + tests + lint green
- 2026-12-11T15:27:46.103Z — done T-034: reviewed: web embed reports and reopens at stored position; assembleDebug green
- 2026-12-11T15:27:46.163Z — done T-035: reviewed: PlayerViewModel checks the download queue before the provider; compile + unit tests green

## T-053 — Cinematic Obsidian design pass (2026-12-11)

**What changed**
- Palette re-based in `DesignTokens.swift` + `Theme.kt`: `#0A0B0F` canvas, `#14171F` surface,
  `#1E232D` elevated, `#F5F2EC` bone text, `#A6AAB6` secondary, `#E7B46A` marquee gold, red kept for
  the CTA and progress only. `DesignTokensTests` pins every value plus gold/text contrast.
- Typography: serif screen and section titles, sans UI/metadata. `CinemacoreMark` used in Settings.
- One atmosphere behind the app (`CinemaAtmosphere` / `CinemaBackground`); every screen's own
  background/gradient removed, Android root Scaffold is transparent over the canvas.
- Home hero: 300 pt art, double scrim, FEATURED eyebrow, serif title, Play + Save + Details; Continue
  Watching shows `SxEy · N min left` on a 3 pt red track.
- Search idle is editorial and lists up to 8 device-local recent queries (UserDefaults /
  SharedPreferences) with Clear, on both platforms.
- Detail hero is left-aligned film programme (FILM/SERIES eyebrow + serif title); Settings opens with
  the mark and "Cinema, curated."; chips are outlines instead of filled pills.
- `docs/DESIGN.md` records tokens, layout, component rules and sources (Netflix, Hulu, Apple HIG,
  Material 3, editorial cinema layouts).
- Android follow-ups: core-library desugaring (java.time at minSdk 24), media3 opt-in annotations,
  configuration-aware clipboard labels, WebChromeClient API guard, removed a false-positive
  `Request.get()`. Gradle build/configuration cache and the daemon are now the documented loop
  (`AGENTS.md`), and the Makefile no longer forces `--no-daemon`.

**Verified**
- `swift test` — 455 tests green (one HEVC HTTP test flaked once, passed alone and on rerun).
- `./scripts/xtool dev build` — green.
- `./gradlew :app:testDebugUnitTest :app:assembleDebug :app:lintDebug` — green (lint 0 errors).

**Not done**
- No simulator/device on this host: no screenshot review, and dynamic type/landscape were not eyeballed.
- T-050/T-051/T-052 are opencode's in-flight items (HEVC large moov, progressive downloads, default
  quality). T-050's core work is in the tree and its tests pass; T-051/T-052 are still incomplete.
- 2026-12-11T15:28:20.604Z — done T-053: Cinematic Obsidian palette/type/atmosphere on both platforms; editorial Home hero + Search recents + Detail/Settings; swift test 455, xtool build, Android tests+assemble+lint green; docs/DESIGN.md
- 2026-12-11T15:28:32.734Z — done T-023: reviewed: caption overlay geometry, video rung queueing, local flag clearing; swift test + xtool build green
- 2026-12-11T15:28:32.775Z — done T-024: reviewed: transport failures map to readable retryable messages; tests green
- 2026-12-11T15:28:32.827Z — done T-025: reviewed: finished download repairs and plays offline; tests green
- 2026-12-11T15:28:32.882Z — done T-026: reviewed: download captions, edge levels, season drill-in; tests green
- 2026-12-11T15:28:32.931Z — done T-038: reviewed: stored-row + download community captions and backfill; swift test green
- 2026-12-11T15:28:45.841Z — done T-037: reviewed: release.yml builds iOS with xcodebuild only (no xtool), unsigned device ipa + simulator app + simulator tests; not executed on the runner from this host
- 2026-12-11T15:28:45.895Z — updated T-050 -> review: HEVCRewrite now locates a moov past the 1 MB probe and after mdat; 455 core tests green and app builds. Device/simulator playback of Grown-ish S1E1 not run on this host
- 2026-12-12T10:38:38.621Z — claimed T-058 — Phase 1 — More like this rail
- 2026-12-12T10:38:38.672Z — updated T-058: Go: moviebox.Provider.Related (POST play-related-rec, shared tabSubject decoder) behind catalog.Relateder optional capability; server GET /v1/detail/{id}/related; contract path added and Android client regenerated. iOS: MovieBoxCatalogRepository + RemoteCatalogRepository related, DetailViewModel.related, 'More like this' rail. Android: Direct + Gateway repositories, DetailViewModel.related, rail; MovieBoxWire.searchItems reused. Tests: Go fixture with wrapped/flat/id-less entries, catalog capability tests, server route table, Swift RelatedTitlesTests (caught the id-less drop), Kotlin wire test. go test ./core ./server -race green, swift test 463 green, Gradle unit+assemble green. Not verified on a device
- 2026-12-12T10:38:38.728Z — done T-058
- 2026-12-12T11:04:28.605Z — claimed T-059 — Playback opens on a trusted rung; artwork cache with TTL
- 2026-12-12T11:04:28.676Z — updated T-059: iOS: ArtworkStore (NSCache + on-disk bytes, 7-day TTL, 256MB cap with oldest-first eviction, 40-item prefetch per rail) replaces AsyncImage; core ArtworkCachePolicy + tests; PlaybackSourcePolicy.opening caps the first rung at 1080 while candidates keep the provider order. Android: PlaybackPolicy.opening/openingRendition + tests, Coil requests sized 360x540. swift test 482 green, xtool build green. Android build currently red from another agent's in-flight subtitle work (SubtitleSyncSection missing); PlayerViewModel's one-line switch to openingRendition is left uncommitted with that work
- 2026-12-12T11:04:28.739Z — updated T-059: Not implemented: poster bytes saved with a download; T-055/T-057
- 2026-12-12T11:26:32.220Z — claimed T-055 — Phase 0 — persist device_id, widen host pool, retry 406, X-Client-Build
- 2026-12-12T11:26:32.293Z — updated T-055: Go: retryable() now covers 406/407; host pool widened to eight; device_id is a persisted 32-hex install id (state dir, CINEMACORE_STATE_DIR override) with corrupt-file recovery; X-Client-Build helper + header wired behind CINEMACORE_CLIENT_BUILD_CERT (omitted, not guessed, while the reference cert is unknown). iOS: DeviceIdentity in UserDefaults, wider pool, 406/407 retry. Android: DeviceId in SharedPreferences passed through CatalogResolver, wider pool, 406/407 retry. Tests: Go retryable/device-id/client-build, Kotlin DeviceId shape; go test ./core ./cmd green, swift test 486 green, Gradle unit+assemble green
- 2026-12-12T11:26:32.355Z — done T-055
- 2026-12-12T11:32:25.279Z — claimed T-057 — Phase 3 — rankings + hot searches
- 2026-12-12T11:32:25.342Z — updated T-057: Gateway half landed: core/models Ranking+RankingCategory; moviebox Rankings (ranking-list?tabId=1&categoryType&page&perPage=20, tolerant decode of items/list/rankings) and HotSearches (search-rank, reuses wireSuggest); catalog Rankinger/Trendinger capabilities + Catalog.Rankings/HotSearches fallthrough; server GET /v1/rankings and GET /v1/search/trending; contract paths additive; Android client regenerated; fixtures from the documented shape, not live captures; go test ./core ./server -race green. Remaining: iOS/Android repository methods, Ranking screen with category chips, trending chips in Search, PARITY row. Android :app:assembleDebug is currently red inside another agent's untracked StreamingBlocks.kt (subject.posterUrl), not from this change
- 2026-12-12T12:16:55.633Z — updated T-057: Screens landed on both surfaces. iOS: Ranking+RingCategory models, CatalogRepository rankings/hotSearches with defaults, Remote + MovieBox impls, RankingViewModel (stale-chip guard), RankingScreen with chips and ghost numerals, trending chips and a Top today entry in Search idle, Route.rankings. Android: domain Ranking, repository defaults, MovieBoxWire.rankings decoder, direct + gateway impls, RankingViewModel, RankingScreen, AppRoute.Rankings, trending chips + entry in Search idle, strings. Tests: RankingTests (4) on iOS, MovieBoxWireTest (+2) on Android, Go ranking/trending tests. Checks: swift test 490 green, xtool dev build green, Gradle unit+assemble green, go test ./core ./server -race green. Not checked on a device; fixtures are plan-shaped, not live captures.
- 2026-12-12T12:17:58.226Z — done T-057

## Handoff — sibling-repo backlog (2026-12-12)

Twelve tasks are registered and owned by `buffy` without being claimed, so the queue is
visible but nothing is reported as in-flight: **T-061 → T-072**. Read
[`docs/PLAN-sibling-repo-backlog.md`](../../docs/PLAN-sibling-repo-backlog.md) before
claiming one; it carries the per-task evidence, the files to open in each sibling repo, the
acceptance text and the sequence.

- Sources (all outside this repo): `~/Desktop/Projects/mov/Genga-World` (AnyFilm — providers,
  Live TV, OTT hub, Cast, download concurrency), `moviebox-tui` (Stremio addons, IPTV/EPG,
  batch downloader), `moviebox-internal-api` (discovery feed, caption search, tab verticals),
  `cinemacore-backend` (bootstrap/flags/ads/plans — not registered here).
- Start with **T-061**, the probe gate: no provider adapter work until Castle/AniFam/MX Player
  are proven live. Everything else is independent of it except T-066.
- Queue: T-061 → T-062, T-063 → T-064 (deps T-065) → T-065 → T-066 → T-067 → T-068 (deps T-056)
  → T-069 → T-070 → T-071 → T-072. T-071 can run any time.
- Live TV probe data is already in hand (2026-12-12, live): 145 countries, US 616 channels /
  62 pages, GB 0, `hasMore` gates paging (not `nextPage`), segments are TS for US/IN and
  **fMP4 for NHK**, and playlists fetch with **no MovieBox headers**. The throwaway probe
  lived at `/tmp/opencode/probe-live` and is not part of the repo.
- Not registered on purpose: BDIX/Dramachi/4KHDHub, the Rust TUI, accent themes (ADR 0003),
  and the SDUI/flags/ads/plans work (another agent's untracked plans).
- `tasks.mjs add` now takes `--owner` and `--deps`, so assignments do not have to go through
  `claim` (which would flip the status to `doing`).
- 2026-12-15T12:45:25.453Z — updated T-059: Verified: ArtworkStore/cache TTL tests and PlaybackSourcePolicy opening tests green in CinemacoreCore
- 2026-12-15T12:45:25.500Z — done T-059
- 2026-12-15T13:42:58.401Z — updated T-061: Probe complete: AniFam build (catalog+play+captions live), MX Player and Castle denied (play-info unproven); evidence in docs/PLAN-provider-expansion.md
- 2026-12-15T13:42:58.454Z — done T-061
- 2026-12-15T13:42:58.499Z — updated T-071: Gate failed: 9/9 live discovery subjects identical v1 vs v2 streams/resolutions; ADR-0008 records deletion of add-on
- 2026-12-15T13:42:58.550Z — done T-071
- 2026-12-15T14:03:50.512Z — updated T-062: Discovery feed: Go provider+catalog+GET /v1/discovery, contract, shared contracts/fixtures/discovery.json read by Go/Swift/Kotlin tests; Home rail on iOS+Android hidden when empty; providers without capability yield empty list
- 2026-12-15T14:03:50.563Z — done T-062

## 2026-12-15 — sibling backlog pass (Go gateway + shared fixtures; mobile partial)

**Done and verified**
- **T-059** verified and closed (ArtworkCache + PlaybackSourcePolicy opening tests green).
- **T-061** probe complete: `docs/PLAN-provider-expansion.md` (live 2026-12-15). AniFam build
  (public catalog + episode play HLS + subtitles); MX Player deny (`stream:null` anonymously);
  Castle deny (catalog decrypts with public key+JNI suffix, play-info not proven).
- **T-071** gate failed on live shadow: 9/9 discovery subjects had identical v1/v2 stream and
  resolution sets; add-on deleted with route/contract tag/flag; `docs/adr/0008-playback-v2-shadow-gate.md`.
- **T-062** discovery feed complete: Go provider `Discovery`, catalog `Discoverer`, `GET /v1/discovery`,
  contract, `contracts/fixtures/discovery.json` read by Go, Swift (`DiscoveryExtrasTests`) and
  Kotlin (`DiscoveryExtrasTest`); Home rail on iOS + Android hidden when empty.

**Partial (claimed, still `doing`)**
- **T-063**: Go `SearchSubtitles` + `GET /v1/subtitles/search`, shared `subtitle-search.json`,
  Swift `searchSubtitles`/`CaptionHit`, Android `subtitleHits`/`CaptionHit` + tests. Remaining:
  field in the iOS/Android subtitle picker; picking should call `SubtitleTrack` (already mapped).
- **T-066**: Go `session.ResolveRegion`/`WithRegion` + `CINEMACORE_REGION`, `moviebox.ClassifyLockout`
  (403/451/message; decoy still no-source), server 451 `region_locked` + tests; Android `CinemacoreError.Locked`
  and 403/451 mapping; iOS `.locked` already existed. Remaining: Settings region picker on both,
  wiring region into `MovieBoxSession.Identity` / `X-Client-Info` timezone, session re-bootstrap,
  "Change region" action on the lock gate, golden classifier tests on mobile.
- **T-067**: Go `Filters`/`Browse`/`Person` + `GET /v1/filters`, `/v1/browse`, `/v1/person`,
  shared `filter-items.json`, Swift/Android `FilterMatcher`, decoders and repo methods + tests.
  Remaining: filter chip UI and person screens on both surfaces.
- **T-069**: `core/addons/stremio` protocol library + tests (manifest normalize, catalog, stream
  labels, HTTP-only filter, broken manifest rejected). Remaining: on-device addon store + browse/stream UI
  on iOS/Android (no gateway route by design).
- **T-070**: `core/addons/livetv` (`Countries`, `Channels` with `hasMore`, `Channel`, `PrimaryHLS`),
  `CINEMACORE_ADDONS=live-tv` gated `/v1/addons/live/{countries,channels,channels/{id}}`,
  contract, shared fixtures (`tv-country-list.json` live 151 countries — was 145 on 2026-12-12,
  `tv-channel-list-US.json` 10/page, `tv-channel-list-GB-empty.json`). Flag-off 404 test.
  Remaining: flag-gated Live tab on iOS/Android (country list, US paging, GB empty state, HLS
  playback with no MovieBox headers).

**Done this session**
- **T-063** subtitle-picker search UI both platforms; **T-064** whole-season aggregate progress
  and "Cancel remaining" both; **T-065** download concurrency/connections tuning both (Android
  segmented Range; iOS foreground single-stream/background connection cap); **T-066** region
  picker, identity wiring, Locked message + Change region gate both; **T-067** filter chips and
  person screens both.
- **T-070 (done)**: default-off Live tab on both; gateway and built-in provider routes,
  country list, US paging, GB empty state, plain-HLS playback with no MovieBox headers;
  fixture decoders and flag-off tab test green.
- **T-069 (done)**: on-device Stremio store (Cinemeta preinstalled), manifest/catalog/stream
  protocol + shared fixtures, labels, broken addon skip, direct-URL playback; tests and builds green.
- **T-068 (done)**: OTT hub on both via StreamHype TMDB discover, one row per service, empty
  services hidden, failed queries skipped, cards open existing detail; compile/build green.

**Not started** (still `todo`)
- **T-072** Cast/DLNA (needs receiver discovery, handoff and a device pass; not started).
- **T-056** Home verticals (owner opencode, still todo); T-068 shipped through the Settings
  OTT Hub entry, not a Home vertical host.

**Checks run**
- `go build ./...`, `go test ./... -race`, `make check` — green.
- `swift test` in `CinemacoreCore` — 494 tests / 75 suites green; `./scripts/xtool dev build` — green.
- Android `:app:compileDebugKotlin` and full `:app:testDebugUnitTest` — green; lint/assemble not rerun.
- 2026-12-15 session: iOS app build green after T-063/064/066/067/070 edits; Core focused suites green; Android compile + full unit tests green; no device run.
- No device run for any mobile change.
- 2026-12-15T14:08:12.393Z — updated T-063: Go provider+route+shared fixture; Swift/Android CaptionHit decoders+repo methods+tests green; picker search field UI still missing
- 2026-12-15T14:08:12.444Z — updated T-066: Go region resolver+classifier+451 route+golden tests; Android Locked mapping; Swift locked existing; Settings region picker + identity wiring + Change region gate still missing
- 2026-12-15T14:08:12.490Z — updated T-067: Go filters/browse/person routes + shared fixture; Swift/Kotlin matchers+decoders+repo methods+tests green; chip/person UI still missing
- 2026-12-15T14:08:12.538Z — updated T-069: core/addons/stremio protocol lib + tests green (device-side design); no iOS/Android addon UI yet
- 2026-12-15T14:08:12.587Z — updated T-070: Go livetv addon + gated routes + contract + fixtures + flag-off 404 test; Live tab UI not built
- 2026-12-15T15:53:32.784Z — done T-063: Subtitle picker search UI wired on iOS and Android; provider hits become ordinary tracks. Android compile+tests green; iOS app build green.
- 2026-12-15T15:53:32.836Z — done T-064: Whole-season downloads show aggregate progress and cancel remaining on iOS and Android; compile/build green.
- 2026-12-15T15:53:32.880Z — done T-065: Download tuning 1-10/1-32 with defaults 3/10, settings sliders/steppers, dynamic scheduler and segmented Range (Android) / background connection cap (iOS); tests green.
- 2026-12-15T15:53:32.938Z — done T-066: Single region resolver feeds header/client-info/timezone, Settings region picker, 403/451 Locked message + Change region gate on iOS and Android; tests + builds green.
- 2026-12-15T15:53:32.985Z — done T-067: Filter chips and person pages wired on iOS and Android; unknown filter values skipped; person on cast tap; compile/build green.
- 2026-12-15T15:53:33.031Z — updated T-070: Live tab (flag off by default) on iOS and Android with country list, US paging, GB empty state and direct-HLS playback via gateway routes; built-in provider direct mode not wired yet; compile/build green.
- 2026-12-15T15:53:33.082Z — updated T-069: Direct URL playback path added for add-on streams on iOS and Android; on-device Stremio store/catalog/stream UI not built yet.
- 2026-12-15T16:08:43.018Z — done T-070: Live tab default-off flag on iOS/Android with gateway and built-in provider streams; country list, US paging, GB empty state, direct HLS playback with no MovieBox headers; fixture decoders and flag-off tab tests green.
- 2026-12-15T16:43:26.510Z — done T-069: On-device Stremio store, protocol decoders and browse/streams UI on iOS and Android; Cinemeta preinstalled, broken addons skipped, streams play via direct-URL path with no gateway traffic; shared fixtures + tests green; builds green.
- 2026-12-15T16:43:26.559Z — done T-068: OTT hub on iOS and Android: one row per TMDB streaming service, empty services hidden, failed queries skipped, cards open existing detail route; StreamHype repository exposes rows; compile/build green (T-056 host still open).
- 2026-12-15T16:43:26.609Z — updated T-072: Not started; needs receiver discovery, handoff, and a device pass.
- 2026-12-17T14:21:32.317Z — claimed T-077 — iOS bug fixes (2160p, dubs, HEVC, progressive, resume), CC status and sortable watchlist

## 2026-12-17 — bug report fixes, CC availability and sortable watchlist (T-077)

**Bugs fixed**
- **Downloads restarting after pause / network drop / relaunch:** `URLSessionDownloadTransport.fileInfo` treated a missing `Accept-Ranges` header on `HEAD` as "cannot resume", so every resume truncated `.part` and started from zero. Only an explicit `Accept-Ranges: none` (or a ranged `GET` answered `200`, handled by `rangeIgnored`) sets `supportsRanges = false` now. `DownloadsTests` updated for the probe rule; `rangeUnsupportedTruncatesAndRestarts` still pins the proven no-range path.
- **Playback before the full download is ready:** `ProgressiveDownloads` marked an item as attempted forever before its moov probe ran, so one failed or moov-less probe locked the item to the 8 MiB threshold for good. A failed / moov-less probe is now retried up to 4 times with a growing delay (15 s → 120 s); success stays one-shot.
- **Movie dubs missing:** `DetailScreen.playback` / `playbackRequest(for:)` built the request from the outer list/rail subject, which often carries no `dubOptions`. Both now use the loaded detail subject (`model.state.value?.subject ?? subject`). iOS `PlayerModel.load()` also resolves the catalogue detail once for stored-row playbacks (History/Downloads), matching Android's `loadMetadata`.
- **HEVC `hev1` blank picture before reload:** `sourceInspected` now starts the lossless `hev1 → hvc1` repair as soon as inspection measures `hev1` on a direct file, instead of waiting up to 4 × 1.5 s for the picture watchdog. Manifest (.m3u8) streams still go through the watchdog because the MP4 rewriter cannot parse them.
- **2160p availability:** added a `2160p` default-quality preference on both platforms (`VideoQualityPreference.p2160` / `RES_2160`); Auto still opens at or below 1080, an explicit 2160p pick keeps the 4K rung first. Android playback-preferences pills now use the enum's own labels instead of raw names.

**Features**
- **CC availability indicator:** new `CaptionStatus` (checking / available(count) / empty) on iOS and Android, computed across provider, community and downloaded tracks. The player chrome has a CC control with opacity/label for each state and a details chip while captions are off; tapping opens the options/subtitle sheet (iOS opens the Subtitles tab). Direct add-on streams set availability to unavailable so they do not show "checking" forever.
- **Sortable watchlist:** `WatchlistSortKey` (date added, title, year, rating) plus ascending/descending, persisted in `LibrarySettings` (iOS, tolerant decode) / `AppSettings` (Android). Both stores sort through one total-order function with missing year/rating last and title → id tie-break. iOS adds a toolbar sort menu; Android adds a sort dropdown in the Watchlist header.

**Checks**
- iOS `CinemacoreCore` `swift test`: 508 tests / 76 suites green (new watchlist sort + persistence tests, 2160p preference test, probe tests).
- Android `:app:testDebugUnitTest`: green (new `WatchlistSortTest`, 2160p policy test).
- `./scripts/xtool dev build`: build complete, no errors.
- Installed on iPhone `00008101-000530913442001E` with `./scripts/xtool dev run --usb` (exit 0).
- **Not visually checked on the device.** CC chip/button placement, watchlist sort menu, 2160p playback and the HEVC/dub/progressive behaviour need a phone pass.
- 2026-12-17T14:24:04.778Z — done T-077: downloads resume probe fix; progressive prefetch retry; movie/History dubs; proactive hev1 repair; 2160p preference; CC status in chrome; sortable watchlist with persisted sort; Core 508 tests, Android unit tests, xtool build green; installed on iPhone
- 2026-12-17T17:14:05.106Z — claimed T-078 — Restore playback and downloads when play-info serves the update decoy
- 2026-12-17T17:14:05.227Z — done T-078: H5 web-play rung on iOS and Android with CDN referer; Core 516 tests, Android unit tests, iOS build and USB deploy pass; live Swift playInfo returns real 1080p/480p/360p streams
- 2026-12-17T17:58:21.117Z — claimed T-079 — iOS: play a download while it grows without 503 stalls or restarts
- 2026-12-17T17:58:21.163Z — done T-079: Progressive playback waits for the committed prefix and keeps serving the completed file; background chunks 8 MiB; one ignored-range 200 retries before restarting; 517 Core tests and xtool build green; installed on iPhone
- 2026-12-18T16:07:49.720Z — updated T-080: Report: docs/QA-android-2026-12-18.md; screenshots: docs/qa/android-2026-12-18/screens (JPEG); visible-text dumps: docs/qa/android-2026-12-18/dumps
- 2026-12-18T16:08:41.601Z — updated T-080: screenshots: /tmp/opencode/qa (PNG + a11y dumps); report: docs/QA-android-2026-12-18.md
- 2026-12-18T19:13:56.670Z — updated T-080: Android QA fixes: segmented .part drain + in-progress Play, local quality row and formatted sizes, 320dp nav labels, wrapped chips, capped suggestions, honest slow-load copy, onboarding card click semantics, lighter Home images; compile/unit tests/lint green
- 2026-12-18T19:13:56.722Z — done T-080

## 2026-12-24 — MovieBox H5 web-play refresh (T-078)

- 2026-12-24T20:16:52.453Z — updated T-078: live MovieBox `play-info` still answers with the 23s decoy and native `subject-api/get` now returns an empty `detailUrl`; the H5 rung resolves the slug from `/wefeed-h5api-bff/detail` and plays with the raw-byte `x-fetc-url` header (`h5sec` + `0xA0`) and fixed `123moviesfree.club/detail/<slug>` referer, with no web-token bootstrap; live Android repo play returns 1080/720/480/360, Core 521 tests, Android unit tests/lint/assemble and `xtool dev build` green

## 2026-12-25 — MovieBox H5 web-play header refresh (T-078)

- 2026-12-25T19:42:39.022Z — updated T-078: `/wefeed-h5api-bff/subject/play` now returns only the 23s decoy unless the second raw-byte `x-fetch-thief` header (`everyday` + `0xA0`) accompanies `x-fetc-url`; added it to both iOS and Android H5 requests with assertions at the raw wire level; live Dune request returns 360/480/720/1080 streams (8178s); Core 525 tests green, Android unit tests green in a clean HEAD worktree with only this fix applied

## 2026-12-24 — resource detectors, Phases 0–4 (T-081…T-085)

Ready in branch `feat/resource-detectors`, rebased onto main (2e601ac).

- **Contract/fixtures (T-081):** `GET /v1/resources` + extra `ResourceDetector` fields (`provider`, `kind: download`, `url`, `quality`, `size`, `season`, `episode`), additive; Android client regenerated; redacted fixtures under `core/resources/thenkiri/testdata` and `core/resources/downloadwella/testdata`; `contracts/resource-gate-vectors.json` shared by Go/Swift/Kotlin.
- **Core (T-082):** `core/resources` registry (dedupe, failing detector skipped, all-fail = error, empty = 200); `downloadwella` gate/direct parsers; `thenkiri` WP search -> post -> DownloadWella gate links (title/year match, `SxxEyy`, cap 20, 10-min cache, 8 s timeout); route mounted only when `CINEMACORE_RESOURCES=thenkiri`.
- **Mobile (T-083/084):** default-off `resourceDetectorsEnabled` setting in Playback preferences; `FindDownloadsPanel` in Downloads and `SearchDownloadsBlock` under Search results (top 3 titles, max 3 files each); device `ResourceGateResolver` in Swift and Kotlin resolves the gate and queues the direct file through the existing download engine; third-party notice shown.
- **Hardening (T-085):** Thenkiri caps upstream calls at 2 and retries once after 429/403 with 1 s wait; no direct URLs logged. 8 MB range speed test NOT run (needs explicit approval); downloads stay single-stream.
- **Verified:** `go test ./... -race` green; Swift core `swift test` 521 tests / 76 suites green; `./scripts/xtool dev build` Build complete; Android `:app:testDebugUnitTest` + `:app:compileDebugKotlin` green. No device or simulator check was possible here.
- 2026-12-30T17:44:04.295Z — registered (freebuff)
- 2026-12-30T17:45:01.695Z — claimed T-087 — Desktop port (Linux, Windows, macOS ARM+Intel) with Flutter + media_kit (libmpv)
- 2026-12-30T18:27:41.467Z — updated T-087: Desktop app built: Flutter shell (responsive windowed→4K), Home/Search/Detail/Downloads/Settings, libmpv player (hwdec, headers, subtitles with delay/drift), KindWeb ad-block webview, ResourceGateResolver vectors, Range resume downloads, Save a copy, settings persistence; flutter analyze clean, 18 tests green, Linux debug build + sidecar launch verified
- 2026-12-30T18:27:41.519Z — updated T-087 -> review: Code complete on feat/desktop-port; visual pass and live provider playback not yet checked
- 2026-12-30T19:28:18.859Z — updated T-087: Added Linux WebKitGTK dependency setup (desktop/scripts/linux-deps.sh with system/local sysroot modes), build/run scripts, Makefile desktop targets and README docs; verified local sysroot extraction, Go sidecar build and Linux debug bundle. Ran X11 UI check at 640x720, 1280x760 and 1840x1020: fixed sidebar brand overflow, Detail hero assertion crash, sidecar startup race, shortcuts after Detail closes, duplicate hero rail/raw section names, Search trending timing and download form field widths; 19 tests pass, analyze clean.
