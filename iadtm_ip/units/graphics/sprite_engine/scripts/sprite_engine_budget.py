#!/usr/bin/env python3
# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
"""Numbers behind doc/SPRITE_ENGINE_SPEC.md. No RTL is involved: this is a model of the
pipeline the specification proposes, and a check of its arithmetic.

  clocks  clocks a line takes: spans in list order, one dot a clock into a direct-mapped
          texture cache whose misses are asked for ahead of the dots (a dot FIFO hides the
          memory's latency), answered in order over one 64-bit port
  step    a fixed-point step against the exact choice of ss_vdp1_pick
  blend   front-to-back composition with coverage of 0 to 16 and of 0 to 256, against exact arithmetic

  python3 sprite_engine_budget.py [clocks] [step] [blend]        (all three by default)
"""
import math
import random
import sys
from collections import deque

LINE_CLOCKS = 3200                  # 800 pixel clocks of 25 MHz at a 100 MHz core clock
WIDTH       = 640
SETUP       = 8                     # clocks a sprite's setup takes, beside the drawing
GAP         = 4                     # dots of two sprites never share the blend pipeline
CACHE_LINES = 512                   # of 32 bytes: 16 KB
LINE_BYTES  = 32
BEATS       = 4                     # of 8 bytes a cache line
READS       = 8                     # on their way at most (what qk7_hp_port takes)
FIFO        = 64                    # dots between the tag check and the data
FRAC        = 16                    # fraction bits of a step
BLOCK       = {4: (8, 8), 8: (8, 4), 16: (4, 4), 32: (4, 2)}   # texels in a 32-byte block


