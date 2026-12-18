#!/usr/bin/env python3
"""
Dragon Sampler - the computer side of Dragon Synth.

It plays notes on a hardware synth over MIDI, records the synth through your audio
interface, cuts every note into its own WAV file and writes a multi-sample
instrument (SFZ + WAVs, and optionally a SoundFont .sf2).

Dragon Synth on the TrimUI Brick finds this program over Wi-Fi, lets you set it up
and start it from the Brick, and downloads the finished instrument.

  pip install numpy mido python-rtmidi sounddevice

  python dragon_sampler.py --list                 # show MIDI outputs and audio inputs
  python dragon_sampler.py                        # wait for the Brick (Wi-Fi), port 8790
  python dragon_sampler.py sample --midi wavestate --audio 3 --from C2 --to C6 --step 3 --name Pad1
  python dragon_sampler.py --simulate             # no hardware: a fake synth, for testing
"""

import argparse
import json
import math
import os
import re
import socket
import struct
import sys
import threading
import time
import traceback
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

try:
    import numpy as np
except ImportError:  # pragma: no cover
    print("Dragon Sampler needs numpy:  pip install numpy mido python-rtmidi sounddevice")
    sys.exit(1)

VERSION = "1.0"
HTTP_PORT = 8790
BEACON_PORT = 47800

NOTE_NAMES = ["C-", "C#", "D-", "D#", "E-", "F-", "F#", "G-", "G#", "A-", "A#", "B-"]


