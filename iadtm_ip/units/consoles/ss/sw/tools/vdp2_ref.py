#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Reference model of the Saturn's VDP2 (Gate 5, doc/SS_GATE5.md): a state in, a picture out.

Written from Sega's VDP2 User's Manual alone (section numbers below). Every dot is worked
out from its screen coordinates by the manual's formulas; nothing here follows the order
in which the RTL fetches.

Covers the normal modes (320/352 x 224/240, not interlaced): NBG0-NBG3 in cell and bitmap
format, every colour depth, scroll, zoom, line scroll, the VRAM cycle patterns, priority,
the back screen, colour calculation (ratio and add) and colour offset; and the sprite layer
(Gate 6, doc/SS_GATE6.md) from VDP1's framebuffer: every sprite type, the priority and
ratio registers, and the colour calculation conditions. Other features that a state
switches on are listed by rules(), not drawn.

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
BMPNA, PNCN, PLSZ, MPOFN, MPN = 0x2C, 0x30, 0x3A, 0x3C, 0x40
ZMCTL, SCRCTL, LSTA, BKTAU, BKTAL = 0x98, 0x9A, 0xA0, 0xAC, 0xAE
CRAOFA, SFPRMD, CCCTL, SFCCMD, PRINA = 0xE4, 0xEA, 0xEC, 0xEE, 0xF8
CCRNA, CCRLB, CLOFEN, CLOFSL, COAR = 0x108, 0x10E, 0x110, 0x112, 0x114

# Table 3.4 (normal modes): the slots where character data may be read, by the slot of
# the pattern name read. NBG0 and NBG1 with their pattern name in T0 have no limit.
CG_SLOTS = [{0, 1, 2, 4, 5, 6, 7}, {0, 1, 2, 3, 5, 6, 7}, {0, 1, 2, 3, 6, 7},
            {0, 1, 2, 3, 7}, {0, 1, 2, 3}, {1, 2, 3}, {2, 3}, {3}]
BPP = [4, 8, 16, 16, 32]            # by NnCHCN: 16, 256, 2048, 32768, 16.77 M colours
CG_READS = [1, 2, 4, 4, 8]          # table 3.3: reads a cycle at normal size
BACK = 4                            # the back screen's index after NBG0-NBG3
SPRITE = 6                          # the sprite layer's, as its bit in CCCTL and CLOFEN

SPCTL, CRAOFB, PRISA, CCRSA = 0xE0, 0xE6, 0xF0, 0x100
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
        self.writes = [struct.unpack(">3H", data[k:k + 6]) for k in range(fixed, len(data), 6)]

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
    """Width and height of the picture (2.4)."""
    t = st.r(TVMD)
    return (352 if t & 1 else 320), (240 if (t >> 4 & 3) == 1 else 224)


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
    """VDP1's framebuffer on display, not rotated (chapter 9); tvm is VDP1's TVM."""

    def __init__(self, fb, tvm=0):
        self.fb, self.eight = bytes(fb), tvm & 1
        self.stride = 512 if tvm == 3 else 1024             # bytes a row

    def data(self, x, y):
        if self.eight:
            return self.fb[y * self.stride + x]
        a = y * self.stride + 2 * x
        return self.fb[a] << 8 | self.fb[a + 1]

    def dot(self, st, x, y):
        """(priority, colour, colour calculation allowed, ratio), or None if transparent."""
        d, ctl = self.data(x, y), st.r(SPCTL)
        if d == 0:                                          # VDP1 manual 2.1 (VERIFY I)
            return None
        cond, number = ctl >> 12 & 3, ctl >> 8 & 7
        rgb = ctl >> 5 & 1 and not self.eight and d >> 15
        if rgb:
            pr = cc = 0
            color, msb = rgb555(d), 1
        else:
            fp, fc, fd, _ = SPRITE_TYPES[ctl & 15]
            pr, cc, dc = ((d >> low) & ((1 << bits) - 1) for low, bits in (fp, fc, fd))
            if dc == (1 << fd[1]) - 2:                      # normal shadow data: Gate 8
                return None
            index = (dc + ((st.r(CRAOFB) >> 4 & 7) << 8)) & 0x7FF
            color, msb = cram_color(st, index), cram_msb(st, index)
        prio = st.r(PRISA + 2 * (pr >> 1)) >> 8 * (pr & 1) & 7
        if prio == 0:
            return None
        calc = (prio <= number, prio == number, prio >= number, msb == 1)[cond]
        return prio, color, calc, st.r(CCRSA + 2 * (cc >> 1)) >> 8 * (cc & 1) & 31


class Plane:
    """One normal scroll plane's settings, from the registers as they stand."""

    def __init__(self, st, n):
        r = st.r
        self.st, self.n = st, n
        self.on = bool(r(BGON) >> n & 1)
        self.opaque = bool(r(BGON) >> (8 + n) & 1)
        ch = r(CHCTLA) >> 8 * n & 0xFF if n < 2 else r(CHCTLB) >> 4 * (n - 2) & 0xF
        self.big = ch & 1                                       # 2 x 2 cells
        self.bitmap = n < 2 and bool(ch & 2)
        self.colors = (ch >> 4 & 7) if n == 0 else (ch >> 4 & 3) if n == 1 else (ch >> 1 & 1)
        self.valid = self.colors <= 4
        self.bpp = BPP[min(self.colors, 4)]
        self.bmw, self.bmh = (1024 if ch & 8 else 512), (512 if ch & 4 else 256)
        self.offset = (r(MPOFN) >> 4 * n) & 7
        pnc = r(PNCN + 2 * n)
        self.one_word, self.aux_mode, self.aux = pnc >> 15, pnc >> 14 & 1, pnc & 0x3FF
        self.pages = (r(PLSZ) >> 2 * n) & 3
        zm = (r(ZMCTL) >> 8 * n) & 3 if n < 2 else 0
        self.reduce = 4 if zm & 2 else 2 if zm else 1
        self.bmpal = (r(BMPNA) >> 8 * n) & 7 if n < 2 else 0
        self.craofs = (r(CRAOFA) >> 4 * n) & 7
        self.prio = r(PRINA + 2 * (n >> 1)) >> 8 * (n & 1) & 7

    # ---- coordinates (5.1-5.3), with 8 fraction bits -------------------------------

    def line(self, v):
        """(X at the left edge, X step, Y) of screen line v."""
        st, n = self.st, self.n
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

    def pattern(self, a):
        """(character number, palette, left-right flip, up-down flip) at address a (4.6)."""
        if not self.one_word:
            d = self.st.v32(a)
            return d & 0x7FFF, d >> 16 & 0x7F, d >> 30 & 1, d >> 31
        d, aux = self.st.v16(a), self.aux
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


