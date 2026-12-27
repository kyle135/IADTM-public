#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Reference model of the Saturn's VDP2 (Gate 5, doc/SS_GATE5.md): a state in, a picture out.

Written from Sega's VDP2 User's Manual alone (section numbers below). Every dot is worked
out from its screen coordinates by the manual's formulas; nothing here follows the order
in which the RTL fetches.

Covers the normal and high resolution modes (320/352/640/704 x 224/240), not interlaced and in
both kinds of interlace, a field at a time (chapter 2): NBG0-NBG3 in cell and bitmap
format, every colour depth, scroll, zoom, line scroll, the VRAM cycle patterns, priority,
the back screen, colour calculation (ratio and add) and colour offset; and the sprite layer
(Gate 6, doc/SS_GATE6.md) from VDP1's framebuffer, also rotated: every sprite type, the priority and
ratio registers, and the colour calculation conditions. From Gate 8 (doc/SS_GATE8.md): the
windows (chapter 8), the shadows (chapter 14), mosaic (4.11), vertical cell scroll (5.3) and the special priority and
colour calculation functions (10.3, 11.2, 12.2), the line colour screen (7.1), extended
colour calculation and the blur (12.1), and the rotated planes RBG0 and RBG1 with their
coefficient tables (chapter 6). Other features that a state switches on are
listed by rules(), not drawn.

A state file is big-endian: the register area H'000-H'1FF (512 bytes), colour RAM (4,096),
VRAM (524,288), then any number of 6-byte records {line, register offset, value}: a
register write that takes effect from the start of that line.

The sprite layer is drawn only if VDP1's framebuffer is given (262,144 bytes, 16 or 8 bits a
dot): render(st, sprites=Sprites(fb)), or --sprites fb.bin.

    vdp2_ref.py state.bin [--sprites fb.bin [--tvm n]] [--ppm out.ppm] [--rules] [--no-cycles]
                [--check frame.rgb]
"""

import argparse
import struct
import sys
import zlib

REG_BYTES, CRAM_BYTES, VRAM_BYTES = 512, 4096, 512 * 1024
VMASK = VRAM_BYTES - 1

TVMD, RAMCTL, CYC, BGON, CHCTLA, CHCTLB = 0x00, 0x0E, 0x10, 0x20, 0x28, 0x2A
MZCTL, SFSEL, SFCODE = 0x22, 0x24, 0x26
BMPNA, PNCN, PLSZ, MPOFN, MPN = 0x2C, 0x30, 0x3A, 0x3C, 0x40
ZMCTL, SCRCTL, VCSTA, LSTA, BKTAU, BKTAL = 0x98, 0x9A, 0x9C, 0xA0, 0xAC, 0xAE
LCTAU, LCTAL, LNCLEN = 0xA8, 0xAA, 0xE8
CRAOFA, SFPRMD, CCCTL, SFCCMD, PRINA = 0xE4, 0xEA, 0xEC, 0xEE, 0xF8
CCRNA, CCRLB, CLOFEN, CLOFSL, COAR = 0x108, 0x10E, 0x110, 0x112, 0x114

# Table 3.4 (normal modes): the slots where character data may be read, by the slot of
# the pattern name read. NBG0 and NBG1 with their pattern name in T0 have no limit.
CG_SLOTS = [{0, 1, 2, 4, 5, 6, 7}, {0, 1, 2, 3, 5, 6, 7}, {0, 1, 2, 3, 6, 7},
            {0, 1, 2, 3, 7}, {0, 1, 2, 3}, {1, 2, 3}, {2, 3}, {3}]
BPP = [4, 8, 16, 16, 32]            # by NnCHCN: 16, 256, 2048, 32768, 16.77 M colours
CG_READS = [1, 2, 4, 4, 8]          # table 3.3: reads a cycle at normal size
RBG = 4                             # RBG0's index after NBG0-NBG3, as in most registers
BACK = 7                            # the back screen's
LINE = 5                            # the line colour screen's, as its bit in CCCTL
SPRITE = 6                          # the sprite layer's, as its bit in CCCTL and CLOFEN

MPOFR, MPR, RPMD, RPRCTL, KTCTL, KTAOF, OVPNR, RPTAU = (
    0x3E, 0x50, 0xB0, 0xB2, 0xB4, 0xB6, 0xB8, 0xBC)
SPCTL, SDSTL, CRAOFB, PRISA, CCRSA = 0xE0, 0xE2, 0xE6, 0xF0, 0x100
WPSX, WCTLA, WCTLC, WCTLD, LWTA = 0xC0, 0xD0, 0xD4, 0xD6, 0xD8
# Figure 9.1: for each sprite type the priority, ratio and dot colour fields, as (lowest
# bit, bits), and the shadow bit. The types C-F share their top bits with the dot colour.
SPRITE_TYPES = [((14, 2), (11, 3), (0, 11), None), ((13, 3), (11, 2), (0, 11), None),
                ((14, 1), (11, 3), (0, 11), 15), ((13, 2), (11, 2), (0, 11), 15),
                ((13, 2), (10, 3), (0, 10), 15), ((12, 3), (11, 1), (0, 11), 15),
                ((12, 3), (10, 2), (0, 10), 15), ((12, 3), (9, 3), (0, 9), 15),
                ((7, 1), (0, 0), (0, 7), None), ((7, 1), (6, 1), (0, 6), None),
                ((6, 2), (0, 0), (0, 6), None), ((0, 0), (6, 2), (0, 6), None),
                ((7, 1), (0, 0), (0, 8), None), ((7, 1), (6, 1), (0, 8), None),
                ((6, 2), (0, 0), (0, 8), None), ((0, 0), (6, 2), (0, 8), None)]


class State:
    """The registers, colour RAM and VRAM, with any writes made during the picture."""

    def __init__(self, data=None):
        data = bytes(REG_BYTES + CRAM_BYTES + VRAM_BYTES) if data is None else data
        fixed = REG_BYTES + CRAM_BYTES + VRAM_BYTES
        if len(data) < fixed or (len(data) - fixed) % 6:
            raise ValueError(f"not a VDP2 state: {len(data)} bytes")
        self.reg = bytearray(data[:REG_BYTES])
        self.cram = bytearray(data[REG_BYTES:REG_BYTES + CRAM_BYTES])
        self.vram = bytearray(data[REG_BYTES + CRAM_BYTES:fixed])
        self.even = 0                                       # the even field (of an interlaced picture)
        self.rot, self.rot_v = [[0] * 3, [0] * 3], None     # Xst, Yst, KAst of A and B, and the
        self.writes = [struct.unpack(">3H", data[k:k + 6]) for k in range(fixed, len(data), 6)]
                                                            # line they are for (6.3)

    def pack(self):
        return (bytes(self.reg) + bytes(self.cram) + bytes(self.vram) +
                b"".join(struct.pack(">3H", *w) for w in self.writes))

    def r(self, a):
        return self.reg[a] << 8 | self.reg[a + 1]

    def w(self, a, v):
        self.reg[a], self.reg[a + 1] = v >> 8 & 0xFF, v & 0xFF

    def v16(self, a):
        a &= VMASK & ~1
        return self.vram[a] << 8 | self.vram[a + 1]

    def v32(self, a):
        return self.v16(a) << 16 | self.v16(a + 2)


def size(st):
    """Width and height of the picture (2.4); with interlace, of one field."""
    t = st.r(TVMD)
    return (352 if t & 1 else 320) << fine(st), (240 if (t >> 4 & 3) == 1 else 224)


def fine(st):
    """1 in high resolution: two dots in the time of one (2.1)."""
    return st.r(TVMD) >> 1 & 1


def double(st):
    """Whether the two fields show different lines: double density interlace (2.2)."""
    return st.r(TVMD) >> 6 & 3 == 3


def frame_line(st, v):
    """Which line of the plane, or of a line table, field line v shows: in double density the
    odd field has the frame's first line, the even field its second (2.2, table 2.4)."""
    return 2 * v + st.even if double(st) else v


