#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The scenes of sw/budget/budget.c, and what the sprite engine's clock budget expects of them.

  budget_scenes.py art <directory>       art.bin, the scenes for the DDR
  budget_scenes.py check <result file>   holds the board's STAT_LINE against sprite_engine_budget.py

The result file is the DDR from H'4080000 on, as little-endian words. Scenes without textures take the same clocks whatever
the memory does, so they have to be equal. The others depend on the clocks from a read's address to its first beat, which
the budget takes as given: the check looks for the delay at which the budget gives each scene's count, and that delay has to
be about the same for all."""
import os, struct, sys
from concurrent.futures import ProcessPoolExecutor, as_completed
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../../graphics/sprite_engine/scripts"))
import sprite_engine_budget as b

DDR, LINE, DELAYS = 0x4000000, b.LINE_CLOCKS, range(13, 70, 8)   # These first, then closer about the best


class Solid(b.Sprite):
    """A box of one colour: no texels, so no reads."""
    def dots(self, line):
        d = super().dots(line)
        return d and [set()] * len(d)


def solids(n, w, h):
    s = b.place(n, w, h, 8)
    for x in s: x.__class__ = Solid
    return s


def scenes():
    full = lambda bpp, k=0, **kw: b.Sprite(0, 100, 640, 32, bpp, 0x800000 + k * 0x101540, **kw)
    out = [("128 boxes of 8x8", solids(128, 8, 8)), ("96 boxes of 16x16", solids(96, 16, 16)), ("64 boxes of 32x32", solids(64, 32, 32)),
           ("20 boxes of 100x100", solids(20, 100, 100)), ("1 box of 640x32", solids(1, 640, 32)),
           ("80 of 32x32, 8 bpp", b.place(80, 32, 32, 8)), ("96 of 16x16, 4 bpp", b.place(96, 16, 16, 4)), ("128 of 8x8, 4 bpp", b.place(128, 8, 8, 4)),
           ("background and 64 of 32x32, 8 bpp", b.place(64, 32, 32, 8) + [full(8)]),
           ("background and 64 of 32x32, 16 bpp", b.place(64, 32, 32, 16) + [full(16)]),
           ("background and 32 of 32x32, 32 bpp", b.place(32, 32, 32, 32) + [full(32)]),
           ("3 backgrounds and 24 of 32x32, 8 bpp", b.place(24, 32, 32, 8) + [full(8, k) for k in range(3)]),
           ("the same in blocks", b.place(24, 32, 32, 8, block=True) + [full(8, k, block=True) for k in range(3)])]
    for bpp in b.BLOCK:
        for block in (False, True):
            for ang in b.TURNS:
                out.append((f"8 of 64x64, {bpp} bpp, {ang:.0f} deg, {'blocks' if block else 'rows'}", b.place(8, 64, 64, bpp, angle=ang, block=block)))
            for what, kw in b.SIZES:
                out.append((f"8 of 64x64, {bpp} bpp, {what}, smooth, {'blocks' if block else 'rows'}", b.place(8, 64, 64, bpp, block=block, smooth=True, **kw)))
        for what, kw in b.SIZES:
            if what != "size 1, 45 deg": out.append((f"8 of 64x64, {bpp} bpp, {what}, blocks", b.place(8, 64, 64, bpp, block=True, **kw)))
    return out


def words(s):
    w = b.descriptor(s, 0) + [0, 0]
    if isinstance(s, Solid): w[0] = w[0] & ~0x700 | 4 << 8
    assert s.adr < 0x3F00000
    w[4] += DDR                             # A multiple of the cache's size, so the same places in it
    return w


class Drawn:
    """A sprite whose dots are worked out once: they are the same at every delay."""
    def __init__(self, s, lines): self.lines = {y: s.dots(y) for y in lines}
    def dots(self, line): return self.lines[line]


def expected(job):
    """At each delay the busiest line and its clocks: the first of those that take the most, as the engine has it."""
    n, delays = job
    lines = range(100, 100 + max(s.h for s in ALL[n][1]))
    sprites, out = [Drawn(s, lines) for s in ALL[n][1]], {}
    for delay in delays:
        tags, most, at = [None] * b.CACHE_LINES, 0, 0
        for y in lines:
            c = b.line_clocks(sprites, y, tags, delay)[0]
            if c > most: most, at = c, y
        out[n, delay] = most, at
    return out


ALL = scenes()


def check(path):
    data = open(path, "rb").read()
    w = struct.unpack(f"<{len(data) // 4}I", data[:len(data) // 4 * 4])
    done, count, pictures, first = w[:4]
    if done != 0x42554447: sys.exit("the program hasn't got to its end")
    got = {}
    for k in range(count):
        v = w[4 + 2 * pictures * k:4 + 2 * pictures * (k + 1)]
        c = sorted(v[0::2], key=lambda x: x & 0xFFFF)
        got[first + k] = c[0] & 0xFFFF, c[len(c) // 2] & 0xFFFF, c[-1] & 0xFFFF, c[-1] >> 16, max(v[1::2])
    is_solid = lambda n: isinstance(ALL[n][1][0], Solid)
    late = [n for n in got if got[n][4] or got[n][2] >= LINE]
    fits = [n for n in got if not is_solid(n) and n not in late]
    table = {}
    off = lambda n, d: (got[n][1] - table[n, d][0]) / table[n, d][0]
    mean = lambda d: sum(abs(off(n, d)) for n in fits) / len(fits)
    with ProcessPoolExecutor(min(12, os.cpu_count())) as pool:  # unlike a Pool it stops with an error if a worker dies, rather than wait for ever
        def fill(some, delays):
            jobs = [(n, [d for d in delays if (n, d) not in table]) for n in some]
            for t in as_completed([pool.submit(expected, j) for j in jobs if j[1]]): table.update(t.result())
        fill([n for n in got if is_solid(n)], [30])
        best = 30
        if fits:
            fill(fits, DELAYS)
            best = min(DELAYS, key=mean)
            for step in (4, 2, 1):
                near = [best - step, best, best + step]
                fill(fits, near)
                best = min(near, key=mean)
        fill(late, [best])
    bad = 0
    for n, (low, mid, high, at, lost) in got.items():
        want, line = table[n, 30 if is_solid(n) else best]
        if is_solid(n):  ok, say = low == high == want and at == line and not lost, ""
        elif n in late:  ok, say = want > LINE - 200, "   lines too long, as the budget says" if want > LINE else "   lines too long"
        else:            ok, say = abs(off(n, best)) < 0.05, f"   {100 * off(n, best):+.2f}%"
        bad += not ok
        print(f"{n:3d} {ALL[n][0]:50s} {low:5d} {mid:5d} {high:5d} on line {at:3d}, lost {lost >> 16}/{lost & 0xFFFF:<3d} budget {want:5d} on line {line:3d}{say}{'' if ok else '   WRONG'}")
    print("columns: fewest, middle and most clocks of the pictures, where the most were, lines with too many sprites / not finished")
    if fits:
        worst = max(fits, key=lambda n: abs(off(n, best)))
        print(f"{len(fits)} scenes with textures: the budget fits best with {best} clocks to a read's first beat: {100 * mean(best):.2f}% off on average, "
              f"at most {100 * abs(off(worst, best)):.2f}% ({ALL[worst][0]}); {sum(got[n][1] == table[n, best][0] for n in fits)} equal to the clock")
    print(f"{count} scenes, {pictures} pictures each, {bad} wrong")
    return bad


if __name__ == "__main__":
    if sys.argv[1] == "art":
        os.makedirs(sys.argv[2], exist_ok=True)
        w = [len(ALL)]
        for _, s in ALL:
            w.append(len(s))
            for x in s: w += words(x)
        assert 4 * len(w) <= 0x40000
        open(sys.argv[2] + "/art.bin", "wb").write(struct.pack(f"<{len(w)}I", *w))
        print(len(ALL), "scenes")
    else:
        sys.exit(check(sys.argv[2]) != 0)
