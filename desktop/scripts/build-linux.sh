#!/usr/bin/env bash
# Builds the Go sidecar and the Linux Flutter bundle with the release version
# injected from VERSION. Usage: build-linux.sh [debug|release]
set -euo pipefail

MODE="${1:-debug}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DESKTOP="$ROOT/desktop"

if [ -f "$DESKTOP/.webkit-sysroot/env.sh" ]; then
  # shellcheck disable=SC1091
  source "$DESKTOP/.webkit-sysroot/env.sh"
fi

eval "$("$ROOT/scripts/version" --env)"
DESKTOP_VERSION="$(tr -d '[:space:]' < "$DESKTOP/VERSION")"
export PATH="$PATH:${FLUTTER_ROOT:-$HOME/flutter}/bin"

mkdir -p "$DESKTOP/build"
(
  cd "$ROOT"
  GOWORK=off go build -ldflags="-s -w" -o "$DESKTOP/build/cinemacore" ./cmd/cinemacore
)

cd "$DESKTOP"
flutter pub get
flutter build linux "--$MODE" \
  --dart-define=DESKTOP_VERSION="$DESKTOP_VERSION" \
  --dart-define=APP_VERSION="$APP_VERSION" \
  --dart-define=BUILD_NUMBER="$APP_BUILD_NUMBER" \
  --dart-define=APP_COMMIT="$APP_COMMIT"

BUNDLE="$DESKTOP/build/linux/x64/$MODE/bundle"
if [ -d "$BUNDLE" ]; then
  cp "$DESKTOP/build/cinemacore" "$BUNDLE/cinemacore"
fi
echo "Built $BUNDLE"
