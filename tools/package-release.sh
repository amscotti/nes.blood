#!/usr/bin/env bash
# Package bin/nes.blood plus its SDL3 library into a release archive,
# so the shipped binary runs without a system SDL3 install.
# Usage: tools/package-release.sh <archive-name>
# Writes dist/<archive-name>/, <archive-name>.tar.gz, and SHA256SUMS.txt.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

name="${1:?usage: tools/package-release.sh <archive-name>}"
if [[ ! -x bin/nes.blood ]]; then
  echo "bin/nes.blood is missing; run ./dev build" >&2
  exit 1
fi

rm -rf "dist/$name" "$name.tar.gz" SHA256SUMS.txt
mkdir -p "dist/$name"
cp bin/nes.blood README.md LICENSE "dist/$name/"
if [[ -f docs/nes.blood.png ]]; then
  mkdir -p "dist/$name/docs"
  cp docs/nes.blood.png "dist/$name/docs/"
fi

copy_sdl_license() {
  local cand
  for cand in "$@"; do
    if [[ -f "$cand" ]]; then
      cp "$cand" "dist/$name/LICENSE-SDL3.txt"
      return 0
    fi
  done
  return 1
}

case "$(uname -s)" in
  Darwin)
    sdl_lib="$(brew --prefix sdl3)/lib/libSDL3.0.dylib"
    if [[ ! -f "$sdl_lib" ]]; then
      echo "SDL3 dylib not found at $sdl_lib" >&2
      exit 1
    fi
    cp "$sdl_lib" "dist/$name/"
    if ! copy_sdl_license "$(brew --prefix sdl3)/share/licenses/SDL3/LICENSE.txt"; then
      echo "SDL3 license not found under $(brew --prefix sdl3)/share/licenses/SDL3" >&2
      exit 1
    fi
    chmod u+w "dist/$name/libSDL3.0.dylib"
    install_name_tool -id "@loader_path/libSDL3.0.dylib" "dist/$name/libSDL3.0.dylib"
    install_name_tool -change "$sdl_lib" "@loader_path/libSDL3.0.dylib" "dist/$name/nes.blood"
    install_name_tool -delete_rpath "/opt/homebrew/lib" "dist/$name/nes.blood" 2>/dev/null || true
    install_name_tool -delete_rpath "/usr/local/lib" "dist/$name/nes.blood" 2>/dev/null || true
    codesign --force --sign - "dist/$name/libSDL3.0.dylib" "dist/$name/nes.blood"
    if otool -L "dist/$name/nes.blood" | grep -q "/opt/homebrew\|/usr/local"; then
      echo "bundled binary still references a system SDL3" >&2
      exit 1
    fi
    if otool -l "dist/$name/nes.blood" | grep -q "/opt/homebrew"; then
      echo "bundled binary still has a Homebrew rpath" >&2
      exit 1
    fi
    ;;
  Linux)
    sdl_lib=""
    libdirs=()
    if command -v pkg-config >/dev/null 2>&1 && pkg-config --exists sdl3 2>/dev/null; then
      libdirs+=("$(pkg-config --variable=libdir sdl3 2>/dev/null || true)")
    fi
    arch="$(uname -m)"
    if [[ "$arch" == "x86_64" ]]; then
      libdirs+=("/usr/local/lib" "/usr/lib/x86_64-linux-gnu" "/usr/lib")
    else
      libdirs+=("/usr/local/lib" "/usr/lib/aarch64-linux-gnu" "/usr/lib")
    fi
    for dir in "${libdirs[@]}"; do
      if [[ -n "$dir" && -e "$dir/libSDL3.so.0" ]]; then
        sdl_lib="$dir/libSDL3.so.0"
        break
      fi
    done
    if [[ -z "$sdl_lib" ]]; then
      echo "SDL3 library libSDL3.so.0 not found in: ${libdirs[*]}" >&2
      exit 1
    fi
    prefix="${sdl_lib%/lib/libSDL3.so.0}"
    if ! copy_sdl_license "$prefix/share/licenses/SDL3/LICENSE.txt" "/usr/local/share/licenses/SDL3/LICENSE.txt" "/usr/share/licenses/SDL3/LICENSE.txt"; then
      echo "SDL3 license not found under $prefix/share/licenses/SDL3" >&2
      exit 1
    fi
    if ! command -v patchelf >/dev/null 2>&1; then
      echo "patchelf is required to set the bundled-library rpath" >&2
      exit 1
    fi
    cp -L "$sdl_lib" "dist/$name/libSDL3.so.0"
    patchelf --set-rpath '$ORIGIN' "dist/$name/nes.blood"
    if ldd "dist/$name/nes.blood" | grep -q "not found"; then
      echo "bundled binary has unresolved libraries" >&2
      ldd "dist/$name/nes.blood"
      exit 1
    fi
    ;;
  *)
    echo "unsupported platform: $(uname -s)" >&2
    exit 1
    ;;
esac

# The dynamic linker loads SDL3 before main runs, so this also proves
# the bundled library resolves. Then run a tiny generated ROM headless.
"dist/$name/nes.blood" --help >/dev/null
smoke_dir="$(mktemp -d)"
printf '\116\105\123\032\001\001\000\000\000\000\000\000\000\000\000\000' > "$smoke_dir/smoke.nes"
dd if=/dev/zero bs=24576 count=1 >> "$smoke_dir/smoke.nes" 2>/dev/null
"dist/$name/nes.blood" run "$smoke_dir/smoke.nes" --frames 2 >/dev/null
rm -rf "$smoke_dir"

# Deterministic archive: fixed timestamps, explicit sorted file list,
# headerless gzip. (bsdtar lacks GNU --sort/--mtime, so do it portably.)
find "dist/$name" -type f -exec touch -t 202001010000.00 {} +
touch -t 202001010000.00 "dist/$name"
file_list="$(cd dist && find "$name" -type f | LC_ALL=C sort)"
# shellcheck disable=SC2086
tar --format=ustar --numeric-owner -cf - -C dist $file_list | gzip -n > "$name.tar.gz"
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum "$name.tar.gz" > SHA256SUMS.txt
else
  shasum -a 256 "$name.tar.gz" > SHA256SUMS.txt
fi
echo "wrote $name.tar.gz and SHA256SUMS.txt"