def note_name(midi):
    """MIDI 60 -> C-4 (same names as the tracker)."""
    return NOTE_NAMES[midi % 12] + str(midi // 12 - 1)


def parse_note(text):
    """'C4', 'c#3', 'Db2', 'C-4' or a MIDI number -> MIDI number (C4 = 60)."""
    if isinstance(text, int):
        return text
    t = str(text).strip().lower().replace("-", "")
    if t.isdigit():
        return int(t)
    m = re.match(r"^([a-g])([#b]?)(-?\d+)$", t)
    if not m:
        raise ValueError("bad note: %r" % text)
    base = {"c": 0, "d": 2, "e": 4, "f": 5, "g": 7, "a": 9, "b": 11}[m.group(1)]
    base += 1 if m.group(2) == "#" else -1 if m.group(2) == "b" else 0
    return (int(m.group(3)) + 1) * 12 + base


DEFAULTS = {
    "name": "",
    "midi_out": "",
    "midi_channel": 1,
    "audio_in": "",
    "input_channels": "1-2",
    "samplerate": 44100,
    "low_note": 36,
    "high_note": 96,
    "step": 3,
    "velocities": [100],
    "hold": 2.0,
    "release": 1.5,
    "program": -1,
    "bank_msb": -1,
    "bank_lsb": -1,
    "loop": False,
    "normalize": True,
    "write_sf2": True,
    "threshold_db": -55.0,
}


def clean_name(s):
    s = re.sub(r"[^A-Za-z0-9_\-]+", "_", s or "").strip("_")
    return s[:40]


# --------------------------------------------------------------------------- devices


class SimSynth:
    """A fake synth + audio interface, so the whole chain can be tested without hardware."""

    def __init__(self, sr):
        self.sr = sr
        self.voices = {}
        self.lock = threading.Lock()
        self.t = 0

    def note_on(self, note, vel):
        with self.lock:
            self.voices[note] = {"f": 440 * 2 ** ((note - 69) / 12), "v": vel / 127, "on": True,
                                 "env": 0.0, "ph": 0.0, "start": self.t + int(0.006 * self.sr)}

    def note_off(self, note):
        with self.lock:
            if note in self.voices:
                self.voices[note]["on"] = False

    def render(self, n):
        out = np.random.randn(n, 2).astype(np.float32) * 0.0003  # noise floor
        with self.lock:
            dead = []
            for k, v in self.voices.items():
                t = np.arange(n)
                active = (self.t + t) >= v["start"]
                ph = v["ph"] + 2 * np.pi * v["f"] / self.sr * np.cumsum(active)
                v["ph"] = float(ph[-1])
                tone = 0.5 * np.sin(ph) + 0.25 * np.sin(2 * ph) + 0.12 * np.sin(3.01 * ph)
                env = np.empty(n, dtype=np.float32)
                e = v["env"]
                for i in range(n):
                    if not active[i]:
                        env[i] = 0
                        continue
                    if v["on"]:
                        e += (0.8 - e) * 0.002
                    else:
                        e *= 0.9996
                    env[i] = e
                v["env"] = e
                sig = (tone * env * v["v"]).astype(np.float32)
                out[:, 0] += sig
                out[:, 1] += sig * 0.9
                if not v["on"] and e < 1e-4:
                    dead.append(k)
            for k in dead:
                del self.voices[k]
        self.t += n
        return out


class Midi:
    def __init__(self, port_name, channel, sim=None):
        self.ch = max(1, min(16, int(channel))) - 1
        self.sim = sim
        self.port = None
        if sim is None:
            import mido  # noqa: F401
            names = list_midi_outputs()
            name = pick(names, port_name)
            if name is None:
                raise RuntimeError("MIDI output %r not found. Available: %s" % (port_name, ", ".join(names) or "none"))
            self.port = mido.open_output(name)
            self.name = name
        else:
            self.name = "Simulated synth"

    def send(self, kind, **kw):
        if self.sim is not None:
            if kind == "note_on":
                self.sim.note_on(kw["note"], kw["velocity"])
            elif kind == "note_off":
                self.sim.note_off(kw["note"])
            return
        import mido
        self.port.send(mido.Message(kind, channel=self.ch, **kw))

    def program(self, program, msb, lsb):
        if msb >= 0:
            self.send("control_change", control=0, value=msb)
        if lsb >= 0:
            self.send("control_change", control=32, value=lsb)
        if program >= 0:
            self.send("program_change", program=program)

    def panic(self):
        if self.sim is not None:
            for n in list(self.sim.voices):
                self.sim.note_off(n)
            return
        try:
            self.send("control_change", control=123, value=0)
            self.send("control_change", control=120, value=0)
        except Exception:
            pass

    def close(self):
        if self.port is not None:
            self.port.close()


class Recorder:
    """Continuously records the selected input channels; take() returns what came in since reset()."""

    def __init__(self, device, channels, sr, sim=None):
        self.sr = sr
        self.chans = channels  # 0-based list
        self.lock = threading.Lock()
        self.blocks = []
        self.sim = sim
        self.running = True
        if sim is None:
            import sounddevice as sd
            dev = pick_audio(device)
            need = max(channels) + 1
            info = sd.query_devices(dev)
            if info["max_input_channels"] < need:
                raise RuntimeError("Audio input %s has only %d channels" % (info["name"], info["max_input_channels"]))
            self.stream = sd.InputStream(device=dev, channels=need, samplerate=sr, dtype="float32",
                                         callback=self._cb, blocksize=512)
            self.stream.start()
            self.name = info["name"]
        else:
            self.name = "Simulated input"
            self.thread = threading.Thread(target=self._sim_loop, daemon=True)
            self.thread.start()

    def _cb(self, indata, frames, t, status):
        with self.lock:
            self.blocks.append(indata[:, self.chans].copy())

    def _sim_loop(self):
        block = 441
        next_t = time.perf_counter()
        while self.running:
            data = self.sim.render(block)
            with self.lock:
                self.blocks.append(data[:, [c % 2 for c in self.chans]])
            next_t += block / self.sr
            delay = next_t - time.perf_counter()
            if delay > 0:
                time.sleep(delay)

    def reset(self):
        with self.lock:
            self.blocks = []

    def take(self):
        with self.lock:
            b, self.blocks = self.blocks, []
        if not b:
            return np.zeros((0, len(self.chans)), dtype=np.float32)
        return np.concatenate(b, axis=0)

    def close(self):
        self.running = False
        if self.sim is None:
            self.stream.stop()
            self.stream.close()


def list_midi_outputs():
    try:
        import mido
        return list(mido.get_output_names())
    except Exception:
        return []


def list_audio_inputs():
    try:
        import sounddevice as sd
        out = []
        for i, d in enumerate(sd.query_devices()):
            if d["max_input_channels"] > 0:
                out.append({"id": i, "name": d["name"], "channels": d["max_input_channels"]})
        return out
    except Exception:
        return []


def pick(names, wanted):
    if not names:
        return None
    if wanted in (None, ""):
        return names[0]
    for n in names:
        if n == wanted:
            return n
    for n in names:
        if str(wanted).lower() in n.lower():
            return n
    return None


def pick_audio(wanted):
    devs = list_audio_inputs()
    if str(wanted).isdigit():
        return int(wanted)
    for d in devs:
        if d["name"] == wanted:
            return d["id"]
    for d in devs:
        if str(wanted).lower() in d["name"].lower():
            return d["id"]
    if devs and wanted in (None, ""):
        return devs[0]["id"]
    raise RuntimeError("Audio input %r not found. Available: %s" % (wanted, ", ".join(d["name"] for d in devs) or "none"))


def parse_channels(text):
    """'1-2' -> [0, 1], '3' -> [2]"""
    text = str(text).strip()
    if "-" in text:
        a, b = text.split("-", 1)
        return [int(a) - 1, int(b) - 1]
    return [int(text) - 1]


# --------------------------------------------------------------------------- audio processing


def trim_take(x, sr, thr):
    """Cut leading latency/silence and trailing silence. Returns (audio, peak) or (None, peak)."""
    if len(x) == 0:
        return None, 0.0
    env = np.abs(x).max(axis=1)
    peak = float(env.max())
    above = np.nonzero(env > thr)[0]
    if len(above) == 0:
        return None, peak
    start = max(0, int(above[0]) - int(0.002 * sr))
    tail_thr = thr * 0.5
    above2 = np.nonzero(env > tail_thr)[0]
    end = min(len(x), int(above2[-1]) + int(0.02 * sr))
    y = x[start:end].copy()
    fade = min(len(y), int(0.01 * sr))
    if fade > 0:
        y[-fade:] *= np.linspace(1, 0, fade, dtype=np.float32)[:, None]
    return y, peak


def find_loop(y, sr, hold):
    """Crossfaded sustain loop inside the held part of the note. Returns (start, end_inclusive) or None."""
    mono = y.mean(axis=1)
    s0, s1 = int(0.35 * hold * sr), int(0.9 * hold * sr)
    if s1 >= len(mono) - 2 or s1 - s0 < int(0.1 * sr):
        return None
    zc = np.nonzero((mono[:-1] <= 0) & (mono[1:] > 0))[0] + 1
    ends = zc[(zc > s1 - int(0.05 * sr)) & (zc <= s1)]
    starts = zc[(zc >= s0) & (zc < s1 - int(0.08 * sr))]
    if len(ends) == 0 or len(starts) == 0:
        return None
    e = int(ends[-1])
    w = 256
    if e < w:
        return None
    ref = mono[e - w:e]
    if len(starts) > 400:
        starts = starts[np.linspace(0, len(starts) - 1, 400).astype(int)]
    best, best_err = None, 1e18
    for b in starts:
        b = int(b)
        if b < w:
            continue
        err = float(np.sum((mono[b - w:b] - ref) ** 2))
        if err < best_err:
            best, best_err = b, err
    if best is None:
        return None
    b = best
    xf = min(2048, (e - b) // 4, b)
    if xf > 16:
        r = np.linspace(0, 1, xf, dtype=np.float32)[:, None]
        y[e - xf:e] = y[e - xf:e] * (1 - r) + y[b - xf:b] * r
    return b, e - 1


def write_wav(path, y, sr):
    data = np.clip(y, -1, 1)
    pcm = (data * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(pcm.shape[1])
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())


def read_wav_mono(path):
    with wave.open(path, "rb") as w:
        n, ch, sr, sw = w.getnframes(), w.getnchannels(), w.getframerate(), w.getsampwidth()
        raw = w.readframes(n)
    if sw != 2:
        raise ValueError("only 16-bit WAV supported for SF2 export")
    a = np.frombuffer(raw, dtype="<i2").reshape(-1, ch).astype(np.float32).mean(axis=1)
    return a.astype("<i2"), sr


def write_sfz(path, name, regions, info):
    lines = ["// %s - made with Dragon Sampler %s" % (name, VERSION)]
    for k, v in info.items():
        lines.append("// %s: %s" % (k, v))
    lines += ["", "<control>", "default_path=", "", "<global>", "ampeg_release=0.25", ""]
    groups = {}
    for r in regions:
        groups.setdefault((r["lovel"], r["hivel"]), []).append(r)
    for (lv, hv), regs in sorted(groups.items()):
        lines.append("<group> lovel=%d hivel=%d" % (lv, hv))
        for r in regs:
            s = "<region> sample=%s lokey=%d hikey=%d pitch_keycenter=%d" % (r["file"], r["lo"], r["hi"], r["root"])
            if r.get("loop"):
                s += " loop_mode=loop_continuous loop_start=%d loop_end=%d" % r["loop"]
            lines.append(s)
        lines.append("")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


def write_sf2(path, name, regions, folder):
    """Minimal SoundFont 2.01: one preset, one instrument, mono samples."""
    samples = []
    smpl = bytearray()
    for r in regions:
        a, sr = read_wav_mono(os.path.join(folder, r["file"]))
        start = len(smpl) // 2
        smpl += a.tobytes()
        end = start + len(a)
        smpl += b"\x00\x00" * 46
        if r.get("loop"):
            ls, le = start + r["loop"][0], start + r["loop"][1] + 1
        else:
            ls, le = start + 8, end - 8 if end - 8 > start + 8 else end
        samples.append((os.path.splitext(r["file"])[0][:20], start, end, ls, le, sr, r["root"]))

    def chunk(cid, data):
        data = bytes(data)
        pad = b"\x00" if len(data) % 2 else b""
        return cid + struct.pack("<I", len(data)) + data + pad

    def name20(s):
        return s.encode("ascii", "replace")[:19].ljust(20, b"\x00")

    info = chunk(b"ifil", struct.pack("<HH", 2, 1)) + chunk(b"isng", b"EMU8000\x00") + \
        chunk(b"INAM", name.encode("ascii", "replace")[:255] + b"\x00") + chunk(b"ISFT", b"Dragon Sampler\x00")
    sdta = chunk(b"smpl", smpl)

    phdr = struct.pack("<20sHHHIII", name20(name), 0, 0, 0, 0, 0, 0) + struct.pack("<20sHHHIII", name20("EOP"), 0, 0, 1, 0, 0, 0)
    pbag = struct.pack("<HH", 0, 0) + struct.pack("<HH", 1, 0)
    pmod = b"\x00" * 10
    pgen = struct.pack("<HH", 41, 0) + struct.pack("<HH", 0, 0)
    inst = struct.pack("<20sH", name20(name), 0) + struct.pack("<20sH", name20("EOI"), len(regions))
    ibag, igen = b"", b""
    gi = 0
    for i, r in enumerate(regions):
        ibag += struct.pack("<HH", gi, 0)
        gens = [struct.pack("<HBB", 43, r["lo"], r["hi"]), struct.pack("<HBB", 44, r["lovel"], r["hivel"])]
        if r.get("loop"):
            gens.append(struct.pack("<HH", 54, 1))
        gens.append(struct.pack("<HH", 58, r["root"]))
        gens.append(struct.pack("<HH", 53, i))
        igen += b"".join(gens)
        gi += len(gens)
    ibag += struct.pack("<HH", gi, 0)
    igen += struct.pack("<HH", 0, 0)
    imod = b"\x00" * 10
    shdr = b""
    for (nm, s, e, ls, le, sr, root) in samples:
        shdr += struct.pack("<20sIIIIIBbHH", name20(nm), s, e, ls, le, sr, root, 0, 0, 1)
    shdr += struct.pack("<20sIIIIIBbHH", name20("EOS"), 0, 0, 0, 0, 0, 0, 0, 0, 0)
    pdta = b"".join(chunk(c, d) for c, d in [(b"phdr", phdr), (b"pbag", pbag), (b"pmod", pmod), (b"pgen", pgen),
                                             (b"inst", inst), (b"ibag", ibag), (b"imod", imod), (b"igen", igen),
                                             (b"shdr", shdr)])
    body = b"sfbk" + chunk(b"LIST", b"INFO" + info) + chunk(b"LIST", b"sdta" + sdta) + chunk(b"LIST", b"pdta" + pdta)
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", len(body)) + body)


# --------------------------------------------------------------------------- sampling job


class Job:
    def __init__(self, server):
        self.srv = server
        self.state = "idle"
        self.progress = 0.0
        self.message = "Ready"
        self.note = ""
        self.peak_db = -120.0
        self.result = ""
        self.log = []
        self.stop_flag = False
        self.thread = None

    def say(self, msg):
        self.message = msg
        self.log = (self.log + [msg])[-12:]
        print("[dragon] " + msg, flush=True)

    def status(self):
        return {"state": self.state, "progress": round(self.progress, 3), "message": self.message,
                "note": self.note, "peak_db": round(self.peak_db, 1), "result": self.result, "log": self.log}

    def start(self, cfg):
        if self.state == "running":
            raise RuntimeError("already sampling")
        self.stop_flag = False
        self.state, self.progress, self.result = "running", 0.0, ""
        self.thread = threading.Thread(target=self._run, args=(dict(cfg),), daemon=True)
        self.thread.start()

    def _open(self, cfg):
        sim = None
        if self.srv.simulate:
            sim = SimSynth(int(cfg["samplerate"]))
        midi = Midi(cfg["midi_out"], cfg["midi_channel"], sim)
        rec = Recorder(cfg["audio_in"], parse_channels(cfg["input_channels"]), int(cfg["samplerate"]), sim)
        return midi, rec

    def test_note(self, cfg, note=None):
        midi, rec = self._open(cfg)
        try:
            if cfg["program"] >= 0 or cfg["bank_msb"] >= 0:
                midi.program(cfg["program"], cfg["bank_msb"], cfg["bank_lsb"])
                time.sleep(0.3)
            note = int(note if note is not None else (cfg["low_note"] + cfg["high_note"]) // 2)
            vel = int(max(cfg["velocities"]))
            time.sleep(0.2)
            rec.reset()
            midi.send("note_on", note=note, velocity=vel)
            time.sleep(min(1.0, cfg["hold"]))
            midi.send("note_off", note=note, velocity=0)
            time.sleep(0.4)
            x = rec.take()
            peak = float(np.abs(x).max()) if len(x) else 0.0
            db = 20 * math.log10(max(peak, 1e-6))
            self.peak_db = db
            return {"peak_db": round(db, 1), "note": note_name(note), "clipped": peak >= 0.999}
        finally:
            midi.panic()
            rec.close()
            midi.close()

    def _run(self, cfg):
        midi = rec = None
        try:
            sr = int(cfg["samplerate"])
            lo, hi = int(cfg["low_note"]), int(cfg["high_note"])
            step = max(1, int(cfg["step"]))
            notes = list(range(lo, hi + 1, step))
            vels = sorted(set(int(v) for v in cfg["velocities"])) or [100]
            hold, rel = float(cfg["hold"]), float(cfg["release"])
            base = clean_name(cfg["name"]) or self.srv.next_name(cfg)
            folder = os.path.join(self.srv.library, base)
            os.makedirs(folder, exist_ok=True)
            self.result = base
            total = len(notes) * len(vels)
            self.say("Sampling %s: %d notes x %d velocities" % (base, len(notes), len(vels)))
            midi, rec = self._open(cfg)
            if cfg["program"] >= 0 or cfg["bank_msb"] >= 0:
                midi.program(int(cfg["program"]), int(cfg["bank_msb"]), int(cfg["bank_lsb"]))
                time.sleep(0.5)
            # noise floor
            rec.reset()
            time.sleep(0.5)
            floor_peak = float(np.abs(rec.take()).max() or 0)
            thr = max(10 ** (float(cfg["threshold_db"]) / 20), floor_peak * 3)
            self.say("Noise floor %.1f dB, threshold %.1f dB" % (20 * math.log10(max(floor_peak, 1e-6)), 20 * math.log10(thr)))

            takes = []
            done = 0
            silent = 0
            for vi, vel in enumerate(vels):
                for note in notes:
                    if self.stop_flag:
                        raise KeyboardInterrupt
                    self.note = "%s vel %d" % (note_name(note), vel)
                    self.say("Recording " + self.note)
                    rec.reset()
                    time.sleep(0.05)
                    midi.send("note_on", note=note, velocity=vel)
                    time.sleep(hold)
                    midi.send("note_off", note=note, velocity=0)
                    time.sleep(rel)
                    y, peak = trim_take(rec.take(), sr, thr)
                    self.peak_db = 20 * math.log10(max(peak, 1e-6))
                    done += 1
                    self.progress = done / total * 0.95
                    if y is None:
                        silent += 1
                        self.say("No sound on %s - check cables and levels" % note_name(note))
                        if silent >= 3 and not takes:
                            raise RuntimeError("No audio from the synth. Check the MIDI channel, cables and input channels.")
                        continue
                    takes.append({"note": note, "vel": vel, "vi": vi, "audio": y})
                    time.sleep(0.1)

            if not takes:
                raise RuntimeError("nothing was recorded")
            self.say("Processing %d samples" % len(takes))
            if cfg["normalize"]:
                peak = max(float(np.abs(t["audio"]).max()) for t in takes)
                g = 0.89 / max(peak, 1e-6)
                for t in takes:
                    t["audio"] *= g

            regions = []
            for t in takes:
                note, vi = t["note"], t["vi"]
                y = t["audio"]
                loop = None
                if cfg["loop"]:
                    loop = find_loop(y, sr, hold)
                    if loop:
                        y = y[:loop[1] + 2]
                fname = "%s_%s_v%03d.wav" % (base, note_name(note).replace("#", "s").replace("-", ""), t["vel"])
                write_wav(os.path.join(folder, fname), y, sr)
                # key range: centred around each sampled note
                same = sorted(x["note"] for x in takes if x["vi"] == vi)
                i = same.index(note)
                klo = 0 if i == 0 else (same[i - 1] + note) // 2 + 1
                khi = 127 if i == len(same) - 1 else (note + same[i + 1]) // 2
                vlo = 1 if vi == 0 else vels[vi - 1] + 1
                vhi = 127 if vi == len(vels) - 1 else vels[vi]
                regions.append({"file": fname, "lo": klo, "hi": khi, "root": note, "lovel": vlo, "hivel": vhi, "loop": loop})

            info = {"synth": midi.name, "audio": rec.name, "channel": cfg["midi_channel"],
                    "program": cfg["program"] + 1 if cfg["program"] >= 0 else "current",
                    "recorded": time.strftime("%Y-%m-%d %H:%M")}
            write_sfz(os.path.join(folder, base + ".sfz"), base, regions, info)
            if cfg["write_sf2"]:
                write_sf2(os.path.join(folder, base + ".sf2"), base, regions, folder)
            self.progress = 1.0
            self.state = "done"
            self.say("Finished %s: %d samples" % (base, len(regions)))
        except KeyboardInterrupt:
            self.state = "stopped"
            self.say("Stopped")
        except Exception as e:  # noqa
            traceback.print_exc()
            self.state = "error"
            self.say("Error: %s" % e)
        finally:
            if midi:
                midi.panic()
                midi.close()
            if rec:
                rec.close()


# --------------------------------------------------------------------------- server


class Server:
    def __init__(self, library, port, simulate):
        self.library = os.path.abspath(library)
        os.makedirs(self.library, exist_ok=True)
        self.port = port
        self.simulate = simulate
        self.cfg = dict(DEFAULTS)
        if simulate:
            self.cfg["hold"], self.cfg["release"] = 0.6, 0.3
        self.job = Job(self)

    def next_name(self, cfg):
        stem = clean_name(cfg.get("midi_out", "").split(":")[0].split(" ")[0]) or "Synth"
        if self.simulate:
            stem = "SimSynth"
        if cfg.get("program", -1) >= 0:
            stem += "_P%03d" % (cfg["program"] + 1)
        i = 1
        while os.path.exists(os.path.join(self.library, "%s_%02d" % (stem, i))):
            i += 1
        return "%s_%02d" % (stem, i)

    def info(self):
        if self.simulate:
            midi = ["Simulated synth"]
            audio = [{"id": 0, "name": "Simulated input", "channels": 2}]
        else:
            midi, audio = list_midi_outputs(), list_audio_inputs()
        return {"app": "Dragon Sampler", "version": VERSION, "host": socket.gethostname(),
                "midi_outputs": midi, "audio_inputs": audio, "config": self.cfg}

    def set_config(self, data):
        for k, v in data.items():
            if k not in DEFAULTS:
                continue
            d = DEFAULTS[k]
            if isinstance(d, bool):
                v = bool(v)
            elif isinstance(d, int):
                v = int(v)
            elif isinstance(d, float):
                v = float(v)
            elif isinstance(d, list):
                v = [int(x) for x in v][:8] or [100]
            else:
                v = str(v)
            self.cfg[k] = v
        lo, hi = sorted((max(0, min(127, self.cfg["low_note"])), max(0, min(127, self.cfg["high_note"]))))
        self.cfg["low_note"], self.cfg["high_note"] = lo, hi

    def library_items(self):
        items = []
        for entry in sorted(os.listdir(self.library)):
            full = os.path.join(self.library, entry)
            if entry.startswith("."):
                continue
            if os.path.isdir(full):
                files = []
                for root, _, names in os.walk(full):
                    for n in sorted(names):
                        if n.startswith("."):
                            continue
                        rel = os.path.relpath(os.path.join(root, n), self.library).replace(os.sep, "/")
                        files.append(rel)
                if any(f.lower().endswith((".sfz", ".sf2")) for f in files):
                    size = sum(os.path.getsize(os.path.join(self.library, f)) for f in files)
                    # an SFZ needs its WAVs; an SF2 alone is enough, so leave it out when there is an SFZ
                    items.append({"name": entry, "files": files, "bytes": size})
            elif entry.lower().endswith((".sf2", ".sfz", ".wav", ".ogg", ".flac")):
                items.append({"name": entry, "files": [entry], "bytes": os.path.getsize(full)})
        return items


def make_handler(srv):
    class H(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, fmt, *args):
            pass

        def _json(self, obj, code=200):
            body = json.dumps(obj).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def _body(self):
            n = int(self.headers.get("Content-Length") or 0)
            if n <= 0:
                return {}
            try:
                return json.loads(self.rfile.read(n).decode("utf-8"))
            except Exception:
                return {}

        def do_GET(self):
            path = unquote(urlparse(self.path).path)
            if path == "/api/info":
                return self._json(srv.info())
            if path == "/api/status":
                return self._json(srv.job.status())
            if path == "/api/library":
                return self._json({"items": srv.library_items()})
            if path.startswith("/files/"):
                rel = path[len("/files/"):]
                full = os.path.abspath(os.path.join(srv.library, rel))
                if not full.startswith(srv.library + os.sep) or not os.path.isfile(full):
                    return self._json({"error": "not found"}, 404)
                size = os.path.getsize(full)
                self.send_response(200)
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header("Content-Length", str(size))
                self.end_headers()
                with open(full, "rb") as f:
                    while True:
                        b = f.read(65536)
                        if not b:
                            break
                        self.wfile.write(b)
                return
            if path == "/":
                return self._json({"app": "Dragon Sampler", "version": VERSION})
            return self._json({"error": "not found"}, 404)

        def do_POST(self):
            path = urlparse(self.path).path
            data = self._body()
            try:
                if path == "/api/config":
                    srv.set_config(data)
                    return self._json({"ok": True, "config": srv.cfg})
                if path == "/api/start":
                    srv.set_config(data)
                    srv.job.start(srv.cfg)
                    return self._json({"ok": True})
                if path == "/api/stop":
                    srv.job.stop_flag = True
                    return self._json({"ok": True})
                if path == "/api/test":
                    srv.set_config(data)
                    if srv.job.state == "running":
                        return self._json({"ok": False, "error": "busy sampling"})
                    r = srv.job.test_note(srv.cfg, data.get("note"))
                    r["ok"] = True
                    return self._json(r)
            except Exception as e:  # noqa
                return self._json({"ok": False, "error": str(e)})
            return self._json({"error": "not found"}, 404)

    return H


def local_ips():
    ips = set()
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("10.255.255.255", 1))
        ips.add(s.getsockname()[0])
        s.close()
    except Exception:
        pass
    return sorted(ips) or ["127.0.0.1"]


def beacon(port, stop):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    msg = ("DRAGONSAMPLER %s %d %s" % (VERSION, port, socket.gethostname())).encode()
    while not stop.is_set():
        for addr in ("255.255.255.255", "<broadcast>"):
            try:
                s.sendto(msg, (addr, BEACON_PORT))
                break
            except Exception:
                continue
        stop.wait(1.0)


def serve(args):
    srv = Server(args.library, args.port, args.simulate)
    httpd = ThreadingHTTPServer(("0.0.0.0", args.port), make_handler(srv))
    stop = threading.Event()
    threading.Thread(target=beacon, args=(args.port, stop), daemon=True).start()
    print("Dragon Sampler %s%s" % (VERSION, "  (SIMULATED SYNTH)" if args.simulate else ""))
    print("Library: %s" % srv.library)
    for ip in local_ips():
        print("Listening on http://%s:%d  - on the Brick open the SAMPLER screen" % (ip, args.port))
    if not args.simulate:
        print("MIDI outputs : %s" % (", ".join(list_midi_outputs()) or "none found (pip install mido python-rtmidi)"))
        print("Audio inputs : %s" % (", ".join("%d: %s" % (d["id"], d["name"]) for d in list_audio_inputs()) or "none found (pip install sounddevice)"))
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        stop.set()
        httpd.server_close()


def cli_sample(args):
    srv = Server(args.library, 0, args.simulate)
    cfg = dict(srv.cfg)
    cfg.update({
        "name": args.name or "", "midi_out": args.midi or "", "midi_channel": args.channel,
        "audio_in": args.audio or "", "input_channels": args.inputs, "samplerate": args.rate,
        "low_note": parse_note(args.low), "high_note": parse_note(args.high), "step": args.step,
        "velocities": [int(v) for v in args.vel.split(",")], "hold": args.hold, "release": args.release,
        "program": args.program - 1 if args.program > 0 else -1, "loop": args.loop, "write_sf2": not args.no_sf2,
    })
    srv.job.start(cfg)
    last = ""
    while srv.job.state == "running":
        if srv.job.message != last:
            last = srv.job.message
        time.sleep(0.2)
    print("Result:", srv.job.state, os.path.join(srv.library, srv.job.result))
    return 0 if srv.job.state == "done" else 1


def main():
    ap = argparse.ArgumentParser(description="Dragon Sampler - autosampler for Dragon Synth")
    ap.add_argument("--list", action="store_true", help="list MIDI outputs and audio inputs")
    ap.add_argument("--port", type=int, default=HTTP_PORT)
    ap.add_argument("--library", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "DragonLibrary"),
                    help="folder for finished instruments (also offered to the Brick for download)")
    ap.add_argument("--simulate", action="store_true", help="use a built-in fake synth instead of hardware")
    sub = ap.add_subparsers(dest="cmd")
    s = sub.add_parser("sample", help="sample without the Brick")
    s.add_argument("--name")
    s.add_argument("--midi", help="MIDI output name (part of it is enough)")
    s.add_argument("--channel", type=int, default=1)
    s.add_argument("--audio", help="audio input name or number")
    s.add_argument("--inputs", default="1-2", help="input channels: 1-2, 3-4 or a single one like 1")
    s.add_argument("--rate", type=int, default=44100)
    s.add_argument("--from", dest="low", default="C2")
    s.add_argument("--to", dest="high", default="C7")
    s.add_argument("--step", type=int, default=3, help="semitones between samples")
    s.add_argument("--vel", default="100", help="velocity layers, e.g. 40,80,127")
    s.add_argument("--hold", type=float, default=2.0)
    s.add_argument("--release", type=float, default=1.5)
    s.add_argument("--program", type=int, default=0, help="program change 1-128 before sampling (0 = don't send)")
    s.add_argument("--loop", action="store_true", help="find sustain loops")
    s.add_argument("--no-sf2", action="store_true")
    args = ap.parse_args()

    if args.list:
        print("MIDI outputs:")
        for n in list_midi_outputs():
            print("   ", n)
        print("Audio inputs:")
        for d in list_audio_inputs():
            print("    %d: %s (%d ch)" % (d["id"], d["name"], d["channels"]))
        return 0
    if args.cmd == "sample":
        return cli_sample(args)
    serve(args)
    return 0


if __name__ == "__main__":
    sys.exit(main())
