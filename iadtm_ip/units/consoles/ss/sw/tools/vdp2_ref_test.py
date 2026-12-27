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

# ---- Gate 8 step 1: windows (chapter 8) and shadows (chapter 14) -------------------------


def runs(row):
    """A row as [(first dot, colour)] where the colour changes."""
    return [(k, c) for k, c in enumerate(row) if k == 0 or c != row[k - 1]]


def solid(st, n):
    """Plane n all green (colour 0, shown) over a red back screen, VRAM left 0."""
    one_plane(st, n)
    st.w(0x20, 0x101 << n)
    cycles(st, [str(n) * 4 + str(4 + n) * 4] + ["ffffffff"] * 3)
    col(st, 0, 0x03E0)
    poke(st, 0x7FFFE, 0x801F)


def win_state(ctl):
    """NBG0 all green over a red back screen; ctl is NBG0's window control."""
    st = base()
    solid(st, 0)
    st.w(0xD0, ctl)
    return st


def rect(st, n, x0, y0, x1, y1):
    for k, d in enumerate((2 * x0 + 1, y0, 2 * x1, y1)):        # H0 is bit 1; bit 0 unused
        st.w(0xC0 + 8 * n + 2 * k, d)


check(runs(line(win_state(0), 0)), [(0, GREEN)], "no window: NBG0")
st = win_state(0x02)                                            # W0, its inside transparent
rect(st, 0, 3, 2, 5, 4)
want = [(0, GREEN), (3, RED), (6, GREEN)]
check([runs(line(st, v)) for v in range(6)],
      [[(0, GREEN)]] * 2 + [want] * 3 + [[(0, GREEN)]], "W0 inside, border included")
st.w(0xD0, 0x03)
check([runs(line(st, v)) for v in (1, 2, 4, 5)],
      [[(0, RED)], [(0, RED), (3, GREEN), (6, RED)], [(0, RED), (3, GREEN), (6, RED)],
       [(0, RED)]], "W0 outside")
for r in ((5, 2, 4, 4), (3, 4, 5, 2)):
    rect(st, 0, *r)
    check(runs(line(st, 3)), [(0, RED)], f"start past end {r}: all outside")
rect(st, 0, 4, 0, 4, 0)
check(runs(line(st, 0)), [(0, RED), (4, GREEN), (5, RED)], "one dot")

st = win_state(0x08)                                            # W1 has its own registers
rect(st, 1, 2, 0, 3, 0)
check(runs(line(st, 0)), [(0, GREEN), (2, RED), (4, GREEN)], "W1")
rect(st, 0, 3, 0, 5, 0)
for ctl, want in ((0x0A, [(0, GREEN), (2, RED), (6, GREEN)]),       # either
                  (0x8A, [(0, GREEN), (3, RED), (4, GREEN)]),       # both
                  (0x8B, [(0, GREEN), (2, RED), (3, GREEN)]),       # W1 and not W0
                  (0x0B, [(0, RED), (4, GREEN), (6, RED)]),         # W1 or not W0
                  (0x00, [(0, GREEN)]), (0x80, [(0, RED)]),         # none: OR no, AND all
                  (0x05, [(0, GREEN)])):                            # areas without enables
    st.w(0xD0, ctl)
    check(runs(line(st, 0)), want, f"W0 and W1, control {ctl:02X}")

st = win_state(0x02)                                            # line window at H'30008
rect(st, 0, 0, 1, 319, 3)
st.w(0xD8, 0x8001)
st.w(0xDA, 0x8005)                                              # bit 0 unused
poke(st, 0x30008, 0, 638, 4, 8, 0xFC02, 0xFC07, 10, 8, 0, 638)
check([runs(line(st, v)) for v in range(5)],
      [[(0, GREEN)], [(0, GREEN), (2, RED), (5, GREEN)], [(0, GREEN), (1, RED), (4, GREEN)],
       [(0, GREEN)], [(0, GREEN)]], "line window: an entry a line, from the screen's top")
group("normal windows")

for n, reg, sh in ((1, 0xD0, 8), (2, 0xD2, 0), (3, 0xD2, 8)):
    st = base()
    solid(st, n)
    rect(st, 0, 1, 0, 2, 0)
    st.w(reg, 0x02 << sh)
    check(runs(line(st, 0)[:8]), [(0, GREEN), (1, RED), (3, GREEN)], f"NBG{n}'s own control")
st = win_state(0)                                               # the colour calculation's
rect(st, 0, 3, 0, 5, 0)
st.w(0xEC, 1)
st.w(0x108, 15)
mixed = (124, 124, 0)
for ctl, want in ((0x0000, [(0, mixed)]), (0x0200, [(0, mixed), (3, GREEN), (6, mixed)]),
                  (0x0300, [(0, GREEN), (3, mixed), (6, GREEN)]), (0x8000, [(0, GREEN)])):
    st.w(0xD6, ctl)
    check(runs(line(st, 0)), want, f"colour calculation window {ctl:04X}")

dark = (64, 0, 0)
st, spr = sprite_state(0x12, 0x001F, 0x801F, 0x8000, 0x0000)    # type 2, sprite window on
st.w(0xF0, 5)
check(sline(st, spr)[:4], [RED, RED, dark, dark], "the window bit is not colour or shadow")
st.w(0xD4, 0x2000)
check(sline(st, spr)[:4], [RED, dark, dark, dark], "sprites outside the sprite window")
st.w(0xD4, 0x3000)
check(sline(st, spr)[:4], [dark, RED, dark, dark], "sprites inside the sprite window")
st.w(0xD4, 0x0200)
rect(st, 0, 0, 0, 0, 0)
check(sline(st, spr)[:2], [dark, RED], "sprites and W0")
st.w(0xD4, 0)
st.w(0xF0, 0)
solid(st, 0)
poke(st, 0x7FFFE, 8)
st.w(0xD0, 0x20)
check(sline(st, spr)[:4], [GREEN, dark, dark, GREEN], "NBG0 and the sprite window")
for ctl, what in ((0x02, "not enabled"), (0x11, "a type without the bit"), (0x18, "type 8")):
    st.w(0xE0, ctl)
    check(sline(st, spr)[:4], [GREEN] * 4, f"sprite window, {what}: nothing inside")
group("the screens' windows, the sprite window")


def shadow_state(sdstl, *data, kind=2, prio=5):
    """NBG0 green at priority 3 in dots 0-3, back screen red elsewhere; sprites on both."""
    st, spr = sprite_state(kind, *(data * 2), back=0x801F)
    solid(st, 0)
    st.w(0xF8, 3)
    col(st, 4, 0x7C00)
    rect(st, 0, 4, 0, 319, 239)
    st.w(0xD0, 0x02)
    st.w(0xF0, prio)
    st.w(0xE2, sdstl)
    return st, spr


hg, hr, hb = (0, 124, 0), (124, 0, 0), (0, 0, 124)
none = (0x07FE, 0x8000, 0x8004, 0x0004)                 # normal, transparent, sprite, no shadow
for sdstl, want in ((0x000, [GREEN, GREEN, hb, BLUE, RED, RED, hb, BLUE]),
                    (0x001, [hg, GREEN, hb, BLUE, RED, RED, hb, BLUE]),
                    (0x020, [GREEN, GREEN, hb, BLUE, hr, RED, hb, BLUE]),
                    (0x100, [GREEN, GREEN, hb, BLUE, RED, RED, hb, BLUE]),
                    (0x121, [hg, hg, hb, BLUE, hr, hr, hb, BLUE]),
                    (0x01E, [GREEN, GREEN, hb, BLUE, RED, RED, hb, BLUE])):
    st, spr = shadow_state(sdstl, *none)
    check(sline(st, spr)[:8], want, f"shadows, SDSTL {sdstl:03X}")
for prio, want in ((0, [GREEN] * 4 + [RED] * 4), (2, [GREEN] * 4 + [hr, hr, hb, BLUE]),
                   (3, [hg, hg, hb, BLUE, hr, hr, hb, BLUE])):
    st, spr = shadow_state(0x121, *none, prio=prio)
    check(sline(st, spr)[:8], want, f"shadows at priority {prio} against 3")
st, spr = shadow_state(0x121, *none, kind=0x12)
check(sline(st, spr)[:8], [hg, GREEN, BLUE, BLUE, hr, RED, BLUE, BLUE],
      "with the sprite window only the normal shadow is left")
