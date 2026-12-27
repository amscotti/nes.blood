#!/usr/bin/env bash
# Invalid CLI and MCP input must fail cleanly and leave the machine usable.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NES="$ROOT/bin/nes.blood"
fail=0
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$WORKDIR/loop.nes" <<'PY'
import pathlib, sys
header = bytearray(16)
header[0:4] = b"NES\x1a"
header[4] = 1
header[5] = 1
prg = bytearray(16384)
prg[0:3] = bytes([0x4C, 0x00, 0x80])
prg[0x3FFC] = 0x00
prg[0x3FFD] = 0x80
pathlib.Path(sys.argv[1]).write_bytes(bytes(header) + bytes(prg) + bytes(8192))
PY
ROM="$WORKDIR/loop.nes"

expect_exit() {
  local want="$1"
  local label="$2"
  shift 2
  set +e
  "$@" >/tmp/nes-invalid.out 2>/tmp/nes-invalid.err
  local got=$?
  set -e
  if [[ "$got" -eq "$want" ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label exit $got want $want"
    fail=1
  fi
}

expect_exit 2 "run frames abc" "$NES" run "$ROM" --frames abc
expect_exit 2 "run unknown option" "$NES" run "$ROM" --frames 10 --bogus
expect_exit 2 "trace bad pc" "$NES" trace "$ROM" --pc ZZZZ --lines 10

python3 - "$NES" "$ROM" <<'PY'
import json, subprocess, sys
nes, rom = sys.argv[1], sys.argv[2]

def session(calls):
    lines = ['{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"load_rom","arguments":{"path":"%s"}}}' % rom]
    lines.append('{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"status","arguments":{}}}')
    for i, call in enumerate(calls, start=3):
        lines.append(json.dumps({"jsonrpc":"2.0","id":i,"method":"tools/call","params":call}))
    lines.append('{"jsonrpc":"2.0","id":99,"method":"tools/call","params":{"name":"status","arguments":{}}}')
    proc = subprocess.run([nes, "mcp"], input="\n".join(lines) + "\n", text=True, capture_output=True)
    if proc.returncode != 0:
        raise SystemExit(f"mcp exited {proc.returncode}: {proc.stderr}")
    replies = [json.loads(line) for line in proc.stdout.splitlines() if line.strip()]
    return replies

def frame_of(reply):
    text = reply["result"]["content"][0]["text"]
    return json.loads(text)["frame"]

def check(label, call):
    replies = session([call])
    before = frame_of(replies[1])
    bad = replies[2]["result"]
    after = frame_of(replies[3])
    if not bad.get("isError"):
        raise SystemExit(f"FAIL {label}: call was accepted")
    if before != after:
        raise SystemExit(f"FAIL {label}: frame {before} -> {after}")
    print(f"PASS {label}")

check("read_memory past end", {"name":"read_memory","arguments":{"addr":65535,"length":16}})
check("step unknown button", {"name":"step","arguments":{"frames":4,"buttons":"JUMP","observe":"none"}})
check("step bad observe", {"name":"step","arguments":{"frames":4,"observe":"nope"}})
check("play_sequence bad later step", {"name":"play_sequence","arguments":{"steps":[{"frames":3,"buttons":"RIGHT"},{"frames":2,"buttons":"JUMP"}],"observe":"none"}})
check("play_sequence bad observe", {"name":"play_sequence","arguments":{"steps":[{"frames":3,"buttons":"RIGHT"}],"observe":"nope"}})
check("step player wrap", {"name":"step","arguments":{"frames":2,"player":257,"observe":"none"}})
PY

exit "$fail"
