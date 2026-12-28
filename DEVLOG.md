# Development log

## What Blood made easy

Services made the split between the core and the front ends concrete. The machine code does not mention files, the clock, or SDL. `main` provides `std.sys.Host` and the SDL service, and the headless commands never open a window.

`fails` made ROM and input errors stay visible. `Cart.load` fails with `CartError`, and `main` turns that into a stderr line and exit 1. A truncated ROM does not crash.

`@overflow(wrap)` matches 6502 arithmetic. Once the annotation was on the CPU helpers, the nestest trace matched without a pile of masking casts.

## What Blood made hard

Ownership shows up at every PPU and cartridge call. The PPU step takes `mut cart`, and a mapper read during rendering cannot also borrow the machine. Several early versions failed the checker because a `view` escaped or a cart field was assigned while another borrow was live. The fix was usually to clone the small mapper state or to finish the borrow before the next call.

Slices passed to C are not plain pointers. The FFI guide says `[T]` is `(ptr, size_t)`. The first SDL glue declared `uint8_t *buttons`. Blood then passed the length as the second argument, the C function treated that length as the hotkey pointer, and `nes play` crashed with `SIGSEGV` at address 1. Marking the Blood parameters `@ptr` fixed it. The crash happened only in window mode, so the headless tests did not catch it.

`blood lint --fix` is the formatter. It exits non-zero while advice remains, even when `blood lint` itself exits 0. The advice list is long: redundant `@overflow(wrap)` on functions whose arithmetic the checker does not see as wrapping, and copy structs that are not marked `@derive(Copy)`. Those are advice, not warnings.

## Compiler messages

The checker messages were usually specific. A rejected `eprintln(...)?` said the call does not fail. A missing JSON array accessor said to use `is_array`, `len`, and `at_view` rather than `as_array`. Those messages pointed at the real mistake.

One message was less helpful. After a failed SDL open, an earlier build continued far enough to crash, and the only report was `blood crash: SIGSEGV` with addresses and no Blood function names. The backtrace did not say that the C call had received a length instead of a pointer.

Integer overflow traps. `read_memory` added a byte offset to a `u16` address, so addr 65535 with length 16 killed the MCP server with `blood trap: integer_overflow`. The same narrowing hid another bad input: `player` 257 became `u8` 1 and the step ran. Both checks now happen on the wider integer before any conversion or addition.

`step` used to validate `observe` only after the frames had run, so a bad observe returned an error and still changed the game. `play_sequence` had the same order for `observe`, and a non-string `buttons` value was treated as no buttons. Argument checks now finish before the first frame.

CLI parse errors used to exit 1, and an unknown option such as `--bogus` was ignored. Bad usage now exits 2.

## Bugs that got past the compiler

Several bugs compiled cleanly and failed only on a test ROM or a screenshot.

- Background pixels were one pixel late because the shift registers advanced before the pixel was emitted.
- Sprite X = 255 wrapped onto the left edge because the subtraction was done in `u8`.
- MMC3 tests 1, 2, and 5 stayed silent until empty sprite slots fetched tile `$FF` and toggled A12.
- `ppu_vbl_nmi` test 05 needed NMI sampled after the first dot of the CPU cycle. Test 07 needed a separate vblank flag for `$2000`. Test 08 needed the write to land after the first dot, and the NMI flag to clear at scanline 260, dot 339.
- Odd-frame skip used rendering latched at the wrong dot until the latch moved to pre-render dot 336.
- An empty cartridge with no PRG bytes divided by zero when the MCP server powered on before a ROM was loaded.
- Background palettes were one tile late. Pattern bits were loaded as a byte into the shift register, but attribute bits were fed in one shift at a time. The pattern reached the output after 8 shifts, and the palette reached it after 16, so the left side of each tile used the previous tile's palette. Tile shapes stayed correct, which is why the earlier screenshot checks missed it: the pictures looked like the games, and the wrong colour was a narrow strip. The timing ROMs do not check palette alignment either. The attribute bits are now loaded into the low half of the shift register together with the pattern bits, and a regression test checks the palette on both sides of a tile boundary, including with fine X scroll.

## Documentation

The Blood 0.0.23 guides in the local install covered tests, FFI slice passing, and `blood test`. The MCP and JSON notes were enough to parse tool arguments. The NES behavior came from the task spec and from the test ROMs, not from Blood docs.

The task spec left several output shapes open. The later clarifications fixed the MCP result object, `read_memory`, `status`, reset, CRC text, player 2 input, WAV format, and the sprite-hit `PASSED` text. Those rules are implemented as written.

## Library gaps

There is no PNG or WAV package in this tree, so both writers are small local functions. Base64 comes from the standard library. SDL is reached only through the C glue, because the window, event, and audio calls are a C API.

## Post-review fixes and Blood modernization

