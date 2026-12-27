# NES emulator: shared specification

## Goal
Build a complete, human-playable NES (NTSC) emulator in the language named in your task, with a built-in MCP server through which an AI model can see and play the running game. Several implementations in different languages follow this same document and are measured against each other, so the command-line contract, output formats and rules below are exact.

## Rules
- Write the CPU, PPU, APU, cartridge and controller code yourself, in the named language. Do not use emulator libraries, and do not copy or translate source from existing emulators. Hardware documentation such as the NESdev wiki, language documentation and test ROM source are fine.
- Third-party packages are allowed for everything around the core: SDL bindings, JSON, command-line parsing, PNG, base64. Keep them few, pin versions, and list each one in the README with its purpose.
- Use SDL3 for window, input and audio, dynamically linked, through a binding package or your own C bindings. C glue is allowed only for SDL, at most 200 lines, and never for emulation.
- Write idiomatic code for the language. The core runs on one thread. No SIMD, no unsafe tricks and no skipped work to win a benchmark: every frame is fully rendered and its audio generated, in headless mode too.
- The core is a library with no SDL, file, clock or network access. Front ends (window, headless, MCP) sit on top.
- Work on your own to the end. Decide open questions yourself and record them in the README under "Decisions". Never weaken a test, special-case a ROM, or claim a check you did not run. If something cannot be finished, say so plainly.

## Hardware scope
- **CPU:** all official and unofficial 6502 opcodes used by nestest and instr_test-v5, exact cycle counts, dummy reads and writes, NMI, IRQ, BRK, OAM DMA and DMC DMA stalls.
- **PPU:** dot-based background and sprite rendering, scrolling including mid-frame splits, 8x8 and 8x16 sprites, 8-sprite limit, sprite 0 hit, left-column clipping, greyscale, odd-frame skip, vblank and NMI timing. Colour emphasis is optional.
- **APU:** two pulse channels, triangle, noise and DMC, frame counter and its IRQ, non-linear mixer, 48 kHz mono output.
- **Cartridges:** iNES and NES 2.0 headers; mappers 0, 1, 2, 3 and 4; PRG RAM; battery saves written next to the ROM as `.sav` (window mode only). Reject bad or unsupported files with a clear error, never a crash.
- **Input:** two standard controllers.

## Determinism
- Power-on state: all RAM zero, A=X=Y=0, SP=$FD, P=$24, PC from the reset vector, 7 CPU cycles already elapsed, PPU at scanline 0, dot 21.
- A frame completes when the PPU reaches scanline 241, dot 1. Running N frames means executing whole CPU instructions until the Nth frame has completed since power-on.
- The same ROM and the same input always give the same frames, memory and audio.
- **Frame hash:** CRC-32 (the PNG/zlib one) over 61,440 bytes, row by row, each byte the 6-bit palette index (0-63) of a pixel, after greyscale and before RGB conversion.
- Convert to RGB with `palette.txt` (64 lines, `RRGGBB`).

## Command line
The executable is `nes`. JSON output is one object on one line on stdout. Logs go to stderr. Exit 0 on success, 1 on failure, 2 on bad usage.

- `nes.blood play ROM [--scale N] [--mute]`: opens a window at 60.0988 frames per second with sound. Default scale 3. Player 1: arrows, X = A, Z = B, Enter = Start, Right Shift = Select. Gamepads work when connected. P pauses, R resets, F5 saves state, F9 loads it, F12 writes a screenshot, Escape quits.
- `nes.blood run ROM --frames N [--input FILE] [--png FILE] [--wav FILE]`: headless, as fast as possible. Prints `{"frames":N,"cpu_cycles":C,"frame_crc32":"8 hex","ram_crc32":"8 hex","elapsed_ns":T}`. `ram_crc32` covers the 2 KB of internal RAM. `elapsed_ns` covers emulation only, not loading or file output.
- `nes.blood trace ROM --pc HEX --lines N`: starts at the given PC and prints one line per instruction before it executes, in the exact format of `nestest.log`.
- `nes.blood test ROM [--max-frames N]`: for test ROMs that report through $6000 (signature $DE $B0 $61 at $6001-$6003). Handles the $81 reset request. Prints `{"status":S,"passed":bool,"text":"...","frames":F}`. `status` is null if the signature never appears or time runs out. Default 3600 frames.
- `nes.blood text ROM --frames N [--input FILE] [--profile FILE]`: prints the text observation described below as JSON.
- `nes.blood mcp [ROM] [--window] [--profile FILE]`: the MCP server on stdio. `--window` also shows the game so a person can watch.

**Input file:** one entry per line, `START-END BUTTONS`, e.g. `60-65 START` or `100-160 RIGHT+A`. Frames are 1-based and inclusive, `#` starts a comment, and `P2:` before the buttons means player 2. Buttons: A B SELECT START UP DOWN LEFT RIGHT. The listed state applies from the start of the frame until its end.

## What an AI sees and does
MCP over stdio, protocol version `2025-11-25`, newline-delimited JSON-RPC 2.0. Emulated time moves only when a tool asks for it, so a slow model never loses because it is thinking. With `--window`, stepping is paced at normal speed.

**Text observation:**
`{"frame":F,"rows":[30 strings of 32 characters],"tiles":[30 arrays of 32 integers],"sprites":[{"i":0,"x":0,"y":0,"tile":0,"attr":0}],"memory":{},"ascii_guess":bool}`
- `tiles[r][c]` is the background tile number the PPU actually fetched for pixel (8c+4, 8r+4) of the last finished frame, so scrolling and split screens come out right. Use -1 where background rendering was off.
- `rows` turns each tile into one character: the profile's mapping if it has one; otherwise a space if the tile's 64 pixels are all colour 0 or the tile is -1; otherwise the ASCII character if the tile number is 0x20-0x5F; otherwise `#`. `ascii_guess` is true if the third rule was used anywhere.
- `sprites` lists OAM entries with a raw Y byte below 0xEF, in OAM order. `y` is the on-screen top line (raw Y + 1).
- `memory` holds the named values from the profile.

