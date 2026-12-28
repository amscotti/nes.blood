#!/usr/bin/env bash
# Install Blood 0.0.25 from the verified GitHub release archives.
set -euo pipefail

VERSION="0.0.25"
BASE="https://github.com/anomalyco/blood/releases/download/v${VERSION}"
DEST="${BLOOD_INSTALL_DIR:-$HOME/.local/blood}"

os="$(uname -s)"
arch="$(uname -m)"
case "$os-$arch" in
  Linux-x86_64) asset="blood-${VERSION}-linux-x86_64.tar.gz" ;;
  Linux-aarch64|Linux-arm64) asset="blood-${VERSION}-linux-arm64.tar.gz" ;;
  Darwin-arm64) asset="blood-${VERSION}-macos-arm64.tar.gz" ;;
  *)
    echo "no verified Blood ${VERSION} archive for ${os} ${arch}" >&2
    exit 1
    ;;
esac

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/SHA256SUMS.txt" "$BASE/SHA256SUMS.txt"
curl -fsSL -o "$tmp/$asset" "$BASE/$asset"
expected="$(awk -v name="$asset" '$2 == name { print $1 }' "$tmp/SHA256SUMS.txt")"
if [[ -z "$expected" ]]; then
  echo "SHA256SUMS.txt has no entry for $asset" >&2
  exit 1
fi
if command -v sha256sum >/dev/null 2>&1; then
  actual="$(sha256sum "$tmp/$asset" | awk '{ print $1 }')"
else
  actual="$(shasum -a 256 "$tmp/$asset" | awk '{ print $1 }')"
fi
if [[ "$actual" != "$expected" ]]; then
  echo "checksum mismatch for $asset" >&2
  exit 1
fi
mkdir -p "$DEST"
tar xzf "$tmp/$asset" -C "$DEST"
"$DEST/blood" --version
