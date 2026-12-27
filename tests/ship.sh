#!/usr/bin/env bash
# Battery saves, save-state files, rewind, CLI help, and MCP input handling.
# All ROMs are generated here so the suite stays ROM-free.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NES="$ROOT/bin/nes.blood"
fail=0
pass() { echo "PASS $1"; }
bad() { echo "FAIL $1"; fail=1; }

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$WORKDIR" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])

def rom(battery: bool, code: bytes) -> bytes:
    header = bytearray(16)
    header[0:4] = b"NES\x1a"
    header[4] = 1
    header[5] = 1
    header[6] = 0x02 if battery else 0x00
    prg = bytearray(16384)
    prg[0:len(code)] = code
    prg[0x3FFC] = 0x00
    prg[0x3FFD] = 0x80
    return bytes(header) + bytes(prg) + bytes(8192)

battery = bytes([
    0xAD, 0x00, 0x60,
    0xD0, 0x05,
    0xA9, 0x5A,
    0x8D, 0x00, 0x60,
    0x4C, 0x09, 0x80,
])
loop = bytes([0x4C, 0x00, 0x80])
# Latch START into RAM $00 so a press on frames 1-2 remains visible at frame 4.
start = bytes([
    0xA9, 0x01, 0x8D, 0x16, 0x40,
    0xA9, 0x00, 0x8D, 0x16, 0x40,
    0xAD, 0x16, 0x40,
    0xAD, 0x16, 0x40,
    0xAD, 0x16, 0x40,
    0xAD, 0x16, 0x40,
    0x29, 0x01,
    0x05, 0x00,
    0x85, 0x00,
    0x4C, 0x00, 0x80,
])
(root / "battery.nes").write_bytes(rom(True, battery))
(root / "plain.nes").write_bytes(rom(False, battery))
(root / "loop.nes").write_bytes(rom(False, loop))
(root / "start.nes").write_bytes(rom(False, start))
PY

"$NES" run "$WORKDIR/battery.nes" --frames 2 >/dev/null
if [[ -f "$WORKDIR/battery.sav" ]] && python3 -c 'import pathlib,sys; d=pathlib.Path(sys.argv[1]).read_bytes(); sys.exit(0 if len(d)==8192 and d[0]==0x5A else 1)' "$WORKDIR/battery.sav"; then
  pass battery-write
else
  bad battery-write
fi

python3 - "$WORKDIR/battery.sav" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
data = bytearray(p.read_bytes())
data[0] = 0xA5
p.write_bytes(data)
PY
"$NES" run "$WORKDIR/battery.nes" --frames 2 >/dev/null
python3 - "$NES" "$WORKDIR/battery.nes" <<'PY'
import json, subprocess, sys
nes, rom = sys.argv[1], sys.argv[2]
lines = [
    '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"load_rom","arguments":{"path":"%s"}}}' % rom,
    '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"read_memory","arguments":{"addr":24576,"length":1}}}',
]
proc = subprocess.run([nes, "mcp"], input="\n".join(lines) + "\n", text=True, capture_output=True)
if proc.returncode != 0:
    raise SystemExit(proc.stderr)
reply = json.loads(proc.stdout.splitlines()[1])
text = json.loads(reply["result"]["content"][0]["text"])
if text["bytes"] != [0xA5]:
    raise SystemExit(f"reloaded battery byte {text}")
PY
pass battery-reload

printf 'xx' > "$WORKDIR/battery.sav"
if "$NES" run "$WORKDIR/battery.nes" --frames 1 >/dev/null 2>"$WORKDIR/sav.err"; then
  bad truncated-sav
else
  if grep -q "battery save size" "$WORKDIR/sav.err"; then
    pass truncated-sav
  else
    bad truncated-sav
    cat "$WORKDIR/sav.err"
  fi
fi

"$NES" run "$WORKDIR/plain.nes" --frames 2 >/dev/null
if [[ -e "$WORKDIR/plain.sav" ]]; then
  bad plain-no-sav
else
  pass plain-no-sav
fi

"$NES" run --frames 8 "$WORKDIR/loop.nes" --save-state "$WORKDIR/full.bnes" >/dev/null
"$NES" run --frames 4 "$WORKDIR/loop.nes" --save-state "$WORKDIR/slot.bnes" >/dev/null
"$NES" run "$WORKDIR/loop.nes" --frames 4 --load-state "$WORKDIR/slot.bnes" --save-state "$WORKDIR/slot2.bnes" >/dev/null
python3 - "$WORKDIR/full.bnes" "$WORKDIR/slot.bnes" "$WORKDIR/slot2.bnes" <<'PY'
import pathlib, sys
full = pathlib.Path(sys.argv[1]).read_bytes()
mid = pathlib.Path(sys.argv[2]).read_bytes()
resumed = pathlib.Path(sys.argv[3]).read_bytes()
if mid[:4] != b"BNES" or full != resumed:
    raise SystemExit("save state round trip differed")
