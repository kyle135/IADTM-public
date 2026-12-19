#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Generate the Mega Drive Gate 6 test screens and their reference frames (self-written).

Writes, into the output directory:
  md_gate6_data.inc     vasm include for sw/md_gate6.s: the screen table (register
                        words, blocks, registers written after the blocks, and the
                        sprite flags the status must show over a frame) and each
                        screen's data
  md_gate6_frame<n>.hex the picture screen n must show: the width, then one word
                        per pixel, 224 lines: bits 11-0 {R, G, B} (4 bits each: shadow
                        c, normal 2c, highlight c + 7 for CRAM value c), bit 12 set
                        where the backdrop shows
  md_gate6_frame<n>.png the same picture, to look at

Five screens of sprites over planes, H32 and H40:
  0  H40: 50 sprites of every size, flip, palette and priority, off every edge
  1  H32: 18 sprites on one line (16 drawn, overflow), the dot limit (a sprite cut,
     and the X = 0 mask on the next line), the X = 0 mask after a sprite at another X
     and its absence when first, and a chain that ends at a link past entry 63; no
     two sprite pixels meet (no collision)
  2  H40 with shadow/highlight: operator colours 62 and 63, colour 14 of palettes
     0-2, sprites of both priorities over planes of both
  3  H40: the SAT cache (the table is moved after it was written: Y, size and link
     come from the cache, name and X from the new table), a link loop that only the
     80-entry walk limit or the 20-sprite line limit ends, and the engine's longest
     line (20 sprites of 40 cells, with a left window)
  4  H32 with shadow/highlight, a right window and the left column blank

The reference builds each line's sprite list and draws it from the rules in
hdl/md_vdp.sv's header and the unit README (Gate 6), line by line in list order; the
planes come from sw/md_gate5_gen.py's pixel-by-pixel reference. It shares no code with
the RTL, which walks and draws with a state machine. A read of VRAM no screen wrote is
an error.

