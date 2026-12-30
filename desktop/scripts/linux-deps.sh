#!/usr/bin/env bash
# Installs the Linux build dependencies for Cinemacore Desktop.
#
# The app needs GTK 3, WebKitGTK 4.1 (the KindWeb WebView) and libmpv (the
# player). With root/sudo the script uses apt-get. Without root it downloads
# the Debian dev packages into desktop/.webkit-sysroot and writes an env file
# that the Makefile sources automatically.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SYSROOT="$ROOT/.webkit-sysroot"
PACKAGES=(
  libjavascriptcoregtk-4.1-dev
  libnghttp2-dev
  libpsl-dev
  libsqlite3-dev
  libsysprof-capture-4-dev
  libsoup-3.0-dev
  libwebkit2gtk-4.1-dev
)

need_apt() {
  command -v apt-get >/dev/null 2>&1 || {
    echo "This script supports Debian/Ubuntu (apt-get)." >&2
    echo "Install: libgtk-3-dev libwebkit2gtk-4.1-dev libmpv-dev mpv clang cmake ninja-build pkg-config" >&2
    exit 1
  }
}

have_root() {
  [ "$(id -u)" -eq 0 ]
}

have_sudo() {
  command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null
}

install_system() {
  need_apt
  local runner=()
  if have_root; then
    runner=()
  elif have_sudo; then
    runner=(sudo)
  else
    return 1
  fi
  echo "Installing Linux desktop dependencies…"
  "${runner[@]}" apt-get update
  "${runner[@]}" apt-get install -y --no-install-recommends \
    clang cmake ninja-build pkg-config \
    libgtk-3-dev libwebkit2gtk-4.1-dev libmpv-dev mpv
  echo "Done. Build with: make desktop-build"
}

install_local() {
  need_apt
  echo "No root/sudo: installing WebKit dev files into $SYSROOT"
  rm -rf "$SYSROOT"
  mkdir -p "$SYSROOT/debs"
  (
    cd "$SYSROOT/debs"
    for pkg in "${PACKAGES[@]}"; do
      apt-get download "$pkg"
    done
  )
  for deb in "$SYSROOT"/debs/*.deb; do
    dpkg-deb -x "$deb" "$SYSROOT"
  done
  rm -rf "$SYSROOT/debs"

  # pkg-config files carry absolute /usr paths; rewrite them to the sysroot.
  find "$SYSROOT" -name '*.pc' -type f -exec sed -i \
    -e "s|^prefix=/usr|prefix=$SYSROOT/usr|" \
    -e "s|^libdir=/usr/lib/x86_64-linux-gnu|libdir=\${prefix}/lib/x86_64-linux-gnu|" \
    {} \;

  # The dev packages ship unversioned .so links next to the runtime library.
  local libdir="$SYSROOT/usr/lib/x86_64-linux-gnu"
  if [ -d "$libdir" ]; then
    find "$libdir" -maxdepth 1 -type l | while read -r link; do
      local target
      target="$(basename "$(readlink "$link")")"
      if [ -e "/usr/lib/x86_64-linux-gnu/$target" ]; then
        ln -sf "/usr/lib/x86_64-linux-gnu/$target" "$link"
      fi
    done
  fi

  cat > "$SYSROOT/env.sh" <<EOF
export PKG_CONFIG_PATH="$libdir/pkgconfig:$SYSROOT/usr/share/pkgconfig\${PKG_CONFIG_PATH:+:\$PKG_CONFIG_PATH}"
EOF
  # shellcheck disable=SC1091
  source "$SYSROOT/env.sh"
  pkg-config --exists webkit2gtk-4.1 || {
    echo "WebKitGTK pkg-config is still missing." >&2
    exit 1
  }
  echo "Done. Build with: make desktop-build"
}

case "${1:-}" in
  --local)
    install_local
    ;;
  --system)
    install_system || {
      echo "sudo is not available without a password. Use --local instead." >&2
      exit 1
    }
    ;;
  *)
    if ! install_system; then
      echo "Falling back to a project-local sysroot (no sudo)."
      install_local
    fi
    ;;
esac
