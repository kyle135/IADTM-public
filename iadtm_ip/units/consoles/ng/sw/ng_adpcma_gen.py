#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Reference model and test scenarios for ng_adpcma, the YM2610's ADPCM-A (self-written).

Writes, into the output directory:
  ng_adpcma_vrom.hex    a 256 KiB V ROM image (byte addresses wrap at 256 KiB)
  ng_adpcma_writes.hex  register writes, one per line: TTTTTTPRRDD (hex) = sample T,
                        P = 0 for port B register R, 1 for port A $1C; data D; each
                        takes effect before sample T
  ng_adpcma_expect.hex  per sample: left (5 hex digits, 19-bit two's complement), right
                        (5), end flags (2)

The model follows hdl/ng_adpcma.sv's header with its own code: key on and off at the
next sample, the end check on the low 20 bits before each byte, high nibble first, the
49-step decoder with a 12-bit accumulator, ymfm's volume curve and the pan sums.

usage: ng_adpcma_gen.py <output directory>
"""
import os
import random
import sys

STEP = [16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97,
        107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449,
        494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552]
INC = [-1, -1, -1, -1, 2, 5, 7, 9]
ROM_SIZE = 1 << 18


class Channel:
    def __init__(self):
        self.play = False
        self.adr = 0
        self.low = False
        self.byte = 0
        self.acc = 0
        self.idx = 0


class AdpcmA:
    def __init__(self, rom):
        self.rom = rom
        self.reg = [0] * 48
        self.mask = 0
        self.flags = 0
        self.kon = 0
        self.koff = 0
        self.ch = [Channel() for _ in range(6)]

    def write(self, port, r, d):
        if port == 1:
            self.mask = d & 0x3F
            self.flags &= ~d & 0x3F
            return
        if r < 48:
            self.reg[r] = d
        if r == 0:
            if d & 0x80:
                self.koff |= d & 0x3F
            else:
                self.kon |= d & 0x3F

    def sample(self):
        for i, c in enumerate(self.ch):
            if self.koff >> i & 1:
                c.play, c.acc = False, 0
            if self.kon >> i & 1:
                c.play = True
                c.adr = (self.reg[0x18 + i] << 16) | (self.reg[0x10 + i] << 8)
                c.low, c.acc, c.idx = False, 0, 0
        self.kon = self.koff = 0
        left = right = 0
        tl = self.reg[1] & 0x3F
        for i, c in enumerate(self.ch):
            if not c.play:
                c.acc = 0
                continue
            if c.low:
                n = c.byte & 15
                c.low = False
            else:
                end = (self.reg[0x28 + i] << 8) | self.reg[0x20 + i]
                after = ((end + 1) & 0xFFFF) << 8
                if (c.adr & 0xFFFFF) == (after & 0xFFFFF):
                    c.play, c.acc = False, 0
                    if not self.mask >> i & 1:
                        self.flags |= 1 << i
                    continue
                c.byte = self.rom[c.adr % ROM_SIZE]
                c.adr = (c.adr + 1) & 0xFFFFFF
                c.low = True
                n = c.byte >> 4
            delta = (2 * (n & 7) + 1) * STEP[c.idx] // 8
            c.acc = (c.acc - delta if n & 8 else c.acc + delta) & 0xFFF
            c.idx = min(48, max(0, c.idx + INC[n & 7]))
            il = self.reg[8 + i] & 0x1F
            att = (63 - tl) + (31 - il)
            s = c.acc - 4096 if c.acc & 0x800 else c.acc
            # ymfm's output, (s x 16 x mul) >> (5 + att / 8) with bits 1-0 clear, times 2
            v = 0 if att >= 63 else 2 * ((s * 16 * (15 - att % 8) >> 5 + att // 8) & ~3)
            if self.reg[8 + i] & 0x80:
                left += v
            if self.reg[8 + i] & 0x40:
                right += v
        return left, right, self.flags


def build_rom():
    rom = bytearray(random.getrandbits(8) for _ in range(ROM_SIZE))
    rom[0x0000:0x1000] = bytes([0x77] * 0x1000)          # rising to the clamp
    rom[0x1000:0x2000] = bytes([0xFF] * 0x1000)          # falling to the clamp
    rom[0x2000:0x3000] = bytes([0x07, 0x8F] * 0x800)      # ringing
    rom[0x3000:0x4000] = bytes([0x00] * 0x1000)           # small steps
    return rom


def scenarios():
    w = []
    t = 0

    def b(r, d):
        w.append((t, 0, r, d))

    def flag(d):
        w.append((t, 1, 0x1C, d))

    def chan(c, start, end, pan_il):
        b(0x10 + c, start & 0xFF); b(0x18 + c, start >> 8)
        b(0x20 + c, end & 0xFF); b(0x28 + c, end >> 8)
        b(0x08 + c, pan_il)

    b(0x01, 0x3F)                                         # total level: loudest
    # Each channel alone on a crafted region, then all six at once, every pan.
    for c in range(6):
        chan(c, 0x00 + c * 0x08, 0x07 + c * 0x08, 0xC0 | 0x1F)
    for c in range(6):
        b(0x00, 1 << c)
        t += 300
    chan(0, 0x0000, 0x000F, 0xDF)                         # rising
    chan(1, 0x0010, 0x001F, 0x9F)                         # falling, left only
    chan(2, 0x0020, 0x002F, 0x5F)                         # ringing, right only
    chan(3, 0x0030, 0x003F, 0xD0)                         # small steps, quieter
    chan(4, 0x0100, 0x0103, 0xC8)                         # random, short
    chan(5, 0x0200, 0x0208, 0x00)                         # no output
    b(0x00, 0x3F)
    t += 9000                                             # every channel to its end
    # Levels: a total level sweep with two channels playing.
    chan(0, 0x0300, 0x033F, 0xDF)
    chan(1, 0x0400, 0x043F, 0xDF)
    b(0x00, 0x03)
    for tl in range(63, -1, -3):
        b(0x01, tl)
        t += 200
    for il in range(31, -1, -2):
        b(0x08, 0xC0 | il)
        t += 150
    b(0x01, 0x3F)
    # Key off mid-sample and key on again; key on while playing restarts.
    chan(2, 0x0500, 0x05FF, 0xDF)
    b(0x00, 0x04)
    t += 500
    b(0x00, 0x84)
    t += 100
    b(0x00, 0x04)
    t += 400
    b(0x00, 0x04)
    t += 600
    # End flags: masked channel sets none; reset clears; unmask.
    flag(0x02)                                            # mask channel 1 (and clear it)
    chan(1, 0x0600, 0x0600, 0xDF)
    chan(3, 0x0700, 0x0700, 0xDF)
    b(0x00, 0x0A)
    t += 1200
    flag(0x08)                                            # clear channel 3's flag, mask it
    t += 10
    flag(0x00)                                            # unmask all
    b(0x00, 0x0A)
    t += 1200
    flag(0x3F)
    t += 10
    flag(0x00)
    # The end compare uses the low 20 bits: start $1000 x 256 ($100000), end unit $0005.
    chan(4, 0x1000, 0x0005, 0xDF)
    b(0x00, 0x10)
    t += 2 * 0x600 + 600
    # Random register traffic over everything.
    for k in range(150):
        c = random.randrange(6)
        s = random.randrange(0x0400)
        chan(c, s, s + random.randrange(0, 4), random.randrange(256))
        if random.randrange(3) == 0:
            b(0x01, random.randrange(64))
        b(0x00, (0x80 if random.randrange(5) == 0 else 0) | (1 << c))
        if random.randrange(8) == 0:
            flag(random.randrange(64))
        t += random.randrange(5, 300)
    t += 2000
    return w, t


def main():
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    random.seed(0x4E47000A)
    d = sys.argv[1]
    os.makedirs(d, exist_ok=True)
    rom = build_rom()
    writes, total = scenarios()
    m = AdpcmA(rom)
    out = []
    k = 0
    for smp in range(total):
        while k < len(writes) and writes[k][0] == smp:
            m.write(*writes[k][1:])
            k += 1
        out.append(m.sample())
    with open(os.path.join(d, "ng_adpcma_vrom.hex"), "w") as f:
        f.write("\n".join(f"{x:02x}" for x in rom) + "\n")
    with open(os.path.join(d, "ng_adpcma_writes.hex"), "w") as f:
        f.write("\n".join(f"{t:06x}{p:01x}{r:02x}{v:02x}" for t, p, r, v in writes) + "\n")
    with open(os.path.join(d, "ng_adpcma_expect.hex"), "w") as f:
        f.write("\n".join(f"{l & 0x7FFFF:05x}{r & 0x7FFFF:05x}{fl:02x}" for l, r, fl in out) + "\n")
    print(f"{len(writes)} writes, {total} samples")
    return 0


if __name__ == "__main__":
    sys.exit(main())