st, spr = shadow_state(0x121, 0x87FE, 0x8000, 0x801F, 0x07FE, kind=0x22)
check(sline(st, spr)[:4], [(240, 248, 8), BLACK, RED, hg], "RGB data has no MSB shadow")
st, spr = shadow_state(0x121, 0x87FE, kind=2)
st.w(0xF0, 0x0005)
check(sline(st, spr)[:1], [hg], "shadow code with the top bit: a normal shadow")
st, spr = shadow_state(0x121, *none)
st.w(0xD4, 0x0300)                                      # sprites only inside W0
check(sline(st, spr)[:8], [GREEN] * 4 + [hr, hr, hb, BLUE], "no shadow where a window hides it")
st, spr = shadow_state(0x001, 0x07FE)
st.w(0xEC, 1)
st.w(0x108, 15)
st.w(0x110, 1)
st.w(0x116, 0x1FC)                                      # green - 4
check(sline(st, spr)[0], (62, 60, 0), "after colour calculation and offset")
group("shadows")

# ---- Gate 8 step 2: special functions (10.3, 11.2, 12.2) and mosaic (4.11) ---------------


def ramp(n, bits=0, pnc=0):
    """Plane n with the codes 1-8 in each cell's row 0, 9-F and 1 in row 1, 2-9 in row 2; its
    pattern names carry the special bits, 2 the priority's and 1 the calculation's."""
    st = base()
    one_plane(st, n)
    cycles(st, [str(n) * 4 + "ffff", str(4 + n) * 8, "ffffffff", "ffffffff"])
    if pnc:
        st.w(0x30 + 2 * n, 0x8004 | bits << 8)              # one word: character H'1000
    else:
        poke(st, 0, *([bits << 12, 0x1000] * 64))
    poke(st, 0x20000, 0x1234, 0x5678, 0x9ABC, 0xDEF1, 0x2345, 0x6789)
    poke(st, 0x7FFFE, 0x8000)
    return st


row0 = [c15(k) for k in range(1, 9)]
red8 = Sprites(b"\x80\x1F" * 8 + bytes(0x40000 - 16))       # red, RGB, in dots 0-7


def against(st, n, prio, mode, codes=0):
    """Dots 0-7 that show plane n at prio over a sprite of priority 2, in a special mode."""
    st.w(0xF8 + 2 * (n >> 1), prio << 8 * (n & 1))
    st.w(0xEA, mode << 2 * n)
    st.w(0x26, codes)
    st.w(0xE0, 0x20)
    st.w(0xF0, 2)
    got = line(st, 0)[:0] + render_line(st, 0, sprites=red8)[:8]
    for k, c in enumerate(got):
        check(c in (RED, row0[k]), True, "either the plane or the sprite")
    return "".join(".x"[c != RED] for c in got)


for n in range(4):
    for pnc in (0, 1):
        for prio, mode, bits, codes, want in (
                (2, 0, 2, 0, "........"), (3, 0, 0, 0, "xxxxxxxx"),         # the register
                (2, 1, 2, 0, "xxxxxxxx"), (3, 1, 1, 0, "........"),         # the character
                (3, 2, 2, 0x0006, ".xxxx..."), (2, 2, 2, 0x00F1, "x......x"),   # the dot
                (3, 2, 1, 0x00FF, "........")):                             # not its character
            check(against(ramp(n, bits, pnc), n, prio, mode, codes), want,
                  f"NBG{n}, priority {prio}, mode {mode}, bits {bits}, codes {codes:02X}")
    st = ramp(n, 2)
    st.w(0x24, 1 << n)
    check(against(st, n, 3, 2, 0x06FF), ".xxxx...", f"NBG{n} with function code B")
st = ramp(0, 0)
st.w(0xF8, 1)
st.w(0xEA, 1)
check(line(st, 0)[:2], [BLACK, BLACK], "priority 1 made 0: transparent")
st = ramp(0, 2)
st.w(0xF8, 0)
st.w(0xEA, 1)
check(line(st, 0)[:2], row0[:2], "priority 0 made 1: shown")
group("special priority")


def calculated(st, n, mode, codes=0, on=1):
    """Which of dots 0-7 are mixed with the blue back screen."""
    st.w(0xEE, mode << 2 * n)
    st.w(0x26, codes)
    st.w(0xEC, on << n)
    st.w(0x108 + 2 * (n >> 1), 15 << 8 * (n & 1))
    poke(st, 0x7FFFE, 0xFC00)
    return "".join(".x"[c[2] == 124] for c in line(st, 0)[:8])


for n in range(4):
    for mode, bits, codes, want in ((0, 0, 0, "xxxxxxxx"), (1, 1, 0, "xxxxxxxx"),
                                    (1, 2, 0, "........"), (2, 1, 0x06, ".xxxx..."),
                                    (2, 2, 0xFF, "........"), (3, 0, 0, "..x....x")):
        st = ramp(n, bits)
        col(st, 3, 0x8003)
        col(st, 8, 0x8008)
        check(calculated(st, n, mode, codes), want, f"NBG{n}, calculation mode {mode}, {bits}")
        check(calculated(st, n, mode, codes, 0), "........", "and not without its enable")
for bmpna, prm, ccm, want in ((0x20, 1, 0, True), (0x10, 1, 0, False), (0x10, 0, 1, True),
                              (0x20, 0, 1, False)):         # a bitmap's bits
    st = two(0x801F, None, 0)
    st.w(0x20, 1)
    st.w(0x2C, bmpna)
    st.w(0xF8, 1)
    st.w(0xEA, prm)
    st.w(0xEE, ccm)
    st.w(0xEC, 1)
    st.w(0x108, 15)
    got = line(st, 0)[0]
    check(got, (124, 0, 124) if want else BLUE if prm else RED, f"bitmap bits {bmpna:02X}")
st = two(0x801F, None, 1, 15)
st.w(0xEE, 3)
check(line(st, 0)[0], (124, 0, 124), "mode 3: RGB dots always")
group("special colour calculation")

for n in range(4):
    st = ramp(n)
    st.w(0x22, 0x1200 | 1 << n)                             # 3 wide, 2 high
    want0 = [c15(k) for k in (1, 1, 1, 4, 4, 4, 7, 7, 7, 2, 2, 2)]
    want2 = [c15(k) for k in (2, 2, 2, 5, 5, 5, 8, 8, 8, 3, 3, 3)]
    check([line(st, v)[:12] for v in range(3)], [want0, want0, want2], f"NBG{n} mosaic 3 x 2")
    st.w(0x22, 0x1200 | 15 & ~(1 << n))
    check(line(st, 1)[0], c15(9), "mosaic on the other planes only")
st = ramp(0)
st.w(0x22, 0xF101)                                          # 2 wide, 16 high
st.w(0x70, 3)
st.w(0x74, 2)
check([line(st, v)[:4] for v in (0, 15)], [[c15(5)] * 2 + [c15(7)] * 2] * 2,
      "areas count from the screen's corner, not the plane's")
rect(st, 0, 1, 0, 1, 0)
st.w(0xD0, 0x02)
check(line(st, 0)[:4], [c15(5), BLACK, c15(7), c15(7)], "windows act on the screen's dots")
group("mosaic")

def columns(n, ctl, table, cyc, reg=0x100, x=0, y=0, zoom=0):
    """Plane n as a 16-colour bitmap whose rows 0-15 are the codes 0-F, its cell scroll table at
    H'40000: the code at the left of each of the first cells."""
    st = base()
    one_plane(st, n)
    st.w(0x20, 0x101 << n)
    st.w(0x28, 2 << 8 * n)
    cycles(st, [str(4 + n) * 8, "ffffffff", cyc, cyc])
    for row in range(16):
        poke(st, row * 256, *([row * 0x1111] * 128))
    st.w(0x70 + 16 * n, x)
    st.w(0x74 + 16 * n, y)
    if zoom:
        st.w(0x98, zoom << 8 * n)
        st.w(0x78 + 16 * n, 2)
    st.w(0x9A, ctl)
    st.w(0x9C, 2)
    st.w(0x9E, 1)                                           # its lowest bit is not used
    poke(st, 0x40000, *table)
    return st


def codes(row, *at):
    return [row[h][0] >> 3 for h in at]