def slots(st, bank):
    """The eight access commands of VRAM bank 0-3 (A0, A1, B0, B1)."""
    split = st.r(RAMCTL) >> (8 + (bank >> 1)) & 1
    b = bank if split else bank & 2
    d = st.r(CYC + 4 * b) << 16 | st.r(CYC + 4 * b + 2)
    return [d >> 28 - 4 * t & 15 for t in range(8)]


def displayed(st, planes):
    """The planes that can be shown together (4.1, 4.5, table 5.2)."""
    show = [p.on and p.valid for p in planes]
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
    if r(TVMD) & 0xC0 or r(TVMD) & 6 or (r(TVMD) >> 4 & 3) > 1:
        out.append("TVMD: a screen mode of a later gate")
    if (r(RAMCTL) >> 12 & 3) == 3:
        out.append("RAMCTL: colour RAM mode 3")
    for reg, mask, what in ((BGON, 0x30, "rotation planes"), (0x22, 0x1F, "mosaic"),
                            (SCRCTL, 0x0101, "vertical cell scroll"), (0xE8, 0x3F, "line colour"),
                            (SFPRMD, 0x3FF, "special priority"), (SFCCMD, 0x3FF, "special colour calc"),
                            (CCCTL, 0x8400, "blur or extended colour calc"),
                            (0xD0, 0xFFFF, "windows"), (0xD2, 0xFFFF, "windows")):
        if r(reg) & mask:
            out.append(f"H'{reg:03X}: {what}, a later gate")
    if r(SPCTL) & 0x10:
        out.append("SPCTL: the sprite window, a later gate")
    planes = [Plane(st, n) for n in range(4)]
    show = displayed(st, planes)
    cyc = [slots(st, b) for b in range(4)]
    for p in planes:
        if p.on and not p.valid:
            out.append(f"NBG{p.n}: colour setting {p.colors} is prohibited")
        if not show[p.n]:
            continue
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
    return rgb555(st.v16(a + (2 * v if up >> 15 else 0)))


def blend(st, top, second):
    """Colour calculation of the top two screens' dots (12.1): (index, colour), and for a
    sprite also whether its condition holds and its ratio (9.2)."""
    ctl = st.r(CCCTL)
    n, c = top[:2]
    if n == BACK or not ctl >> n & 1 or n == SPRITE and not top[2]:
        return c
    d = second[1]
    if ctl >> 8 & 1:
        return tuple(min(255, a + b) for a, b in zip(c, d))
    who = second if ctl >> 9 & 1 else top
    if who[0] == SPRITE:
        k = who[3]
    else:
        k = ratio(st, who[0])
    return tuple((a * (31 - k) + b * (k + 1)) >> 5 for a, b in zip(c, d))


def ratio(st, who):
    """A scroll screen's or the back screen's colour calculation ratio."""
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
    width = size(st)[0]
    t = st.r(TVMD)
    if not t >> 15:
        c = color_offset(st, BACK, back_color(st, v)) if t >> 8 & 1 else (0, 0, 0)
        return [c] * width
    planes = [Plane(st, n) for n in range(4)]
    show = displayed(st, planes)
    rows = [None] * 4
    cyc = [slots(st, b) for b in range(4)]
    for p in planes:
        if not show[p.n] or p.prio == 0:
            continue
        pn, cg = p.reads()
        ok_pn = [not cycles or sum(s == p.n for s in cyc[b]) >= pn for b in range(4)]
        ok_cg = [not cycles or sum(s == 4 + p.n for s in cyc[b]) >= cg for b in range(4)]
        x, dx, y = p.line(v)
        row, seen = [], {}
        for _ in range(width):
            key = x >> 8
            if key not in seen:
                pa, a, odd, pal = p.dot_adr(key, y >> 8)
                ok = (pa is None or ok_pn[pa >> 17]) and ok_cg[a >> 17]
                seen[key] = p.color(a, odd, pal) if ok else None
            row.append(seen[key])
            x += dx
        rows[p.n] = row
    order = sorted((p.n for p in planes if rows[p.n]), key=lambda n: (-planes[n].prio, n))
    back = (BACK, back_color(st, v))
    out = []
    for h in range(width):
        stack = [(n, rows[n][h]) for n in order if rows[n][h] is not None][:2] + [back, back]
        dot = sprites.dot(st, h, v) if sprites else None
        if dot:                                             # first among equals (table 11.1)
            prio = dot[0]
            k = sum(n != BACK and planes[n].prio > prio for n, _ in stack)
            stack.insert(k, (SPRITE,) + dot[1:])
        out.append(color_offset(st, stack[0][0], blend(st, stack[0], stack[1])))
    return out


def render(st, cycles=True, sprites=None):
    """The whole picture, with the writes made during it; st is left as it was."""
    st = State(st.pack())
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
