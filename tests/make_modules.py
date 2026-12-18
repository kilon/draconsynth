#!/usr/bin/env python3
"""Write small test modules (MOD, S3M, XM, IT) for the importer tests.

usage: make_modules.py OUTDIR

Every module plays the same idea: a C-4 on channel 1 row 0 with instrument 1, an E-4 on row 4 with a volume,
a note off on row 8, and a few effects. The checks in tests/run.lua know these values.
"""
import math
import struct
import sys
from pathlib import Path


def saw8(n):
    return bytes(((i * 256 // 32) % 256 - 128) & 0xFF for i in range(n))      # signed 8-bit ramp, period 32


def sine16(n):
    return b"".join(struct.pack("<h", int(20000 * math.sin(2 * math.pi * i / 64))) for i in range(n))


# ------------------------------------------------------------------ MOD (ProTracker M.K., 4 channels)

PERIODS = {48: 428, 52: 340, 60: 214}      # C-4, E-4, C-5 in DraconSynth numbering (ProTracker C-2, E-2, C-3)


def make_mod():
    out = bytearray(b"modtest".ljust(20, b"\0"))
    smp = saw8(64)
    for i in range(31):
        if i == 0:
            out += b"saw".ljust(22, b"\0") + struct.pack(">H", len(smp) // 2) + bytes([0, 48]) + struct.pack(">HH", 0, 32)
        else:
            out += b"".ljust(22, b"\0") + struct.pack(">H", 0) + bytes([0, 0]) + struct.pack(">HH", 0, 1)
    out += bytes([2, 127]) + bytes([0, 1] + [0] * 126) + b"M.K."
    for p in range(2):
        for r in range(64):
            for c in range(4):
                ins, period, eff, prm = 0, 0, 0, 0
                if p == 0 and c == 0:
                    if r == 0: ins, period, eff, prm = 1, PERIODS[48], 0xF, 5          # speed 5
                    if r == 4: ins, period, eff, prm = 1, PERIODS[52], 0xC, 40         # set volume 40
                    if r == 8: eff, prm = 0xA, 0x02                                     # volume slide down 2
                    if r == 12: eff, prm = 0xE, 0xC3                                    # note cut at tick 3
                    if r == 16: eff, prm = 0xB, 1                                       # jump to order 1
                if p == 1 and c == 3 and r == 0:
                    ins, period, eff, prm = 1, PERIODS[60], 0x0, 0x37                  # arpeggio
                out += bytes([(ins & 0xF0) | (period >> 8), period & 0xFF, ((ins & 0xF) << 4) | eff, prm])
    out += smp
    return bytes(out)


# ------------------------------------------------------------------ S3M

def make_s3m():
    ordnum, insnum, patnum = 2, 1, 1
    hdr = bytearray(b"s3mtest".ljust(28, b"\0") + bytes([0x1A, 16, 0, 0]))
    hdr += struct.pack("<HHHHHH", ordnum, insnum, patnum, 0, 0x1320, 2)        # ffi 2 = unsigned samples
    hdr += b"SCRM" + bytes([64, 4, 140, 0xB0, 16, 0]) + bytes(8) + struct.pack("<H", 0)
    chans = [0, 8, 1, 9] + [255] * 28
    hdr += bytes(chans)
    assert len(hdr) == 96
    hdr += bytes([0, 255])                        # order: pattern 0, end
    # layout: header, parapointers, then instrument at 0x80*?, pattern, sample
    pp_pos = len(hdr)
    ins_pos = 0x100
    pat_pos = 0x200
    smp_pos = 0x400
    hdr += struct.pack("<H", ins_pos // 16) + struct.pack("<H", pat_pos // 16)
    data = bytearray(hdr.ljust(ins_pos, b"\0"))
    smp = bytes((b + 128) & 0xFF for b in saw8(64))   # unsigned
    ins = bytearray([1]) + b"SAW.RAW".ljust(12, b"\0") + bytes([0]) + struct.pack("<H", smp_pos // 16)
    ins += struct.pack("<III", len(smp), 0, 64) + bytes([50, 0, 0, 1]) + struct.pack("<I", 16726) + bytes(12)
    ins += b"s3m saw".ljust(28, b"\0") + b"SCRS"
    data += ins
    data = bytearray(data.ljust(pat_pos, b"\0"))
    pat = bytearray()
    for r in range(64):
        if r == 0:
            pat += bytes([0x20 | 0x80 | 0, 0x40, 1, 1, 6])          # ch0: C-4 ins 1, A06 (speed 6)
            pat += bytes([0x40 | 1, 33])                             # ch1: volume 33
        if r == 4:
            pat += bytes([0x20 | 0x40 | 0, 0x44, 1, 20])            # E-4, vol 20
        if r == 8:
            pat += bytes([0x20 | 0, 254, 0])                         # note cut ^^
        if r == 9:
            pat += bytes([0x80 | 0, 19, 0xD3])                       # S D3 = note delay 3
        if r == 10:
            pat += bytes([0x80 | 0, 24, 0x40])                       # X 40 = pan centre-ish
        pat += bytes([0])
    data += struct.pack("<H", len(pat) + 2) + pat
    data = bytearray(data.ljust(smp_pos, b"\0"))
    data += smp
    return bytes(data)


# ------------------------------------------------------------------ XM

def xm_pattern(rows, chans, cells):
    body = bytearray()
    for r in range(rows):
        for c in range(chans):
            cell = cells.get((r, c))
            if not cell:
                body += bytes([0x80])
            else:
                note, ins, vol, eff, prm = cell
                body += bytes([note, ins, vol, eff, prm])
    return struct.pack("<IBHH", 9, 0, rows, len(body)) + body


def make_xm():
    chans = 4
    hdr = bytearray(b"Extended Module: " + b"xmtest".ljust(20, b"\0") + bytes([0x1A]) + b"DraconSynth test".ljust(20, b"\0"))
    hdr += struct.pack("<H", 0x0104)
    hdr += struct.pack("<IHHHHHHHH", 276, 2, 0, chans, 2, 1, 1, 4, 150)
    orders = bytes([0, 1]).ljust(256, b"\0")
    hdr += orders
    cells0 = {
        (0, 0): (49, 1, 0x10 + 48, 0, 0),        # C-4, vol 48
        (4, 0): (53, 1, 0, 0x0C, 30),            # E-4, C30
        (8, 0): (97, 0, 0, 0, 0),                # key off
        (12, 0): (73, 1, 0, 0x01, 0x10),         # C-6 (keymap: upper sample), porta up 10
        (16, 1): (0, 0, 0xC0 + 15, 0, 0),        # volume column pan -> X
        (20, 0): (0, 0, 0, 0x0F, 140),           # tempo 140
    }
    pat0 = xm_pattern(32, chans, cells0)
    pat1 = xm_pattern(200, chans, {(150, 2): (61, 1, 0, 0, 0)})      # 200 rows: split into 128 + 72
    data = bytearray(hdr) + pat0 + pat1
    # instrument: 2 samples, keymap: notes 0-59 -> sample 0, 60-95 -> sample 1
    keymap = bytes([0] * 60 + [1] * 36)
    env = bytearray()
    pts = [(0, 0), (10, 64), (30, 32), (60, 0)]
    for x, y in pts:
        env += struct.pack("<HH", x, y)
    env = env.ljust(48, b"\0")
    ins = bytearray(b"layered".ljust(22, b"\0")) + bytes([0]) + struct.pack("<H", 2) + struct.pack("<I", 40)
    ins += keymap + env + bytes(48) + bytes([len(pts), 0, 2, 0, 0, 0, 0, 0, 3, 0]) + bytes([0, 0, 0, 0])
    ins += struct.pack("<H", 256) + bytes(22)
    ins_hdr = struct.pack("<I", 4 + len(ins)) + ins
    s1 = saw8(64)
    s1d = bytearray()
    prev = 0
    for b in s1:
        v = b - 256 if b >= 128 else b
        s1d.append((v - prev) & 0xFF)
        prev = v
    s2 = sine16(64)
    s2d = bytearray()
    prev = 0
    for i in range(64):
        v = struct.unpack_from("<h", s2, i * 2)[0]
        s2d += struct.pack("<H", (v - prev) & 0xFFFF)
        prev = v
    sh1 = struct.pack("<III", len(s1d), 16, 32) + bytes([64, 0, 2, 128, 0, 0]) + b"low saw".ljust(22, b"\0")    # ping-pong
    sh2 = struct.pack("<III", len(s2d), 0, 128) + bytes([32, 0, 0x11, 200, 12, 0]) + b"high sine".ljust(22, b"\0")  # 16-bit fwd, rel +12
    data += ins_hdr + sh1 + sh2 + s1d + s2d
    return bytes(data)


# ------------------------------------------------------------------ IT (20 channels, compressed samples)

class Bits:
    def __init__(self):
        self.out = bytearray()
        self.acc = 0
        self.n = 0

    def put(self, v, w):
        self.acc |= (v & ((1 << w) - 1)) << self.n
        self.n += w
        while self.n >= 8:
            self.out.append(self.acc & 0xFF)
            self.acc >>= 8
            self.n -= 8

    def done(self):
        if self.n:
            self.out.append(self.acc & 0xFF)
        return bytes(self.out)


def it_compress8(samples):
    """IT214 at the starting width 9 only (every delta fits in 8 bits)"""
    b = Bits()
    prev = 0
    for v in samples:
        b.put((v - prev) & 0xFF, 9)
        prev = v
    blk = b.done()
    return struct.pack("<H", len(blk)) + blk


def it_compress16(samples):
    """IT215 (delta of deltas) at the starting width 17"""
    b = Bits()
    prev, prevd = 0, 0
    for v in samples:
        d = v - prev
        b.put((d - prevd) & 0xFFFF, 17)
        prev, prevd = v, d
    blk = b.done()
    return struct.pack("<H", len(blk)) + blk


def _fits(d, w, bits):
    """can delta d be sent at width w without hitting a width-change code?"""
    full = 1 << bits
    maxw = bits + 1
    if w >= maxw:
        return True
    if w >= bits:                      # 8 bits for 8-bit samples (16 for 16-bit): any value, except the method-2 codes
        u = d & (full - 1)
    else:
        if not (-(1 << (w - 1)) <= d < (1 << (w - 1))):
            return False
        u = d & ((1 << w) - 1)
    if w < 7:
        return u != (1 << (w - 1))
    border = ((full - 1) >> (maxw - w)) - (4 if bits == 8 else 8)
    return not (border < u <= border + (8 if bits == 8 else 16))


def it_compress_widths(samples, bits, it215):
    """IT214/IT215 with width changes (methods 1, 2 and 3), one block"""
    b = Bits()
    maxw = bits + 1
    w = maxw
    prev = prevd = 0
    for v in samples:
        d = v - prev
        val = d - prevd if it215 else d
        prev, prevd = v, d
        val = ((val + (1 << (bits - 1))) % (1 << bits)) - (1 << (bits - 1))      # wrap like the decoder
        nw = next(k for k in range(1, maxw + 1) if _fits(val, k, bits))
        if nw != w:
            code = nw if nw < w else nw - 1
            if w < 7:
                b.put(1 << (w - 1), w)
                b.put(code - 1, 3 if bits == 8 else 4)
            elif w < maxw:
                border = (((1 << bits) - 1) >> (maxw - w)) - (4 if bits == 8 else 8)
                b.put(border + code, w)
            else:
                b.put((1 << bits) | (nw - 1), w)
            w = nw
        b.put(val & ((1 << bits) - 1) if w == maxw else val, w)     # top width: the escape bit stays clear
    blk = b.done()
    return struct.pack("<H", len(blk)) + blk


def noise(n, amp, seed):
    """smooth parts, jumps and noise: every width gets used"""
    out, x, r = [], 0, seed
    for i in range(n):
        r = (r * 1103515245 + 12345) & 0x7FFFFFFF
        phase = (i // 300) % 3
        step = (r % 7) - 3 if phase == 0 else ((r % 61) - 30 if phase == 1 else (r % (2 * amp)) - amp)
        x = max(-amp, min(amp - 1, x + step if phase < 2 else step))
        out.append(x)
    return out


def it_pattern(rows, cells):
    body = bytearray()
    for r in range(rows):
        for (rr, ch), (note, ins, vol, cmd, prm) in sorted(cells.items()):
            if rr != r:
                continue
            mask = 0
            if note is not None: mask |= 1
            if ins: mask |= 2
            if vol is not None: mask |= 4
            if cmd: mask |= 8
            body.append((ch + 1) | 0x80)
            body.append(mask)
            if note is not None: body.append(note)
            if ins: body.append(ins)
            if vol is not None: body.append(vol)
            if cmd: body += bytes([cmd, prm])
        body.append(0)
    return struct.pack("<HH", len(body), rows) + bytes(4) + body


def make_it():
    ordnum, insnum, smpnum, patnum = 2, 1, 2, 1
    hdr = bytearray(b"IMPM" + b"ittest".ljust(26, b"\0") + bytes([4, 16]))
    hdr += struct.pack("<HHHHHHHH", ordnum, insnum, smpnum, patnum, 0x0214, 0x0214, 0x0D, 0)   # stereo, instruments, linear
    hdr += bytes([128, 48, 6, 130, 128, 0]) + struct.pack("<HI", 0, 0) + bytes(4)
    hdr += bytes([32] * 64) + bytes([64] * 64)
    hdr += bytes([0, 255])
    base = len(hdr) + 4 * (insnum + smpnum + patnum)
    ins_pos = (base + 15) // 16 * 16
    smp1_pos = ins_pos + 554
    smp2_pos = smp1_pos + 80
    pat_pos = smp2_pos + 80
    data1_pos = pat_pos + 2048
    hdr += struct.pack("<I", ins_pos) + struct.pack("<II", smp1_pos, smp2_pos) + struct.pack("<I", pat_pos)
    data = bytearray(hdr.ljust(ins_pos, b"\0"))
    # instrument: notes 0-71 -> sample 1, 72-119 -> sample 2 played an octave lower (transpose -12)
    ins = bytearray(b"IMPI" + b"".ljust(12, b"\0") + bytes([0, 0, 0, 0]) + struct.pack("<H", 512))
    ins += bytes([0, 0, 128, 32, 0, 0]) + struct.pack("<H", 0x0214) + bytes([2, 0])
    ins += b"it layered".ljust(26, b"\0") + bytes(6)
    assert len(ins) == 64
    for k in range(120):
        if k < 72: ins += bytes([k, 1])
        else: ins += bytes([k - 12, 2])
    # volume envelope: on, 3 nodes, sustain at node 1
    env = bytearray([0x05, 3, 0, 0, 1, 1])
    for y, t in [(64, 0), (40, 20), (0, 40)]:
        env += bytes([y]) + struct.pack("<H", t)
    env = env.ljust(82, b"\0")
    ins += env
    data += ins.ljust(554, b"\0")
    s1 = [((i * 256 // 32) % 256) - 128 for i in range(64)]
    s2 = [int(20000 * math.sin(2 * math.pi * i / 64)) for i in range(64)]
    c1 = it_compress8(s1)
    c2 = it_compress16(s2)
    data1, data2 = data1_pos, data1_pos + len(c1)

    def imps(name, flags, cvt, length, ptr, c5, lb=0, le=0):
        h = bytearray(b"IMPS" + b"".ljust(12, b"\0") + bytes([0, 64, flags, 50]) + name.ljust(26, b"\0") + bytes([cvt, 0]))
        h += struct.pack("<IIIIIII", length, lb, le, c5, 0, 0, ptr) + bytes(4)
        return h.ljust(80, b"\0")

    data += imps(b"it saw", 0x01 | 0x08 | 0x10, 0x01, 64, data1, 8363, 0, 64)          # 8-bit compressed, loop
    data += imps(b"it sine", 0x01 | 0x02 | 0x08, 0x01 | 0x04, 64, data2, 16726)         # 16-bit IT215
    cells = {
        (0, 0): (60, 1, 64, 1, 4),          # C-5 (DraconSynth C-4), A04
        (2, 0): (84, 1, None, 0, 0),        # C-7: upper zone (sample 2)
        (4, 0): (255, 0, None, 0, 0),       # note off
        (6, 0): (None, 0, None, 3, 0x10),   # C10: break to row 16 (IT: hex)
        (0, 18): (64, 1, None, 0, 0),       # a note on channel 19
        (1, 19): (65, 1, None, 0, 0),
    }
    for c in range(2, 18):
        cells[(8, c)] = (62, 1, 32, 0, 0)    # channels 3-18 busy
    pat = it_pattern(32, cells)
    data += pat
    data = bytearray(data.ljust(data1_pos, b"\0"))
    data += c1 + c2
    return bytes(data)


def make_it_widths():
    """an IT with two 3000-frame samples compressed with width changes: 8-bit IT214 and 16-bit IT215"""
    s8, s16 = noise(3000, 128, 7), noise(3000, 32768, 11)
    c8, c16 = it_compress_widths(s8, 8, False), it_compress_widths(s16, 16, True)
    hdr = bytearray(b"IMPM" + b"widths".ljust(26, b"\0") + bytes([4, 16]))
    hdr += struct.pack("<HHHHHHHH", 2, 0, 2, 1, 0x0214, 0x0214, 0x09, 0)
    hdr += bytes([128, 48, 6, 125, 128, 0]) + struct.pack("<HI", 0, 0) + bytes(4)
    hdr += bytes([32] * 64) + bytes([64] * 64) + bytes([0, 255])
    base = len(hdr) + 4 * 3
    smp1 = (base + 15) // 16 * 16
    smp2, pat = smp1 + 80, smp1 + 160
    d1 = pat + 256
    d2 = d1 + len(c8)
    hdr += struct.pack("<III", smp1, smp2, pat)
    data = bytearray(hdr.ljust(smp1, b"\0"))

    def imps(name, flags, cvt, ptr):
        h = bytearray(b"IMPS" + bytes(12) + bytes([0, 64, flags, 64]) + name.ljust(26, b"\0") + bytes([cvt, 0]))
        return (h + struct.pack("<IIIIIII", 3000, 0, 0, 8363, 0, 0, ptr) + bytes(4)).ljust(80, b"\0")

    data += imps(b"w8", 0x01 | 0x08, 0x01, d1) + imps(b"w16", 0x01 | 0x02 | 0x08, 0x05, d2)
    data += it_pattern(4, {(0, 0): (60, 1, None, 0, 0), (1, 1): (60, 2, None, 0, 0)})
    data = bytearray(data.ljust(d1, b"\0")) + c8 + c16
    want = "\n".join(" ".join(str(v) for v in arr) for arr in (s8, s16))
    return bytes(data), want


def main():
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    (out / "test.mod").write_bytes(make_mod())
    (out / "test.s3m").write_bytes(make_s3m())
    (out / "test.xm").write_bytes(make_xm())
    (out / "test.it").write_bytes(make_it())
    data, want = make_it_widths()
    (out / "widths.it").write_bytes(data)
    (out.parent / "widths.txt").write_text(want)


if __name__ == "__main__":
    main()
