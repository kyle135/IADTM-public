#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Scenes for hvl/ss_vdp1_tb.sv (Saturn Gate 6, doc/SS_GATE6.md): command tables and erases,
with what sw/tools/vdp1_ref.py makes of them.

    vdp1_scenes.py DIR [--walks N] [--erases N] [--draws N] [--seed S]

DIR/scenes.txt, a word and hexadecimal numbers on each line:
    w adr data                  a longword of VRAM
    d adr sx sy ux1 uy1 ux3 uy3 lx ly   a drawing command is reached, with these clipping
                                areas and local coordinates in force
    e adr sx sy ...             END is read: run the table and compare
    x tvm ewdr ewlr ewrr n      erase a framebuffer that holds the pattern of DIR/before.bin;
                                it must come out as DIR/erase<n>.bin
    v adr                       character data for the drawings: DIR/chars.bin into VRAM
    p tvm fbcr n                run the table into a framebuffer that holds DIR/before.bin; it
                                must come out as DIR/draw<n>.bin
"""

import argparse
import pathlib
import random
import struct
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import vdp1_ref as ref  # noqa: E402

CHARS = 0x40000                 # character data, up to the CPU's area
CPU_AREA = 0x60000              # the bench's own CPU traffic stays above this
SHADES = CHARS - 0x1000         # Gouraud tables by hand
DRAWS = (0, 1, 2, 4, 5, 6)


def table(rnd, st, length):
    """Random tables along the walk they make; None if it runs into itself."""
    a, back, seen = 0, None, {}
    while True:
        if a in seen:
            return None
        ctrl = rnd.getrandbits(16) & 0x0FF0
        comm = rnd.choice(DRAWS + (8, 9, 10, 8, 9, 10, 3, 7, 11, 12, 13, 14, 15))
        ctrl |= comm | (rnd.random() < 0.2) << 14
        jump = rnd.choice((0, 0, 0, 1, 2, 3))
        link = rnd.randrange(CPU_AREA // 32) * 4 + rnd.randrange(4)
        ctrl |= jump << 12
        if len(seen) >= length:
            ctrl |= 0x8000
        words = [ctrl, link] + [rnd.getrandbits(16) for _ in range(14)]
        seen[a] = words
        st.vram[a:a + 32] = struct.pack(">16H", *words)
        if ctrl >> 15:
            return seen
        after = a + 32
        if jump == 2:
            back = after
        a = (link & ~3) * 8 if jump in (1, 2) else after
        if jump == 3 and back is not None:
            a, back = back, None
        if a >= CPU_AREA:
            return None


def walk(rnd, st, out):
    while True:
        seen = table(rnd, st, rnd.choice((0, 1, 2, 5, 10, 20, 40)))
        if seen:
            break
    for a, words in seen.items():
        data = struct.pack(">16H", *words)
        for k in range(0, 32, 4):
            out.append(f"w {a + k:x} {data[k:k + 4].hex()}")

    def regs():
        return " ".join(f"{v & m:x}" for v, m in
                        zip((*st.sys, *st.user, *st.local),
                            (0x3FF, 0x1FF, 0x3FF, 0x1FF, 0x3FF, 0x1FF, 0x7FF, 0x7FF)))

    class Note:                         # the model's own walk, its drawing written down
        def __init__(self, _, a):
            self.a = a

        def draw(self):
            out.append(f"d {self.a:x} {regs()}")

    part, ref.Part = ref.Part, Note
    try:
        ref.draw(st)
    finally:
        ref.Part = part
    last = [a for a, _, _ in ref.commands(st)][-1]
    out.append(f"e {last:x} {regs()}")


def erases(rnd, count):
    """(tvm, EWLR, EWRR): the corners first, then at random."""
    full = [(0, 0x0000, 0x50DF), (0, 0x0000, 0x50E0), (0, 0x0000, 0x80FF), (1, 0x0000, 0x80FF),
            (2, 0x0000, 0x40FF), (3, 0x0000, 0x41FF), (4, 0x0000, 0x50EF), (0, 0x0000, 0xFFFF),
            (3, 0x0000, 0xFFFF), (0, 0x0000, 0x0000), (2, 0x0203, 0x0203), (3, 0x0203, 0x0203),
            (4, 0x0203, 0x0200), (1, 0x0203, 0x0200), (0, 0x7EFF, 0x80FF), (0, 0x0210, 0x0410),
            (0, 0x0411, 0x1010), (3, 0x7E00, 0xFFFF), (3, 0x3F00, 0x41FF), (0, 0x0100, 0x80FF)]
    yield from full[:count]
    for _ in range(count - len(full)):
        x1, y1 = rnd.randrange(64), rnd.randrange(512 if rnd.random() < 0.3 else 256)
        x3 = rnd.randrange(128) if rnd.random() < 0.3 else min(127, x1 + rnd.randrange(1, 40))
        y3 = rnd.randrange(512) if rnd.random() < 0.3 else min(511, y1 + rnd.randrange(60))
        yield rnd.randrange(5), x1 << 9 | y1, x3 << 9 | y3


class Table:
    """A command table being put together, one command after another."""

    def __init__(self, st, rnd):
        self.st, self.rnd, self.a, self.out = st, rnd, 0, []
        self.used, self.count, self.ntab = set(), 0, 0

    def add(self, comm, mode=0, colr=0, pts=(), end=False, src=0, size=0, grad=0):
        pts = [c & 0xFFFF for p in pts for c in p] + [0] * 8
        words = [comm | end << 15, 0, mode, colr, src // 8, size] + pts[:8] + [grad // 8, 0]
        here, self.a = self.a, self.a + 32
        if not end and self.rnd.random() < 0.2:             # some tables lie elsewhere
            while True:                                     # with room for more after it
                self.a = self.rnd.randrange(64, SHADES // 32 - 300) * 32
                if not any(self.a + 32 * k in self.used for k in range(300)):
                    break
            words[0] |= 0x1000
            words[1] = self.a // 8
        assert here < CHARS and here not in self.used
        self.used.add(here)
        self.count += 1
        data = struct.pack(">16H", *words)
        self.st.vram[here:here + 32] = data
        self.out += [f"w {here + k:x} {data[k:k + 4].hex()}" for k in range(0, 32, 4)]

    def shades(self, *rgb):
        """A Gouraud table of four (R, G, B), its address."""
        a = SHADES + 8 * self.ntab
        self.ntab += 1
        assert a < CHARS
        data = struct.pack(">4H", *(1 << 15 | b << 10 | g << 5 | r for r, g, b in rgb))
        self.st.vram[a:a + 8] = data
        self.out += [f"w {a + k:x} {data[k:k + 4].hex()}" for k in (0, 4)]
        return a

    def clips(self, sys_=(319, 223), user=(0, 0, 0, 0), local=(0, 0)):
        self.add(9, pts=((0, 0), (0, 0), sys_))
        self.add(8, pts=(user[:2], (0, 0), user[2:]))
        self.add(10, pts=(local,))


LINE, POLYLINE, POLYGON = 6, 5, 4
CLIP, OUTER, MESH, PCLP = 0x400, 0x600, 0x100, 0x800


def by_hand(new):
    """Scenes with a purpose: (tvm, fbcr, table)."""
    c = 0x8421
    # figure 6.8's quad, with and without mesh, and 6.9's line and polyline
    t = new()
    t.clips()
    t.add(POLYGON, 0, c, ((1, 9), (5, 3), (14, 6), (8, 12)))
    t.add(POLYGON, MESH, c, ((41, 9), (45, 3), (54, 6), (48, 12)))
    t.add(LINE, MESH, c, ((61, 10), (70, 19)))
    t.add(POLYLINE, MESH, c, ((81, 10), (90, 19), (99, 10), (90, 1)))
    yield 0, 0, t
    # the BIOS's highlight, edge and corner touching polygons, single dots
    t = new()
    t.clips()
    t.add(POLYGON, 0xC0, 0xA10E, ((48, 40), (96, 40), (96, 56), (48, 56)))
    for k, p in enumerate(((0, 0), (319, 0), (319, 223), (0, 223), (320, 5), (5, 224), (-1, 9))):
        t.add(POLYGON, 0, 0x8000 + k, (p,) * 4)
        t.add(LINE, 0, 0x9000 + k, (p, p))
    t.add(POLYGON, 0, 0x83E0, ((-5, 100), (5, 100), (5, 110), (-5, 110)))
    t.add(POLYGON, 0, 0x83E1, ((314, 100), (325, 100), (325, 110), (314, 110)))
    yield 0, 0, t
    # every direction and slope, lines and polygons two dots wide
    t = new()
    t.clips()
    k = 0
    for dx, dy in ((9, 0), (9, 3), (9, 9), (3, 9), (0, 9), (-3, 9), (-9, 9), (-9, 3), (-9, 0),
                   (-9, -3), (-9, -9), (-3, -9), (0, -9), (3, -9), (9, -9), (9, -3), (9, 4), (4, 9)):
        x, y = 30 + 24 * (k % 12), 20 + 24 * (k // 12)
        t.add(LINE, 0, 0x8100 + k, ((x, y), (x + dx, y + dy)))
        t.add(POLYGON, 0, 0x8200 + k, ((x, y + 60), (x + dx, y + 60 + dy),
                                       (x + dx + 2, y + 61 + dy), (x + 2, y + 61)))
        k += 1
    yield 0, 0, t
    # corners in any order: turned over, crossed, three alike, flat
    t = new()
    t.clips()
    q = ((20, 20), (60, 25), (55, 60), (25, 50))
    for k, o in enumerate(((0, 1, 2, 3), (3, 2, 1, 0), (0, 2, 1, 3), (1, 1, 2, 3), (0, 0, 0, 2),
                           (0, 1, 0, 1), (0, 3, 2, 1), (2, 0, 3, 1))):
        t.add(POLYGON, 0, 0x8300 + k, [(q[i][0] + 60 * (k % 4), q[i][1] + 70 * (k // 4)) for i in o])
    yield 0, 0, t
    # clipping: pre-clipping each way, on and off, user areas inside and outside
    t = new()
    t.clips((199, 149), (40, 30, 120, 90))
    for k, (p, r) in enumerate((((-20, 5), (50, 5)), ((50, 6), (-20, 6)), ((230, 7), (50, 7)),
                                ((9, -30), (9, 40)), ((10, 180), (10, 40)), ((-20, 12), (230, 12)),
                                ((-9, -9), (30, 30)), ((220, 20), (180, 60)), ((-50, 70), (300, 80)))):
        for pclp in (0, PCLP):
            t.add(LINE, pclp, 0x8400 + k, (p, r))
            t.add(LINE, pclp | CLIP, 0x8410 + k, [(x + 45, y + 40) for x, y in (p, r)])
            t.add(LINE, pclp | OUTER, 0x8420 + k, [(x + 30, y + 80) for x, y in (p, r)])
    t.add(POLYGON, CLIP, 0x8500, ((30, 20), (130, 50), (110, 100), (20, 80)))
    t.add(POLYGON, OUTER, 0x8501, ((30, 20), (130, 50), (110, 100), (20, 80)))
    yield 0, 0, t
    # a user area turned inside out holds nothing, so its outside is everything
    t = new()
    t.clips((199, 149), (120, 30, 40, 90))
    t.add(POLYGON, CLIP, 0x8500, ((30, 20), (130, 50), (110, 100), (20, 80)))
    t.add(POLYGON, OUTER, 0x8501, ((60, 20), (160, 50), (140, 100), (50, 80)))
    yield 0, 0, t
    # local coordinates and corners at the ends of their range
    t = new()
    t.clips((511, 255), local=(1023, -900))
    t.add(LINE, 0, 0x8600, ((-1024, 1023), (0, 1023)))
    t.add(LINE, 0, 0x8601, ((1023, 900), (-1024, 1023)))
    t.add(LINE, 0, 0x8602, ((1023, 1023), (-1024, 800)))
    t.add(POLYLINE, 0, 0x8603, ((-1000, 920), (-900, 930), (-600, 1023), (-1024, 1000)))
    t.clips((511, 255), local=(-1000, 1023))
    t.add(LINE, 0, 0x8604, ((1023, 1023), (1023, -1024)))
    t.add(LINE, 0, 0x8605, ((-1024, -1024), (1023, -990)))
    yield 0, 0, t
    # each framebuffer shape, past its edges, and one field's lines only
    for tvm, fbcr in ((0, 0), (1, 0), (2, 0), (3, 0), (4, 0), (0, 8), (0, 12), (1, 12), (4, 8)):
        t = new()
        t.clips((1023, 511), (100, 50, 900, 400))
        t.add(POLYGON, 0, 0x87A5, ((480, 200), (560, 210), (550, 300), (470, 290)))
        t.add(POLYGON, MESH, 0x865A, ((980, 230), (1040, 240), (1030, 270), (970, 265)))
        t.add(POLYGON, CLIP, 0x8111, ((60, 480), (200, 490), (190, 530), (70, 520)))
        t.add(LINE, 0, 0x8222, ((0, 0), (1023, 511)))
        t.add(LINE, OUTER, 0x8333, ((1023, 0), (0, 511)))
        t.add(POLYLINE, 0, 0x8444, ((10, 10), (30, 12), (28, 40), (8, 33)))
        yield tvm, fbcr, t


NORMAL, SCALED, DISTORTED = 0, 1, 2
HFLIP, VFLIP = 0x10, 0x20
HSS, ECD, SPD = 0x1000, 0x80, 0x40
PLAIN, CODED, NOISE = CHARS + 0x8000, CHARS + 0x10000, CHARS        # kinds of data


def characters(rnd):
    """Character data: noise; without end codes; with some end codes and transparent dots."""
    noise = bytes(rnd.getrandbits(8) for _ in range(0x8000))
    plain = bytes(rnd.randrange(15) << 4 | rnd.randrange(15) for _ in range(0x8000))
    coded = bytearray(rnd.randrange(1, 15) << 4 | rnd.randrange(1, 15) for _ in range(0x10000))
    for k in range(0, 0x10000, 2):
        r = rnd.random()
        if r < 0.03:
            coded[k:k + 2] = rnd.choice((b"\x7f\xff", b"\xff\x12", b"\x34\xff", b"\xff\xff", b"\xf1\x23", b"\x45\x6f"))
        elif r < 0.10:
            coded[k:k + 2] = rnd.choice((b"\0\0", b"\0\x21", b"\x43\0", b"\x50\x11"))
    return noise + plain + bytes(coded)


def size(w, h):
    return w // 8 << 8 | h


def sprites_by_hand(new):
    """Sprite scenes with a purpose."""
    modes = [m << 3 for m in range(8)]
    # every colour mode, flip, with and without SPD and ECD; a look-up table
    for src in (PLAIN, CODED, NOISE):
        t = new()
        t.clips()
        for m in range(8):
            for f in range(4):
                for k, bits in enumerate((0, SPD, ECD, SPD | ECD)):
                    t.add(f << 4, modes[m] | bits, (CHARS + 0x100 * m) // 8 if m == 1 else 0x9A57,
                          ((4 + 20 * (4 * (m % 4) + f), 4 + 24 * k + 110 * (m // 4)),),
                          src=src + 0x420 * m, size=size(16, 20))
        yield 0, 0, t
    # zoom points, sizes of 0, less than 0, less and more than the pattern
    for hss in (0, HSS):
        for eos in (0, 0x10):
            t = new()
            t.clips()
            n = 0
            for zp in (0, 5, 6, 7, 9, 10, 11, 13, 14, 15):
                for w, h in ((8, 5), (23, 40), (24, 24), (12, 11), (11, 1), (0, 0), (-9, -13), (63, 9)):
                    x, y = 20 + 30 * (n % 10), 14 + 26 * (n // 10)
                    b = (x + w, y + h) if zp == 0 else (w, h)
                    t.add(SCALED | zp << 8 | (n % 4) << 4, hss | (2 + n % 4) << 3 | (n % 3 == 0) * ECD, 0xB700,
                          ((x, y), (0, 0) if zp == 0 else b, b), src=CODED + 0x300 * (n % 20), size=size(24, 24))
                    n += 1
            yield 0, eos, t
    # a row of every length from a pattern of each width, both ways, level and upright
    for mode in (0, HSS, HSS | ECD, ECD):
        t = new()
        t.clips()
        for n in range(1, 40):
            w = 8 * (1 + n % 4)
            t.add(DISTORTED | (n & 1) << 4, mode | 4 << 3, 0xC500, ((5, 4 + 5 * n), (4 + n, 4 + 5 * n)) * 2,
                  src=CODED + 0x40 * n, size=size(w, 1))
            t.add(DISTORTED | (n & 1) << 4, mode | PCLP | 2 << 3, 0xC500,
                  ((90 + n, 4 + 5 * n), (91, 4 + 5 * n)) * 2, src=CODED + 0x40 * n, size=size(w, 1))
            t.add(DISTORTED, mode, 0xC510, ((160 + 4 * n, 5), (160 + 4 * n, 4 + 2 * n)) * 2,
                  src=CODED + 0x40 * n, size=size(w, 1))
        yield 0, 0, t
    # lines that pre-clipping turns round, across each edge: other end codes, other rounding
    t = new()
    t.clips((199, 149), (40, 30, 120, 90))
    n = 0
    for pclp in (0, PCLP):
        for f in (0, HFLIP):
            for (p, q) in (((-17, 10), (40, 10)), ((230, 20), (170, 20)), ((-30, 30), (-5, 30)),
                           ((20, -19), (20, 35)), ((30, 170), (30, 100)), ((-21, 12), (9, 50))):
                for hss in (0, HSS, ECD):
                    d = (3 * (n % 5), 9 * (n // 8 % 8)) if p[1] == q[1] else (4 * (n % 9), 0)
                    t.add(DISTORTED | f, pclp | hss | 3 << 3, 0x9080,
                          [(a[0] + d[0] * (p[0] == q[0]), a[1] + d[1]) for a in (p, q, q, p)],
                          src=CODED + 0x80 * n, size=size(16 + 8 * (n % 6), 1 + n % 3))
                    # 16 colours from noise: most rows have two end codes, met from either side
                    t.add(DISTORTED | f, pclp | hss, 0x9080,
                          [(a[0] + 4 + d[0] * (p[0] == q[0]), a[1] + 4 + d[1]) for a in (p, q, q, p)],
                          src=NOISE + 0x80 * n, size=size(16 + 8 * (n % 6), 1 + n % 3))
                    n += 1
    yield 0, 0, t
    # mirrored rows of noise that end in the middle of 8 bytes: an end code there isn't the row's
    t = new()
    t.clips()
    for n in range(30):
        t.add(HFLIP, n % 2 << 3, CHARS // 8, ((4 + 60 * (n % 5), 4 + 34 * (n // 5)),),
              src=NOISE + 0x80 * n, size=size(8 + 16 * (n % 3), 32))
    yield 0, 0, t
    # short rows that start one dot outside, so drawn from their far end: every way to shrink
    t = new()
    t.clips((199, 199))
    for n in range(2, 34):
        for k, w in enumerate((8, 16, 24, 40)):
            x, y = (-1, 2 + 5 * n + k) if k < 2 else (200, 2 + 5 * n + k)
            q = n - 2 if k < 2 else 201 - n
            t.add(DISTORTED | (n & 1) << 4, 4 << 3 | SPD | ECD, 0xC500, ((x, y), (q, y), (q, y), (x, y)),
                  src=PLAIN + 0x40 * n + 8 * k, size=size(w, 1))
    yield 0, 0, t
    # turned, crossed, mirrored, drawn over each other dot by dot, with clipping and mesh
    for src in (PLAIN, CODED):
        t = new()
        t.clips((319, 223), (60, 40, 250, 180))
        for k, (bits, q) in enumerate((
                (0, ((20, 10), (80, 30), (60, 90), (5, 70))), (MESH, ((100, 10), (160, 30), (140, 90), (85, 70))),
                (CLIP, ((30, 100), (110, 90), (20, 170), (120, 200))), (OUTER, ((130, 100), (230, 110), (300, 215), (140, 160))),
                (HSS, ((200, 10), (215, 80), (290, 60), (250, 5))), (0, ((260, 100), (261, 100), (310, 190), (250, 190))),
                (0, ((170, 60), (171, 61), (172, 62), (170, 63))), (0, ((200, 120), (200, 120), (260, 200), (180, 180))))):
            t.add(DISTORTED | (k & 3) << 4, bits | (k % 6) << 3, (CHARS + 0x200) // 8, q,
                  src=src + 0x800 * k, size=size(8 * (1 + k), 60))
        yield 0, 0, t
    # the largest, rows of 1,008 bytes; sizes of 0; a pattern that ends past the top of VRAM
    t = new()
    t.clips((511, 255))
    t.add(NORMAL, 5 << 3 | ECD, 0, ((3, 1),), src=CHARS, size=size(504, 120))
    t.add(SCALED, 5 << 3, 0, ((5, 130), (0, 0), (500, 250)), src=CODED + 0x20, size=size(504, 60))
    yield 0, 0, t
    t = new()
    t.clips()
    for s in (size(0, 9), size(16, 0), 0):
        t.add(NORMAL, 0, 0x9990, ((30, 30),), src=CHARS, size=s)
        t.add(DISTORTED, 0, 0x9990, ((30, 30), (60, 30), (60, 60), (30, 60)), src=CHARS, size=s)
    t.add(NORMAL, 4 << 3 | ECD | SPD, 0x9900, ((40, 40),), src=0x7FFE0, size=size(16, 4))
    yield 0, 0, t
    # 8 bits a dot, double density
    for tvm, fbcr in ((1, 0), (3, 0), (0, 8), (1, 12)):
        t = new()
        t.clips((1023, 511))
        for m in range(5):
            t.add(SCALED | 5 << 8, m << 3, (CHARS + 0x300) // 8, ((20 + 80 * m, 30 + 40 * m), (61, 47)),
                  src=CODED + 0x500 * m, size=size(32, 32))
        yield tvm, fbcr, t


GOURAUD, MSBON = 4, 0x8000


def colours_by_hand(new):
    """Colour calculation and MSB on, over a framebuffer whose dots have their MSB set or not."""
    lo, hi, mid = (0, 0, 0), (31, 31, 31), (16, 16, 16)
    # every calculation on polygons, a polyline and a line, colours with and without MSB, drawn
    # twice over each other so the second meets the first
    for mesh in (0, MESH):
        t = new()
        t.clips()
        g = [t.shades(hi, lo, (31, 0, 16), mid), t.shades((3, 9, 27), (16, 20, 12), lo, (31, 31, 0))]
        for c in range(8):
            for k, colr in enumerate((0xFC1F, 0x7FE0, 0x8000 | 21 << 10 | 9 << 5 | 30, 0x0421)):
                x, y = 6 + 39 * c, 4 + 54 * k
                q = ((x, y), (x + 30, y + 4), (x + 26, y + 40), (x + 2, y + 33))
                t.add(POLYGON, mesh | c, colr, q, grad=g[k & 1])
                t.add(POLYGON, mesh | c, colr ^ 0x8000, [(a + 9, b + 7) for a, b in q], grad=g[~k & 1])
                t.add(POLYLINE, mesh | c, colr ^ 0x1234, [(a + 2, b + 11) for a, b in q], grad=g[k & 1])
                t.add(LINE, c, colr, ((x, y + 47), (x + 35, y + 44)), grad=g[0])
        yield 0, 0, t
    # Gouraud: edges shorter than the steps between their shades, long lines, clamping, a line
    # turned round by pre-clipping, crossed corners
    t = new()
    t.clips((199, 149))
    g = [t.shades(hi, lo, hi, lo), t.shades(lo, hi, (0, 31, 9), (31, 2, 30)), t.shades(mid, mid, mid, mid),
         t.shades((1, 30, 15), (30, 1, 17), (7, 7, 25), (25, 25, 7))]
    for k in range(4):
        x = 8 + 48 * k
        t.add(POLYGON, GOURAUD, 0x8000 | rnd_colour(k), ((x, 4), (x + 3, 4), (x + 3, 6), (x, 6)), grad=g[k])
        t.add(POLYGON, GOURAUD | 2, 0xFFFF if k & 1 else 0x8000, ((x, 10), (x + 40, 12), (x + 30, 60), (x + 4, 50)), grad=g[k])
        t.add(LINE, GOURAUD, 0x8000 | 16 << 10 | 16 << 5 | 16, ((x, 64 + k), (x + 1, 64 + k)), grad=g[k])
        t.add(LINE, GOURAUD, 0x8210, ((-30, 70 + 3 * k), (x + 20, 70 + 3 * k)), grad=g[k])
        t.add(LINE, GOURAUD | PCLP, 0x8210, ((-30, 72 + 3 * k), (x + 20, 72 + 3 * k)), grad=g[k])
        t.add(LINE, GOURAUD, 0xC631, ((300, 85 + k), (5 + 40 * k, 85 + k)), grad=g[k])
        t.add(POLYGON, GOURAUD | 3, 0x9CE7, ((x, 100), (x + 40, 140), (x + 40, 100), (x, 140)), grad=g[k])
        t.add(POLYLINE, GOURAUD | 2, 0xA529, ((x, 95), (x + 44, 96), (x + 44, 148), (x + 1, 149)), grad=g[3 - k])
    yield 0, 0, t
    # sprites: each calculation in each colour mode, transparent dots and end codes, overlapping
    for src in (CODED, NOISE):
        t = new()
        t.clips()
        g = [t.shades(hi, lo, (5, 20, 31), mid), t.shades((31, 0, 0), (0, 31, 0), (0, 0, 31), lo)]
        for c in range(8):
            for m in range(6):
                x, y = 4 + 39 * c, 4 + 36 * m
                bits = (SPD if src == NOISE else 0) | (ECD if m & 1 else 0)
                t.add(DISTORTED | (c & 3) << 4, c | m << 3 | bits, (CHARS + 0x100 * m) // 8 if m == 1 else 0x8A57,
                      ((x, y), (x + 30, y + 2), (x + 27, y + 30), (x + 1, y + 25)),
                      src=src + 0x300 * m + 0x40 * c, size=size(16, 16), grad=g[m & 1])
                t.add(SCALED | 10 << 8, c | m << 3, 0x9C00 if m != 1 else (CHARS + 0x100) // 8,
                      ((x + 20, y + 20), (18, 12)), src=src + 0x80 * c, size=size(24, 9), grad=g[~m & 1])
        yield 0, 0, t
    # MSB on, and calculation where it does nothing: 8 bits a dot, both depths, double density
    for tvm, fbcr in ((0, 0), (1, 0), (3, 0), (0, 12), (2, 8), (4, 0)):
        t = new()
        t.clips((1023, 511), (300, 100, 700, 300))
        g = t.shades(hi, lo, hi, lo)
        t.add(POLYGON, MSBON, 0x1234, ((10, 10), (300, 20), (250, 200), (20, 150)))
        t.add(POLYGON, MSBON | MESH | 3, 0x1234, ((400, 10), (600, 20), (550, 200), (420, 150)))
        t.add(LINE, MSBON | OUTER, 0, ((0, 250), (1023, 260)))
        t.add(POLYLINE, MSBON | GOURAUD, 0x8000, ((700, 300), (900, 310), (880, 480), (710, 470)), grad=g)
        t.add(DISTORTED, MSBON | 4 << 3, (CHARS + 0x100) // 8, ((30, 300), (200, 310), (190, 480), (40, 470)),
              src=CODED, size=size(32, 32))
        for c in range(1, 8):
            t.add(POLYGON, c, 0x8000 | 0x1F << (5 * (c % 3)), ((620 + 40 * c, 30), (650 + 40 * c, 30), (650 + 40 * c, 90),
                                                                (620 + 40 * c, 90)), grad=g)
            t.add(NORMAL, c | 4 << 3, 0x9900, ((40 * c, 220),), src=NOISE + 0x100 * c, size=size(32, 20), grad=g)
        yield tvm, fbcr, t


def rnd_colour(k):
    return (7 * k + 3) % 32 << 10 | (13 * k + 5) % 32 << 5 | (29 * k + 1) % 32


def at_random(rnd, new):
    t = new()
    tvm, fbcr = rnd.choice((0, 0, 0, 1, 2, 3, 4)), rnd.choice((0, 0, 0, 8, 12)) | rnd.choice((0, 0x10))
    wide = 1023 if tvm == 1 else 511
    sys_ = rnd.choice(((319, 223), (351, 239), (wide, 255), (rnd.randrange(wide + 1), rnd.randrange(512))))
    box = [rnd.randrange(400), rnd.randrange(256), rnd.randrange(400), rnd.randrange(256)]
    if rnd.random() < 0.8:
        box = [min(box[0], box[2]), min(box[1], box[3]), max(box[0], box[2]), max(box[1], box[3])]
    local = rnd.choice(((0, 0), (sys_[0] // 2, sys_[1] // 2), (rnd.randrange(-300, 300), rnd.randrange(-300, 300))))
    t.clips(sys_, tuple(box), local)
    for _ in range(rnd.randrange(1, 9)):
        comm = rnd.choice((LINE, POLYLINE, POLYGON, POLYGON, NORMAL, SCALED, SCALED, DISTORTED, DISTORTED))
        textured = comm < 4
        w, h = 8 * rnd.choice((1, 2, 2, 3, 4, 5, 8, 13, 30)), rnd.choice((1, 7, 8, 16, 16, 31, 64, 200))
        src = CHARS + 32 * rnd.randrange(0x800)
        mode = rnd.choice((0, 0, CLIP, OUTER)) | rnd.choice((0, 0, 0, MESH)) | rnd.choice((0, PCLP))
        while True:
            r = rnd.choice((3, 12, 40, 120, 120, 1100))
            x, y = (rnd.randrange(-20, sys_[0] + 21) - local[0], rnd.randrange(-20, sys_[1] + 21) - local[1])
            pts = [(max(-1024, min(1023, x + rnd.randint(-r, r))),
                    max(-1024, min(1023, y + rnd.randint(-r, r)))) for _ in range(4)]
            if rnd.random() < 0.25:                         # level and upright edges
                pts[1], pts[3] = (pts[1][0], pts[0][1]), (pts[0][0], pts[3][1])
            a, b, c, d = pts
            lines = max(ref.length(a, d), ref.length(b, c))
            if comm in (NORMAL, SCALED) or not (comm == POLYGON or textured) or \
                    lines * max(ref.length(a, b), ref.length(d, c)) < 40000:
                break
        ctrl = comm
        if textured:
            mode |= rnd.choice((0, 0, HSS)) | rnd.choice((0, ECD)) | rnd.choice((0, 0, SPD)) | rnd.randrange(8) << 3
            ctrl |= rnd.randrange(4) << 4
        if comm == SCALED:
            zp = rnd.choice((0, 0, 5, 6, 7, 9, 10, 11, 13, 14, 15))
            ctrl |= zp << 8
            r = rnd.choice((6, 30, 90))
            if zp:
                pts[1] = (rnd.randint(-r // 4, r), rnd.randint(-r // 4, r))
            else:
                pts[2] = (max(-1024, min(1023, pts[0][0] + rnd.randint(-r, 2 * r))),
                          max(-1024, min(1023, pts[0][1] + rnd.randint(-r, 2 * r))))
        mode |= rnd.choice((0, 0, 0, 1, 2, 3, 3, 4, 4, 5, 6, 7, 7)) | (rnd.random() < 0.1) * MSBON
        t.add(ctrl, mode, rnd.randrange(CHARS // 8, CPU_AREA // 8) if mode >> 3 & 7 == 1 and textured
              else rnd.getrandbits(16), pts, src=src, size=size(w, h),
              grad=CHARS + 8 * rnd.randrange((CPU_AREA - CHARS) // 8))
    return tvm, fbcr, t


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dir", type=pathlib.Path)
    ap.add_argument("--walks", type=int, default=300)
    ap.add_argument("--erases", type=int, default=60)
    ap.add_argument("--draws", type=int, default=100)
    ap.add_argument("--seed", type=int, default=1)
    a = ap.parse_args()
    rnd = random.Random(a.seed)
    a.dir.mkdir(parents=True, exist_ok=True)
    st, out = ref.State(), []
    for _ in range(a.walks):
        walk(rnd, st, out)
    before = bytes(rnd.getrandbits(8) for _ in range(ref.FB_BYTES))
    (a.dir / "before.bin").write_bytes(before)
    for n, (tvm, left, right) in enumerate(erases(rnd, a.erases)):
        st.fb[:] = before
        ewdr = rnd.getrandbits(16)
        for reg, v in ((ref.TVMR, tvm), (ref.EWDR, ewdr), (ref.EWLR, left), (ref.EWRR, right)):
            st.w(reg, v)
        ref.erase(st)
        (a.dir / f"erase{n}.bin").write_bytes(st.fb)
        out.append(f"x {tvm:x} {ewdr:x} {left:x} {right:x} {n:x}")
    def new():
        return Table(st, rnd)
    hand = list(by_hand(new)) + list(sprites_by_hand(new)) + list(colours_by_hand(new)) if a.draws else []
    chars = characters(rnd)
    (a.dir / "chars.bin").write_bytes(chars)
    st.vram[CHARS:CPU_AREA] = chars
    st.vram[0x7FFE0:] = chars[:32]
    out.append(f"v {CHARS:x}")
    for n in range(len(hand) + a.draws):
        tvm, fbcr, t = hand[n] if n < len(hand) else at_random(rnd, new)
        if n < len(hand):                       # put its tables back: others came since
            for line in t.out:
                adr, data = line.split()[1:]
                st.vram[int(adr, 16):int(adr, 16) + 4] = bytes.fromhex(data)
        t.add(0, end=True)
        assert sum(1 for _ in ref.commands(st)) == t.count      # every command is reached
        st.fb[:] = before
        st.w(ref.TVMR, tvm)
        st.w(ref.FBCR, fbcr)
        ref.draw(st)
        (a.dir / f"draw{n}.bin").write_bytes(st.fb)
        out += t.out + [f"p {tvm:x} {fbcr:x} {n:x}"]
    (a.dir / "scenes.txt").write_text("\n".join(out) + "\n")
    print(f"{a.walks} walks ({sum(o[0] == 'd' for o in out)} drawing commands), {a.erases} erases, "
          f"{len(hand)} drawings by hand and {a.draws} at random")


if __name__ == "__main__":
    main()
