#!/usr/bin/env bash
# Automated ROM checks from kit/SPEC.md. ROMs are fetched by kit/roms/fetch.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NES="$ROOT/bin/nes.blood"
ROMS="$ROOT/kit/roms"
fail=0

need() {
  if [[ ! -x "$NES" ]]; then
    echo "bin/nes.blood is missing; run ./dev build" >&2
    exit 1
  fi
  if [[ ! -f "$ROMS/nestest.nes" ]]; then
    echo "ROMs are missing; run kit/roms/fetch.sh" >&2
    exit 1
  fi
}

pass() { echo "PASS $1"; }
bad() { echo "FAIL $1"; fail=1; }

need

echo "== nestest =="
"$NES" trace "$ROMS/nestest.nes" --pc C000 --lines 8991 > /tmp/nes-nestest.out
if diff -u "$ROMS/nestest.log" /tmp/nes-nestest.out >/dev/null; then
  pass nestest
else
  bad nestest
  diff -u "$ROMS/nestest.log" /tmp/nes-nestest.out | head -20 || true
fi

run_test() {
  local rom="$1"
  local name="$2"
  local out
  out="$("$NES" test "$rom" --max-frames 3600)"
  echo "$name $out"
  if python3 -c 'import json,sys; d=json.loads(sys.argv[1]); sys.exit(0 if d.get("passed") else 1)' "$out"; then
    pass "$name"
  else
    bad "$name"
  fi
}

echo "== instr_test-v5 =="
for rom in "$ROMS"/instr_test-v5/rom_singles/*.nes; do
  run_test "$rom" "$(basename "$rom")"
done

echo "== instr_timing =="
for rom in "$ROMS"/instr_timing/rom_singles/*.nes; do
  run_test "$rom" "$(basename "$rom")"
done

echo "== ppu_vbl_nmi =="
for rom in "$ROMS"/ppu_vbl_nmi/rom_singles/*.nes; do
  run_test "$rom" "$(basename "$rom")"
done

echo "== oam_read =="
run_test "$ROMS/oam_read/oam_read.nes" oam_read

echo "== sprite hit =="
for rom in "$ROMS"/sprite_hit_tests_2005.10.05/*.nes; do
  name="$(basename "$rom")"
  text="$("$NES" text "$rom" --frames 120)"
  if python3 -c 'import json,sys; d=json.loads(sys.argv[1]); sys.exit(0 if any("PASSED" in row for row in d["rows"]) else 1)' "$text"; then
    pass "$name"
  else
    bad "$name"
  fi
done

echo "== mmc3 required =="
for n in 1-clocking 2-details 3-A12_clocking 4-scanline_timing 5-MMC3; do
  run_test "$ROMS/mmc3_test_2/rom_singles/${n}.nes" "$n"
done

echo "== mmc3 alt (Rev A via NES 2.0 submapper 4.1 header patch) =="
python3 - "$ROMS/mmc3_test_2/rom_singles/6-MMC3_alt.nes" <<'PY'
import sys
src, dst = sys.argv[1], "/tmp/nes-mmc3_alt_reva.nes"
b = bytearray(open(src, "rb").read())
b[7] |= 0x08          # NES 2.0 identifier
b[8] = (b[8] & 0x0F) | 0x10  # submapper 1 = MMC3A (Rev A)
open(dst, "wb").write(b)
PY
run_test "/tmp/nes-mmc3_alt_reva.nes" "6-MMC3_alt_reva"
out="$("$NES" test "$ROMS/mmc3_test_2/rom_singles/6-MMC3_alt.nes" --max-frames 3600)"
echo "REPORT 6-MMC3_alt (default Rev B header, expected to fail) $out"

echo "== apu =="
for rom in "$ROMS"/apu_test/rom_singles/*.nes; do
  run_test "$rom" "$(basename "$rom")"
done

echo "== determinism =="
a="$("$NES" run "$ROMS/games/2048.nes" --frames 30)"
b="$("$NES" run "$ROMS/games/2048.nes" --frames 30)"
python3 -c 'import json,sys
a=json.loads(sys.argv[1]); b=json.loads(sys.argv[2])
sys.exit(0 if a["frame_crc32"]==b["frame_crc32"] and a["ram_crc32"]==b["ram_crc32"] and a["cpu_cycles"]==b["cpu_cycles"] else 1)' "$a" "$b" \
  && pass determinism || bad determinism

echo "== corrupt ROM =="
printf 'NES\x1a' > /tmp/nes-corrupt.nes
if "$NES" run /tmp/nes-corrupt.nes --frames 1 >/tmp/nes-corrupt.out 2>/tmp/nes-corrupt.err; then
  bad corrupt-rom
else
  pass corrupt-rom
  cat /tmp/nes-corrupt.err
fi

exit "$fail"
