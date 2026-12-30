#!/usr/bin/env python3
# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
"""Numbers behind doc/SPRITE_ENGINE_SPEC.md. No RTL is involved: this is a model of the
pipeline the specification proposes, and a check of its arithmetic.

  clocks  clocks a line takes: spans in list order, one dot a clock into a direct-mapped
          texture cache whose misses are asked for ahead of the dots (a dot FIFO hides the
          memory's latency), answered in order over one 64-bit port. A smooth dot needs the
          cache lines of up to four texels; the four lines used last are kept, so a dot
          takes a clock for each line that is new, and at least one
  step    a fixed-point step against the exact choice of ss_vdp1_pick
  blend   filter, tint and front-to-back composition against exact arithmetic

  python3 sprite_engine_budget.py [clocks] [step] [blend]        (all three by default)
  python3 sprite_engine_budget.py rtl FILE    the turned and the scaled scenes, with and without the
                                              filter, each line with its clocks, for
                                              sprite_engine_tb to hold the RTL against
                                              (make budget_check)
"""
import math
import random
import sys
from collections import deque

LINE_CLOCKS = 3200                  # 800 pixel clocks of 25 MHz at a 100 MHz core clock
WIDTH       = 640
SETUP       = 8                     # clocks a sprite's setup takes, beside the drawing
GAP         = 4                     # clocks between dots of two sprites where they leave the FIFO:
                                    # they never share the blend pipeline
LOOK        = 6                     # clocks from the walk to where a dot is split into steps of one line
TAGS        = 2                     # each: columns and rows, addresses, the lines that are new; from
                                    # there to the FIFO: tag
BEHIND      = 14                    # and from there to the line buffer: line, texels, palette, times
                                    # alpha, filter, tint, blending
CACHE_LINES = 512                   # of 32 bytes: 16 KB
LINE_BYTES  = 32
BEATS       = 4                     # of 8 bytes a cache line
READS       = 8                     # on their way at most (what qk7_hp_port takes)
FIFO        = 64                    # dots between the tag check and the data
FRAC        = 16                    # fraction bits of a step
BLOCK       = {4: (8, 8), 8: (8, 4), 16: (4, 4), 32: (4, 2)}   # texels in a 32-byte block


