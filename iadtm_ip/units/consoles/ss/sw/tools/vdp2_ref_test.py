#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Checks of vdp2_ref.py (Saturn Gate 5 step 1, make vdp2_ref).

Each check builds a small state by hand and compares single dots, or a line, with what
Sega's VDP2 manual says they must be; the expected addresses and colours are written out
here, not computed with the model. Prints one line a group and the count; exits 1 if any
check failed.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from vdp2_ref import Sprites, State, render, render_line, rules, size  # noqa: E402

checks = fails = 0
RED, GREEN, BLUE = (248, 0, 0), (0, 248, 0), (0, 0, 248)
BLACK = (0, 0, 0)


def check(got, want, what):
    global checks, fails
    checks += 1
    if got != want:
        fails += 1
        print(f"FAIL {what}: got {got}, want {want}")


def group(name, before=[0]):
    print(f"check {name}: {checks - before[0]} checks")
    before[0] = checks


def poke(st, a, *words):
    for k, d in enumerate(words):
        st.vram[a + 2 * k], st.vram[a + 2 * k + 1] = d >> 8, d & 255


def col(st, i, d):
    st.cram[2 * i], st.cram[2 * i + 1] = d >> 8, d & 255


def base(cyc=True):
    """Display on, 320 x 224, colour RAM mode 1, entry i = i (5:5:5, so red first),
    every bank given every slot it may be asked for by one plane at a time."""
    st = State()
    st.w(0x000, 0x8000)
    st.w(0x00E, 0x1300)
    for i in range(2048):
        col(st, i, i)
    for a in (0x78, 0x7C, 0x88, 0x8C):
        st.w(a, 1)                                  # normal size
    st.w(0x0AC, 0x0003)                             # back screen: last word of VRAM
    st.w(0x0AE, 0xFFFF)
    return st


def c15(i):
    return (i & 31) << 3, (i >> 5 & 31) << 3, (i >> 10 & 31) << 3


def cycles(st, banks):
    for b, text in enumerate(banks):
        st.w(0x10 + 4 * b, int(text[:4], 16))
        st.w(0x12 + 4 * b, int(text[4:], 16))


def one_plane(st, n, cg="4"):
    """Plane n alone: its pattern name reads in A0, its character reads in B0 and B1."""
    st.w(0x20, 1 << n)
    st.w(0xF8 + 2 * (n >> 1), 1 << 8 * (n & 1))
    c = format(4 + n, "x")
    cycles(st, [str(n) * 4 + "ffff", "ffffffff", c * 8, c * 8])


def line(st, v):
    return render_line(st, v)


# ---- 1. the screen: sizes, DISP, the back screen ---------------------------------------
st = base()
for t, want in ((0x8000, (320, 224)), (0x8001, (352, 224)), (0x8010, (320, 240)),
                (0x8011, (352, 240))):
    st.w(0, t)
    check(size(st), want, f"size, TVMD {t:04X}")
    w, h, pic = render(st)
    check((w, h, len(pic), len(pic[0])), want + (want[1], want[0]), "picture size")
st.w(0, 0x8000)
poke(st, 0x7FFFE, 0x83E0)
check(line(st, 0), [GREEN] * 320, "back screen, one colour, bit 15 ignored")
poke(st, 0x12340, 0x001F, 0x7C00, 0x03E0)
st.w(0xAC, 0x8000)                                  # a colour a line, from H'12340
st.w(0xAE, 0x91A0)
check([line(st, v)[5] for v in range(3)], [RED, BLUE, GREEN], "back screen, a colour a line")
st.w(0, 0x0000)
check(line(st, 0)[0], BLACK, "DISP 0, BDCLMD 0: black")
st.w(0, 0x0100)
check(line(st, 0)[0], RED, "DISP 0, BDCLMD 1: the back screen")
group("screen")

# ---- 2. pattern names: every layout of figures 4.9 and 4.10 -----------------------------
# The character is put where the layout says; dot (0, 0) is colour code 5 (or 5 in eight
# bits), so the colour RAM address is the palette field with 5 in its low bits.


def name_check(n, colors, big, words, pnc, char, entry, what, where=(0, 0)):
    st = base()
    one_plane(st, n)
    if n < 2:
        st.w(0x28, (colors << 4 | big) << 8 * n)
    else:
        st.w(0x2A, (colors << 1 | big) << 4 * (n - 2))
    st.w(0x30 + 2 * n, pnc)
    poke(st, 0, *words)
    st.vram[char] = 0x50 if colors == 0 else 5
    row = line(st, where[1])
    check(row[where[0]], c15(entry), what)
    check(sum(c != BLACK for c in row[:16]), 1, what + ", one dot")


for n in range(4):
    # two words: flips 31, 30; palette 22-16; character 14-0. H'2123 x H'20 = H'42460
    name_check(n, 0, 0, (0x006B, 0x2123), 0, 0x42460, 0x6B5, f"NBG{n} 2 words, 16 colours")
    name_check(n, 1, 0, (0x006B, 0x2123), 0, 0x42460, 0x605, f"NBG{n} 2 words, 256 colours")
