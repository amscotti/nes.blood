# Architecture

nes.blood is a Blood workspace with two packages. The split is the main
design decision: everything deterministic and hardware-facing lives in a
pure core with no host access, and all IO/windowing sits in frontends
that drive it.

## Layers

```
                bin/nes.blood  (root package "nes.blood", entry nes.main)
  ┌────────────────────────────────────────────────────────────────┐
  │ main.blood      entry point + command dispatch                 │
  │ commands.blood  headless CLI: run/info/trace/test/text +       │
  │                 flag parsing, palette/cheat loading            │
  │ play.blood      SDL window frontend (cmd_play loop, titles,    │
  │                 screenshot/slot path helpers)                  │
  │ mcp.blood       MCP protocol + Session (tools, save states)    │
  │ mcp_cmd.blood   MCP stdio loop (+ optional window playback)    │
  │ battery.blood   .sav load/flush, save-state file IO, atomic    │
  │                 writes via std.sys.Fs.write_atomic             │
  │ cli_text.blood  usage/help text                                │
  │ controls.blood  controls.json parsing (keyboard + gamepad)     │
  │ settings.blood  settings.json IO (scale/volume/mute/aspect/    │
  │                 fullscreen/rewind/last ROM)                    │
  │ rom.blood       .nes/.zip loading, inflate, ROM stem helpers   │
  │ sdl.blood       extern service declaration for the C glue      │
  └──────────────────────────────┬─────────────────────────────────┘
                                 │ depends on
  ┌──────────────────────────────┴─────────────────────────────────┐
  │ core/  package "nes_core" (caps: [], zero FFI, no Fs/Stdio)    │
  │   exec/cpu   6502 (+ unofficial opcodes)                       │
  │   ppu        dot-based PPU, sprite evaluation/fetch            │
  │   apu        pulse/triangle/noise/DMC, LUT mixer + HPF         │
  │   cart       iNES/NES 2.0 headers, MapperState enum + banks,   │
  │              Game Genie patching                               │
  │   machine    Machine aggregate (cpu+ppu+apu+cart+pads),        │
  │              inspect(), power_on/power_cycle                   │
  │   run        run_one_frame loop                                │
  │   state      .bnes serialization (v6, legacy v1-5 read)        │
  │   rewind     snapshot ring buffer (tip tracking)               │
  │   input      button parsing, input-script spans                │
  │   observe    text observation + memory profiles                │
  │   palette/png/wav/fmt/trace/cheat   output encoders, nestest   │
  │   bench      `blood bench` entry (bench_run_frame)             │
  └────────────────────────────────────────────────────────────────┘
  native/sdl_glue.c   the only C: SDL3 window/preview/audio/gamepad
  kit/ + tests/       conformance ROMs (fetch.sh + SHA-256 manifest),
                      black-box shell suites, MCP python checks
```

Dependency rules:

- `nes_core` must never touch files, stdio, the clock, or SDL. It
  records battery dirtiness and exposes state; frontends do all IO.
  `blood check` enforces this via `caps: []`.
- Frontends may depend on the core and on each other only through the
  shared `nes` namespace helpers in the root package (e.g.
  `write_file_atomic`, `load_battery`, `sav_path_for` in
  `battery.blood` are used by both `play` and MCP).
- The SDL window loop (`play.blood`) and the MCP `--window` loop
  (`mcp_cmd.blood`) are separate turn loops over the same `Machine`.

## Where to change things

| Task | Files |
|---|---|
| New mapper | `core/src/cart.blood` (`MapperState` variant, `default_for_sub`, bank logic, mapper read/write) + state read/write in `core/src/state.blood` (**bump `STATE_VERSION`**, keep legacy readers) + tests in `src/unit_tests.blood` |
| PPU/CPU/APU timing | `core/src/ppu.blood` / `exec.blood` / `apu.blood`, gated by `./dev test-roms` |
| New CLI flag/command | `src/commands.blood` (`parse_cli` lists) + `src/cli_text.blood` help + README CLI reference |
| New MCP tool | `src/mcp.blood` (`tools_list` JSON + `call_tool` arm) + README MCP section |
| Settings/controls format | `src/settings.blood` / `src/controls.blood` (shared with any future frontend; keep file formats stable) |
| Window behavior | `src/play.blood` (`cmd_play` loop) + `native/sdl_glue.c` hotkeys |
| Blood upgrade | see checklist below |

## Testing map

- `src/*_tests.blood` — unit + seeded property tests + `pkg/verify`
  property/model conformance (rewind ring). Run: `./dev test`.
- `tests/ship.sh`, `tests/invalid_input.sh`, `tests/mcp_2048.py` —
  black-box binary tests with generated ROMs (battery saves, save
  states, CLI exit codes, MCP wire behaviour).
- `kit/roms/` via `kit/roms/fetch.sh` (SHA-256 manifest) —
  `./dev test-roms`: nestest exact trace, Blargg suites, sprite-hit,
  MMC3. `./dev bench` reports speed + determinism CRCs.

## Blood upgrade checklist

1. Bump `VERSION` in `tools/install-blood.sh`, run it, confirm
   `blood --version`.
2. `BLOOD_TOOLCHAIN=local blood pkg update`, then
   `blood rewrite --to <prev> --from <cur>` preview and `--apply
   --allow-dirty` per that release's UPGRADE.md.
3. Bump pins: `workspace.blood` toolchain, `dev`
   `BLOOD_TOOLCHAIN`, workflow step names, README version refs.
4. Adopt only pull-worthy stdlib changes (e.g. `Fs.write_atomic`);
   check `blood lint --dead` stays at the bench-only false positive.
5. Gates: `./dev lint`, `./dev check`, `./dev build`, `./dev test`,
   `./dev test-roms`, `./dev bench`, packaging smoke test; push and
   watch CI (workflows run `blood pkg fetch` for locked deps).

## Branches

- `main` — SDL/CLI/MCP frontends above; this is the shipped product.
- `spike/pkg-ui` — experimental `pkg/ui` GUI frontend (`gui/`
  package, not in main's workspace). It shares `nes_core` and the
  settings/controls files, but is not merged; treat its internal
  Runner turn-pump replication as spike-grade.
