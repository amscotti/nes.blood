#!/usr/bin/env bash
# Downloads every ROM in manifest.txt next to this script and verifies its SHA-256.
set -euo pipefail
cd "$(dirname "$0")"
while read -r sum path url; do
  mkdir -p "$(dirname "$path")"
  [ -f "$path" ] || curl -sfL --retry 3 "$url" -o "$path"
  echo "$sum  $path" | sha256sum -c --quiet - 2>/dev/null || echo "$sum  $path" | shasum -a 256 -c - >/dev/null || { echo "bad checksum: $path" >&2; exit 1; }
done < manifest.txt
echo "all ROMs present and verified"