def rgb555(c):
    """5 bits a colour; the low three of the eight are 0 (3.4)."""
    return (c & 31) << 3, (c >> 5 & 31) << 3, (c >> 10 & 31) << 3


def cram_color(st, index):
    """A colour RAM entry by its 11-bit address (3.4, 10.1)."""
    mode = st.r(RAMCTL) >> 12 & 3
    if mode == 2:
        a = (index & 0x3FF) * 4
        return st.cram[a + 3], st.cram[a + 2], st.cram[a + 1]
    a = (index & (0x7FF if mode == 1 else 0x3FF)) * 2
    return rgb555(st.cram[a] << 8 | st.cram[a + 1])


def cram_msb(st, index):
    """The top bit of a colour RAM entry (9.2)."""
    mode = st.r(RAMCTL) >> 12 & 3
    if mode == 2:
        return st.cram[(index & 0x3FF) * 4] >> 7
    return st.cram[(index & (0x7FF if mode == 1 else 0x3FF)) * 2] >> 7


class Sprites:
    """VDP1's framebuffer on display (chapter 9); tvm is VDP1's TVM. In interlace it holds the
    lines of the field on display."""

    def __init__(self, fb, tvm=0):
        self.fb, self.eight, self.tvm = bytes(fb), tvm & 1, tvm
        self.stride = 512 if tvm == 3 else 1024             # bytes a row

    def at(self, st, h, v):
        """The framebuffer's dot on dot h of screen line v, as (x, y), or (None, None). Only TVM 1
        has a dot for each dot of high resolution. TVM 2 and 3 are read by rotation parameter
        A's Xst, Yst, dX and dY, with 9 fraction bits (6.3)."""
        h >>= fine(st) and self.tvm != 1
        if self.tvm not in (2, 3):
            return h, v
        out = []
        for k, end in ((0, 512), (1, 512 if self.eight else 256)):
            step = st.v32(table_adr(st) + 0x14 + 4 * k) >> 7 & 0xFFF    # 2.9 and a sign
            start = st.rot[0][k] >> 1 & 0xFFFFF                         # 10.9 and a sign
            c = (start - (start >> 19 << 20)) + h * (step - (step >> 11 << 12)) >> 9
            out.append(c if 0 <= c < end else None)
        return (None, None) if None in out else tuple(out)

    def data(self, x, y):
        if x is None:                                       # outside: transparent (VDP1 4.1)
            return 0
        if self.eight:
            return self.fb[y * self.stride + x]
        a = y * self.stride + 2 * x
        return self.fb[a] << 8 | self.fb[a + 1]

    def window(self, st, x, y):
        """Whether the dot is inside the sprite window (8.1): the data's top bit, for the
        types that have one and palette data only."""
        ctl = st.r(SPCTL)
        return bool(ctl & 0x30 == 0x10 and SPRITE_TYPES[ctl & 15][3] and not self.eight and
                    self.data(x, y) >> 15)

    def shadow(self, st, x, y):
        """The dot's shadow (14.1): None, "sprite" (the sprite itself is darkened), or the
        priority of a shadow cast on the screens below, 0 for none."""
        d, ctl = self.data(x, y), st.r(SPCTL)
        if d == 0 or ctl >> 5 & 1 and not self.eight and d >> 15:
            return None
        (low, bits), _, (_, dbits), sd = SPRITE_TYPES[ctl & 15]
        pr = d >> low & ((1 << bits) - 1)
        prio = st.r(PRISA + 2 * (pr >> 1)) >> 8 * (pr & 1) & 7
        if d & ((1 << dbits) - 1) == (1 << dbits) - 2:
            return prio                                     # normal, whatever the top bit is
        if not sd or not d >> 15 or ctl >> 4 & 1:
            return None
        if d == 0x8000:                                     # transparent shadow
            return prio if st.r(SDSTL) >> 8 & 1 else None
        return "sprite"

    def dot(self, st, x, y):
        """(priority, colour, colour calculation allowed, RGB data, ratio), or None if
        transparent."""
        d, ctl = self.data(x, y), st.r(SPCTL)
        if d == 0:                                          # VDP1 manual 2.1 (VERIFY I)
            return None
        cond, number = ctl >> 12 & 3, ctl >> 8 & 7
        rgb = ctl >> 5 & 1 and not self.eight and d >> 15
        if rgb:
            pr = cc = 0
            color, msb = rgb555(d), 1
        else:
            fp, fc, fd, sd = SPRITE_TYPES[ctl & 15]
            if sd and d == 0x8000:                          # only the shadow or window bit
                return None
            pr, cc, dc = ((d >> low) & ((1 << bits) - 1) for low, bits in (fp, fc, fd))
            if dc == (1 << fd[1]) - 2:                      # normal shadow data
                return None
            index = (dc + ((st.r(CRAOFB) >> 4 & 7) << 8)) & 0x7FF
            color, msb = cram_color(st, index), cram_msb(st, index)
        prio = st.r(PRISA + 2 * (pr >> 1)) >> 8 * (pr & 1) & 7
        if prio == 0:
            return None
        calc = (prio <= number, prio == number, prio >= number, msb == 1)[cond]
        return prio, color, calc, bool(rgb), st.r(CCRSA + 2 * (cc >> 1)) >> 8 * (cc & 1) & 31