usage: md_gate6_gen.py <output directory>
"""
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import md_gate5_gen as g5  # noqa: E402  (the plane reference and the output helpers)

LINES = g5.LINES
TILES = 0x0000                  # 256 tiles
PLANE_A, PLANE_B = 0xC000, 0xE000
HSCROLL = 0xB000                # register 13 = $2C
WINDOW = 0xA000                 # register 3 = $28
SAT1, SAT2 = 0xB800, 0xBC00     # register 5 = $5C, $5E
DISPLAY_ON = 0x8164


# --------------------------------------------------------------------------------------
# VDP state with the SAT cache
# --------------------------------------------------------------------------------------
class Vdp(g5.Vdp):
    def __init__(self):
        super().__init__()
        self.cy = [0] * 80       # cache: Y (9 bits)
        self.csl = [0] * 80      # cache: {size (4), link (7)}

    def write(self, cmd, words):
        hi, lo = cmd >> 16, cmd & 0xFFFF
        code = (hi >> 14) | ((lo >> 4) & 0xF) << 2
        adr = (hi & 0x3FFF) | (lo & 3) << 14
        for i, w in enumerate(words):
            a = (adr + 2 * i) & 0xFFFF
            if code == 1:
                assert a % 2 == 0
                self.vram_word(a, w)
                h40 = self.reg[12] & 1
                if h40:
                    hit, idx = (a & 0xFC00) == ((self.reg[5] & 0x7E) << 9), (a & 0x3FF) >> 3
                else:
                    hit, idx = (a & 0xFE00) == ((self.reg[5] & 0x7F) << 9), (a & 0x1FF) >> 3
                if hit and idx < 80:
                    if (a >> 1) & 3 == 0:
                        self.cy[idx] = w & 0x1FF
                    elif (a >> 1) & 3 == 1:
                        self.csl[idx] = ((w >> 8) & 15) << 7 | (w & 0x7F)
            elif code == 3:
                self.cram[(a >> 1) & 63] = (w >> 9 & 7) << 6 | (w >> 5 & 7) << 3 | (w >> 1 & 7)
            elif code == 5:
                if (a >> 1) < 40:
                    self.vsram[a >> 1] = w & 0x7FF
            else:
                raise RuntimeError("bad block command %08X" % cmd)

    def regs(self, words):
        for w in words:
            self.reg[(w >> 8) & 0x1F] = w & 0xFF


# --------------------------------------------------------------------------------------
# Reference: sprite lists, the sprite layer, the compose
# --------------------------------------------------------------------------------------
def sprite_layer(v, reg):
    """Each line's sprite pixels {x: (priority, palette, colour)}, and whether the
    frame sets the overflow and collision flags."""
    h40 = reg[12] & 1
    width = 320 if h40 else 256
    per_line, walk, max_cells = (20, 80, 40) if h40 else (16, 64, 32)
    satb = ((reg[5] & 0x7E) << 9) if h40 else ((reg[5] & 0x7F) << 9)
    overflow = collision = False

    # The list for line t (built during line t - 1).
    lists = []
    for t in range(LINES):
        found, link, left = [], 0, walk
        while True:
            y, size, nxt = v.cy[link], v.csl[link] >> 7, v.csl[link] & 0x7F
            row = t + 128 - y
            if 0 <= row < 8 * ((size & 3) + 1):
                if len(found) == per_line:
                    overflow = True
                    break
                attr = g5.rd_word(v, satb + 8 * link + 4)
                x = g5.rd_word(v, satb + 8 * link + 6) & 0x1FF
                found.append((attr, x, row, size))
            link = nxt
            left -= 1
            if link == 0 or link >= walk or left == 0:
                break
        lists.append(found)

    # Draw each line's list, front to back.
    layer, carry = [], False
    for y in range(LINES):
        line = {}
        seen_x, masked, cells, limited = carry, False, 0, False
        for attr, x, row, size in lists[y]:
            if x != 0:
                seen_x = True
            elif seen_x:
                masked = True
            sx, wc, hc = x - 128, (size >> 2) + 1, (size & 3) + 1
            cells += wc
            if sx + 8 * wc > 0 and sx < width and not masked:
                vrow = 8 * hc - 1 - row if attr & 0x1000 else row
                for c in range(wc - max(0, cells - max_cells)):
                    col = wc - 1 - c if attr & 0x0800 else c
                    tile = ((attr & 0x7FF) + col * hc + (vrow >> 3)) & 0x7FF
                    entry = (attr & 0xE800) | tile        # vflip already applied
                    for p in range(8):
                        px = sx + 8 * c + p
                        pix = g5.tile_pixel(v, entry, vrow & 7, p)
                        if pix[2] and 0 <= px < width:
                            if px in line:
                                collision = True
                            else:
                                line[px] = pix
            if cells >= max_cells:
                limited = True
                break
        carry = limited
        layer.append(line)
    return layer, overflow, collision


def draw(v, reg, vsram):
    h40 = reg[12] & 1
    width = 320 if h40 else 256
    layer, overflow, collision = sprite_layer(v, reg)
    ste = reg[12] & 8
    frame = []
    for y in range(LINES):
        for x in range(width):
            bd = reg[7] & 0x3F
            level = 1                                    # 0 shadow, 1 normal, 2 highlight
            shows_bd = True
            if not (reg[1] & 0x40) or ((reg[0] & 0x20) and x < 8):
                ci = bd
            else:
                b = g5.plane_pixel(v, reg, vsram, y, x, False)
                a = g5.window_pixel(v, reg, y, x) if g5.in_window(reg, y, x) \
                    else g5.plane_pixel(v, reg, vsram, y, x, True)
                # The planes: A high, B high, A low, B low, the backdrop.
                bg, bg_high = bd, False
                for (pri, pal, nib), want in ((a, 1), (b, 1), (a, 0), (b, 0)):
                    if nib and pri == want:
                        bg, bg_high = pal * 16 + nib, bool(pri)
                        shows_bd = False
                        break
                unshadowed = bool(a[0] or b[0])
                s = layer[y].get(x)
                shown = s is not None and (s[0] or not bg_high)
                sci = s[1] * 16 + s[2] if s else 0
                ci = sci if shown else bg
                # A shadow or highlight sprite pixel has no colour of its own.
                if shown and not (ste and sci in (62, 63)):
                    shows_bd = False
                if ste:
                    if not shown:
                        level = 1 if unshadowed else 0
                    elif sci == 63:
                        ci, level = bg, 0
                    elif sci == 62:
                        ci, level = bg, (2 if unshadowed else 1)
                    elif s[2] == 14:                     # colour 14 of palettes 0-2
                        level = 1
                    else:
                        level = 1 if (s[0] or unshadowed) else 0
            c9 = v.cram[ci]
            if c9 is None:
                raise RuntimeError("the reference read CRAM %d, which no screen wrote" % ci)
            rgb = [c9 & 7, (c9 >> 3) & 7, (c9 >> 6) & 7]
            rgb = [(c, 2 * c, c + 7)[level] for c in rgb]
            frame.append(shows_bd << 12 | rgb[0] << 8 | rgb[1] << 4 | rgb[2])
    return width, frame, overflow, collision


# --------------------------------------------------------------------------------------
# Screens
# --------------------------------------------------------------------------------------
class Screen:
    def __init__(self, name):
        self.name = name
        self.regs = []          # register words (display off first)
        self.blocks = []        # (command long, [words])
        self.post = []          # register words after the blocks


def regw(n, d):
    return 0x8000 | n << 8 | d


class Sprite:
    def __init__(self, x, y, w=1, h=1, pri=0, pal=0, vf=0, hf=0, tile=1, raw_x=None):
        self.x = (x + 128) if raw_x is None else raw_x      # raw X (0 = the mask)
        self.y = y + 128
        self.size = (w - 1) << 2 | (h - 1)
        self.attr = pri << 15 | pal << 13 | vf << 12 | hf << 11 | tile
        self.link = 0


def sat_words(entries, n):
    """SAT words for n entries; entries is {index: Sprite}."""
    words = []
    for i in range(n):
        s = entries.get(i)
        if s is None:
            words += [0, 0, 0, 0]
        else:
            words += [s.y & 0x3FF, s.size << 8 | s.link, s.attr, s.x & 0x1FF]
    return words


def chain(sprites, last_link=0):
    """Entries 0..n-1 linked in order; the last links to last_link."""
    entries = {}
    for i, s in enumerate(sprites):
        s.link = i + 1 if i + 1 < len(sprites) else last_link
        entries[i] = s
    return entries


def rand_sprite(rng, h40, wmin=1, pal3=0.25):
    width = 320 if h40 else 256
    w, h = rng.randrange(wmin, 5), rng.randrange(wmin, 5)
    return Sprite(rng.randrange(-8 * w + 1, width + 8), rng.randrange(-8 * h + 1, LINES + 8),
                  w, h, rng.randrange(2), 3 if rng.random() < pal3 else rng.randrange(3),
                  rng.randrange(2), rng.randrange(2), rng.randrange(1, 256 - 16))


def make_screens(rng):
    screens = []
    v = Vdp()

    tiles = [0] * 16
    for _ in range(1, 256):
        for _ in range(8):
            nib = [0 if rng.random() < 0.25 else rng.randrange(1, 16) for _ in range(8)]
            tiles += [nib[0] << 12 | nib[1] << 8 | nib[2] << 4 | nib[3],
                      nib[4] << 12 | nib[5] << 8 | nib[6] << 4 | nib[7]]
    colours = [rng.randrange(512) for _ in range(64)]

    def common(h40, ste=False, lcb=False, sat=SAT1, wh=0):
        return [regw(1, 0x24), regw(0, 0x04 | (0x20 if lcb else 0)),
                regw(2, PLANE_A >> 10), regw(3, WINDOW >> 10), regw(4, PLANE_B >> 13),
                regw(5, sat >> 9), regw(6, 0), regw(7, rng.randrange(64)), regw(10, 0xFF),
                regw(11, 0), regw(12, (0x81 if h40 else 0x00) | (0x08 if ste else 0)),
                regw(13, HSCROLL >> 10), regw(15, 2), regw(16, 0x01), regw(17, wh),
                regw(18, 0)]

    def planes(window=False):
        hs = []
        for _ in range(LINES):
            hs += [rng.randrange(0x400), rng.randrange(0x400)]
        blocks = [(g5.cmd_vram(PLANE_A), g5.table(rng, 64 * 32, 0.5)),
                  (g5.cmd_vram(PLANE_B), g5.table(rng, 64 * 32, 0.1)),
                  (g5.cmd_vram(HSCROLL), hs),
                  (g5.cmd_vsram(0), [rng.randrange(0x800) for _ in range(40)])]
        if window:
            blocks.append((g5.cmd_vram(WINDOW), g5.table(rng, 2048, 0.2)))
        return blocks

    def finish(s):
        v.regs(s.regs)
        for cmd, words in s.blocks:
            v.write(cmd, words)
        v.regs(s.post)
        v.regs([DISPLAY_ON])
        width, frame, ovf, col = draw(v, list(v.reg), list(v.vsram))
        screens.append((s, width, frame, ovf, col))

    # 0: H40, 50 sprites of every kind.
    s = Screen("h40_sprites")
    s.regs = common(True)
    spr = [rand_sprite(rng, True) for _ in range(50)]
    s.blocks = [(g5.cmd_vram(TILES), tiles), (g5.cmd_cram(0), [g5.cram_word(c) for c in colours])] \
        + planes() + [(g5.cmd_vram(SAT1), sat_words(chain(spr), 80))]
    finish(s)

    # 1: H32 limits and masking.
    s = Screen("h32_limits_masking")
    s.regs = common(False)
    spr = [Sprite(10 + 14 * k, 40, tile=1 + k) for k in range(18)]            # 18 on a line
    # 33 cells: the 11th in list order is cut to 2; it is placed leftmost to show it.
    spr += [Sprite(5 + 24 * ((k + 1) % 11), 100, 3, 1, pal=k & 3, tile=20 + k) for k in range(11)]
    spr += [Sprite(0, 108, raw_x=0, tile=40), Sprite(60, 108, 2, 1, tile=41),
            Sprite(120, 108, 2, 1, hf=1, tile=42)]                            # mask from carry
    spr += [Sprite(50, 150, 2, 1, tile=50), Sprite(0, 150, raw_x=0, tile=51)] \
        + [Sprite(100 + 40 * k, 150, 2, 1, tile=52 + k) for k in range(3)]    # mask after X
    spr += [Sprite(0, 180, raw_x=0, tile=60), Sprite(70, 180, 2, 2, tile=61),
            Sprite(150, 180, 2, 2, vf=1, tile=62)]                            # no mask
    entries = chain(spr, last_link=70)                                        # past entry 63
    entries[63] = Sprite(100, 200, 4, 4, pri=1, tile=70)                      # never reached
    s.blocks = planes() + [(g5.cmd_vram(SAT1), sat_words(entries, 64))]
    finish(s)

    # 2: H40 shadow/highlight.
    s = Screen("h40_shadow_highlight")
    s.regs = common(True, ste=True)
    spr = [rand_sprite(rng, True, wmin=2, pal3=0.45) for _ in range(40)]
    s.blocks = planes() + [(g5.cmd_vram(SAT1), sat_words(chain(spr), 80))]
    finish(s)

    # 3: H40 SAT cache and a link loop.
    s = Screen("h40_sat_cache_loop")
    s.regs = common(True, sat=SAT1, wh=0x05)
    spr = [rand_sprite(rng, True) for _ in range(10)]
    spr += [Sprite(40 + 60 * k, 60, 1, 2, pri=1, pal=k, tile=100 + k) for k in range(3)]
    spr += [Sprite(16 * k, 150, 2, 1, pal=k & 3, tile=120 + k) for k in range(20)]  # 40 cells
    entries = chain(spr)
    entries[12].link = 13                       # 10, 11, 12, then the 40-cell line's 20,
    entries[32].link = 10                       # then back to 10: a loop
    moved = {}
    for i, e in entries.items():                                              # the second table:
        m = Sprite(0, 0)                                                      # other Y, size, link
        m.y, m.size, m.link = rng.randrange(0x400), rng.randrange(16), rng.randrange(80)
        m.attr = (rng.randrange(0x10000) & 0xF800) | rng.randrange(1, 240)    # tiles written
        m.x = rng.randrange(1, 0x200)
        moved[i] = m
    s.blocks = planes(window=True) + [(g5.cmd_vram(SAT1), sat_words(entries, 80)),
                           (g5.cmd_vram(SAT2), sat_words(moved, 80))]
    s.post = [regw(5, SAT2 >> 9)]
    finish(s)

    # 4: H32 shadow/highlight, a right window, the left column blank.
    s = Screen("h32_shadow_window_lcb")
    s.regs = common(False, ste=True, lcb=True, wh=0x8A)
    spr = [rand_sprite(rng, False, pal3=0.4) for _ in range(30)]
    spr += [Sprite(-4, 30, 2, 2, pal=1, tile=5), Sprite(3, 90, 1, 4, pri=1, pal=3, tile=6)]
    s.blocks = planes(window=True) + [(g5.cmd_vram(SAT1), sat_words(chain(spr), 64))]
    finish(s)
    return screens


def write_inc(path, screens):
    L = ["; Generated by sw/md_gate6_gen.py: the Gate 6 screens. Do not edit.", "",
         "NSCREENS        equ     %d" % len(screens),
         "DISPLAY_ON      equ     $%04X" % DISPLAY_ON, "",
         "; Each entry: register words, blocks, registers after the blocks (lists end",
         "; with 0), and the status bits 6-5 (overflow, collision) a frame sets.",
         "screen_table:"]
    for n, (s, _, _, ovf, col) in enumerate(screens):
        L.append("        dc.l    scr%d_regs,scr%d_blocks,scr%d_post" % (n, n, n))
        L.append("        dc.w    $%04X,0" % ((0x40 if ovf else 0) | (0x20 if col else 0)))
    L.append("")
    for n, (s, _, _, _, _) in enumerate(screens):
        L.append("; screen %d: %s" % (n, s.name))
        L.append("scr%d_regs:" % n)
        L += g5.dcw(s.regs + [0])
        L.append("scr%d_post:" % n)
        L += g5.dcw(s.post + [0])
        L.append("scr%d_blocks:" % n)
        for cmd, words in s.blocks:
            assert len(words) % 8 == 0, "blocks are written 8 words at a time"
            L.append("        dc.l    $%08X" % cmd)
            L.append("        dc.w    %d" % (len(words) // 8 - 1))
            L += g5.dcw(words)
        L.append("        dc.l    0")
        L.append("")
    with open(path, "w") as f:
        f.write("\n".join(L) + "\n")


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    screens = make_screens(random.Random(0x5313 + 6))
    write_inc(os.path.join(out, "md_gate6_data.inc"), screens)
    for n, (s, width, frame, ovf, col) in enumerate(screens):
        with open(os.path.join(out, "md_gate6_frame%d.hex" % n), "w") as f:
            f.write("%04X\n" % width)
            f.write("\n".join("%04X" % p for p in frame) + "\n")
        g5.write_png(os.path.join(out, "md_gate6_frame%d.png" % n), width, frame)
        print("screen %d %-24s H%d overflow %d collision %d" % (n, s.name, 40 if width == 320 else 32,
                                                               ovf, col))


if __name__ == "__main__":
    main()
