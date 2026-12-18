#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""XA-ADPCM reference model for ps1_cdrom (Gate 8), from psx-spx "CDROM File Formats".

Usage:
  ps1_xa_ref.py --selftest        check the two formulations below against each other
  ps1_xa_ref.py --check LOG       check ps1_cdrom_tb's log of the drive's XA decoder
  ps1_xa_ref.py --sv              print the coefficient table as ps1_cdrom.sv holds it

A sector's 900h bytes of sound (from byte 24 of the raw sector) are 18 portions of 128
bytes: 16 bytes of block headers (bytes 4-11 the eight headers; 0-3 and 12-15 copies),
then 28 little-endian words. Coding info (subheader byte 3): bit 0 stereo, bit 2 18900 Hz,
bit 4 8-bit samples (the other bits, and emphasis, are not modelled).
  4-bit: eight blocks; block b's header is byte 4 + b, its samples nibble b of each word.
  8-bit: four blocks; header 4 + b, samples byte b of each word.
  Mono plays the blocks in order (28 samples each); stereo pairs them, the even block left
  and the odd one right.
  A sample is the nibble (byte) at the top of 16 bits, shifted right (arithmetic) by the
  header's low nibble (13-15 act as 9), plus (old * f0 + older * f1 + 32) >> 6 with the
  filter (header bits 5:4) from (0, 60, 115, 98) and (0, 0, -52, -55), clamped to 16 bits.
  old and older are kept for left (mono's too) and right, from sector to sector.
  VERIFY: psx-spx divides by 64; this floors (>> 6). DuckStation shifts each product by 6
  and adds no 32.

Resampling to 44100 Hz through a ring of the last 32 samples a channel (mono writes only
the left ring and plays it on both sides):
  37800 Hz (psx-spx): each 6 samples in give 7 out, sample by sample through ZIGZAG[0..6]:
      out = clamp((sum over m of ring[p - 1 - m] * ZIGZAG[t][m]) >> 15)
  with p the place of the next sample (psx-spx sums each product / 8000h: VERIFY).
  18900 Hz (psx-spx has no algorithm; VERIFY): a phase s steps by 3 an output; at 7 or
  more it drops by 7 and a sample comes in. Each phase has 25 taps, and they are psx-spx's
  own tables read backwards from an offset: tap age a (1-25; the newest sample, age 0, is
  not used) takes ZIGZAG[j][25 - a + o], (j, o) = MAP189[s]. Another emulator's 18900 Hz
  taps (from Mednafen) are exactly these, except phase 5's age 2, -2 there and -1 here.

The drive works the other way round, one output at a time on the 44100 Hz tick (Engine
below, as ps1_cdrom.sv): the output asks for its samples (six at phase 0 of 37800 Hz, one
at phase 7-9 of 18900 Hz) and gets them from the sector playing, the next one if that one
is used up, or else waits (silence). A sector holds whole groups (4032, 2016 or 1008
frames), so a group never spans two. Mixed rates keep two phases, one each.
"""
import argparse
import sys

# psx-spx's Table1-Table7, index 1-29 as m = 0-28
ZIGZAG = [
    [0, 0, 0, 0, 0, -0x0002, 0x000A, -0x0022, 0x0041, -0x0054, 0x0034, 0x0009, -0x010A,
     0x0400, -0x0A78, 0x234C, 0x6794, -0x1780, 0x0BCD, -0x0623, 0x0350, -0x016D, 0x006B,
     0x000A, -0x0010, 0x0011, -0x0008, 0x0003, -0x0001],
    [0, 0, 0, -0x0002, 0, 0x0003, -0x0013, 0x003C, -0x004B, 0x00A2, -0x00E3, 0x0132,
     -0x0043, -0x0267, 0x0C9D, 0x74BB, -0x11B4, 0x09B8, -0x05BF, 0x0372, -0x01A8, 0x00A6,
     -0x001B, 0x0005, 0x0006, -0x0008, 0x0003, -0x0001, 0],
    [0, 0, -0x0001, 0x0003, -0x0002, -0x0005, 0x001F, -0x004A, 0x00B3, -0x0192, 0x02B1,
     -0x039E, 0x04F8, -0x05A6, 0x7939, -0x05A6, 0x04F8, -0x039E, 0x02B1, -0x0192, 0x00B3,
     -0x004A, 0x001F, -0x0005, -0x0002, 0x0003, -0x0001, 0, 0],
    [0, -0x0001, 0x0003, -0x0008, 0x0006, 0x0005, -0x001B, 0x00A6, -0x01A8, 0x0372,
     -0x05BF, 0x09B8, -0x11B4, 0x74BB, 0x0C9D, -0x0267, -0x0043, 0x0132, -0x00E3, 0x00A2,
     -0x004B, 0x003C, -0x0013, 0x0003, 0, -0x0002, 0, 0, 0],
    [-0x0001, 0x0003, -0x0008, 0x0011, -0x0010, 0x000A, 0x006B, -0x016D, 0x0350, -0x0623,
     0x0BCD, -0x1780, 0x6794, 0x234C, -0x0A78, 0x0400, -0x010A, 0x0009, 0x0034, -0x0054,
     0x0041, -0x0022, 0x000A, -0x0001, 0, 0x0001, 0, 0, 0],
    [0x0002, -0x0008, 0x0010, -0x0023, 0x002B, 0x001A, -0x00EB, 0x027B, -0x0548, 0x0AFA,
     -0x16FA, 0x53E0, 0x3C07, -0x1249, 0x080E, -0x0347, 0x015B, -0x0044, -0x0017, 0x0046,
     -0x0023, 0x0011, -0x0005, 0, 0, 0, 0, 0, 0],
    [-0x0005, 0x0011, -0x0023, 0x0046, -0x0017, -0x0044, 0x015B, -0x0347, 0x080E, -0x1249,
     0x3C07, 0x53E0, -0x16FA, 0x0AFA, -0x0548, 0x027B, -0x00EB, 0x001A, 0x002B, -0x0023,
     0x0010, -0x0008, 0x0002, 0, 0, 0, 0, 0, 0],
]
# 18900 Hz: phase s -> (table, offset)
MAP189 = [(6, -1), (0, 4), (1, 3), (2, 2), (3, 1), (4, 0), (5, -1)]
POS = (0, 60, 115, 98)
NEG = (0, 0, -52, -55)


def clamp16(v):
    return -0x8000 if v < -0x8000 else 0x7FFF if v > 0x7FFF else v


def coef189(s, a):
    """The 18900 Hz tap for phase s and sample age a (1-25)."""
    j, o = MAP189[s]
    m = 25 - a + o
    return ZIGZAG[j][m] if 0 <= m < 29 else 0


def frames(ci):
    """Frames (a sample, or a left and right pair) in a sector."""
    n = (2016 if ci & 0x10 else 4032)
    return n // 2 if ci & 1 else n


class Hist:
    def __init__(self):
        self.old = [0, 0]                   # left (and mono), right
        self.older = [0, 0]

    def step(self, ch, hdr, t, bits8):
        x = (t << 8) if bits8 else (t << 12)
        shift = hdr & 0x0F
        if shift > 12:
            shift = 9
        f = (hdr >> 4) & 3
        s = clamp16((x >> shift) + ((self.old[ch] * POS[f] + self.older[ch] * NEG[f] + 32) >> 6))
        self.older[ch] = self.old[ch]
        self.old[ch] = s
        return s


def signed(v, bits):
    return v - (1 << bits) if v & (1 << (bits - 1)) else v


#----------------------------------------------------------------------------------------
# psx-spx's formulation: a whole sector at once, then the input-driven resampler
#----------------------------------------------------------------------------------------
def decode_sector(src, ci, hist):
    """src: the 900h bytes. Returns (left, right) lists; mono: right is None."""
    stereo, bits8 = ci & 1, bool(ci & 0x10)
    left, right = [], []
    for i in range(18):
        p = src[128 * i:128 * (i + 1)]
        words = [int.from_bytes(p[16 + 4 * j:20 + 4 * j], 'little') for j in range(28)]
        nblk = 4 if bits8 else 8
        for b in range(nblk):
            hdr = p[4 + b]
            ch = (b & 1) if stereo else 0
            dst = (right if (b & 1) else left) if stereo else left
            for j in range(28):
                t = signed((words[j] >> (8 * b)) & 0xFF, 8) if bits8 \
                    else signed((words[j] >> (4 * b)) & 0xF, 4)
                dst.append(hist.step(ch, hdr, t, bits8))
    return left, (right if stereo else None)


def zigzag(ring, p, t):
    return clamp16(sum(ring[(p - 1 - m) & 31] * ZIGZAG[t][m] for m in range(29)) >> 15)


def interp189(ring, p, s):
    return clamp16(sum(ring[(p - 1 - a) & 31] * coef189(s, a) for a in range(1, 26)) >> 15)


def resample378(left, right, st):
    """psx-spx: ringbuf[p] = sample, p++, sixstep--; at 0: seven outputs."""
    out = []
    for i, l in enumerate(left):
        st['ring'][0][st['p']] = l
        if right is not None:
            st['ring'][1][st['p']] = right[i]
        st['p'] = (st['p'] + 1) & 31
        st['six'] -= 1
        if st['six'] == 0:
            st['six'] = 6
            for t in range(7):
                ol = zigzag(st['ring'][0], st['p'], t)
                out.append((ol, zigzag(st['ring'][1], st['p'], t) if right is not None else ol))
    return out


def resample189(left, right, st):
    out = []
    i = 0
    while True:
        if st['s'] >= 7:
            if i == len(left):
                return out
            st['s'] -= 7
            st['ring'][0][st['p']] = left[i]
            if right is not None:
                st['ring'][1][st['p']] = right[i]
            st['p'] = (st['p'] + 1) & 31
            i += 1
        ol = interp189(st['ring'][0], st['p'], st['s'])
        out.append((ol, interp189(st['ring'][1], st['p'], st['s']) if right is not None else ol))
        st['s'] += 3


#----------------------------------------------------------------------------------------
# The drive's formulation (ps1_cdrom.sv): one output at a time
#----------------------------------------------------------------------------------------
class Engine:
    def __init__(self):
        self.reset()

    def reset(self):
        self.hist = Hist()
        self.ring = [[0] * 32, [0] * 32]
        self.p = 0
        self.k = 0                          # 37800 Hz phase: 0 takes six samples
        self.s = 9                          # 18900 Hz phase: 7-9 take one
        self.rate = 0                       # the last sector's: 1 = 18900 Hz
        self.cur = None                     # [bytes, ci, frame]
        self.nxt = []                       # sectors moved in by the log
        self.act = False
        self.stereo = 0                     # of the last sample in

    def drop(self):
        self.cur = None
        self.act = False

    def need(self):
        return (self.s >= 7) if self.rate else (self.k == 0)

    def push(self):
        src, ci, f = self.cur
        stereo, bits8 = ci & 1, bool(ci & 0x10)
        per = (28 * (4 if bits8 else 8)) >> stereo  # frames a portion
        port, r = divmod(f, per)
        g, j = divmod(r, 28)
        p = src[128 * port:128 * (port + 1)]
        word = int.from_bytes(p[16 + 4 * j:20 + 4 * j], 'little')
        for ch in range(2 if stereo else 1):
            b = 2 * g + ch if stereo else g
            t = signed((word >> (8 * b)) & 0xFF, 8) if bits8 else signed((word >> (4 * b)) & 0xF, 4)
            self.ring[ch][self.p] = self.hist.step(ch, p[4 + b], t, bits8)
        self.p = (self.p + 1) & 31
        self.cur[2] += 1
        if self.cur[2] == frames(ci):
            self.cur = None

    def output(self):
        """The next output (left, right), or None: waiting for a sector."""
        while True:
            need = self.need()
            if need and self.cur is not None:
                break
            if not need and self.act:
                break
            if self.nxt:                        # a sector moves in
                src, ci = self.nxt.pop(0)
                self.cur = [src, ci, 0]
                self.rate = (ci >> 2) & 1
                self.act = True
                continue
            if need:
                self.act = False
            return None
        stereo = None
        if self.rate:
            if self.s >= 7:
                self.s -= 7
                stereo = self.cur[1] & 1
                self.push()
            ph = self.s
            f = lambda ring: interp189(ring, self.p, ph)
            self.s += 3
        else:
            if self.k == 0:
                stereo = self.cur[1] & 1
                for _ in range(6):
                    self.push()
            ph = self.k
            f = lambda ring: zigzag(ring, self.p, ph)
            self.k = (self.k + 1) % 7
        if stereo is not None:
            self.stereo = stereo
        ol = f(self.ring[0])
        return (ol, f(self.ring[1]) if self.stereo else ol)


#----------------------------------------------------------------------------------------
# ps1_cd_disc_model's sectors
#----------------------------------------------------------------------------------------
def disc_ci(n):
    k = ((n >> 4) + 7) & 7
    return (k & 1) | ((k & 2) << 1) | ((k & 4) << 2)


def disc_xa(n):
    """The 900h bytes of sound of disc model sector n (bytes 24-2327)."""
    return bytes(((n * 37 + i * 5 + (i >> 8) + (n >> 3)) & 0xFF) for i in range(24, 24 + 0x900))


def check(path):
    eng = Engine()
    outs = errors = sectors = 0
    with open(path) as fh:
        for ln, line in enumerate(fh, 1):
            f = line.split()
            if not f:
                continue
            if f[0] == 'R':
                eng.reset()
            elif f[0] == 'D':
                eng.drop()
                eng.nxt.clear()
            elif f[0] == 'X':
                n = int(f[1])
                eng.nxt.append((disc_xa(n), disc_ci(n)))
                sectors += 1
            elif f[0] == 'O':
                got = (signed(int(f[1], 16), 16), signed(int(f[2], 16), 16))
                want = eng.output()
                outs += 1
                if eng.nxt:
                    want = None                 # a sector moved in that no output took
                if want != got:
                    errors += 1
                    if errors < 20:
                        print(f"FAIL: line {ln}: output {outs}: {got}, expected {want}")
    status = 'PASS' if errors == 0 and outs > 0 else 'FAIL'
    print(f"{status}: ps1_xa_ref: {outs} outputs from {sectors} sectors, {errors} errors")
    return errors == 0 and outs > 0


def selftest():
    import random
    rnd = random.Random(5)
    bad = 0
    for rate in (0, 1):
        for _ in range(3):
            cis = [rnd.choice([0, 1, 0x10, 0x11]) | (rate << 2) for _ in range(5)]
            secs = [bytes(rnd.randrange(256) for _ in range(0x900)) for _ in cis]
            hist = Hist()
            st = {'ring': [[0] * 32, [0] * 32], 'p': 0, 'six': 6, 's': 9}
            want = []
            for src, ci in zip(secs, cis):
                left, right = decode_sector(src, ci, hist)
                want += (resample189 if rate else resample378)(left, right, st)
            eng = Engine()
            eng.nxt = list(zip(secs, cis))
            got = []
            while True:
                o = eng.output()
                if o is None:
                    break
                got.append(o)
            if got != want:
                bad += 1
                print(f"FAIL: rate {rate}, coding {cis}: {len(got)} outputs, {len(want)} expected")
    print(f"{'PASS' if bad == 0 else 'FAIL'}: ps1_xa_ref self-test")
    return bad == 0


def sv_table():
    print("    // psx-spx's zigzag Table1-7, index 1-29 (generated by sw/tools/ps1_xa_ref.py --sv)")
    print("    function automatic logic signed [15:0] zigzag(input logic [2:0] t, input logic [4:0] m);")
    print("        case ({t, m})")
    for t in range(7):
        for m in range(29):
            if ZIGZAG[t][m]:
                v = ZIGZAG[t][m]
                lit = f"16'sh{v:04X}" if v >= 0 else f"-16'sh{-v:04X}"
                print(f"            {{3'd{t}, 5'd{m}}}: return {lit};")
    print("            default: return 16'sd0;")
    print("        endcase")
    print("    endfunction")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--selftest', action='store_true')
    ap.add_argument('--check')
    ap.add_argument('--sv', action='store_true')
    a = ap.parse_args()
    ok = True
    if a.sv:
        sv_table()
    if a.selftest:
        ok = selftest() and ok
    if a.check:
        ok = check(a.check) and ok
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
