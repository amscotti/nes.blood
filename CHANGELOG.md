# Changelog

## Unreleased

- Toolchain upgraded from Blood 0.0.23 to 0.0.25 (0.0.24 migration rules applied; `verify` test dependency updated). Battery/save writes now go through `std.sys.Fs.write_atomic` (exclusive temp + rename, symlink-safe).
- Seeded property tests and a `pkg/verify` fuzz property for save-state robustness, plus an exhaustive model-conformance proof for the rewind ring.
- MMC3A Rev A reload-trigger fix; `mmc3_test_2` 6-MMC3_alt now asserted via a NES 2.0 submapper 4.1 header patch in the ROM suite.

## v1.0.0

First public release of nes.blood, an NTSC NES emulator written in Blood 0.0.23.

- Full CPU (official + unofficial opcodes), dot-based PPU, and APU implementation in Blood; SDL3 used only for the window, keyboard/gamepad, and audio.
- Cartridge support: mappers 0 (NROM), 1 (MMC1 incl. 512 KiB SUROM), 2 (UxROM), 3 (CNROM), 4 (MMC3 incl. NES 2.0 submapper 4.1 MMC3A), 7 (AxROM), 9 (MMC2), 10 (MMC4), 11 (Color Dreams), 66 (GxROM), 71 (Camerica). Unsupported mappers are rejected with a clean error.
- Windowed play with resizable window, 2 keyboard players (remappable via `controls.json`), up to 2 gamepads with hot-plug, drag-and-drop ROM loading, and Ctrl/Cmd+O open dialog.
- 9 quick save-state slots (with overwrite confirmation), file save states (`.bnes`, format v6), battery `.sav` saves written atomically, 10-second rewind ring buffer, Tab fast-forward, pause/frame-step, custom palettes, Game Genie cheats, and F12 screenshots.
- Headless `run` (JSON stats, PNG/WAV output), `info`, `trace`, `test`, and `text` commands.
- MCP server (`nes.blood mcp`, protocol 2025-11-25) with 16 tools for agents and automated testing: deterministic `step`/`play_sequence`, text/image `observe`, `read_memory`, `debug_state`, save states, rewind, and cheats. Optional `--window` mode shows the game while stepping, including live keyboard/gamepad takeover.
- Release archives for Linux x86_64 and macOS arm64 bundle SDL3 next to the binary and ship with `SHA256SUMS.txt`.
- Verified against nestest (exact trace match), Blargg instruction/timing, PPU vblank/NMI, sprite-hit, MMC3, and APU test ROMs; see `RESULTS.md`.
