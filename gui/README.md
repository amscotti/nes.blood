# pkg/ui spike (branch: spike/pkg-ui)

Question: can `pkg/ui` host a real nes.blood frontend — live NES frame,
controls, settings — without giving up the proven SDL play loop?

## Run it

```sh
cd gui
blood build gui.main -o ../bin/nes.blood-gui
../bin/nes.blood-gui path/to/game.nes   # or leave empty and use the Load button
```

## What the spike proves

- A native `pkg/ui` window (via `ui.app.Runner`, mirroring `ui.app.run`'s
  turn pump) with Library / Settings / Controls / Help tabs.
- The live NES frame: the pure `nes_core` Machine runs in the GUI state,
  and each turn the frame is converted to RGBA and uploaded to an external
  texture slot (`WindowHost.upload_external`, slot 1) shown with
  `v.image`. Zelda's title screen renders correctly at 512x480.
- Library: ROM path field, Browse... (`ui.desktop` file dialog, path
  field fallback where unsupported), Load/Pause/Reset, a recents list
  persisted in `settings.json`, per-slot Save/Load for the 9 quick-save
  `.bnes` files with occupied/empty state, and Game Genie cheat
  add/list/clear against the preview machine.
- Settings: scale, 4:3 aspect, fullscreen-on-launch, volume, mute, and
  rewind length, persisted immediately to the same `settings.json` the
  SDL frontend uses (the parse/format logic now lives in `nes_core`).
- Controls: editable Player 1/2 key-name fields persisted to the same
  `controls.json` the SDL frontend reads.
- Input: keyboard shortcuts (arrows/X/Z/Enter/Space) become timed NES
  button holds (press message + `cmds.after` release). P/R/Esc work.
- Timing: a `Shell.every` 16ms tick steps the emulator in `on(.Tick)`.
- Headless logic tests (`spike_tests.blood`, FakeShell/direct `on` calls)
  run in the normal workspace test suite.

## Limitations found

- Audio/gamepads are not in `pkg/ui`; the GUI uses a small audio/pad-only
  SDL glue (`gui/native/audio_glue.c`) for APU playback at the settings
  volume/mute and two polling gamepads. The main screen is clean by
  design: no in-window title or tab bar, and the inspector sidebar
  (ROM/Recent/Slots/Cheats/Display/Audio/Rewind/Controls/Help) hides
  automatically once a ROM loads and toggles from the header.
- `poll_inputs_with` wants a `Copy` app state, which `Machine` is not;
  the Runner turn-pump pattern (state owned by the loop) is the way.
- Styling is raw: buttons/toggles/field render mostly as text in the
  default dark theme; a real UI needs `ui.kit` controls (switches,
  sliders, dialogs) and theme tokens.
- Load is deferred from `on` to the loop (file IO needs `std.sys.Fs`),
  and only `.nes` files load in the spike (no `.zip` yet). The Browse
  dialog uses `ui.desktop`, which is stubbed on Linux (the path field is
  the fallback there).
- Linux builds of a `ui` frontend need Clang 19+, a Vulkan driver, and
  wgpu-native v29 plus the Wayland/XCB/xkbcommon/FreeType/HarfBuzz/
  Fontconfig dev packages — a much heavier packaging story than SDL3.

## Verdict

Feasible. The frame path works today; the remaining work is styling,
audio/gamepad backends, pacing polish, and Linux packaging. Recommend
adopting only after deciding the Linux dependency story.
