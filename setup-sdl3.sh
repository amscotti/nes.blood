#!/usr/bin/env bash
# Find SDL3 via pkg-config or Homebrew, otherwise build it from source.
# Blood accepts include paths only inside the package, so headers are copied
# into vendor/include.
set -euo pipefail

SDL_VERSION="${SDL_VERSION:-3.4.22}"
# SHA-256 of SDL3-3.4.22.tar.gz from the libsdl-org release URL (SDL publishes
# no checksum file); SDL_VERSION overrides require updating this pin.
SDL3_SHA256="${SDL3_SHA256:-60311d7eb782ba4db8dcf29c01c25e04071973a464a31dd96016dcdbe3ec9427}"
PREFIX="${PREFIX:-/usr/local}"
WORKDIR="${WORKDIR:-/tmp/sdl3-src}"
ROOT="$(cd "$(dirname "$0")" && pwd)"

# Run a privileged command directly when already root or when sudo is
# unavailable (containers, minimal systems); use sudo only when it exists.
priv_run() {
  if [[ "$(id -u)" -eq 0 ]] || ! command -v sudo >/dev/null 2>&1; then
    "$@"
  else
    sudo "$@"
  fi
}

prefer_homebrew_sdl3() {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    return 0
  fi
  if ! command -v brew >/dev/null 2>&1; then
    return 0
  fi
  local brew_prefix sdl_prefix
  brew_prefix="$(brew --prefix 2>/dev/null || true)"
  sdl_prefix="$(brew --prefix sdl3 2>/dev/null || true)"
  if [[ -n "$sdl_prefix" && -d "$sdl_prefix/lib/pkgconfig" ]]; then
    export PKG_CONFIG_PATH="$sdl_prefix/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
  fi
  if [[ -n "$brew_prefix" && -d "$brew_prefix/lib/pkgconfig" ]]; then
    export PKG_CONFIG_PATH="$brew_prefix/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
  fi
}

copy_headers_from() {
  local inc="$1"
  if [[ -d "$inc/SDL3" ]]; then
    mkdir -p "$ROOT/vendor/include"
    rm -rf "$ROOT/vendor/include/SDL3"
    cp -RL "$inc/SDL3" "$ROOT/vendor/include/"
    return 0
  fi
  return 1
}

sync_headers() {
  local inc=""
  if command -v pkg-config >/dev/null 2>&1 && pkg-config --exists sdl3 2>/dev/null; then
    inc="$(pkg-config --variable=includedir sdl3 2>/dev/null || true)"
    if copy_headers_from "$inc"; then
      return 0
    fi
  fi
  if [[ "$(uname -s)" == "Darwin" ]] && command -v brew >/dev/null 2>&1; then
    local sdl_prefix brew_prefix
    sdl_prefix="$(brew --prefix sdl3 2>/dev/null || true)"
    brew_prefix="$(brew --prefix 2>/dev/null || true)"
    if [[ -n "$sdl_prefix" ]] && copy_headers_from "$sdl_prefix/include"; then
      return 0
    fi
    if [[ -n "$brew_prefix" ]] && copy_headers_from "$brew_prefix/include"; then
      return 0
    fi
  fi
  if copy_headers_from "$PREFIX/include"; then
    return 0
  fi
  if copy_headers_from /usr/local/include; then
    return 0
  fi
  if copy_headers_from /opt/homebrew/include; then
    return 0
  fi
  if copy_headers_from /usr/include; then
    return 0
  fi
  return 1
}

prefer_homebrew_sdl3

if command -v pkg-config >/dev/null 2>&1 && pkg-config --exists sdl3 2>/dev/null; then
  echo "SDL3 already available: $(pkg-config --modversion sdl3)"
  if ! sync_headers; then
    echo "SDL3 is installed, but headers could not be copied into vendor/include" >&2
    exit 1
  fi
  exit 0
fi

if [[ "$(uname -s)" == "Linux" ]]; then
  if command -v apt-get >/dev/null 2>&1; then
    priv_run apt-get update -qq
    priv_run env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
      build-essential cmake pkg-config \
      libx11-dev libxext-dev libxrandr-dev libxcursor-dev libxi-dev libxfixes-dev \
      libxss-dev libxtst-dev libdrm-dev libgbm-dev libgl1-mesa-dev libegl1-mesa-dev \
      libgles2-mesa-dev libwayland-dev libxkbcommon-dev libdecor-0-dev \
      libasound2-dev libpulse-dev libdbus-1-dev libudev-dev libibus-1.0-dev
  fi
elif [[ "$(uname -s)" == "Darwin" ]]; then
  if command -v brew >/dev/null 2>&1; then
    echo "Homebrew is available. Install SDL3 with: brew install sdl3" >&2
    echo "Then re-run this script so headers can be copied from the Homebrew prefix." >&2
  fi
  if ! command -v cmake >/dev/null 2>&1; then
    echo "Install CMake (for example: brew install cmake) and re-run this script." >&2
    exit 1
  fi
fi

mkdir -p "$WORKDIR"
cd "$WORKDIR"
ARCHIVE="SDL3-${SDL_VERSION}.tar.gz"
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{ print $1 }'
  else
    shasum -a 256 "$1" | awk '{ print $1 }'
  fi
}
if [[ -f "$ARCHIVE" && "$(sha256_of "$ARCHIVE")" != "$SDL3_SHA256" ]]; then
  echo "cached $ARCHIVE does not match the pinned SHA-256; re-downloading" >&2
  rm -f "$ARCHIVE"
fi
if [[ ! -f "$ARCHIVE" ]]; then
  curl -fL --retry 3 -o "$ARCHIVE" \
    "https://github.com/libsdl-org/SDL/releases/download/release-${SDL_VERSION}/${ARCHIVE}"
fi
if [[ "$(sha256_of "$ARCHIVE")" != "$SDL3_SHA256" ]]; then
  echo "SHA-256 mismatch for $ARCHIVE" >&2
  exit 1
fi
SRC_DIR=""
for candidate in "SDL3-${SDL_VERSION}" "SDL-${SDL_VERSION}"; do
  if [[ -d "$candidate" ]]; then
    SRC_DIR="$candidate"
    break
  fi
done
if [[ -z "$SRC_DIR" ]]; then
  tar xzf "$ARCHIVE"
  for candidate in "SDL3-${SDL_VERSION}" "SDL-${SDL_VERSION}"; do
    if [[ -d "$candidate" ]]; then
      SRC_DIR="$candidate"
      break
    fi
  done
fi
if [[ -z "$SRC_DIR" ]]; then
  echo "could not find extracted SDL source directory" >&2
  exit 1
fi
cmake -S "$SRC_DIR" -B "$SRC_DIR/build" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DSDL_SHARED=ON \
  -DSDL_STATIC=OFF \
  -DSDL_TEST_LIBRARY=OFF \
  -DSDL_TESTS=OFF \
  -DSDL_EXAMPLES=OFF
cmake --build "$SRC_DIR/build" -j"$(sysctl -n hw.ncpu 2>/dev/null || nproc)"
if [[ -w "$PREFIX" ]]; then
  cmake --install "$SRC_DIR/build"
else
  priv_run cmake --install "$SRC_DIR/build"
fi
if command -v ldconfig >/dev/null 2>&1; then
  priv_run ldconfig || true
fi
if ! sync_headers; then
  echo "SDL3 ${SDL_VERSION} installed under ${PREFIX}, but headers were not copied" >&2
  exit 1
fi
echo "SDL3 ${SDL_VERSION} installed under ${PREFIX}"
