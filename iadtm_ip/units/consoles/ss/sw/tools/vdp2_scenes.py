#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Scenes for ss_vdp2_tb (Saturn Gate 5, make vdp2_scenes): VDP2 states and the pictures
vdp2_ref.py draws of them.

    vdp2_scenes.py <folder> [--random n] [--seed s] [--step 3|4|5|6] [--jobs j] [--state file]

Writes <folder>/NNNN.st (the state, vdp2_ref.py's format), NNNN.rgb (the picture, three
bytes a dot), NNNN.fb (VDP1's framebuffer on display, if the scene has sprites) and
list.txt ("width height writes name tvm" a line, tvm VDP1's TVM or -1 for no sprites), from:
  the hand-made states of vdp2_ref_test.py that use only what the RTL has so far, and
  random states: random VRAM, colour RAM and settings the manual allows, with cycle
  patterns that give most planes their reads and leave some without, and a third of them
  with registers rewritten between lines.
Step 3 is the cell format in 16 and 256 colours; step 4 adds bitmaps, the deeper colours
and zoom; step 5 adds line scroll, colour calculation and colour offset; step 6 (Gate 6)
adds the sprite layer from random framebuffers in 16 and 8 bits. --state adds a
saved state (not kept here: one made with a BIOS is not ours to store). Prints what the
random scenes covered.
"""

import argparse
import collections
import contextlib
import io
import multiprocessing
import os
import random
import runpy
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import vdp2_ref as V  # noqa: E402

# registers a scene may rewrite between lines
SCROLLS = [0x70, 0x72, 0x74, 0x76, 0x80, 0x82, 0x84, 0x86, 0x90, 0x92, 0x94, 0x96]
OTHERS = [0x20, 0x30, 0x32, 0x34, 0x36, 0x3C, 0x40, 0x42, 0x44, 0x46, 0x48, 0x4A, 0x4C,
          0x4E, 0xAC, 0xAE, 0xE4, 0xF8, 0xFA]

COLOURS = [0xEC, 0x108, 0x10A, 0x10E, 0x110, 0x112, 0x114, 0x116, 0x118, 0x11A, 0x11C, 0x11E]


def step_of(st, fb=None):
    """The plan's step whose RTL is needed to draw the state; 9 if a later gate's."""
    r = st.r
    if any("later gate" in x or "mode 3" in x for x in V.rules(st)):
        return 9
    if fb is not None:
        return 6
    if r(V.CCCTL) & 0x1F or r(V.CLOFEN) or r(V.SCRCTL) & 0x0E0E:
        return 5
    for n in range(2):
        p = V.Plane(st, n)
        if not p.on:
            continue
        steps = r(0x78 + 16 * n) & 7, r(0x7A + 16 * n) >> 8, r(0x7C + 16 * n) & 7, r(0x7E + 16 * n) >> 8
        if p.bitmap or p.colors > 1 or p.reduce > 1 or steps != (1, 0, 1, 0):
            return 4
    return 3


def legal(st):
    """Within what the manual allows, apart from the cycle patterns."""
    bad = ("X step over", "too many colours", "2 x 2 page planes", "prohibited")
    return not any(b in x for x in V.rules(st) for b in bad)


def hand_made():
    """Every state that vdp2_ref_test.py draws, as (state, framebuffer or None, TVM)."""
    got = []
    for name, at in (("render", 2), ("render_line", 3)):
        def spy(st, *a, _f=getattr(V, name), _at=at, **k):
            spr = k.get("sprites", a[_at - 1] if len(a) >= _at else None)
            if spr is None:
                got.append((st.pack(), None, 0))
            else:
                got.append((st.pack(), bytes(spr.fb).ljust(0x40000, b"\0"),
                            3 if spr.stride == 512 else spr.eight))
            return _f(st, *a, **k)
        setattr(V, name, spy)
    with contextlib.redirect_stdout(io.StringIO()), contextlib.suppress(SystemExit):
        runpy.run_path(os.path.join(HERE, "vdp2_ref_test.py"), run_name="__main__")
    return list(dict.fromkeys(got))


def line_tables(st, g, zoom):
    """Line scroll on NBG0 and NBG1, its tables with X steps the reduction allows."""
    ctl = 0
    for n in range(2):
        if g.random() < 0.75:
            use = g.randrange(1, 8)
            ctl |= (use << 1 | g.randrange(4) << 4) << 8 * n
            a = g.randrange(0x80000 - 4 * 3 * 240 >> 2) * 4
            st.w(V.LSTA + 4 * n, a >> 17), st.w(V.LSTA + 4 * n + 2, a >> 1 & 0xFFFE)
            kinds = [k for k in range(3) if use >> k & 1]
            x, y = g.randrange(1 << 19), g.randrange(1 << 19)
            for k in range(240 * len(kinds)):
                if kinds[k % len(kinds)] == 2:
                    d = g.randint(1, {0: 256, 1: 512, 2: 1024}[zoom[n]])
                else:
                    d = g.choice((x, y, g.randrange(1 << 19)))
                d = d << 8 | g.randrange(256) | g.randrange(32) << 27      # unused bits too
                st.vram[a + 4 * k:a + 4 * k + 4] = d.to_bytes(4, "big")
    st.w(V.SCRCTL, ctl)


def colour_reg(g, a, sprites=False):
    """A value for one of the COLOURS registers, without the later gates' features."""
    d = g.randrange(65536)
    if a == V.CCCTL:
        d &= g.choice((0x030F, 0x000F, 0x020F)) | (0x40 if sprites else 0)
    return d


def sprite_layer(st, g):
    """A random framebuffer on display and the sprite layer's registers (chapter 9)."""
    tvm = g.choice((0, 0, 1, 3, 4))
    eight, stride = tvm & 1, 512 if tvm == 3 else 1024
    fb = bytearray(0x40000)
    w, h = V.size(st)
    kind = g.choice((8, 9, 10, 11, 12, 13, 14, 15) if eight else (0, 1, 2, 3, 4, 5, 6, 7))
    _, _, (_, dbits), _ = V.SPRITE_TYPES[kind]
    for _ in range(g.randint(1, 10)):           # rectangles over the transparent 0
        x0, y0 = g.randrange(w), g.randrange(h)
        rgb, shadow = g.random(), g.random() < 0.2
        for y in range(y0, min(h, y0 + g.randint(1, 120))):
            for x in range(x0, min(w, x0 + g.randint(1, 200))):
                d = g.randrange(256 if eight else 65536)
                if not eight:
                    d = d | 0x8000 if rgb < 0.3 else d & 0x7FFF if rgb < 0.6 else d
                if shadow and g.random() < 0.3:                     # normal shadow code
                    d = d & ~((1 << dbits) - 1) | (1 << dbits) - 2
                if g.random() < 0.05:
                    d = 0
                if eight:
                    fb[y * stride + x] = d
                else:
                    fb[y * stride + 2 * x], fb[y * stride + 2 * x + 1] = d >> 8, d & 255
    st.w(V.SPCTL, g.randrange(4) << 12 | g.randrange(8) << 8 | g.randrange(2) << 5 | kind)
    for k in range(4):
        st.w(V.PRISA + 2 * k, g.randrange(65536) & 0x0707)
        st.w(V.CCRSA + 2 * k, g.randrange(65536) & 0x1F1F)
    st.w(V.CRAOFB, g.randrange(65536) & 0x0077)
    return fb, tvm


def random_state(seed, step):
    """A random state the manual allows (two line tables may overlap: then try again)."""
    while True:
        st, spr = one_state(seed, step)
        if step < 5 or legal(st):
            return st, spr
        seed += 10 ** 9


def one_state(seed, step):
    g = random.Random(seed)
    st = V.State()
    st.cram[:] = g.randbytes(len(st.cram))
    st.vram[:] = g.randbytes(len(st.vram))
    for a in range(0, len(st.vram), 32):                    # transparent cells
        if g.random() < 0.25:
            st.vram[a:a + 32] = bytes(32)
    st.w(V.TVMD, 0x8000 | g.choice((0, 0, 0x100)) | g.choice((0, 1)) | g.choice((0, 0x10)))
    st.w(V.RAMCTL, g.randrange(3) << 12 | g.randrange(4) << 8)
    st.w(V.BGON, g.choice((15, 15, 15, g.randrange(16))) | (g.randrange(16) << 8 if g.random() < .3 else 0))
    a = [g.randrange(2) << 4 | g.randrange(2) for _ in range(2)]
    zoom = [0, 0]
    if step >= 4:
        for n in range(2):
            c = g.choice((0, 0, 1, 1, 2, 3, 4) if n == 0 else (0, 0, 1, 1, 2, 3))
            a[n] = c << 4 | g.randrange(16)
            zoom[n] = g.choice({0: (0, 1, 2), 1: (0, 1)}.get(c, (0,)))
    st.w(V.CHCTLA, a[1] << 8 | a[0])
    st.w(V.CHCTLB, g.randrange(16) << 4 | g.randrange(16))
    st.w(V.BMPNA, g.randrange(8) << 8 | g.randrange(8))
    st.w(V.ZMCTL, zoom[1] << 8 | zoom[0])
    plsz = 0
    for n in range(4):
        st.w(V.PNCN + 2 * n, g.randrange(65536))
        plsz |= g.choice((0, 1, 1) if n < 2 and zoom[n] == 2 else (0, 1, 3)) << 2 * n
        st.w(V.MPN + 4 * n, g.randrange(65536) & 0x3F3F)
        st.w(V.MPN + 4 * n + 2, g.randrange(65536) & 0x3F3F)
    st.w(V.PLSZ, plsz)
    st.w(V.MPOFN, g.randrange(65536) & 0x7777)
    for n in range(2):
        b = 0x70 + 16 * n
        st.w(b, g.randrange(2048)), st.w(b + 2, g.randrange(256) << 8)
        st.w(b + 4, g.randrange(2048)), st.w(b + 6, g.randrange(256) << 8)
        st.w(b + 8, 1), st.w(b + 12, 1)
        if step >= 4 and g.random() < 0.8:
            most = {0: 256, 1: 512, 2: 1024}[zoom[n]]
            d = g.choice((most, g.randint(1, most), g.randint(most // 2, most)))
            st.w(b + 8, d >> 8), st.w(b + 10, (d & 255) << 8)
            d = g.choice((256, g.randrange(2048), g.randrange(512)))
            st.w(b + 12, d >> 8), st.w(b + 14, (d & 255) << 8)
    for a in (0x90, 0x92, 0x94, 0x96):
        st.w(a, g.randrange(2048))
    st.w(V.BKTAU, g.choice((0, 0x8000)) | g.randrange(8)), st.w(V.BKTAL, g.randrange(65536))
    st.w(V.CRAOFA, g.randrange(65536) & 0x7777)
    prio = [g.randint(0 if g.random() < .1 else 1, g.choice((2, 7))) for _ in range(4)]
    st.w(V.PRINA, prio[1] << 8 | prio[0]), st.w(V.PRINA + 2, prio[3] << 8 | prio[2])
    # cycle patterns: in each set, reads for the shown planes while there is room
    show = V.displayed(st, [V.Plane(st, n) for n in range(4)])
    for b in range(4):
        slots = []
        wants = [(n, V.Plane(st, n).reads()) for n in range(4) if show[n] or g.random() < .1]
        wants = [(n + 4 * k, r[k]) for n, r in wants for k in (0, 1) if r[k]]
        g.shuffle(wants)
        for cmd, count in wants:
            if len(slots) + count <= 8:
                slots += [cmd] * count
        while len(slots) < 8:
            slots.append(g.choice((0xE, 0xF, g.randrange(16))))
        if g.random() < 0.8:
            g.shuffle(slots)
        d = int("".join(f"{s:x}" for s in slots), 16)
        st.w(V.CYC + 4 * b, d >> 16), st.w(V.CYC + 4 * b + 2, d & 65535)
    if step >= 5:
        line_tables(st, g, zoom)
        for a in COLOURS:
            st.w(a, colour_reg(g, a, step >= 6))
        if g.random() < 0.3:                                # without the offset
            st.w(V.CLOFEN, 0)
        elif g.random() < 0.1:                              # display off, back screen shown
            st.w(V.TVMD, st.r(V.TVMD) & 0x7FFF | 0x100)
    if g.random() < 0.35:
        for _ in range(g.randint(1, 40)):
            a = g.choice(SCROLLS if g.random() < 0.6 else OTHERS + (COLOURS if step >= 5 else []))
            d = colour_reg(g, a, step >= 6)
            if a == 0x20:
                d &= 0x0F0F
            st.writes.append((g.randint(1, V.size(st)[1] - 1), a, d))
        st.writes.sort(key=lambda w: w[0])
        # a plane switched on later must still be one that the settings allow
    spr = sprite_layer(st, g) if step >= 6 and g.random() < 0.8 else (None, -1)
    return st, spr


def draw(job):
    """Write one scene; returns its list line and what it covered."""
    folder, k, data, seed, step = job
    if data is not None:
        st, (fb, tvm) = V.State(data[0]), data[1:]
    else:
        st, (fb, tvm) = random_state(seed, step)
    w, h, pic = V.render(st, sprites=V.Sprites(fb, tvm) if fb is not None else None)
    name = f"{k:04d}"
    if fb is None:
        tvm = -1
    else:
        with open(os.path.join(folder, name + ".fb"), "wb") as f:
            f.write(fb)
    with open(os.path.join(folder, name + ".st"), "wb") as f:
        f.write(st.pack())
    with open(os.path.join(folder, name + ".rgb"), "wb") as f:
        f.write(bytes(c for row in pic for dot in row for c in dot))
    seen = []
    if data is None:
        cyc = [V.slots(st, b) for b in range(4)]
        planes = [V.Plane(st, n) for n in range(4)]
        show = V.displayed(st, planes)
        if not st.r(V.TVMD) >> 15:
            show = [False] * 4
            seen.append("display off, back screen shown")
        for p in planes:
            if not show[p.n] or not p.prio:
                continue
            pn, cg = p.reads()
            if not (any(c.count(4 + p.n) >= cg for c in cyc) and
                    (p.bitmap or any(c.count(p.n) >= pn for c in cyc))):
                continue
            kind = (f"bitmap {p.bmw}x{p.bmh}" if p.bitmap else
                    f"cells {1 + p.big}x{1 + p.big}, {2 - p.one_word} words"
                    + (f" aux {p.aux_mode}" if p.one_word else "") + f", pages {p.pages}")
            seen += [f"NBG{p.n} {V.BPP[p.colors] if p.colors != 2 else 11} bits 1/{p.reduce}", kind]
        if step >= 5:
            ctl, cc = st.r(V.SCRCTL), st.r(V.CCCTL)
            seen += [f"NBG{n} line scroll{' X' * (u & 1)}{' Y' * (u >> 1 & 1)}{' step' * (u >> 2)}"
                     for n in range(2) if show[n] for u in [ctl >> 8 * n + 1 & 7] if u]
            seen += [f"line scroll every {1 << (ctl >> 8 * n + 4 & 3)} lines"
                     for n in range(2) if show[n] and ctl >> 8 * n + 1 & 7]
            if cc & 15:
                seen.append("colours added" if cc >> 8 & 1 else
                            f"ratio of the {'second' if cc >> 9 & 1 else 'top'} screen")
            if st.r(V.CLOFEN):
                seen.append("colour offset")
        if fb is not None:
            ctl = st.r(V.SPCTL)
            seen += [f"sprites TVM {tvm}, type {ctl & 15:X}" + (", RGB" if ctl & 0x20 else ""),
                     f"sprite colour condition {ctl >> 12 & 3}"]
            if st.r(V.CCCTL) & 0x40:
                seen.append("sprite colour calculation")
            if st.r(V.CLOFEN) & 0x40:
                seen.append("sprite colour offset")
        seen.append("rewritten between lines" if st.writes else "fixed registers")
    return f"{w} {h} {len(st.writes)} {name} {tvm}", seen


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("folder")
    ap.add_argument("--random", type=int, default=60)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--step", type=int, default=3)
    ap.add_argument("--state", action="append", default=[])
    ap.add_argument("--jobs", type=int, default=4)
    args = ap.parse_args()
    os.makedirs(args.folder, exist_ok=True)
    hand = [d for d in hand_made()
            if step_of(V.State(d[0]), d[1]) <= args.step and legal(V.State(d[0]))]
    for path in args.state:
        with open(path, "rb") as f:
            hand.append((f.read(), None, 0))
    jobs = [(args.folder, k, d, 0, 0) for k, d in enumerate(hand)]
    jobs += [(args.folder, len(hand) + k, None, args.seed * 100000 + k, args.step)
             for k in range(args.random)]
    count = collections.Counter()
    with multiprocessing.Pool(args.jobs) as pool, \
            open(os.path.join(args.folder, "list.txt"), "w") as f:
        for line, seen in pool.imap(draw, jobs, chunksize=2):
            f.write(line + "\n")
            count.update(seen)
    print(f"{len(hand)} hand-made and {args.random} random scenes")
    for what, n in sorted(count.items()):
        print(f"  {n:4d}  {what}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
