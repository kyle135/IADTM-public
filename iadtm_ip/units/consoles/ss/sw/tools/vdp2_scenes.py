#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Scenes for ss_vdp2_tb (Saturn Gate 5, make vdp2_scenes): VDP2 states and the pictures
vdp2_ref.py draws of them.

    vdp2_scenes.py <folder> [--random n] [--seed s] [--step 3|...|9] [--jobs j] [--state file]

Writes <folder>/NNNN.st (the state, vdp2_ref.py's format), NNNN.rgb (the picture, three
bytes a dot), NNNN.fb (VDP1's framebuffer on display, if the scene has sprites) and
list.txt ("width height writes name tvm" a line, tvm VDP1's TVM or -1 for no sprites), from:
  the hand-made states of vdp2_ref_test.py that use only what the RTL has so far, and
  random states: random VRAM, colour RAM and settings the manual allows, with cycle
  patterns that give most planes their reads and leave some without, and a third of them
  with registers rewritten between lines.
Step 3 is the cell format in 16 and 256 colours; step 4 adds bitmaps, the deeper colours
and zoom; step 5 adds line scroll, colour calculation and colour offset; step 6 (Gate 6)
adds the sprite layer from random framebuffers in 16 and 8 bits; step 7 (Gate 8 step 1) adds
the windows and shadows, step 8 (step 2) mosaic, vertical cell scroll and the special functions,
step 9 (step 3) the line colour screen, extended colour calculation and the blur, step 10 (step 4)
the rotated plane RBG0, step 11 (step 5) its coefficient tables and parameter modes, and RBG1.
step 12 (step 6) high resolution and interlace, step 13 VDP1's rotated framebuffer. --state adds
a saved state (not kept here: one made with a BIOS is not ours to store). Prints what the random
scenes covered.
"""

import argparse
import collections
import contextlib
import io
import math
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

WINDOWS = list(range(0xC0, 0xDA, 2)) + [0xDC, 0xE2]

IMAGES = [0xA8, 0xAA, 0xE8]
ROTATES = [0x2E, 0x38, 0x3E, 0xB0, 0xB2, 0xB2, 0xB2, 0xB8, 0xBA, 0xFC, 0x10C] + list(range(0x50, 0x70, 2))
SPECIALS = [0x22, 0x24, 0x26, 0xEA, 0xEE]


def step_of(st, fb=None, tvm=0):
    """The plan's step whose RTL is needed to draw the state; 99 if a later gate's."""
    r = st.r
    if any("exclusive" in x or "mode 3" in x for x in V.rules(st)):
        return 99
    if tvm in (2, 3):                                       # VDP1's framebuffer, rotated
        return 13
    if r(V.TVMD) & 0xC2:
        return 12
    if r(V.BGON) & 0x10 and (r(V.BGON) & 0x20 or r(V.RPMD) & 2 or r(V.KTCTL) & 0x101):
        return 11
    if r(V.BGON) & 0x10 or r(V.CCCTL) & 0x7000 == 0x1000 and r(V.CCCTL) >> 15:
        return 10
    if r(V.CCCTL) & 0x8420 or r(V.LNCLEN):
        return 9
    if r(V.MZCTL) & 15 or r(V.SCRCTL) & 0x101 or r(V.SFPRMD) or r(V.SFCCMD):
        return 8
    if any(r(a) for a in WINDOWS) or r(V.SPCTL) & 0x10:
        return 7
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
    bad = ("X step over", "too many colours", "2 x 2 page planes", "prohibited",
           "special function mode", "line window with", "sprite window with", "exclusive")
    return not any(b in x for x in V.rules(st) for b in bad)


def hand_made():
    """Every state that vdp2_ref_test.py draws, as (state, framebuffer or None, TVM, even field)."""
    got = []
    for name, at in (("render", 2), ("render_line", 3)):
        def spy(st, *a, _f=getattr(V, name), _at=at, **k):
            spr = k.get("sprites", a[_at - 1] if len(a) >= _at else None)
            even = k.get("even", st.even)
            if spr is None:
                got.append((st.pack(), None, 0, even))
            else:
                got.append((st.pack(), bytes(spr.fb).ljust(0x40000, b"\0"), spr.tvm, even))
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
            for k in range((480 if V.double(st) else 240) * len(kinds)):
                if kinds[k % len(kinds)] == 2:
                    d = g.randint(1, {0: 256, 1: 512, 2: 1024}[zoom[n]])
                else:
                    d = g.choice((x, y, g.randrange(1 << 19)))
                d = d << 8 | g.randrange(256) | g.randrange(32) << 27      # unused bits too
                st.vram[a + 4 * k:a + 4 * k + 4] = d.to_bytes(4, "big")
    st.w(V.SCRCTL, ctl)


def colour_reg(g, a, sprites=False, images=False):
    """A value for one of the COLOURS registers; images adds what step 9 brings."""
    d = g.randrange(65536)
    if a == V.CCCTL and images:
        d &= g.choice((0x066F, 0x0E6F, 0x046F, 0x056F))
        d |= g.choice((0, 0x0460, 0x0420, 0x8000 | g.choice((0, 2, 4, 5, 6)) << 12))
    elif a == V.CCCTL:
        d &= g.choice((0x030F, 0x000F, 0x020F)) | (0x40 if sprites else 0)
    return d


def sprite_layer(st, g, bits=False, turned=False):
    """A random framebuffer on display and the sprite layer's registers (chapter 9)."""
    tvm = g.choice((2, 2, 3) if turned else (0, 0, 1, 4))
    eight, stride = tvm & 1, 512 if tvm == 3 else 1024
    fb = bytearray(0x40000)
    w, h = V.size(st)
    kind = g.choice((8, 9, 10, 11, 12, 13, 14, 15) if eight else (0, 1, 2, 3, 4, 5, 6, 7))
    if bits and not eight and kind < 2 and g.random() < 0.8:
        kind = g.randint(2, 7)                              # the types with a shadow bit
    _, _, (_, dbits), _ = V.SPRITE_TYPES[kind]
    for _ in range(g.randint(1, 10)):           # rectangles over the transparent 0
        x0, y0 = g.randrange(w), g.randrange(h)
        rgb, shadow = g.random(), g.random() < 0.2
        empty = bits and g.random() < 0.3                   # only the top bit
        for y in range(y0, min(h, y0 + g.randint(1, 120))):
            for x in range(x0, min(w, x0 + g.randint(1, 200))):
                d = g.randrange(256 if eight else 65536)
                if not eight:
                    d = d | 0x8000 if rgb < 0.3 else d & 0x7FFF if rgb < 0.6 else d
                if shadow and g.random() < 0.3:                     # normal shadow code
                    d = d & ~((1 << dbits) - 1) | (1 << dbits) - 2
                if empty and not eight:
                    d = 0x8000
                if g.random() < 0.05:
                    d = 0
                if eight:
                    fb[y * stride + x] = d
                else:
                    fb[y * stride + 2 * x], fb[y * stride + 2 * x + 1] = d >> 8, d & 255
    mode = g.choice((0, 0, 0x10, 0x10, 0x20)) if bits else g.randrange(2) << 5
    st.w(V.SPCTL, g.randrange(4) << 12 | g.randrange(8) << 8 | mode | kind)
    for k in range(4):
        st.w(V.PRISA + 2 * k, g.randrange(65536) & 0x0707)
        st.w(V.CCRSA + 2 * k, g.randrange(65536) & 0x1F1F)
    st.w(V.CRAOFB, g.randrange(65536) & 0x0077)
    return fb, tvm


def special_reg(st, g, a):
    """A value for one of the SPECIALS registers that the planes' colours allow."""
    if a == V.MZCTL:
        return g.randrange(4096) << 4 & 0xFF00 | g.choice((0, 15, g.randrange(16)))
    if a in (V.SFSEL, V.SFCODE):
        return g.randrange(65536)
    deep = [V.Plane(st, n).colors > 2 for n in range(4)]
    modes = [g.choice((0, 1, 1) if deep[n] else (0, 1, 2, 2)) for n in range(4)]
    if a == V.SFCCMD:
        modes = [g.choice((m, m, 3)) for m in modes]
    return sum(m << 2 * n for n, m in enumerate(modes))


def window_reg(g, a):
    """A value for one of the WINDOWS registers; bits without a meaning are random too."""
    if a < V.WCTLA:                                         # X in half dots, or Y
        most = 256 if a & 2 else 720
        d = g.choice((g.randrange(most // 2), g.randrange(most)))
        if a & 4:
            d = most - 1 - d
        return d | g.randrange(64) << 10
    if a < V.LWTA:                                          # mostly one or two windows used
        d = 0
        for sh in (0, 8):
            c = g.choice((0, 0, 0x02, 0x08, 0x20, 0x0A, 0x22, 0x28, 0x2A))
            c |= g.randrange(256) & 0x55
            c |= 0x80 if c & 0x2A and g.random() < 0.5 or g.random() < 0.03 else 0
            d |= c << sh
        return d
    if a == V.SDSTL:
        return g.choice((0, 0x13F, 0x13F, g.randrange(512)))
    return g.choice((0, 0x8000)) | g.randrange(8)           # a line window's table


def window_layer(st, g):
    """Windows and shadows; the line windows' tables hold X inside the screen."""
    for a in WINDOWS:
        st.w(a, window_reg(g, a))
    for n in range(2):
        a = g.randrange(0x80000 - 960 >> 2) * 4
        up = st.r(V.LWTA + 4 * n) & 0x8000
        st.w(V.LWTA + 4 * n, up | a >> 17), st.w(V.LWTA + 4 * n + 2, a >> 1 & 0xFFFE | g.randrange(2))
        if not up:
            continue
        st.w(V.WPSX + 8 * n, 0), st.w(V.WPSX + 8 * n + 4, 0x3FF)
        x, w = g.randrange(500), g.randrange(500)
        for v in range(240):
            x, w = max(0, x + g.randint(-9, 9)), max(0, w + g.randint(-9, 9))
            for k, d in enumerate((x, x + w)):
                d = (d & 0x3FF) | g.randrange(64) << 10
                st.vram[a + 4 * v + 2 * k], st.vram[a + 4 * v + 2 * k + 1] = d >> 8, d & 255


def parameters(st, g, a, far):
    """A rotation parameter table at a: a turn, a scale and a viewpoint, moved by up to far, or
    anything at all."""
    for k in range(0x60):
        st.vram[a + k & V.VMASK] = g.randrange(256)
    if g.random() < (0.2 if far > 1000 else 0.05):
        return
    turn, tilt = (g.choice((0, 0, g.uniform(-4, 4))) for _ in range(2))
    size = g.choice((1, 1, g.uniform(0.2, 3)))
    cos, sin = math.cos(turn), math.sin(turn)
    m = [cos * size, -sin * size, g.uniform(-1, 1), sin * size * math.cos(tilt),
         cos * size * math.cos(tilt), g.uniform(-1, 1)]
    k = g.choice((1, 1, g.uniform(-2, 2)))
    middle = [g.randrange(400), g.randrange(300)] if far > 1000 else [160, 112]
    words = {0x00: g.uniform(-50, 50), 0x04: g.uniform(-50, 50), 0x08: g.uniform(-20, 20),
             0x0C: g.choice((0, g.uniform(-1, 1))), 0x10: g.choice((1, g.uniform(-3, 3))),
             0x14: g.choice((1, g.uniform(-3, 3))), 0x18: g.choice((0, g.uniform(-1, 1))),
             0x44: g.uniform(-far, far), 0x48: g.uniform(-far, far), 0x4C: k,
             0x50: g.choice((k, g.uniform(-2, 2)))}
    words.update((0x1C + 4 * i, d) for i, d in enumerate(m))
    for ofs, d in words.items():
        for i, b in enumerate((round(d * 65536) & 0xFFFFFFFF).to_bytes(4, "big")):
            st.vram[a + ofs + i & V.VMASK] = b
    for ofs, d in zip((0x34, 0x36, 0x38, 0x3C, 0x3E, 0x40),
                      middle + [g.randrange(20)] + middle + [g.randrange(20)]):
        d = d + g.choice((0, 0, 0, 0, g.randint(-300, 300))) & 0xFFFF
        st.vram[a + ofs & V.VMASK], st.vram[a + ofs + 1 & V.VMASK] = d >> 8, d & 255


def rotation_reg(g, a, step=10):
    """A value for one of the ROTATES registers."""
    d = g.randrange(65536)
    if a == V.RPMD and step < 11:                           # modes 2 and 3 are step 5's
        d &= 0xFFFD
    if a == V.PRINA + 4:
        d = d & 0xFFF8 | g.choice((1, 3, 5, 7, 7, 0))
    return d


def rotation_layer(st, g):
    """RBG0 on, with VRAM banks for its data, and both parameter tables."""
    colours = g.choice((0, 0, 1, 1, 2, 3, 4))
    bitmap = g.random() < 0.4
    st.w(V.CHCTLB, st.r(V.CHCTLB) & 0xFF | colours << 12 | g.randrange(2) << 10 | bitmap << 9 | g.randrange(2) << 8)
    names, *data = g.sample(range(4), g.choice((2, 2, 3)))
    use = [0, 0, 0, 0]
    use[names] = 0 if bitmap and g.random() < 0.7 else 2
    for b in data:
        use[b] = 3
    if g.random() < 0.15:
        use[g.randrange(4)] = g.randrange(4)
    split = 0x300 if g.random() < 0.8 else g.randrange(4) << 8
    st.w(V.RAMCTL, st.r(V.RAMCTL) & 0xFC00 | split | sum(u << 2 * b for b, u in enumerate(use)))
    st.w(V.BGON, st.r(V.BGON) | 0x10 | g.choice((0, 0, 0x1000)))
    over = [g.choice((0, 2, 3) if bitmap else (0, 0, 1, 2, 3)) for _ in range(2)]
    st.w(V.PLSZ, st.r(V.PLSZ) & 0xFF | sum((over[s] << 2 | g.choice((0, 1, 3))) << 8 + 4 * s for s in range(2)))
    for a in ROTATES:
        st.w(a, rotation_reg(g, a))
    if not bitmap and g.random() < 0.85:                    # map registers that hit the names' bank
        words = 2 if st.r(0x38) >> 15 else 4
        page = 4096 * words >> 2 * (st.r(V.CHCTLB) >> 8 & 1)
        st.w(V.MPOFR, 0)
        for a in range(V.MPR, V.MPR + 32, 2):
            pick = [(names * 0x20000 // page + g.randrange(0x20000 // page)) for _ in range(2)]
            st.w(a, (pick[1] & 63) << 8 | pick[0] & 63)
            if pick[0] >> 6:
                st.w(V.MPOFR, (pick[0] >> 6) * 0x11)
        for a in range(names * 0x20000, names * 0x20000 + 0x20000, words):      # characters in its bank
            num = (g.choice(data) * 0x1000 + g.randrange(0x1000)) if words == 4 else None
            if num is not None:
                st.vram[a + 2], st.vram[a + 3] = num >> 8, num & 255
        if words == 2:
            st.w(0x38, st.r(0x38) & 0xFFE0 | g.choice(data) << 2 | g.randrange(4))
    if bitmap and g.random() < 0.85:
        st.w(V.MPOFR, sum(g.choice(data) << 4 * s for s in range(2)))
    deep = colours > 2
    st.w(V.SFPRMD, st.r(V.SFPRMD) & 0xFF | g.choice((0, 1) if deep else (0, 1, 2)) << 8)
    st.w(V.SFCCMD, st.r(V.SFCCMD) & 0xFF | g.choice((0, 1, 3) if deep else (0, 1, 2, 3)) << 8)
    st.w(V.CCCTL, st.r(V.CCCTL) | g.choice((0, 0x10)))
    if st.r(V.CCCTL) >> 15 and g.random() < 0.4:
        st.w(V.CCCTL, st.r(V.CCCTL) & 0x8FFF | 0x1000)
    a = g.randrange(1 << 18) & 0x3FFFE
    st.w(V.RPTAU, a >> 16 | g.randrange(8192) << 3), st.w(V.RPTAU + 2, a & 0xFFFF | g.randrange(2))
    for s in range(2):
        parameters(st, g, V.table_adr(st) + 0x80 * s & V.VMASK, 100 if over[s] & 2 else 2500)


def coefficient_layer(st, g):
    """Coefficient tables, parameter modes 2 and 3 with their window, and RBG1."""
    mode = g.choice((0, 0, 1, 2, 2, 3, 3))
    one = g.random() < 0.3
    if one:                                                 # RBG1: names in B1, characters in B0
        mode = 0 if g.random() < 0.9 else mode
        st.w(V.BGON, st.r(V.BGON) | 0x20)
        two = not st.r(V.PNCN) >> 15
        st.w(V.CHCTLA, st.r(V.CHCTLA) & 0xFF8E | g.choice((0, 0, 1, 1, 2, 3, 4)) << 4 | g.randrange(2))
        page = (0x4000 if two else 0x2000) >> 2 * (st.r(V.CHCTLA) & 1)
        first = 0x60000 // page
        st.w(V.MPOFR, st.r(V.MPOFR) & 7 | (first >> 6 & 7) << 4)
        for a in range(V.MPR + 16, V.MPR + 32, 2):
            st.w(a, sum((first + g.randrange(0x20000 // page) & 63) << k for k in (0, 8)))
        if two:
            for a in range(0x60000, 0x80000, 4):
                st.vram[a + 2] = 0x20 | g.randrange(16)
        else:
            st.w(V.PNCN, st.r(V.PNCN) & 0xFFE0 | 8 | g.randrange(4))
        if g.random() < 0.7:                                # RBG0 as a bitmap in A0 or A1
            st.w(V.CHCTLB, st.r(V.CHCTLB) & 0x6FFF | 0x200)
            b = g.randrange(2)
            st.w(V.RAMCTL, st.r(V.RAMCTL) & 0xFC00 | 0x300 | 3 << 2 * b | 1 << 2 * (1 - b))
            st.w(V.MPOFR, st.r(V.MPOFR) & 0x70 | b)
            st.w(V.PLSZ, st.r(V.PLSZ) & 0xF7FF)
        modes = 0 if V.Plane(st, 0).colors > 2 else g.randrange(3)
        st.w(V.SFPRMD, st.r(V.SFPRMD) & 0xFFFC | modes), st.w(V.SFCCMD, st.r(V.SFCCMD) & 0xFFFC | modes)
        st.w(V.PRINA, st.r(V.PRINA) & 0xFFF8 | g.choice((1, 4, 7, 7)))
    st.w(V.RPMD, mode)
    ctl = g.randrange(65536) & 0x1E1E | g.choice((1, 0x101, 0x101, 0x100))
    ctl |= 1 if mode == 2 else 0
    st.w(V.KTCTL, ctl)
    if not one and g.random() < 0.7:                        # a bank for coefficients
        use = [st.r(V.RAMCTL) >> 2 * b & 3 for b in range(4)]
        free = [b for b in range(4) if use[b] == 0]
        if free and st.r(V.RAMCTL) >> 8 & 3 == 3:
            st.w(V.RAMCTL, st.r(V.RAMCTL) | 1 << 2 * g.choice(free))
    if g.random() < 0.2:                                    # or colour RAM, with its mode 1
        use = sum((3 if u == 3 else 2 if u == 2 else 0) << 2 * b for b, u in
                  enumerate(st.r(V.RAMCTL) >> 2 * b & 3 for b in range(4)))
        st.w(V.RAMCTL, 0x9000 | st.r(V.RAMCTL) & 0x300 | use)
    banks = [b for b in range(4) if V.rotation_bank(st, b) == 1] or list(range(4))
    ofs = 0
    for s in range(2):
        short, place = ctl >> 8 * s + 1 & 1, ctl >> 8 * s + 2 & 3 == 3
        size, b = (2 if short else 4), g.choice(banks)
        at = b * 0x20000 + g.randrange(0x4000) * 4 if g.random() < 0.9 else g.randrange(0x20000) * 4
        top = at // (0x20000 if short else 0x40000)
        ofs |= (top | g.choice((0, 4))) << 8 * s
        start = at - top * (0x20000 if short else 0x40000)
        near, wild = g.uniform(-1.5, 1.5), g.random() < 0.15
        for k in range(0 if wild else 4000):                # values that drift, now and then a top bit
            near = max(-3, min(3, near + g.uniform(-0.02, 0.02)))
            d = int(near * (60 if place else 1) * (1 << ((2 if place else 10) if short else 8 if place else 16)))
            t = g.random() < 0.2 if k % 16 == 0 else t
            a = at + size * k & V.VMASK
            word = (d & 0x7FFF | t << 15) if short else (d & 0xFFFFFF | t << 31 | g.randrange(128) << 24)
            st.vram[a:a + size] = word.to_bytes(size, "big")
            if st.r(V.RAMCTL) >> 15 and k < 2048 // size:
                st.cram[0x800 + size * k:0x800 + size * k + size] = word.to_bytes(size, "big")
        table = V.table_adr(st) + 0x80 * s
        for o, v in ((0x54, start // size), (0x58, g.choice((0, 0, 1, 4, g.uniform(-9, 9)))),
                     (0x5C, g.choice((0, 0.5, 1, 1, g.uniform(-3, 3))))):
            for i, x in enumerate((round(v * 65536) & 0xFFFFFFFF).to_bytes(4, "big")):
                st.vram[table + o + i & V.VMASK] = x
    st.w(V.KTAOF, ofs)
    if mode == 3:                                           # mostly a window that has both sides
        d = window_reg(g, V.WCTLD) & 0xFF
        st.w(V.WCTLD, st.r(V.WCTLD) & 0xFF00 | g.choice((d, 0x02, 0x08, 0x0A, 0x22)))
    if g.random() < 0.5:
        st.w(V.LNCLEN, 0x3F), st.w(V.CCCTL, st.r(V.CCCTL) & 0x7FFF | 0x7F)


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
    if step >= 12:
        st.w(V.TVMD, st.r(V.TVMD) | g.choice((0, 2, 2)) | g.choice((0, 0, 0x80, 0xC0, 0xC0)))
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
    cells = g.choice((0, 0, 1, 0x100, 0x101)) if step >= 8 else 0       # vertical cell scroll
    vcsta = g.randrange(1 << 18) & 0x3FFFE if step >= 8 else 0
    # cycle patterns: in each set, reads for the shown planes while there is room
    show = V.displayed(st, [V.Plane(st, n) for n in range(4)])
    for b in range(4):
        slots = []
        wants = [(n, V.Plane(st, n).reads()) for n in range(4) if show[n] or g.random() < .1]
        wants = [(n + 4 * k, r[k]) for n, r in wants for k in (0, 1) if r[k]]
        g.shuffle(wants)
        for cmd, count in wants:
            if len(slots) + count <= (4 if V.fine(st) else 8):
                slots += [cmd] * count
        while len(slots) < 8:
            slots.append(g.choice((0xE, 0xF, g.randrange(16))))
        if g.random() < 0.8:
            if V.fine(st):                                  # only T0-T3 count
                front = slots[:4]
                g.shuffle(front)
                slots[:4] = front
            else:
                g.shuffle(slots)
        if cells and (vcsta >> 16 == b and (step < 10 or g.random() < 0.8) or g.random() < 0.3):    # its reads in the first slots
            first = [0xC] * (cells & 1) + [0xD] * (cells >> 8)
            used = [s for s in slots if s < 8][:8 - len(first)]
            slots = first + used + [0xF] * (8 - len(first) - len(used))
        d = int("".join(f"{s:x}" for s in slots), 16)
        st.w(V.CYC + 4 * b, d >> 16), st.w(V.CYC + 4 * b + 2, d & 65535)
    if step >= 5:
        line_tables(st, g, zoom)
        for a in COLOURS:
            st.w(a, colour_reg(g, a, step >= 6, step >= 9))
        if g.random() < 0.3:                                # without the offset
            st.w(V.CLOFEN, 0)
        elif g.random() < 0.1:                              # display off, back screen shown
            st.w(V.TVMD, st.r(V.TVMD) & 0x7FFF | 0x100)
    if step >= 7:
        window_layer(st, g)
    if step >= 8:
        if g.random() < 0.6:                                # windows would hide too much
            for a in range(V.WCTLA, V.LWTA, 2):
                st.w(a, 0)
        st.w(V.BMPNA, st.r(V.BMPNA) | g.randrange(65536) & 0x3030)
        for a in SPECIALS:
            if a != V.MZCTL or g.random() < 0.5:
                st.w(a, special_reg(st, g, a))
        if step >= 9:
            for a in IMAGES:
                st.w(a, g.randrange(65536) & (0x800F if a == V.LCTAU else 0xFFFF))
        st.w(V.SCRCTL, st.r(V.SCRCTL) | cells)
        st.w(V.VCSTA, vcsta >> 16), st.w(V.VCSTA + 2, vcsta & 0xFFFF)
    if step >= 10 and g.random() < 0.8:
        rotation_layer(st, g)
        if step >= 11 and g.random() < 0.85:
            coefficient_layer(st, g)
    if g.random() < 0.35:
        for _ in range(g.randint(1, 40)):
            a = g.choice(SCROLLS if g.random() < 0.6 else OTHERS + (COLOURS if step >= 5 else []))
            if step >= 7 and g.random() < 0.4:
                a = g.choice(WINDOWS)
            if step >= 8 and g.random() < 0.3:
                a = g.choice(SPECIALS + (IMAGES if step >= 9 else []))
            if step >= 10 and g.random() < 0.3:
                a = g.choice(ROTATES)
            if a in ROTATES:
                d = rotation_reg(g, a, step)
                if st.r(V.BGON) & 0x20 and a == V.RPMD:
                    d &= 0xFFFC
            elif a in IMAGES:
                d = g.randrange(65536)
            elif a in SPECIALS:
                d = special_reg(st, g, a)
            elif a in WINDOWS:
                d = window_reg(g, a)
            else:
                d = colour_reg(g, a, step >= 6, step >= 9)
            if a == 0x20:
                d &= 0x1F1F if step >= 10 else 0x0F0F
                d |= st.r(V.BGON) & 0x20 and 0x30
            st.writes.append((g.randint(1, V.size(st)[1] - 1), a, d))
        st.writes.sort(key=lambda w: w[0])
        # a plane switched on later must still be one that the settings allow
    turned = step >= 13 and g.random() < 0.8                # VDP1's framebuffer, rotated
    spr = sprite_layer(st, g, step >= 7, turned) if step >= 6 and g.random() < 0.8 else (None, -1)
    if spr[1] in (2, 3) and g.random() < 0.8:               # by a table that shows some of it
        if not st.r(V.BGON) & 0x10:
            a = g.randrange(0x40000) & ~0x7F
            st.w(V.RPTAU, a >> 16), st.w(V.RPTAU + 2, a & 0xFFFF)
        parameters(st, g, V.table_adr(st), 100)
    return st, spr


def rbg_dots(st, v):
    """RBG0's and RBG1's dots on line v, for the coverage; the windows are taken as empty."""
    V.rotation_start(st, v)
    first, second, _ = V.rotated(st, v, 320, True, lambda h: h & 32 > 0)
    return first or [], second or []


def draw(job):
    """Write one scene; returns its list line and what it covered."""
    folder, k, data, seed, step = job
    if data is not None:
        st, (fb, tvm, even) = V.State(data[0]), data[1:]
    else:
        st, (fb, tvm) = random_state(seed, step)
        even = seed & 1 and st.r(V.TVMD) >> 7 & 1
    w, h, pic = V.render(st, sprites=V.Sprites(fb, tvm) if fb is not None else None, even=even)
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
        mode = st.r(V.TVMD)
        if step >= 12:
            seen.append(f"{w} dots, " + ("not interlaced" if not mode & 0x80 else
                                         ("double" if mode & 0x40 else "single") + f" density, {'even' if even else 'odd'} field"))
        if not mode >> 15:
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
        rbg = V.Rotation(st, st.r(V.RPMD) & 1)
        if step >= 10 and rbg.on and rbg.valid and st.r(V.TVMD) >> 15:
            seen += ["RBG0 " + (f"bitmap 512x{rbg.bmh}" if rbg.bitmap else
                                f"cells {1 + rbg.big}x{1 + rbg.big}, {2 - rbg.one_word} words, pages {rbg.pages}"),
                     f"RBG0 {V.BPP[rbg.colors] if rbg.colors != 2 else 11} bits", f"RBG0 over process {rbg.over}",
                     f"RBG0 parameter mode {st.r(V.RPMD) & 3}"]
            at = V.State(st.pack())
            dots = [rbg_dots(at, v) for v in range(0, h, 60)]
            for k in range(1 + V.both(st)):
                row = [c for d in dots for c in d[k]]
                share = sum(c is not None for c in row) / max(1, len(row))
                seen.append(f"RBG{k} shows " + ("nothing" if not share else "little" if share < .3 else "much"))
            ctl = st.r(V.KTCTL)
            for s in range(2):
                if ctl >> 8 * s & 1:
                    where = ("colour RAM" if st.r(V.RAMCTL) >> 15 else "a bank" if any(
                        V.rotation_bank(st, b) == 1 for b in range(4)) else "a line")
                    seen += [f"coefficients {'AB'[s]}: mode {ctl >> 8 * s + 2 & 3}, {2 - (ctl >> 8 * s + 1 & 1)} words",
                             f"coefficients from {where}"]
        if step >= 9:
            cc, mode = st.r(V.CCCTL), st.r(V.RAMCTL) >> 12 & 3
            if V.blur_screen(st) is not None:
                seen.append(f"blur of screen {V.blur_screen(st)}")
            elif not cc >> 15:
                seen += [f"line colour{' a line' * (st.r(V.LCTAU) >> 15)}"] * bool(st.r(V.LNCLEN) & 0x3F)
                if cc >> 10 & 1:
                    seen.append(f"extended calculation, colour RAM mode {mode}, line colour bit {cc >> 5 & 1}")
        if step >= 8:
            for p in planes:
                if show[p.n]:
                    seen += [f"NBG{p.n} priority mode {p.prio_mode}"] * (p.prio_mode > 0)
                    seen += [f"NBG{p.n} calculation mode {p.calc_mode}"] * (p.calc_mode > 0 and p.calc)
                    seen += [f"NBG{p.n} cell scroll"] * any(p.cell_scroll(9) or ())
                    seen += [f"NBG{p.n} mosaic"] * (p.mosaic != (1, 1))
        if step >= 7:
            ctl = [st.r(V.WCTLA + 2 * (n >> 1)) >> 8 * (n & 1) & 255 for n in range(8)]
            for n, who in ((0, "NBG0"), (1, "NBG1"), (2, "NBG2"), (3, "NBG3"),
                           (5, "sprites"), (7, "colour calculation")):
                if ctl[n] & 0x2A:
                    seen.append(f"window on {who}")
            for bit, who in ((2, "W0"), (8, "W1"), (0x20, "SW")):
                if any(ctl[n] & bit for n in (0, 1, 2, 3, 5, 7)):
                    seen.append(f"{who} used")
            seen += [f"W{n} a line window" for n in range(2) if st.r(V.LWTA + 4 * n) >> 15]
            if fb is not None:
                spr = V.Sprites(fb, tvm)
                what = collections.Counter()
                for y in range(0, h, 5):
                    for x in range(0, w, 5):
                        d = spr.shadow(st, *spr.at(st, x, y))
                        if d:
                            what["sprite" if d == "sprite" else "normal or transparent"] += 1
                seen += [f"shadow: {k}" for k in what]
                if any(spr.window(st, *spr.at(st, x, y)) for y in range(0, h, 5) for x in range(0, w, 5)):
                    seen.append("sprite window")
        seen.append("rewritten between lines" if st.writes else "fixed registers")
    return f"{w} {h} {len(st.writes)} {name} {tvm} {int(even)}", seen


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("folder")
    ap.add_argument("--random", type=int, default=60)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--step", type=int, default=3)
    ap.add_argument("--state", action="append", default=[])
    ap.add_argument("--jobs", type=int, default=4)
    ap.add_argument("--no-hand", action="store_true", help="leave out the hand-made states")
    ap.add_argument("--only-step", type=int, help="of the hand-made states only this step's")
    args = ap.parse_args()
    os.makedirs(args.folder, exist_ok=True)
    hand = [] if args.no_hand else [d for d in hand_made()
            if (step_of(V.State(d[0]), *d[1:3]) == args.only_step if args.only_step else
                step_of(V.State(d[0]), *d[1:3]) <= args.step) and legal(V.State(d[0]))]
    for path in args.state:
        with open(path, "rb") as f:
            hand.append((f.read(), None, 0, 0))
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