name_check(0, 0, 0, (0x406B, 0x2123), 0, 0x42460, 0x6B5, "2 words, left-right", (7, 0))
name_check(0, 0, 0, (0x806B, 0x2123), 0, 0x42460, 0x6B5, "2 words, up-down", (0, 7))
# (1) 1x1, 16 colours, mode 0: palette 3-0, flips, character 9-0; auxiliary: palette 6-4
# in 7-5, character 14-10 in 4-0. H'123 + 8 x H'400 = H'2123.
name_check(0, 0, 0, (0xB123,), 0x8000 | 0xC0 | 0x08, 0x42460, 0x6B5, "(1) 1x1 16 mode 0")
name_check(0, 0, 0, (0xB523,), 0x8000 | 0xC0 | 0x08, 0x42460, 0x6B5, "(1) left-right", (7, 0))
name_check(0, 0, 0, (0xB923,), 0x8000 | 0xC0 | 0x08, 0x42460, 0x6B5, "(1) up-down", (0, 7))
name_check(0, 0, 0, (0xBD23,), 0x8000 | 0xC0 | 0x08, 0x42460, 0x6B5, "(1) both flips", (7, 7))
# (2) mode 1: character 11-0, 14-12 in auxiliary 4-2 (1-0 ignored); H'323 + 2 x H'1000
name_check(0, 0, 0, (0xB323,), 0xC000 | 0xC0 | 0x0B, 0x46460, 0x6B5, "(2) 1x1 16 mode 1")
# (3) 256 colours, mode 0: palette 6-4 in 14-12 (bit 15 and auxiliary 7-5 ignored)
name_check(0, 1, 0, (0xE123,), 0x8000 | 0x60 | 0x08, 0x42460, 0x605, "(3) 1x1 256 mode 0")
# (4) 256 colours, mode 1
name_check(0, 1, 0, (0xE323,), 0xC000 | 0x60 | 0x0B, 0x46460, 0x605, "(4) 1x1 256 mode 1")
# (5) 2x2, 16 colours, mode 0: character 11-2 in 9-0, 14-12 in auxiliary 4-2, 1-0 in 1-0.
# H'123 x 4 + 2 + 2 x H'1000 = H'248E
name_check(0, 0, 1, (0xB123,), 0x8000 | 0xC0 | 0x0A, 0x491C0, 0x6B5, "(5) 2x2 16 mode 0")
name_check(0, 0, 1, (0xB523,), 0x8000 | 0xC0 | 0x0A, 0x491C0, 0x6B5, "(5) left-right", (15, 0))
name_check(0, 0, 1, (0xB923,), 0x8000 | 0xC0 | 0x0A, 0x491C0, 0x6B5, "(5) up-down", (0, 15))
# (6) mode 1: character 13-2 in 11-0, bit 14 in auxiliary 4 (3-2 ignored; bit 14 is past
# the 4 Mbit VRAM). H'923 x 4 + 1 = H'248D
name_check(0, 0, 1, (0xB923,), 0xC000 | 0xC0 | 0x1D, 0x491A0, 0x6B5, "(6) 2x2 16 mode 1")
# (7), (8) the same with 256 colours
name_check(2, 1, 1, (0xE123,), 0x8000 | 0x60 | 0x0A, 0x491C0, 0x605, "(7) 2x2 256 mode 0")
name_check(3, 1, 1, (0xE923,), 0xC000 | 0x60 | 0x1D, 0x491A0, 0x605, "(8) 2x2 256 mode 1")
group("pattern_names")

# ---- 3. cells: the order of the dots and of a 2x2 character's cells ---------------------
for colors, step in ((0, 0x20), (1, 0x40)):
    st = base()
    one_plane(st, 0)
    st.w(0x28, colors << 4 | 1)
    poke(st, 0, 0, 0x2000)                          # character H'2000: H'40000
    for cell in range(4):
        a = 0x40000 + step * cell
        if colors == 0:                             # row 1 of each cell: dots 1-8 of it
            poke(st, a + 4, 0x1234 + 0x1111 * cell, 0x5678 + 0x1111 * cell)
        else:
            poke(st, a + 8, *[0x0102 + 0x0202 * k + 0x1010 * cell for k in range(4)])
    want = [(d + 1 + cell) if colors == 0 else d + 1 + 16 * cell for cell in (0, 1) for d in range(8)]
    check(line(st, 1)[:16], [c15(i) for i in want], f"cells 0 1, {16 if not colors else 256} colours")
    want = [(d + 1 + cell) if colors == 0 else d + 1 + 16 * cell for cell in (2, 3) for d in range(8)]
    check(line(st, 9)[:16], [c15(i) for i in want], f"cells 2 3, {16 if not colors else 256} colours")
# 2048 colours: 11 bits, no palette; 32768: RGB with bit 15 = 1; 16.77 M: 32 bits
st = base()
one_plane(st, 0)
st.w(0x28, 0x20)
poke(st, 0, 0x007F, 0x2000)
poke(st, 0x40000 + 16 * 3, 0xFC01, 0x0000, 0x07FF, 0xF800)
check(line(st, 3)[:4], [c15(0x401), BLACK, c15(0x7FF), BLACK], "2048 colours")
st.w(0x28, 0x30)
poke(st, 0x40000 + 16 * 3, 0x801F, 0x001F, 0xFC00, 0x83E0)
check(line(st, 3)[:4], [RED, BLACK, BLUE, GREEN], "32768 colours, bit 15 0 transparent")
st.w(0x20, 0x0101)
check(line(st, 3)[1], RED, "32768 colours, transparency off")
st.w(0x20, 0x0001)
st.w(0x28, 0x40)
poke(st, 0x40000 + 32 * 3, 0x8012, 0x3456, 0x0012, 0x3456, 0xFFAB, 0xCDEF)
check(line(st, 3)[:3], [(0x56, 0x34, 0x12), BLACK, (0xEF, 0xCD, 0xAB)], "16.77 M colours")
st.w(0x20, 0x0101)                                  # N0TPON: transparent dots are shown
check(line(st, 3)[1], (0x56, 0x34, 0x12), "16.77 M colours, transparency off")
group("cells")

