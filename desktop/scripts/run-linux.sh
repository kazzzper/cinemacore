#!/usr/bin/env bash
# Runs the already-built Linux debug bundle. See build-linux.sh.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUNDLE="$ROOT/desktop/build/linux/x64/debug/bundle"
if [ ! -x "$BUNDLE/cinemacore_desktop" ]; then
  echo "No debug bundle yet. Run: make desktop-build ARGS=debug" >&2
  exit 1
fi
if [ ! -x "$BUNDLE/cinemacore" ]; then
  cp "$ROOT/desktop/build/cinemacore" "$BUNDLE/cinemacore"
fi
# Prevent WebKitGTK DMABUF crashes on integrated/Mesa/Nvidia Linux setups.
export WEBKIT_DISABLE_DMABUF_RENDERER="${WEBKIT_DISABLE_DMABUF_RENDERER:-1}"
exec "$BUNDLE/cinemacore_desktop" "$@"
