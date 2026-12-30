# Changelog

## [0.1.1-beta.8] - 2026-12-30

### Features

- **desktop:** polish UI, caching, boot screen, and Linux/Windows CI
- **desktop:** polish shell and fix UI-check regressions
- **desktop:** build Flutter desktop app with libmpv and KindWeb

### Bug Fixes

- **desktop:** forward optional rendition referer to the player
- **downloads:** show file size in download picker
- **downloads:** show detector file size and quality
- **resources:** find Thenkiri downloads reliably

### Other

- **desktop:** add Linux WebKit dependency and build scripts

## [0.1.1-beta.7] - 2026-12-27

### Bug Fixes

- **mobile:** drop MovieBox category cards from home rails

## [0.1.1-beta.6] - 2026-12-27

### Bug Fixes

- **mobile:** restore stream sizes and series resource detection

## [0.1.1-beta.5] - 2026-12-27

### Bug Fixes

- **ios:** prevent Home crash on duplicate categoryOrder entries

### CI

- **release:** publish healthy platform artifacts independently

## [0.1.1-beta.4] - 2026-12-27

### Bug Fixes

- **moviebox:** add H5 web rung to Go core recovery ladder
- **moviebox:** recover decoy playback via TV BFF rung and live H5 edge

## [0.1.1-beta.3] - 2026-12-25

No changes recorded.

## [0.1.1-beta.2] - 2026-12-25

### Features

- **resources:** detect Thenkiri downloads on device

### Bug Fixes

- **ci:** match the simulator runtime to Xcode and boot it first
- **mobile:** restore MovieBox H5 playback with x-fetch-thief

### Other

- **build:** ignore test assets and enable Gradle parallel tooling

## [0.1.1-beta.1] - 2026-12-24

### Features

- **resources:** add opt-in resource detectors for downloads and search

### Documentation

- **readme:** refresh landing page with branding and device status

## [0.1.0-rc.2] - 2026-12-24

### Bug Fixes

- **mobile:** restore MovieBox playback past update decoy

## [0.1.0-rc.1] - 2026-12-18

### Bug Fixes

- **release:** publish rc tags as normal releases
- **android:** resolve API 36 QA sweep findings
- **android:** respect insets and size layouts for every viewport
- **brand:** show the glass logo on boot, onboarding and settings
- **mobile:** remove the demo catalog and handle offline with Downloads
- **ios:** start picture-in-picture from fullscreen

### Documentation

- **tasks:** hand the Android QA sweep to buffy as T-080
- record offline flow, glass logo, PiP and adaptive layout parity

## [0.1.0-beta.4] - 2026-12-17

### Features

- **mobile:** polish home, watchlist, live TV and download playback
- **mobile:** add Live TV, Stremio addons and OTT hub
- **mobile:** finish discovery, captions, filters and tuning

### Bug Fixes

- restore playback and downloads through the H5 web-play route
- **mobile:** stop calling the provider decoy a region lock
- **ios:** report the real reason a download has no quality
- **ios:** stream progressive file ranges instead of sendfile
- **mobile:** playback repairs, CC status and sortable watchlist

## [0.1.0-beta.3] - 2026-12-15

### Features

- **mobile:** onboard with the brand clip and switch sources in place

### Bug Fixes

- **brand:** fill the launcher icon with the mark, not its glow

### Build

- **make:** check gofmt in make check

### CI

- **release:** publish beta tags as pre-releases, never as Latest

## [0.1.0-beta.2] - 2026-12-15

### Style

- **go:** gofmt the session config and the device-id table

## [0.1.0-beta.1] - 2026-12-15

### Features

- **settings:** split source and playback into their own screens
- **mobile:** add the streaming block components
- **browse:** add the ranked list and trending words to both apps
- **browse:** serve the ranked list and trending searches
- **player:** subtitle delay, drift correction, language lock
- **title:** add a More like this rail from the related route
- **mobile:** move to a black-and-red streaming system
- **player:** play growing downloads, choose quality, repair HEVC
- **mobile:** cinematic obsidian design system across both apps

### Bug Fixes