tab = [0, 0, 3, 0, 5, 0, 1, 0x8000, 0xF802, 0x80FF, 7, 0]   # 0, 3, 5, 1.5, 2.5, 7
for n in (0, 1):
    cyc = "cfffffff" if n == 0 else "ffdfffff"
    st = columns(n, 1 << 8 * n, tab, cyc)
    check(codes(line(st, 0), 0, 7, 8, 15, 16, 24, 32, 40), [0, 0, 3, 3, 5, 1, 2, 7], f"NBG{n}")
    check(codes(line(st, 4), 0, 8, 16, 24), [4, 7, 9, 5], f"NBG{n}, line 4")
    st = columns(n, 1 << 8 * n, tab, cyc, x=5, y=2)
    check(codes(line(st, 0), 0, 2, 3, 10, 11), [2, 2, 5, 5, 7], f"NBG{n}: the plane's own cells")
    st.w(0x76 + 16 * n, 0x8000)
    check(codes(line(st, 0), 19, 27), [4, 5], "fractions are added")         # 1.5 + 2.5, 5.0
    st = columns(n, 1 << 8 * n, tab, cyc, zoom=1)
    st.w(0x10, 0x4444 + 0x1111 * n)
    check(codes(line(st, 0), 0, 7, 8, 15, 16), [0, 0, 3, 3, 5], f"NBG{n} at a half: two cells each")
    st = columns(n, 1 << 8 * n, tab, "ffffcfff" if n == 0 else "fffdffff")
    check(codes(line(st, 0), 0, 8, 16), [0, 0, 0], "no read in the slots allowed: nothing added")
    st = columns(n, 0x101, tab, "cdffffff")
    check(codes(line(st, 0), 0, 8, 16), [0, 5, 2] if n == 0 else [3, 1, 7], "both: alternately")
    st.w(0x22, 0x0700 | 1 << n)
    check(codes(line(st, 0), 0, 8, 16), [0, 0, 0], "mosaic goes before it")
group("vertical cell scroll")

# ---- Gate 8 step 3: line colour (7.1, 11.3), extended calculation and blur (12.1) --------


def images(ccctl, lnclen=0, mode=1, second=2, third=2, rgb3=False):
    """Dots of four images: a red RGB sprite (priority 7), NBG0 green (6), NBG1 blue (5), over a
    white back screen; the line colour is 128 red. second, third = 0 leave a plane out."""
    st = base()
    st.w(0x0E, mode << 12 | 0x300)
    st.w(0x20, 0x300 | bool(second) | bool(third) << 1)     # their codes 0 are shown
    st.w(0x28, (0x32 if rgb3 else 0x02) << 8 | 0x02)        # bitmaps
    cycles(st, ["4444ffff", "5555ffff", "ffffffff", "ffffffff"])
    st.w(0x3C, 0x0010)
    st.w(0xF8, 0x0506)
    st.w(0xE4, 0x0010)                                      # NBG1's colours from entry 256
    if mode == 2:
        for i, d in ((0, 0x0000F800), (256, 0x00F80000), (16, 0x00000080)):
            st.cram[4 * i:4 * i + 4] = d.to_bytes(4, "big")
    else:
        col(st, 0, 0x03E0), col(st, 256, 0x7C00), col(st, 16, 0x0010)
    poke(st, 0x7FFFE, 0x7FFF)
    poke(st, 0x40000, 0xF810, 0xF810)                       # bits over 10 are not used
    st.w(0xA8, 2)
    st.w(0xEC, ccctl)
    st.w(0xE8, lnclen)
    st.w(0xE0, 0x720)
    st.w(0xF0, 7)
    st.w(0x100, 15)
    st.w(0x108, 0x1F1F), st.w(0x10E, 0x1F1F)                # second side: only the second
    return st, Sprites(b"\x80\x1F" + bytes(0x40000 - 2))


def dot0(*a, **k):
    st, spr = images(*a, **k)
    return sline(st, spr)[0]


half = lambda c: tuple((248 * (i == 0) * 16 + x * 16) >> 5 for i, x in enumerate(c))
G, B2, L = (0, 248, 0), (0, 0, 248), (128, 0, 0)
check(dot0(0x40), half(G), "sprite over NBG0")
check(dot0(0x40, 0x20), half(L), "line colour put under the sprite")
check(dot0(0x40, 0x1F), half(G), "but not for the other screens' bits")
check(dot0(0x00, 0x20), RED, "seen only by calculation")
check(dot0(0x240, 0x20), L, "its own ratio on the second side: 0 to 32")
check(dot0(0x140, 0x20), (255, 0, 0), "added")
st, spr = images(0x40, 0x20)
st.w(0xA8, 0x8002)
poke(st, 0x40002, 0x0100)
check(render_line(st, 1, sprites=Sprites(b"\x80\x1F" * 600 + bytes(0x40000 - 1200)))[0], half(B2),
      "a line colour a line")
for n in range(4):
    st = ramp(n)
    st.w(0xEC, 1 << n)
    st.w(0x108 + 2 * (n >> 1), 31 << 8 * (n & 1))
    st.w(0xE8, 1 << n)
    poke(st, 0x40000, 0x0010)
    st.w(0xA8, 2)
    check(line(st, 0)[0], L, f"NBG{n}'s line colour bit")
group("line colour screen")

q = lambda *parts: tuple(sum(k * c[i] for k, c in parts) >> 2 for i in range(3))
for mode in (0, 1, 2):
    for rgb3 in (False, True):
        ok = mode == 0 or rgb3
        for on2 in (0, 1):
            what = f"colour RAM mode {mode}, third {'RGB' if rgb3 else 'palette'}, second's bit {on2}"
            third = (0, 0, 248)
            want = q((2, G), (2, third)) if on2 and ok else G
            if rgb3:                                        # NBG1's dots are RGB: 0000H shown
                want = q((2, G), (2, BLACK)) if on2 else G
            got = images(0x440 | on2, 0, mode, rgb3=rgb3)
            check(sline(*got)[0], half(want), what)
            for on3 in (0, 1):                              # line colour, then NBG0 and NBG1
                got = images(0x440 | on2 << 5 | on3, 0x20, mode, rgb3=rgb3)
                want = L                                    # its third is NBG0, a palette plane
                if on2 and mode == 0:
                    want = q((2, L), (1, G), (1, BLACK if rgb3 else B2)) if on3 else q((2, L), (2, G))
                check(sline(*got)[0], half(want), what + f", line colour, third's bit {on3}")
check(dot0(0x441, third=0), half(q((2, G), (2, (248, 248, 248)))), "the back screen is RGB")
check(dot0(0x440, second=0, third=0), half((248, 248, 248)), "and has no bit of its own")
st, spr = images(0x641, mode=0)
check(sline(st, spr)[0], q((2, G), (2, B2)), "extended, the second's ratio 0 to 32")
for low, third in ((3, G), (5, RED)):                       # NBG2 (4) third, over or under the sprite
    st, spr = images(0x403, mode=0)
    st.w(0x20, 0x707)
    cycles(st, ["4444ffff", "5555ffff", "2fffffff", "f6ffffff"])
    st.w(0x48, 0x1010)
    poke(st, 0x40000, 0, 0x3000)
    st.w(0xE4, 0x0210), col(st, 512, 0x03E0)
    st.w(0xF8, 0x0607), st.w(0xFA, 4), st.w(0xF0, low)
    check(sline(st, spr)[0], q((2, B2), (2, third)), f"three planes and a sprite of priority {low}")
group("extended colour calculation")


def blurred(ccctl, prio=1, mode=0, x=0):
    st = ramp(0)
    st.w(0x0E, mode << 12 | 0x300)
    for k in range(9):
        col(st, k, k)                                       # red = code * 8
    st.w(0xEC, ccctl)
    st.w(0x108, 31)
    st.w(0xF8, prio)
    return st


reds = lambda row: [c[0] for c in row[:8]]
want = [(2 * a + b + c) * 8 >> 2 for a, b, c in
        ((1, 1, 1), (2, 1, 2), (3, 2, 1), (4, 3, 2), (5, 4, 3), (6, 5, 4), (7, 6, 5), (8, 7, 6))]