class Plane:
    """One scroll plane's settings, from the registers as they stand: NBG0-NBG3, RBG0."""

    def __init__(self, st, n):
        r = st.r
        self.st, self.n = st, n
        self.on = bool(r(BGON) >> n & 1)
        self.opaque = bool(r(BGON) >> (8 + n) & 1)
        ch = (r(CHCTLA) >> 8 * n & 0xFF if n < 2 else r(CHCTLB) >> 8 & 0x77 if n == RBG else
              r(CHCTLB) >> 4 * (n - 2) & 0xF)
        self.big = ch & 1                                       # 2 x 2 cells
        self.bitmap = n in (0, 1, RBG) and bool(ch & 2)
        self.colors = (ch >> 4 & 7) if n in (0, RBG) else (ch >> 4 & 3) if n == 1 else (ch >> 1 & 1)
        self.valid = self.colors <= 4
        self.bpp = BPP[min(self.colors, 4)]
        self.bmw, self.bmh = (1024 if ch & 8 else 512), (512 if ch & 4 else 256)
        self.offset = (r(MPOFN) >> 4 * n) & 7 if n < 4 else 0
        pnc = r(PNCN + 2 * n)
        self.one_word, self.aux_mode, self.aux = pnc >> 15, pnc >> 14 & 1, pnc & 0x3FF
        self.pages = (r(PLSZ) >> 2 * n) & 3
        zm = (r(ZMCTL) >> 8 * n) & 3 if n < 2 else 0
        self.reduce = 4 if zm & 2 else 2 if zm else 1
        bmp = r(BMPNA) >> 8 * n if n < 2 else r(BMPNA + 2) if n == RBG else 0
        self.bmpal = bmp & 7
        self.craofs = (r(CRAOFA) >> 4 * n) & 7 if n < 4 else r(CRAOFB) & 7
        self.prio = r(PRINA + 2 * (n >> 1)) >> 8 * (n & 1) & 7
        self.bmbits = bmp & 0x30                                # special bits: 5 PR, 4 CC
        self.prio_mode, self.calc_mode = r(SFPRMD) >> 2 * n & 3, r(SFCCMD) >> 2 * n & 3
        self.codes = r(SFCODE) >> 8 * (r(SFSEL) >> n & 1) & 255
        self.calc = r(CCCTL) >> n & 1
        mz = r(MZCTL)
        self.mosaic = (mz >> 8 & 15) + 1, (mz >> 12) + 1
        if not mz >> n & 1:
            self.mosaic = 1, 1

    # ---- coordinates (5.1-5.3), with 8 fraction bits -------------------------------

    def line(self, v):
        """(X at the left edge, X step, Y) of screen line v. A plane with
        mosaic is in single density (4.11)."""
        st, n = self.st, self.n
        if not st.r(MZCTL) >> n & 1:
            v = frame_line(st, v)
        if n >= 2:
            a = 0x90 + 4 * (n - 2)
            return (st.r(a) & 0x7FF) << 8, 0x100, ((st.r(a + 2) & 0x7FF) + v) << 8

        def scroll(hi, lo):
            return (hi & 0x7FF) << 8 | lo >> 8

        def step(hi, lo):
            return (hi & 7) << 8 | lo >> 8
        b = 0x70 + 0x10 * n
        x, y = scroll(st.r(b), st.r(b + 2)), scroll(st.r(b + 4), st.r(b + 6))
        dx, dy = step(st.r(b + 8), st.r(b + 10)), step(st.r(b + 12), st.r(b + 14))
        ctl = st.r(SCRCTL) >> 8 * n
        every = 1 << (ctl >> 4 & 3)
        use = (ctl >> 1 & 1, ctl >> 2 & 1, ctl >> 3 & 1)            # X, Y, X step
        a = ((st.r(LSTA + 4 * n) & 7) << 16 | st.r(LSTA + 4 * n + 2) & 0xFFFE) * 2
        a += v // every * 4 * sum(use)
        yy = y + dy * v
        if use[0]:
            x += scroll(st.v16(a), st.v16(a + 2))
            a += 4
        if use[1]:
            yy = y + scroll(st.v16(a), st.v16(a + 2)) + dy * (v % every)
            a += 4
        if use[2]:
            dx = step(st.v16(a), st.v16(a + 2))
        return x, dx, yy

    def cell_scroll(self, cells):
        """What the vertical cell scroll table (5.3) adds to Y in each of the first groups of
        cells of a line, or None. A group is what one cycle reads: 1, 2 or 4 cells. An entry
        whose bank has no read for it in T0-T1 (NBG1: T0-T2) adds nothing (figure 3.5)."""
        st, n = self.st, self.n
        ctl = st.r(SCRCTL)
        if n >= 2 or not ctl >> 8 * n & 1 or st.r(MZCTL) >> n & 1 or fine(st):  # not there (2.1)
            return None
        both = ctl & 0x101 == 0x101                         # the planes' entries alternate
        base = ((st.r(VCSTA) & 7) << 16 | st.r(VCSTA + 2) & 0xFFFE) * 2
        ok = [0xC + n in slots(st, b)[:2 + n] for b in range(4)]
        out = []
        for k in range(cells):
            a = (base + 4 * (k * (1 + both) + (n if both else 0))) & VMASK
            out.append(((st.v16(a) & 0x7FF) << 8 | st.v16(a + 2) >> 8) if ok[a >> 17] else 0)
        return out

    # ---- data ----------------------------------------------------------------------

    def page_bytes(self):
        return (0x2000 if self.one_word else 0x4000) >> (2 if self.big else 0)

    def pattern_adr(self, x, y):
        """VRAM address of the pattern name that covers dot (x, y) of the map (4.6-4.8)."""
        wide, high = (2 if self.pages else 1), (2 if self.pages == 3 else 1)
        px, py = x >> 9, y >> 9                                 # page in the map
        plane_x, plane_y = px // wide & 1, py // high
        src = self.n
        if self.reduce == 4:                                    # figure 4.16
            src += 2 * (plane_y >> 1 & 1)
        reg = self.st.r(MPN + 4 * src + 2 * (plane_y & 1)) >> 8 * plane_x & 0x3F
        val = ((self.st.r(MPOFN) >> 4 * src) & 7) << 6 | reg
        page = (val & ~(wide * high - 1)) + (py % high) * 2 + px % wide
        sh = 4 if self.big else 3
        per = 64 >> (sh - 3)
        idx = ((y & 511) >> sh) * per + ((x & 511) >> sh)
        return (page * self.page_bytes() + idx * (2 if self.one_word else 4)) & VMASK

    def pattern(self, a, word=None):
        """(character number, palette, left-right flip, up-down flip) at address a (4.6), or of a
        one-word pattern name."""
        if word is None and not self.one_word:
            d = self.st.v32(a)
            return d & 0x7FFF, d >> 16 & 0x7F, d >> 30 & 1, d >> 31
        d, aux = self.st.v16(a) if word is None else word, self.aux
        if self.aux_mode:
            num, hf, vf = d & 0xFFF, 0, 0
        else:
            num, hf, vf = d & 0x3FF, d >> 10 & 1, d >> 11 & 1
        if not self.big:
            num |= (aux & 0x1C if self.aux_mode else aux & 0x1F) << 10
        else:
            num = num << 2 | aux & 3 | (aux & 0x10 if self.aux_mode else aux & 0x1C) << 10
        if self.colors == 0:
            pal = d >> 12 | (aux >> 5 & 7) << 4
        else:
            pal = (d >> 12 & 7) << 4
        return num, pal, hf, vf

    def dot_adr(self, x, y):
        """((pattern name address or None), character data address, the dot's place in its
        byte for 16 colours, palette) for dot (x, y) of the plane."""
        if self.bitmap:
            x, y = x & (self.bmw - 1), y & (self.bmh - 1)
            bits = (y * self.bmw + x) * self.bpp
            return None, (self.offset * 0x20000 + (bits >> 3)) & VMASK, x & 1, self.bmpal << 4
        wide, high = (2 if self.pages else 1), (2 if self.pages == 3 else 1)
        x &= 1024 * wide - 1
        y &= 1024 * high * (2 if self.reduce == 4 else 1) - 1
        return self.cell_adr(x, y)

    def cell_adr(self, x, y):
        """dot_adr() in cell format, for a dot inside the map."""
        pa = self.pattern_adr(x, y)
        num, pal, hf, vf = self.pattern(pa)
        dim = 16 if self.big else 8
        cx, cy = x & (dim - 1), y & (dim - 1)
        if hf:
            cx = dim - 1 - cx
        if vf:
            cy = dim - 1 - cy
        cell = (cy >> 3) * 2 + (cx >> 3)
        bits = (cell * 64 + (cy & 7) * 8 + (cx & 7)) * self.bpp
        return pa, (num * 0x20 + (bits >> 3)) & VMASK, cx & 1, pal

    def special(self, pa):
        """(special priority bit, special colour calculation bit) of the character whose
        pattern name is at pa, or of the bitmap (4.6, 4.10)."""
        if pa is None:
            return self.bmbits >> 5, self.bmbits >> 4 & 1
        d = self.aux >> 8 if self.one_word else self.st.v32(pa) >> 28
        return d >> 1 & 1, d & 1

    def dot(self, a, odd, pal, pa, special=None):
        """(priority, colour, colour calculation allowed, RGB data), or None if transparent."""
        c = self.color(a, odd, pal)
        if c is None:
            return None
        prio, calc = self.prio, self.calc
        if self.prio_mode or self.calc_mode:
            pr, cc = special or self.special(pa)
            st, match, msb = self.st, 0, 1
            if self.colors <= 2:                            # palette dots: by code (10.3)
                if self.colors == 0:
                    code = st.vram[a] >> (0 if odd else 4) & 15
                    full = pal << 4 | code
                elif self.colors == 1:
                    code = st.vram[a]
                    full = (pal & 0x70) << 4 | code
                else:
                    code = full = st.v16(a) & 0x7FF
                match = self.codes >> (code >> 1 & 7) & 1
                msb = cram_msb(st, (full + (self.craofs << 8)) & 0x7FF)
            if self.prio_mode in (1, 2):                    # table 11.2
                prio = prio & 6 | (pr if self.prio_mode == 1 else pr & match)
            calc &= (1, cc, cc & match, msb)[self.calc_mode]        # table 12.3
        return (prio, c, calc, self.colors > 2) if prio else None

    def color(self, a, odd, pal):
        """The dot's colour, or None if it is transparent (4.3, 10)."""
        st = self.st
        if self.colors <= 2:
            if self.colors == 0:
                code = st.vram[a] >> (0 if odd else 4) & 15
                full = pal << 4 | code
            elif self.colors == 1:
                code = st.vram[a]
                full = (pal & 0x70) << 4 | code
            else:
                code = full = st.v16(a) & 0x7FF
            if code == 0 and not self.opaque:
                return None
            return cram_color(st, (full + (self.craofs << 8)) & 0x7FF)
        if self.colors == 3:
            d = st.v16(a)
            return rgb555(d) if d >> 15 or self.opaque else None
        d = st.v32(a)
        return (d & 255, d >> 8 & 255, d >> 16 & 255) if d >> 31 or self.opaque else None

    # ---- VRAM cycle patterns (3.3) -------------------------------------------------

    def reads(self):
        """Pattern name and character reads the plane needs in a cycle (3.2, 3.3)."""
        return (0 if self.bitmap else self.reduce), CG_READS[min(self.colors, 4)] * self.reduce


