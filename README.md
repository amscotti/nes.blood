# nes.blood

[![BloodPkg](https://bloodpkg.org/badge/amscotti/nes.blood.svg)](https://bloodpkg.org/pkg/amscotti/nes.blood/)

An experiment in building a Nintendo Entertainment System (NES) emulator in [Blood](https://github.com/anomalyco/blood) 0.0.25 — capable of playing real games. The CPU, PPU, APU, cartridge mappers, and controllers are all implemented in Blood in this repository; SDL3 is used only for the window, keyboard, gamepad, and audio, through `native/sdl_glue.c`.

![nes.blood running The Legend of Zelda at its title screen](docs/nes.blood.png)

The release binary is `bin/nes.blood`.

## Download (prebuilt)

Release archives `nes.blood-v<version>-linux-x86_64.tar.gz` and `nes.blood-v<version>-macos-arm64.tar.gz` bundle SDL3 next to the binary — keep `libSDL3.so.0` / `libSDL3.0.dylib` in the same directory as `nes.blood`, then run:

```sh
tar xzf nes.blood-v1.0.0-<platform>.tar.gz
cd nes.blood-v1.0.0-<platform>
./nes.blood play path/to/game.nes
```

Verify downloads against the published `SHA256SUMS.txt` (`shasum -a 256 -c SHA256SUMS.txt` on macOS, `sha256sum -c SHA256SUMS.txt` on Linux). Prebuilt platforms: Linux x86_64 (built on Ubuntu 24.04 runners; needs glibc 2.39+) and macOS 15+ on Apple silicon. There is no Intel Mac or Linux-arm64 archive yet. The macOS build is ad-hoc signed, not notarized: if Gatekeeper blocks a downloaded copy, clear quarantine with `xattr -dr com.apple.quarantine <extracted-dir>`. Linux desktops still need the usual X11/Wayland/audio client libraries SDL3 links against (see the apt list in `setup-sdl3.sh`).

## Requirements

- Blood 0.0.25 on `PATH`
- Clang
- SDL3 as a shared library, found through `pkg-config` or Homebrew, or built by `setup-sdl3.sh`

Blood 0.0.25 is published at [anomalyco/blood v0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25). The official installer is `https://raw.githubusercontent.com/anomalyco/blood/HEAD/tools/install/install.sh` and installs under `$HOME/.blood`. This repo's `tools/install-blood.sh` does the verified manual install for you (checksum check, unpack under `~/.local/blood`). A manual install can download the matching archive and `SHA256SUMS.txt` from that release, verify the checksum, and unpack `blood` into `$HOME/.local/blood`. Linux builds of the Blood toolchain need glibc 2.27 or newer. The macOS archive is Apple Silicon only.

```sh
# Linux x86_64 example. Use linux-arm64 or macos-arm64 on those hosts.
curl -fsSLO https://github.com/anomalyco/blood/releases/download/v0.0.25/SHA256SUMS.txt
curl -fsSLO https://github.com/anomalyco/blood/releases/download/v0.0.25/blood-0.0.25-linux-x86_64.tar.gz
grep 'blood-0.0.25-linux-x86_64.tar.gz' SHA256SUMS.txt | sha256sum -c
mkdir -p "$HOME/.local/blood"
tar xzf blood-0.0.25-linux-x86_64.tar.gz -C "$HOME/.local/blood"
export PATH="$HOME/.local/blood:$PATH"
```

On macOS, `brew install sdl3 pkg-config` is enough for SDL3. `setup-sdl3.sh` reads `pkg-config` and `brew --prefix sdl3`, then copies headers into `vendor/include`. On Linux, the same script uses an existing `sdl3` pkg-config install when one is present, and builds SDL3 3.4.22 from source only when it is missing.

## Build

```sh
./dev build
```

`./dev build` writes `bin/nes.blood`. It does not need test ROMs. `./dev check`, `./dev test`, `./dev test-roms`, `./dev bench`, `./dev lint`, and `./dev format` are the other driver commands.

## Run

```sh
bin/nes.blood play path/to/game.nes
bin/nes.blood play path/to/game.zip
bin/nes.blood play
bin/nes.blood run path/to/game.nes --frames 600 --png frame.png --wav out.wav
bin/nes.blood text path/to/game.nes --frames 120
bin/nes.blood mcp path/to/game.nes
bin/nes.blood --help
bin/nes.blood --version
```

Flags may appear before or after the ROM path. Bad usage exits 2. `nes.blood <command> --help` and `nes.blood <command> -h` print that command's usage and exit 0.

## CLI reference

- `nes.blood play [ROM] [--scale N] [--mute] [--sram PATH] [--load-state PATH] [--save-state PATH] [--rewind-seconds N] [--no-rewind] [--controls PATH] [--palette PATH] [--cheat CODES]`
- `nes.blood run ROM --frames N [--input FILE] [--png FILE] [--wav FILE] [--sram PATH] [--load-state PATH] [--save-state PATH] [--palette PATH] [--cheat CODES]`
- `nes.blood info ROM`
- `nes.blood trace ROM --pc HEX --lines N`
- `nes.blood test ROM [--max-frames N]`
- `nes.blood text ROM --frames N [--input FILE] [--profile FILE] [--sram PATH]`
- `nes.blood mcp [ROM] [--window] [--profile FILE] [--palette PATH]`

A ROM path may be a `.nes` file or a `.zip` archive. The loader uses the first `.nes` entry in the archive. Stored entries and deflate entries are accepted. An entry larger than 16 MiB, a missing `.nes` entry, or a corrupt archive is rejected with a clear error. Default battery and quick-save names come from the archive stem, so `zelda.zip` uses `zelda.sav` and `zelda.slot1.bnes`.

`nes.blood run` prints `{"frames":N,"cpu_cycles":C,"frame_crc32":"8 hex","ram_crc32":"8 hex","elapsed_ns":T}`. Headless runs keep audio samples only when `--wav` is set.

`--load-state` restores a `.bnes` file before the first frame. `--save-state` writes one on exit. `--input` frame numbers are counted from the start of this process. After `--load-state`, script frame 1 is the first frame executed after the load, not the saved frame number plus one.

## Window controls

The window is resizable. `nes.blood play` with no ROM reopens the last ROM from `settings.json` when it still exists, otherwise it opens an empty window titled `nes.blood - Drop a ROM or press Ctrl+O` and waits for a dropped `.nes` or `.zip` file, or for the Open dialog. With a ROM loaded, the title is `nes.blood - <rom_filename> [Slot N]`, with live tags `PAUSED`, `REWIND`, `FAST`, `MUTED`, and `CHEAT` when those states are active. Quick-save, quick-load, reset, `.sav` flush, fullscreen, and aspect changes show a short status in the title.

Player 1: arrow keys, X = A, Z = B, Enter = Start, Right Shift = Select. Player 2: I/J/K/L = Up/Left/Down/Right, H = A, G = B, O = Start, U = Select. Up to two gamepads can be connected. The first pad is Player 1 and the second is Player 2. Each pad uses the digital D-pad and the left analog stick, with a deadzone of about 12000. Pads can be plugged in or removed while the window is open.

- P pauses, `.` advances one frame while paused, R restarts from power-on, Escape quits
- M toggles audio mute live, `-` and `=` adjust volume in 10% steps
- F5 quick-saves and F7 or F9 quick-loads `<rom_stem>.slot<N>.bnes` (pressing F5 on an occupied slot warns first; press F5 again within a few seconds to overwrite)
- `1`–`9` select slots 1–9. F1–F4 select slots 1–4
- Hold Backspace to rewind. Release it to resume from that point
- Hold Tab to fast-forward at about 4x. Audio is dropped while Tab is held so playback does not lag on release
- F6 flushes battery RAM immediately
- F10 toggles pixel-perfect integer scaling and a 4:3 NTSC aspect ratio
- F11 or Alt+Enter toggles borderless fullscreen
- Ctrl+O, or Cmd+O on macOS, opens a file dialog for `.nes` and `.zip` files
- Drop a `.nes` or `.zip` file on the window to switch games
- F12 writes `nes-screenshot.png` (later shots use `nes-screenshot-1.png`, `-2`, … instead of overwriting)

Scale, volume, mute, aspect, fullscreen, rewind length, and the last ROM are remembered in `$XDG_CONFIG_HOME/nes.blood/settings.json` (or `~/.config/nes.blood/settings.json`) and restored on the next `play`; CLI flags still win for that run. A wrong-size `.sav` at `play` startup warns and disables `.sav` writes for the session rather than refusing to start; headless commands still error.

Switching ROMs writes the previous game's dirty battery `.sav` first, clears rewind history, carries any `--cheat` codes over to the new game, and loads the new game's `.sav`. If the new file cannot be loaded, the current game keeps running, or the window stays empty, and the error is shown on stderr and in the title.

Optional key bindings are read from `--controls PATH`, otherwise from `$XDG_CONFIG_HOME/nes.blood/controls.json`, or from `~/.config/nes.blood/controls.json` when `XDG_CONFIG_HOME` is unset. A missing default file keeps the defaults. Invalid JSON or an unknown key name prints a warning and keeps going. Gamepad buttons can be remapped with `gamepad1`/`gamepad2` objects using SDL gamepad button names (`SOUTH`, `EAST`, `NORTH`, `WEST`, `BACK`, `START`, `DPAD_UP`, …).

```json
{
  "player1": {
    "a": "X",
    "b": "Z",
    "select": "Right Shift",
    "start": "Return",
    "up": "Up",
    "down": "Down",
    "left": "Left",
    "right": "Right"
  },
  "player2": {
    "a": "H",
    "b": "G",
    "select": "U",
    "start": "O",
    "up": "I",
    "down": "K",
    "left": "J",
    "right": "L"
  },
  "gamepad1": {
    "a": "SOUTH",
    "b": "EAST",
    "select": "BACK",
    "start": "START",
    "up": "DPAD_UP",
    "down": "DPAD_DOWN",
    "left": "DPAD_LEFT",
    "right": "DPAD_RIGHT"
  }
}
```

Key names are SDL key or scancode names and are matched case-insensitively.

Default rewind history is about 10 seconds: 300 snapshots, one every 2 frames. `--rewind-seconds N` changes that window, up to 60 seconds. `--no-rewind` turns the ring buffer off.

## Battery saves

When the iNES header sets the battery bit, PRG-RAM is battery-backed. NES 2.0 uses the PRG-RAM and PRG-NVRAM sizes from header byte 10. If those sizes are absent, the emulator uses 8 KiB.

On ROM load, the emulator reads `<rom_path_without_ext>.sav`, or the path given by `--sram`. MCP `load_rom` accepts the same override as `sram_path`. A missing file starts with clear RAM. A file whose size does not match PRG-RAM is rejected with an error on the headless CLI and MCP, and does not crash; windowed `play` warns and disables `.sav` writes for that session instead (see Window controls).

Dirty PRG-RAM is written to `<path>.tmp` and then renamed over the `.sav` file, so an interrupted flush leaves the previous save intact. This happens on clean exit, reset, and F6. Window mode also flushes about every 300 frames. Non-battery cartridges never write a `.sav` file.

MMC1 ignores the second of two writes on consecutive CPU cycles to `$8000-$FFFF`, which is what `INC` and other read-modify-write instructions do. A write with bit 7 set still resets the shift register. Power-on leaves the shift register at `$10`, control at `$0C`, and PRG-RAM enabled.

## Save-state files

A `.bnes` file starts with magic `BNES`, a `u32` format version, a CRC-32 of the ROM bytes, the payload length, the payload, and a CRC-32 of the payload. The current version is 6. Versions 1–5 still load. Version 6 stores shrunk 960-entry `tile_fb`, per-scanline PPU colour emphasis, tagged `MapperState` (including MMC3A `rev_a` and mappers 10, 11, 66, 71), APU high-pass filter state, and omits transient audio samples and immutable CHR-ROM. Loading a missing, truncated, corrupt, wrong-version, or wrong-ROM file, or a payload with invalid vector lengths, indices, or out-of-range fields, reports an error and leaves the machine unchanged.

## MCP

`nes.blood mcp` speaks MCP protocol `2025-11-25` on stdio, one JSON-RPC message per line. Pass `--window` to watch the game at normal speed while stepping; a human at the keyboard or gamepad can take over during those bursts (their buttons are OR'd in). Tools:

- `load_rom` (`path`, optional `profile`, optional `sram_path`), `reset`, `step`, `play_sequence` (each step may set `player` 1 or 2; buttons are case-insensitive, e.g. `right+A`), `observe`, `read_memory`, `debug_state`, `status`. `path` may be a `.nes` file or a `.zip` archive.
- `add_cheat` (`code`), `list_cheats`, `clear_cheats` for 6- or 8-letter Game Genie codes
- `save_state` and `load_state` keep the in-memory slots 0–9
- `save_state_file` and `load_state_file` read and write `.bnes` files
- `rewind` takes exactly one of `frames` or `steps`, then returns the observation

Time advances only when a tool asks. JSON-RPC notifications without an `id` are ignored cleanly. A malformed line, a non-object JSON value, or end of input returns a clean error or exits 0. Trust note: `load_rom` and the state-file tools take arbitrary filesystem paths, so only connect this server to MCP clients you trust.

## Tests

`./dev test` runs the ROM-free unit tests and the generated-ROM integration scripts. `./dev test-roms` runs nestest, Blargg, and the other fetched conformance ROMs. If those ROMs are absent, `./dev test-roms` skips cleanly. Fetch them with `kit/roms/fetch.sh` when you want that suite.

`./dev bench [FRAMES]` (default 10000) runs each game in `kit/roms/games/` headless and prints frames per second plus `cpu_cycles` and the frame/RAM CRC-32s, so speed and determinism are comparable across machines and releases. It skips cleanly when the fetched ROMs are absent. `RESULTS.md` records the last full verification.

The unit suite also carries seeded property tests (save-state round-trip and continuation equivalence, corrupted-state loader robustness, input-parser totality and span round-trip, rewind ring invariants) and a `pkg/verify` model-conformance proof of the rewind ring against an abstract model. Run them with `./dev test`; `blood test --fuzz <seconds>` and `--replay <token>` drive the tape-based searches VM-side when investigating failures.

## CI

GitHub Actions installs Blood 0.0.25 from the verified release archives above, installs or builds SDL3, then runs `./dev lint`, `./dev check`, `./dev build`, `./dev test`, `./dev test-roms`, and `./dev bench 120`. Tag builds named `v*` assert the tag matches `package.blood`, then upload Linux and macOS archives (with `CHANGELOG.md` as the release notes). `tools/package-release.sh` bundles the SDL3 library and its license next to the binary (macOS: `libSDL3.0.dylib` with an `@loader_path` reference, ad-hoc re-signed; Linux: `libSDL3.so.0` with a `$ORIGIN` rpath via `patchelf`), smoke-tests the packaged binary on a generated ROM, and writes a deterministic, checksummed archive — so release downloads run without a system SDL3 install.

## Dependencies

- Blood standard library: JSON, CRC-32, base64, deflate, files, and the clock.
- SDL3, dynamically linked, for the window front end only. Release archives bundle it next to `nes.blood` (`libSDL3.0.dylib` on macOS, `libSDL3.so.0` on Linux) together with `LICENSE-SDL3.txt`; building from source still needs a system SDL3. Linux desktops still need the usual X11/Wayland client libraries SDL3 links against.
- No emulator library.

## Architecture

Two Blood packages: `nes_core` in `core/` is the pure, zero-FFI emulator (CPU/PPU/APU/mappers/state, no file or window access), and the root `nes.blood` package adds the SDL window (`play`), headless CLI (`run`/`info`/`trace`/`test`/`text`), MCP server, and all file IO (battery saves, settings, controls) on top of it. See [ARCHITECTURE.md](ARCHITECTURE.md) for the layer map, dependency rules, extension recipes, and the Blood-upgrade checklist.

## Decisions

- Power-on follows the spec: RAM is zero, A = X = Y = 0, SP = $FD, P = $24, 7 CPU cycles have elapsed, and the PPU starts at scanline 0, dot 21.
- A frame ends at scanline 241, dot 1. `frame` counts completed frames since power-on.
- `reset` and the R key call the same power-on restart. Battery RAM is kept. The hardware reset used by a Blargg `$81` request stays a normal 6502 reset.
- NMI is sampled after the first PPU dot of each CPU cycle. `$2002` vblank and `$2000` NMI use separate flags, because the two tests clear them at different dots.
- Background pixels are emitted before the shifters advance. Sprite X does not wrap onto the left edge.
- MMC3 samples A12 from the PPU address bus every dot and clocks after A12 has been low for 3 dots. Empty sprite slots still fetch tile `$FF`.
- Controller reads return the button bit in bit 0 and leave the upper bits as open bus.
- In-memory save states remain a raw machine image. Disk save states wrap that image in the `BNES` file format.
- Battery saves are loaded and written by the front ends. The core records dirty PRG-RAM and does not open files.
- Headless `run` mixes audio only when `--wav` is requested, so a long run does not accumulate samples.
- WAV output is 16-bit PCM, mono, 48,000 Hz.
- `./dev format` runs `blood lint --fix`. This toolchain has no separate formatter.
- Colour emphasis (`$2001` bits 5–7) is applied per scanline during RGB conversion, leaving the 6-bit `fb` and `frame_crc32` untouched. Custom palettes (`--palette PATH`) accept 192-byte raw `.pal` files or 64-line `RRGGBB` hex files.
- Cartridge support covers mappers 0 (NROM), 1 (MMC1 including 512 KiB SUROM), 2 (UxROM), 3 (CNROM), 4 (MMC3B default and NES 2.0 submapper 4.1 MMC3A), 7 (AxROM), 9 (MMC2), 10 (MMC4), 11 (Color Dreams), 66 (GxROM), and 71 (Camerica).
- The pure emulation core lives in the `nes_core` workspace package (`core/package.blood`, `caps: []`, zero FFI). The root package (`nes.blood`, entry `nes.main`) adds SDL3 windowing, CLI, MCP, and ZIP loading.
- The shipped binary is `bin/nes.blood`, and SDL reports the app name as `nes.blood` (macOS menu/About, window title), so the OS shows `nes.blood`, not `nes`.

## Known gaps

- `mmc3_test_2` tests 1–5 pass. Test 6 (`6-MMC3_alt`) passes too when its header is patched to NES 2.0 submapper 4.1 (MMC3A Rev A behavior, as the suite does); under its shipped default Rev B header it fails as expected.
- Sprite evaluation is done at dot 257 rather than across dots 65 through 256. The sprite-hit ROMs still pass.
- MMC1 maps the 8 KiB CPU window at `$6000-$7FFF` onto the start of PRG-RAM. Larger NES 2.0 NVRAM is stored and saved, and the upper banks are not selected by a separate RAM bank register.
- Mappers 9, 10, 11, 66, 71, SUROM, and MMC3A are covered by synthetic unit tests but not yet by external hardware test ROM suites; treat those as less validated than mappers 0–4.
- Game Genie cheats are not stored in save states and stay active across `reset`/`load_state` (MCP `clear_cheats` removes them); cheats passed with `--cheat` carry over when a ROM is dropped onto the window.
- No Zapper/light-gun or mouse support yet, and only the first two gamepads are used.

## License

MIT. See `LICENSE`.