check(reds(line(blurred(0xA001), 0)), want, "NBG0 on top, blurred: 0 to 32")
check(reds(line(blurred(0xA000), 0)), [8 * k for k in range(1, 9)], "only by calculation")
check(reds(line(blurred(0xA001, mode=1), 0)), [0] * 8, "colour RAM mode 1: no blur")
check(reds(line(blurred(0xC001), 0)), [0] * 8, "another screen's blur")
st = blurred(0xA441)                                        # under a sprite, no extension
st.w(0xE0, 0x720), st.w(0xF0, 7), st.w(0x100, 31), st.w(0xE8, 0x3F)
check(reds(render_line(st, 0, sprites=red8)), want, "as the second; line colour and extension off")
st = blurred(0x8040)
st.w(0xE0, 0x720), st.w(0xF0, 7), st.w(0x100, 31)
spr = Sprites(b"\x80\x04\x80\x08\x80\x0C\x80\x10" + bytes(0x40000 - 8))
check(reds(render_line(st, 0, sprites=spr))[:4], [32, 56, 72, 104], "the sprite layer's")
group("blur")

# ---- Gate 8 step 4: RBG0 by rotation parameters (4.7, 4.8, chapter 6) ------------------------
# The map is a 512 x 256 bitmap of 2,048 colours whose dot (x, y) has code 64 (y mod 32) + x mod 64,
# so a colour says which dot was read. Each check gives the (x, y) that 6.1's formula must reach.
WORDS = dict(xst=0, yst=4, zst=8, dxst=0x0C, dyst=0x10, dx=0x14, dy=0x18, a=0x1C, b=0x20, c=0x24,
             d=0x28, e=0x2C, f=0x30, mx=0x44, my=0x48, kx=0x4C, ky=0x50)
PLACES = dict(px=0x34, py=0x36, pz=0x38, cx=0x3C, cy=0x3E, cz=0x40)
PLAIN = dict(dyst=1, dx=1, a=1, e=1, kx=1, ky=1)


def params(st, adr, **k):
    """A rotation parameter table at adr: PLAIN (the picture as it is) with k's changes; the bits that
    figure 6.2 leaves blank are ones."""
    poke(st, adr, *[0] * 48)
    for name, d in {**PLAIN, **k}.items():
        if name in PLACES:
            poke(st, adr + PLACES[name], int(d) & 0x3FFF | 0xC000)
        else:
            d = round(d * 65536) & 0xFFFFFFFF
            whole = {"kx": 8, "ky": 8, "xst": 13, "yst": 13, "zst": 13, "mx": 14, "my": 14}.get(
                name, 3 if name[0] == "d" and len(name) > 1 else 4)
            d = d & (1 << 16 + whole) - 1 | 0xFFFFFFFF << 16 + whole & 0xFFFFFFFF
            d |= 0 if name[0] == "k" else 0x3F
            poke(st, adr + WORDS[name], d >> 16, d & 0xFFFF)


BITMAP = b"".join((64 * (y % 32) + x % 64).to_bytes(2, "big") for y in range(256) for x in range(512))


def turned(**k):
    """RBG0 alone from BITMAP in VRAM-B, its table A at H'20000."""
    st = base()
    st.w(0x0E, 0x13F0)                                      # B0 and B1: character data
    st.w(0x20, 0x1010)                                      # code 0 is shown
    st.w(0x2A, 0x2200)
    st.w(0x3E, 0x0022)
    st.w(0xFC, 1)
    st.w(0xBC, 1)
    st.w(0xAC, 1)                                           # the back screen: H'3FFFE
    st.vram[0x40000:] = BITMAP
    params(st, 0x20000, **k)
    return st


def at(x, y):
    return c15(64 * (y % 32) + x % 64)


def reaches(st, want, what, lines=(0, 1, 37, 223), dots=(0, 1, 2, 3, 100, 101, 319), whole=False):
    pic = render(st)[2] if whole or st.writes else {v: line(st, v) for v in lines}
    for v in lines:
        check([pic[v][h] for h in dots],
              [BLACK if want(h, v) is None else at(*want(h, v)) for h in dots], f"{what}, line {v}")