PY
pass state-file-roundtrip

printf 'BNES' > "$WORKDIR/bad.bnes"
if "$NES" run "$WORKDIR/loop.nes" --frames 1 --load-state "$WORKDIR/bad.bnes" >/dev/null 2>"$WORKDIR/state.err"; then
  bad truncated-state
else
  pass truncated-state
fi

"$NES" --help | grep -q "nes.blood"
"$NES" play --help >/dev/null
"$NES" run -h >/dev/null
pass cli-help

version="$(awk '/version:/ { gsub(/"/, "", $2); print $2; exit }' "$ROOT/package.blood")"
version_out="$("$NES" --version)"
test "$version_out" = "nes.blood $version"
grep -q "com.github.amscotti.nes.blood" "$ROOT/native/sdl_glue.c"
pass cli-version

"$NES" run --frames 2 "$WORKDIR/loop.nes" >/dev/null
pass cli-flag-order

python3 - "$NES" "$WORKDIR/loop.nes" "$WORKDIR" <<'PY'
import json, subprocess, sys
nes, rom, work = sys.argv[1], sys.argv[2], sys.argv[3]
state = work + "/mcp.bnes"

def run(lines):
    proc = subprocess.run([nes, "mcp"], input=lines, text=True, capture_output=True)
    if proc.returncode != 0:
        raise SystemExit(f"mcp exit {proc.returncode}: {proc.stderr}")
    return proc.stdout

out = run("[]\n{\n")
rows = [json.loads(line) for line in out.splitlines() if line.strip()]
if "JSON object" not in rows[0]["error"]["message"]:
    raise SystemExit(rows[0])
if rows[1]["error"]["code"] != -32700:
    raise SystemExit(rows[1])

quoted = work + '/quote"rom.nes'
open(quoted, "wb").write(open(rom, "rb").read())
payload = json.dumps({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"load_rom","arguments":{"path": quoted}}})
status = '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"status","arguments":{}}}'
out = run(payload + "\n" + status + "\n")
reply = json.loads(out.splitlines()[1])
text = reply["result"]["content"][0]["text"]
parsed = json.loads(text)
if 'quote"rom.nes' not in parsed["name"]:
    raise SystemExit(parsed)