class Sprite:
    """A sprite as the descriptor gives it: a box on the screen and a step through a texture."""

    def __init__(self, x, y, w, h, bpp, adr, tw=None, th=None, angle=0.0, scale=1.0, block=False,
                 smooth=False):
        self.x, self.y, self.bpp, self.adr = x, y, bpp, adr
        self.tw, self.th = tw or w, th or h
        c, s = math.cos(math.radians(angle)), math.sin(math.radians(angle))
        self.smooth = smooth
        if angle or scale != 1.0:                   # the box round the turned texture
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
        """Which of the four kept lines a texel's cache line goes to, and that line."""
        bw, bh = BLOCK[self.bpp] if self.block else (LINE_BYTES * 8 // self.bpp, 1)
        adr = self.adr + (tv // bh) * self.stride * bh + (tu // bw) * LINE_BYTES
        return (adr // LINE_BYTES & 1) + 2 * (tv // bh & 1), adr // LINE_BYTES

    def dots(self, line):
        """For each dot on this line its texels' cache lines: none where all are outside."""
        dy = line - self.y
        if not 0 <= dy < self.h:
            return None
        lo, hi = max(self.x, 0), min(self.x + self.w, WIDTH)
        if lo >= hi:
            return None
        half = (1 << FRAC) // 2 if self.smooth else 0
        u = self.u0 + self.b * dy + self.a * (lo - self.x) - half
        v = self.v0 + self.d * dy + self.c * (lo - self.x) - half
        out = []
        for _ in range(hi - lo):
            tu, tv = u >> FRAC, v >> FRAC
            us = (tu, tu + 1) if self.smooth and u >> (FRAC - 8) & 255 else (tu,)
            vs = (tv, tv + 1) if self.smooth and v >> (FRAC - 8) & 255 else (tv,)
            out.append({self.where(p, q) for q in vs for p in us
                        if 0 <= p < self.tw and 0 <= q < self.th})
            u += self.a
            v += self.c
        return out


def line_clocks(sprites, line, tags, latency):
    """Clocks from the start of a line to its last dot, and the bytes read. This is what the RTL
    takes, clock for clock: sprite_engine_tb has the same rules and holds every line against them.
    latency: from a read's address to its first beat."""
    start, go, gone, walk = 1 - SETUP, -4, -4, -4   # reading of a sprite begins; the walk takes it,
    left, asked, came, reads = -4, 0, 0, 0          # and the one before; the last dot walked, out
    fifo, kept = deque(), deque()                   # of the FIFO; the last read, its end
    four = [None] * 4                               # the lines kept beside the cache
    tag_wait, look_wait = deque(maxlen=16), deque(maxlen=16)    # when the steps before the FIFO stood
    stands = lambda t: any(a <= t < b for a, b in tag_wait)     # still, and when the dots before them
    halts = lambda t: stands(t) or any(a <= t < b for a, b in look_wait)

    def later(t, n, still):                         # n clocks on in which nothing stood still
        while n:
            n -= not still(t)
            t += 1
        return t
    for s in sprites:
        dots = s.dots(line)
        if dots is None:
            continue
        start = max(start + SETUP, gone + 1)        # two set-up sprites wait at most
        gone, go = go, max(max(start + SETUP + 2, go) + 1, walk + 1)
        walk, gap = go, GAP if left > 0 else 0
        for lines in dots:
            walk += 1
            while halts(walk):                      # the walk waits for the dots before
                walk += 1
            look = step = later(walk, LOOK, halts)
            new = [(k, tag) for k, tag in sorted(lines) if four[k] != tag] or [(None, None)]
            for i, (k, tag) in enumerate(new):
                while stands(step):
                    step += 1
                if i == len(new) - 1 and step > look:
                    look_wait.append((look, step))
                at = put = later(step, TAGS, stands)
                step += 1
                if len(fifo) == FIFO:               # full: wait for the oldest to leave
                    put = max(put, fifo.popleft() + 1)
                miss = False
                if tag is not None:
                    four[k] = tag
                    miss = tags[tag % CACHE_LINES] != tag
                if miss and len(kept) == READS:     # and so with the places kept for reads
                    put = max(put, kept.popleft() + 1)
                if put > at:
                    tag_wait.append((at, put))
                left = max(left + 1 + gap, put + 1)
                gap = 0
                if miss:
                    tags[tag % CACHE_LINES] = tag
                    asked = max(put, asked) + 1
                    came = max(asked + 2 + latency, came + 1) + BEATS - 1
                    left = max(left, came + 1)      # written into the cache whole
                    kept.append(left)
                    reads += 1
                fifo.append(left)
    return left + BEHIND if left > 0 else 1, reads * LINE_BYTES


def grown(tw, th, scale, bpp, block):
    s = Sprite(0, 0, tw, th, bpp, 0x4000000, scale=scale, block=block, smooth=True)
    return s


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
        ("  the same, textures in blocks",      lambda: place(24, 32, 32, 8, block=True) +
         [Sprite(0, 0, 640, 480, 8, 0x4000000 + k * 0x100000 + k * 0x1540, block=True) for k in range(3)]),
    ]
    for name, make in rows:
        r = [scene_clocks(make(), lat, lines) for lat in (25, 30, 39)]
        print(f"  {name:46s} worst {r[0][0]:5d} {r[1][0]:5d} {r[2][0]:5d}   "
              f"{r[1][2] * 31.25 / 1000:6.0f} MB/s at most")
    smooth = [
        ("smooth: 320x240 background doubled, 8 bpp",  lambda b: [grown(320, 240, 2.0, 8, b)]),
        ("  and 32 sprites of 32x32 doubled",          lambda b: place(32, 32, 32, 8, scale=2.0, block=b,
                                                                       smooth=True)),
        ("  both",                                     lambda b: place(32, 32, 32, 8, scale=2.0, block=b,
                                                                       smooth=True) + [grown(320, 240, 2.0, 8, b)]),
    ]
    for name, make in smooth:
        r = [scene_clocks(make(b), 30, range(100, 164))[0] for b in (False, True)]
        print(f"  {name:46s} rows {r[0]:5d}, blocks {r[1]:5d}")
    print("Eight sprites of 64x64, nearest and smooth, clocks a dot of their boxes at 30 clocks, in blocks")
    for bpp in (4, 8, 16, 32):
        for what, kw in SIZES:
            out = []
            for sm in (False, True):
                s = place(8, 64, 64, bpp, block=True, smooth=sm, **kw)
                w, m, _ = scene_clocks(s, 30, range(100, 100 + s[0].h))
                out.append(f"{w / (8 * s[0].w):6.2f} / {m / (8 * s[0].w):4.2f}")
            print(f"  {bpp:2d} bpp {what:18s}" + "   ".join(out))
    print("Eight sprites of 64x64 turned, clocks a dot of their boxes at 30 clocks: worst line / mean")
    print("              " + "".join(f"{t:>26s}" for t in ("rows, 16 KB", "blocks, 16 KB")))
    for bpp in (4, 8, 16, 32):
        for ang in TURNS:
            out = []
            for block in (False, True):
                s = place(8, 64, 64, bpp, angle=ang, block=block)
                w, m, _ = scene_clocks(s, 30, range(100, 100 + s[0].h))
                dots = 8 * s[0].w
                out.append(f"{w / dots:14.2f} / {m / dots:4.2f}     ")
            print(f"  {bpp:2d} bpp {ang:3.0f} deg" + "".join(out))


TURNS = (0.0, 30.0, 45.0, 90.0)
SIZES = (("size 2, upright", dict(scale=2.0)), ("size 2, 45 deg", dict(scale=2.0, angle=45.0)),
         ("size 1, 45 deg", dict(angle=45.0)), ("size 1/2, upright", dict(scale=0.5)),
         ("size 1/2, 45 deg", dict(scale=0.5, angle=45.0)))


def descriptor(s, top):
    """Words 0 to 13 of a sprite, for a screen that begins at line `top`."""
    bh = BLOCK[s.bpp][1] if s.block else 1
    size = lambda w, h: h - 1 << 16 | w - 1
    ctrl = 1 << 7 | (4, 8, 16, 32).index(s.bpp) << 8 | s.block << 11 | s.smooth << 26
    return [n & 0xFFFFFFFF for n in (ctrl, 0, (s.y - top & 0xFFFF) << 16 | s.x & 0xFFFF, size(s.w, s.h), s.adr,
                                     size(s.tw, s.th), s.stride * bh, 0x10808080, s.a, s.b, s.c, s.d, s.u0, s.v0)]


def rtl(path):
    """A scene: its name without spaces, the clocks to a read's first beat, how many sprites and how
    many lines; then each sprite's words and each line's clocks."""
    size = lambda what: what.replace(", ", "-").replace(" ", "-").replace("1/2", "half")
    scenes = [(f"{bpp}bpp-turned-{ang:.0f}-{'blocks' if block else 'rows'}", bpp, dict(angle=ang, block=block))
              for bpp in BLOCK for ang in TURNS for block in (False, True)]
    scenes += [(f"{bpp}bpp-{size(what)}-blocks", bpp, dict(kw, block=True))
               for bpp in BLOCK for what, kw in SIZES if what != "size 1, 45 deg"]
    scenes += [(f"{bpp}bpp-{size(what)}-smooth-{'blocks' if block else 'rows'}", bpp,
                dict(kw, block=block, smooth=True))
               for bpp in BLOCK for what, kw in SIZES for block in (False, True)]
    with open(path, "w") as f:
        for name, bpp, kw in scenes:
            sprites, tags = place(8, 64, 64, bpp, **kw), [None] * CACHE_LINES
            lines = range(100, 100 + sprites[0].h)
            print(name, 30, len(sprites), len(lines), file=f)
            for s in sprites:
                print(*(f"{w:08x}" for w in descriptor(s, 100)), file=f)
            print(*(line_clocks(sprites, n, tags, 30)[0] for n in lines), file=f)
    print(f"{path}: {len(scenes)} scenes")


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


def texel(four, fx, fy):
    """The filter: four texels (colour, alpha 0 to 256, additive) and the place between them, 0 to
    255 on each axis. Gives colour times alpha P (to 65,280), alpha S and covering alpha V (to 256)."""
    w = ((256 - fx) * (256 - fy), fx * (256 - fy), (256 - fx) * fy, fx * fy)
    down = lambda n: (n + 32768) >> 16
    return (down(sum(k * c * a for k, (c, a, _) in zip(w, four))),
            down(sum(k * a for k, (_, a, _) in zip(w, four))),
            down(sum(k * a for k, (_, a, add) in zip(w, four) if not add)))


def compose(layers, back):
    """Front to back as the specification does it: colour C, and coverage K of 0 to 256."""
    c, k = 0, 0
    for (p, s, v), tint, alpha, add in layers:
        t = 256 - k
        q = min(255 * s, (p * tint + 64) >> 7)
        c = min(255, c + ((q * alpha * t + (1 << 19)) >> 20))
        if not add:
            k += (v * alpha * t + 2048) >> 12
    return min(255, c + ((back * (256 - k) + 128) >> 8))


def exact(layers, back):
    c, t = 0.0, 1.0
    for four, fx, fy, tint, alpha, add in layers:
        w = ((256 - fx) * (256 - fy), fx * (256 - fy), (256 - fx) * fy, fx * fy)
        p = sum(k * col * a for k, (col, a, _) in zip(w, four)) / 65536 / 256
        s = sum(k * a for k, (_, a, _) in zip(w, four)) / 65536 / 256
        v = sum(k * a for k, (_, a, ad) in zip(w, four) if not ad) / 65536 / 256
        c += t * min(255 * s, p * tint / 128) * alpha / 16
        if not add:
            t *= 1 - v * alpha / 16
    return min(255.0, c + t * back)


def blend():
    rnd = random.Random(7)
    print("Filter, tint and composition against exact arithmetic, in steps of 1/255, 40,000 random dots each")
    for n in (1, 2, 4, 8):
        w = tot = 0
        for _ in range(40000):
            l = [([(rnd.randrange(256), rnd.randrange(257), rnd.random() < 0.1) for _ in range(4)],
                  rnd.randrange(256), rnd.randrange(256), rnd.choice((128, rnd.randrange(256))),
                  rnd.randrange(17), rnd.random() < 0.2) for _ in range(n)]
            b = rnd.randrange(256)
            e = abs(compose([(texel(f, x, y), t, a, d) for f, x, y, t, a, d in l], b) - exact(l, b))
            w = max(w, e)
            tot += e
        print(f"  {n} layers: mean {tot / 40000:4.2f}, worst {w:5.2f}")
    one = lambda four, fx, fy, b: compose([(texel(four, fx, fy), 128, 16, False)], b)
    places = [(0, 0), (1, 255), (128, 128), (255, 255), (77, 200)]
    assert all(one([(v, 256, False)] * 4, x, y, b) == v for v in range(256) for x, y in places for b in (0, 255))
    assert all(one([(v, 0, False)] * 4, x, y, b) == b for v in (0, 255) for x, y in places for b in range(256))
    print("  an even opaque colour stays exact wherever the dot falls, and clear texels leave the background exact")
    q, s, v = texel([(200, 256, False), (0, 0, False)] * 2, 128, 0)
    assert q == 200 * s and s == v == 128
    print("  a clear neighbour thins a texel out and leaves its colour alone")
    assert one([(0, 256, False), (255, 256, False), (255, 256, False), (0, 256, False)], 128, 128, 9) == 128
    print("  a pattern of single black and white dots at half size gives even grey")


if __name__ == "__main__":
    if sys.argv[1:2] == ["rtl"] and len(sys.argv) == 3:
        sys.exit(rtl(sys.argv[2]))
    for name in sys.argv[1:] or ["clocks", "step", "blend"]:
        {"clocks": clocks, "step": step, "blend": blend}[name]()