**Profile file (optional JSON, one per game):**
`{"name":"...","tiles":{"0x41":"A"},"memory":{"score":{"addr":"0x0010","length":2,"format":"u8|u16le|digits|bytes"}}}`
`digits` reads one decimal digit per byte, most significant first. `bytes` returns an array of integers.

**Tools:**
- `load_rom {path, profile?}`
- `reset {}`
- `step {frames, buttons?, player?, observe?}`: holds the listed buttons for that many frames (1-600), releases them, and returns the observation. `observe` is `text` (default), `image`, `both` or `none`.
- `play_sequence {steps:[{frames, buttons?}], observe?}`: several steps in one call, at most 3600 frames in total.
- `observe {mode}`: looks again without moving time. Images are 256x240 PNG in MCP image content.
- `read_memory {addr, length}`: CPU address space without side effects, at most 256 bytes.
- `save_state {slot}` and `load_state {slot}`: slots 0-9, in memory.
- `status {}`: ROM name, mapper, frame number, whether a ROM is loaded.

Tool descriptions must be good enough for a model that has never seen the program to play from them alone. Invalid input returns a tool error and leaves the game untouched.

## Development practices
- Provide a `./dev` script with `check`, `build` (optimized), `test`, `lint` and `format`. Every call appends a line to `build-log.jsonl`: `{"time":"ISO 8601","command":"check","exit":0,"seconds":1.2}`. Use `./dev` for every compile from the first one on, including the failures, and commit the log. It is part of the comparison.
- `./dev build` puts the executable at `bin/nes.blood`. (This kit spec is the historical task input; the shipped binary name is `nes.blood`.) Use the ecosystem's normal release settings and keep debug symbols out of the release build.
- Type everything the language lets you type. No lint or formatter warnings.
- Tests: unit tests for each component, plus the ROM checks below as one automated suite. Save and load state must be tested by comparing hashes of a continued and a restored run.
- `roms/fetch.sh` in this kit downloads every ROM at a fixed version and checks it. Do not commit the ROMs.
- Commit in small steps with clear messages. Push everything.

## Acceptance checks
1. `nes.blood trace nestest.nes --pc C000 --lines 8991` equals `nestest.log` exactly.
2. `nes.blood test` passes all 16 instr_test-v5 singles, both instr_timing singles, all 10 ppu_vbl_nmi singles and oam_read.
3. All 11 sprite-hit ROMs show a pass on screen. They do not use $6000, so read the screen.
4. mmc3_test_2 singles 1, 2 and 5 pass. Report 3, 4 and 6 as they come out; 5 and 6 describe different chip revisions, so one of them failing is expected. apu_test: report each result.
5. The five games boot, respond to input and look right: 2048, Chase, Rainfall, Thwaite (mapper 0) and Nova the Squirrel (mapper 1). Save a screenshot of each during play, and look at it.
6. Window mode opens, draws, plays sound and takes input. Check it on a virtual display if there is no real one, and say what you could not check.
7. An MCP client script starts a new game of 2048, makes at least 20 moves using only the text observation, and saves an image observation at the end.
8. Running any game twice with the same input file gives identical output, and a truncated or corrupt ROM gives a clean error.
9. `nes.blood run` reaches at least 60 frames per second. Report the speed for 10,000 frames of each game.

## Report back
- `README.md`: what it is, install and run steps for Linux and macOS on Apple silicon, controls, how to connect an AI client, dependencies, decisions, known gaps.
- `RESULTS.md`: every acceptance check with pass, fail or not run, the command used, and the measured output.
- `DEVLOG.md`: what the language made easy, what it made hard, which compiler errors helped or misled, bugs that got past the compiler, places where documentation was missing or wrong, and library gaps you had to fill yourself. Be specific and honest; include examples.
- Final message: a short summary, the acceptance table, and what remains unfinished.

## Clarifications
These settle points the spec left open. They apply to every implementation.
- **Tool results:** JSON goes in one MCP text content item, as a single object. A text observation is exactly the object described in the spec. `both` returns that text item followed by one image item; `image` returns the image item; `none` returns `{"frame":F}`.
- **`read_memory`:** returns `{"addr":N,"bytes":[integers]}`. `addr` accepts an integer or a hex string such as `"0x0335"`.
- **`status`:** returns `{"loaded":bool,"name":string or null,"mapper":integer or null,"frame":integer}`.
- **Tool errors:** invalid arguments return a normal tool result with `isError` true and a short text message. An unknown tool name may be either that or a JSON-RPC error.
- **`frame`:** the number of completed frames since power-on, so `nes.blood text --frames N` prints N.
- **Reset:** `reset` and the R key restart the game from the power-on state, with frame 0. Battery RAM is kept.
- **Before the first frame:** every tile is -1, every row is spaces, and the image is all palette index 0x0F.
- **CRC values:** 8 lowercase hex digits, zero padded.
- **`nes.blood test`:** `status` is an integer (the byte at $6000) or null.
- **Input file, player 2:** `60-65 P2:START`. Spaces after the colon are allowed.
- **WAV:** 16-bit PCM, mono, 48,000 Hz. The sample count may differ from the exact duration by up to one frame of audio.
- **Sprite-hit ROMs:** their screen text uses ASCII tile numbers, so a pass appears as `PASSED` in `rows` without a profile.
