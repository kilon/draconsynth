#!/usr/bin/env python3
"""Tests for companion/dragon_sampler.py (no MIDI or audio hardware needed).

Usage: python3 tests/test_companion.py FIXTURE_DIR
Writes WAV + SFZ + SF2 fixtures into FIXTURE_DIR/samples so the Lua tests can load them.
"""
import json
import os
import socket
import subprocess
import sys
import time
import urllib.request

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "companion"))
import dragon_sampler as ds  # noqa: E402

failures = 0


def check(name, cond, detail=""):
    global failures
    if cond:
        print("  ok   " + name)
    else:
        failures += 1
        print("  FAIL " + name + ("  (" + str(detail) + ")" if detail else ""))


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "tests", "_fixtures")
    folder = os.path.join(out, "samples", "TestPad")
    os.makedirs(folder, exist_ok=True)

    print("companion: notes")
    check("note_name(60)", ds.note_name(60).replace("-", "").startswith("C"), ds.note_name(60))
    check("parse_note round trip", all(ds.parse_note(ds.note_name(n)) == n for n in range(24, 108)))
    check("parse_channels 1-2", list(ds.parse_channels("1-2")) == [0, 1], ds.parse_channels("1-2"))

    print("companion: take processing")
    sr, hold = 22050, 1.0
    t = np.arange(int(sr * 1.6)) / sr
    tone = 0.5 * np.sin(2 * np.pi * 220 * t)
    tone[t > hold] *= np.exp(-(t[t > hold] - hold) * 8)
    take = np.concatenate([np.zeros(sr // 4), tone, np.zeros(sr // 4)])
    y = np.stack([take, take], axis=1).astype(np.float32)
    trimmed, peak = ds.trim_take(y, sr, 0.01)
    check("trim removes silence", trimmed is not None and sr < len(trimmed) < len(y) and 0.4 < peak < 0.6,
          (None if trimmed is None else len(trimmed), peak))
    loop = ds.find_loop(trimmed, sr, hold)
    check("find_loop finds a loop", loop is not None and loop[1] > loop[0], loop)

    regions = []
    for i, root in enumerate((48, 60, 72)):
        f = "TestPad_%d.wav" % root
        k = 2 ** ((root - 60) / 12)
        tt = np.arange(int(sr * 0.5)) / sr
        w = (0.4 * np.sin(2 * np.pi * 261.63 * k * tt)).astype(np.float32)
        ds.write_wav(os.path.join(folder, f), np.stack([w, w], axis=1), sr)
        lo, hi = (0, 54) if i == 0 else ((55, 66) if i == 1 else (67, 127))
        regions.append({"file": f, "lo": lo, "hi": hi, "root": root, "lovel": 0, "hivel": 127,
                        "loop": (1000, 9000)})
    a, rate = ds.read_wav_mono(os.path.join(folder, regions[0]["file"]))
    check("wav round trip", rate == sr and len(a) == int(sr * 0.5), (rate, len(a)))

    ds.write_sfz(os.path.join(folder, "TestPad.sfz"), "TestPad", regions, {"test": "yes"})
    ds.write_sf2(os.path.join(out, "samples", "TestPad.sf2"), "TestPad", regions, folder)
    with open(os.path.join(out, "samples", "TestPad.sf2"), "rb") as fh:
        head = fh.read(12)
    check("sf2 header", head[:4] == b"RIFF" and head[8:12] == b"sfbk", head)

    print("companion: HTTP server (--simulate)")
    port = free_port()
    lib = os.path.join(out, "library")
    os.makedirs(lib, exist_ok=True)
    proc = subprocess.Popen([sys.executable, os.path.join(ROOT, "companion", "dragon_sampler.py"),
                             "--simulate", "--port", str(port), "--library", lib],
                            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    try:
        info = None
        for _ in range(50):
            try:
                with urllib.request.urlopen("http://127.0.0.1:%d/api/info" % port, timeout=1) as r:
                    info = json.loads(r.read())
                break
            except OSError:
                time.sleep(0.1)
        check("/api/info answers", isinstance(info, dict), info)
        for path in ("/api/status", "/api/library"):
            try:
                with urllib.request.urlopen("http://127.0.0.1:%d%s" % (port, path), timeout=2) as r:
                    ok = r.status == 200 and json.loads(r.read()) is not None
            except Exception as e:  # noqa: BLE001
                ok = e
            check(path + " answers", ok is True, ok)
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()

    print("companion: %s" % ("all passed" if failures == 0 else "%d FAILED" % failures))
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
