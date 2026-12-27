#!/usr/bin/env python3
"""Play 2048 through the MCP server using only text observations."""
import json
import subprocess
import sys

ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
NES = f"{ROOT}/bin/nes.blood"
ROM = f"{ROOT}/kit/roms/games/2048.nes"
IMAGE = sys.argv[2] if len(sys.argv) > 2 else "/tmp/mcp-2048.png"

proc = subprocess.Popen(
    [NES, "mcp"],
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    text=True,
)
next_id = 1


def rpc(method, params=None):
    global next_id
    msg = {"jsonrpc": "2.0", "id": next_id, "method": method}
    next_id += 1
    if params is not None:
        msg["params"] = params
    proc.stdin.write(json.dumps(msg) + "\n")
    proc.stdin.flush()
    line = proc.stdout.readline()
    return json.loads(line)


def tool(name, arguments):
    reply = rpc("tools/call", {"name": name, "arguments": arguments})
    result = reply["result"]
    if result.get("isError"):
        raise SystemExit(result["content"][0]["text"])
    return result


def text_of(result):
    return json.loads(result["content"][0]["text"])


rpc("initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "mcp-2048", "version": "0"}})
proc.stdin.write(json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}) + "\n")
proc.stdin.flush()
tool("load_rom", {"path": ROM})
tool("step", {"frames": 40, "buttons": "", "observe": "none"})
tool("step", {"frames": 8, "buttons": "START", "observe": "none"})
tool("step", {"frames": 40, "buttons": "", "observe": "none"})

moves = 0
direction = ["RIGHT", "DOWN", "LEFT", "UP"]
while moves < 20:
    before = text_of(tool("observe", {"mode": "text"}))
    moved = False
    for button in direction:
        tool("step", {"frames": 6, "buttons": button, "observe": "none"})
        after = text_of(tool("step", {"frames": 16, "buttons": "", "observe": "text"}))
        if after["tiles"] != before["tiles"]:
            moves += 1
            print(f"move {moves}: {button} frame {after['frame']}")
            moved = True
            break
    if not moved:
        raise SystemExit("no legal move left before 20 moves")

image = tool("observe", {"mode": "image"})
import base64
png = base64.b64decode(image["content"][0]["data"])
open(IMAGE, "wb").write(png)
print(f"moves {moves}")
print(f"image {IMAGE} {len(png)} bytes")
proc.stdin.close()
proc.wait(timeout=5)
if moves < 20:
    raise SystemExit(1)
