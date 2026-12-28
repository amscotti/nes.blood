# Verification results

Last verified locally on 2026-12-28 (macOS arm64, Blood 0.0.25) and in an
Ubuntu 24.04 (arm64) container for the Linux build/package flow.

| Check | Result |
|---|---|
| `blood lint` | 0 findings |
| `blood check` | ok |
| `./dev test` | 94 unit tests (incl. seeded property tests) + invalid-input and ship integration suites pass |
| Property tests (`pkg/verify` + seeded) | save-state round-trip/continuation, corrupted-state loader robustness (200 trials), input-parser totality + span round-trip, rewind invariants |
| Model conformance (`pkg/verify`) | rewind ring vs abstract model: exhaustive `Proved` verdict over the finite frame<12 state space (Note/StepBack/FramesBack/Sync) |
| `./dev test-roms` | nestest exact (8,991 lines); instr_test-v5 16/16; instr_timing 2/2; ppu_vbl_nmi 10/10; oam_read pass; sprite_hit 11/11; apu_test 8/8; mmc3_test_2 1–5 pass |
| `mmc3_test_2/6-MMC3_alt` | passes with its header patched to NES 2.0 submapper 4.1 (MMC3A Rev A) in the suite; fails #2 as expected under its default Rev B header |
| Bundled ROM-free games (2048, chase, nova, rainfall, thwaite) | boot and run headless; deterministic `cpu_cycles`/`frame_crc32` across reruns |
| `./dev bench 10000` | roughly 465–604 fps headless on Apple silicon (pure emulation, no rendering) |
| Release packaging (macOS) | bundled `libSDL3.0.dylib` loads via `@loader_path`; extracted archive runs a ROM |
| Release packaging (Linux, container) | bundled `libSDL3.so.0` via `$ORIGIN` rpath; extracted archive runs with the system SDL3 hidden |

GitHub Actions CI status is tracked on the repository's Actions tab; note CI
was once blocked by account billing (jobs never started), which is an
infrastructure state, not a code result.