# ---- 4. pages, planes and maps (4.7, 4.8) -----------------------------------------------
# One 16-colour dot at the top left of a page is drawn through a pattern name put at the
# page's hand-worked address; the scroll puts that page at the screen's corner.


def map_check(n, pnc, big, plsz, regs, ofs, scroll, name_at, what):
    st = base()
    one_plane(st, n)
    if big:
        st.w(0x28 if n < 2 else 0x2A, 1 << (8 * n if n < 2 else 4 * (n - 2)))
    st.w(0x30 + 2 * n, pnc)
    st.w(0x3A, plsz << 2 * n)
    st.w(0x3C, ofs << 4 * n)
    st.w(0x40 + 4 * n, regs[0] | regs[1] << 8)
    st.w(0x42 + 4 * n, regs[2] | regs[3] << 8)
    x = (0x70, 0x80, 0x90, 0x94)[n]
    st.w(x, scroll[0])
    st.w(x + (4 if n < 2 else 2), scroll[1])
    bank = name_at >> 17
    cyc = ["ffffffff"] * 4
    cyc[bank] = str(n) + "fffffff"
    cyc[3] = cyc[3][:4] + format(4 + n, "x") * 4
    cycles(st, cyc)
    if pnc >> 15:
        poke(st, name_at, 0x1300)                   # character H'300 + auxiliary H'C00
        st.w(0x30 + 2 * n, pnc | (0x0C if big else 0x03))
        a = (0xC00 + 0x3000) * 0x20 if big else 0xF00 * 0x20
    else:
        poke(st, name_at, 0x0001, 0x3C00)
        a = 0x3C00 * 0x20
    if pnc >> 15 and not big:                       # H'F00 x H'20 = H'1E000, bank A0
        cyc[0] = cyc[0][:4] + format(4 + n, "x") * 4
        cycles(st, cyc)
    st.vram[a & 0x7FFFF] = 0x50
    row = line(st, 0)
    check((row[0], sum(c != BLACK for c in row[:8])), (c15(0x15), 1), what)


R = (0x01, 0x02, 0x04, 0x08)                        # planes A, B, C, D
W2, W1 = 0x0000, 0x8000
# 1x1 page planes, 2 words, 1x1 cells: value (bits 5-0) x H'4000
for k, sc in enumerate(((0, 0), (512, 0), (0, 512), (512, 512))):
    map_check(1, W2, 0, 0, R, 0, sc, R[k] * 0x4000, f"2 words, plane {'ABCD'[k]}")
    map_check(2, W2, 1, 0, R, 1, sc, (0x40 + R[k]) * 0x1000, f"2 words 2x2, plane {'ABCD'[k]}, offset")
    map_check(0, W1, 0, 0, R, 0, sc, R[k] * 0x2000, f"1 word, plane {'ABCD'[k]}")
    map_check(3, W1, 1, 0, R, 1, sc, (0x40 + R[k]) * 0x800, f"1 word 2x2, plane {'ABCD'[k]}, offset")
# 2x1 planes: bit 0 of the value is not used; the second page follows the first
R = (0x03, 0x05, 0x07, 0x09)
for k, sc in enumerate(((512, 0), (1024 + 512, 0), (512, 512), (1024, 512))):
    page = (R[k] & ~1) + (k != 3)
    map_check(0, W2, 0, 1, R, 0, sc, page * 0x4000, f"2x1 plane {'ABCD'[k]}, page {int(k != 3)}")
# 2x2 planes: bits 1-0 are not used; pages 0 1 over 2 3
R = (0x07, 0x0A, 0x0D, 0x13)
for k, (sc, page) in enumerate((((512, 0), 1), ((1024, 512), 2), ((512, 1024 + 512), 3),
                                ((1024, 1024), 0))):
    map_check(1, W2, 0, 3, R, 0, sc, ((R[k] & ~3) + page) * 0x4000, f"2x2 plane {'ABCD'[k]}, page {page}")
# the name's place in a page: row 5, column 9 of 64 (1x1) and of 32 (2x2), two words each
for big, at in ((0, (5 * 64 + 9) * 4), (1, (5 * 32 + 9) * 4)):
    dim = 16 if big else 8
    map_check(0, W2, big, 0, (0, 0, 0, 0), 0, (9 * dim, 5 * dim), at, f"place in a page, {dim} dots")
# wrap-around: the right edge of a 1024-dot map goes on with its left edge
st = base()
one_plane(st, 0)
st.w(0x40, 0x0100)
st.w(0x70, 1023)
poke(st, 0, 0x0001, 0x2000)
st.vram[0x40000] = 0x50
check(line(st, 0)[:3], [BLACK, c15(0x15), BLACK], "wrap-around, X")
st.w(0x74, 1023)
check(line(st, 1)[1], c15(0x15), "wrap-around, Y")
group("maps")

