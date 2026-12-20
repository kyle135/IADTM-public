#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Scenes for hvl/ss_vdp1_tb.sv (Saturn Gate 6, doc/SS_GATE6.md): command tables and erases,
with what sw/tools/vdp1_ref.py makes of them.

    vdp1_scenes.py DIR [--walks N] [--erases N] [--seed S]

DIR/scenes.txt, a word and hexadecimal numbers on each line:
    w adr data                  a longword of VRAM
    d adr sx sy ux1 uy1 ux3 uy3 lx ly   a drawing command is reached, with these clipping
                                areas and local coordinates in force
    e adr sx sy ...             END is read: run the table and compare
    x tvm ewdr ewlr ewrr n      erase a framebuffer that holds the pattern of DIR/before.bin;
                                it must come out as DIR/erase<n>.bin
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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dir", type=pathlib.Path)
    ap.add_argument("--walks", type=int, default=300)
    ap.add_argument("--erases", type=int, default=60)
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
    (a.dir / "scenes.txt").write_text("\n".join(out) + "\n")
    print(f"{a.walks} walks ({sum(o[0] == 'd' for o in out)} drawing commands), {a.erases} erases")


if __name__ == "__main__":
    main()
