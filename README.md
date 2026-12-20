<p align="center"><img src="docs/logo.png" alt="DraconSynth" width="640"></p>

# DraconSynth

A 16-track music tracker with a modular synthesizer, made for the **TrimUI Brick** and also running on **Linux** and **Windows**.
It looks like Scream Tracker 3 in a dragon's lair, borrows from Renoise, and is played entirely with the Brick's d-pad and buttons
(mouse and keyboard are extras on a computer).

<p align="center"><img src="docs/screenshots/4 Instrument rack.png" alt="Instrument screen" width="640"></p>

## Features

* **Tracker:** 16 tracks, patterns up to 128 rows, order list and pattern matrix, Renoise-style block editing, undo/redo
* **Synth per instrument:** 64 instruments, each with up to 4 layers (key and velocity splits, stacks)
* **Modular rack per layer:** OSC > FILTER > 6 effects, plus 6 LFOs and a 16x16 modulation matrix (envelope stages are destinations too); green modulation rings on the knobs, right-click to modulate, drag the ring for the amount; load, unload and re-order modules
* **Oscillators:** virtual analog (6 oscillators), wavetable (256 tables, one shot / loop / ping-pong scan), additive (32 partials), FM (8 operators with an FM8-style operator matrix), sample / SFZ / SF2
* **Filters:** LP, HP, BP, notch; clean 12/24 dB, ladder and MS-20 style models, with drive and key tracking
* **Effects:** distortion, ring mod, bitcrusher, chorus, flanger, phaser, delay, reverb, compressor, EQ, tremolo/auto-pan
* **Envelopes:** amp, filter, pitch and mod, edited by dragging points on a green CRT screen
* **Piano** on the instrument screen to preview notes (mouse, or hold Y + d-pad on the Brick)
* **632 factory presets** in 38 categories (120 ambient, 120 synthwave, 16 MORPH, and 256 multi-layer presets with 2-4 layers: sections, splits, velocity layers, drum kits, orchestras), plus user presets saved in each song
* **36 demo songs** (12 ambient, 12 synthwave), each over 6 minutes; every song can carry a genre, shown in the FILE list
* **Mixer:** volume, pan, filter, delay send, mute and solo per track; master ping-pong delay
* **Imports** MOD, S3M, XM, IT and MPTM modules with their samples
* **Autosampler:** a companion app samples your hardware synth into multi-samples and sends them to the Brick over Wi-Fi
* **WAV export**, autosave, resizable window on desktop (wide screens show more tracks)

## Download

[Releases page](https://github.com/kilon/draconsynth/releases):

| File | For |
|---|---|
| `DraconSynth-X.Y.Z-Linux.tar.gz` | Any 64-bit Linux (LÖVE included): unpack, run `./install.sh` or `./run-dragonsynth.sh` |
| `DraconSynth-X.Y.Z-Windows.zip` | Windows 64-bit: unpack, run `DraconSynth.exe` |
| `DraconSynth-X.Y.Z-PortMaster.zip` | TrimUI Brick: copy into PortMaster's `autoinstall` folder |
| `DraconSynth-X.Y.Z.love` | Any system with LÖVE 11.5 |

## Controls (computer keyboard = Brick buttons)

| Arrows | X | Z | S | A | Q / W | 1 / 2 | Enter | Tab | Esc |
|---|---|---|---|---|---|---|---|---|---|
| D-pad | A | B | X | Y | L1 / R1 | L2 / R2 | START | SELECT | MENU |

SELECT switches screens, START plays, MENU opens each screen's menu. On the Brick everything is drawn twice as large, with pages: SELECT + UP/DOWN opens the screen/page lists, SELECT + LEFT/RIGHT turns pages. The full guide is in [docs/MANUAL.md](docs/MANUAL.md).

## Developers

LÖVE 11.5 / LuaJIT; the sound engine is C (`native/dscore.c`, loaded through LuaJIT's FFI, built for every platform with
`native/build.sh`) with the original Lua engine as a fallback. `tools/test.sh` runs the tests, `tools/build.sh` builds every package,
`tools/release.sh` publishes a GitHub release.
