# Dragon Synth

**Dragon Synth (Dragon Synthesizer)** is an 8-track music tracker for the TrimUI Brick.
It looks like Scream Tracker 3 and borrows features from Renoise.
It runs the same files on the Brick (through PortMaster) and on a Linux desktop such as Manjaro XFCE,
always in a 1024×768 window, which is exactly the Brick's screen.

* **Tracker:** 8 tracks, patterns up to 128 rows, 99 patterns, an order list with a pattern matrix, and undo/redo
* **Renoise-style editing:** block select, copy, cut, paste, mix-paste, transpose, interpolate, humanize, expand and shrink pattern
* **Mixer:** each track has volume, pan, a resonant low-pass filter, a delay send, mute and solo. The master has a ping-pong delay and volume
* **Instruments (16):** synth waves (square, pulses, saw, triangle, sine, noise), single samples, or **multi-samples (SFZ and SoundFont SF2)**
* **Autosampler:** records multi-samples from a hardware synth through your computer, then downloads them to the Brick over Wi-Fi
* **WAV export** of the whole song

## Screens

Press **SELECT** to go to the next screen. Hold **X** and press **SELECT** to go back.

| Screen | What it's for |
|---|---|
| PATTERN | Write notes |
| SONG | Order list, pattern matrix and song settings |
| INSTR | Instrument editor and key map |
| MIXER | Track and master controls |
| SAMPLER | Autosampler and the library on your computer |
| FILE | Save, load, new, export, quit |

## Pattern screen

| Buttons | Action |
|---|---|
| D-pad | Move. Left/right steps through note, instrument, volume, effect and parameter |
| A (tap) | Stamp the last note, instrument, volume or effect. After a note, the cursor moves down by the edit step |
| hold A + up/down | Change the value by 1 (a semitone for notes) |
| hold A + left/right | Change the value in big steps (an octave for notes) |
| A + B | Note off `===` |
| B (tap) | Clear the field under the cursor, or clear the selection if there is one |
| **hold B + D-pad** | Select a block (Renoise style, whole tracks) |
| **tap X** (or MENU) | Block menu: copy, cut, paste, mix-paste, transpose ±1/±12, interpolate, set instrument, humanize, clear, select track or pattern, expand/shrink, mute, solo, undo, redo |
| X + A / X + B | Quick copy / paste |
| X + L2 / X + R2 | Undo / redo |
| X + up/down | Jump 16 rows |
| X + left/right | Previous / next pattern |
| X + L1/R1 | Change the edit step |
| X + Y | Mute the track |
| X + START | Solo the track |
| L1 / R1 | Previous / next track |
| L2 / R2 | Previous / next instrument |
| Y | Play or stop the pattern |
| START | Play or stop the song |

## Effects

Effect parameters are hex. An effect only lasts for the row it's on.
A parameter of 00 repeats the last value for D, E, F, G, H, J and R.

| Fx | Meaning |
|---|---|
| `Axx` | Speed (ticks per row) |
| `Txx` | Tempo in BPM |
| `Bxx` | Jump to order position |
| `Cxx` | Pattern break to row xx |
| `Dxy` | Volume slide up x / down y |
| `Exx` / `Fxx` | Pitch slide down / up |
| `Gxx` | Glide to note |
| `Hxy` | Vibrato |
| `Jxy` | Arpeggio |
| `Kxx` | Cut the note after xx ticks |
| `Qxx` | Delay the note by xx ticks |
| `Rxy` | Retrigger every y ticks. x changes the volume: 1–5 down, 9–D up, 6/7/E/F scale it |
| `Sxx` | Start the sample at xx/256 of its length |
| `Xxx` | Pan |
| `Zxx` | Track filter cutoff (00 closed to FF open), for filter sweeps |

## Instruments and multi-samples

Put your files in `gamedata/samples/`:

* **Single sounds:** `.wav`, `.ogg`, `.flac` or `.mp3`. Set the instrument's *Type* to **SAMPLE**, pick the file, and set the *Root note* (the note that plays it at its original pitch).
* **Multi-samples:** an **SFZ** (a folder with the `.sfz` file and its WAVs) or a **SoundFont `.sf2`**. Set *Type* to **MULTI** and pick the file.
  For SF2 files, *SF2 preset* chooses the sound. SFZ key and velocity ranges, `pitch_keycenter`, `tune`, `volume`, `pan` and loops all work.
  The KEY MAP panel shows the zones.
* The pattern volume column also sets **velocity**, so velocity layers in your multi-samples work.
* Samples are mixed to mono and only the first 20 seconds of each are used. This keeps memory use safe on the Brick.

## Autosampler (hardware synth to multi-sample)

The Brick can't send MIDI or record audio itself, so your computer does both:

```
Brick (SAMPLER screen)  --Wi-Fi-->  computer running Dragon Sampler
                                        |-- USB MIDI --> synth (e.g. Korg wavestate)
                                        <-- audio ---- synth outputs -> audio interface inputs
```

1. On the computer, set it up once (Manjaro): `companion/setup-manjaro.sh`.
2. Connect the synth over USB, and its audio outputs to your audio interface inputs.
3. Run `companion/run-sampler.sh --list` to check the computer sees the MIDI port and audio input.
4. Start it with `companion/run-sampler.sh`. It shows the computer's address.
5. On the Brick, open **SAMPLER**. The computer is found automatically over Wi-Fi.
   If it isn't, enter the address under *Manual address* and press A.
6. Choose the MIDI output, MIDI channel, audio input, input channels (e.g. 1-2), note range, sample spacing, velocity layers,
   hold and release times, and an optional program change.
7. Press **TEST NOTE** to check the level. Aim for a peak between -12 and -3 dB.
8. Press **START SAMPLING**. Dragon Sampler plays each note, records it, trims the silence, normalizes,
   and can find sustain loops. It writes `NAME.sfz` with the WAVs, plus `NAME.sf2`.
9. When it's finished, the Brick downloads the instrument into `samples/` and puts it in the first empty instrument slot.

The **LIBRARY** list on the SAMPLER screen shows everything in `companion/DragonLibrary` on your computer.
Copy your own `.sf2` files or SFZ folders there to send them to the Brick over Wi-Fi.

You can also sample without the Brick:
`companion/run-sampler.sh sample --midi wavestate --audio Behringer --inputs 1-2 --from C2 --to C7 --step 3 --vel 64,127 --name MyPad`

If your firewall is on, allow TCP port **8790** (and UDP **47800** for automatic discovery).
With ufw: `sudo ufw allow 8790/tcp && sudo ufw allow 47800/udp`.

## Install on the Brick (PortMaster)

Copy `DragonSynth-PortMaster.zip` into PortMaster's `autoinstall` folder and open PortMaster.
On CrossMix this is usually `/mnt/SDCARD/Apps/PortMaster/PortMaster/autoinstall/`.

You can also install it by hand:

* CrossMix: usually `Dragon Synth.sh` goes in `Roms/PORTS/` and the `dragonsynth` folder goes in `Data/ports/`.
* Other firmware: put both in the `ports` folder.

## Install on Manjaro (XFCE)

```
tar xzf DragonSynth-Manjaro.tar.gz
cd DragonSynth
./install.sh            # installs LOVE if needed, adds Dragon Synth and Dragon Sampler to the menu
# or run in place without installing:
./run-dragonsynth.sh
```

The window is fixed at 1024×768, so it looks the same as on the Brick.

| PC key | Brick button |
|---|---|
| Arrows | D-pad |
| X | A |
| Z | B |
| S | X |
| A | Y |
| Q / W | L1 / R1 |
| 1 / 2 | L2 / R2 |
| Enter | START |
| Tab | SELECT |
| Esc | MENU |

A USB or Bluetooth gamepad also works.

## Files

| Folder | Contents |
|---|---|
| `gamedata/songs/` | Songs (`.dsy`, plain text). Old `.btk` songs load too |
| `gamedata/exports/` | WAV exports (22 kHz, 16-bit, stereo) |
| `gamedata/samples/` | Your samples, SFZ folders and SF2 files |

An unsaved song is autosaved to `songs/_autosave.dsy` every 90 seconds and when you quit.