class Rotation(Plane):
    """RBG0 with rotation parameter A (s = 0) or B (s = 1), chapter 6; or RBG1, which has B, the
    registers of NBG0 and only the cell format."""

    def __init__(self, st, s, second=False):
        super().__init__(st, 0 if second else RBG)
        self.s, self.reduce, self.second = s, 1, second
        if second:
            self.on, self.bitmap = both(st), False
        self.pages = st.r(PLSZ) >> 8 + 4 * s & 3
        self.over = st.r(PLSZ) >> 10 + 4 * s & 3                # screen over (4.7)
        self.offset = st.r(MPOFR) >> 4 * s & 7
        self.mosaic = self.mosaic[0], 1                         # across only (4.11)

    def line(self, v):
        """(X at dot 0, X step, Xp) and the same for Y, of line v (6.1): what kx or ky multiplies,
        then Xp, all with 20 fraction bits; and kx, ky with 16."""
        st = self.st

        def field(ofs, whole, frac=10):                         # figure 6.2; two's complement
            d = st.v32(self.table() + ofs) >> 16 - frac & (1 << whole + 1 + frac) - 1
            return d - (d >> whole + frac << whole + 1 + frac)

        def place(ofs):                                         # 13 whole bits in one word
            d = st.v16(self.table() + ofs) & 0x3FFF
            return (d - (d >> 13 << 14)) << 10
        sx, sy = st.rot[self.s][:2]
        sz, dx, dy = field(0x08, 12), field(0x14, 2), field(0x18, 2)
        m = [field(0x1C + 4 * k, 3) for k in range(6)]
        px, py, pz = (place(k) for k in (0x34, 0x36, 0x38))
        cx, cy, cz = (place(k) for k in (0x3C, 0x3E, 0x40))
        move = field(0x44, 13), field(0x48, 13)
        out = []
        for (a, b, c), centre, mv in ((m[:3], cx, move[0]), (m[3:], cy, move[1])):
            start = a * (sx - px) + b * (sy - py) + c * (sz - pz)
            view = a * (px - cx) + b * (py - cy) + c * (pz - cz) + (centre + mv << 10)
            out.append((start, a * dx + b * dy, view))
        return out, (field(0x4C, 7, 16), field(0x50, 7, 16))

    def table(self):
        """Where the parameter table is (6.3): bit 7 of the address chooses A or B."""
        return table_adr(self.st) + 0x80 * self.s

    def inside(self, x, y):
        """Dot (x, y) of the map after the screen over process (4.7): (x, y), None where it is
        transparent, or "over" for the character of the over pattern name register."""
        wide, high = (2 if self.pages else 1), (2 if self.pages == 3 else 1)
        w, h = (self.bmw, self.bmh) if self.bitmap else (2048 * wide, 2048 * high)
        if self.over == 3:
            return (x % w, y % h) if 0 <= x < 512 and 0 <= y < 512 else None
        if not (0 <= x < w and 0 <= y < h):
            if self.over == 2:
                return None
            if self.over == 1 and not self.bitmap:
                return "over"
        return x % w, y % h

    def pattern_adr(self, x, y):
        """As Plane's, on a map of 4 x 4 planes (4.8)."""
        wide, high = (2 if self.pages else 1), (2 if self.pages == 3 else 1)
        px, py = x >> 9, y >> 9
        k = (py // high) * 4 + px // wide
        reg = self.st.r(MPR + 16 * self.s + (k & ~1)) >> 8 * (k & 1) & 0x3F
        page = ((self.offset << 6 | reg) & ~(wide * high - 1)) + (py % high) * 2 + px % wide
        sh = 4 if self.big else 3
        idx = ((y & 511) >> sh) * (64 >> sh - 3) + ((x & 511) >> sh)
        return (page * self.page_bytes() + idx * (2 if self.one_word else 4)) & VMASK

    def look(self, x, y, cycles):
        """The dot at (x, y), any whole numbers, as dot() has it."""
        at = self.inside(x, y)
        if at is None:
            return None
        st, special, pa = self.st, None, None
        use = [0, 0, 3, 2] if self.second else [rotation_bank(st, b) for b in range(4)]
        if at == "over":                                        # one word, whatever PNB is
            num, pal, hf, vf = self.pattern(None, st.r(OVPNR + 2 * self.s))
            special = self.aux >> 9 & 1, self.aux >> 8 & 1
            dim = 16 if self.big else 8
            cx, cy = (x % dim) ^ (dim - 1) * hf, (y % dim) ^ (dim - 1) * vf
            bits = (((cy >> 3) * 2 + (cx >> 3)) * 64 + (cy & 7) * 8 + (cx & 7)) * self.bpp
            a, odd = (num * 0x20 + (bits >> 3)) & VMASK, cx & 1
        else:
            if self.bitmap:
                bits = (at[1] * self.bmw + at[0]) * self.bpp
                a, odd, pal = (self.offset * 0x20000 + (bits >> 3)) & VMASK, at[0] & 1, self.bmpal << 4
            else:
                pa, a, odd, pal = self.cell_adr(*at)
                if cycles and use[pa >> 17] != 2:               # not in its bank (6.2)
                    return None
        if cycles and use[a >> 17] != 3:
            return None
        return self.dot(a, odd, pal, pa, special)


    # ---- coefficient tables (6.4) ---------------------------------------------------

    def coefficient(self, h):
        """The coefficient data for dot h of the line prepared last: (top bit, line colour bits or
        None, value with 16 fraction bits), "none" without a table, or None if it is not in a
        bank for it. Without such a bank, and for B in mode 2, dot 0's serves the line."""
        st, s = self.st, self.s
        ctl = st.r(KTCTL) >> 8 * s
        if not ctl & 1:
            return "none"
        cram = st.r(RAMCTL) >> 15
        by_dot = (cram or 1 in (rotation_bank(st, b) for b in range(4))) and not (
            s and st.r(RPMD) & 3 == 2)
        d = st.v32(self.table() + 0x5C) >> 6 & 0xFFFFF          # the step, 9.10 and a sign
        at = st.rot[s][2] + (d - (d >> 19 << 20)) * (h if by_dot else 0) >> 10
        short = ctl >> 1 & 1
        if cram:                                                # its second half
            a = 0x800 | at * (2 if short else 4) & 0x7FF
            d = int.from_bytes(st.cram[a:a + (2 if short else 4)], "big")
        else:
            ofs = st.r(KTAOF) >> 8 * s
            a = ((ofs & 7) * 0x20000 + at * 2 if short else (ofs & 3) * 0x40000 + at * 4) & VMASK
            if by_dot and rotation_bank(st, a >> 17) != 1:
                return None
            d = st.v16(a) if short else st.v32(a)
        place = ctl >> 2 & 3 == 3                               # Xp in place of a scale
        if short:
            v = d & 0x7FFF
            return d >> 15, None, (v - (v >> 14 << 15)) << (14 if place else 6)
        v = d & 0xFFFFFF
        return (d >> 31, d >> 24 & 127 if ctl >> 4 & 1 else None,
                (v - (v >> 23 << 24)) << (8 if place else 0))

    def reach(self, line, h, c, cycles):
        """The dot of the plane at dot h of a line, by line() and the coefficient data c."""
        ((x, dx, xp), (y, dy, yp)), (kx, ky) = line
        if c != "none":
            mode = self.st.r(KTCTL) >> 8 * self.s + 2 & 3
            if mode == 3:
                xp = c[2] << 4
            kx, ky = c[2] if mode < 2 else kx, c[2] if mode in (0, 2) else ky
        return self.look(kx * (x + h * dx) + (xp << 16) >> 36,      # whole dots, rounded down
                         ky * (y + h * dy) + (yp << 16) >> 36, cycles)


def both(st):
    """Whether RBG1 is shown: with RBG0 only (4.1)."""
    return st.r(BGON) & 0x30 == 0x30


def rotated(st, v, width, cycles, inside):
    """RBG0's dots on line v, RBG1's, and the line colour bits from the coefficients for each dot
    (6.3, 6.4). inside(h) is whether dot h is in the rotation parameter window's area."""
    sets = [Rotation(st, s) for s in range(2)]
    one = Rotation(st, 1, True)
    lines = [p.line(v) for p in sets]
    mode = st.r(RPMD) & 3
    first, second, bits = [], [], []
    for h in range(width):
        a = sets[0].coefficient(h)
        s = (0, 1, int(bool(a and a != "none" and a[0])), int(inside(h)))[mode]
        c = sets[1].coefficient(h) if s else a
        lc = (a, c, a, c)[mode]
        bits.append(lc[1] if lc and lc != "none" else None)
        if h % sets[0].mosaic[0]:
            first.append(first[-1])
        elif not (a if mode == 2 else c) or not c:              # no data: nothing is shown
            first.append(None)
        elif c != "none" and c[0] and not (mode == 2 and s == 0):   # table 6.4
            first.append(None)
        else:
            first.append(sets[s].reach(lines[s], h, c, cycles))
        if one.on:
            b = sets[1].coefficient(h)
            if h % one.mosaic[0]:
                second.append(second[-1])
            else:
                shown = b and (b == "none" or not b[0])
                second.append(one.reach(lines[1], h, b, cycles) if shown else None)
    return first if sets[0].valid else None, second if one.on and one.valid else None, bits


def rotation_bank(st, bank):
    """What RBG0 uses VRAM bank 0-3 for: 0 nothing, 1 coefficients, 2 pattern names, 3 character
    data (6.2)."""
    if not st.r(BGON) >> RBG & 1 or both(st) and bank & 2:
        return 0
    split = st.r(RAMCTL) >> (8 + (bank >> 1)) & 1
    return st.r(RAMCTL) >> 2 * (bank if split else bank & 2) & 3


def table_adr(st):
    """The rotation parameter table's address (6.3)."""
    d = (st.r(RPTAU) & 7) << 16 | st.r(RPTAU + 2) & 0xFFFE
    return (d & ~0x40) * 2


def rotation_start(st, v):
    """Xst, Yst and KAst of both parameter sets for line v (6.3): from the table on the first line
    and where RPRCTL asks for it, which clears its bits; else the step on from the line before."""
    def signed(a, bits):                                        # whole and fraction bits + sign
        d = st.v32(a) >> 6 & (1 << bits) - 1
        return d - (d >> bits - 1 << bits)
    if v and st.rot_v == v:
        return
    ctl = st.r(RPRCTL)
    lines, first = (2, st.even) if double(st) else (1, 0)       # of the frame, from line to line
    for s in range(2):
        base = table_adr(st) + 0x80 * s
        for k in range(3):
            if k < 2:
                start, step = signed(base + 4 * k, 23), signed(base + 0x0C + 4 * k, 13)
            else:                                               # KAst has no sign
                start, step = st.v32(base + 0x54) >> 6, signed(base + 0x58, 20)
            if v == 0 or ctl >> 8 * s + k & 1:
                st.rot[s][k] = start + step * first
            elif st.rot_v == v - 1:
                st.rot[s][k] += step * lines
            else:                                               # a line drawn alone
                st.rot[s][k] = start + step * (v * lines + first)
    st.w(RPRCTL, ctl & ~0x707)
    st.rot_v = v


def slots(st, bank):
    """The eight access commands of VRAM bank 0-3 (A0, A1, B0, B1); none if RBG0 or
    RBG1 has it (6.2)."""
    if rotation_bank(st, bank) or both(st) and bank & 2:
        return [0xF] * 8
    split = st.r(RAMCTL) >> (8 + (bank >> 1)) & 1
    b = bank if split else bank & 2
    d = st.r(CYC + 4 * b) << 16 | st.r(CYC + 4 * b + 2)
    return [15 if t > 3 and fine(st) else d >> 28 - 4 * t & 15 for t in range(8)]   # T0-T3 (3.3)


def displayed(st, planes):
    """The planes that can be shown together (4.1, 4.5, table 5.2)."""
    show = [p.on and p.valid and not both(st) for p in planes]
    n0, n1 = planes[0], planes[1]
    if show[0]:
        if n0.colors == 4:
            show[1] = show[2] = show[3] = False
        if n0.colors >= 2 or n0.reduce == 4 or (n0.reduce == 2 and n0.colors == 1):
            show[2] = False
    if show[1] and (n1.colors >= 2 or n1.reduce == 4 or (n1.reduce == 2 and n1.colors == 1)):
        show[3] = False
    return show


def rules(st):
    """What the state asks for that the manual forbids or that this gate does not draw."""
    out = []
    r = st.r
    if r(TVMD) & 4:
        out.append("TVMD: an exclusive monitor's mode")
    if r(TVMD) >> 6 & 3 == 1 or (r(TVMD) >> 4 & 3) > 1:
        out.append("TVMD: a mode that is prohibited, or PAL's (2.4)")
    if fine(st) and r(SCRCTL) & 0x101:
        out.append("SCRCTL: vertical cell scroll in high resolution (2.1)")
    if fine(st) and r(CCCTL) & 0x8400:
        out.append("CCCTL: extended calculation or the blur in high resolution (2.1)")
    if (r(RAMCTL) >> 12 & 3) == 3:
        out.append("RAMCTL: colour RAM mode 3")
    if r(BGON) & 0x30 == 0x20:
        out.append("BGON: RBG1 without RBG0 (4.1)")
    for a in [Rotation(st, s) for s in range(2)] + [Rotation(st, 1, True)]:
        who = "RBG1" if a.second else "RBG0"
        if not a.on or not a.second and a.s != r(RPMD) & 1 and not r(RPMD) & 2:
            continue
        if not a.valid:
            out.append(f"{who}: colour setting {a.colors} is prohibited")
        if a.prio_mode == 3 or a.colors > 2 and 2 in (a.prio_mode, a.calc_mode):
            out.append(f"{who}: special function mode that is prohibited (11.2, 12.2)")
        if a.over == 1 and a.bitmap:
            out.append(f"{who}: over pattern with a bitmap is prohibited (4.7)")
    if r(BGON) & 0x10:
        a = Rotation(st, r(RPMD) & 1)
        if both(st) and r(RPMD) & 3:
            out.append("RPMD: RBG1 needs mode 0 (6.3)")
        if r(RPMD) & 3 == 2 and not r(KTCTL) & 1:
            out.append("KTCTL: mode 2 needs A's coefficient table (6.3)")
        if r(RAMCTL) >> 15 and r(RAMCTL) >> 12 & 3 != 1:
            out.append("RAMCTL: coefficients in colour RAM need its mode 1 (6.4)")
        use = {rotation_bank(st, b) for b in range(4)}
        if 3 not in use or not a.bitmap and 2 not in use:
            out.append("RBG0: no bank for its data (6.2)")
    if r(SPCTL) & 0x30 == 0x30:
        out.append("SPCTL: the sprite window with RGB data (8.1)")
    for n in range(2):
        if r(LWTA + 4 * n) >> 15 and r(WPSX + 8 * n) & 0x3FE > r(WPSX + 8 * n + 4) & 0x3FE:
            out.append(f"W{n}: line window with its start register over its end register (8.1)")
    planes = [Plane(st, n) for n in range(4)]
    show = displayed(st, planes)
    cyc = [slots(st, b) for b in range(4)]
    for p in planes:
        if p.on and not p.valid:
            out.append(f"NBG{p.n}: colour setting {p.colors} is prohibited")
        if not show[p.n]:
            continue
        if p.prio_mode == 3 or p.colors > 2 and 2 in (p.prio_mode, p.calc_mode):
            out.append(f"NBG{p.n}: special function mode that is prohibited (11.2, 12.2)")
        most = {1: 0x100, 2: 0x200, 4: 0x400}[p.reduce]
        if p.n < 2:
            if max(p.line(v)[1] for v in range(size(st)[1])) > most:
                out.append(f"NBG{p.n}: X step over the reduction setting")
            if p.colors > {1: 4, 2: 1, 4: 0}[p.reduce]:
                out.append(f"NBG{p.n}: too many colours for the reduction")
            if p.reduce == 4 and p.pages == 3 and not p.bitmap:
                out.append(f"NBG{p.n}: 2 x 2 page planes with the quarter reduction")
        pn, cg = p.reads()
        pn_at = [[t for t in range(8) if c[t] == p.n] for c in cyc]
        cg_at = [[t for t in range(8) if c[t] == 4 + p.n] for c in cyc]
        if not any(len(s) >= cg for s in cg_at) or (pn and not any(len(s) >= pn for s in pn_at)):
            out.append(f"NBG{p.n}: no bank has the reads it needs")
        for b in range(4):
            if pn_at[b] and pn_at[b ^ 2] and (r(RAMCTL) >> 8 & 3) == 3:
                out.append(f"NBG{p.n}: pattern names in banks {b & 1} and {b & 1 | 2} (figure 3.3)")
                break
        bad = {(a, t) for s in pn_at for a in s for c in cg_at for t in c
               if t not in CG_SLOTS[a] and not (a == 0 and p.n < 2)}
        if bad and pn == 1:
            out.append(f"NBG{p.n}: character reads outside table 3.4: " +
                       ", ".join(f"T{t} after T{a}" for a, t in sorted(bad)))
    return out


def back_color(st, v):
    up = st.r(BKTAU)
    a = ((up & 7) << 16 | st.r(BKTAL)) * 2
    return rgb555(st.v16(a + (2 * frame_line(st, v) if up >> 15 else 0)))


def windows(st, v):
    """Normal windows W0 and W1 on line v (8.1): for each its first and last dot inside, or
    None if the whole line is outside."""
    out = []
    for n in range(2):
        sx, sy, ex, ey = (st.r(WPSX + 8 * n + 2 * k) for k in range(4))
        up = st.r(LWTA + 4 * n)
        if up >> 15:                                        # line window: X from the table
            a = ((up & 7) << 16 | st.r(LWTA + 4 * n + 2) & 0xFFFE) * 2 + 4 * frame_line(st, v)
            sx, ex = st.v16(a), st.v16(a + 2)
        if double(st):                                      # bit 0 is not used (table 8.2)
            inside = sy >> 1 & 0xFF <= v <= ey >> 1 & 0xFF and ey & 0x1FF < 0x1FC
        else:
            inside = sy & 0x1FF <= v <= ey & 0x1FF
        if not fine(st):                                    # bit 0 is not used (table 8.1)
            sx, ex = sx >> 1 & 0x1FF, ex >> 1 & 0x1FF
        out.append((sx & 0x3FF, ex & 0x3FF) if inside else None)
    return out


def area(ctl, inside):
    """Whether a dot is in a screen's window effective area (8.1, 8.2): ctl is the screen's
    byte of the window control registers, inside whether the dot is in W0, W1 and SW."""
    seen = [inside[k] != bool(ctl >> 2 * k & 1) for k in range(3) if ctl >> 2 * k + 1 & 1]
    return all(seen) if ctl >> 7 else any(seen)


def line_color(st, v, bits=None):
    """The line colour screen's colour on line v (7.1); bits are the low seven of its address
    if a coefficient gives them (6.4)."""
    up = st.r(LCTAU)
    a = ((up & 7) << 16 | st.r(LCTAL)) * 2
    index = st.v16(a + (2 * frame_line(st, v) if up >> 15 else 0)) & 0x7FF
    return cram_color(st, index if bits is None else index & 0x780 | bits)


def blur_screen(st):
    """The screen the blur works on (12.1), or None."""
    ctl = st.r(CCCTL)
    if not ctl >> 15 or st.r(RAMCTL) >> 12 & 3 or fine(st): # colour RAM mode 0 only
        return None
    return {0: SPRITE, 1: RBG, 2: 0, 4: 1, 5: 2, 6: 3}.get(ctl >> 12 & 7)


def second_image(st, stack, line, blurred):
    """What the top image is calculated with (12.1): (screen, colour, ..., ratio if a sprite).
    stack holds the images from the top as (screen, colour, calculation allowed, RGB data,
    ratio of a sprite), line is the line colour, blurred (screen, colour) or None."""
    ctl, mode = st.r(CCCTL), st.r(RAMCTL) >> 12 & 3

    def on(d):                                              # not the top: only its bit (12.2)
        return d[0] != BACK and ctl >> d[0] & 1

    def mix(*parts):                                        # quarters of each
        return tuple(sum(k * c[i] for k, c in parts) >> 2 for i in range(3))
    top, second, third = stack[:3]
    if ctl >> 15:                                           # no line colour, no extension
        if blurred and blurred[0] in (top[0], second[0]):
            d = top if blurred[0] == top[0] else second
            return (d[0], blurred[1]) + d[2:]
        return second
    insert = top[0] != BACK and st.r(LNCLEN) >> (5 if top[0] == SPRITE else top[0]) & 1
    if insert:                                              # the others move down one
        second, third, fourth = (LINE, line, 0, False), second, third
    if ctl >> 10 & 1 and not fine(st) and on(second) and (mode == 0 or third[3]):   # table 12.2
        c = mix((2, second[1]), (2, third[1]))
        if insert and on(third) and (mode == 0 or fourth[3]):
            c = mix((2, second[1]), (1, third[1]), (1, fourth[1]))
        second = (second[0], c) + second[2:]
    return second


def blend(st, top, second):
    """Colour calculation of the top image with the second (12.1)."""
    ctl = st.r(CCCTL)
    n, c = top[:2]
    if n == BACK or not ctl >> n & 1 or not top[2]:
        return c
    if fine(st) and st.r(RAMCTL) >> 12 & 3 and not second[3]:   # table 12.1
        return c
    d = second[1]
    if ctl >> 8 & 1:
        return tuple(min(255, a + b) for a, b in zip(c, d))
    who = second if ctl >> 9 & 1 else top
    k = who[4] if who[0] == SPRITE else ratio(st, who[0])
    return tuple((a * (31 - k) + b * (k + 1)) >> 5 for a, b in zip(c, d))


def ratio(st, who):
    """A scroll screen's, the line colour screen's or the back screen's ratio."""
    if who == LINE:
        return st.r(CCRLB) & 31
    return (st.r(CCRLB) >> 8 if who == BACK else st.r(CCRNA + 2 * (who >> 1)) >> 8 * (who & 1)) & 31


def color_offset(st, n, c):
    """Colour offset A or B of the top screen, clipped (chapter 13)."""
    bit = 5 if n == BACK else n
    if not st.r(CLOFEN) >> bit & 1:
        return c
    base = COAR + (6 if st.r(CLOFSL) >> bit & 1 else 0)
    out = []
    for k in range(3):
        o = st.r(base + 2 * k) & 0x1FF
        out.append(max(0, min(255, c[k] + (o - 512 if o & 256 else o))))
    return tuple(out)


def render_line(st, v, cycles=True, sprites=None):
    """Screen line v as a list of (r, g, b)."""
    width, two = size(st)[0], fine(st)
    rotation_start(st, v)
    t = st.r(TVMD)
    if not t >> 15:
        c = color_offset(st, BACK, back_color(st, v)) if t >> 8 & 1 else (0, 0, 0)
        return [c] * width
    planes = [Plane(st, n) for n in range(4)]
    show = displayed(st, planes)
    rows = [None] * 5
    cyc = [slots(st, b) for b in range(4)]
    for p in planes:
        if not show[p.n]:
            continue
        pn, cg = p.reads()
        ok_pn = [not cycles or sum(s == p.n for s in cyc[b]) >= pn for b in range(4)]
        ok_cg = [not cycles or sum(s == 4 + p.n for s in cyc[b]) >= cg for b in range(4)]
        wide, high = p.mosaic                               # 4.11: the area's first dot
        x, dx, y = p.line(v - v % high)
        columns = p.cell_scroll((width * dx >> 11) // p.reduce + 2)
        row, seen = [], {}
        for h in range(width):
            if h % wide:
                row.append(row[-1])
                continue
            key = (x + h * dx) >> 8
            if key not in seen:
                add = columns[((key >> 3) - (x >> 11)) // p.reduce] if columns else 0
                pa, a, odd, pal = p.dot_adr(key, y + add >> 8)
                ok = (pa is None or ok_pn[pa >> 17]) and ok_cg[a >> 17]
                seen[key] = p.dot(a, odd, pal, pa) if ok else None
            row.append(seen[key])
        rows[p.n] = row
    back = (BACK, back_color(st, v))
    below = [(0,) + back + (0, True)] * 3
    line, blur, past = line_color(st, v), blur_screen(st), []
    # each screen's area, by whether the dot is in W0 (1), W1 (2) and the sprite window (4)
    ctl = [st.r(WCTLA + (n & 6)) >> 8 * (n & 1) & 255 for n in range(5)]
    *hide, hide_sp, no_calc = [[area(c, (bool(k & 1), bool(k & 2), bool(k & 4))) for k in range(8)]
                               for c in ctl + [st.r(WCTLC) >> 8, st.r(WCTLD) >> 8]]
    where = [0] * width
    for k, w in enumerate(windows(st, v)):
        if w:
            for h in range(w[0], min(width, w[1] + 1)):
                where[h] |= 1 << k
    sw = sprites is not None and st.r(SPCTL) & 0x10
    shade = st.r(SDSTL)
    lines = [line] * width
    if st.r(BGON) >> RBG & 1:
        ctl = st.r(WCTLD) & 255

        def swap(h):                                        # the parameter window (8.2)
            h <<= two
            return area(ctl, (where[h] & 1 > 0, where[h] & 2 > 0,
                              bool(sw and sprites.window(st, *sprites.at(st, h, v)))))
        rows[RBG], one, bits = rotated(st, v, width >> two, cycles, swap)
        if two:                                             # each of their dots twice (2.1)
            rows[RBG], one, bits = ([d for d in row for _ in (0, 1)] if row else row
                                    for row in (rows[RBG], one, bits))
        rows[0] = one or rows[0]
        seen = {b: line_color(st, v, b) for b in set(bits)}
        lines = [seen[b] for b in bits]
    live = [(n, rows[n]) for n in (RBG, 0, 1, 2, 3) if rows[n]]     # table 11.1's order
    out = []
    for h in range(width):
        place = sprites.at(st, h, v) if sprites else None
        k = where[h] | (4 if sw and sprites.window(st, *place) else 0)
        # (priority, screen, colour, calculation allowed, RGB), the lowest of equals first
        stack = [(row[h][0], n) + row[h][1:] for n, row in live if row[h] and not hide[n][k]]
        stack.sort(key=lambda d: -d[0])
        every, stack = list(stack), stack[:3] + below
        dot = shadow = None
        if sprites and not hide_sp[k]:
            dot, shadow = sprites.dot(st, *place), sprites.shadow(st, *place)

        def above(prio):                                    # first among equals (table 11.1)
            return sum(d[0] > prio for d in stack)
        dark = False
        if dot:
            at = above(dot[0])
            stack.insert(at, (dot[0], SPRITE) + dot[1:])
            every.append(stack[at])
            dark = at == 0 and shadow == "sprite"
        elif shadow and shadow != "sprite" and above(shadow) == 0:  # on the picture below
            n = stack[0][1]
            dark = bool(shade >> (5 if n == BACK else n) & 1)
        blurred = None
        if blur is not None:                                # its last dots, or this one
            now = next((d[2] for d in every if d[1] == blur), None)
            past = (past + [now])[-3:]
            if now:
                one, two = (past[-j] if len(past) >= j and past[-j] else now for j in (2, 3))
                blurred = blur, tuple(2 * a + b + c >> 2 for a, b, c in zip(now, one, two))
        images = [d[1:] for d in stack]
        c = images[0][1]
        if images[0][2] and not no_calc[k]:
            c = blend(st, images[0], second_image(st, images, lines[h], blurred))
        c = color_offset(st, stack[0][1], c)
        out.append(tuple(x >> 1 for x in c) if dark else c)
    return out


def render(st, cycles=True, sprites=None, even=0):
    """The whole picture, with the writes made during it; st is left as it was. Interlaced, it is
    one field: the odd one, or the even one with even = 1."""
    st = State(st.pack())
    st.even = even
    width, height = size(st)
    pic = []
    writes = sorted(st.writes, key=lambda w: w[0])
    for v in range(height):
        while writes and writes[0][0] <= v:
            _, a, d = writes.pop(0)
            st.w(a, d)
        pic.append(render_line(st, v, cycles, sprites))
    return width, height, pic


def write_ppm(path, width, height, pic):
    with open(path, "wb") as f:
        f.write(f"P6\n{width} {height}\n255\n".encode())
        f.write(bytes(c for row in pic for dot in row for c in dot))


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("state")
    ap.add_argument("--sprites", help="VDP1's framebuffer on display")
    ap.add_argument("--tvm", type=int, default=0, help="VDP1's TVM for that framebuffer")
    ap.add_argument("--ppm", help="write the picture")
    ap.add_argument("--rules", action="store_true", help="list what the manual forbids")
    ap.add_argument("--no-cycles", action="store_true", help="ignore the VRAM cycle patterns")
    ap.add_argument("--check", help="compare with a frame of R, G, B bytes")
    args = ap.parse_args()
    with open(args.state, "rb") as f:
        st = State(f.read())
    sprites = None
    if args.sprites:
        with open(args.sprites, "rb") as f:
            sprites = Sprites(f.read(), args.tvm)
    if args.rules:
        for line in rules(st):
            print(line)
    if args.ppm:
        write_ppm(args.ppm, *render(st, not args.no_cycles, sprites))
    if args.check:
        width, height, pic = render(st, not args.no_cycles, sprites)
        want = bytes(c for row in pic for dot in row for c in dot)
        with open(args.check, "rb") as f:
            got = f.read()
        diff = sum(got[k:k + 3] != want[k:k + 3] for k in range(0, len(want), 3))
        good = len(got) == len(want) and not diff
        print(f"{'PASS' if good else 'FAIL'} {width}x{height}, {len(got) // 3} dots, "
              f"{diff} differ; CRC-32 {zlib.crc32(got):08X}, the model's {zlib.crc32(want):08X}")
        return not good
    return 0


if __name__ == "__main__":
    sys.exit(main())