- **Workspace split & zero lints:** Split the pure core into `core/package.blood` (`nes_core`, `caps: []`, no FFI), replaced flat `Cart` mapper fields with `@derive(Copy) pub enum MapperState`, added `@derive(Copy)` to value structs (`Cpu`, `Pad`, `Pulse`, `Triangle`, `Noise`, `Dmc`, `InputSpan`), removed all 35 redundant `@overflow(wrap)` annotations, unified `push_json_escaped`, and adopted `std.bytes.Bytes`/`Reader`, `@derive(std.Json)`, `std.mem.take`, `MemFs`, `@budget(max_heap_allocs: 0)`, and `blood bench`. `blood lint` now reports 0 findings.
- **Bugs caught and fixed:**
  - `nes play` rewind compared full `save_bytes()` snapshots against live state after `take_samples()` drained audio, pinning rewind to a single frame. Replaced with `tip_live`/`tip_frame`/`tip_cycles` tracking.
  - `Ppu.fetch_bg` fetched `bg_hi` on phases 3–7 (5× per tile) instead of driving the bus on even phases (`0, 2, 4, 6`) and reading on odd phases (`1, 3, 5, 7`). Combined with penultimate-dot 6502 IRQ polling (`irq_defer`/`irq_after_two_dots`) and VBlank `bus_addr` updates, `mmc3_test_2` `4-scanline_timing` now passes cleanly.
  - `text_observation` tile IDs were shifted 2 columns left (missing 2-slot `nt_cur`/`nt_next` pipeline) and blank detection checked palette low bits instead of 2-bit CHR opacity (`bg_tile_nonempty`).
  - `rom_stem` and `looks_like_zip` sliced `path[path.len() - 4..]` by raw byte offset, trapping `utf8_boundary` on filenames like `"日é"`; replaced with ASCII byte-tail matching.
  - APU noise clocked at half rate (`NOISE_PERIOD` is in CPU cycles) and `mix()` had a `-28000` silent DC offset (replaced with `PULSE_LUT`/`TND_LUT` and a 1st-order DC-blocking HPF).
  - `setup-sdl3.sh` used `cp -a` which left a dangling symlink for macOS Homebrew SDL3 headers; switched to `cp -RL`.
  - Hardened save-state deserialization (`STATE_VERSION = 6`, shrunk 960-entry `tile_fb`, skips immutable CHR-ROM and transient `apu.samples`, validates all lengths/indices), MCP transactional `load_rom`/notifications/UTF-8 line buffering/`--window`, `cmd_play` `IoError` handling and `sav_disabled` protection, and mutex-protected `g_dialog_open` in `native/sdl_glue.c` (trimmed from 355 to 199 lines).
- **Added features:** NES 2.0 submapper 4.1 (MMC3A), mappers 10 (MMC4), 11 (Color Dreams), 66 (GxROM), 71 (Camerica), 512 KiB MMC1 SUROM, per-scanline colour emphasis, custom `--palette` loading (192B `.pal` or 64-line hex), Game Genie codes (`--cheat`, MCP `add_cheat`/`clear_cheats`), `nes info`, MCP `debug_state`, and live window `M`/`.`/`-`/`=` controls.
- **Property tests & model checking (2026-12-28):** Blood's testing guide offers seeded tests, tape-based `pkg/verify` properties (shrinking + `--replay`), and model drivers (`explore`/`conform`/`linearizable`). Adopted where they fit the sequential deterministic core: seeded property tests for save-state round-trip/continuation, corrupted-state loader robustness (the `bounds_check` trap class found in review), input-parser totality + span round-trip, and rewind ring invariants; a `verify.property` fuzz over corrupted save bytes (200 trials); and a `verify` model-conformance proof of the rewind ring against an abstract model, exhaustive (`Proved`) over the finite frame<12 space. Not adopted: cycle-level CPU/PPU model checking (conformance ROMs are stronger evidence there) and linearizability (single-threaded session/turn-pump; revisit if concurrency lands).
- **Blood 0.0.25 upgrade (2026-12-28):** Upgraded from 0.0.23 via the official path (`blood pkg update`, then `blood rewrite --to 0.0.24 --from 0.0.23 --apply`; the rewrite only bumped the workspace toolchain pin). 0.0.25 is a patch on 0.0.24 (loop-body `view_escapes` fix, cold-check speed, `test_caps` derive fix) with no new breaking changes beyond 0.0.24's migration rules, none of which our code used. Adopted `std.sys.Fs.write_atomic` behind the existing `write_file_atomic` helper (exclusive temp, symlink-safe, original preserved on failure) for battery/save writes; evaluated `std.text.into_bytes` (no meaningful win over current `of_str` uses) and the new float helpers (unused here). All pins bumped (`dev`, `workspace.blood`, `tools/install-blood.sh`, workflow step names, README); `verify` test dep locked at the 0.0.25 tag. Full gates pass: lint 0, check ok, 94 tests, ROM suite 57 PASS, deterministic bench CRCs unchanged.