class Sprite:
    """A sprite as the descriptor gives it: a box on the screen and a step through a texture."""

    def __init__(self, x, y, w, h, bpp, adr, tw=None, th=None, angle=0.0, scale=1.0, block=False):
        self.x, self.y, self.bpp, self.adr = x, y, bpp, adr
        self.tw, self.th = tw or w, th or h
        c, s = math.cos(math.radians(angle)), math.sin(math.radians(angle))
        if angle:                                   # the box round the turned texture
            w = math.ceil(scale * (abs(self.tw * c) + abs(self.th * s)) - 1e-9)
            h = math.ceil(scale * (abs(self.tw * s) + abs(self.th * c)) - 1e-9)
        self.w, self.h = w, h
        k = (1 << FRAC) / scale
        self.a, self.b = round(c * k), round(s * k)
        self.c, self.d = round(-s * k), round(c * k)
        self.u0 = (self.tw << FRAC) // 2 - (self.a * (w - 1) + self.b * (h - 1)) // 2
        self.v0 = (self.th << FRAC) // 2 - (self.c * (w - 1) + self.d * (h - 1)) // 2
        self.block = block
        self.stride = (self.tw * bpp // 8 + 7) & ~7         # bytes a row (a row's share, in blocks)

    def where(self, tu, tv):
        if not self.block:
            return self.adr + tv * self.stride + tu * self.bpp // 8
        bw, bh = BLOCK[self.bpp]
        return self.adr + (tv // bh) * self.stride * bh + (tu // bw) * LINE_BYTES

    def dots(self, line):
        """Byte address of each dot on this line, None where the box is outside the texture."""
        dy = line - self.y
        if not 0 <= dy < self.h:
            return None
        lo, hi = max(self.x, 0), min(self.x + self.w, WIDTH)
        if lo >= hi:
            return None
        u = self.u0 + self.b * dy + self.a * (lo - self.x)
        v = self.v0 + self.d * dy + self.c * (lo - self.x)
        out = []
        for _ in range(hi - lo):
            tu, tv = u >> FRAC, v >> FRAC
            ok = 0 <= tu < self.tw and 0 <= tv < self.th
            out.append(self.where(tu, tv) if ok else None)
            u += self.a
            v += self.c
        return out


def line_clocks(sprites, line, tags, latency):
    """Clocks from the start of a line to its last dot, and the bytes read."""
    walk, setup, bus, head, reads, data = 0, 0, 0, 0, 0, deque()
    fifo = deque()                                  # when each dot in the FIFO leaves it
    for s in sprites:
        dots = s.dots(line)
        if dots is None:
            continue
        setup += SETUP
        walk = max(walk + GAP, setup)
        setup = max(setup, walk - 2 * SETUP)        # two set-up sprites wait at most
        for adr in dots:
            walk += 1
            while fifo and fifo[0] <= walk:
                fifo.popleft()
            if len(fifo) >= FIFO:                   # full: wait for the oldest to leave
                walk = fifo.popleft()
            ready = 0
            if adr is not None:
                tag = adr // LINE_BYTES
                if tags[tag % CACHE_LINES] != tag:
                    tags[tag % CACHE_LINES] = tag
                    while data and data[0] <= walk:
                        data.popleft()
                    if len(data) >= READS:
                        walk = max(walk, data.popleft())
                    bus = max(walk + latency, bus) + BEATS
                    data.append(bus)
                    ready = bus + 1                 # written into the cache whole
                    reads += 1
            head = max(head + 1, walk + 3, ready)
            fifo.append(head)
    return head + GAP, reads * LINE_BYTES


def scene_clocks(sprites, latency, lines):
    """Worst and mean clocks of a line, and the most bytes a line reads."""
    tags = [None] * CACHE_LINES
    got = [line_clocks(sprites, n, tags, latency) for n in lines]
    c = [g[0] for g in got]
    return max(c), sum(c) / len(c), max(g[1] for g in got)


def place(n, w, h, bpp, seed=1, **kw):
    """n sprites with textures of their own at random places, all on lines 100 to 100 + h - 1."""
    rnd, adr, out = random.Random(seed), 0x100000, []
    for _ in range(n):
        s = Sprite(0, 100, w, h, bpp, adr, **kw)
        s.x = rnd.randrange(0, WIDTH - s.w + 1)
        adr += (s.stride * s.th + 0xFFF) & ~0xFFF
        adr += rnd.randrange(0, 128) * 32
        out.append(s)
    return out


def clocks():
    print(f"Clocks a line, of {LINE_CLOCKS}; first beat after 25, 30 and 39 clocks "
          "(247, 300 and 385 ns at 100 MHz)")
    lines = range(100, 116)
    full = lambda bpp: [Sprite(0, 0, 640, 480, bpp, 0x4000000)]
    rows = [
        ("80 sprites 32x32, 8 bpp",             lambda: place(80, 32, 32, 8)),
        ("96 sprites 16x16, 4 bpp",             lambda: place(96, 16, 16, 4)),
        ("128 sprites 8x8, 4 bpp",              lambda: place(128, 8, 8, 4)),
        ("full background 8 bpp + 64 of 32x32", lambda: place(64, 32, 32, 8) + full(8)),
        ("full background 16 bpp + 64 of 32x32, 16 bpp", lambda: place(64, 32, 32, 16) + full(16)),
        ("full background 32 bpp + 32 of 32x32, 32 bpp", lambda: place(32, 32, 32, 32) + full(32)),
        ("3 full backgrounds 8 bpp + 24 of 32x32", lambda: place(24, 32, 32, 8) +
         [Sprite(0, 0, 640, 480, 8, 0x4000000 + k * 0x100000 + k * 0x1540) for k in range(3)]),
        ("the same, textures in blocks",        lambda: place(24, 32, 32, 8, block=True) +
         [Sprite(0, 0, 640, 480, 8, 0x4000000 + k * 0x100000 + k * 0x1540, block=True) for k in range(3)]),
    ]
    for name, make in rows:
        r = [scene_clocks(make(), lat, lines) for lat in (25, 30, 39)]
        print(f"  {name:46s} worst {r[0][0]:5d} {r[1][0]:5d} {r[2][0]:5d}   "
              f"{r[1][2] * 31.25 / 1000:6.0f} MB/s at most")
    print("Eight sprites of 64x64 turned, clocks a dot of their boxes at 30 clocks: worst line / mean")
    print("              " + "".join(f"{t:>26s}" for t in ("rows, 16 KB", "blocks, 16 KB")))
    for bpp in (4, 8, 16, 32):
        for ang in (0.0, 30.0, 45.0, 90.0):
            out = []
            for block in (False, True):
                s = place(8, 64, 64, bpp, angle=ang, block=block)
                w, m, _ = scene_clocks(s, 30, range(100, 100 + s[0].h))
                dots = 8 * s[0].w
                out.append(f"{w / dots:14.2f} / {m / dots:4.2f}     ")
            print(f"  {bpp:2d} bpp {ang:3.0f} deg" + "".join(out))


def step():
    for f in (8, 10, 12, 16):
        off = worst = total = 0
        for w in (8, 16, 24, 32, 48, 64, 100, 128, 200, 256):
            for n in range(1, 641):
                a = ((w << f) + n // 2) // n
                u = a // 2
                for i in range(n):
                    d = abs(min(u >> f, w - 1) - (2 * i + 1) * w // (2 * n))
                    off += d != 0
                    worst = max(worst, d)
                    u += a
                total += n
        print(f"  step with {f:2d} fraction bits against floor((2i + 1)W / 2N), W 8 to 256, N 1 to 640: "
              f"{100 * off / total:5.2f}% of the dots take a neighbour, {worst} away at most")


def compose(layers, back, bits=8):
    """Front to back as the specification does it: colour, and coverage K of 0 to 2 ** bits."""
    one = 1 << bits
    c, k = 0, 0
    for col, eff, add in layers:                    # eff 0 to 256
        t = one - k
        c = min(255, c + ((col * t * eff + (one << 7)) >> (bits + 8)))
        if not add:
            k += (t * eff + 128) >> 8
    return min(255, c + ((back * (one - k) + one // 2) >> bits))


def exact(layers, back):
    c, t = 0.0, 1.0
    for col, eff, add in layers:
        c += t * col * eff / 256
        if not add:
            t *= 1 - eff / 256
    return min(255.0, c + t * back)


def blend():
    rnd = random.Random(7)
    print("Composition against exact arithmetic, in steps of 1/255, 50,000 random dots each")
    for bits in (4, 8):
        for n in (1, 2, 4, 8):
            w = tot = 0
            for _ in range(50000):
                l = [(rnd.randrange(256), 16 * rnd.randrange(17), rnd.random() < 0.2) for _ in range(n)]
                b = rnd.randrange(256)
                e = abs(compose(l, b, bits) - exact(l, b))
                w = max(w, e)
                tot += e
            print(f"  coverage of 0 to {1 << bits:3d}, {n} layers: mean {tot / 50000:4.2f}, worst {w:5.2f}")
    assert all(compose([(v, 256, False)], b) == v for v in range(256) for b in (0, 255))
    assert all(compose([(v, 0, False)], b) == b for v in (0, 255) for b in range(256))
    print("  an opaque dot gives its own colour exactly, and a clear one leaves the background exactly")


if __name__ == "__main__":
    for name in sys.argv[1:] or ["clocks", "step", "blend"]:
        {"clocks": clocks, "step": step, "blend": blend}[name]()
