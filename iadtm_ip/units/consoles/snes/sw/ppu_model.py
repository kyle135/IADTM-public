#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Per-pixel model of the SNES PPU, and random scenes for hvl/snes_ppu_render_tb.sv.

Usage: ppu_model.py SEED FRAMES STIM_OUT GOLD_OUT [--mode N | --stress]

--stress draws blank tiles under sprites arranged to use up the line, in the heaviest background
mode, with a new backdrop color each line: the picture is known even though sprites are dropped.

The model draws one pixel at a time from the register and memory state, written from the
SNESdev wiki with the ares source as a second reference; it shares no structure with the RTL's
line buffers and pipeline. It shares its author's reading of the hardware, so a pass shows the RTL
does what this model does, not that either matches a real PPU.

Stimulus records (hex):
  W <adr> <data>       B-bus write, with the display forced off or in V-blank
  H <line> <adr> <data> B-bus write in the H-blank before this line
  F <lines>            run a frame of this many lines
Gold records (hex):
  P <line> <main> <sub> ... 256 pairs      a visible line
  T <time_over> <range_over>               at the end of a frame
"""
import random
import sys

VRAM_WORDS = 0x8000
LINES = 262
GAUSS_NONE = 0

# Layer depth (0 off, 2, 4, 8 bits) by mode
BPP = {0: (2, 2, 2, 2), 1: (4, 4, 2, 0), 2: (4, 4, 0, 0), 3: (8, 4, 0, 0),
       4: (8, 2, 0, 0), 5: (4, 2, 0, 0), 6: (4, 0, 0, 0), 7: (0, 0, 0, 0)}

OBJ_SIZES = [((8, 8), (16, 16)), ((8, 8), (32, 32)), ((8, 8), (64, 64)), ((16, 16), (32, 32)),
             ((16, 16), (64, 64)), ((32, 32), (64, 64)), ((16, 32), (32, 64)), ((16, 32), (32, 32))]


def priorities(mode, bg3_high, extbg):
    """(bg1lo, bg1hi), (bg2...), (bg3...), (bg4...), (obj0..obj3); higher is in front."""
    none = (0, 0)
    if mode == 0:
        return (8, 11), (7, 10), (2, 5), (1, 4), (3, 6, 9, 12)
    if mode == 1:
        if bg3_high:
            return (5, 8), (4, 7), (1, 10), none, (2, 3, 6, 9)
        return (6, 9), (5, 8), (1, 3), none, (2, 4, 7, 10)
    if mode in (2, 3, 4, 5):
        return (3, 7), (1, 5), none, none, (2, 4, 6, 8)
    if mode == 6:
        return (2, 5), none, none, none, (1, 3, 4, 6)
    if extbg:
        return (3, 3), (1, 5), none, none, (2, 4, 6, 7)
    return (2, 2), none, none, none, (1, 3, 4, 5)


def s8(x):
    return x - 256 if x & 0x80 else x


def s13(x):
    return x - 0x2000 if x & 0x1000 else x


def s16(x):
    return x - 0x10000 if x & 0x8000 else x


def clip13(n):
    """Mode 7: a difference keeps 10 bits, with bit 13 as the sign."""
    return (n | ~1023) if n & 0x2000 else (n & 1023)


class Ppu:
    def __init__(self):
        self.regs = [0] * 0x34
        self.regs[0] = 0x80
        self.vram = [0] * VRAM_WORDS
        self.cgram = [0] * 256
        self.oam = [0] * 256        # Words: {y, x} then {attributes, character}
        self.oam_hi = [0] * 32
        self.vmadd = 0
        self.cgadd = 0
        self.cg_byte = 0
        self.cg_latch = 0
        self.oamadd = 0
        self.oam_adr = 0
        self.oam_latch = 0
        self.hofs = [0] * 4
        self.vofs = [0] * 4
        self.bgofs_latch = 0
        self.bghofs_latch = 0
        self.m7 = {'a': 0, 'b': 0, 'c': 0, 'd': 0, 'x': 0, 'y': 0, 'h': 0, 'v': 0}
        self.m7_latch = 0
        self.fixed = [0, 0, 0]
        self.time_over = 0
        self.range_over = 0
        self.mos_vcnt = 0
        self.field = 0

    # ---- B-bus writes (with the display blanked, or CGRAM and registers in H-blank) ----
    def write(self, adr, d):
        if adr <= 0x33:
            self.regs[adr] = d
        if adr in (0x02, 0x03):
            if adr == 0x02:
                self.oamadd = (self.oamadd & 0x100) | d
            else:
                self.oamadd = (self.oamadd & 0xFF) | ((d & 1) << 8)
            self.oam_adr = self.oamadd << 1
        elif adr == 0x04:
            a = self.oam_adr & 0x3FF
            if a >= 0x200:
                self.oam_hi[a & 31] = d
            elif a & 1:
                self.oam[(a >> 1) & 0xFF] = (d << 8) | self.oam_latch
            else:
                self.oam_latch = d
            self.oam_adr = (a + 1) & 0x3FF
        elif 0x0D <= adr <= 0x14:
            if adr == 0x0D:
                self.m7['h'] = ((d << 8) | self.m7_latch) & 0x1FFF
            if adr == 0x0E:
                self.m7['v'] = ((d << 8) | self.m7_latch) & 0x1FFF
            if adr in (0x0D, 0x0E):
                self.m7_latch = d
            n = (adr - 0x0D) // 2
            if (adr - 0x0D) % 2 == 0:
                self.hofs[n] = ((d << 8) | (self.bgofs_latch & 0xF8) | (self.bghofs_latch & 7)) & 0x3FF
                self.bghofs_latch = d
            else:
                self.vofs[n] = ((d << 8) | self.bgofs_latch) & 0x3FF
            self.bgofs_latch = d
        elif adr == 0x16:
            self.vmadd = (self.vmadd & 0x7F00) | d
        elif adr == 0x17:
            self.vmadd = (self.vmadd & 0xFF) | ((d & 0x7F) << 8)
        elif adr in (0x18, 0x19):
            if adr == 0x18:
                self.vram[self.vmadd] = (self.vram[self.vmadd] & 0xFF00) | d
            else:
                self.vram[self.vmadd] = (self.vram[self.vmadd] & 0xFF) | (d << 8)
            if bool(self.regs[0x15] & 0x80) == (adr == 0x19):
                step = (1, 32, 128, 128)[self.regs[0x15] & 3]
                self.vmadd = (self.vmadd + step) & 0x7FFF
        elif 0x1B <= adr <= 0x20:
            name = 'abcdxy'[adr - 0x1B]
            v = (d << 8) | self.m7_latch
            self.m7[name] = v & (0x1FFF if name in 'xy' else 0xFFFF)
            self.m7_latch = d
        elif adr == 0x21:
            self.cgadd = d
            self.cg_byte = 0
        elif adr == 0x22:
            if self.cg_byte:
                self.cgram[self.cgadd] = ((d & 0x7F) << 8) | self.cg_latch
                self.cgadd = (self.cgadd + 1) & 0xFF
            else:
                self.cg_latch = d
            self.cg_byte ^= 1
        elif adr == 0x32:
            for ch in range(3):
                if d & (0x20 << ch):
                    self.fixed[ch] = d & 31

    # ---- Helpers ----
    def mode(self):
        return self.regs[5] & 7

    def hires_bg(self):
        return self.mode() in (5, 6)

    def mosaic_size(self):
        return (self.regs[6] >> 4) + 1

    def line_start(self, v):
        any_mosaic = self.regs[6] & 15
        size = self.mosaic_size()
        if v == 1:
            self.mos_vcnt = size if any_mosaic else 0
        elif self.mos_vcnt:
            self.mos_vcnt = (size if any_mosaic else 0) if self.mos_vcnt == 1 else self.mos_vcnt - 1

    def mos_voffset(self):
        return self.mosaic_size() - self.mos_vcnt

    # ---- Backgrounds: every tile column of a line, as pixel lists ----
    def map_word(self, n, htile, vtile):
        sc = self.regs[7 + n]
        adr = ((sc >> 2) << 10)
        offset = (htile & 31) | ((vtile & 31) << 5)
        if (htile & 32) and (sc & 1):
            offset += 0x400
        if (vtile & 32) and (sc & 2):
            offset += 0x800 if (sc & 1) else 0x400
        return self.vram[(adr + offset) & 0x7FFF]

    def bg_line(self, n, v):
        """All pixels of layer n: (palette, group, priority bit) by buffer position."""
        mode = self.mode()
        bpp = BPP[mode][n]
        if bpp == 0:
            return None
        hires = self.hires_bg()
        big = (self.regs[5] >> (4 + n)) & 1
        interlace = hires and bool(self.regs[0x33] & 1)
        mosaic_on = (self.regs[6] >> n) & 1
        vpixel = (v << 1 | (self.field and not mosaic_on)) if interlace else v
        if mosaic_on:
            vpixel -= self.mos_voffset() << (1 if interlace else 0)
        hscroll = self.hofs[n] << 1 if hires else self.hofs[n]
        vscroll = self.vofs[n]
        opt_mode = mode in (2, 4, 6) and n <= 1
        count = 66 if hires else 33
        pixels = []
        opt_h = opt_v = 0
        big3 = (self.regs[5] >> 6) & 1
        for tile in range(count):
            col = tile >> 1 if hires else tile
            if opt_mode and col > 0 and (not hires or tile % 2 == 0):
                x = (col - 1) * 8
                ho = x + (self.hofs[2] & ~7)
                vo0 = self.vofs[2]
                vo8 = self.vofs[2] + 8
                htiles = 3 if hires else 3 + big3
                vtiles = 3 + big3
                opt_h = self.map_word(2, ho >> htiles, vo0 >> vtiles)
                if mode != 4:
                    opt_v = self.map_word(2, ho >> htiles, vo8 >> vtiles)
            hpixel = tile * 8
            hoffset = hpixel + hscroll
            voffset = vpixel + vscroll
            if opt_mode:
                valid = 1 << (13 + n)
                if mode == 4:
                    if opt_h & valid:
                        if opt_h & 0x8000:
                            voffset = vpixel + opt_h
                        else:
                            hoffset = hpixel + (opt_h & ~7) + (hscroll & 7)
                else:
                    if opt_h & valid:
                        hoffset = hpixel + (opt_h & ~7) + (hscroll & 7)
                    if opt_v & valid:
                        voffset = vpixel + opt_v
            vtiles = 3 + big
            htiles = 4 if hires else vtiles
            word = self.map_word(n, hoffset >> htiles, voffset >> vtiles)
            chr_num = word & 0x3FF
            group = (word >> 10) & 7
            pri = (word >> 13) & 1
            hflip = (word >> 14) & 1
            vflip = (word >> 15) & 1
            if htiles == 4 and bool(hoffset & 8) != bool(hflip):
                chr_num += 1
            if vtiles == 4 and bool(voffset & 8) != bool(vflip):
                chr_num += 16
            row = (voffset ^ 7) & 7 if vflip else voffset & 7
            nba = (self.regs[0x0B + n // 2] >> (4 * (n % 2))) & 15
            words = bpp // 2
            size_log = {2: 3, 4: 4, 8: 5}[bpp]
            base = ((nba << 12) + (chr_num << size_log)) & 0x7FFF
            planes = [self.vram[(base + row + 8 * i) & 0x7FFF] for i in range(words)]
            for j in range(8):
                bit = j if hflip else 7 - j
                color = 0
                for i, w in enumerate(planes):
                    color |= ((w >> bit) & 1) << (2 * i)
                    color |= ((w >> (8 + bit)) & 1) << (2 * i + 1)
                if color == 0:
                    pal = 0
                elif bpp == 2:
                    pal = (n * 32 if mode == 0 else 0) + group * 4 + color
                elif bpp == 4:
                    pal = group * 16 + color
                else:
                    pal = color
                pixels.append((pal, group, pri))
        return pixels

    # ---- Mode 7: one pixel ----
    def m7_line(self, v):
        m = self.m7
        a, b, c, d = s16(m['a']), s16(m['b']), s16(m['c']), s16(m['d'])
        hc, vc, ho, vo = s13(m['x']), s13(m['y']), s13(m['h']), s13(m['v'])
        sel = self.regs[0x1A]
        y = v - self.mos_voffset() if self.regs[6] & 1 else v
        if sel & 2:
            y = 255 - y
        ch = clip13(ho - hc)
        cv = clip13(vo - vc)
        ox = (a * ch & ~63) + (b * cv & ~63) + (b * y & ~63) + (hc << 8)
        oy = (c * ch & ~63) + (d * cv & ~63) + (d * y & ~63) + (vc << 8)
        rep = sel >> 6
        out = []
        for col in range(256):
            x = 255 - col if sel & 1 else col
            px = (ox + a * x) >> 8
            py = (oy + c * x) >> 8
            oob = bool((px | py) & ~1023)
            tile_adr = ((py >> 3) & 127) << 7 | ((px >> 3) & 127)
            tile = 0 if (rep == 3 and oob) else (self.vram[tile_adr] & 0xFF)
            pal = 0 if (rep == 2 and oob) else (self.vram[(tile << 6) | ((py & 7) << 3) | (px & 7)] >> 8)
            out.append(pal)
        return out

    # ---- Sprites: palette, color and priority by column ----
    def obj_line(self, v):
        out = [None] * 256
        objsel = self.regs[1]
        small, big = OBJ_SIZES[objsel >> 5]
        ty = (v - 1) & 0xFF
        first = (self.oamadd >> 1) & 127 if self.regs[3] & 0x80 else 0
        obj_interlace = bool(self.regs[0x33] & 2)
        items = []
        count = 0
        for i in range(128):
            s = (first + i) & 127
            word0 = self.oam[2 * s]
            hi = self.oam_hi[s >> 2] >> ((s & 3) * 2)
            x = (word0 & 0xFF) | ((hi & 1) << 8)
            y = word0 >> 8
            w, h = big if hi & 2 else small
            if x > 256 and x + w - 1 < 512:
                continue
            if ((ty - y) & 0xFF) < (h >> 1 if obj_interlace else h):
                if count < 32:
                    items.append((s, x, y, w, h))
                count += 1
        if count > 32:
            self.range_over = 1
        tiles = 0
        over = False
        for s, x, y, w, h in reversed(items):
            word1 = self.oam[2 * s + 1]
            chr_ = word1 & 0xFF
            name = (word1 >> 8) & 1
            pal = (word1 >> 9) & 7
            pri = (word1 >> 12) & 3
            hflip = (word1 >> 14) & 1
            vflip = (word1 >> 15) & 1
            ry = (ty - y) & 0xFF
            if obj_interlace:
                ry <<= 1
            if vflip:
                if w == h:
                    ry = h - 1 - ry
                elif ry < w:
                    ry = w - 1 - ry
                else:
                    ry = w + (w - 1) - (ry - w)
            if obj_interlace:
                ry += -self.field if vflip else self.field
            ry &= 0xFF
            base = (objsel & 7) << 13
            if name:
                base += (((objsel >> 3) & 3) + 1) << 12
            cols = w >> 3
            for tx in range(cols):
                sx = (x + tx * 8) & 511
                if x != 256 and sx >= 256 and sx + 7 < 512:
                    continue
                if tiles >= 34:
                    over = True
                    break
                tiles += 1
                mx = cols - 1 - tx if hflip else tx
                cx = (chr_ + mx) & 15
                cy = ((chr_ >> 4) + (ry >> 3)) & 15
                adr = (base + (cy << 8) + (cx << 4) + (ry & 7)) & 0xFFFF
                p01 = self.vram[adr & 0x7FFF]
                p23 = self.vram[(adr + 8) & 0x7FFF]
                sxs = sx - 512 if sx >= 256 else sx
                for j in range(8):
                    bit = j if hflip else 7 - j
                    color = ((p01 >> bit) & 1) | (((p01 >> (8 + bit)) & 1) << 1) \
                        | (((p23 >> bit) & 1) << 2) | (((p23 >> (8 + bit)) & 1) << 3)
                    col = sxs + j
                    if 0 <= col < 256 and color:
                        out[col] = (128 + pal * 16 + color, pri)
        if over:
            self.time_over = 1
        return out

    # ---- One line, on the two screens ----
    def window(self, sel, op, x):
        w1 = self.regs[0x26] <= x <= self.regs[0x27]
        w2 = self.regs[0x28] <= x <= self.regs[0x29]
        one = w1 != bool(sel & 1)
        two = w2 != bool(sel & 4)
        if not sel & 2:
            return two and bool(sel & 8)
        if not sel & 8:
            return one
        return [one or two, one and two, one != two, one == two][op]

    def direct(self, pal, grp):
        r = ((pal & 7) << 2) | ((grp & 1) << 1)
        g = (((pal >> 3) & 7) << 2) | (((grp >> 1) & 1) << 1)
        b = (((pal >> 6) & 3) << 3) | (((grp >> 2) & 1) << 2)
        return r | (g << 5) | (b << 10)

    def blend(self, x, y, half):
        sub = self.regs[0x31] & 0x80
        out = 0
        for ch in range(3):
            a = (x >> (5 * ch)) & 31
            b = (y >> (5 * ch)) & 31
            if sub:
                r = max(a - b, 0)
                r = r >> 1 if half else r
            else:
                r = a + b
                r = r >> 1 if half else min(r, 31)
            out |= r << (5 * ch)
        return out

    def bright(self, c):
        b = self.regs[0] & 15
        if b == 0:
            return 0
        out = 0
        for ch in range(3):
            out |= (((c >> (5 * ch)) & 31) * (b + 1) >> 4) << (5 * ch)
        return out

    def line(self, v):
        r = self.regs
        mode = self.mode()
        hires_bg = self.hires_bg()
        hires = hires_bg or bool(r[0x33] & 8)
        extbg = bool(r[0x33] & 0x40)
        ranks = priorities(mode, bool(r[5] & 8), extbg)
        blanked = bool(r[0] & 0x80)
        if blanked:
            return [(0, 0)] * 256
        direct_on = (r[0x30] & 1) and mode in (3, 4, 7)
        fixed = self.fixed[0] | (self.fixed[1] << 5) | (self.fixed[2] << 10)
        layers = [None] * 4
        m7 = None
        if mode == 7:
            m7 = self.m7_line(v)
        else:
            for n in range(4):
                if (r[0x2C] | r[0x2D]) & (1 << n):
                    layers[n] = self.bg_line(n, v)
        obj = self.obj_line(v)
        mosaic = r[6] & 15
        size = self.mosaic_size()
        held = [(0, 0, 0)] * 4
        count = 0
        out = []
        # Color math state carried from column to column
        above_color = 0
        above_en = False
        below_en = False
        blend_on = False
        halve = False
        sels = [r[0x23] & 15, r[0x23] >> 4, r[0x24] & 15, r[0x24] >> 4]
        ops = [(r[0x2A] >> (2 * n)) & 3 for n in range(4)]

        def px(n, p):
            if mode == 7:
                pal = m7[p]
                if n == 0:
                    return (pal, 0, 0)
                if n == 1 and extbg:
                    return (pal & 0x7F, 0, pal >> 7)
                return (0, 0, 0)
            if layers[n] is None:
                return (0, 0, 0)
            fine = (self.hofs[n] & 7) * (2 if hires_bg else 1)
            return layers[n][p + fine]

        for x in range(256):
            sample = x == 0 or count == 1
            count = size if sample else count - 1
            below_px = []
            above_px = []
            for n in range(4):
                b = px(n, 2 * x if hires_bg else x)
                a = px(n, 2 * x + 1) if hires_bg else b
                if sample:
                    held[n] = b
                    if (mosaic >> n) & 1:
                        a = b
                elif (mosaic >> n) & 1:
                    b = held[n]
                    a = held[n]
                below_px.append(b)
                above_px.append(a)
            wins = [self.window(sels[n], ops[n], x) for n in range(4)]
            win_obj = self.window(r[0x25] & 15, r[0x2B] & 3, x)
            win_col = self.window(r[0x25] >> 4, (r[0x2B] >> 2) & 3, x)

            def pick(pixels, enable, winmask):
                best = 0
                layer = 5
                pal = grp = 0
                for n in range(4):
                    p, g, pr = pixels[n]
                    if (enable >> n) & 1 and p and not ((winmask >> n) & 1 and wins[n]):
                        rank = ranks[n][pr]
                        if rank > best:
                            best, layer, pal, grp = rank, n, p, g
                o = obj[x]
                if o and (enable & 16) and not ((winmask & 16) and win_obj):
                    rank = ranks[4][o[1]]
                    if rank > best:
                        best, layer, pal, grp = rank, 4, o[0], 0
                return layer, pal, grp

            s_layer, s_pal, s_grp = pick(below_px, r[0x2D], r[0x2F])
            m_layer, m_pal, m_grp = pick(above_px, r[0x2C], r[0x2E])

            # Sub screen, with the math state the previous column left
            s_color = self.cgram[s_pal]
            if direct_on and s_layer == 0:
                s_color = self.direct(s_pal, s_grp)
            transparent = s_layer == 5
            base = s_color if above_en else 0
            if below_en:
                below_out = self.blend(base, above_color if blend_on else fixed, halve)
            else:
                below_out = base

            # Main screen
            m_color = self.cgram[m_pal]
            if direct_on and m_layer == 0:
                m_color = self.direct(m_pal, m_grp)
            if m_layer < 4:
                math = (r[0x31] >> m_layer) & 1
            elif m_layer == 4:
                math = (r[0x31] >> 4) & 1 and m_pal >= 192
            else:
                math = (r[0x31] >> 5) & 1
            region = {0: True, 1: win_col, 2: not win_col, 3: False}
            m_en = region[r[0x30] >> 6]
            s_en = region[(r[0x30] >> 4) & 3]
            below_en = bool(math) and s_en
            above_en = m_en
            above_color = m_color
            if not below_en:
                above_out = m_color if m_en else 0
            else:
                add_sub = bool(r[0x30] & 2)
                if add_sub and transparent:
                    blend_on = False
                    halve = False
                else:
                    blend_on = add_sub
                    halve = bool(r[0x31] & 0x40) and m_en
                above_out = self.blend(m_color if m_en else 0, s_color if blend_on else fixed, halve)
            out.append((self.bright(above_out), self.bright(below_out if hires else above_out)))
        return out


# ---- Random scenes ----
def upload(w, rng, ppu):
    """Registers off, then VRAM, CGRAM and OAM through the ports."""
    w(0x00, 0x8F)
    w(0x15, 0x80)
    w(0x16, 0x00)
    w(0x17, 0x00)
    # Tile data is sparse enough that lower layers show through.
    for i in range(VRAM_WORDS):
        kind = rng.random()
        if kind < 0.25:
            d = rng.randint(0, 0xFFFF)
        elif kind < 0.55:
            d = 0
        else:
            d = rng.choice([0x00FF, 0xFF00, 0xFFFF, 0x0F0F, 0xAA55, rng.randint(0, 255)])
        w(0x18, d & 0xFF)
        w(0x19, d >> 8)
    w(0x21, 0)
    for i in range(256):
        c = rng.randint(0, 0x7FFF)
        w(0x22, c & 0xFF)
        w(0x22, c >> 8)
    w(0x02, 0)
    w(0x03, 0)
    for i in range(128):
        x = rng.randint(0, 255)
        y = rng.randint(0, 255)
        w(0x04, x)
        w(0x04, y)
        w(0x04, rng.randint(0, 255))
        w(0x04, rng.randint(0, 255))
    for i in range(32):
        w(0x04, rng.randint(0, 255))


def scene(w, rng, force_mode):
    """Every display register for one frame."""
    mode = force_mode if force_mode is not None else rng.randint(0, 7)
    tile16 = rng.randint(0, 15) if rng.random() < 0.4 else 0
    w(0x05, (tile16 << 4) | (rng.randint(0, 1) << 3) | mode)
    w(0x01, rng.randint(0, 255))
    w(0x06, (rng.randint(0, 15) << 4 | rng.randint(0, 15)) if rng.random() < 0.3 else 0)
    for n in range(4):
        w(0x07 + n, rng.randint(0, 255))
    w(0x0B, rng.randint(0, 255))
    w(0x0C, rng.randint(0, 255))
    for adr in range(0x0D, 0x15):
        w(adr, rng.randint(0, 255))
        w(adr, rng.randint(0, 3 if rng.random() < 0.8 else 31))
    w(0x1A, rng.choice([0, 1, 2, 3, 0x80, 0x80, 0xC0, 0xC0, rng.randint(0, 255) & 0xC3]))
    for adr in (0x1B, 0x1C, 0x1D, 0x1E):
        v = rng.randint(-0x400, 0x400) & 0xFFFF
        w(adr, v & 0xFF)
        w(adr, v >> 8)
    # A large matrix sends mode 7 out of its map, where the M7SEL fill modes apply.
    if rng.random() < 0.5:
        for adr in (0x1B, 0x1E):
            v = rng.randint(0x0400, 0x7FFF)
            w(adr, v & 0xFF)
            w(adr, v >> 8)
    for adr in (0x1F, 0x20):
        v = rng.randint(0, 0x1FFF)
        w(adr, v & 0xFF)
        w(adr, v >> 8)
    for adr in range(0x23, 0x26):
        w(adr, rng.randint(0, 255) if rng.random() < 0.5 else 0)
    w(0x26, rng.randint(0, 255))
    w(0x27, rng.randint(0, 255))
    w(0x28, rng.randint(0, 255))
    w(0x29, rng.randint(0, 255))
    w(0x2A, rng.randint(0, 255))
    w(0x2B, rng.randint(0, 15))
    # Mode 7 has few layers, so keep them on often: BG2 only shows with EXTBG.
    on = 3 if mode == 7 and rng.random() < 0.7 else 0
    w(0x2C, rng.randint(0, 31) | on)
    w(0x2D, rng.randint(0, 31) | on)
    w(0x2E, rng.randint(0, 31))
    w(0x2F, rng.randint(0, 31))
    w(0x30, rng.randint(0, 255) & 0xF3)
    w(0x31, rng.randint(0, 255))
    w(0x32, 0x20 | rng.randint(0, 31))
    w(0x32, 0x40 | rng.randint(0, 31))
    w(0x32, 0x80 | rng.randint(0, 31))
    w(0x03, rng.randint(0, 1) << 7)
    w(0x02, rng.randint(0, 255))
    setini = (rng.randint(0, 1) << 3) | (rng.randint(0, 1) << 6) | rng.randint(0, 3)
    if rng.random() < 0.2:
        setini |= 4
    w(0x33, setini)
    w(0x00, rng.randint(1, 15))


def crowd_sprites(w, rng):
    """Sprites gathered on a few lines: past the 32-sprite and 34-tile limits, the longest lines."""
    w(0x02, 0)
    w(0x03, 0)
    top = rng.randint(0, 150)
    for i in range(128):
        w(0x04, rng.randint(0, 255))
        w(0x04, top + rng.randint(0, 40))
        w(0x04, rng.randint(0, 255))
        w(0x04, rng.randint(0, 255))
    for i in range(32):
        w(0x04, rng.randint(0, 255))


def busy_line_writes(rng):
    """An H-blank write on every line, to what the column pass is most likely still using."""
    kind = rng.random()
    if kind < 0.6:
        c = rng.randint(0, 0x7FFF)
        return [(0x21, rng.choice([0, 0, rng.randint(0, 255)])), (0x22, c & 0xFF), (0x22, c >> 8)]
    return [(rng.choice([0x2C, 0x2D, 0x31, 0x30, 0x26, 0x27, 0x2A]), rng.randint(0, 255))]


def line_writes(rng):
    """What HDMA does: a few registers changed in the H-blank before a line."""
    out = []
    kind = rng.random()
    if kind < 0.35:
        adr = rng.choice([0x0D, 0x0F, 0x11, 0x13, 0x0E, 0x10, 0x12, 0x14])
        out.append((adr, rng.randint(0, 255)))
        out.append((adr, rng.randint(0, 3)))
    elif kind < 0.65:
        out.append((0x21, rng.randint(0, 255)))
        c = rng.randint(0, 0x7FFF)
        out.append((0x22, c & 0xFF))
        out.append((0x22, c >> 8))
    elif kind < 0.8:
        out.append((rng.choice([0x26, 0x27, 0x28, 0x29]), rng.randint(0, 255)))
    elif kind < 0.9:
        out.append((0x32, rng.choice([0x20, 0x40, 0x80]) | rng.randint(0, 31)))
    else:
        out.append((rng.choice([0x2C, 0x2D, 0x31]), rng.randint(0, 255)))
    return out


def stress(st, gold, ppu, w, rng, frames):
    """Blank VRAM, and sprites that cost the most clocks while drawing almost nothing."""
    w(0x00, 0x8F)
    w(0x15, 0x80)
    w(0x16, 0)
    w(0x17, 0)
    for _ in range(VRAM_WORDS):
        w(0x18, 0)
        w(0x19, 0)
    w(0x02, 0)
    w(0x03, 0)
    for i in range(128):
        w(0x04, 0xC8)       # 64 wide from X = -56: seven tiles off screen, one on
        w(0x04, 20)
        w(0x04, 0)
        w(0x04, 0)
    for i in range(32):
        w(0x04, 0xFF)       # High X and large, for every sprite
    w(0x01, 0x40)           # 8x8 and 64x64
    w(0x05, 0x05)           # Mode 5: two layers, 66 half-tiles each
    w(0x2C, 0x13)
    w(0x2D, 0x13)
    w(0x00, 0x0F)
    for frame in range(frames):
        ppu.field = frame & 1
        st.write(f"F {LINES:x} {ppu.field:x}\n")
        ppu.time_over = ppu.range_over = 0
        for v in range(LINES):
            if 1 <= v < 225:
                c = rng.randint(1, 0x7FFF)
                for adr, d in ((0x21, 0), (0x22, c & 0xFF), (0x22, c >> 8)):
                    st.write(f"H {v:x} {adr:02x} {d:02x}\n")
                    ppu.write(adr, d)
            ppu.line_start(v)
            if 1 <= v < 225:
                pixels = ppu.line(v)
                gold.write(f"P {v:x} " + " ".join(f"{m:04x} {s:04x}" for m, s in pixels) + "\n")
        # The sprite flags depend on how many were dropped, so this mode doesn't compare them.
        gold.write("T 2 2\n")


def main():
    seed = int(sys.argv[1])
    frames = int(sys.argv[2])
    force_mode = None
    if '--mode' in sys.argv:
        force_mode = int(sys.argv[sys.argv.index('--mode') + 1])
    rng = random.Random(seed)
    ppu = Ppu()
    with open(sys.argv[3], 'w') as st, open(sys.argv[4], 'w') as gold:
        def w(adr, d):
            st.write(f"W {adr:02x} {d:02x}\n")
            ppu.write(adr, d)
        if '--stress' in sys.argv:
            stress(st, gold, ppu, w, rng, frames)
            return
        upload(w, rng, ppu)
        for frame in range(frames):
            w(0x00, 0x8F)
            if rng.random() < 0.4:
                crowd_sprites(w, rng)
            busy = rng.random() < 0.4
            scene(w, rng, force_mode if force_mode is not None else (frame % 8 if frames >= 8 else None))
            ppu.field = frame & 1
            st.write(f"F {LINES:x} {ppu.field:x}\n")
            ppu.time_over = ppu.range_over = 0
            vdisp = 240 if ppu.regs[0x33] & 4 else 225
            for v in range(LINES):
                # H-blank writes for this line
                if 1 <= v < vdisp and (busy or rng.random() < 0.25):
                    for adr, d in (busy_line_writes(rng) if busy else line_writes(rng)):
                        st.write(f"H {v:x} {adr:02x} {d:02x}\n")
                        ppu.write(adr, d)
                ppu.line_start(v)
                if 1 <= v < vdisp:
                    pixels = ppu.line(v)
                    gold.write(f"P {v:x} " + " ".join(f"{m:04x} {s:04x}" for m, s in pixels) + "\n")
            gold.write(f"T {ppu.time_over:x} {ppu.range_over:x}\n")


if __name__ == "__main__":
    main()
