#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Reference model and test scenarios for ng_adpcmb, the YM2610's ADPCM-B (self-written).

Writes, into the output directory:
  ng_adpcmb_rom.hex     a 256 KiB ROM image (byte addresses wrap at 256 KiB)
  ng_adpcmb_writes.hex  port A register writes, one per line: TTTTTTRRDD (hex) = sample
                        T, register R, data D; each takes effect before sample T
  ng_adpcmb_expect.hex  per sample: left (4 hex digits), right (4), end flag (1)

The model follows hdl/ng_adpcmb.sv's header with its own code: start and stop at the
next sample, the position and Delta-N, the end check (all 24 bits) before each byte,
repeat, the delta-T decoder with its clamps, the interpolation and the level.

usage: ng_adpcmb_gen.py <output directory>
"""
import os
import random
import sys

M = [57, 57, 57, 57, 77, 102, 128, 153]
ROM_SIZE = 1 << 18


def clamp(v, lo, hi):
    return lo if v < lo else hi if v > hi else v


class AdpcmB:
    def __init__(self, rom):
        self.rom = rom
        self.reg = {r: 0 for r in range(0x10, 0x1C)}
        self.mask = False
        self.flag = False
        self.start_p = self.stop_p = False
        self.play = False
        self.adr = 0
        self.low = False
        self.lo = 0
        self.acc = self.prev = 0
        self.step = 127
        self.pos = 0

    def write(self, r, d):
        if 0x10 <= r <= 0x1B:
            self.reg[r] = d
        if r == 0x10:
            self.start_p, self.stop_p = bool(d & 0x80), bool(d & 0x01)
        if r == 0x1C:
            self.mask = bool(d & 0x80)
            if d & 0x80:
                self.flag = False

    def start_byte(self):
        return (self.reg[0x13] << 16) | (self.reg[0x12] << 8)

    def sample(self):
        r = self.reg
        if self.stop_p:
            self.play = False
        elif self.start_p:
            self.play = True
            self.adr, self.low = self.start_byte(), False
            self.acc = self.prev = 0
            self.step, self.pos = 127, 0
        elif self.play:
            p = self.pos + ((r[0x1A] << 8) | r[0x19])
            self.pos = p & 0xFFFF
            if p >= 0x10000:
                n = None
                if self.low:
                    n, self.low = self.lo, False
                else:
                    end = (r[0x15] << 8) | r[0x14]
                    after = ((end + 1) & 0xFFFF) << 8
                    if self.adr == after:
                        if not self.mask:
                            self.flag = True
                        if r[0x10] & 0x10:
                            self.adr = self.start_byte()
                            self.acc = self.prev = 0
                            self.step = 127
                        else:
                            self.play = False
                    if self.play:
                        b = self.rom[self.adr % ROM_SIZE]
                        self.adr = (self.adr + 1) & 0xFFFFFF
                        self.lo, self.low = b & 15, True
                        n = b >> 4
                if n is not None:
                    delta = ((2 * (n & 7) + 1) * self.step) >> 3
                    self.prev = self.acc
                    self.acc = clamp(self.acc - delta if n & 8 else self.acc + delta,
                                     -32768, 32767)
                    self.step = clamp((self.step * M[n & 7]) >> 6, 127, 24576)
        self.start_p = self.stop_p = False
        if not self.play:
            return 0, 0, self.flag
        mix = (self.prev * (0x10000 - self.pos) + self.acc * self.pos) >> 16
        out = (mix * r[0x1B]) >> 8
        return (out if r[0x11] & 0x80 else 0), (out if r[0x11] & 0x40 else 0), self.flag


def build_rom():
    rom = bytearray(random.getrandbits(8) for _ in range(ROM_SIZE))
    rom[0x0000:0x1000] = bytes([0x77] * 0x1000)          # up to the clamp
    rom[0x1000:0x2000] = bytes([0xFF] * 0x1000)          # down to the clamp
    rom[0x2000:0x3000] = bytes([0x70, 0x0F] * 0x800)      # alternating
    rom[0x3000:0x4000] = bytes([0x00] * 0x1000)           # small steps, step at minimum
    return rom


def scenarios():
    w = []
    t = 0

    def a(r, d):
        w.append((t, r, d))

    def region(start, end):
        a(0x12, start & 0xFF); a(0x13, start >> 8)
        a(0x14, end & 0xFF); a(0x15, end >> 8)

    def rate(dn):
        a(0x19, dn & 0xFF); a(0x1A, dn >> 8)

    a(0x11, 0xC0); a(0x1B, 0xFF)
    # The crafted regions at several rates, each to its end.
    for start, dn in ((0x00, 0xFFFF), (0x10, 0xC000), (0x20, 0x8000), (0x30, 0x4000)):
        region(start, start + 1)
        rate(dn)
        a(0x10, 0x80)
        t += int(2 * 512 * 0x10000 / dn) + 200
    # Random data: slow, fast, zero rate; level sweep; pan.
    region(0x0100, 0x0103)
    rate(0x2000)
    a(0x10, 0x80)
    for lev in range(255, -1, -17):
        a(0x1B, lev)
        t += 300
    a(0x1B, 0xC0)
    for pan in (0x80, 0x40, 0x00, 0xC0):
        a(0x11, pan)
        t += 250
    rate(0x0000)                                          # stands still
    t += 200
    rate(0x0123)                                          # very slow
    t += 1500
    # Repeat with a short region; stop mid-way; restart while playing.
    region(0x0200, 0x0200)
    rate(0xF000)
    a(0x10, 0x90)                                         # start, repeat
    t += 3000
    a(0x10, 0x01)                                         # stop
    t += 100
    a(0x10, 0x90)
    t += 700
    a(0x10, 0x90)                                         # restart
    t += 700
    a(0x10, 0x00)                                         # repeat off: plays to the end
    t += 1200
    # Flags: masked, then cleared, then unmasked.
    a(0x1C, 0x80)
    region(0x0300, 0x0300)
    a(0x10, 0x80)
    t += 800
    a(0x1C, 0x00)
    a(0x10, 0x80)
    t += 800
    a(0x1C, 0x80)
    t += 10
    a(0x1C, 0x00)
    # Random traffic.
    for k in range(120):
        s = random.randrange(0x0400)
        region(s, s + random.randrange(0, 3))
        rate(random.choice([random.randrange(0x10000), 0xFFFF, 0x8000, 0x0400]))
        if random.randrange(3) == 0:
            a(0x1B, random.randrange(256))
        if random.randrange(4) == 0:
            a(0x11, random.randrange(4) << 6)
        a(0x10, random.choice([0x80, 0x90, 0x01, 0x81, 0x00]))
        if random.randrange(8) == 0:
            a(0x1C, random.choice([0x00, 0x80]))
        t += random.randrange(10, 600)
    t += 2000
    return w, t


def main():
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    random.seed(0x4E47000B)
    d = sys.argv[1]
    os.makedirs(d, exist_ok=True)
    rom = build_rom()
    writes, total = scenarios()
    m = AdpcmB(rom)
    out = []
    k = 0
    for smp in range(total):
        while k < len(writes) and writes[k][0] == smp:
            m.write(writes[k][1], writes[k][2])
            k += 1
        out.append(m.sample())
    with open(os.path.join(d, "ng_adpcmb_rom.hex"), "w") as f:
        f.write("\n".join(f"{x:02x}" for x in rom) + "\n")
    with open(os.path.join(d, "ng_adpcmb_writes.hex"), "w") as f:
        f.write("\n".join(f"{t:06x}{r:02x}{v:02x}" for t, r, v in writes) + "\n")
    with open(os.path.join(d, "ng_adpcmb_expect.hex"), "w") as f:
        f.write("\n".join(f"{l & 0xFFFF:04x}{r & 0xFFFF:04x}{int(fl):01x}" for l, r, fl in out) + "\n")
    print(f"{len(writes)} writes, {total} samples")
    return 0


if __name__ == "__main__":
    sys.exit(main())