- **player:** keep the tap target mounted while the chrome is hidden
- **source:** remember the install id and retry 406 across the pool
- **source:** send a 32-hex device_id so MovieBox stops answering 406
- **source:** page the UGC collection and accept the resource page size
- **downloads:** open a show's episodes from its library row
- **downloads:** open the library grouped by show
- **settings:** copy the version without animating the row
- **mobile:** group downloads by show and make feature flags gate screens
- **mobile:** restore continue watching and cached screens
- **release:** separate changelog sections with a blank line

### Performance

- **ios:** downsample artwork and trim the cache off the main actor
- **mobile:** cache artwork with a TTL and stop opening 2160p

### Documentation

- **tasks:** hand the sibling-repo backlog to buffy
- **plan:** record the SDUI bootstrap and redemption plans
- **design:** publish the block-component revamp spec
- **rules:** adopt performance and usability rules

### Build

- **release:** let a prerelease start a new base version
- **android:** reuse Gradle work and clear the lint gate

## [0.0.1-beta.3] - 2026-11-26

### Bug Fixes

- **release:** record only the commits since the last tag
- **ios:** keep captions on stored-row playbacks and in downloads
- **ios:** put the bundle identity in Info.plist for xcodebuild
- **ios:** stat file sizes so a grown partial is seen

### CI

- **ios:** let a manual dispatch run the simulator suite
- **ios:** test the package on linux and keep the simulator for tags
- **release:** verify the iOS build on every non-tag run
- **ios:** build releases with Xcode only

## [0.0.1-beta.2] - 2026-11-25

### Bug Fixes

- **ios:** build release artifacts with xcodebuild only
- **release:** mark beta releases as prereleases and stop force-moving channel tags

### Build

- **ci:** test iOS in the release workflow instead of repeating Go checks

## [0.0.1-beta.1] - 2026-11-25

### Features

- **android:** port subtitles, feature tracking, splash and icons
- **ios:** pick download quality and resume web playback
- **android:** port Kotlin/Compose client with generated OpenAPI types
- **ios:** play, save and switch sources from the app shell
- **ios-core:** fetch and keep captions for saved episodes
- **ios-core:** resumable downloads, with captions saved beside them
- **ios-core:** repair hev1 HEVC in flight and on disk
- **ios-core:** keep captions attached and offer a keyless fallback
- **ios-core:** reach MovieBox directly with a signed session
- **core:** add StreamHype as a second catalog source
- batch land in-flight core, server, docs, and iOS work
- **ios:** land Cinemacore iOS app with iOS 27 modernization and fixes
- **server:** implement remaining contract endpoints
- **ios:** add app icon and splash assets
- **ios:** add CinemacoreCore models, decoding, API and view models
- **contracts:** add seasons, play and search-suggestion endpoints
- **ui:** bootstrapping designn tokens and generating app screens

### Bug Fixes

- **android:** resume StreamHype embeds and open downloads instantly
- **ios:** keep the StreamHype resume seek from being overwritten
- **core:** key series subtitles by the playing episode's resource id
- **ios:** give the StreamHype web player a way out
- **ios:** key series subtitles by the playing episode's resource id
- **ios:** keep the fullscreen picture size when chrome hides
- **ios:** keep landscape playback and default StreamHype to TMDB
- **ios-core:** open a series at the season the caller asked for
- **ios-core:** never show a raw NSError as the reason
- **provider:** resolve the requested episode instead of the first one
- **provider:** resolve live MovieBox content via signed guest session

### Documentation

- **readme:** add configuration, docs map; gitignore kotlin cache
- **readme:** add toolchain prerequisites and setup instructions
- **readme:** simplify to scannable, badge-free structure
- **readme:** marketing-style rewrite with badges and sections
- refresh README/AGENTS for Android toolchain and status
- record the StreamHype map, the playback ADRs, and the architecture
- **repo:** add project banner image

### Build

- **ios:** pin swift-crypto resolution

### Tests

- **ios:** add model and subtitle tests, fix signing closure

### Other

- **gitignore:** restore gradle cache ignore
- **contract:** tighten error and subject schema
- **repo:** ignore build scratch, enforce conventional commits
- **repo:** bootstrap cinemacore monorepo
