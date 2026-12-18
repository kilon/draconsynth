# DraconSynth – project notes (handoff from the first build chat, 18 Dec 2026)

Upload this file together with the source (or point it at github.com/kilon/draconsynth) to the Dracosynth project,
so new chats there can continue the work.

## What it is
DraconSynth is a music tracker for the TrimUI Brick (1024x768, d-pad + buttons, CrossMix / PortMaster).
Look: Scream Tracker 3, orange-to-brown theme, dragon emblem top-left. Features borrowed from Renoise.
The same game files run on Manjaro XFCE in a fixed 1024x768 window, so the desktop matches the Brick exactly.
It started as "BrickTracker" and was renamed.

## Tech
- LÖVE 11.5, written in Lua (LuaJIT; uses FFI when it's available). PortMaster runs it with its built-in love_11.5 runtime.
- Audio: 22050 Hz stereo through a QueueableSource, 512-sample buffers, mixing done in Lua.
- The companion program for the computer is Python 3: numpy, mido, python-rtmidi, sounddevice.

## Files (gamedata/)
| File | Role |
|---|---|
| main.lua | LÖVE callbacks, input mapping, header/footer, audio output, WAV export |
| app.lua | shared state, brown theme colours, undo/redo (whole-song snapshot per button press), file IO, popup menu, sample/SF2 loading |
| engine.lua | voices (synth / sample / multi), ST3-style sequencer and effects, track mixer (biquad low-pass, pan, delay send), master ping-pong delay |
| song.lua | data model, demo song, save/load (.dsy = Lua table text; old .btk loads too) |
| multisample.lua | SFZ parser/loader, SoundFont 2 parser, preset to regions |
| scr_pattern.lua | pattern editor, block select (hold B + d-pad), block menu (tap X) with transport and track banks |
| modimport.lua | MOD / S3M / XM / IT / MPTM import |
| scr_song.lua | order list + pattern matrix, song settings |
| scr_instr.lua | instrument editor, key map view |
| scr_mixer.lua | 8 track strips + master |
| scr_sampler.lua | Wi-Fi autosampler control, library download |
| netthread.lua | HTTP requests in a love.thread (LuaSocket) |
| json.lua, wav.lua | helpers |
| title.png, icon.png | title logo in the header, window icon (dragon head); dragonsynth.png in the repo root is the desktop/menu icon |

companion/dragon_sampler.py runs on the computer:
- HTTP API on port 8790: /api/info, /api/status, /api/library, /api/start, /api/stop, /api/test, /files/...
- UDP discovery beacon on port 47800.
- Records each note, trims, normalizes, finds a crossfaded loop, and writes SFZ + WAV + SF2.
- `--simulate` runs a fake synth for testing.

## Main decisions
- **Brick first (hard rule).** Every feature must work on the TrimUI Brick out of the box with only the d-pad and its buttons
  (A B X Y, L1 R1 L2 R2, Start, Select, Menu). Mouse and keyboard are extras: each mouse/keyboard action needs a pad
  route (a button, a combo, or a menu entry), and the screen's `help` lines must say how. Desktop-only things are fine only
  when they make no sense on the Brick (e.g. the "1:1" window-size button). `tests/run.lua` checks new features through the
  pad buttons (`press`/`release`), not only through the mouse. Applies to old features too: fix any that break the rule.
- 16 tracks (Song.NUM_CH); the pattern editor shows 8 at a time (A.chOff follows the cursor; track strip under
  the grid), the mixer shows banks of 8 + master, the song matrix 16 narrow columns. Old 8-track songs load.
  Each cell is note / instrument / volume (also velocity) / effect letter / hex parameter.
- 64 instruments; each has up to 16 layers. Layer 1 is the instrument table itself, layers 2..16 are
  `ins.layers[k]` with the same sound fields plus zone fields (on, keyLo, keyHi, velLo, velHi, transpose).
  Song.getLayer(ins, k, create). Engine: a note plays every matching layer; the first is the channel voice, the
  rest are `v.sub[]` voices that follow its pitch/volume/pan effects (cap Engine.MAX_LAYER_VOICES = 24).
  scr_instr.lua: LAYERS panel; I.layer is the layer being edited; L2/R2 change layer on the Brick.
- modimport.lua: MOD/S3M/XM/IT/MPTM readers -> one neutral module form -> Import.convert -> song. Samples are
  written as WAVs to samples/<module>/. Add a format = add a reader to Import.FORMATS (+ Import.detect).
  tests/make_modules.py writes test modules (checked with libopenmpt's openmpt123 when installed).
- Effects: A B C D E F G H J K Q R S T X Z (K cut, Q delay, R retrigger, S sample offset, Z track filter cutoff).
- The Brick can't do MIDI or audio input, so the computer does the sampling and the Brick controls it over Wi-Fi.
- Downloaded instruments go into the first "Empty" instrument slot.
- Mouse (desktop): screens register click regions while drawing with `A.hit(x, y, w, h, {click, wheel, drag, up, hover})`; the last one drawn wins. `A.arrows` draws `<` `>` buttons only after the mouse has been used (`A.mouseUsed`), so the Brick's screen looks unchanged. Each screen has a `mouseHelp` footer line.
- transport.lua: transport bar (header, second line) and keyboard note entry while `A.record` is on (pattern screen only; keys matched by scancode so any layout works). main.lua sends every key to `Transport.keypressed` first.
- widgets.lua: 80s hardware widgets (knob, fader, LED button, character LCD, CRT monitor with a GLSL shader for curvature/scanlines/glow; falls back to plain drawing if the shader can't compile). Used by the instrument screen.
- Samples are mixed to mono, and only the first 20 s are kept (memory limit on the Brick).

## User's setup
Manjaro XFCE computer, TrimUI Brick running CrossMix, Korg Wavestate over USB MIDI, and an audio interface (Behringer?).

## Status
- Tested headlessly (`tools/test.sh`): engine, effects, SFZ/SF2 loading, every screen, undo, save/load, WAV export, companion HTTP API in --simulate mode.
- Not yet run on real LÖVE, a real Brick, or real Wavestate hardware.
- Ideas for next steps: typing names, sample loop editor, more Renoise features (phrases, automation lanes), MOD/XM export, Bluetooth/USB MIDI.

## Repo layout
- `gamedata/` – the LÖVE game (single source of truth for both builds).
- `run-dragonsynth.sh`, `install.sh` – Manjaro XFCE launcher/installer (fixed 1024x768 window).
- `companion/` – Python autosampler (MIDI out + audio record) controlled from the Brick over Wi-Fi.
- `portmaster/` – PortMaster launcher and metadata; copy `gamedata/` in when packaging.
- `docs/screenshots/` – reference renders of every screen.
- `tests/` – `run.lua` (Lua tests, runs the whole app headless through `love_stub.lua`), `test_companion.py`.
- `tools/` – `test.sh`, `optimize.sh`, `build.sh` (packages into `dist/`, not committed), `publish.sh`, `release.sh`.
  The Linux package carries the LÖVE 11.5 AppImage (lib/, checksum pinned in build.sh) so it runs on any distro.
- `VERSION` – current version; `tools/release.sh` bumps it.

## Publishing and releases
- `/publish` (skill in `.claude/skills/publish`): optimize + all tests + build, then commit and push. Runs `tools/publish.sh "msg"`.
- `/release [patch|minor|major|X.Y.Z]`: publish, then tag `vX.Y.Z` and create a GitHub release with
  Linux (Manjaro) tar.gz, Windows zip (DraconSynth.exe = LÖVE 11.5 fused with the game), PortMaster zip, .love and SHA256SUMS.
- Never commit if `tools/test.sh` fails. Add a test in `tests/run.lua` for each new feature or fixed bug.
- Windows build: the fused exe can't write next to itself, so songs/exports/samples go to `%APPDATA%\dragonsynth`.
