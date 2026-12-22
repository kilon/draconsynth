<p align="center"><img src="logo.png" alt="DraconSynth" width="640"></p>

# DraconSynth manual

**DraconSynth** is a 16-track music tracker for the TrimUI Brick.
It looks like Scream Tracker 3 in a dragon's lair (gold frames, black-purple panels, red cursor bars, green CRT screens) and borrows features from Renoise.
It runs the same files on the Brick (through PortMaster), on any Linux desktop and on Windows,
in a 1024×768 window (exactly the Brick's screen) that you can resize on a computer.

**Everything works with the Brick's own buttons.** The mouse and the computer keyboard are extras.
Every action has a d-pad/button route, a button combo, or a menu entry.

* **Fast native sound engine:** the synth runs as compiled code (built for the Brick, Linux and Windows), about 12 times faster than before; a typical demo song uses roughly 40% of the Brick's CPU. If the compiled engine is missing, the same sound comes from the slower built-in Lua engine. The MONITOR screen shows which one is running.
* **CPU guard:** if the sound ever needs more than 85% of the CPU, new notes play fewer extra layers and effect tails (reverb, delay) stop sooner, so the Brick keeps responding instead of freezing. A footer message says so, and the normal sound returns after 4 calm seconds. The MONITOR screen shows the CPU use, its last 30 seconds and the guard's state.
* **Tracker:** 16 tracks (8 on screen at a time, the view follows the cursor), patterns up to 128 rows, 99 patterns, an order list with a pattern matrix, and undo/redo
* **Opens other trackers' modules:** ProTracker/NoiseTracker **MOD**, Scream Tracker 3 **S3M**, FastTracker 2 / MilkyTracker **XM**, Impulse Tracker / Schism / OpenMPT **IT** and **MPTM**, with their samples
* **Renoise-style editing:** block select, copy, cut, paste, mix-paste, transpose, interpolate, humanize, expand and shrink pattern
* **Instrument:** this screen is laid out like an 80s synth: a green-screen display, knobs, a modular **RACK**, two green CRT monitors and a **piano**. Drag knobs up or down (hold Shift for fine control), and right-click or double-click a knob to reset it. Hold the mouse on the waveform CRT, or click and drag across the piano keys, to hear the instrument; the mouse wheel on the piano changes its octave. On the Brick, hold **X** to hear the instrument on C-3, hold **Y** and press **left/right** (semitone) or **up/down** (octave) to play the notes of the piano (Y alone opens the menu). The keys light up while the instrument plays, in the preview or in the song. While it plays, both CRTs keep their view (the oscilloscope in the header shows the sound), a dot follows the note on the AMP envelope, and **modulation animates**: every knob a mod-matrix route or the MOD envelope moves (cutoff, resonance, drive, volume, pan, detune, table position, LFO rates, FX mixes) lights its tick ring to the live value and shows it as its number, while the pointer stays on the value you set and you can still turn it. The wavetable CRT and its frame thumbnails follow the live table position, the filter response draws a second, bright curve for the live cutoff, the FM matrix shows live feedback, and the envelope CRT draws a bright **ghost envelope** for modulation of its target (level on AMP, cutoff on FILTER, pitch on PITCH).
* **Draw your own wave (VA):** the **DRAW** control (or the **EDIT** button on the waveform CRT) puts a pen on the CRT. The oscillator's wave is copied in first, so you can change a saw or a square, or start fresh. The wave has 64 points.
  D-pad moves the pen (left/right: the point, up/down: the level), **A** draws the point, and **holding A while moving** draws a line.
  **Y** (or MENU) opens the **wave tools**: normalize, remove DC, smooth, fade in, fade out, reverse, invert, mirror, double (two cycles), shift the phase, quantize (8 steps), randomize, add noise, the basic shapes and clear.
  **X** plays the sound on C-3 (on the whole instrument screen, also outside the pen), and **B** is done.
  With the mouse, click and drag on the CRT to draw, right-click for the tools. The drawn wave is saved with the song and the instrument.
* **Modular rack (per layer):** the RACK panel holds the layer's modules in slots. AUDIO row, in signal order: **OSC > FILTER > FX1 … FX6**. MOD row: **LFO1 … LFO6** and the **MATRIX**. Click a slot (or on the Brick: A on the RACK control, then up/down) to open its editor below; an empty slot (`+`) asks what to load. A again (or right-click) on a slot loads, changes or unloads its module, MENU unloads it, and FX slots can be moved left/right (or dragged onto each other) to re-order the chain.
* **Filter module:** LP, HP, BP and NOTCH, with four models: CLEAN 12 dB, CLEAN 24 dB, LADDER 24 dB and MS-20 style 12 dB. Cutoff, resonance, drive, envelope amount and key tracking, with a frequency response display. An unloaded filter is bypassed.
* **Effects (6 per layer, in series):** distortion (soft / hard / fold), ring modulator (fixed Hz or following the key), bitcrusher, chorus, flanger, phaser, ping-pong delay (free or tempo-synced), reverb, **hall reverb** (a lush plate / hall: the Griesinger-Dattorro design from Mutable Instruments Rings, with slowly moving delays; TIME, DAMP, DIFFUSE, MOD), compressor, 3-band EQ and tremolo / auto-pan. Every effect has a MIX and up to 4 parameters. Reverb and delay tails keep ringing after the note.
* **LFOs (6 per layer):** sine, triangle, saw, ramp, square, sample & hold and smooth random; rate in Hz or synced to the tempo (4/1 … 1/32, triplets, dotted), delay, fade in, start phase, and RETRIG / FREE / ONE SHOT modes. The editor draws the shape.
* **FM module (like FM8):** 8 operators, each with a wave (sine, triangle, saw, square), a frequency ratio (x0.5 … x16), fine tune and its own envelope (attack, decay, sustain, release). The **operator matrix** wires them: a cell at row *A*, column *B* is how strongly operator A phase-modulates operator B (0-100); a cell on the diagonal (A, A) is A's feedback, and the **OUT** column is how loud each operator is heard. Any routing works, loops included. **ALGORITHM** fills the matrix with one of 17 classic routings (2>1 up to 8-operator stacks, pairs and an 8-carrier organ) and keeps the amounts you already set. The module CRT draws the routing (click an operator box to edit it). Mouse: drag a cell up/down, wheel, double-click toggles 0 / 50. Brick: OPERATOR picks the row, TARGET the column, AMOUNT sets the cell. Songs from older versions, where FM layers modulated other layers, are converted: those layers become operators and are switched off.
* **Modulation matrix (16 x 16 per layer):** 16 sources (LFO 1-6, AMP / FILTER / PITCH / MOD envelopes, velocity, key, random) as rows, 16 destinations as columns, and an amount from -100 to +100 in every cell. Destinations: pitch, fine tune, cutoff, resonance, drive, level, pan, wavetable position, FM feedback, LFO rates, FX mixes and every **envelope stage** (attack, decay, sustain and release of the AMP, FILTER, PITCH and MOD envelopes, so velocity can shorten an attack or a LFO can move a release). On the Brick: ROW and COLUMN pick the cell, SOURCE / DEST change the row / column, AMOUNT sets it.
* **Modulation rings:** a knob that is modulated gets a second, **green ring** outside it: the dim part is the range the modulation can reach, the bright part runs from your setting to where the modulation is now, and a dot marks the current value. It moves even when no note plays (a preview: the LFOs run, and the envelopes play a virtual note); when you play a note, the ring follows that note instead. Displays without knobs (wavetable thumbnails, envelope CRT, filter curve, FM feedback cells) preview the same way.
  * **Right-click a knob** (or a wavetable thumbnail, an envelope point, an FM feedback cell) for its modulation menu: pick a source (LFO 1-6, the envelopes, velocity, key, random) to route it in the matrix, remove a route, open the matrix, or reset. On the Brick: **MENU > Modulate X (pick sources)...** on the selected control.
  * **Drag the green ring** up or down to set how much the source moves the knob (the matrix amount). On the Brick: **hold B + up/down** changes the amount by 5, **hold B + left/right** chooses which source's amount (when several modulate the knob).
* **Mixer:** each track has volume, pan, a resonant low-pass filter, a delay send, mute and solo. The master has a ping-pong delay and volume. The master's **STEREO / MONO** switch (its last control: D-pad right to it, then A; also in the mixer menu) plays the whole mix in both channels, for headphones or a speaker with one dead side. It is saved in the settings (not the song), and WAV exports stay stereo.
* **Oscillator modules:** each layer picks its oscillator from the MODULE drop-down: **VA** (6 oscillators, each with wave, level, coarse and fine tune, switched with tabs 1-6; the **DRW** wave is one you draw yourself, see below), **WAVETABLE** (256 built-in tables in families such as analog, PWM, sync, fold, FM, formant, vocal, harmonic, spectral, organ, bell, metal, instruments, digital, morph and texture, or your own WAVs in `samples/wavetables/`; tap A on TABLE, or click it, for the family menu; click or drag across the frame thumbnails to set the position smoothly). **SCAN MODE** picks how the scan moves through the table: **one shot** (once, then it stays at the end), **loop** (starts again) or **ping-pong** (back and forth); Brick: D-pad to SCAN MODE, A, then up/down, **ADDITIVE** (32 partials you draw on the CRT), **FM** (8 operators and an operator matrix, see below) and **SAMPLE** (single sample or SFZ/SF2 multi-sample).
* **Envelopes on the CRT:** the envelope CRT has its own AMP / FILTER / PITCH / MOD tabs; drag the points (attack, decay + sustain level, release) with the mouse, or use ATTACK DECAY SUSTAIN RELEASE and AMOUNT on the D-pad. PITCH has an amount in semitones, MOD a destination (table position, level, pan, fine tune, cutoff or FM feedback).
* **632 factory presets** (using the filters, LFOs, matrix and effects) in 38 categories (bass, lead, pad, keys, bell, brass, strings, pluck, organ, chip, FX, drums; for ambient music: AMBIENT pads, TEXTURE beds and SOUNDSCAPE drones, 40 each; for synthwave: SW BASS, SW LEAD, SW PAD, SW ARP, SW KEYS and SW DRUMS, 20 each; all built with the FM operator matrix, wavetables, additive and VA; and **256 multi-layer presets** with 2 to 4 layers each, 16 in each of LAYERED PADS, STRINGS, BRASS, KEYS, ORGANS, BELLS, LEADS, BASS, SPLITS, VELOCITY, DRUM KITS, PERC KITS, CHOIRS, CINEMATIC, MOTION and ORCHESTRA, and 16 MORPH sounds: string and choir sections spread over the keyboard, velocity layers, keyboard splits, attack and breath layers, and drum kits whose 4 layers each cover a range of keys and play at the key's pitch (C-3 kick, lower keys deeper; D-3 snare or clap; F#3 closed hat; A#3 open hat, higher keys brighter); each layer has its own effects), always there and read-only, plus **user presets** that are saved inside each song (and can be imported from another song). MENU on the Instrument screen (or the PRESETS / USER buttons) opens them.
* **36 demo songs**, each over 6 minutes: 12 in different styles (synthwave, orchestral march, chiptune, ambient, 80s FM pop, acid, funk, pentatonic, rock, swing organ jazz, trance, ballad), 12 ambient pieces (13 to 24: slow drones, chords, textures, bells and soundscapes made with the ambient presets) and 12 synthwave tracks (25 to 36: gated drums, rolling basses, arpeggios and supersaw leads made with the synthwave presets). Each uses factory presets and its own user presets. They are on the FILE screen (DEMO SONGS, or in the directory list); DraconSynth starts with the first one.
* **Factory sounds react to how hard you play:** in most melodic presets a higher volume (velocity) is also brighter. Drum presets sound as designed at **C-3**; other keys tune them. Presets are set to a similar loudness, so switching sounds does not jump in volume.
* **New songs** start with a kit of 12 factory presets (drums, basses, pad, keys, lead, pluck, strings).
* **Floppy drive sound** when a song or module loads.
* **Instruments (64), each with up to 4 layers:** every layer is a full sound (any oscillator module) with its own key range, velocity range and transpose, so one instrument can be a keyboard split, a velocity switch, or a stack of sounds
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
| AUTO SAMPLER | Autosampler (a hardware synth to a multi-sample, over Wi-Fi) and the library on your computer |
| FILE | Save, load, new, export, quit |
| MONITOR | Three CRT monitors: a green one with the audio CPU (with a 30 second history), system CPU and memory, a green one with storage space and DraconSynth's folders, and a colour one with an oscilloscope and a spectrum analyser. Like an old TV, every 30 to 60 seconds the CRTs (on every screen) flicker for a few seconds, with a rolling band and stronger scan lines |

### Brick layout (everything twice as large)

The Brick's screen is small, so on the Brick DraconSynth starts in the **Brick layout**: text, knobs and
panels are drawn twice as large. Less fits on the screen at once, so each screen is split into **pages**:

| Screen | Pages |
|---|---|
| PATTERN | 4 tracks a page: TRACKS 1-4, 5-8, 9-12, 13-16 |
| SONG | SEQUENCER, SETTINGS, SONG INFO |
| INSTR | BROWSER (the preset / instrument list with the PRESET and LAYER controls: on PRESET up/down = previous / next preset, hold A + up/down = category, A = category list), ZONE (layer key zone + layer map), the open rack slot (OSC, FILTER, FX1, LFO1, MATRIX ...), ENV (envelope). The first page of each shows its CRT screen (waveform / layer map, envelope) |
| MIXER | 4 track strips a page (MASTER is always shown) |
| AUTO SAMPLER | SETTINGS, STATUS, LIBRARY |
| FILE | DISK (buttons), SONGS (the directory) |
| MONITOR | SCOPE + SPECTRUM (colour CRT), CPU + MEMORY (green CRT), STORAGE (green CRT); left/right and L1/R1 also turn them |

The header shows the DraconSynth title between the dragons, and below it the **SCREEN** drop-down, the
**PAGE** drop-down with **<** **>** buttons on both sides (previous / next page) and the transport:

* **SELECT + UP** opens the screen list. On a computer its last entry switches between the Brick and the desktop layout.
* **SELECT + DOWN** opens the page list.
* **SELECT + LEFT / RIGHT** turns to the previous / next page.
* **SELECT** alone still goes to the next screen (when you let go of it).
* **VOLUME + / -** change the Brick's own (device) volume in steps of 5, as in every other game; hold to keep
  going. A VOLUME slider shows the device volume at the top while you press them and slides away a few seconds
  later. DraconSynth's master track (the MASTER fader on the mixer) is not changed by them. DraconSynth writes the joystick buttons it sees to `log.txt` (the first
  press of each), so the two LED buttons can be mapped once their numbers are known.

Pages also turn by themselves: moving the pattern cursor to track 5 (R1) shows tracks 5-8, and walking through
the instrument controls with the D-pad turns the instrument pages.

## The buttons everywhere

DraconSynth uses the buttons the same way on every screen:

* **Knobs, lists and settings** (INSTR, MIXER, SONG settings, AUTO SAMPLER): **left/right** go to the previous / next
  control, **up/down** change it at once (hold **A** for bigger steps). Drop-down lists step through their choices
  with up/down too; the preset browser goes up = previous preset, down = next.
* **A** acts: it opens a list (drop-downs, sample files), switches a switch, or opens a tool (DRAW, RECORD, EDIT).
* **B** goes back: out of a selection, the piano roll, the wave pen or the sample editor first, else back to the PATTERN screen.
* **X** (hold) hears the sound: the row on the PATTERN screen, C-3 on the instrument screen.
* **Y** (tap) opens the screen's **pop-up menu**, the same as **MENU**. Held with the D-pad it is a modifier
  (instrument: Y + D-pad plays the piano), and then no menu opens.
* **X twice quickly** (double tap the preview button) opens the **note keyboard** on any screen or page: play
  the current instrument with the buttons; START or MENU closes it. A single X tap still previews; the second
  tap stops that preview and opens the keyboard. Only two X taps in a row count.
* **A + B** clears or resets: the selected knob to its default, a pattern field (note off on the note column),
  an order entry on the SONG screen.
* Holding **B** with the D-pad is a modifier (pattern: select a block; instrument: the modulation ring), not "back".
* The PATTERN screen keeps its **edit mode** (below): A starts it, the cursor blinks, B leaves it.
* The status bar at the bottom lists the buttons of the screen you are on.
* The Brick's buttons go by the letters printed on them (A on the right, B at the bottom, X on top, Y on the left).
  If a different pad has A and B the other way round, switch **SWAP A/B + X/Y** on the SONG screen's settings.

With a mouse, click the drop-downs, or **BRICK** / **DESK** in the header to switch the layout. The
desktop starts in the normal layout; the choice is remembered. On the Brick itself only the Brick layout exists.

## Pattern screen

| Buttons | Action |
|---|---|
| up/down | Previous / next row |
| left/right | Step through note, instrument, volume, effect and parameter; past the last field the cursor goes to the next row (left: the previous row) |
| **A (tap)** | **Edit mode**: the cursor blinks. On the effect letter A opens the **effect list** with every effect's name |
| edit mode: up/down | Change the field by 1 (a semitone for notes); the note sounds |
| edit mode: left/right | Next / previous field, then on to the next row |
| edit mode: A | Enter the last note, instrument, volume or effect. After a note, the cursor moves down by the edit step |
| edit mode: hold A + up/down | Big steps (an octave for notes) |
| **B** | Leave edit mode (or clear the selection) |
| hold A + D-pad | Quick edit without edit mode (up/down by 1, left/right big steps) |
| A + B | Clear the field; on the note column: note off `===` |
| **hold X** | Hear the row of this track (its note, or the note above it) as long as X is held |
| **hold B + D-pad** | Select a block (Renoise style, whole tracks) |
| **MENU** | **Piano roll** of the track, block menu: copy, cut, paste, mix-paste, transpose ±1/±12, interpolate, set instrument, humanize, clear, select track or pattern, expand/shrink, mute, solo, undo, redo, effect list, **Exit** |
| X + A / X + B | Quick copy / paste |
| X + L2 / X + R2 | Undo / redo |
| X + up/down | Jump 16 rows |
| X + left/right | Previous / next pattern |
| X + L1/R1 | Change the edit step |
| X + Y | Mute the track |
| X + START | Solo the track |
| L1 / R1 | Previous / next track (1–16). The view shows 8 tracks and scrolls to follow the cursor |
| Y or MENU | Also: play/pause, play the pattern, stop, rewind, forward, record on/off, show tracks 1–8 / 9–16 |
| L2 / R2 | Previous / next instrument |
| START | Play or stop the song |

### Note keyboard

**Double-tap X** (the preview button) anywhere in DraconSynth (or the first entry of the pattern menu, also in the piano roll) opens
the **note keyboard**: a piano
over the bottom of the screen that plays the current instrument with the buttons, as long as you hold them.
The key you play lights up.

| Button | Note |
|---|---|
| LEFT, DOWN, RIGHT, UP | C, D, E, F |
| Y, B, A, X | G, A, B, and the next C |
| hold A + LEFT, DOWN, RIGHT, UP, Y | C#, D#, F#, G#, A# |
| L1 / R1 (or the page buttons) | Octave down / up |
| START or MENU | Close the keyboard |

### Piano roll

MENU > **Piano roll** shows the cursor's track of the current pattern as a piano roll: time (rows) from left
to right, pitch from bottom to top. A note lasts until the next note, a note off or the end of the pattern.

| Buttons | Action |
|---|---|
| left/right, up/down | Move the cursor: row, note |
| A | Put a note at the cursor (another pitch on that row is changed), or remove the note that is there |
| hold A + up/down | Move the note up / down a semitone |
| hold A + left/right | Move the note one row earlier / later |
| hold B + up/down | Jump an octave |
| hold X | Hear the note at the cursor |
| L1/R1, L2/R2 | Track, instrument |
| Y or MENU / START | The pattern menu / play the song |
| B | Back to the pattern |

Mouse: click to put or remove a note, wheel scrolls the notes (Shift: the rows), right-click goes back.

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

The instrument screen looks like a hardware rack: every part is its own rack unit with its own colour.
The oscillator module (VA red, WT teal, ADD amber, FM purple, SAMPLE green, GRANULAR magenta, MORPH blue), the filter,
each LFO and each effect have their own name plate and faceplate colour.

**The song's instruments.** A song has room for 64 instruments, but the buttons only go through the ones it
uses. On the instrument screen **L1 / R1** (and the SONG list of PATCH MEMORY) step through them and then one
**empty slot** after the last one, marked **+ NEW**. On that slot the screen shows two buttons:
**+ NEW INSTRUMENT** (a plain saw sound to start from) and **+ NEW FROM A PRESET** (opens the preset browser for
it): left/right to choose, **A** to make it (also in the Y menu). The new instrument joins the end of the list and
a new empty slot appears after it. On the pattern screen the instrument number (hold A + up/down, or edit mode)
and **L2 / R2** only pick the song's instruments.

**Where the effects are.** Each layer has up to 6 effects (FX 1-6) and 6 LFOs in its RACK. Only loaded ones are
shown; after the last one there is an **+ ADD** place. On the desktop: the tiles of the AUDIO row (OSC, FILTER, the
effects, `+ADD`) and the MOD row (the LFOs, `+ADD`, MATRIX); click `+ADD` to load a new one. On the Brick,
**SELECT + down** opens the instrument's PAGE list, in this order: BROWSER, ZONE, OSC, FILTER, ENV (envelopes),
LFOs, MATRIX, then the **effects** (each with its name, e.g. "FX 1 HALL REVERB"). With no effect yet the list
has **EFFECTS: + ADD**. The last effect page (and the last LFO page) has a **+ ADD EFFECT** (**+ ADD LFO**) button:
select it with left/right, tap **A**, pick what to load. SELECT + left / right turns through the pages. An
effect page shows the whole effect chain on its CRT.

**Device presets.** Every rack device has its own presets, shown on the green display in its header:
effects (e.g. *Cathedral* reverb: Small Room, Plate, Concert Hall...), the filter, the LFOs, and the oscillator
module (its presets are the module part of the factory sounds that use it). On the pad, the control right after
RACK is **DEVICE PRESET**: up/down = previous / next, A = the list. MENU: *Save device preset* stores the device's
settings as a user preset (in `device_presets.txt`, so every song sees them), *Delete this user device preset*.
With the mouse: click the display for the list, `<` `>` beside it step, the wheel too. A `*` after the name means
you changed something since loading it.

Put your files in `gamedata/samples/`:

* **Single sounds:** `.wav`, `.ogg`, `.flac` or `.mp3`. Set the layer's *MODULE* to **SAMPLE**, pick the file, and set the *Root note* (the note that plays it at its original pitch).
* **Multi-samples:** an **SFZ** (a folder with the `.sfz` file and its WAVs) or a **SoundFont `.sf2`**. Set *Type* to **MULTI** and pick the file.
  For SF2 files, *SF2 preset* chooses the sound. SFZ key and velocity ranges, `pitch_keycenter`, `tune`, `volume`, `pan` and loops all work.
  The KEY MAP panel shows the zones.
* The pattern volume column also sets **velocity** (volume 64 = velocity 127), so velocity layers work, both in your multi-samples and in the instrument's own layers.

### Recording (microphone or RESAMPLE)

A SAMPLE or GRANULAR layer can record its own sound. Go to **RECORD** and press **A** (or MENU > Record a sample):

| Recorder | Action |
|---|---|
| left/right | Source: **MICROPHONE** (the Brick's built-in microphone, or your computer's) or **RESAMPLE** (records what DraconSynth plays) |
| up/down | The note of the take (its root note) |
| A | Start / stop recording (at most 20 seconds) |
| X | Play the instrument (with RESAMPLE it is recorded) |
| START | Play the song (with RESAMPLE: record the song) |
| B | Cancel |

The take is trimmed (silence before and after), saved as `samples/recorded/rec_<date>.wav`, given to the layer,
and the sample editor opens on it. With the layer in **MULTI** mode, **Record a take into a multi-sample** (MENU)
adds each take to `samples/recorded/multi_<date>.sfz`: record one take per note (C-2, C-3, C-4 ...) and every take
plays the keys up to half way to its neighbours. A take on a note that is already there replaces it.

On the Brick the microphone is read with `arecord` from the built-in codec (DraconSynth switches the codec's
MIC1 boost on first; without it the codec gives no sound).

### Online sample library (free samples from the internet)

A green CRT browser for free sample libraries on the internet. Look around, **hear a sample before you download
it**, then download it or put it straight on the layer you are editing. It needs Wi-Fi (on the Brick) or an
internet connection, and uses `curl` (built into the Brick, Linux and Windows 10/11).

Open it from:
- the instrument screen: the **SAMPLE** list (tap A on SAMPLE, first entry **ONLINE LIBRARY...**) or MENU >
  **Online sample library**;
- the FILE screen: **ONLINE SAMPLES** button;
- the AUTO SAMPLER menu.

| Button | Action |
|---|---|
| up / down | choose a folder or a sample |
| left / right, L1 / R1 | a page up / down |
| A | open the folder / download the sample |
| X | preview: the sample plays and its waveform shows on the CRT (X again stops) |
| B | up one folder; at the top it closes the browser |
| Y (MENU) | **Download and use on instrument N layer L** (the root note comes from the file name, e.g. `Piano_C4.wav`), other libraries, refresh the catalog, close |

Mouse: click to choose, double-click to open or download, right-click to preview, and the buttons under the CRT.

Downloads go to `samples/online/`; they appear in the SAMPLE list (SAMPLE and GRANULAR layers). A preview is
downloaded once and kept for a while, so downloading it afterwards is instant.

The default library is the **Versilian Community Sample Library** (VCSL, CC0 public domain: free for any use):
pianos, organs, harpsichords, strings, winds, mallets, drums and percussion, about 4,500 samples. The list of samples
(the catalog) is fetched once and kept; MENU > **Refresh the catalog** gets it again.

**More libraries:** any sample collection on GitHub. Add a line to `library_sources.txt` in your user folder
(next to `settings.txt`): `Name  owner/repository  branch  licence`, for example
`MyDrums  someone/free-drums  main  CC0`. It then shows up in the browser's MENU.

### The sample editor (a CRT)

**EDIT** (A) opens the layer's sample on a full-size CRT: the waveform, an overview with the visible part,
four markers (SEL START, SEL END, LOOP START, LOOP END) and the loop.

| Sample editor | Action |
|---|---|
| left/right | Move the marker (hold A: one sample at a time) |
| up/down | Zoom in / out around the marker |
| A | Next marker |
| L2 / R2 | Marker to the previous / next zero crossing |
| L1 / R1 | Previous / next take of a multi-sample (single samples: scroll) |
| Y or MENU | **Process menu** |
| X | Hear the instrument (a multi-sample: the take's note) |
| A + B | Reset the marker |
| B | Done |

The process menu works on the selection (or the whole sample): play the selection, loop on/off, loop = selection,
**find a loop automatically**, **crossfade the loop**, snap the markers to zero crossings, select all, zoom to the
selection, normalize, gain ±3 dB, fade in, fade out, reverse, invert, silence, remove DC, smooth, bit-crush,
crop, delete, trim silence, copy, paste, speed x2 / x0.5, **detect the root note** (pitch), undo (the last 6
steps), record a new take. Each change is saved at once. The original file is never changed: the first edit of a
sample that is not your own recording writes a copy to `samples/edited/`, and a multi-sample (SFZ or SF2) is
copied to `samples/edited/<name>.sfz` with one WAV per take when the editor opens it.

### MORPH

The **MORPH** module (*Shapeshifter*) has the same six oscillators as VA (wave, level, coarse, fine, and DRAW
for a wave of your own), but instead of playing them all at once it **morphs from one into the next**, in order:
oscillator 1 fades into 2, 2 into 3, and so on. Oscillators that are off are skipped.

| Control | What it does |
|---|---|
| MORPH (mode) | **FORWARD 1>6** once, **BACKWARD 6>1** once, **LOOP 1>6** again and again (6 fades back into 1), **LOOP 6>1**, **PING-PONG** 1>6>1..., **HOLD** (stays at POSITION) |
| MORPH TIME | how long one pass through the oscillators takes (10 ms to 20 s); every note starts its own morph |
| POSITION | where the morph starts (0 = oscillator 1, 100 = the last one); in HOLD it is the sound |

The mod matrix destination **WT/MORPH** (and the MOD envelope's WT / MORPH POSITION) moves the position too, so
an LFO, the velocity or an envelope can morph the sound (try *LFO Morph Pad*, *Velo Morph Keys*, *Env Morph Pluck*).
Different coarse values make the morph play notes: *Morph Arp* is an arpeggio. The desktop editor shows the
sequence of oscillators, lit by how much each one sounds now, and the CRT draws the morphed wave. The **MORPH**
preset category has 16 sounds to start from. On the pad: MODULE > MORPH, then left/right walk MORPH, MORPH TIME,
POSITION and the oscillator controls; up/down change them.

### GRANULAR

The **GRANULAR** module plays many short grains of a sample (record one, or pick any file) at the note's pitch:

| Control | Action |
|---|---|
| POSITION | Where in the sample the grains start (0..100%); the WT-position modulation (LFO, matrix, MOD envelope) moves it |
| SPRAY | Random spread around the position |
| SIZE | Grain length, 5 ms .. 1 s |
| DENSITY | Grains per second (up to 16 sound at once) |
| JITTER | Random pitch per grain, in cents |
| SCAN | Moves the position while the note plays (100% = the sample's own speed, negative = backwards) |
| REVERSE | The chance that a grain plays backwards |
| WINDOW | The grain's shape: SMOOTH, TRI, SQUARE |

The CRT shows the sample, the position and spray zone, and the grains as they play. RECORD and EDIT work as in SAMPLE.

### Layers (up to 4 per instrument)

The **LAYERS** panel (top right of INSTR) has 4 layer buttons. The whole panel (type, knobs, envelope, sample,
both CRTs) edits the selected layer. Layer 1 is the instrument's own sound, so existing songs sound the same.
A note plays every layer that is **on** and whose **key range** (KEY LO–KEY HI) and **velocity range**
(VEL LO–VEL HI) contain it. **TRANSP** shifts a layer by semitones (for example +12 for an octave doubling).
While one of the layer controls is selected, the bottom CRT shows the **LAYER MAP**: one box per layer, keys
left to right and velocity bottom to top. The patch list shows `x3` beside an instrument with 3 layers.

| Brick | Action |
|---|---|
| L2 / R2 | Previous / next layer |
| left/right to LAYER, then up/down | Choose a layer |
| LAYER ON, KEY LO, KEY HI, VEL LO, VEL HI, TRANSP | The first controls; A on LAYER ON switches it, up/down change the others (hold A for octaves / big steps) |
| MENU | Layer on/off, copy layer, paste layer, clear layer, split the keyboard at the last note |

With the mouse: click a layer button (double-click turns it on or off) and drag the zone knobs.
Layer playback is capped at 24 extra voices across all tracks (fewer while the CPU guard is active), which keeps the Brick's CPU safe.
An instrument has at most 4 layers, so it stays light enough for the Brick. Songs from older versions with more
layers load with their first 4 (imported modules keep the first 4 key zones of an instrument). Effects cost more
than layers: every layer with effects runs its own effect unit for each track that holds a note, and a reverb costs
more than a whole extra oscillator layer. The layered factory presets keep reverb, delay and chorus on layer 1 when
the other layers sound together with it.

## Opening modules from other trackers

Copy `.mod`, `.s3m`, `.xm`, `.it` or `.mptm` files into `gamedata/songs/` (on Windows `%APPDATA%\dragonsynth\songs`).
On the FILE screen they are listed as **Import**. Choose one and press A. The module becomes a DraconSynth song.
Its samples are saved as WAVs in `samples/<module name>/`, and **Save** keeps it as a `.dsy` song.

What carries over:

* notes, instruments, volumes, speed and tempo, the order list and per-channel panning;
* sample loop points (ping-pong loops are unrolled into forward loops);
* XM/IT instruments with several samples: they become **layers** with key ranges (IT keyboard transposes too);
* volume envelopes and fadeout: turned into attack/decay/sustain/release;
* effects: arpeggio, pitch slides, glide, vibrato, volume slides, pan, sample offset, retrigger, note cut, note delay, pattern jump/break, speed and tempo.

What changes:

* More than 16 channels: the 16 busiest are kept.
* Patterns longer than 128 rows are split in two.
* Effects DraconSynth doesn't have (tremolo, fine pitch slides, global volume, panning envelopes...) are left out.

The footer lists what was left out. The file's contents decide the format, so a renamed file still loads.
* Samples are mixed to mono and only the first 20 seconds of each are used. This keeps memory use safe on the Brick.

## Auto sampler (hardware synth to multi-sample)

The Brick can't send MIDI or record a synth's line output, so your computer does both (to record a sound
through the microphone, use RECORD on the instrument screen instead):

```
Brick (AUTO SAMPLER)  --Wi-Fi-->  computer running Dragon Sampler
                                        |-- USB MIDI --> synth (e.g. Korg wavestate)
                                        <-- audio ---- synth outputs -> audio interface inputs
```

1. On the computer, set it up once (Manjaro): `companion/setup-manjaro.sh`.
2. Connect the synth over USB, and its audio outputs to your audio interface inputs.
3. Run `companion/run-sampler.sh --list` to check the computer sees the MIDI port and audio input.
4. Start it with `companion/run-sampler.sh`. It shows the computer's address.
5. On the Brick, open **AUTO SAMPLER**. The computer is found automatically over Wi-Fi.
   If it isn't, enter the address under *Manual address* and press A.
6. Choose the MIDI output, MIDI channel, audio input, input channels (e.g. 1-2), note range, sample spacing, velocity layers,
   hold and release times, and an optional program change.
7. Press **TEST NOTE** to check the level. Aim for a peak between -12 and -3 dB.
8. Press **START SAMPLING**. Dragon Sampler plays each note, records it, trims the silence, normalizes,
   and can find sustain loops. It writes `NAME.sfz` with the WAVs, plus `NAME.sf2`.
9. When it's finished, the Brick downloads the instrument into `samples/` and puts it in the first empty instrument slot.

The **LIBRARY** list on the AUTO SAMPLER screen shows everything in `companion/DragonLibrary` on your computer.
Copy your own `.sf2` files or SFZ folders there to send them to the Brick over Wi-Fi.

You can also sample without the Brick:
`companion/run-sampler.sh sample --midi wavestate --audio Behringer --inputs 1-2 --from C2 --to C7 --step 3 --vel 64,127 --name MyPad`

If your firewall is on, allow TCP port **8790** (and UDP **47800** for automatic discovery).
With ufw: `sudo ufw allow 8790/tcp && sudo ufw allow 47800/udp`.

## Downloads

Get the packages from the [Releases page](https://github.com/kilon/draconsynth/releases):

| File | For |
|---|---|
| `DraconSynth-X.Y.Z-Linux.tar.gz` | Any 64-bit Linux: Manjaro, Arch, Ubuntu, Debian, Fedora, Mint... (LÖVE included) |
| `DraconSynth-X.Y.Z-Windows.zip` | Windows 64-bit |
| `DraconSynth-X.Y.Z-PortMaster.zip` | TrimUI Brick (PortMaster / CrossMix) |
| `DraconSynth-X.Y.Z.love` | Any system that has LÖVE 11.5: `love DraconSynth-X.Y.Z.love` |

## Install on the Brick (PortMaster)

Copy `DraconSynth-X.Y.Z-PortMaster.zip` into PortMaster's `autoinstall` folder and open PortMaster.
On CrossMix this is usually `/mnt/SDCARD/Apps/PortMaster/PortMaster/autoinstall/`.

You can also install it by hand:

* CrossMix: usually `DraconSynth.sh` goes in `Roms/PORTS/` and the `dragonsynth` folder goes in `Data/ports/`.
* Other firmware: put both in the `ports` folder.

## Install on Linux (Manjaro or any other distribution)

```
tar xzf DraconSynth-X.Y.Z-Linux.tar.gz
cd DraconSynth
./install.sh            # no root needed: adds DraconSynth and Dragon Sampler to the menu (Multimedia)
# or run in place without installing:
./run-dragonsynth.sh
```

The package includes the official LÖVE 11.5 AppImage (`lib/`). If your system already has LÖVE 11, that one is used.
On a computer without FUSE, the AppImage unpacks itself first. On ARM Linux, install LÖVE 11.5 from your distribution.

The window opens at 1024×768, so it looks the same as on the Brick. Resize it and the whole interface scales; a
wider window (16:9, full HD...) fills the whole width: the pattern editor shows more tracks (up to all 16), the mixer
more strips, and the song matrix, CRTs and lists get wider.
The **1:1** button at the top (or Ctrl+0) goes back to the standard size.

## Install on Windows

Unzip `DraconSynth-X.Y.Z-Windows.zip` and double-click `DraconSynth.exe`. Nothing else needs to be installed.
Songs, exports and samples are kept in `%APPDATA%\dragonsynth` (see `README-Windows.txt`).
Windows may warn that the program is from an unknown publisher (it is not code-signed): choose More info, then Run anyway.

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

### Transport and recording from the keyboard

The transport bar under the tabs has rewind, play, pause, stop, forward and record buttons.
Hover over a button to see what it does.

| Key | Action |
|---|---|
| Space | Pause / resume (starts the song when stopped) |
| F5 / F6 / F7 / F8 | Play song / play pattern / pause / stop (stop twice to go back to the start) |
| Page Up / Page Down | Rewind / forward through the order list |
| ` (left of 1) | Record on/off |
| Ctrl+Z / Ctrl+Y | Undo / redo |

While **Record** is on (the pattern gets a red frame), the letter and number keys play and enter notes, as in classic trackers.
The keys are read by position, so any keyboard layout works.

* `Z S X D C V G B H N J M , L .` is one octave, and `Q 2 W 3 E R 5 T 6 Y 7 U I 9 O 0 P` is the octave above.
* `-` and `=` change the octave. `1` or Caps Lock enters a note off. Delete or Backspace clears a field.
* In the instrument and volume fields, type digits. In the effect field, type a letter. In the parameter field, type hex digits.
* During playback, notes are recorded on the row that is playing.
* Shift + arrows selects a block. Esc opens the block menu.

Record only changes the keys on the pattern screen. Everywhere else the keys keep working as Brick buttons.

On the Brick, every transport action is in the pattern screen's MENU: play/pause, stop, rewind, forward and record.
With Record on, A enters the note on the row that is playing.

### Mouse

Everything can also be done with the mouse. Once you use it, the bottom line of the screen shows the mouse controls for that screen.

* **Everywhere:** click the tabs at the top to switch screens. Click the oscilloscope (top right) to play or stop the song; right-click it to play the pattern. Space also plays.
* **Pattern:** click a field to move the cursor there. Drag to select a block. Double-click to enter a note. Ctrl + wheel changes the value under the mouse (add Shift for octaves or bigger steps). The wheel scrolls. Right-click opens the block menu. Middle-click plays from that row. Right-click a track name to mute it, middle-click to solo it. The strip under the grid shows all 16 tracks: click one to go there, use its `<` `>` buttons, or Shift + wheel to scroll the tracks.
* **Song, Instrument, Sampler:** click a line, then use the `<` `>` buttons or the wheel to change it (Shift gives bigger steps). Double-click an order entry, or click a matrix block, to edit that pattern. Right-click the order list or the instrument list for a menu.
* **Instrument layers:** click a layer button (double-click turns it on/off), drag KEY LO/HI, VEL LO/HI and TRANSP.
* **Instrument rack:** click a slot to open it (an empty one asks what to load), right-click for its menu, drag one FX tile onto another to swap them, drag envelope points on the CRT, drag matrix cells up/down (double-click = 0).
* **Mixer:** drag the faders and value bars, use the wheel, click MUTE or SOLO, and right-click to reset a value. The track bar under the strips (16 tracks + M), its arrows, the `<` `>` buttons on the master strip and Shift + wheel scroll through all the tracks.
* **File:** click a button to use it; click a song in the directory to load it (with unsaved changes the first click warns you and a second click loads).

## Files

| Folder | Contents |
|---|---|
| `gamedata/songs/` | Songs (`.dsy`, plain text). Old `.btk` songs (and old 8-track songs) load too. MOD/S3M/XM/IT/MPTM modules to import |
| `gamedata/exports/` | WAV exports (22 kHz, 16-bit, stereo) |
| `gamedata/samples/` | Your samples, SFZ folders and SF2 files. Imported modules put their samples in a folder here; the online library downloads into `samples/online/` |

**Long lists** (menus, the wavetable list, PATCH MEMORY, the preset browser, the FILE directory, the sampler library) have a **scroll bar**: drag its thumb, click the track to jump, or use the wheel. On the Brick, **left/right in a menu moves a page** (23 lines) up or down.

An unsaved song is autosaved to `songs/_autosave.dsy` every 90 seconds and when you quit.

**Genres.** Every song can be tagged with a music genre (Pop, Rock, Synthwave, Ambient, Trance, Chiptune, Jazz and more). The FILE screen shows it next to each song in the directory list and in the DEMO SONGS menu, so you can see at a glance which songs are synthwave, ambient or another style. Set it on the SONG screen: L1/R1 to the settings, D-pad to GENRE, then tap A for the whole list (mouse: click the GENRE button, or use the wheel on it). The genre is saved with the song.

## For developers

```
tools/test.sh                   # all tests (needs luajit and python3 with numpy)
tools/build.sh                  # every package into dist/
tools/publish.sh "message"      # optimize + test + build, then commit and push
tools/release.sh patch          # publish, tag and create a GitHub release with all packages
luajit tools/level_layered.lua  # measure the layered presets, write gamedata/presets_layered_levels.lua
```

**Developer mode** (for improving the factory sounds and songs): start DraconSynth from the source folder with
`DRACONSYNTH_DEV=1` set, for example `DRACONSYNTH_DEV=1 love gamedata`. It never turns on in the packages (a .love file
or the Windows exe). Then:

* **Instrument screen, MENU > DEV: save over factory preset NAME** writes the instrument over the factory preset with
  the same name (into `gamedata/presets_dev.lua`, which replaces the definition by name); **DEV: revert** brings the
  original back. Name an instrument like a factory preset to save over that preset.
* **FILE > DEV: save over this factory song** writes the song over the demo it was loaded from (`gamedata/demos/`) and
  lists it in `gamedata/demos/edited.txt`, so `tools/make_demos.lua` keeps your version (`FORCE=1` writes it again).