# ---- 5. bitmaps (4.9) -------------------------------------------------------------------
for n in (0, 1):
    for sz, (w, h) in enumerate(((512, 256), (512, 512), (1024, 256), (1024, 512))):
        for colors, bits in ((0, 4), (1, 8), (2, 16)):
            st = base()
            one_plane(st, n)
            cycles(st, [format(4 + n, "x") * 8] * 4)
            st.w(0x28, (colors << 4 | sz << 2 | 2) << 8 * n)
            st.w(0x3C, 1 << 4 * n)                  # from H'20000
            st.w(0x2C, 5 << 8 * n)                  # palette H'50
            x = w - 4
            a = (0x20000 + ((h - 2) * w + x) * bits // 8) & 0x7FFFF
            st.vram[a + (1 if bits == 16 else 0)] = 0x60 if bits == 4 else 6
            b = 0x70 + 0x10 * n
            st.w(b, x)
            st.w(b + 4, h - 2)
            want = c15(0x506 if bits < 16 else 6)
            check(line(st, 0)[:2], [want, BLACK], f"NBG{n} bitmap {w}x{h}, {bits} bits")
            check(line(st, h)[:1] if h == 256 else [want], [want], f"NBG{n} bitmap {w}x{h} repeats")
            st.w(b, x + w if x + w < 2048 else x)
            check(line(st, 0)[0], want, f"NBG{n} bitmap {w} wide repeats")
group("bitmaps")

# ---- 6. colour RAM modes and the address offset (3.4, 10.1) -----------------------------
st = base()
one_plane(st, 0)
cycles(st, ["4" * 8] * 4)
st.w(0x28, 0x22)                                    # 2048-colour bitmap at 0
poke(st, 0, 0x0007, 0x0407, 0x0307)
check(line(st, 0)[:3], [c15(7), c15(0x407), c15(0x307)], "mode 1: 2048 colours")
st.w(0x0E, 0x0300)
check(line(st, 0)[1], c15(7), "mode 0: the top bit is ignored")
st.w(0x0E, 0x2300)
st.cram[0x1C:0x20] = bytes((0x80, 0x11, 0x22, 0x33))
check(line(st, 0)[:2], [(0x33, 0x22, 0x11)] * 2, "mode 2: 24 bits, the top bit ignored")
st.w(0x0E, 0x1300)
st.w(0xE4, 0x0003)                                  # adds 3 x H'100 entries
check(line(st, 0)[:2], [c15(0x307), c15(0x707)], "colour RAM address offset")
st.w(0xE4, 0x7774)
check(line(st, 0)[0], c15(0x407), "offset field of NBG0 only")
for n in range(4):
    st = base()
    one_plane(st, n)
    st.w(0xE4, 2 << 4 * n)
    poke(st, 0, 0x0001, 0x2000)
    st.vram[0x40000] = 0x50
    check(line(st, 0)[0], c15(0x215), f"offset field of NBG{n}")
group("colour_ram")

# ---- 7. scroll and zoom (5.1, 5.2) ------------------------------------------------------
st = base()
one_plane(st, 0)
cycles(st, ["4" * 8] * 4)
st.w(0x28, 0x12)                                    # 256-colour bitmap, dot x of row y = x + y
for y in range(4):
    for x in range(64):
        st.vram[512 * y + x] = x + y + 1
st.w(0x70, 3)
check(line(st, 0)[:4], [c15(i) for i in (4, 5, 6, 7)], "X scroll")
st.w(0x72, 0xFF00)
check(line(st, 0)[:2], [c15(4), c15(5)], "the X fraction alone moves nothing")
st.w(0x78, 0)
st.w(0x7A, 0x8000)                                  # magnified twice: 3.996, 4.496, 4.996
check(line(st, 0)[:5], [c15(i) for i in (4, 5, 5, 6, 6)], "X step 1/2 with a fraction")
st.w(0x72, 0)
st.w(0x78, 1)
st.w(0x7A, 0x8000)
check(line(st, 0)[:4], [c15(i) for i in (4, 5, 7, 8)], "X step 1.5")
st.w(0x78, 1)
st.w(0x7A, 0x00FF)
check(line(st, 0)[3], c15(7), "the step's low byte is ignored")
st.w(0x7C, 0)
st.w(0x7E, 0x4000)
check([line(st, v)[0] for v in (0, 3, 4, 8)], [c15(i) for i in (4, 4, 5, 6)], "Y step 1/4")
st.w(0x74, 1)
st.w(0x76, 0xC000)
check([line(st, v)[0] for v in (0, 1)], [c15(i) for i in (5, 6)], "Y scroll with a fraction")
for n in (2, 3):
    st = base()
    one_plane(st, n)
    poke(st, 0, 0x0001, 0x2000)
    poke(st, 0x40000 + 4 * 2 + 2, 0x0090)          # row 2, dot 6
    st.w(0x90 + 4 * (n - 2), 5)
    st.w(0x92 + 4 * (n - 2), 2)
    check(line(st, 0)[:3], [BLACK, c15(0x19), BLACK], f"NBG{n} scroll")
    st.w(0x92 + 4 * (n - 2), 0)
    check(line(st, 2)[1], c15(0x19), f"NBG{n} line 2")
# the quarter reduction: lines 1024-2047 come from NBG2's map registers (figure 4.16)
st = base()
one_plane(st, 0)
cycles(st, ["0000ffff", "ffffffff", "4444ffff", "ffffffff"])
st.w(0x98, 0x0002)
st.w(0x78, 4)
st.w(0x40, 0x0101)
st.w(0x48, 0x0202)
st.w(0x74, 1024)
poke(st, 0x8000, 0x0001, 0x2000, 0x0002, 0x2000)
poke(st, 0x40000, 0x5678, 0x9ABC)
check(line(st, 0)[:4], [c15(0x15), c15(0x19), c15(0x25), c15(0x29)], "reduced to 1/4, NBG2's map")
group("scroll_zoom")

# ---- 8. line scroll (5.3) ---------------------------------------------------------------
for n in (0, 1):
    st = base()
    one_plane(st, n)
    cycles(st, [format(4 + n, "x") * 8] * 4)
    st.w(0x28, 0x12 << 8 * n)
    for y in range(32):
        for x in range(64):
            st.vram[512 * y + x] = x + 8 * y + 1 & 255
    b = 0x70 + 0x10 * n
    st.w(b, 1)
    st.w(0xA0 + 4 * n, 3)                           # table at H'60000
    st.w(0x9A, 0x0E << 8 * n)                       # X, Y, step; every line
    poke(st, 0x60000, 2, 0x8000, 4, 0, 1, 0x8000, 0, 0, 1, 0, 2, 0)
    check(line(st, 0)[:4], [c15(i) for i in (36, 38, 39, 41)], f"NBG{n} line 0: X, Y, step")
    check(line(st, 1)[:3], [c15(i) for i in (10, 12, 14)], f"NBG{n} line 1: the next six words")
    st.w(0x9A, 0x22 << 8 * n)                       # X alone, every 4 lines
    poke(st, 0x60000, 5, 0, 9, 0)
    check([line(st, v)[0] for v in (0, 3, 4, 7)], [c15(i) for i in (7, 31, 43, 67)],
          f"NBG{n} X alone, every 4 lines")
    st.w(0x9A, 0x14 << 8 * n)                       # Y alone, every 2 lines: the step between
    poke(st, 0x60000, 6, 0, 1, 0)
    check([line(st, v)[0] for v in range(4)], [c15(i) for i in (50, 58, 10, 18)],
          f"NBG{n} Y alone, every 2 lines")
    st.w(0x9A, 0x38 << 8 * n)                       # the step alone, every 8 lines
    poke(st, 0x60000, 0, 0x8000, 2, 0)
    check([line(st, v)[2] for v in (7, 8)], [c15(i) for i in (59, 70)], f"NBG{n} step, every 8")
group("line_scroll")

# ---- 9. priority (11.1) and transparency ------------------------------------------------


def four(prios, codes=(1, 2, 3, 4)):
    """All four planes over each other; plane n's dots have entry 16 x (n + 1) + code."""
    st = base()
    st.w(0x20, 0x000F)
    st.w(0xF8, prios[0] | prios[1] << 8)
    st.w(0xFA, prios[2] | prios[3] << 8)
    cycles(st, ["0123ffff", "ffffffff", "4567ffff", "ffffffff"])
    for n in range(4):
        st.w(0x40 + 4 * n, (n + 1) * 0x0101)
        poke(st, (n + 1) * 0x4000, n + 1, 0x2000 + n)
        poke(st, 0x40000 + 0x20 * n, codes[n] << 12)
    return st


ENT = [c15(16 * (n + 1) + n + 1) for n in range(4)]
for prios, want in (((1, 1, 1, 1), 0), ((1, 2, 1, 1), 1), ((1, 2, 3, 3), 2), ((3, 4, 5, 7), 3),
                    ((0, 1, 1, 1), 1), ((0, 0, 1, 1), 2), ((0, 0, 0, 1), 3)):
    check(line(four(prios), 0)[0], ENT[want], f"priority {prios}")
check(line(four((0, 0, 0, 0)), 0)[0], BLACK, "priority 0 shows nothing")
check(line(four((7, 6, 5, 4), (0, 0, 3, 4)), 0)[0], ENT[2], "transparent dots show the next plane")
st = four((7, 6, 5, 4), (0, 2, 3, 4))
st.w(0x20, 0x010F)
check(line(st, 0)[0], c15(16), "N0TPON: code 0 is shown")
st.w(0x20, 0x000E)
check(line(st, 0)[0], ENT[1], "N0ON = 0")
group("priority")

# ---- 10. cycle patterns and the limits on the planes (3.3, 4.5, table 5.2) --------------
st = four((7, 6, 5, 4))
for cyc, want, what in ((["f123ffff", "ffffffff", "4567ffff", "ffffffff"], 1, "no name read"),
                        (["0123ffff", "ffffffff", "f567ffff", "ffffffff"], 1, "no character read"),
                        (["ffffffff", "0123ffff", "4567ffff", "ffffffff"], None, "wrong bank"),
                        (["0123ffff", "ffffffff", "4567ffff", "44444444"], 0, "extra reads")):
    cycles(st, cyc)
    check(line(st, 0)[0], BLACK if want is None else ENT[want], f"cycle patterns: {what}")
cycles(st, ["ffffffff", "0123ffff", "4567ffff", "ffffffff"])
check(render_line(st, 0, cycles=False)[0], ENT[0], "cycle patterns ignored on request")
st.w(0x0E, 0x1200)                                  # VRAM-A whole: bank A1 uses A0's pattern
for n in range(4):
    st.w(0x40 + 4 * n, (n + 9) * 0x0101)
    poke(st, (n + 9) * 0x4000, n + 1, 0x2000 + n)
cycles(st, ["0123ffff", "ffffffff", "4567ffff", "ffffffff"])
check(line(st, 0)[0], ENT[0], "VRAM-A not split")
st.w(0x0E, 0x1300)
check(line(st, 0)[0], BLACK, "VRAM-A split: A1 has its own pattern")
# 256 colours need two character reads
st = base()
one_plane(st, 0)
st.w(0x28, 0x10)
poke(st, 0, 0, 0x2000)
st.vram[0x40000] = 9
cycles(st, ["0fffffff", "ffffffff", "4fffffff", "ffffffff"])
check(line(st, 0)[0], BLACK, "256 colours, one read: nothing")
cycles(st, ["0fffffff", "ffffffff", "4ffffff4", "ffffffff"])
check(line(st, 0)[0], c15(9), "256 colours, two reads")
# reduced to 1/2: two pattern name reads and, for 16 colours, two character reads
st.w(0x28, 0)
st.w(0x98, 1)
st.vram[0x40000] = 0x90
for cyc, want, what in ((["0fffffff", "ffffffff", "44ffffff", "ffffffff"], BLACK, "one name read"),
                        (["00ffffff", "ffffffff", "4fffffff", "ffffffff"], BLACK, "one character read"),
                        (["00ffffff", "ffffffff", "44ffffff", "ffffffff"], c15(9), "two of each")):
    cycles(st, cyc)
    check(line(st, 0)[0], want, f"reduced to 1/2, {what}")
for chctl, zm, gone, what in ((0x0040, 0, (1, 2, 3), "NBG0 16.77 M"), (0x0020, 0, (2,), "NBG0 2048"),
                              (0x0030, 0, (2,), "NBG0 32768"), (0x2000, 0, (3,), "NBG1 2048"),
                              (0x3000, 0, (3,), "NBG1 32768"), (0x0000, 2, (2,), "NBG0 to 1/4"),
                              (0x0010, 1, (2,), "NBG0 256 to 1/2"), (0x0000, 1, (), "NBG0 16 to 1/2"),
                              (0x1000, 0x100, (3,), "NBG1 256 to 1/2"), (0x0000, 0x200, (3,), "NBG1 to 1/4")):
    for n in (1, 2, 3):
        prios = [1, 1, 1, 1]
        prios[n] = 2
        st = four(prios)
        st.w(0x28, chctl)
        st.w(0x98, zm)
        # the planes' own reads as they were; character data from B1 for the odd planes
        own = render_line(st, 0, cycles=False)[0]
        if n in gone:
            check(own != ENT[n], True, f"{what}: NBG{n} is not shown")
        elif not (n == 1 and (chctl >> 8 or zm >> 8)):
            check(own, ENT[n], f"{what}: NBG{n} stays")
st = four((7, 6, 5, 4))
check(rules(st), [], "a legal state has no remarks")
cycles(st, ["f12fffff", "ffffffff", "4567ffff", "ffffffff"])
check([s[:4] for s in rules(st)], ["NBG0", "NBG3"], "rules: the planes without reads")
cycles(st, ["0123ffff", "ffffffff", "45f67fff", "ffffffff"])
check(rules(st), ["NBG3: character reads outside table 3.4: T4 after T3"], "rules: table 3.4")
group("cycle_patterns")

# ---- 11. colour calculation (12.1) ------------------------------------------------------


def two(top, second, ctl, na=0, lb=0, prios=(2, 1)):
    """NBG0 and NBG1 as 32768- and 256-colour bitmaps: RGB top over a palette second."""
    st = base()
    st.w(0x20, 3)
    st.w(0x28, 0x1232)
    st.w(0x3C, 0x0020)
    st.w(0xF8, prios[0] | prios[1] << 8)
    cycles(st, ["4444ffff", "ffffffff", "55ffffff", "ffffffff"])
    poke(st, 0, top)
    st.vram[0x40000] = 1 if second is not None else 0
    col(st, 1, second or 0)
    poke(st, 0x7FFFE, 0x7C00)
    st.w(0xEC, ctl)
    st.w(0x108, na)
    st.w(0x10E, lb)
    return st


A, B = 0x8000 | 31, 31 << 5                         # red over green (248 each)
check(line(two(A, B, 0), 0)[0], RED, "no calculation")
check(line(two(A, B, 2), 0)[0], RED, "only the top plane's enable counts")
check(line(two(A, B, 1, 0x00), 0)[0], (240, 7, 0), "ratio 0: 31 to 1")        # 240.25, 7.75
check(line(two(A, B, 1, 0x0F), 0)[0], (124, 124, 0), "ratio 15: 16 to 16")
check(line(two(A, B, 1, 0x1F1F), 0)[0], (0, 248, 0), "ratio 31: 0 to 32")
check(line(two(A, B, 1, 0x1F08), 0)[0], (178, 69, 0), "ratio 8 is NBG0's: 23 to 9")  # 178.25, 69.75
check(line(two(A, B, 0x201, 0x081F), 0)[0], (178, 69, 0), "CCRTMD: the second plane's ratio")
check(line(two(A, None, 1, 0x0F), 0)[0], (124, 0, 124), "over the back screen")
check(line(two(A, None, 0x201, 0, 0x1F00), 0)[0], BLUE, "CCRTMD: the back screen's ratio")
check(line(two(A, B, 0x101, 0x1F), 0)[0], (248, 248, 0), "CCMD: added, the ratio ignored")
check(line(two(0x8010, 0x0014, 0x101), 0)[0], (255, 0, 0), "CCMD: clipped at 255")   # 128 + 160
check(line(two(A, B, 2, 0x0F00, 0, (1, 2)), 0)[0], (124, 124, 0), "NBG1 on top")
check(line(two(0, None, 0x7F), 0)[0], BLUE, "the back screen alone is not calculated")
for n in (2, 3):
    st = four((1, 1, 1, 1))
    st.w(0x20, 1 << n)
    st.w(0xEC, 1 << n)
    st.w(0x10A, 0x1F << 8 * (n & 1))
    check(line(st, 0)[0], BLACK, f"NBG{n}'s enable and ratio")
group("colour_calculation")

# ---- 12. colour offset (chapter 13) -----------------------------------------------------


def shifted(st, en, sel=0):
    st.w(0x110, en)
    st.w(0x112, sel)
    for k, d in enumerate((0x010, 0x1F0, 0x100, 0x1FF, 0x0FF, 0x001)):
        st.w(0x114 + 2 * k, d)                      # A: +16, -16, -256; B: -1, +255, +1
    return line(st, 0)[0]


check(shifted(two(0x8000 | 16 << 10 | 16 << 5 | 16, None, 0), 1), (144, 112, 0), "offset A")
check(shifted(two(0x8000 | 16 << 10 | 16 << 5 | 16, None, 0), 1, 1), (127, 255, 129), "offset B")
check(shifted(two(0xFFFF, None, 0), 1), (255, 232, 0), "clipped at 255 and 0")
check(shifted(two(0xFFFF, None, 0), 0x7E), (248, 248, 248), "only the top plane's enable")
check(shifted(two(0, None, 0), 0x20), (16, 0, 0), "the back screen, offset A")
check(shifted(two(0, None, 0), 0x20, 0x20), (0, 255, 249), "the back screen, offset B")
check(shifted(two(A, B, 1, 0x0F), 1), (140, 108, 0), "after the colour calculation")
for n in range(1, 4):
    st = four((1, 1, 1, 1))
    st.w(0x20, 1 << n)
    r, g, b = ENT[n]
    check(shifted(st, 1 << n), (r + 16, max(0, g - 16), 0), f"NBG{n}'s enable")
group("colour_offset")

# ---- 13. writes during the picture, and the state file ----------------------------------
st = base()
poke(st, 0x7FFFC, 0x001F, 0x7C00)
st.w(0xAE, 0xFFFE)
st.writes = [(100, 0xAE, 0xFFFF), (200, 0x00, 0x0000)]
_, _, pic = render(State(st.pack()))
check([pic[v][0] for v in (0, 99, 100, 199, 200, 223)], [RED, RED, BLUE, BLUE, BLACK, BLACK],
      "register writes by line")
check(st.r(0xAE), 0xFFFE, "render leaves the state as it was")
for bad in (b"", bytes(528896 + 5)):
    try:
        State(bad)
        check("accepted", "refused", f"a state of {len(bad)} bytes")
    except ValueError:
        check(1, 1, "")
group("writes")

# ---- 14. the sprite layer (Gate 6; chapter 9, 10.1, table 11.1) ---------------------------
# Figure 9.1, a letter a bit, highest first: P priority, C ratio, D dot colour, S shadow,
# p and c priority and ratio bits that are dot colour bits too (table 9.1).
LAYOUT = ["PPCCCDDDDDDDDDDD", "PPPCCDDDDDDDDDDD", "SPCCCDDDDDDDDDDD", "SPPCCDDDDDDDDDDD",
          "SPPCCCDDDDDDDDDD", "SPPPCDDDDDDDDDDD", "SPPPCCDDDDDDDDDD", "SPPPCCCDDDDDDDDD",
          "PDDDDDDD", "PCDDDDDD", "PPDDDDDD", "CCDDDDDD", "pDDDDDDD", "pcDDDDDD", "ppDDDDDD",
          "ccDDDDDD"]


def sprite_state(ctl, *data, eight=False, back=0x8000 | 8):
    """The sprite layer over a dark red back screen; dots of row 0."""
    st = base()
    st.w(0xE0, ctl)
    poke(st, 0x7FFFE, back)
    fb = bytearray(0x40000)
    for k, d in enumerate(data):
        if eight:
            fb[k] = d
        else:
            fb[2 * k], fb[2 * k + 1] = d >> 8, d & 255
    return st, Sprites(fb, 1 if eight else 0)


def sline(st, spr):
    return render_line(st, 0, sprites=spr)


for kind, text in enumerate(LAYOUT):
    eight = len(text) == 8
    for pr in range(1 << text.lower().count("p")):
        for cc in range(1 << text.lower().count("c")):
            bits = {"p": format(pr, "08b"), "c": format(cc, "08b")}
            low = {"p": text.lower().count("p"), "c": text.lower().count("c")}
            word, dc, seen = 0, 0, {"p": 0, "c": 0}
            for k, ch in enumerate(text):
                key, b = ch.lower(), 0
                if key in seen:
                    b = int(bits[key][8 - low[key] + seen[key]])
                    seen[key] += 1
                elif ch == "D":
                    b = int(len(text) - 1 - k in (0, 2))            # dot colour 5
                word = word << 1 | b
                if ch in "Dpc":
                    dc = dc << 1 | b
            st, spr = sprite_state(kind, word, eight=eight, back=0x8000)
            for k in range(8):                              # register k: priority, ratio
                a, sh = 2 * (k >> 1), 8 * (k & 1)
                st.w(0xF0 + a, st.r(0xF0 + a) | (2 if k == pr else 0) << sh)
                st.w(0x100 + a, st.r(0x100 + a) | (15 if k == cc else 31) << sh)
            st.w(0xEC, 0x40)
            st.w(0xE0, kind | 7 << 8)                       # always: priority <= 7
            want = tuple(c * 16 >> 5 for c in c15(dc))
            check(sline(st, spr)[0], want, f"sprite type {kind:X}, priority {pr}, ratio {cc}")
group("sprite types, priority and ratio registers")

st, spr = sprite_state(0x20, 0x8000, 0xFFFF, 0x001F, 0x0000, 0x07FE, 0x07FF)
st.w(0xF0, 5)
dark = (64, 0, 0)
check(sline(st, spr)[:6], [BLACK, (248, 248, 248), RED, dark, dark, c15(0x7FF)],
      "RGB and palette mixed, 0000H transparent, shadow data not shown")
st.w(0xE0, 0)                                       # 8000H is palette data: register 2
check(sline(st, spr)[:1], [dark], "palette only: priority register 2 is 0, transparent")
st.w(0xF2, 1)
check(sline(st, spr)[:1], [BLACK], "palette only: colour 0")
st.w(0xE6, 0x30)
check(sline(st, spr)[2], c15(0x31F), "colour RAM offset")
st, spr = sprite_state(0x20, 0x83E0)
fb = bytearray(spr.fb)
fb[1024 * 7 + 2 * 9:1024 * 7 + 2 * 9 + 2] = b"\xFC\x00"
st.w(0xF0, 1)
pic = render(st, sprites=Sprites(fb))[2]
check((pic[0][0], pic[7][9], pic[7][8]), (GREEN, BLUE, dark), "row and column")
fb = bytearray(0x40000)
fb[1024 * 3 + 5], fb[512 * 300 + 5] = 7, 9
st.w(0xE0, 8)
check((Sprites(fb, 1).data(5, 3), Sprites(fb, 3).data(5, 300)), (7, 9), "8-bit addresses")

for prio, want in ((0, RED), (2, RED), (3, GREEN), (4, GREEN)):     # against NBG0 at 3
    st = two(0x801F, None, 0)
    st.w(0xF8, 3)
    st.w(0xE0, 0x20)
    st.w(0xF0, prio)
    _, spr = sprite_state(0, 0x83E0)
    check(sline(st, spr)[0], want, f"priority {prio} against 3: the sprite first when equal")
group("sprite data, transparency, order")

for cond, number, msb, want in ((0, 3, 0, 0), (0, 4, 0, 1), (0, 5, 0, 1), (1, 3, 0, 0),
                                (1, 4, 0, 1), (1, 5, 0, 0), (2, 3, 0, 1), (2, 4, 0, 1),
                                (2, 5, 0, 0), (3, 0, 0, 0), (3, 0, 1, 1)):
    st, spr = sprite_state(cond << 12 | number << 8, 0x001F, back=0x8000)
    col(st, 0x1F, msb << 15 | 0x1F)
    st.w(0xF0, 4)
    st.w(0x100, 15)
    st.w(0xEC, 0x40)
    check(sline(st, spr)[0], (124, 0, 0) if want else RED, f"condition {cond}, {number}, {msb}")
    st.w(0xEC, 0)
    check(sline(st, spr)[0], RED, "SPCCEN = 0: never")
st, spr = sprite_state(0x3020, 0x801F, back=0x8000)
st.w(0xF0, 4)
st.w(0x100, 15)
st.w(0xEC, 0x40)
check(sline(st, spr)[0], (124, 0, 0), "condition 3: RGB dots always")
st.w(0xEC, 0x140)
poke(st, 0x7FFFE, 0x83E1)
check(sline(st, spr)[0], (255, 248, 0), "added")
st.w(0xEC, 0)
st.w(0x110, 0x40)
st.w(0x114, 0x1F0)
check(sline(st, spr)[0], (232, 0, 0), "the sprite layer's colour offset")
st = two(0x801F, None, 0)                           # NBG0 over a sprite, by each ratio
st.w(0xF8, 3)
st.w(0xE0, 0x20)
st.w(0xF0, 2)
st.w(0x100, 7)
st.w(0x108, 23)
_, spr = sprite_state(0, 0x83E0)
for ctl, want in ((0x001, (62, 186, 0)), (0x201, (186, 62, 0))):
    st.w(0xEC, ctl)
    check(sline(st, spr)[0], want, f"NBG0 over a sprite, CCCTL {ctl:03X}")
group("sprite colour calculation")

print(f"vdp2_ref: {checks} checks, {fails} failures")
sys.exit(1 if fails else 0)