reaches(turned(), lambda h, v: (h, v), "nothing turned")
reaches(turned(mx=5.5, my=-3), lambda h, v: (h + 5, v - 3), "moved; rounded down")
reaches(turned(mx=-0.25), lambda h, v: (h - 1, v), "rounded down below 0 too")
reaches(turned(kx=0.5, ky=2), lambda h, v: (h // 2, 2 * v), "scaled")
reaches(turned(kx=-1, ky=-0.75), lambda h, v: (-h, -3 * v // 4), "mirrored")
reaches(turned(a=0, b=-1, d=1, e=0, px=160, py=112, cx=160, cy=112), lambda h, v: (272 - v, h - 48),
        "a quarter turn about (160, 112)")
reaches(turned(a=0.5, e=0.25, px=100, py=40, cx=60, cy=8),
        lambda h, v: (((h - 100) + 40) // 2 + 60, ((v - 40) + 32) // 4 + 8), "viewpoint and centre")
reaches(turned(c=2, f=-3, zst=9, pz=4, cz=1), lambda h, v: (h + 10 + 6, v - 15 - 9), "Z")
reaches(turned(c=2, f=-3, zst=9, pz=4, cz=1, kx=2, ky=0.5),
        lambda h, v: (2 * (h + 10) + 6, (v - 15) // 2 - 9), "only the line from the viewpoint is scaled")
reaches(turned(xst=10, yst=-7, dxst=1.5, dyst=0.25, dx=0.5, dy=-1),
        lambda h, v: ((20 + 3 * v + h) // 2, (-28 + v - 4 * h) // 4), "the screen turned")
reaches(turned(a=1.5, b=0.5, d=-0.25, e=2, dx=0.5, dy=1.25),
        lambda h, v: ((4 * v + 6 * h + 5 * h) // 8, (32 * v - 2 * h + 40 * h) // 16), "both turned")
group("rotation formula")

st = turned(xst=4, yst=2)
params(st, 0x20080, xst=9)
st.w(0xB0, 1)
reaches(st, lambda h, v: (h + 9, v), "parameter B, 80H on")
st.w(0xB0, 0)
st.w(0xBE, 0x0041)                                          # bit 6 and bit 0 are not used
reaches(st, lambda h, v: (h + 4, v + 2), "table address bit 6")
st = turned()
params(st, 0x20304, xst=7)
st.w(0xBE, 0x0182)
reaches(st, lambda h, v: (h + 7, v), "table address, low bits by 4")
# Xst is read on the first line and where RPRCTL says so
st = turned(xst=4, dxst=1)
poke(st, 0x20000, 20)
st.writes = [(10, 0xB2, 1), (20, 0xB2, 2), (30, 0xB2, 0x100)]
reaches(st, lambda h, v: (h + 20 + (v if v < 10 else v - 10), v if v < 20 else v - 20),
        "Xst read again on line 10, Yst on line 20", lines=(0, 9, 10, 11, 19, 20, 21, 30, 40))
st = turned(dxst=1)
reaches(st, lambda h, v: (h + v, v), "the step on from line to line", lines=(1, 2, 200), whole=True)
check(line(st, 50)[3], at(53, 50), "the same for a line drawn alone")
group("rotation parameter table")

# screen over (4.7): the map is 512 x 256
for over, want in ((0, lambda h, v: (h, v)),
                   (2, lambda h, v: (h - 100, v - 30) if 100 <= h and 30 <= v else None),
                   (3, lambda h, v: (h - 100, v - 30) if 100 <= h and 30 <= v else None)):
    st = turned(xst=-100, yst=-30)
    st.w(0x3A, over << 10)
    reaches(st, want if over else lambda h, v: (h - 100, v - 30), f"over process {over}",
            lines=(0, 29, 30, 31), dots=(0, 99, 100, 101, 319))
    st = turned(xst=400, yst=200)
    st.w(0x3A, over << 10)
    reaches(st, (lambda h, v: (h + 400, v + 200)) if over == 0 else
            (lambda h, v: (h + 400, v + 200) if h < 112 and v < (56 if over == 2 else 312) else None),
            f"over process {over}, the far edges", lines=(0, 55, 56), dots=(0, 111, 112, 319))
st = turned(xst=400)
st.w(0x3A, 2 << 14)
reaches(st, lambda h, v: (h + 400, v), "B's bits are not A's")
group("screen over")


def tiles(pages=0, pnc=0x8000, over=0, **k):
    """RBG0 in 16-colour cells: characters 1-15 at H'40020 on are solid in their number; the map's
    names are in VRAM-A0, plane i's first name is character i + 1 (of 15)."""
    st = base()
    st.w(0x0E, 0x13F2)
    st.w(0x20, 0x0010)
    st.w(0x38, pnc)
    st.w(0x3A, over << 10 | pages << 8)
    st.w(0xFC, 1)
    st.w(0xBC, 1)
    for c in range(1, 16):
        st.vram[0x40000 + 32 * c:0x40020 + 32 * c] = bytes([17 * c]) * 32
    params(st, 0x20000, **k)
    return st


for wide, high, pages in ((1, 1, 0), (2, 1, 1), (2, 2, 3)):
    for i in range(16):
        x, y = i % 4 * 512 * wide, i // 4 * 512 * high
        st = tiles(pages, 0x8008, mx=x, my=y)      
        for k in range(8):                                  # planes at pages 0, 4, 8, 12 by turns
            st.w(0x50 + 2 * k, 0x0400 if k % 2 == 0 else 0x0C08)
        for k in range(4):
            poke(st, 0x8000 * k, 0xA000 | k + 1)
        check(line(st, 0)[0], c15(0xA0 | i % 4 + 1), f"plane {i}, {wide} x {high} pages")
        st.w(0x50 + (i & ~1), 0x0C0C)                       # its own register, to page 12
        check(line(st, 0)[0], c15(0xA4), f"plane {i}'s register")
    st = tiles(pages, 0x8008, mx=512 * wide - 1, my=512 * high - 1)
    n = wide * high - 1 if high == 2 else wide - 1
    poke(st, 0x2000 * n + 0x1FFE, 0xA009)
    check(line(st, 0)[0], c15(0xA9), f"the last dot of plane A, {wide} x {high} pages")
st = tiles(0, 0x8008)
st.w(0x2A, 0x0100)                                          # 2 x 2 cells: a page is 2 KB, so the
poke(st, 0x0800, 0xA001), poke(st, 0x1000, 0xA002)          # offset 1 is VRAM-A1
params(st, 0x20080)
for rpmd, regs, want in ((0, (0x0010, 1, 0), 0xA4), (0, (0x0001, 1, 0), None),
                         (1, (0x0001, 0, 2), 0xA8), (1, (0x0010, 0, 2), None)):
    st.w(0xB0, rpmd)
    for a, d in zip((0x3E, 0x50, 0x60), regs):
        st.w(a, d)
    check(line(st, 0)[0], c15(want) if want else BLACK, f"{'AB'[rpmd]}'s map registers {regs}")
# over pattern: one word whatever the name size is; the size of the character
for pnc in (0x8008, 0x0008):
    st = tiles(0, pnc, 1, mx=-4)
    st.w(0xB8, 0xB007), st.w(0xBA, 0xC003)
    check(line(st, 0)[:4], [c15(0xB7)] * 4, f"over pattern, PNCR {pnc:04X}")
    st.w(0x0E, 0x13F0)
    check(line(st, 0)[0], c15(0xB7), "it needs no pattern name bank")
st = tiles(0, 0x8008, 1, mx=-16, my=-16)
st.w(0x2A, 0x0100)                                          # 2 x 2 cells: characters 4-7
st.w(0xB8, 0xB401)
want = [c15(0xB5)] * 8 + [c15(0xB4)] * 8
check(line(st, 0)[:16], want, "over pattern of 2 x 2 cells, left-right")
check(line(st, 8)[:16], [c15(0xB7)] * 8 + [c15(0xB6)] * 8, "its lower cells")
group("rotation map")

# the banks (6.2)
st = turned()
for ramctl, seen in ((0x13F0, True), (0x1330, False), (0x1130, True), (0x13C0, False), (0x13A0, False)):
    st.w(0x0E, ramctl)
    row = [line(st, v)[5] for v in (0, 127, 128, 200)]
    want = [at(5, 0), at(5, 127), at(5, 128), at(5, 200)]
    if ramctl == 0x1330:                                    # B1 (lines 128 on) is not RBG0's
        want[2:] = [BLACK] * 2
    if ramctl == 0x13C0:
        want[:2] = [BLACK] * 2
    if ramctl == 0x13A0:
        want = [BLACK] * 4
    check(row, want, f"RAMCTL {ramctl:04X}")
st = ramp(0)                                                # NBG0's data in RBG0's bank
row = line(st, 0)
check(row[0] != BLACK, True, "NBG0 alone")
st.w(0x0E, st.r(0x0E) | 0x55)
check(line(st, 0), row, "RBG0 off: the bank bits mean nothing")
st.w(0x20, st.r(0x20) | 0x10)
check(line(st, 0)[0], BLACK, "RBG0 on: its banks' cycle patterns are not used")
group("rotation banks")

# RBG0 among the screens
red = turned()
red.vram[0x40000:] = b"\x00\x1F" * 0x20000                  # all red
st = State(red.pack())
st.w(0x20, 0x1111)                                          # NBG0: a bitmap of code 0, green
st.w(0x28, 0x02), st.w(0x10, 0x4444), st.w(0x12, 0xFFFF)
col(st, 0, 0x03E0)
for r0, n0, want in ((1, 1, RED), (2, 1, RED), (1, 2, GREEN), (0, 1, GREEN)):
    st.w(0xFC, r0), st.w(0xF8, n0)
    check(line(st, 0)[0], want, f"priority RBG0 {r0}, NBG0 {n0}")
st.w(0xFC, 1), st.w(0xF8, 1)
st.w(0xE0, 0x20), st.w(0xF0, 1)
check(sline(st, Sprites(b"\xFC\x00" + bytes(0x3FFFE)))[:2], [BLUE, RED], "the sprite first of equals")
st.w(0xE0, 0)
st.w(0xEC, 0x10), st.w(0x10C, 15)
check(line(st, 0)[0], (124, 124, 0), "its calculation bit and ratio")
st.w(0xEC, 0x210), st.w(0x108, 31)
check(line(st, 0)[0], GREEN, "the second's ratio")
st.w(0xEC, 0x10), st.w(0xE8, 0x10), st.w(0xA8, 2), st.w(0x10C, 31)
poke(st, 0x40000, 0x7C00)
st.w(0x0E, 0x13F0)
check(line(st, 0)[1], c15(0x7C00 & 0x7FF), "its line colour bit")
st.w(0xEC, 0)
st.w(0xC0, 4), st.w(0xC2, 0), st.w(0xC4, 8), st.w(0xC6, 255)
st.w(0xD4, 0x0003)
check(line(st, 0)[1:7], [GREEN, RED, RED, RED, GREEN, GREEN], "its window")
st.w(0xD4, 0)
st.w(0x110, 0x10), st.w(0x114, 0x1F8)
check(line(st, 0)[1], (240, 0, 0), "its colour offset bit")
st.w(0x110, 0), st.w(0xE6, 3)
check(line(st, 0)[1], c15(0x31F), "its colour RAM offset")
st = turned()
st.w(0x22, 0x3210)
reaches(st, lambda h, v: (h // 3 * 3, v), "mosaic, across only")
st = turned()
st.w(0xEA, 0x100), st.w(0xFC, 6)
st.w(0x2E, 0)
st.w(0x20, 0x1111), st.w(0x28, 0x02), st.w(0x10, 0x4444), st.w(0xF8, 7), st.w(0x20, 0x1010 | 0x101)
check(line(st, 0)[1], c15(0), "special priority, the bitmap's bit 0: under NBG0")
st.w(0x2E, 0x20)
check(line(st, 0)[1], at(1, 0), "bit 1: 7, over it")
st = tiles(0, 0x8208)
poke(st, 0, 0xA00E)
st.w(0xEA, 0x200), st.w(0xFC, 0), st.w(0x24, 0x10), st.w(0x26, 0x8000)
check(line(st, 0)[0], c15(0xAE), "special priority by code B")
st.w(0x26, 0x0080)
check(line(st, 0)[0], BLACK, "its code select bit")
st = turned()
st.w(0x0E, 0x03F0), st.w(0xEC, 0x9010), st.w(0x10C, 31)
check([c[0] for c in line(st, 0)[:4]], [0, 6, 10, 18], "its blur")
check([c[0] for c in line(st, 1)[:4]], [c[0] for c in line(st, 0)[:4]], "its blur starts again on the next line")
st = turned(kx=1)
st.w(0x20, 0x10), st.w(0x2A, 0x4200)                        # 16.77 M colours: two words a dot
st.vram[0x40000:0x40010] = bytes((128, 1, 2, 3, 0, 4, 5, 6, 128, 7, 8, 9, 128, 10, 11, 12))
check(line(st, 0)[:4], [(3, 2, 1), BLACK, (9, 8, 7), (12, 11, 10)], "16.77 M colours")
group("RBG0 among the screens")

# ---- Gate 8 step 5: coefficient tables (6.4), parameter modes 2 and 3 (6.3), RBG1 --------------------


def coefs(ktctl, *data, ramctl=0x13F1, short=False, over=2, **k):
    """turned() with a coefficient table for A at H'10000 (in VRAM-A0, given to it by RAMCTL)."""
    st = turned(**k)
    st.w(0x0E, ramctl)
    st.w(0x3A, over << 10)
    st.w(0xB4, ktctl)
    poke(st, 0x20054, 0x8000 if short else 0x4000, 0)       # KAst: by 2 or by 4
    for i, d in enumerate(data):
        poke(st, 0x10000 + i * (2 if short else 4), *([d] if short else [d >> 16, d & 0xFFFF]))
    return st


def step(st, x=0.0, y=0.0, a=0x20000):
    """The table's deltas: x a dot, y a line; 10 fraction bits, a sign and 9 bits."""
    for ofs, d in ((0x58, y), (0x5C, x)):
        d = round(d * 65536) & 0x3FFFFFF | 0xFC00003F
        poke(st, a + ofs, d >> 16, d & 0xFFFF)
    return st


ONE = 0x10000
# where the number goes: modes 0-3, two words and one
for mode, want in ((0, (20, 14)), (1, (20, 7)), (2, (10, 14)), (3, None)):
    for short in (False, True):
        n = 0x0800 if short else 2 * ONE                    # 2.0
        if mode == 3:
            n = 0x7FFD & (-3 << 2 | 1) if short else 0x00FFFD40     # -2.75: Xp
            want = (10 - 3, 7)
        st = coefs(1 | short << 1 | mode << 2, *[n] * 8, short=short, xst=10, yst=7, over=0)
        check(line(st, 0)[0], at(*want), f"coefficient mode {mode}, {'one word' if short else 'two'}")
for short, n, want in ((True, 0x7C00, -10), (False, 0x00FF0000, -10), (True, 0x0200, 5), (False, 0x8000, 5),
                       (False, 0x7F7F0000, 1270), (True, 0x3C00, 150)):
    st = coefs(1 | short << 1 | 1 << 2, n, short=short, xst=10, over=0)
    check(line(st, 0)[0], at(want, 0), f"scale {n:X}")
# a coefficient a dot, a line; the fraction of the address
st = step(coefs(5, *[k * ONE for k in range(1, 9)], xst=1), 1)
check(line(st, 0)[:5], [at((k + 1) * (k + 1), 0) for k in range(5)], "one a dot")
check(line(st, 3)[:5], [at((k + 1) * (k + 1), 3) for k in range(5)], "the same on each line")
st = step(coefs(5, *[k * ONE for k in range(1, 9)], xst=1), 0.5, 1)
check(line(st, 2)[:5], [at((k // 2 + 3) * (k + 1), 2) for k in range(5)], "half a step a dot, one a line")
st = step(coefs(5, *[k * ONE for k in range(1, 9)], xst=1), 1)
st.w(0x0E, 0x13F0)                                          # no bank for coefficients
check(line(st, 0)[:5], [at(k + 1, 0) for k in range(5)], "no bank: dot 0's for the line")
st.w(0x0E, 0x13F4)                                          # A1 is; the table is in A0
check(line(st, 0)[:3], [BLACK] * 3, "in a bank that is not for it")
st = step(coefs(5, *[k * ONE for k in range(1, 9)], xst=1), 0, 1)
st.writes = [(3, 0xB2, 4), (5, 0xB2, 0x400)]
pic = render(st)[2]
check([pic[v][1] for v in range(8)], [at(2 * k, v) for v, k in enumerate((1, 2, 3, 1, 2, 3, 4, 5))],
      "KAst read again where RPRCTL says so")
for ktaof, ktctl, a in ((1, 5, 0x50000), (2, 5, 0x10000), (4, 5, 0x10000), (1, 7, 0x30000), (3, 7, 0x70000)):
    st = coefs(ktctl, short=ktctl == 7, xst=1, over=0, ramctl=0x1300)       # per line, any bank
    st.w(0x20, 0x1010), st.w(0xB6, ktaof | 0x700)
    poke(st, a, *([0x0C00] if ktctl == 7 else [3, 0]))
    st.w(0x0E, 0x13F0)
    check(line(st, 0)[1], at(6, 0), f"KTAOF {ktaof}, KTCTL {ktctl}")
# transparent
st = step(coefs(5, ONE, ONE | 1 << 31, ONE, xst=1), 1)
check(line(st, 0)[:3], [at(1, 0), BLACK, at(3, 0)], "the top bit: transparent")
st = step(coefs(4, ONE, ONE | 1 << 31, ONE, xst=1), 1)
check(line(st, 0)[:3], [at(1, 0), at(2, 0), at(3, 0)], "table off")
# colour RAM: its second half, ten bits of the address
for short in (False, True):
    st = step(coefs(5 | short << 1, xst=1, ramctl=0x93F0), 1)
    n = 0x400 if short else 0x200
    poke(st, 0x20054, 0xFC00 + n - 1 & 0xFFFF)
    for k, d in ((n - 1, 3), (0, 2), (1, 4)):
        d = d << (10 if short else 16)
        if short:
            col(st, 1024 + k, d)
        else:
            col(st, 1024 + 2 * k, d >> 16), col(st, 1025 + 2 * k, d & 0xFFFF)
    check(line(st, 0)[:3], [at(3, 0), at(4, 0), at(12, 0)], f"in colour RAM, {2 - short} words")
group("coefficient tables")


def pair(rpmd, ktctl=0):
    """A shows the map as it is, B moved by (20, 40)."""
    st = coefs(ktctl, ONE, ONE | 1 << 31, ONE | 1 << 31, ONE)
    params(st, 0x20080, mx=20, my=40)
    poke(st, 0x200D4, 0x4010, 0)
    poke(st, 0x10040, 2, 0), poke(st, 0x10044, 0x8000, 0)
    st.w(0xB0, rpmd)
    return st


A, B = (lambda h: at(h, 0)), (lambda h: at(h + 20, 40))
st = step(pair(2, 0x05), 1)
check(line(st, 0)[:4], [A(0), B(1), B(2), A(3)], "mode 2: A's top bit chooses")
st = step(step(pair(2, 0x505), 1), 1, a=0x20080)
check(line(st, 0)[1:3], [at(2 + 20, 40), at(4 + 20, 40)], "B's own coefficient, dot 0's for the line")
poke(st, 0x10040, 0x8002)
check(line(st, 0)[:4], [A(0), BLACK, BLACK, A(3)], "whose top bit is transparent")
st = pair(3)
st.w(0xC0, 4), st.w(0xC4, 8), st.w(0xC6, 100)
st.w(0xD6, 2)
check(line(st, 0)[1:6], [A(1), B(2), B(3), B(4), A(5)], "mode 3: B in the window's area")
st.w(0xD6, 3)
check(line(st, 0)[1:6], [B(1), A(2), A(3), A(4), B(5)], "or outside")
st.w(0xD6, 0)
check(line(st, 0)[1:6], [A(k) for k in range(1, 6)], "no window: A")
st.w(0xD6, 0x20)
st.w(0xE0, 0x12)
check(sline(st, Sprites(b"\x00\x00\x80\x00\x00\x00" + bytes(0x3FFFA)))[:3], [A(0), B(1), A(2)],
      "the sprite window")
st.w(0xD6, 2)
step(step(st, 1), 0, a=0x20080)
st.w(0xB4, 0x505)
check(line(st, 0)[:5], [A(0), BLACK, at(24, 40), at(26, 40), at(28, 40)], "mode 3: a coefficient each")
st = coefs(0x0300, ramctl=0x13F4)                           # B's table in A1, by its own offset
params(st, 0x20080, xst=1)
poke(st, 0x200D4, 0x2000, 0), step(st, 1, a=0x20080)
poke(st, 0x24000, 0x0400, 0x0800, 0x0C00)
st.w(0xB0, 1), st.w(0xB6, 0x0100)
check(line(st, 0)[:3], [at(1, 0), at(4, 0), at(9, 0)], "B's KTAOF, a coefficient a dot")
group("rotation parameter modes")

# the line colour with a coefficient's seven bits (6.4)
for rpmd, klce, want in ((0, 0x10, 0x5), (0, 0x1000, None), (1, 0x1000, 0x6), (1, 0x10, None),
                         (2, 0x10, 0x5), (3, 0x1010, 0x6), (3, 0x10, None)):
    st = pair(rpmd, 0x101 | klce)
    poke(st, 0x10000, 0x0500 | 1), poke(st, 0x10040, 0x0600 | 1)
    st.w(0xEC, 0x10), st.w(0x10C, 31), st.w(0xE8, 0x10)
    st.w(0xA8, 1), st.w(0xAA, 0x9000)
    poke(st, 0x32000, 0xFFFF)                               # entry H'7FF: its top four bits stay
    st.w(0xD6, 0x80)                                        # and of nothing: all of the screen
    check(line(st, 0)[0], c15(0x7FF if want is None else 0x780 | want), f"line colour, mode {rpmd}, {klce:04X}")
st = pair(0, 0x13)
poke(st, 0x10000, 0x0500 | 1)
st.w(0xEC, 0x10), st.w(0x10C, 31), st.w(0xE8, 0x10), st.w(0xA8, 1), st.w(0xAA, 0x9000)
poke(st, 0x20054, 0x8000), poke(st, 0x32000, 0xFFFF)
check(line(st, 0)[0], c15(0x7FF), "none in one word")
st = step(pair(0, 0x11), 1)                                 # high resolution: both halves of a dot
st.w(0, 0x8002), st.w(0x0E, st.r(0x0E) & 0x0FFF)
st.w(0xEC, 0x10), st.w(0x10C, 31), st.w(0xE8, 0x10), st.w(0xA8, 1), st.w(0xAA, 0x9000)
poke(st, 0x32000, 0x0380)
for k in range(4):
    poke(st, 0x10000 + 4 * k, 0x0500 + 0x100 * k | 1, 0)
check(line(st, 0)[:8], [c15(0x385 + k // 2) for k in range(8)], "a colour a dot in high resolution")
group("line colour from coefficients")


def second_plane(pnc=0x8008, prio=0x0002):
    """RBG1 in cells over RBG0: names in B1, characters in B0; RBG0 a bitmap in A1."""
    st = base()
    st.w(0x20, 0x1030)
    st.w(0x0E, 0x130C)
    st.w(0x2A, 0x2200), st.w(0x3E, 0x0001)
    st.w(0xFC, 1), st.w(0xF8, prio)
    st.w(0x30, pnc), st.w(0x3A, 2 << 14)
    st.w(0xBC, 0), st.w(0xBE, 0x8000)                       # the tables at H'10000
    st.w(0x3E, 0x0031 if pnc >> 15 else 0x0011)
    for k in range(8):
        st.w(0x60 + 2 * k, 0x3030)
    params(st, 0x10000), params(st, 0x10080)
    for c in range(1, 16):
        st.vram[0x40000 + 32 * c:0x40020 + 32 * c] = bytes([17 * c]) * 32
    st.vram[0x20000:0x40000] = BITMAP[:0x20000]
    return st


st = second_plane()
poke(st, 0x60000, 0xA003, 0xA000)
check(line(st, 0)[7:9], [c15(0xA3), at(8, 0)], "RBG1's cell, RBG0 beside it")
st.w(0xF8, 1)
check(line(st, 0)[0], at(0, 0), "RBG0 first of equals")
st.w(0xF8, 2)
params(st, 0x10080, mx=8)
check(line(st, 0)[0], at(0, 0), "by parameter B")
params(st, 0x10080)
st.w(0x20, 0x1020)
check(line(st, 0)[0], BLACK, "not without RBG0")
st.w(0x20, 0x103F)
st.w(0x28, 0x00), st.w(0x2A, 0x2200 | 0), st.w(0xFA, 0x0707)
cycles(st, ["01234567"] * 4)
check(line(st, 0)[7:9], [c15(0xA3), at(8, 0)], "no other scroll screen with it")
st.w(0x28, 0x02)
check(line(st, 0)[7:9], [c15(0xA3), at(8, 0)], "NBG0's bitmap bit is not RBG1's")
st.w(0x22, 0x0201)
params(st, 0x10080, mx=6)
check(line(st, 0)[:4], [c15(0xA3)] * 3 + [at(3, 0)], "its mosaic is NBG0's bit")
st = second_plane()
poke(st, 0x60000, 0xA003, 0xA003)
st.w(0xB4, 0x0101), st.w(0x0E, 0x130D)                      # coefficients in A0, for both
poke(st, 0x10054, 0x0000), poke(st, 0x100D4, 0x0010)
poke(st, 0, 1, 0, 1, 0), poke(st, 0x40, 1, 0, 0x8001, 0, 1, 0)
step(st, 1, a=0x10000), step(st, 1, a=0x10080)
check(line(st, 0)[:3], [c15(0xA3), at(1, 0), c15(0xA3)], "a coefficient for each plane")
st.w(0xB0, 2)
check(line(st, 0)[:3], [c15(0xA3)] * 3, "in mode 2 B's is dot 0's, for RBG1 too")
group("RBG1")


# ---- Gate 8 step 6: high resolution, interlace (chapter 2), VDP1's framebuffer modes ------
def field(st, v, even=0, spr=None):
    """Line v of a field of an interlaced picture."""
    st = State(st.pack())
    st.even = even
    return render_line(st, v, sprites=spr)


def flat(tvmd, n=0):
    """NBG0 or NBG1 alone from BITMAP in VRAM-B, code 0 shown."""
    st = base()
    st.w(0, tvmd)
    st.w(0x20, 0x101 << n)
    st.w(0x28, 0x22 << 8 * n)
    st.w(0x3C, 0x22)
    st.w(0xF8, 1 << 8 * n)
    st.w(0xAC, 1)                                           # the back screen: H'3FFFE
    cycles(st, ["ffffffff", "ffffffff"] + [str(4 + n) * 4 + "ffff"] * 2)
    st.vram[0x40000:] = BITMAP
    return st


for t, want in ((0x8002, (640, 224)), (0x8003, (704, 224)), (0x8012, (640, 240)),
                (0x80C3, (704, 224)), (0x80C0, (320, 224))):
    st = flat(t)
    check(size(st), want, f"size, TVMD {t:04X}")
    row = line(st, 3)
    w = want[0]
    check([row[h] for h in (0, 1, 63, 65, w - 1)],
          [at(h, 6 if t & 0xC0 else 3) for h in (0, 1, 63, 65, w - 1)], "a plane dot for each dot")
st = flat(0x8002)
st.w(0x78, 0), st.w(0x7A, 0x8000)
check(line(st, 0)[:5], [at(k, 0) for k in (0, 0, 1, 1, 2)], "zoomed")
st = flat(0x8002)
st.w(0x22, 0x0201)
check(line(st, 0)[:5], [at(k, 0) for k in (0, 0, 0, 3, 3)], "mosaic of 3 of its dots")
st = flat(0x8002)
cycles(st, ["ffffffff", "ffffffff", "ffff4444", "ffff4444"])
check(line(st, 0)[0], BLACK, "T4-T7 are not used")
st.w(0, 0x8000)
check(line(st, 0)[1], at(1, 0), "but are in the normal mode")
st = turned()
st.w(0, 0x8002)
check([line(st, 1)[h] for h in (0, 1, 2, 3, 638, 639)], [at(k, 1) for k in (0, 0, 1, 1, 319, 319)],
      "RBG0's dots are twice as wide")
for n in (0, 1):
    st = columns(n, 1 << 8 * n, tab, "cfffffff" if n == 0 else "ffdfffff")
    st.w(0, 0x8002)
    check(codes(line(st, 4), 0, 8, 16, 24), [4] * 4, f"NBG{n}: no vertical cell scroll")
group("high resolution planes")

for t, dots in ((0x8000, (5, 10)), (0x8002, (10, 21))):
    st = flat(t)
    st.w(0xC0, 10), st.w(0xC4, 21), st.w(0xC2, 2), st.w(0xC6, 5)
    st.w(0xD0, 0x02)
    shown = [c != BLACK for c in line(st, 2)]
    check([h for h in range(1, 60) if not shown[h]], list(range(dots[0], dots[1] + 1)), "window's columns")
    check(line(st, 1)[12], at(12, 1), "not above it")
st = flat(0x80C0)
st.w(0xC0, 10), st.w(0xC4, 21), st.w(0xC2, 5), st.w(0xC6, 8)
st.w(0xD0, 0x02)
check([[field(st, v, e)[7] != BLACK for v in range(1, 6)] for e in (0, 1)],
      [[True, False, False, False, True]] * 2, "double density: lines 2-4 of each field")
for y, seen in ((0x1FB, False), (0x1FC, True), (0x1FF, True)):
    st.w(0xC6, y)
    check(field(st, 100)[7] != BLACK, seen, f"end line {y:03X}")
st.w(0, 0x8000)
check(line(st, 100)[7], BLACK, "a limit of double density only")
group("windows in the screen modes")

st = flat(0x80C0)
check([field(st, 3, e)[1] for e in (0, 1)], [at(1, 6), at(1, 7)], "double density: lines 6 and 7")
st.w(0, 0x8080)
check([field(st, 3, e)[1] for e in (0, 1)], [at(1, 3)] * 2, "single density: the same")
st.w(0, 0x80C0), st.w(0x22, 0x0001)
check([field(st, 3, e)[1] for e in (0, 1)], [at(1, 3)] * 2, "mosaic makes it single")
st.w(0x22, 0x1001)
check([field(st, v)[1] for v in range(4)], [at(1, k) for k in (0, 0, 2, 2)], "and 2 lines of a field")
st.w(0x22, 0), st.w(0x7C, 0), st.w(0x7E, 0x8000)
check([field(st, 3, e)[1] for e in (0, 1)], [at(1, 3)] * 2, "zoomed: half of 6 and 7")
st.w(0x7C, 1), st.w(0x7E, 0)
st.w(0x9A, 0x02), st.w(0xA0, 0), st.w(0xA2, 0x100)          # X by line
for k in range(16):
    poke(st, 0x200 + 4 * k, k, 0)
check([field(st, 3, e)[1] for e in (0, 1)], [at(7, 6), at(8, 7)], "line scroll, an entry a frame line")
st.w(0x9A, 0x12)
check([field(st, 3, e)[1] for e in (0, 1)], [at(4, 6), at(4, 7)], "every 2 lines of the frame")
st.w(0, 0x8080)
check(field(st, 3, 1)[1], at(2, 3), "every 2 lines of the field in single density")
st = base()
poke(st, 0x10000, *range(16))
st.w(0xAC, 0x8000), st.w(0xAE, 0x8000)
st.w(0, 0x80C0)
check([field(st, 3, e)[0] for e in (0, 1)], [c15(6), c15(7)], "back screen")
st.w(0, 0x8080)
check([field(st, 3, e)[0] for e in (0, 1)], [c15(3)] * 2, "in single density")
st = turned()
st.w(0, 0x80C0)
check([field(st, v, e)[1] for v in (0, 3) for e in (0, 1)], [at(1, k) for k in (0, 1, 6, 7)], "RBG0")
got = State(st.pack())
got.even = 1
check([render_line(got, v)[1] for v in range(4)], [at(1, k) for k in (1, 3, 5, 7)], "line after line")
st, spr = images(0x40, 0x20)
st.w(0xA8, 0x8002)
for k in range(8):
    poke(st, 0x40000 + 2 * k, 256 if k == 6 else 0x10)
st.w(0, 0x80C0)
red = Sprites(b"\x80\x1F" * 0x20000)
check([field(st, 3, e, red)[0] for e in (0, 1)], [half(B2), half(L)], "line colour")
group("interlace")

for mode in (0, 1, 2):                                      # table 12.1
    st, spr = images(0x40, mode=mode)
    st.w(0, 0x8002)
    check(sline(st, spr)[:2], [half(G) if mode == 0 else RED] * 2, f"over a palette dot, colour RAM mode {mode}")
    st.w(0x20, 0x202)
    st.w(0x28, 0x3202)
    st.w(0xF8, 0x0506)
    check(sline(st, spr)[0], half(BLACK), f"over an RGB dot, colour RAM mode {mode}")
    st.w(0x20, 0)
    check(sline(st, spr)[0], half((248, 248, 248)), "over the back screen")
st, spr = images(0x441, mode=0)
st.w(0, 0x8002)
check(sline(st, spr)[0], half(G), "no extended calculation")
st = blurred(0xA001)
st.w(0, 0x8002)
check(reds(line(st, 0)), [0] * 8, "no blur")
group("colour calculation in high resolution")

fb = bytearray(0x40000)
for y in range(256):
    for x in range(512):
        d = 0x8000 | x & 31 | (y & 31) << 5
        fb[1024 * y + 2 * x:1024 * y + 2 * x + 2] = d.to_bytes(2, "big")


def spun(tvm, tvmd=0x8000, **k):
    """The sprite layer alone, RGB in 16 bits or bytes of x + y, with table A at H'20000."""
    st = base()
    st.w(0, tvmd)
    st.w(0xAC, 1)
    st.w(0xBC, 1)
    st.w(0xE0, 0x20 if tvm != 1 and tvm != 3 else 0x08)
    st.w(0xF0, 0x0707)
    params(st, 0x20000, **k)
    if tvm & 1:
        w = 512 if tvm == 3 else 1024
        return st, Sprites(bytes(x + y & 127 for y in range(0x40000 // w) for x in range(w)), tvm)
    return st, Sprites(fb, tvm)


def spot(x, y):
    return (x & 31) << 3, (y & 31) << 3, 0


st, spr = spun(0, 0x8002)
check(sline(st, spr)[2:6], [spot(k, 0) for k in (1, 1, 2, 2)], "TVM 0 in high resolution: twice")
st, spr = spun(1, 0x8003)
check([sline(st, spr)[h] for h in (1, 2, 3, 703)], [c15(h & 127) for h in (1, 2, 3, 703)], "TVM 1: each dot")
st, spr = spun(2)
check([render_line(st, 5, sprites=spr)[h] for h in (0, 1, 33)], [spot(h, 5) for h in (0, 1, 33)], "TVM 2, unturned")
st, spr = spun(2, dx=0, dy=1, dxst=-1, dyst=0, xst=200)
check([render_line(st, 5, sprites=spr)[h] for h in (0, 1, 33)], [spot(195, h) for h in (0, 1, 33)], "a quarter turn")
check(render_line(st, 5, sprites=spr)[256], BLACK, "TVM 2 has 256 lines")
check(render_line(st, 201, sprites=spr)[3], BLACK, "nothing left of the framebuffer")
st, spr = spun(2, xst=192)
check([sline(st, spr)[h] for h in (319,)], [spot(511, 0)], "its last dot")
st, spr = spun(2, xst=193)
check(sline(st, spr)[318:], [spot(511, 0), BLACK], "and past it")
st, spr = spun(3, dx=0, dy=1.5, dxst=1, dyst=0, yst=40, xst=3)
check([sline(st, spr)[h] for h in (0, 1, 2, 314)], [c15(k + 3 & 127) for k in (40, 41, 43, 511)], "TVM 3")
check(sline(st, spr)[315], BLACK, "TVM 3 has 512 lines")
st, spr = spun(2, dx=1 / 512, xst=7 + 511 / 512)
check(sline(st, spr)[:2], [spot(7, 0), spot(8, 0)], "nine fraction bits")
st, spr = spun(2, dx=1 / 1024, xst=7 + 1023 / 1024)
check([sline(st, spr)[k] for k in (0, 319)], [spot(7, 0)] * 2, "the tenth is dropped")
st, spr = spun(2, 0x8002, dx=2)
check(sline(st, spr)[2:6], [spot(k, 0) for k in (2, 2, 4, 4)], "in high resolution: twice")
group("VDP1's framebuffer modes")

print(f"vdp2_ref: {checks} checks, {fails} failures")
sys.exit(1 if fails else 0)