calls = [
    {"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"load_rom","arguments":{"path": rom}}},
    {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"step","arguments":{"frames":8,"observe":"none"}}},
    {"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"save_state_file","arguments":{"path": state}}},
    {"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"status","arguments":{}}},
    {"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"rewind","arguments":{"frames":4,"observe":"none"}}},
    {"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"status","arguments":{}}},
    {"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"load_state_file","arguments":{"path": state}}},
    {"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"status","arguments":{}}},
    {"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"rewind","arguments":{"observe":"none"}}},
]
out = run("\n".join(json.dumps(c) for c in calls) + "\n")
rows = [json.loads(line) for line in out.splitlines() if line.strip()]
def frame(row):
    return json.loads(row["result"]["content"][0]["text"])["frame"]
if frame(rows[3]) != 8:
    raise SystemExit(rows[3])
if frame(rows[5]) != 4:
    raise SystemExit(f"rewind frame {frame(rows[5])}")
if frame(rows[7]) != 8:
    raise SystemExit(rows[7])
if not rows[8]["result"]["isError"]:
    raise SystemExit(rows[8])
print("mcp checks ok")
PY
pass mcp-ship

python3 - "$NES" "$WORKDIR/loop.nes" "$WORKDIR" <<'PY'
import json, subprocess, sys, pathlib
nes, rom, work = sys.argv[1], sys.argv[2], sys.argv[3]

def run(lines):
    proc = subprocess.run([nes, "mcp"], input=lines, text=True, capture_output=True)
    if proc.returncode != 0:
        raise SystemExit(f"mcp exit {proc.returncode}: {proc.stderr}")
    return [json.loads(line) for line in proc.stdout.splitlines() if line.strip()]

def frame(row):
    return json.loads(row["result"]["content"][0]["text"])["frame"]

calls = [
    {"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"load_rom","arguments":{"path": rom}}},
    {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"step","arguments":{"frames":8,"buttons":"RIGHT","observe":"none"}}},
    {"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"rewind","arguments":{"frames":2,"observe":"none"}}},
    {"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"status","arguments":{}}},
    {"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"rewind","arguments":{"steps":1,"observe":"none"}}},
    {"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"status","arguments":{}}},
    {"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"rewind","arguments":{"frames":2,"observe":"none"}}},
    {"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"status","arguments":{}}},
]
rows = run("\n".join(json.dumps(c) for c in calls) + "\n")
if frame(rows[3]) != 6:
    raise SystemExit(f"rewind frames=2 after held buttons landed on {frame(rows[3])}")
if frame(rows[5]) != 4:
    raise SystemExit(f"rewind steps=1 after held buttons landed on {frame(rows[5])}")
if frame(rows[7]) != 2:
    raise SystemExit(f"second rewind frames=2 after held buttons landed on {frame(rows[7])}")

battery = pathlib.Path(work) / "battery.nes"
bad = pathlib.Path(work) / "bad.sav"
bad.write_bytes(b"xx")
rows = run(json.dumps({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"load_rom","arguments":{"path": str(battery), "sram_path": str(bad)}}}) + "\n")
if not rows[0]["result"]["isError"] or "battery save size" not in rows[0]["result"]["content"][0]["text"]:
    raise SystemExit(rows[0])

good = pathlib.Path(work) / "custom.sav"
good.write_bytes(bytes([0xA5]) + bytes(8191))
rows = run("\n".join([
    json.dumps({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"load_rom","arguments":{"path": str(battery), "sram_path": str(good)}}}),
    json.dumps({"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"read_memory","arguments":{"addr":24576,"length":1}}}),
]) + "\n")
text = json.loads(rows[1]["result"]["content"][0]["text"])
if text["bytes"] != [0xA5]:
    raise SystemExit(text)
print("mcp rewind and sram checks ok")
PY
pass mcp-rewind-sram

python3 - "$NES" "$WORKDIR" <<'PY'
import json, subprocess, sys, pathlib
nes, work = sys.argv[1], sys.argv[2]
battery = pathlib.Path(work) / "battery.nes"
default_sav = pathlib.Path(work) / "battery.sav"
custom = pathlib.Path(work) / "session.sav"
other = pathlib.Path(work) / "other.sav"
default_sav.write_bytes(bytes([0x11]) + bytes(8191))
if custom.exists():
    custom.unlink()
if other.exists():
    other.unlink()

def run(lines):
    proc = subprocess.run([nes, "mcp"], input=lines, text=True, capture_output=True)
    if proc.returncode != 0:
        raise SystemExit(f"mcp exit {proc.returncode}: {proc.stderr}")
    return proc

run("\n".join([
    json.dumps({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"load_rom","arguments":{"path": str(battery), "sram_path": str(custom)}}}),
    json.dumps({"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"step","arguments":{"frames":4,"observe":"none"}}}),
]) + "\n")
if not custom.exists() or custom.read_bytes()[0] != 0x5A:
    raise SystemExit("exit flush did not write sram_path")
if default_sav.read_bytes()[0] != 0x11:
    raise SystemExit("exit flush overwrote the default .sav")

custom.write_bytes(bytes(8192))
run("\n".join([
    json.dumps({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"load_rom","arguments":{"path": str(battery), "sram_path": str(custom)}}}),
    json.dumps({"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"step","arguments":{"frames":4,"observe":"none"}}}),
    json.dumps({"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"load_rom","arguments":{"path": str(battery), "sram_path": str(other)}}}),
]) + "\n")
if custom.read_bytes()[0] != 0x5A:
    raise SystemExit("load_rom did not flush the previous battery save")
print("mcp battery flush checks ok")
PY
pass mcp-battery-flush

"$NES" run "$WORKDIR/start.nes" --frames 8 --save-state "$WORKDIR/base.bnes" >/dev/null
printf '1-2 START\n' > "$WORKDIR/early.txt"
printf '9-10 START\n' > "$WORKDIR/late.txt"
a="$("$NES" run "$WORKDIR/start.nes" --load-state "$WORKDIR/base.bnes" --frames 4 --input "$WORKDIR/early.txt")"
b="$("$NES" run "$WORKDIR/start.nes" --load-state "$WORKDIR/base.bnes" --frames 4 --input "$WORKDIR/late.txt")"
c="$("$NES" run "$WORKDIR/start.nes" --load-state "$WORKDIR/base.bnes" --frames 4)"
python3 - "$a" "$b" "$c" <<'PY'
import json, sys
a, b, c = (json.loads(x) for x in sys.argv[1:])
if a["ram_crc32"] == c["ram_crc32"] and a["frame_crc32"] == c["frame_crc32"]:
    raise SystemExit("input frames 1-2 were not applied after load-state")
if b["ram_crc32"] != c["ram_crc32"] or b["frame_crc32"] != c["frame_crc32"]:
    raise SystemExit("input frames 9-10 were applied during a 4-frame process")
PY
"$NES" run --help | grep -q "start of this process"
pass load-state-input

python3 - "$WORKDIR/battery.sav" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
p.write_bytes(bytes(8192))
PY
"$NES" run "$WORKDIR/battery.nes" --frames 2 >/dev/null
if [[ -e "$WORKDIR/battery.sav.tmp" ]]; then
  bad sav-tmp-left
else
  pass sav-atomic
fi

exit "$fail"
