# Dragon Synth – project notes (handoff from the first build chat, 18 Dec 2026)

Upload this file together with `DragonSynth-Manjaro.tar.gz` (the full source) to the Dracosynth project,
so new chats there can continue the work.

## What it is
Dragon Synth (Dragon Synthesizer) is a music tracker for the TrimUI Brick (1024x768, d-pad + buttons, CrossMix / PortMaster).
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
| scr_pattern.lua | pattern editor, block select (hold B + d-pad), block menu (tap X) |
| scr_song.lua | order list + pattern matrix, song settings |
| scr_instr.lua | instrument editor, key map view |
| scr_mixer.lua | 8 track strips + master |
| scr_sampler.lua | Wi-Fi autosampler control, library download |
| netthread.lua | HTTP requests in a love.thread (LuaSocket) |
| json.lua, wav.lua | helpers |
| dragon.png, icon.png | logo (an original drawing) |

companion/dragon_sampler.py runs on the computer:
- HTTP API on port 8790: /api/info, /api/status, /api/library, /api/start, /api/stop, /api/test, /files/...
- UDP discovery beacon on port 47800.
- Records each note, trims, normalizes, finds a crossfaded loop, and writes SFZ + WAV + SF2.
- `--simulate` runs a fake synth for testing.

## Main decisions
- 8 tracks; each cell is note / instrument / volume (also velocity) / effect letter / hex parameter.
- Effects: A B C D E F G H J K Q R S T X Z (K cut, Q delay, R retrigger, S sample offset, Z track filter cutoff).
- The Brick can't do MIDI or audio input, so the computer does the sampling and the Brick controls it over Wi-Fi.
- Downloaded instruments go into the first "Empty" instrument slot.
- Samples are mixed to mono, and only the first 20 s are kept (memory limit on the Brick).

## User's setup
Manjaro XFCE computer, TrimUI Brick running CrossMix, Korg Wavestate over USB MIDI, and an audio interface (Behringer?).

## Status
- Tested only headlessly: engine, SFZ/SF2 loading, every screen and menu, export, and the full autosampler flow against the simulated synth.
- Not yet run on real LÖVE, a real Brick, or real Wavestate hardware.
- Ideas for next steps: typing names, sample loop editor, more Renoise features (phrases, automation lanes), MOD/S3M/XM import, Bluetooth/USB MIDI.

## Repo layout
- `gamedata/` – the LÖVE game (single source of truth for both builds).
- `run-dragonsynth.sh`, `install.sh` – Manjaro XFCE launcher/installer (fixed 1024x768 window).
- `companion/` – Python autosampler (MIDI out + audio record) controlled from the Brick over Wi-Fi.
- `portmaster/` – PortMaster launcher and metadata; copy `gamedata/` in when packaging.
- `docs/screenshots/` – reference renders of every screen.
