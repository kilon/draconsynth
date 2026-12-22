# DraconSynth – project notes (handoff from the first build chat, 18 Dec 2026)

Upload this file together with the source (or point it at github.com/kilon/draconsynth) to the Dracosynth project,
so new chats there can continue the work.

## What it is
DraconSynth is a music tracker for the TrimUI Brick (1024x768, d-pad + buttons, CrossMix / PortMaster).
Look: Scream Tracker 3 in a dragon's lair (Dec 2026 restyle from two reference images): black-purple panels in gold
frame bars with knot ornaments, yellow/orange bold text, red cursor bars, violet borders, green CRTs/LCDs in bronze bezels,
maroon knobs with lit tick rings. Header = two dragons in the corners + the DraconSynth title (hdr_*.png, cut from the
reference image), song position left of the title, scope right of it, tab row + transport below. Features borrowed from Renoise.
The same game files run on Manjaro XFCE in a fixed 1024x768 window, so the desktop matches the Brick exactly.
It started as "BrickTracker" and was renamed.

## Tech
- LÖVE 11.5, written in Lua (LuaJIT; uses FFI when it's available). PortMaster runs it with its built-in love_11.5 runtime.
- Audio: 22050 Hz stereo through a QueueableSource, 512-sample buffers. The per-sample DSP runs in C (native core, below);
  the Lua engine code is the fallback and the reference the C code is tested against.
- The companion program for the computer is Python 3: numpy, mido, python-rtmidi, sounddevice.

## Files (gamedata/)
| File | Role |
|---|---|
| main.lua | LÖVE callbacks, input mapping, header/footer, audio output, WAV export |
| big.lua | the Brick layout (2x): compact header/footer, SCREEN and PAGE drop-downs, SELECT + D-pad page navigation |
| app.lua | shared state, brown theme colours, undo/redo (whole-song snapshot per button press), file IO, popup menu, sample/SF2 loading |
| native.lua | loads the native DSP core (gamedata/native/libdscore-linux-x64.so, -linux-arm64.so, dscore-windows-x64.dll) via FFI: cdef of the structs (must match native/dscore.c; checked with ds_sizes), library search (source dir, next to a fused exe, or extracted from a .love to the save dir), DRACONSYNTH_LUA_ENGINE=1 forces Lua |
| engine.lua | voices per oscillator module (VA x6, WT, ADD, FM 8 operators + operator matrix, SAMPLE/multi, GRANULAR), per-voice SVF filter + filter/pitch/mod envelopes, ST3-style sequencer and effects, track mixer (biquad low-pass, pan, delay send), master ping-pong delay |
| song.lua | data model, save/load (.dsy = Lua table text; old .btk loads too) |
| multisample.lua | SFZ parser/loader, SoundFont 2 parser, preset to regions |
| scr_pattern.lua | pattern editor, block select (hold B + d-pad), block menu (tap X) with transport and track banks |
| kbd.lua | note preview keyboard (double tap X = the preview button, on any screen: main.lua TAPPABLE, A.tapBtn/tapT, A.Y_DOUBLE = 0.35 s; Y is not tappable, its menu opens at once (A.Y_MENU_DELAY = 0; the delayed-menu code A.yMenuAt/fireYMenu is kept for a tappable Y); tests: key() clears A.tapBtn unless TAPS); also pattern/roll menu first entry): main.lua hands every button to Kbd.press/release while Kbd.on; white = LEFT DOWN RIGHT UP Y B A X, black = A + LEFT DOWN RIGHT UP Y, L1/R1 octave |
| roll.lua | piano roll of one track (pattern MENU > Piano roll): Roll.on routes the pattern screen's input/drawing here |
| modimport.lua | MOD / S3M / XM / IT / MPTM import |
| scr_song.lua | order list + pattern matrix, song settings |
| scr_instr.lua | instrument editor: MODULE drop-down, per-module panels and CRTs, envelope tabs AMP/FILTER/PITCH/MOD, menu with presets and FM algorithms (fill the operator matrix) |
| devpresets.lua | rack device presets (DP): factory presets per effect type / filter / LFO, oscillator module presets = the module fields of the factory instruments with that module (Presets.make), user device presets in device_presets.txt (save dir, all songs); DP.kind(L, slot) = device key, DP.apply / current / label ("Hall *" = changed) / saveUser / deleteUser. scr_instr control "devPreset" (right after RACK) + the patch display in the device header |
| onlinelib.lua | ONLINE SAMPLE LIBRARY (OL): green CRT browser over any screen (OL.on: main.lua routes buttons + draws it in place of the screen). Sources = GitHub repos (default VCSL, CC0; more in library_sources.txt), catalog = GitHub tree API cached in library_cache/<name>.txt, files from raw.githubusercontent.com via curl in a netthread (own channels dragon_lib_req/res; netthread r.curl). X preview (library_cache/preview/, last 8), A download to samples/online/, Y menu "download and use" (I.openLibrary: root from the file name). Opened from the SAMPLE list, instrument MENU, FILE button, AUTO SAMPLER menu. Tests: OL.fake replaces the network |
| volume.lua | the Brick's VOLUME buttons change the DEVICE volume (KNULLI's triggerhappy runs /usr/bin/volume-button = knulli-audio setSystemVolume +-5 by itself); DraconSynth never changes its master for them, it only draws the VOLUME slider overlay (on top of everything, gone 2.5 s after the last press): first step shown at once, then it follows `knulli-audio getSystemVolume` read in a love.thread every 0.15 s (V.reader in tests); repeats are not guessed (the system steps only every ~0.25 s), and while held / V.SETTLE after release a reading only counts in the button's direction (no jumping back) |
| afx.lua | per-layer audio effects (drive, ring, crush, chorus, flanger, phaser, delay, reverb, comp, eq, trem); AFX.process works in place on a stereo block, FFI delay lines |
| synth.lua | built-in wavetables (256 x 16 frames, Synth.FAMILIES, TABLE_BY_NAME) + WAV tables from samples/wavetables/, additive table cache, partial shapes |
| presets.lua | 632 read-only factory presets (38 categories; the last, MORPH, 16 sounds built with MORPH() in presets.lua), user-preset helpers (user presets live in song.presets), the builders (FMX, P, E) passed to the preset files below, developer overrides (presets_dev.lua) |
| presets_layered.lua | the 256 multi-layer presets (16 categories x 16, 2..4 layers: sections on key zones, velocity layers, splits, drum kits with 4 key-range layers C-3 kick / D-3 snare / F#3 hat / A#3 open hat, orchestras; special() puts a defining extra layer in place of the least important one); K.* sound blocks, Z() zones, PL() scales every layer by presets_layered_levels.lua (written by `luajit tools/level_layered.lua`; re-run after changing a layered preset), TWEAK[name] = per-preset touches. CPU: a layer whose zone overlaps layer 1 loses reverb/delay/chorus (each layer with FX runs an FX unit per note channel; reverb is the costliest) |
| presets_polish.lua | the finishing pass presets.lua runs over all 632 presets: velocity -> cutoff per category (velocity 80 = as designed), a few cents of random tuning, slow LFO on pads that had none, loudness from presets_levels.lua (written by `luajit tools/level_presets.lua`; re-run after changing any preset, after level_layered.lua; kits are levelled per drum, "Name#layer") |
| presets_dev.lua | developer-mode overrides: name -> serialized instrument (normally `return {}`) |
| wavetables.lua | the 246 generated wavetables (families) added to synth.lua's 10 classic ones = 256 |
| presets_ambient.lua | the 120 ambient presets (AMBIENT / TEXTURE / SOUNDSCAPE, 40 each); FMX() builds a free FM operator matrix, P() adds rack + layers (layer vol = % of layer 1), rack.gain = make-up EQ |
| presets_synthwave.lua | the 120 synthwave presets (SW BASS / LEAD / PAD / ARP / KEYS / DRUMS, 20 each) |
| scr_mixer.lua | 8 track strips + master; master STEREO/MONO switch (MASTER_PARAMS 5 = A.settings.mono, settings.txt mono=; main.lua A.monoOut mixes L+R into both channels of the output buffer only, exports stay stereo) |
| scr_monitor.lua | system monitor: green CRT CPU + MEMORY, green CRT STORAGE, colour scope + spectrum CRT |
| scr_sampler.lua | AUTO SAMPLER screen: Wi-Fi autosampler control, library download |
| sampedit.lua | microphone / resample recorder and the CRT sample editor (SAMPLE and GRANULAR layers) |
| netthread.lua | HTTP requests in a love.thread (LuaSocket) |
| json.lua, wav.lua | helpers |
| hdr_dragon_l.png, hdr_dragon_r.png, hdr_title.png, icon.png | header art (2x size, drawn at 0.5), window icon (dragon head); dragonsynth.png in the repo root is the desktop/menu icon |

companion/dragon_sampler.py runs on the computer:
- HTTP API on port 8790: /api/info, /api/status, /api/library, /api/start, /api/stop, /api/test, /files/...
- UDP discovery beacon on port 47800.
- Records each note, trims, normalizes, finds a crossfaded loop, and writes SFZ + WAV + SF2.
- `--simulate` runs a fake synth for testing.

## Main decisions
- **Pad scheme (Dec 2026, user's rules):** A = action (open a list, toggle, open DRAW/RECORD/EDIT), B = back
  (selection / pen / roll / sample editor first, else to the pattern screen), A+B = clear/reset/delete, hold X =
  hear (pattern row, instrument C-3), tap Y = the screen's pop-up menu (= MENU; main.lua opens `openMenu` on Y
  release unless A.yUsed: Y + D-pad is a modifier, e.g. the instrument piano). Instrument, mixer, song settings,
  auto sampler: NO edit mode any more - left/right = previous/next control, up/down = change it (drop-downs step
  their options; the preset browser and the rack slot go up = previous). Only the pattern keeps edit mode
  (P.editing, blinking cursor): left/right walk the fields and wrap rows, A on the effect letter = effect list.
  **Brick face buttons:** SDL names them by Xbox position, the Brick prints Nintendo labels, so A.padSwapped() =
  settings.swap XOR A.onBrick swaps a<->b, x<->y. Raw joystick buttons outside the SDL mapping on the
  "TRIMUI Brick Controller": the first two are VOLUME DOWN / UP (key codes 114/115) -> volume.lua: device volume
  overlay only (the system changes the volume; the master track is not touched); never map them to anything else. Others are
  only logged; LED buttons: leftstick/rightstick if they come that way.
- **No audio glitches from edits:** A.edit's undo snapshot (Song.serialize, ~150 ms on the Brick) is made in the
  background while the song plays (A.snapStep, a coroutine, ~3 ms a frame); edits close together while playing join
  one undo step; A.audioCushion fills all 8 audio slots (normally 4 queued) before a slow step (undo/redo).
- **VA DRAW wave:** wave 8 "draw", `o.table` = Song.DRAW_N (64) points in -1..1, linear in between (C: ds_layer.vaTab,
  floats from syncLayer). scr_instr: control "vaDraw" / CRT EDIT button -> I.openDraw (I.pen = pen state),
  I.drawMenu = wave tools; X on the instrument screen = preview C-3 (copy instrument moved to MENU).
- **Brick first (hard rule).** Every feature must work on the TrimUI Brick out of the box with only the d-pad and its buttons
  (A B X Y, L1 R1 L2 R2, Start, Select, Menu). Mouse and keyboard are extras: each mouse/keyboard action needs a pad
  route (a button, a combo, or a menu entry), and the screen's `help` lines must say how. Desktop-only things are fine only
  when they make no sense on the Brick (e.g. the "1:1" window-size button). `tests/run.lua` checks new features through the
  pad buttons (`press`/`release`), not only through the mouse. Applies to old features too: fix any that break the rule.
- 16 tracks (Song.NUM_CH); the pattern editor shows 8 at a time (A.chOff follows the cursor; track strip under
  the grid), the mixer shows banks of 8 + master, the song matrix 16 narrow columns. Old 8-track songs load.
  Each cell is note / instrument / volume (also velocity) / effect letter / hex parameter.
- Instrument navigation (Dec 2026): only used instruments (A.insUsed: name ~= "Empty" or layers) + on the instrument
  screen one empty "+ NEW" slot after the last (A.newInsSlot, A.insSeq(withNew), A.stepIns(from, d, withNew, wrap)).
  Empty slot = I.emptySlot(): the editor is replaced by the + NEW INSTRUMENT / + NEW FROM A PRESET panel
  (I.createIns), I.pages = { "NEW INSTRUMENT" }. Pattern instrument field, pattern + roll L2/R2: used ones only.
- MORPH module (osc "morph", C osc 7, Dec 2026): the VA oscillators (oscs) morphed in order instead of mixed;
  morphMode (Song.MORPH_MODES: forward/backward/loop/loopback/pingpong/hold), morphMs (one pass), morphPos (start
  0..100); Song.morphProgress + the pair choice (Song.morphPair for the UI) are identical in engine.lua and dscore.c
  (ds_layer morphPos/morphMs/morphMode at the end; DS_VERSION 5); mdest/matrix "wtpos" moves the position; mon.scan =
  position. UI: scr_instr I.drawMorph (sequence cells), I.morphNow, cycleAt; device "Shapeshifter".
- 64 instruments; each has up to 4 layers (Song.MAX_LAYERS = 4 since v0.4, for the Brick's CPU; older songs keep their first 4,
  Song.OLD_MAX_LAYERS = 16 only for converting old FM layers). Layer 1 is the instrument table itself, layers 2..4 are
  `ins.layers[k]` with the same sound fields plus zone fields (on, keyLo, keyHi, velLo, velHi, transpose).
  Song.getLayer(ins, k, create). Engine: a note plays every matching layer; the first is the channel voice, the
  rest are `v.sub[]` voices that follow its pitch/volume/pan effects (cap Engine.MAX_LAYER_VOICES = 24).
  scr_instr.lua: LAYERS panel; I.layer is the layer being edited; L2/R2 change layer on the Brick.
- modimport.lua: MOD/S3M/XM/IT/MPTM readers -> one neutral module form -> Import.convert -> song. Samples are
  written as WAVs to samples/<module>/. Add a format = add a reader to Import.FORMATS (+ Import.detect).
  tests/make_modules.py writes test modules (checked with libopenmpt's openmpt123 when installed).
- Effects: A B C D E F G H J K Q R S T X Z (K cut, Q delay, R retrigger, S sample offset, Z track filter cutoff).
- The Brick can't do MIDI, so the computer does the auto sampling (AUTO SAMPLER screen, id "sampler") over Wi-Fi.
- **Microphone (Brick):** the built-in codec records only with MIC1 boost on (else ALSA I/O errors), as GrainBrick does:
  `amixer -c 0 sset "ADCL Input MIC1 Boost" on; "MIC1 gain volume" 31; "ADC volume" 160,160`, then
  `arecord -D hw:0,0 -f S16_LE -r 48000 -c 1`. Never test with pw-record/parecord over SSH: PipeWire then keeps
  the capture PCM open ("busy") until `/etc/init.d/S06audio restart`. Desktop: love.audio.getRecordingDevices.
- **sampedit.lua (SE):** recorder (MIC via arecord file read each frame / OpenAL, RESAMPLE via A.tap called in
  fillAudio) + CRT sample editor (markers s/e/ls/le, zoom, process menu P.*, own audio undo stack). Writes WAVs
  with Wav.encodeMono; never changes originals (copy to samples/edited/; multis converted to our SFZ on open,
  SFZ regions carry `file`). Recorded multis: samples/recorded/multi_<date>.sfz, zones from the roots (SE.zoneTakes).
- **GRANULAR module** (osc "gran", C osc 6): grains of L.sample, Song.MAX_GRAINS 16 per voice (gPos/gInc/gAge/gLen
  1-based, gT, gScan in ds_voice), window (4x(1-x))^2 / tri / square, position + WT-pos modulation (dv[8], mdest
  wtpos). engine.lua grainBlock and dscore.c grainBlock must stay step-for-step identical (random call order).
- Start-up: love.load loads the screen modules behind a loading screen (bootProgress draws + presents a frame per
  step; on the Brick each step's time goes to log.txt).
- Downloaded instruments go into the first "Empty" instrument slot.
- Mouse (desktop): screens register click regions while drawing with `A.hit(x, y, w, h, {click, wheel, drag, up, hover})`; the last one drawn wins. `A.arrows` draws `<` `>` buttons only after the mouse has been used (`A.mouseUsed`), so the Brick's screen looks unchanged. Each screen has a `mouseHelp` footer line.
- transport.lua: transport bar (header, second line) and keyboard note entry while `A.record` is on (pattern screen only; keys matched by scancode so any layout works). main.lua sends every key to `Transport.keypressed` first.
- Oscillator modules: every layer has `osc` = va | wt | add | fm | sample (Song.MODULES). VA has 6 oscillators
  (`oscs[1..6]` = on/wave/level/coarse/fine; one osc at level 100 sounds exactly like the old single wave).
  FM (FM8-like, since Dec 2026; layers no longer modulate layers): fmOps[1..8] {ratio, fine, wave, a, d, s, r},
  fmMx[src][dst] 0..100 (diagonal = feedback), fmOut[1..8] levels to the output. Song.FM_ALGOS / applyFmAlgo fill the
  matrix, Song.fmUsed = operators that reach OUT. Engine fmSetup/fmBlock run ops 8..1 per sample (higher sources feed
  the same sample, lower ones and loops the previous one); amount 100 = 2.5 cycles. Song.readInstrument converts old
  fmTarget layers into operators (and switches those layers off); presets.lua FM() builds operators.
  A layer's volume is a ratio to layer 1 (v.rel).
  For SAMPLE layers `wave` is "sample" or "multi". Filter cut/res, envelopes fa..fr/pa..pr/ma..mr + fenv/penv/menv/mdest.
  scr_instr controls are ids (I.sel = "module", "envA", ...); I.params(layer) gives the D-pad order.
  MENU on any screen opens `screen.openMenu` when the screen has one (else the File screen).
- Wide / tall desktop windows: the scale follows the narrower side and the layout grows (A.W x A.H, never below
  1024x768, so the Brick is unchanged). Use A.extraW()/A.extraH() to widen panels, A.shift(dx,dy)/A.unshift() to move a
  group of panels (graphics + click areas). Pattern shows up to 16 tracks, mixer up to 16 strips, song matrix widens.
  The 1:1 button resets to 1024x768.
- Songs have `genre` (Song.GENRES; Song screen setting 8, tap A = list): written on the first line of the .dsy so
  A.songGenre(path) reads only the header (cached); the FILE directory, entry labels and demo menu show it.
- **Sound pass (22 Dec 2026):** saw / square / pulse oscillators are anti-aliased with PolyBLEP (vaPass in dscore.c and engine.lua,
  same maths). Drum presets are tuned for C-3 (key 36, like the kits' kick key) and built from parts (click, shell, wires,
  metal() = 5 squares + noise). A cell's volume replaces the instrument's volume, so songs are balanced with TRACK volumes:
  make_demos.lua mixTracks renders each track alone and sets it to MIX / AMIX dB per role, then the true peak (tracks at a
  third, because the output is cut off at 1) decides the final gain. Composer: motif contours snapped to chord tones on
  strong beats, 4 variants per section, fills (toms on track 15), crash (track 14), voice-led pads, Z filter sweeps in intro
  and build, last chorus up a tone (LIFT), a ringing end chord. Make-up EQs cost an effect unit on the Brick: avoid them.
- Demo songs: 36 songs of 6+ minutes in gamedata/demos/ (shipped, read-only), written by `tools/make_demos.sh` (all at once, ~30 s) or `luajit tools/make_demos.lua [dir] [all|classic|ambient|synthwave] [number]`
  (01..12: SONGS + buildSong; 13..24 ambient: AMBIENT + buildAmbient with drone/pad/texture/bells/lead/pulse/scape/shimmer roles;
  25..36 synthwave: SYNTHWAVE + buildSong with gated drums, roll bass, pingpong arp; roleUser swaps a role to a user preset; composer: progressions, motifs, drums/bass/arp styles; factory presets + each song's own user presets; it renders
  every song to set levels and check the length). The app starts with demo 01; FILE lists them (DEMO SONGS button
  opens a menu). A.newSong() gives new songs a kit of 12 factory presets. The old 2-pattern demo is now only a test
  fixture: tests/old_demo.lua defines Song.demo() for tests/run.lua.
- Modular RACK per layer (scr_instr.lua, Absynth/Zebra-like concept, own look): AUDIO row `osc > filter > fx1..fx6`,
  MOD row `lfo1..lfo6, matrix` (I.RACK, I.slot). The editor panel under the rack shows the open slot; the `rack` control
  (D-pad left/right) picks the slot, tap A = I.slotMenu (load/change/unload/move), MENU has unload. Envelopes are edited
  on the envelope CRT (tabs + draggable points). Layer fields: ftype/fmodel/drive/ktrack/fon (fon nil = auto: loaded when
  the settings do something), lfos[6] (Song.newLfo, `on`), mx {src[6], dst[6], amt[6][6]} (Song.MX_SOURCES/MX_DESTS),
  afx[6] (Song.newAfx: type, mix, p1..p4 0..100; Song.AFX_PARAMS names them).
- Engine: setupMod compiles non-zero matrix cells into v.routes at note-on; renderVoice evaluates LFOs + matrix per
  16-sample block (dv[1..21]); filter models svf / svf24 (2nd stage Butterworth) / ladder / ms20 with drive + key track.
  A layer with effects renders into an FX unit (v.units[layerK] on the channel voice; a DC blocker at its input) whose state outlives the note
  (tails stop after AFX.tail seconds of silence); unit state resets when the instrument table changes.
- Presets: presets.lua keeps the original definitions and an R(name, {...}) section that loads rack modules into each
  preset (levels were checked against the originals: within 0.65x..1.4x). make_demos.lua user presets have `rack = {...}`;
  tracks whose instrument has its own delay/reverb get half the master delay send. Songs have `author` (demos: DraconSynth).
- README.md is the one-page summary; the full user guide is docs/MANUAL.md (shipped in every package).
- Header 96 px / footer 36 px (A.HEAD_H, A.FOOT_H). Screens are still laid out for the old 64 px header: main draws them
  inside A.shift(0, A.SCREEN_DY) and A.H is the window height minus A.SCREEN_DH (A.fullH = real height). Mouse handlers
  get coordinates local to the A.shift they were drawn in (hit.bx/by); tests use click/drag/wheel in layout units and
  hclick for the header.
- Live modulation display: scr_instr sets `A.engine.watchL` to the edited layer each frame; renderVoice fills `engine.mon`
  (n, lvl, pan, pitch, wtpos, cut, cutMod, res, drive, fb, lfo[6], fx[6]) per block for voices of that layer. `I.liveMod(it)`
  (fresh for 0.15 s) + `I.modValue(id, it, m)` feed W.knob `opts.mod` (ring + number), the WT CRT/thumbnails, filter
  response, FM matrix feedback cells and the ghost envelope. The CRTs never switch to a live scope.
- Instrument screen: piano under the CRTs (W.piano; click/drag plays, wheel = octave; pad: hold Y + D-pad), editor
  panel drawn 20 px higher (EDIT_DY).
- widgets.lua: 80s hardware widgets (knob, fader, LED button, character LCD, CRT monitor with a GLSL shader for curvature/scanlines/glow; falls back to plain drawing if the shader can't compile). Used by the instrument screen.
- Smooth graphics (22 Dec 2026): no MSAA; widgets.lua bakes small textures once (W.bake: disc, glow, gradients, gold bars,
  soft shadow box, brushed metal, knob / rackKnob domes, screw, stud; W.sprites). Use W.fill (lit surface), W.button
  (every push button), W.lamp, W.disc, W.glow, W.shadow, W.brushed, W.headerBack instead of flat rectangles and
  circle("fill"). Every texture <-> rectangle switch breaks LOVE's batching: many small surfaces go through W.fillMany.
  Everything must still draw when a texture is missing (tests check it). LED buttons have a light bar at the top edge.
- Rack style (Dec 2026, Reason-like): scr_instr wraps I.draw/I.drawBig with W.rack = true (and light C.dim/dim2 =
  W.RACK_DIM/DIM2). Then W.panel = W.rackUnit (ears + screws, brushed faceplate in the device colour W.faceColor(accent),
  name plate), knobs = black with a metal skirt + white pointer, LED buttons grey plastic, LCD strips recessed.
  Accents: W.ACCENT[module / effect type], W.TITLE_ACCENT for named panels; I.deviceName(L, slot) names the editor
  device (I.DEVICE: logo + subtitle per module / effect, e.g. Wyrm VA, Cathedral reverb). Device header: bypass switch,
  gothic logo, subtitle, patch display (device preset, < > + click = list), dragon emblem; W.rackSection = recessed
  labelled area. CRTs and the layout are unchanged; other screens keep the dragon look.
- HALL reverb (afx type "hall", C FX_HALL, Dec 2026): Mutable Instruments Rings reverb (MIT, licenses/LICENSE.MutableInstruments.txt),
  float lines scaled from 48 kHz (AFX.hallGeo / hallGeo must match), state in existing ds_fx fields (ao/an, co/cn, w, ph, fl,
  hl, hr, lpl, lpr). DS_VERSION 4 (5 since MORPH). The old "reverb" stays as it was so old songs sound the same.
  Factory presets and demos use the hall: Presets.hallFromReverb converts every { "reverb", ... } spec in rack() and
  make_demos.lua applyRack (TIME = (size - 62) * 2, same mix; hall input gain 0.45 = the old reverb's level).
- Rack slots shown (Dec 2026): only loaded FX / LFOs + one ADD place (I.addSlot: first empty after the last loaded),
  I.visibleRack(L) for the desktop tiles and the RACK control; controls "addFx"/"addLfo" (kind open -> I.addNew) on the
  last loaded slot and as the only control of an empty one. Brick PAGE list (I.allPages): BROWSER, ZONE, OSC, FILTER,
  ENV, LFOs, MATRIX, FX (none loaded = "EFFECTS: + ADD"); I.setPage opens the slot.
- Effect libraries researched (Dec 2026) for better FX in dscore.c, all MIT-compatible: Mutable Instruments
  (MIT: Clouds/Rings reverb, diffuser, pitch shifter, ensemble), Airwindows (MIT), DaisySP main repo (MIT; ReverbSc etc. are
  LGPL - not usable), Signalsmith (MIT), el-visio dattorro-verb (MIT), Freeverb (PD), Cytomic SVF papers (PD), ADAA (BSD-3).
  Not usable: Surge, Vital, Chow tape, dragonfly, MVerb, Valley (GPL). Ported code needs a licenses/ file + origin comment.
- Samples are mixed to mono, and only the first 20 s are kept (memory limit on the Brick).

- Modulation UI (scr_instr.lua): knobs show a green ring (W.knob opts.modArc: range, base->now, dot) from I.modState
  (live note via engine.mon, else a preview: free LFOs + a virtual note for envelopes). Right-click a modulatable
  control = I.modMenu (assign source / remove / matrix / reset), Brick: MENU "Modulate X". Drag the ring = matrix amount
  (setRingAmt); Brick: hold B + left/right = amount, B + up/down = which source (A.bUsed; B tap pastes on release).
  Matrix is 16x16 (Song.MX_SIZE); destinations 22..37 are envelope stages (Engine.envMod). WT layers have wtScanMode
  once/loop/pingpong (Song.scanProgress). A.scrollBar(x, y, w, h, n, vis, first, set) for long lists; menus page with
  left/right.
- Native DSP core (Dec 2026, Brick 500% -> 42% CPU): native/dscore.c is a line-by-line C port of renderVoice, the AFX
  effects, runUnit and the track mixer + master delay; freestanding (no libc/libm: own sin/exp2/log2), built by
  native/build.sh with clang + lld for linux x64, aarch64 and win64 (tools/test.sh rebuilds when the source is newer;
  the built libraries are committed). engine.lua: Engine.new(song, rate, {lua = true}) forces the Lua engine;
  voice DSP state lives in v.c (FFI ds_voice; with the Lua engine v.c == v), control values (pitch, vol, pan...) stay on
  v and are copied in before each render; routes are flat c.rs/rd/ra; -1 = "not set" for relLvl/frl/prl/mrl.
  Engine:layerC copies a layer into a ds_layer once per mix (or when engine.gen = A.editCount changes, plus every
  syncEvery = 16 calls in the app). A change to a voice field or a layer field means: dscore.c struct + native.lua cdef +
  syncLayer / setupVoice. Engine.fixedRandom(true) makes both engines deterministic for comparisons (tests compare
  presets and demos sample by sample). Engine:setLoad(0..2) = CPU guard (fewer layer voices, shorter FX tails),
  driven by A.cpuGuard in main.lua; fillAudio mixes at most ~30 ms per frame.
- Pattern grid font: A.gridFont / A.CW are re-measured in A.makeGraphics for every scale (at 2x the 14 px font is 9
  units wide, so the grid uses a smaller size to keep 8-unit cells).
- CRT shader: curvature is aspect-correct (bulge in pixels), so wide, flat CRTs are not stretched. "Old TV" glitch:
  W.glitchAmount(now) (every 30..60 s at random, 2.5..4.5 s: rolling band, stronger scanlines, flicker, wobble;
  uniform `glitch`), W.glitchNow / W.glitchReset for tests and screenshots.
- Screenshot: tools/screenshot.sh renders the Brick layout off-screen (xvfb + LOVE AppImage, harness tools/shot/main.lua)
  into portmaster/dragonsynth/screenshot.png (the game-list image); tools/build.sh runs it on every build.
- CPU meter: main.lua fillAudio times every engine:mix against the buffer's play time (cpuMeasure; A.cpu = average of
  the last 0.5 s, A.cpuPeak = slowest buffer, A.cpuReset). Shown on the MONITOR screen (scr_monitor.lua): CPU history,
  /proc/stat system load, /proc/meminfo + VmRSS, statvfs (FFI, df fallback) disk space, folder sizes (every 10 s),
  colour CRT (W.crt opts.bg) with scope + 40-band FFT spectrum (M.spectrum). Desktop tabs are A.TAB_W wide.
- Developer mode: DRACONSYNTH_DEV=1 and running from the source folder (A.detectDev, A.devDir). Instrument MENU "DEV:
  save over factory preset" (Presets.devSave/devRevert -> presets_dev.lua), FILE "DEV: save over this factory song"
  (A.devSaveDemo -> demos/<file>, listed in demos/edited.txt; make_demos.lua skips those unless FORCE=1).
- Brick layout (big.lua, Dec 2026): A.bigUI (settings "big", default on when DRAGONSYNTH_FULLSCREEN=1) draws
  everything 2x: layout 512x384 (A.BASE_W/H), header 60 / footer 20 (Big.drawHeader: title band with dragons,
  title, position, scope, DESK; then SCREEN v, < PAGE v >, transport). A screen with `drawBig` is drawn by it (A.H = room under the header);
  pages via `pages()` -> labels, cur and `setPage(i)`. Pad: SELECT + up = screen list (last entry = layout switch),
  SELECT + down = page list, SELECT + left/right = turn page; SELECT alone acts on release. On the Brick
  (A.onBrick = DRAGONSYNTH_FULLSCREEN=1) the Brick layout is forced: no DESK button, no layout menu entry. Pattern/mixer: 4
  tracks/strips a page (VIS from the width, view snaps to pages); instrument: I.bigPages flows I.params into
  4x3 cells (knob = 1 cell, list controls 2), sections BROWSER (preset list, drawBrowserBig) / ZONE / rack slot / ENV; a section's first page has a CRT
  (drawModuleCRT / drawEnvCRT take x, y, w, h) and 2 smaller rows. Desktop header: BRICK button.
- Demos use layered sounds (make_demos.lua LAYERED table: role -> preset; `kit` = a layered drum kit, notes KIT_NOTE).

## User's setup
Manjaro XFCE computer, TrimUI Brick (TG3040) running KNULLI from the SD card with PortMaster (DraconSynth is installed as a PortMaster port; SSH works over Wi-Fi, connection details stay in a private config outside the repo), Korg Wavestate over USB MIDI, and an audio interface (Behringer?).

## Status
- Tested headlessly (`tools/test.sh`): engine (C core against the Lua engine), effects, SFZ/SF2 loading, every screen, undo, save/load, WAV export, companion HTTP API in --simulate mode.
- Runs on real LÖVE and on the real Brick (KNULLI + PortMaster); not yet tried with real Wavestate hardware.
- Ideas for next steps: typing names, sample loop editor, more Renoise features (phrases, automation lanes), MOD/XM export, Bluetooth/USB MIDI.

## Repo layout
- `gamedata/` – the LÖVE game (single source of truth for both builds).
- `run-dragonsynth.sh`, `install.sh` – Manjaro XFCE launcher/installer (fixed 1024x768 window).
- `companion/` – Python autosampler (MIDI out + audio record) controlled from the Brick over Wi-Fi.
- `portmaster/` – PortMaster launcher and metadata; copy `gamedata/` in when packaging.
- `docs/screenshots/` – reference renders of every screen.
- `tests/` – `run.lua` (Lua tests, runs the whole app headless through `love_stub.lua`), `test_companion.py`.
- `tools/` – `test.sh`, `optimize.sh`, `build.sh` (packages into `dist/`, not committed), `publish.sh`, `release.sh`,
  `screenshot.sh` (game-list screenshot).
- `native/` – `dscore.c` (the C DSP core) and `build.sh` (writes the libraries into gamedata/native/).
  The Linux package carries the LÖVE 11.5 AppImage (lib/, checksum pinned in build.sh) so it runs on any distro.
- `VERSION` – current version; `tools/release.sh` bumps it.

## Publishing and releases
- `/publish` (skill in `.claude/skills/publish`): optimize + all tests + build, then commit and push. Runs `tools/publish.sh "msg"`.
- `/release [patch|minor|major|X.Y.Z]`: publish, then tag `vX.Y.Z` and create a GitHub release with
  Linux (Manjaro) tar.gz, Windows zip (DraconSynth.exe = LÖVE 11.5 fused with the game), PortMaster zip, .love and SHA256SUMS.
- Never commit if `tools/test.sh` fails. Add a test in `tests/run.lua` for each new feature or fixed bug.
- Windows build: the fused exe can't write next to itself, so songs/exports/samples go to `%APPDATA%\dragonsynth`.
