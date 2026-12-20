#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Reference model of the Saturn's VDP1 (Gate 6, doc/SS_GATE6.md): a command table in, a
framebuffer out.

Written from Sega's VDP1 User's Manual alone (section and figure numbers below). It draws
dot by dot in the order the manual gives; nothing here follows how the RTL fetches, and it
takes no account of time. What the manual leaves open is marked VERIFY with the letter of
the list at the end of doc/SS_GATE6.md.

A state file is big-endian: the registers H'00-H'1F (32 bytes), the system clipping (XC, YC),
user clipping (XA, YA, XC, YC) and local coordinates (X, Y) in force before the draw (16
bytes), VRAM (524,288), then the framebuffer being drawn (262,144).

    vdp1_ref.py state.bin [--erase] [--out fb.bin] [--ppm out.ppm] [--list] [--check fb.bin]
"""

import argparse
import struct
import sys

REG_BYTES, CLIP_BYTES, VRAM_BYTES, FB_BYTES = 32, 16, 512 * 1024, 256 * 1024
VMASK = VRAM_BYTES - 1
TVMR, FBCR, PTMR, EWDR, EWLR, EWRR = 0x00, 0x02, 0x04, 0x06, 0x08, 0x0A
MAX_COMMANDS = 65536                    # a table that loops never ends (the real one neither)

COMMANDS = {0: "normal sprite", 1: "scaled sprite", 2: "distorted sprite", 4: "polygon",
            5: "polyline", 6: "line", 8: "user clipping", 9: "system clipping",
            10: "local coordinates"}


def signed(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


class State:
    """Registers, clipping, VRAM and the framebuffer being drawn."""

    def __init__(self, data=None):
        size = REG_BYTES + CLIP_BYTES + VRAM_BYTES + FB_BYTES
        data = bytes(size) if data is None else data
        if len(data) != size:
            raise ValueError(f"not a VDP1 state: {len(data)} bytes")
        a, b = REG_BYTES, REG_BYTES + CLIP_BYTES
        self.reg = bytearray(data[:a])
        clip = struct.unpack(">8h", data[a:b])
        self.sys, self.user, self.local = clip[0:2], clip[2:6], clip[6:8]
        self.vram = bytearray(data[b:b + VRAM_BYTES])
        self.fb = bytearray(data[b + VRAM_BYTES:])

    def pack(self):
        return (bytes(self.reg) + struct.pack(">8h", *self.sys, *self.user, *self.local) +
                bytes(self.vram) + bytes(self.fb))

    def r(self, a):
        return self.reg[a] << 8 | self.reg[a + 1]

    def w(self, a, v):
        self.reg[a], self.reg[a + 1] = v >> 8 & 0xFF, v & 0xFF

    def v16(self, a):
        a &= VMASK & ~1
        return self.vram[a] << 8 | self.vram[a + 1]

    # ---- the framebuffer (2.1, 3, table 4.2) ---------------------------------------

    def shape(self):
        """(dots a row, rows, bytes a dot)."""
        tvm = self.r(TVMR) & 7
        return {1: (1024, 256, 1), 3: (512, 512, 1)}.get(tvm, (512, 256, 2))

    def get(self, x, row):
        w, _, n = self.shape()
        a = (row * w + x) * n
        return self.fb[a] if n == 1 else self.fb[a] << 8 | self.fb[a + 1]

    def put(self, x, row, v):
        w, _, n = self.shape()
        a = (row * w + x) * n
        if n == 1:
            self.fb[a] = v & 0xFF
        else:
            self.fb[a], self.fb[a + 1] = v >> 8 & 0xFF, v & 0xFF


def erase(st):
    """Erase/write (4.4): the whole area, as if there were always time for it."""
    _, rows, n = st.shape()
    left, right = st.r(EWLR), st.r(EWRR)
    x1, y1, x3, y3 = left >> 9 & 63, left & 511, right >> 9, right & 511
    unit = 8 if n == 2 else 16                              # dots, always 8 words
    words, stride = range(x1 * 8, x3 * 8), st.shape()[0] * n
    if x1 >= x3 or y1 > y3:                                 # 1 dot, or 8 when rotated
        first = x1 * unit * n // 2
        words, y3 = range(first, first + (8 * n // 2 if st.r(TVMR) & 6 else 1)), y1
    d = st.reg[EWDR:EWDR + 2]
    for y in range(y1, min(y3, rows - 1) + 1):
        for k in words:
            a = y * stride + 2 * k
            if 2 * k < stride:
                st.fb[a:a + 2] = d


# ---- stepping -----------------------------------------------------------------------

def step(a, b, i, n):
    """The i-th of n equal steps from a to b, to the nearest, ties towards a (VERIFY A, B)."""
    if n == 0:
        return a
    d = (2 * abs(b - a) * i + n - 1) // (2 * n)
    return a + d if b >= a else a - d


def sample(i, n, w):
    """Which of w dots of a row the i-th of n drawn dots takes (figure 6.5)."""
    if n <= w:
        return (2 * i + 1) * w // (2 * n)
    return step(0, w - 1, i, n - 1)


def length(p, q):
    return max(abs(q[0] - p[0]), abs(q[1] - p[1]))


def walk(p, q, fill):
    """The dots from p to q in drawing order, as (x, y, index of the dot whose colour it
    has). With fill, each diagonal step is preceded by the dot that closes the hole
    (figure 1.6); lines and polylines have none (figure 6.9)."""
    n = length(p, q)
    ox = oy = None
    for i in range(n + 1):
        x, y = step(p[0], q[0], i, n), step(p[1], q[1], i, n)
        if fill and i and x != ox and y != oy:
            yield (x, oy, i) if (x > ox) == (y > oy) else (ox, y, i)
        yield x, y, i
        ox, oy = x, y


# ---- one command --------------------------------------------------------------------

class Part:
    """A drawing command's settings (chapter 6)."""

    def __init__(self, st, a):
        self.st = st
        w = [st.v16(a + 2 * k) for k in range(15)]
        self.ctrl, self.mode, self.colr = w[0], w[2], w[3]
        self.src, self.size = (w[4] & ~3) * 8, w[5]
        self.vert = [(signed(w[6 + 2 * k], 11), signed(w[7 + 2 * k], 11)) for k in range(4)]
        self.grad = w[14] * 8
        self.comm = self.ctrl & 15
        self.mon, self.hss, self.pclp = self.mode >> 15, self.mode >> 12 & 1, self.mode >> 11 & 1
        self.clip, self.cmod, self.mesh = (self.mode >> 10 & 1, self.mode >> 9 & 1,
                                           self.mode >> 8 & 1)
        self.ecd, self.spd = self.mode >> 7 & 1, self.mode >> 6 & 1
        self.colors, self.calc = self.mode >> 3 & 7, self.mode & 7
        self.width, self.height = (self.size >> 8 & 63) * 8, self.size & 255
        self.hflip, self.vflip = self.ctrl >> 4 & 1, self.ctrl >> 5 & 1
        self.textured = self.comm < 4
        fbcr = st.r(FBCR)
        self.eos, self.die, self.dil = fbcr >> 4 & 1, fbcr >> 3 & 1, fbcr >> 2 & 1

    def at_local(self, p):
        return p[0] + self.st.local[0], p[1] + self.st.local[1]

    # ---- character data (5.1, 6.3 colour mode, 6.4) --------------------------------

    def texel(self, u, v):
        """(raw code, colour to write) of dot (u, v) of the character pattern."""
        st, k = self.st, v * self.width + u
        if self.colors <= 1:
            code = st.vram[(self.src + (k >> 1)) & VMASK] >> (0 if k & 1 else 4) & 15
            if self.colors == 0:
                return code, self.colr & 0xFFF0 | code
            return code, st.v16((self.colr & ~3) * 8 + 2 * code)
        if self.colors <= 4:
            code = st.vram[(self.src + k) & VMASK]
            keep = {2: 0x3F, 3: 0x7F, 4: 0xFF}[self.colors]
            return code, self.colr & ~keep & 0xFFFF | code & keep
        code = st.v16(self.src + 2 * k)                     # 6 and 7: as 5 (VERIFY D)
        return code, code

    def end_code(self):
        return 15 if self.colors <= 1 else 0xFF if self.colors <= 4 else 0x7FFF

    def row(self, v, n, backwards):
        """The colours of n dots drawn from row v, None where nothing is drawn."""
        w = self.width
        fast = self.hss and n < w                           # figure 6.5
        picks = [2 * sample(i, n, w // 2) + self.eos if fast else sample(i, n, w)
                 for i in range(n)]
        order = range(w)
        if self.hflip:
            picks = [w - 1 - u for u in picks] if not fast else \
                    [2 * (w // 2 - 1 - sample(i, n, w // 2)) + self.eos for i in range(n)]
            order = range(w - 1, -1, -1)
        if backwards:
            picks.reverse()
            order = reversed(order)
        ends = not self.ecd and not fast                    # table after 6.3's ECD
        stop = None
        if ends:                                            # the second end code met on the
            met = [u for u in order if self.texel(u, v)[0] == self.end_code()]  # way (VERIFY G)
            stop = met[1] if len(met) > 1 else None
        down = self.hflip ^ backwards
        out = []
        for u in picks:
            code, color = self.texel(u, v)
            if stop is not None and (u <= stop if down else u >= stop):
                color = None
            elif ends and code == self.end_code() or not self.spd and code == 0:
                color = None
            out.append(color)
        return out

    # ---- one dot (6.3 clipping, mesh, colour calculation) ---------------------------

    def inside(self, x, y):
        st = self.st
        if not (0 <= x <= st.sys[0] and 0 <= y <= st.sys[1]):
            return False
        if self.clip:
            x1, y1, x3, y3 = st.user
            return (x1 <= x <= x3 and y1 <= y <= y3) != bool(self.cmod)
        return True

    def dot(self, x, y, color, shade):
        st = self.st
        width, rows, n = st.shape()
        if not self.inside(x, y) or self.mesh and (x ^ y) & 1:
            return
        if self.die:                                        # only one field's lines
            if y & 1 != self.dil:
                return
            y >>= 1
        if x >= width or y >= rows:
            return
        if self.mon:                                        # 6.3 MSB on
            st.put(x, y, st.get(x, y) | (0x80 if n == 1 else 0x8000))
            return
        if n == 1:                                          # no colour calculation
            st.put(x, y, color)
            return
        back = st.get(x, y)
        calc = self.calc
        if calc == 1:
            if back >> 15:
                st.put(x, y, back >> 1 & 0x3DEF | 0x8000)
            return
        rgb = [color >> s & 31 for s in (0, 5, 10)]
        if calc >= 4:
            rgb = [max(0, min(31, c + g - 16)) for c, g in zip(rgb, shade)]
        if calc in (2, 6):
            rgb = [c >> 1 for c in rgb]
        if calc in (3, 7) and back >> 15:
            rgb = [(c + (back >> s & 31)) >> 1 for c, s in zip(rgb, (0, 5, 10))]
        st.put(x, y, color & 0x8000 | rgb[2] << 10 | rgb[1] << 5 | rgb[0])

    # ---- lines and quads ------------------------------------------------------------

    def line(self, p, q, gp, gq, v=None, fill=False):
        """One line; v is the character row of a sprite."""
        backwards = False
        if not self.pclp and (p[0] == q[0] or p[1] == q[1]):    # figure 6.6 (VERIFY H)
            def on(c):
                return 0 <= c[0] <= self.st.sys[0] and 0 <= c[1] <= self.st.sys[1]
            backwards = not on(p) and on(q)
        if backwards:
            p, q, gp, gq = q, p, gq, gp
        n = length(p, q)
        colors = [self.colr] * (n + 1) if v is None else self.row(v, n + 1, backwards)
        for x, y, i in walk(p, q, fill):
            if colors[i] is not None:
                self.dot(x, y, colors[i], [step(a, b, i, n) for a, b in zip(gp, gq)])

    def shades(self):
        """The four Gouraud table entries, as (R, G, B) (5.3)."""
        t = [self.st.v16(self.grad + 2 * k) for k in range(4)]
        return [[c >> s & 31 for s in (0, 5, 10)] for c in t]

    def quad(self, vert):
        """Lines from edge A-D to edge B-C (figures 1.5 and 1.7)."""
        a, b, c, d = vert
        ga, gb, gc, gd = self.shades()
        n = max(length(a, d), length(b, c))
        for i in range(n + 1):
            p = step(a[0], d[0], i, n), step(a[1], d[1], i, n)
            q = step(b[0], c[0], i, n), step(b[1], c[1], i, n)
            gp = [step(s, e, i, n) for s, e in zip(ga, gd)]
            gq = [step(s, e, i, n) for s, e in zip(gb, gc)]
            v = None
            if self.textured:
                v = sample(i, n + 1, self.height)
                if self.vflip:
                    v = self.height - 1 - v
            self.line(p, q, gp, gq, v, fill=True)

    def box(self):
        """The corners A and C of a normal or scaled sprite (6.1, figures 6.2 and 6.3)."""
        (xa, ya), (xb, yb), (xc, yc), _ = self.vert
        if self.comm == 0:
            return (xa, ya), (xa + self.width - 1, ya + self.height - 1)
        zp = self.ctrl >> 8 & 15
        if zp == 0:
            return (xa, ya), (xc, yc)

        def span(where, at, size):
            if where == 2:
                return at - (size >> 1), at + (size + 1 >> 1)
            return (at - size, at) if where == 3 else (at, at + size)   # 0: as 1 (VERIFY D)
        (x1, x2), (y1, y2) = span(zp & 3, xa, xb), span(zp >> 2, ya, yb)
        return (x1, y1), (x2, y2)

    def draw(self):
        if self.textured and (self.width == 0 or self.height == 0):
            return
        if self.comm in (0, 1):
            (x1, y1), (x2, y2) = self.box()
            self.quad([self.at_local(p) for p in ((x1, y1), (x2, y1), (x2, y2), (x1, y2))])
            return
        vert = [self.at_local(p) for p in self.vert]
        if self.comm in (2, 4):
            self.quad(vert)
            return
        g = self.shades()
        for k in range(4 if self.comm == 5 else 1):
            self.line(vert[k], vert[(k + 1) & 3], g[k], g[(k + 1) & 3])


# ---- the command table (6.1, 6.2) ---------------------------------------------------

def commands(st):
    """Each table entry in the order it is read: (address, control word, processed)."""
    a, back = 0, None
    for _ in range(MAX_COMMANDS):
        ctrl = st.v16(a)
        if ctrl >> 15:
            yield a, ctrl, True
            return
        yield a, ctrl, not ctrl >> 14 & 1
        link, after = (st.v16(a + 2) & ~3) * 8, (a + 32) & VMASK
        jump = ctrl >> 12 & 3
        if jump == 2:
            back = after
        a = link if jump in (1, 2) else after
        if jump == 3 and back is not None:
            a, back = back, None
    raise RuntimeError("the command table does not end")


def draw(st):
    """Walk the table and draw into st.fb."""
    for a, ctrl, processed in commands(st):
        comm = ctrl & 15
        if ctrl >> 15 or not processed or comm not in COMMANDS:
            continue
        w = [st.v16(a + 0x0C + 2 * k) for k in range(6)]
        if comm == 8:
            st.user = (w[0] & 0x3FF, w[1] & 0x1FF, w[4] & 0x3FF, w[5] & 0x1FF)
        elif comm == 9:
            st.sys = (w[4] & 0x3FF, w[5] & 0x1FF)
        elif comm == 10:
            st.local = (signed(w[0], 11), signed(w[1], 11))
        else:
            Part(st, a).draw()


def rules(st):
    """What the table asks for that the manual forbids or does not guarantee."""
    out = []
    tvm, fbcr = st.r(TVMR) & 7, st.r(FBCR)
    if tvm > 4:
        out.append(f"TVM = {tvm} is prohibited")
    if fbcr & 0x0C == 4 or (fbcr & 8 and tvm >= 2):
        out.append("FBCR: DIL without DIE, or DIE in a mode that has none")
    depth = 0
    for a, ctrl, processed in commands(st):
        def say(what):
            out.append(f"H'{a:05X}: {what}")
        if ctrl >> 15:
            break
        jump, comm = ctrl >> 12 & 3, ctrl & 15
        if jump == 2 and depth or jump == 3 and not depth:
            say("a call inside a subroutine, or a return outside one")
        depth = {2: 1, 3: 0}.get(jump, depth)
        if not processed:
            continue
        if comm not in COMMANDS:
            say(f"command {comm} is prohibited")
            continue
        if comm >= 8:
            continue
        p = Part(st, a)
        if comm == 1 and (ctrl >> 8 & 15) not in (0, 5, 6, 7, 9, 10, 11, 13, 14, 15):
            say(f"zoom point {ctrl >> 8 & 15} is prohibited")
        if p.cmod and not p.clip:
            say("Cmod without Clip")
        if p.calc == 5:
            say("colour calculation 5 is prohibited")
        if p.calc and (p.mon or st.shape()[2] == 1):
            say("colour calculation with MSB on or 8 bits a dot")
        if p.textured:
            if p.colors > 5 or (p.colors == 5 and st.shape()[2] == 1):
                say(f"colour mode {p.colors} is prohibited here")
            if not p.width or not p.height:
                say("a character size of 0")
            if not p.ecd and p.spd:
                say("ECD = 0 with SPD = 1")
            if p.calc >= 2 and p.colors in (0, 2, 3, 4):
                say("colour calculation on colour bank codes")
        elif p.calc >= 2 and not p.colr >> 15:
            say("colour calculation on a colour bank code")
    return out


def write_ppm(path, st):
    """The framebuffer, its 16-bit dots as RGB whatever they stand for."""
    w, h, n = st.shape()
    with open(path, "wb") as f:
        f.write(f"P6\n{w} {h}\n255\n".encode())
        for y in range(h):
            for x in range(w):
                d = st.get(x, y)
                f.write(bytes([d] * 3 if n == 1 else [(d >> s & 31) << 3 for s in (0, 5, 10)]))


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("state")
    ap.add_argument("--erase", action="store_true", help="erase the framebuffer first")
    ap.add_argument("--out", help="write the framebuffer after the draw")
    ap.add_argument("--ppm", help="write the framebuffer as a picture")
    ap.add_argument("--list", action="store_true", help="list the commands and broken rules")
    ap.add_argument("--check", help="compare with a framebuffer")
    args = ap.parse_args()
    with open(args.state, "rb") as f:
        st = State(f.read())
    if args.list:
        for a, ctrl, processed in commands(st):
            name = "end" if ctrl >> 15 else COMMANDS.get(ctrl & 15, "prohibited")
            print(f"{a:05X} {ctrl:04X} {name}{'' if processed else ' (skipped)'}")
        for line in rules(st):
            print(line)
    if args.erase:
        erase(st)
    draw(st)
    if args.out:
        with open(args.out, "wb") as f:
            f.write(st.fb)
    if args.ppm:
        write_ppm(args.ppm, st)
    if args.check:
        with open(args.check, "rb") as f:
            got = f.read()
        bad = [k for k in range(0, FB_BYTES, 2) if got[k:k + 2] != st.fb[k:k + 2]]
        good = len(got) == FB_BYTES and not bad
        print(f"{'PASS' if good else 'FAIL'} {len(bad)} of {FB_BYTES // 2} words differ" +
              (f", the first at H'{bad[0]:05X}" if bad else ""))
        return not good
    return 0


if __name__ == "__main__":
    sys.exit(main())
