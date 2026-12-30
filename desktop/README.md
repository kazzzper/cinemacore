# Cinemacore Desktop

Flutter desktop app for Linux, Windows, and macOS (ARM + Intel), talking to the
local Go `cinemacore` server. Visual tokens follow [`docs/DESIGN.md`](../docs/DESIGN.md).

## What is in the app

- **Responsive shell** (`lib/ui/desktop_shell.dart`): bottom bar under 720 px,
  compact rail from 720 px, extended sidebar from 1200 px, and a centered
  content column up to 2400 px on 4K windows. `Ctrl/⌘ K` focuses Search.
- **Home / Search / Detail** (`lib/ui/*_screen.dart`): rails, featured hero,
  continue watching, recent and trending searches, episode browser, related
  rail, watchlist and resource download panel. Loading has a skeleton, a slow
  notice after 6 s, and a readable error with Retry.
- **Player** (`lib/ui/player_view.dart`): embedded `libmpv` through
  `media_kit`, `hwdec` from Settings (default `auto-safe`), custom
  `Cookie` / `User-Agent` headers, keyboard controls, subtitle tracks with
  persisted delay and drift correction (`SubtitleTiming`, shared vectors in
  `contracts/subtitle-timing-vectors.json`), resume position, and an error
  screen with Retry.
- **KindWeb** (`lib/ui/web_player_screen.dart`, `lib/core/web_ad_block.dart`):
  `kind: web` renditions open in a hardened WebView window. Known ad hosts,
  rotating `.cfd` pop-unders and ad paths are denied in navigation; a
  document-start script stubs pop-ups, blocks ad hosts inside fetch/XHR and
  reports playback progress for resume.
- **Downloads** (`lib/core/download_manager.dart`,
  `lib/core/resource_gate.dart`, `lib/ui/downloads_screen.dart`): resolves
  DownloadWella gate pages on the device (parsers pinned by
  `contracts/resource-gate-vectors.json`), downloads with resumable HTTP Range
  requests into `.part` files, saves finished files in the chosen folder, and
  offers **Save a copy…** via the native file dialog.
- **Settings** (`lib/ui/settings_screen.dart`): server status/log and reconnect,
  download folder, connections, detector switch, default quality, hardware
  decoding, subtitle timing note, library clearing, and version from
  `VERSION` / `--dart-define`.

## Build and run

Build the Go server binary first. The app looks for `cinemacore` next to the
executable, in `PATH`, or at `CINEMACORE_SIDECAR_PATH`:

```bash
go build -o desktop/build/cinemacore ./cmd/cinemacore
```

Then build/run the app (version is injected from `scripts/version --env`, never
hardcoded):

```bash
cd desktop
eval "$(node ../scripts/version --env)" 2>/dev/null || true
flutter pub get
flutter run -d linux \
  --dart-define=APP_VERSION="${APP_VERSION:-0.0.0-dev}" \
  --dart-define=BUILD_NUMBER="${APP_BUILD_NUMBER:-1}" \
  --dart-define=APP_COMMIT="${APP_COMMIT:-local}" \
  --dart-define=CINEMACORE_SIDECAR_PATH="$PWD/build/cinemacore"
flutter test
flutter build linux --release
```

Platform notes:

- **Linux**: needs GTK 3 and WebKit2GTK 4.1 development packages
  (`libwebkit2gtk-4.1-dev`, `libgtk-3-dev`) plus `libmpv` at runtime. The
  WebView plugin uses WebKitGTK; `media_kit_libs_linux` handles the libmpv
  package.
- **Windows**: needs WebView2 Runtime for KindWeb (Windows 10/11 ships it) and
  the usual Visual Studio C++ desktop workload. The sidecar is `cinemacore.exe`.
- **macOS**: the WebView plugin uses WKWebView; bundle the `cinemacore` binary
  beside the app or set `CINEMACORE_SIDECAR_PATH`.

## Tests

```bash
flutter analyze
flutter test
```

The suite pins the shared resource-gate vectors, subtitle timing vectors,
ad-block rules, download resume/range behaviour, settings persistence, and the
responsive shell at wide and compact widths.
