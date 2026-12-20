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

CPU_AREA = 0x60000              # the bench's own CPU traffic stays above this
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

    def add(self, comm, mode=0, colr=0, pts=(), end=False):
        pts = [c & 0xFFFF for p in pts for c in p] + [0] * 8
        words = [comm | end << 15, 0, mode, colr, 0, 0] + pts[:8] + [0, 0]
        here, self.a = self.a, self.a + 32
        if not end and self.rnd.random() < 0.2:             # some tables lie elsewhere
            self.a = self.rnd.randrange(64, CPU_AREA // 32 - 64) * 32
            words[0] |= 0x1000
            words[1] = self.a // 8
        assert here < CPU_AREA
        data = struct.pack(">16H", *words)
        self.st.vram[here:here + 32] = data
        self.out += [f"w {here + k:x} {data[k:k + 4].hex()}" for k in range(0, 32, 4)]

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


def at_random(rnd, new):
    t = new()
    tvm, fbcr = rnd.choice((0, 0, 0, 1, 2, 3, 4)), rnd.choice((0, 0, 0, 8, 12))
    wide = 1023 if tvm == 1 else 511
    sys_ = rnd.choice(((319, 223), (351, 239), (wide, 255), (rnd.randrange(wide + 1), rnd.randrange(512))))
    box = [rnd.randrange(400), rnd.randrange(256), rnd.randrange(400), rnd.randrange(256)]
    if rnd.random() < 0.8:
        box = [min(box[0], box[2]), min(box[1], box[3]), max(box[0], box[2]), max(box[1], box[3])]
    local = rnd.choice(((0, 0), (sys_[0] // 2, sys_[1] // 2), (rnd.randrange(-300, 300), rnd.randrange(-300, 300))))
    t.clips(sys_, tuple(box), local)
    for _ in range(rnd.randrange(1, 9)):
        comm = rnd.choice((LINE, POLYLINE, POLYGON, POLYGON, POLYGON))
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
            if comm != POLYGON or lines * max(ref.length(a, b), ref.length(d, c)) < 40000:
                break
        t.add(comm, mode, rnd.getrandbits(16), pts)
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
    hand = list(by_hand(new)) if a.draws else []
    for n in range(len(hand) + a.draws):
        tvm, fbcr, t = hand[n] if n < len(hand) else at_random(rnd, new)
        if n < len(hand):                       # put its tables back: others came since
            for line in t.out:
                adr, data = line.split()[1:]
                st.vram[int(adr, 16):int(adr, 16) + 4] = bytes.fromhex(data)
        t.add(0, end=True)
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
