# Cinemacore Desktop

Flutter desktop app for Linux and Windows (macOS planned), talking to the
local Go `cinemacore` server. Visual tokens follow [`docs/DESIGN.md`](../docs/DESIGN.md).
The desktop client tracks its own mini-version in [`desktop/VERSION`](VERSION)
(`0.0.1`), paired with the root [`VERSION`](../VERSION) at build time.

## What is in the app

- **Boot & shell** (`lib/ui/boot_screen.dart`, `lib/ui/desktop_shell.dart`):
  animated glass-logo boot gate (`assets/icon.jpg`), integrated dark titlebar
  window controls (minimize / maximize / close), collapsible sidebar, bottom bar
  under 700 px, centered content column up to 2160 px on 4K windows, and
  `Ctrl/⌘ K` / `F5` shortcuts.
- **Home / Search / Detail / Cast** (`lib/ui/*_screen.dart`): lazy
  `CustomScrollView` rails with mouse hover scroll arrows, ambient split hero,
  circular Cast row opening `PersonScreen` (`/v1/person`), high-contrast green
  rating badges, shimmer skeletons, and in-memory TTL/LRU API caching
  (`lib/core/api_client.dart`).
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

### Linux dependencies (WebKitGTK + GTK + libmpv)

KindWeb uses `desktop_webview_window`, which links WebKitGTK 4.1 on Linux. Run:

```bash
make desktop-deps
```

This installs `clang`, `cmake`, `ninja-build`, `pkg-config`, `libgtk-3-dev`,
`libwebkit2gtk-4.1-dev`, `libmpv-dev` and `mpv` through apt when root/sudo is
available. Without root it downloads the WebKit dev packages into
`desktop/.webkit-sysroot` (gitignored) and writes `env.sh` there; the desktop
build scripts and Makefile targets source it automatically. Force a mode with
`make desktop-deps ARGS=--local` or `ARGS=--system`.

### Build and run

From the repo root:

```bash
make desktop-test                  # flutter analyze + 18 tests
make desktop-build ARGS=debug      # Go sidecar + Linux debug bundle
make desktop-run                   # launch the debug bundle
make desktop-build ARGS=release    # release bundle -> desktop/build/linux/x64/release/bundle
```

`build-linux.sh` injects `DESKTOP_VERSION` (from `desktop/VERSION`) alongside
`APP_VERSION`, `BUILD_NUMBER` and `APP_COMMIT` from `scripts/version --env`,
builds the Go sidecar into `desktop/build/cinemacore`, and copies it beside the
app binary. Tag releases via `.github/workflows/release.yml` also package
`Cinemacore-desktop-v<desktop>-<tag>-linux-x64.tar.gz` and
`Cinemacore-desktop-v<desktop>-<tag>-windows-x64.zip`.

Raw Flutter commands work too:

```bash
cd desktop
flutter pub get
flutter test
flutter run -d linux --dart-define=CINEMACORE_SIDECAR_PATH="$PWD/build/cinemacore"
```

Platform notes:

- **Linux**: needs GTK 3 and WebKit2GTK 4.1 development packages
  (`libwebkit2gtk-4.1-dev`, `libgtk-3-dev`) plus `libmpv` at runtime. The
  WebView plugin uses WebKitGTK; `media_kit_libs_linux` handles the libmpv
  package. `make desktop-deps` sets both up.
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
