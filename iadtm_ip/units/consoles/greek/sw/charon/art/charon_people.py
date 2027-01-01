#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The characters of Greek's first game, seen from above at a slant.

    charon_people.py <out directory>

A character is a posed figure of rods and balls in space, drawn once for each direction and step. So
all directions agree, and the light always comes from the upper left of the screen. x is to its right,
y ahead, z up, in dots. Directions go clockwise in eighths from up the screen; 5 to 7 are 3 to 1
mirrored, which the engine's HFLIP does. The survivor's legs and upper body are sprites of their own, so
that they run one way and shoot another.

Every character has the acts of ACTS. A run is one stride of each leg: the foot lands ahead, passes
under the body, pushes off behind, kicks up and swings forward with a high knee. Hips and shoulders
turn against each other, the body is highest between two landings, and cloth and heads follow late.
"""
import math, os, sys
import numpy as np
from PIL import Image
import charon_art as ga

SLANT = math.radians(52)                        # The camera's height above the ground's plane
SI, CO = math.sin(SLANT), math.cos(SLANT)
RAMPS = {k: [tuple(int(c[i:i+2], 16) for i in (0, 2, 4)) for c in v.split()] for k, v in {
    "skin":  "5b2e20 95583a c98a5a e5b07c",  "dark":  "3b2018 63392a 8e5a3e b07c58",
    "sand":  "5c4427 93723f c7a25c e6cb88",  "jeans": "1c2740 2f4468 4b6a94 7391b3",
    "red":   "5a0f18 9c1f22 d83c2c f0764a",  "hair":  "20140f 3e261a 60402a 7f5b3c",
    "gun":   "15161b 2c2f37 4d525c 7b828a",  "olive": "252d1a 414c28 646f38 8a9450",
    "teal":  "0c3a40 14666a 22a096 6cd6bc",  "black": "121116 25242c 3d3c47 5b5a66",
    "rust":  "42200f 7a3c18 b05e24 d58a40",  "yellow":"5f4308 a37a10 e0b323 f6dc62",
    "ghoul": "2c4026 4f6e3c 7f9d58 b4c983",  "cloth": "2b2036 4b3a5c 705a86 9883a8",
    "bone":  "6b5c49 a08e72 cdbd9a ebdfc0",  "glow":  "2c7a26 62c437 b6f05c f0ffb0",
    "fire":  "a02a12 ee6a1e fcb73a fff0a0",  "steel": "2c333a 535e66 838e94 b1bab9",
    "white": "666c76 a0a8ae d3d8d8 f5f7f2",  "visor": "34200a 8a4a12 e08c22 ffd67a",
    "gown":  "34505c 5f8794 98bcc4 d2e6e6",
    "fur":   "2b1c16 4b3225 72503a 957257"}.items()}
K = int(os.environ.get("HI", "1"))              # Dots for each unit of length: 2 for a screen of 640 x 480
VIEW = np.array([-.42, -.55, .72]); VIEW /= np.linalg.norm(VIEW)


class Figure:
    most = 15                                   # Colours
    def __init__(self, w, h, foot, turn, lean=0.0, twist=0.0, tilt=0.0, slide=0.0):
        """Ground point at (w / 2, foot); turned by eighths; the body leans ahead by so much a dot of
        height. twist turns the shoulders one way and the hips the other; tilt lays it on its back."""
        w, h, foot = w * K, h * K, foot * K; self.w, self.h, self.foot, self.lean, self.twist, self.tilt, self.slide = w, h, foot, lean, twist, tilt, slide
        a = turn * math.pi / 4; self.c, self.s = math.cos(a), math.sin(a)
        self.z = np.full((h, w), -1e9); self.part = np.zeros((h, w), int); self.n = 0
        self.rgb = np.zeros((h, w, 3), np.uint8); self.base = {}; self.fine = FINE; self.at = np.zeros((h, w, 3)); self.mat = np.full((h, w), -1); self.lift = np.zeros((h, w)); self.up = np.zeros((h, w, 3)); self.gore = 0
        y, x = np.mgrid[0:h, 0:w]; self.px, self.py = x + .5, y + .5

    def _at(self, p, loose):
        x, y, z = p
        if not loose:
            y += self.lean * max(z - 14, 0); a = self.twist * min(max((z - 18) / 9, -1), 1)
            x, y = x * math.cos(a) + y * math.sin(a), y * math.cos(a) - x * math.sin(a)
            a = self.tilt; y, z = (y * math.cos(a) - z * math.sin(a) + 20 * math.sin(a) - self.slide, z * math.cos(a) + y * math.sin(a) * .6 + 5.5 * math.sin(a))
        gx, gy = x * self.c + y * self.s, -x * self.s + y * self.c
        return self.w / 2 + gx * K, self.foot - (gy * SI + z * CO) * K, (z * SI - gy * CO) * K

    def rod(self, p, q, r, mat, r1=None, lift=0.0, loose=False):
        r1 = r if r1 is None else r1; self.n += 1; r, r1 = r * K, r1 * K
        n = max(1, int(math.dist(p, q) * 1.6 * K)); ramp = np.array(RAMPS[mat], np.uint8); self.base[self.n] = ramp[0]
        for i in range(n + 1):
            t = i / n; X, Y, Z = self._at([a + (b - a) * t for a, b in zip(p, q)], loose); R = r + (r1 - r) * t
            x0, x1, y0, y1 = max(0, int(X - R - 1)), min(self.w, int(X + R + 2)), max(0, int(Y - R - 1)), min(self.h, int(Y + R + 2))
            if x0 >= x1 or y0 >= y1: continue
            w = (slice(y0, y1), slice(x0, x1))
            dx, dy = (self.px[w] - X) / R, (self.py[w] - Y) / R; d = dx * dx + dy * dy; m = d <= 1
            nz = np.sqrt(np.clip(1 - d, 0, 1)); depth = Z + nz * R; m &= depth > self.z[w]
            lit = np.clip(.1 + .82 * np.clip(dx * VIEW[0] + dy * VIEW[1] + nz * VIEW[2], 0, 1) + lift, 0, .999)
            self.rgb[w][m] = ramp[(lit * 4).astype(int)][m]; self.z[w][m] = depth[m]; self.part[w][m] = self.n
            if self.fine: self.mat[w][m] = NAMES.index(mat); self.lift[w][m] = lift; self.at[w][m] = [a + (b - a) * t for a, b in zip(p, q)]; self.up[w][m] = np.stack([dx, dy, nz], -1)[m]

    def ball(self, p, r, mat, lift=0.0): self.rod(p, p, r, mat, lift=lift)

    def limb(self, a, c, l1, l2, pole, r, mat, r1=None, r2=None, mat2=None):
        """Two bones from a towards c, bent to the side of pole; gives where it ends."""
        a, c, pole = (np.array(v, float) for v in (a, c, pole)); d = c - a; n = np.linalg.norm(d) + 1e-9; u = d / n
        n2 = min(n, (l1 + l2) * .995); c = a + u * n2; k = (l1 * l1 - l2 * l2 + n2 * n2) / (2 * n2); h = math.sqrt(max(l1 * l1 - k * k, 0))
        q = pole - u * pole.dot(u); q /= np.linalg.norm(q) + 1e-9; m = a + u * k + q * h; r1 = r1 or r * .86; r2 = r2 or r * .74
        self.rod(a, m, r, mat, r1); self.rod(m, c, r1, mat2 or mat, r2); return c

    def done(self):
        """Where a part passes in front of another, the one behind gets a dark edge; and all of it an outline."""
        if self.fine: return self.finely()
        on = self.part > 0; out = self.rgb.copy()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            z2 = np.roll(self.z, (dy, dx), (0, 1)); p2 = np.roll(self.part, (dy, dx), (0, 1))
            m = on & (p2 != self.part) & (p2 > 0) & (z2 > self.z + 2.6 * K)
            for j, i in zip(*np.nonzero(m)): out[j, i] = self.base[self.part[j, i]]
        e = np.zeros_like(on); e[:, 1:] |= on[:, :-1]; e[1:] |= on[:-1]; e[:, :-1] |= on[:, 1:]; e[:-1] |= on[1:]; e &= ~on
        out[e] = (18, 14, 18); on = on | e
        a = ga.Art(self.w, self.h); a.rgb, a.on = out, on
        return a.done(False, self.most)


    def finely(self):
        """The same body, lit with care: what is of one material runs together, cloth has folds and metal shines, each part throws a
        shadow on what is behind it, and there is a cold light from behind. Eight shades of each material."""
        on = self.part > 0; h, w = on.shape; z = np.where(on, self.z, -1e3); roll = lambda a, dx, dy: np.roll(a, (dy, dx), (0, 1)); n = self.up.copy(); near = 2.6 * K
        for k in range(5):                      # The balls and rods melt together, but not across an edge
            total, weight = n * 2.0, np.full((h, w), 2.0)
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)):
                q = roll(on, dx, dy) & on & (roll(self.mat, dx, dy) == self.mat) & (np.abs(roll(z, dx, dy) - z) < near); total += roll(n, dx, dy) * q[..., None]; weight += q
            n = total / weight[..., None]
        x, y, d = (self.at[..., i] for i in range(3)); u = (self.px - self.w / 2) / K; kind = np.array([KIND_OF.get(m, 0) for m in NAMES] + [0])[self.mat]
        fold = np.sin(d * 1.15 + 1.7 * np.sin(x * .8 + y * .5) + self.up[..., 0] * 2.2) * .6 + np.sin(d * 2.3 - x * 1.1 + self.up[..., 0] * 3.1) * .4; n[..., 1] += np.where(kind == 1, fold * .20, 0); n[..., 0] += np.where(kind == 1, np.cos(d * .9 + y) * .10, 0)
        n /= np.linalg.norm(n, axis=-1, keepdims=True) + 1e-6; lit = np.clip(n @ VIEW, 0, 1); amb = .5 - .5 * n[..., 1]
        shade = np.zeros((h, w))
        for k in range(1, 6): shade = np.maximum(shade, np.where(roll(z, k, round(k * 1.3)) > z + (1.1 + .75 * k) * K, 1.0, 0))      # Something between it and the light
        hollow = sum(np.clip((roll(z, dx, dy) - z) / (3.5 * K), 0, 1) * roll(on, dx, dy) for dx, dy in ((2, 0), (-2, 0), (0, 2), (0, -2), (3, 3), (-3, -3), (3, -3), (-3, 3))) / 8
        v = .10 + .18 * amb + LIT * lit * (1 - .60 * shade) - .60 * hollow + self.lift * .8 + np.array([BRIGHT.get(m, 0) for m in NAMES] + [0])[self.mat]; v += np.where(kind == 2, SHINE * np.clip(n @ HALF, 0, 1) ** 14, 0)
        rim = on & ~(roll(on, -1, 0) & roll(on, -1, 1)) & (n[..., 0] > .1); v += rim * RIM
        v += np.where(kind == 1, .035 * np.sign(np.sin(u * 9.1 + self.py * 5.3) + np.sin(self.py * 7.7 - u * 4.1)) * (np.sin(u * 3.3 + self.py * 2.1) > .3), 0)
        v += np.where(kind == 4, .13 * np.sin((np.arctan2(self.up[..., 0], .4 + np.abs(self.up[..., 2])) * 9 + x * 2.6 + .8 * np.sin(d * .7)) * 1.6) - .02, 0)          # Strands of hair; stubble; the grain of leather
        v += np.where((kind == 5) & (np.sin(self.px * 2.9 + self.py * 4.7) * np.sin(self.px * 5.3 - self.py * 1.9) > .22), -.13, 0) + np.where(kind == 6, .06 * np.sin(self.px * 1.7 + 2 * np.sin(self.py * .9)) * np.sin(self.py * 2.3 + self.px * .4), 0)
        step = np.clip(np.floor(np.clip(v, 0, .999) * 8), 0, 7).astype(int); out = LONG[self.mat, step]; dark = np.zeros((h, w), bool)
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)): dark |= on & (roll(self.part, dx, dy) != self.part) & roll(on, dx, dy) & (roll(z, dx, dy) > z + near)
        gx, gy, gz = x + self.up[..., 0] * 3, y + self.up[..., 2] * 3, d + self.up[..., 1] * 3; camo = np.sin(gx * .75 + 1.3 * np.sin(gz * .5)) + np.sin(gz * .8 + 1.1 * np.sin(gy * .6 + gx * .3)) + .6 * np.sin(gy * .9 - gz * .4); o = self.mat == NAMES.index("olive")
        out = np.where((o & (camo > .75))[..., None], LONG[NAMES.index("sand"), np.clip(step - 2, 0, 7)] * (.74, .78, .66), out); out = np.where((o & (camo < -.8))[..., None], LONG[NAMES.index("fur"), np.clip(step - 1, 0, 7)] * (.72, .74, .72), out)
        dirt = (kind == 1) & (d < 9) & (np.sin(gx * 2.1 + gz * 1.7) + np.sin(gz * 2.9 - gy) > .5); out = np.where(dirt[..., None], out * (.74, .70, .66), out)
        if self.gore:
            q = np.sin(gx * .55 + 1.9 * np.sin(gz * .33 + self.gore)) + np.sin(gz * .62 + 1.4 * np.sin(gy * .5 + gx * .4)) + .5 * np.sin(gx * 2.3 + gz * 1.9); on_ = (kind == 1) & (d > 7) & (d < 31 * self.w / 88); wet = on_ & (q > 1.62); damp = on_ & (q > 1.3) & ~wet; red = LONG[NAMES.index("red"), np.clip(step - 2, 0, 7)]
            out = np.where(wet[..., None], red * (.80, .72, .72), out); out = np.where(damp[..., None], out * .55 + red * (.36, .30, .28), out)
        out = np.where(dark[..., None], LONG[self.mat, np.clip(step - 3, 0, 7)], out); e = np.zeros_like(on)
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)): q = roll(on, dx, dy) & ~on & ~e; out[q] = (roll(LONG[self.mat, 0], dx, dy)[q] * .42 + (6, 5, 8)); e |= q
        a = ga.Art(self.w, self.h); a.rgb, a.on = out.astype(np.uint8), on | e; return a.done(False, 256)
for new, old in (("scrubs", "teal"), ("ginger", "rust"), ("raven", "black"), ("brown", "dark"), ("blond", "yellow"), ("grey", "white"), ("leather", "dark")): RAMPS[new] = RAMPS[old]
RAMPS["socket"] = [(22, 26, 18), (38, 46, 28), (60, 72, 42), (84, 100, 58)]
LIT, SHINE, RIM = .64, .14, .06                 # Matte: little shine on metal, none on skin, hardly any edge of light
BRIGHT = {}
FINE = False                                    # Whether the figures are lit finely: him and those of the road, so far
KIND_OF = {**{k: 1 for k in ("aloha", "shorts", "hibis", "leaf", "petal", "sand", "jeans", "red", "olive", "cloth", "gown", "black", "white", "yellow", "rust")}, **{k: 2 for k in ("gun", "steel", "visor", "glow", "lens", "wire")}, **{k: 3 for k in ("skin", "dark", "ghoul", "teal", "foot", "sandal", "socket")}, **{k: 4 for k in ("hair", "slick", "ginger", "raven", "brown", "blond", "grey", "fur")}, "scrubs": 1, "leather": 6, "jaw": 5, "case": 6}
HALF = VIEW + (0, 0, 1); HALF /= np.linalg.norm(HALF)
def _long(c):
    """Eight shades out of four: a deeper dark, and the light a little warmer than the dark."""
    c = np.array(c, float); q = np.array([np.interp(i, (0, 1.6, 3.4, 5.4, 7), [c[j][k] for j in (0, 0, 1, 2, 3)]) for i in range(8) for k in range(3)]).reshape(8, 3); q[0] = c[0] * (.55, .55, .66); q[1] = c[0] * (.86, .86, .95); return q.clip(0, 255)
NAMES, LONG = [], None
TONE, GREY, LAMPS = (.86, .80, .74, .70), .16, ("glow", "fire", "lens", "visor")      # How much is left of each shade, the lightest last; how far to grey; what shines by itself keeps more
_toned, PROPS = set(), {}                       # PROPS: the colours as they were, for crates, signs and the like
def tone(name):
    """The darker colours that all figures have: the lighter a shade, the more it loses."""
    if name in _toned: return
    _toned.add(name); PROPS[name] = list(RAMPS[name]); q = RAMPS[name] = list(RAMPS[name]); lamp = name in LAMPS
    for i, c in enumerate(q):
        g = GREY * (.3 if lamp else 1); f = TONE[min(i, 3)]; f = 1 - (1 - f) * .35 if lamp else f; y = .3 * c[0] + .59 * c[1] + .11 * c[2]; q[i] = tuple(round(((1 - g) * v + g * y) * f) for v in c)
def materials():
    """Once more whenever there are new ones: charon_salesman.py has some of its own."""
    global NAMES, LONG
    for k in RAMPS: tone(k)
    NAMES = list(RAMPS); LONG = np.array([_long(RAMPS[k]) for k in NAMES] + [np.zeros((8, 3))])
materials()


# ---- Motion ----------------------------------------------------------------------------------------
def mix(a, b, t):
    t = min(max(t, 0), 1); return tuple(x + (y - x) * t for x, y in zip(a, b))
def ease(t): t = min(max(t, 0), 1); return t * t * (3 - 2 * t)
def keys(t, *pts):
    """A value between key points (time, value), eased."""
    for (t0, v0), (t1, v1) in zip(pts, pts[1:]):
        if t <= t1: return v0 + (v1 - v0) * ease((t - t0) / (t1 - t0))
    return pts[-1][1]

class Pose:
    """What an act does to any body at time t, 0 to 1."""
    def __init__(self, act, t):
        self.act, self.t = act, t; w = 2 * math.pi * t; self.w = w
        self.run = act in ("run", "legs"); self.b = self.crouch = self.tilt = self.slide = self.flail = self.hit = self.twist = 0.0; self.breath = 0.0; self.a = None
        if self.run: self.b = 2.0 * abs(math.sin(w + .35)) - .6; self.twist = .26 * math.sin(w)
        elif act == "idle": self.breath = .5 - .5 * math.cos(w); self.b = -.7 + .8 * self.breath
        elif act == "die":                      # Struck, thrown back, the knees go, down, a last bounce
            self.hit = keys(t, (0, 0), (.1, 1), (.4, .4), (1, 0)); self.flail = keys(t, (0, 0), (.16, 1), (.7, .8), (1, .55))
            self.crouch = keys(t, (0, 0), (.22, 1), (.5, 7), (.7, 2), (1, 1)); self.tilt = keys(t, (0, 0), (.15, .22), (.35, .4), (.66, 1.5), (.76, 1.38), (.86, 1.52), (1, 1.52))
            self.slide = keys(t, (0, 0), (.3, 4), (.7, 9), (1, 10)); self.b = -self.crouch
        else: self.a = t; self.b = -1.0

def legs(f, p, cloth, boot, reach=8.5, wide=3.1, thick=2.7, hip=17, kick=8.5):
    """Hips at hip + p.b. Gives nothing back; the pelvis is the caller's."""
    for side in (-1, 1):
        w = p.w + (0 if side < 0 else math.pi); toe = (0, 3.0, -.3)
        if p.run:
            y = reach * math.sin(w) - 1.2; up = kick * max(0, math.cos(w + .55)) ** 1.3 + max(0, 1.5 * math.cos(w))
            down = min(up * .34, 2.6) if math.sin(w) < .5 else -1.2 if up > .5 else 0; toe = (0, 2.8, -down)
        else:
            y, up = side * (-2.2 if p.a is None else -4.5), 0
            if p.act == "die": y += 7 * p.tilt / 1.5 * (1 if side > 0 else .3); up = max(0, 5 * math.sin(p.tilt * 2)) * (1 if side > 0 else .5)
        h = (side * wide * .85, 0, hip + p.b); l = (hip - 1.2) / 2 + .8
        c = f.limb(h, (side * wide, y, 2.2 + up), l, l, (side * .18, 1, .1), thick, cloth)
        f.rod(c, tuple(np.array(c) + toe), 2.15, boot)

def figure(turn, p, lean, w=88, h=96, foot=62):
    k = lean + (.05 if p.run else 0) - .12 * p.hit
    return Figure(w, h, foot, turn, k, p.twist, p.tilt, p.slide)

def lost(f, p, a, b, r, mat):
    """What was in the hand flies off and falls beside the body."""
    t = p.t; z = max(1.5, 26 + 46 * t - 130 * t * t); y = 8 + 16 * min(t, .6); q = 7 * min(t, .62)
    f.rod((9 + 9 * min(t, .6), y - 6 * math.cos(q), z), (9 + 9 * min(t, .6), y + 6 * math.cos(q), z + 4 * math.sin(q) * (z > 2)), r, mat, loose=True)

def weapon(f, p, gun, g, up, rec, act, t):
    """What he has in his hands; g is how far the shot has thrown it back."""
    fl, w = p.flail, p.w
    if fl < .3:
        rise = rec * .35; q = lambda y, z, k=0: (3.8, y + g, z + up + rise * k)
        if f.fine and gun in ("scatter", "gun", True, "rifle", "pistol"):      # With what makes it a gun: butt, breech, barrels, sight
            if gun == "scatter":
                f.rod(q(-4, 23.0), q(2, 24.6, .1), 1.9, "hair", 1.4); f.rod(q(1.5, 25), q(7, 25.4, .4), 1.7, "gun", lift=.06)
                for x in (-.75, .75): f.rod((3.8 + x, 7 + g, 25.9 + up + rise * .4), (3.8 + x, 18 + g, 26.5 + up + rise), 1.0, "gun", lift=.16)
                f.rod(q(9.5, 24.3, .5), q(13.5, 24.6, .75), 1.45, "hair"); f.ball(q(17.6, 27.6, 1), .45, "yellow", lift=.2)
            else:
                f.rod(q(-3, 23.6), q(2, 24.8, .1), 1.6, "gun", 1.2); f.rod(q(1, 25.1), q(9, 25.7, .5), 1.55, "gun", lift=.06); f.rod(q(2.5, 26.9), q(8, 27.2, .5), .5, "steel"); f.rod(q(9, 25.7, .5), q(18, 26.2, 1), .85, "steel"); f.rod(q(16.6, 26.2, 1), q(18.4, 26.3, 1), 1.15, "gun"); f.ball(q(16.8, 27.6, 1), .4, "steel", lift=.2)
                f.rod(q(5.2, 24.2), q(6.6, 19.8), 1.15, "gun"); f.rod(q(9.5, 24.6, .5), q(13, 24.8, .7), 1.2, "hair")
        elif gun == "scatter": f.rod(q(-2, 24.3), q(7, 25.2, .4), 2.3, "dark"); f.rod(q(7, 25.4, .4), q(17, 26, 1), 2.1, "gun", lift=.1); f.rod(q(9.5, 24, .5), q(13, 24.2, .7), 2.0, "dark")
        elif gun == "repeater":
            f.rod(q(-1, 24.8), q(8, 25.4, .4), 3.0, "gun"); f.rod((6, 3 + g, 22 + up), (7.5, 3.5 + g, 18 + up), 2.3, "yellow")
            for k in range(3): a = 2 * math.pi * (k / 3 + 2 * t); f.rod((3.8 + 1.5 * math.cos(a), 8 + g, 25.6 + up + 1.5 * math.sin(a)), (3.8 + 1.5 * math.cos(a), 18.5 + g, 26 + up + rise + 1.5 * math.sin(a)), 1.1, "steel")
        elif gun == "flamer": f.rod(q(-2, 24.5), q(16, 25.4, .8), 1.8, "gun"); f.rod(q(-1, 28), q(7, 28.4, .3), 2.5, "red"); f.ball(q(18, 25.8, 1), 2.2, "gun"); f.ball(q(20, 26.8, 1), 1.4 + .4 * math.sin(w * 3), "fire", lift=.2)
        elif gun == "pump":                                                                    # A bottle of oxygen under his arm, with a nozzle
            f.rod(q(-5, 24), q(6, 25, .4), 3.7, "teal"); f.rod(q(-1, 24.4, .2), q(1, 24.6, .3), 3.9, "white"); f.rod(q(7, 25.2, .4), q(9, 25.4, .5), 2.2, "steel"); f.rod(q(9, 25.4, .5), q(17, 26, 1), 1.2, "steel", 2.2); f.ball(q(8, 28.4, .5), 1.6, "red")
        elif gun == "duck":                                                                    # What he takes for a gun when Lethe has worn off
            f.ball((1.5, 12 + g, 27 + up), 4.2, "yellow"); f.ball((1.5, 15.5 + g, 31.5 + up), 3.0, "yellow"); f.rod((.8, 18.2 + g, 31 + up), (2.2, 18.2 + g, 31 + up), 1.1, "fire"); f.rod((1.5, 9 + g, 28 + up), (1.5, 6.5 + g, 30 + up), 1.8, "yellow", 1.0)
            for x in (.1, 2.9): f.ball((x, 17.4 + g, 32.8 + up), .7, "hair")
        elif gun == "boot": f.rod((1.5, 9 + g, 32 + up), (1.5, 9 + g, 26 + up), 2.6, "hair"); f.rod((1.5, 9 + g, 25.6 + up), (1.5, 16 + g, 25.4 + up), 2.3, "hair", 2.0); f.rod((1.5, 8 + g, 23.4 + up), (1.5, 17 + g, 23.4 + up), 1.5, "rust")
        elif gun == "bedpan":
            for j in range(12): c, u = (2 * math.pi * (j + k) / 12 for k in (0, 1)); f.rod((1 + 6 * math.cos(c), 14 + g + 6 * math.sin(c), 28 + up), (1 + 6 * math.cos(u), 14 + g + 6 * math.sin(u), 28 + up), 1.3, "steel")
            for e in (2, 4.6): [f.rod((1 + e * math.cos(c), 14 + g + e * math.sin(c), 26 + up), (1 + e * math.cos(c + .6), 14 + g + e * math.sin(c + .6), 26 + up), 1.5, "steel", lift=-.2) for c in np.arange(0, 6.3, .6)]
            f.rod((2, 4 + g, 27 + up), (1.4, 8 + g, 28 + up), 1.5, "steel")
        elif gun == "rocket": f.rod((6.4, -10 + g, 33 + up), (5.6, 14 + g, 33 + up + rise), 2.9, "olive"); f.rod((5.6, 14 + g, 33 + up + rise), (5.5, 18 + g, 33 + up + rise), 2.7, "red", 1.0); f.rod((6.4, -11 + g, 33 + up), (6.4, -10 + g, 33 + up), 3.4, "gun")
        else: f.rod((3.8, -1 + g, 24.5 + up), (3.8, 9 + g, 25.5 + up + rise * .5), 2.0, "gun"); f.rod((3.8, 9 + g, 25.5 + up + rise * .5), (3.8, 18 + g, 26 + up + rise), 1.4, "gun", lift=.12); f.rod((3.8, 5 + g, 24 + up), (3.8, 6.5 + g, 19.5 + up), 1.5, "gun")
        if act == "fire" and .1 < t < .75 and gun not in ("duck", "boot", "bedpan"): q = (t - .1) / .65; f.rod((6 + 9 * q, 3 - 2 * q, 27 + 9 * q - 22 * q * q), (7.2 + 9 * q, 3 - 2 * q, 27 + 9 * q - 22 * q * q), .9, "yellow", loose=False)
    else: lost(f, p, 0, 0, 1.7, "gun")

# ---- The survivor ------------------------------------------------------------------------------------
def survivor(turn, act, t, parts="both", gun="rifle", wear=0):
    """wear is what the hits have left of his coat: 0 all of it, 1 torn, 2 none: he fights in the hospital gown."""
    p = Pose(act, t); f = figure(turn, p, .1); b = p.b; fl = p.flail; w = p.w
    rec = keys(t, (0, 0), (.12, 4.2), (.4, 1.6), (1, 0)) if act == "fire" else 0; f.lean -= rec * .018; g = -rec + (.6 * math.sin(w * 2) if p.run else 0) + .4 * p.breath
    if parts != "top":
        legs(f, p, "jeans", "black") if wear < 2 else legs(f, p, "skin", "black", thick=2.3); f.rod((-2, 0, 17 + b), (2, 0, 17 + b), 3.6 if wear < 2 else 3.4, "jeans" if wear < 2 else "gown")
        if parts == "legs": return f.done()
    up = b + .5 * p.breath; sway = (1.8 * math.sin(w * 2 - 1.1) if p.run else .5 * math.sin(w)) + rec * .5; drag = 3.4 if p.run else 0
    coat = "sand" if wear < 2 else "gown"; f.rod((0, 0, 18 + b), (0, .6, 28 + up), 4.6 if wear < 2 else 4.4, coat, 5.4 if wear < 2 else 5.1)
    if wear == 2:
        for x in (-3.4, 0, 3.4): q = 1.6 * math.sin(w * 2 - 1.1 + x * .3) if p.run else .4 * math.sin(w); f.rod((x, -.6, 19 + b), (x * 1.25, -1.4 - q, 11.5 + b), 3.0, "gown", 2.7, lift=-.05); f.rod((x, 1, 19 + b), (x * 1.2, 1.6 - q * .5, 12 + b), 2.8, "gown", 2.5)
    for x in ((-4, 0, 4), (0,), ())[wear]:                                                                        # Coat tails, late by a quarter step
        y = -4 - drag - sway * (1 - .15 * abs(x)); f.rod((x, -2.5, 19 + b), (x * 1.2, y * .75, 14 + b), 2.5, "sand", 2.2, lift=-.1); f.rod((x * 1.2, y * .75, 14 + b), (x * 1.4, y - 1.2, 10 + b + max(sway, 0) + drag * .5), 2.2, "sand", 1.5, lift=-.14)
    f.rod((-4.3, 1.2, 19 + b), (4.3, 1.2, 19 + b), 3.4, "hair" if wear < 2 else "gown"); f.rod((-5.6, .4, 29.5 + up), (5.6, .4, 29.5 + up), 3.2 + .25 * p.breath, coat)
    if wear == 1:                                                                              # Rags where the tails were, and holes: the gown is still under it
        for x in (-4, 4): f.rod((x, -2.5, 19 + b), (x * 1.3, -3.6 - drag * .6 - sway * .6, 15.5 + b), 1.9, "sand", .7, lift=-.1)
        f.rod((-5.6, 1.6, 30 + up), (-1.5, 4.6, 23 + up), 2.6, "gown", 1.8, lift=.12); f.rod((5, 2.6, 22 + b), (2, 4.4, 18 + b), 2.4, "gown", lift=.12)      # Half the front is off
        for q, r in (((-4.8, -1, 21 + b), 2.4), ((4.6, -3.6, 21.5 + b), 2.6), ((6.2, -.6, 30.5 + up), 2.3)): f.ball(q, r, "gown", lift=.14)
        f.ball((-3, 4.6, 26.5 + up), 1.3, "red", lift=.3)
    j = -.7 * math.sin(w * 2 - .9) if p.run else 0                                             # The pack jolts behind the body
    f.rod((0, -5.4, 22 + up + j), (0, -5.6, 28 + up + j), 4, "olive"); f.rod((-5, -6, 31.5 + up + j), (5, -6, 31.5 + up + j), 2.1, "rust")
    R, L = (4.4, 4.6 + g, 24.6 + up), (3, 11.8 + g, 25 + up)
    f.limb((6.6, .4, 29 + up), mix(R, (13, -4, 37 + b), fl), 6.6, 6.4, (1, -.7, -.6), 2.6, coat, 2.2, 1.9, *((), ("skin",), ("skin",))[wear]); f.limb((-6.6, .4, 29 + up), mix(L, (-13, 2, 39 + b), fl), 7.6, 7.6, (-1, .2, -.7), 2.6, "gown" if wear else coat, 2.2, 1.8, *((), ("skin",), ("skin",))[wear])
    f.ball(mix(R, (13, -4, 38 + b), fl), 1.9, "skin"); f.ball(mix(L, (-13, 2, 40 + b), fl), 1.9, "skin")
    weapon(f, p, gun, g, up, rec, act, t)
    n = up - .35 * (2 * abs(math.sin(w - .1)) if p.run else 0) - .5 * rec * .2                       # The head stays calmer than the body
    f.rod((-2.6, 1.6, 32.5 + up), (2.6, 1.6, 32.5 + up), 3.5, "red")
    q = (-2.5, -3, 32 + up)
    for i in range(1, 5):                                                                      # The scarf's end, a wave that runs down it
        a = w * (2 if p.run else 1) - i * 1.05; e = (-2.5 - 1.0 * i - .5 * math.sin(a), -3 - (2.7 if p.run else 1.2) * i, 32 + up - i * (.2 if p.run else 2.0) + (.45 * i) * math.sin(a)); f.rod(q, e, 2.1 - .2 * i, "red", 1.9 - .2 * i); q = e
    y = 1.6 + (2 * p.hit); f.ball((0, y, 37.5 + n), 4.5, "skin"); f.ball((0, y - 1.5, 39 + n), 4.9, "hair"); f.ball((0, y - 3.8, 37 + n), 4.1, "hair"); f.rod((-3.4, y + 2.4, 39.6 + n), (3.4, y + 2.4, 39.6 + n), 1.2, "black")
    for x in (-1.9, 1.9): f.ball((x, y + 3.5, 38.2 + n), 1.5, "glow", lift=.1)
    return f.done()

def torn(turn, act, t, parts="both", gun="rifle"): return survivor(turn, act, t, parts, gun, 1)
def gowned(turn, act, t, parts="both", gun="rifle"): return survivor(turn, act, t, parts, gun, 2)
SURVIVOR = ("survivor", "torn", "gowned")
SELLER = ("seller", "seller1", "seller2")          # The hero since he is a salesman (charon_salesman.py), in his shirt, the torn one and the gown. The recordings keep the survivor
def seller(wear):
    def f(turn, act, t, parts="both", gun="rifle"):
        import charon_salesman
        if act == "guns": t = charon_salesman.GUNS[round(t * len(charon_salesman.GUNS))][0]; gun = None
        return charon_salesman.salesman(turn, act, t, wear, gun, parts)
    return f

def patient(turn, act, t, parts="both", gun="rifle"):
    """The survivor as he wakes up: a hospital gown, bare feet, a bandage round his head. With gun "pole" he
    swings the stand of his drip: act fire, once round from the right to the left."""
    p = Pose(act, t); f = figure(turn, p, .08); b, w, fl = p.b, p.w, p.flail; up = b + .5 * p.breath; pole = gun == "pole"
    s = keys(t, (0, 1.5), (.2, 1.9), (.62, -1.5), (.8, -1.2), (1, 1.2)) if act == "fire" else 1.1 + (.12 * math.sin(w) if p.run else 0)
    if act == "fire": f.twist = keys(t, (0, .3), (.2, .55), (.62, -.6), (1, 0)); f.lean = .14
    if parts != "top":
        legs(f, p, "skin", "skin", thick=2.3); f.rod((-2, 0, 17 + b), (2, 0, 17 + b), 3.4, "gown")
        if parts == "legs": return f.done()
    for x in (-3.4, 0, 3.4):                                                                     # The gown's hem, late
        q = 1.6 * math.sin(w * 2 - 1.1 + x * .3) if p.run else .4 * math.sin(w); f.rod((x, -.6, 19 + b), (x * 1.25, -1.4 - q, 11.5 + b), 3.0, "gown", 2.7, lift=-.05); f.rod((x, 1, 19 + b), (x * 1.2, 1.6 - q * .5, 12 + b), 2.8, "gown", 2.5)
    f.rod((0, 0, 18 + b), (0, .5, 28 + up), 4.4, "gown", 5.1); f.rod((-5.3, .4, 29.2 + up), (5.3, .4, 29.2 + up), 3.0, "gown")
    if pole and act != "die":
        c = (5.5 * math.sin(s), 5 + 5.5 * math.cos(s), 25 + up); R = (c[0] + 1.5 * math.cos(s), c[1] - 1.5 * math.sin(s), c[2]); L = (R[0] - 3.5 * math.sin(s) * -1, R[1] + 3.5 * math.cos(s), R[2] + .6)
    else: k = math.sin(w) if p.run else 0; R, L = (7.4, 3 + 5 * k, 20.5 + up), (-7.4, 3 - 5 * k, 20.5 + up)
    R, L = mix(R, (12, -4, 34 + b), fl), mix(L, (-12, 1, 35 + b), fl)
    R = tuple(f.limb((6.3, .4, 28.6 + up), R, 6.6, 6.6, (1, -.7, -.6), 2.5, "gown", 2.0, 1.7, "skin")); L = tuple(f.limb((-6.3, .4, 28.6 + up), L, 7.4, 7.4, (-1, .2, -.7), 2.5, "gown", 2.0, 1.7, "skin")); f.ball(R, 1.8, "skin"); f.ball(L, 1.8, "skin")
    if pole and fl < .3:
        d = np.array((math.sin(s), math.cos(s), .12)); a = np.array(R) - d * 8; e = np.array(R) + d * 24; f.rod(tuple(a), tuple(e), 1.1, "steel", lift=.1); n = np.array((d[1], -d[0], 0)); f.rod(tuple(e - n * 4), tuple(e + n * 4), 1.1, "steel", lift=.1)
        for x in (-1, 1): f.ball(tuple(a + n * 3.4 * x), 1.4, "black"); f.rod(tuple(a), tuple(a + n * 3.4 * x), 1, "steel")
    n = up - .3 * (2 * abs(math.sin(w - .1)) if p.run else 0); y = 1.4 + 2 * p.hit
    f.rod((0, .6, 30 + up), (0, 1, 33 + up), 2.4, "skin"); f.ball((0, y, 37.3 + n), 4.5, "skin"); f.ball((0, y - 1.5, 38.8 + n), 4.8, "hair"); f.ball((0, y - 3.6, 36.8 + n), 4.0, "hair")
    for i in range(9): a = i * math.pi / 8 - math.pi / 2; f.ball((4.6 * math.sin(a), y - .4 + 4.4 * math.cos(a), 39.6 + n), 1.3, "white", lift=.05)
    f.ball((2.8, y + 3.2, 40 + n), 1.0, "red")
    for x in (-1.8, 1.8): f.ball((x, y + 4.1, 37.4 + n), .8, "black")
    return f.done()

# ---- What the drugs and the X-ray make of them ---------------------------------------------------------
def tail(turn, act, t, n=1):
    """A dog's tail that wags, for whoever has had Lyssa: only the tail, at the height of his belt. n: how many times."""
    p = Pose("idle", t); f = figure(turn, p, 0); k = 4 + 3 * n; q = (0, -3.4, 18)
    for i in range(1, k + 1): a = .75 * math.sin(p.w * 2 - i * .28) * min(1, i / 3); h = min(1.15, .35 + i * .13); e = (q[0] + 2.1 * math.sin(a), q[1] - 2.1 * math.cos(a) * math.cos(h), q[2] + 2.1 * math.sin(h)); f.rod(q, e, 2.3 - .8 * i / k, "fur", 2.3 - .8 * (i + 1) / k, lift=.08 if i < k else .5); q = e
    return f.done()
def bones(turn, act, t, him=False):
    """What the X-ray leaves of anybody. Of him too, and there is a duck in it."""
    p = Pose(act, t); f = figure(turn, p, .1); b, w, fl = p.b, p.w, p.flail; m = "bone"
    legs(f, p, m, m, 8, 3.0, 1.25, 17, 7)
    for x in (-1, 1): f.ball((x * 2.6, 0, 17.4 + b), 2.0, m); f.rod((x * 2.6, 0, 18 + b), (x * 3.4, -1, 20 + b), 1.3, m)                         # The pelvis
    for z in range(6): f.ball((0, -1.6, 19 + 2.1 * z + b), 1.25, m)                                                                       # The spine
    for i, z in enumerate((23.6, 26, 28.4)):                                                                                              # Ribs, open in front
        r = 3.9 + .5 * i
        for x in (-1, 1): f.rod((0, -1.8, z + b), (x * r, .2, z + b), .75, m); f.rod((x * r, .2, z + b), (x * 1.1, 3.4, z - .6 + b), .75, m)
    f.rod((0, 3.5, 23 + b), (0, 3.2, 29 + b), .8, m); f.rod((-5.8, 0, 30 + b), (5.8, 0, 30 + b), 1.0, m)
    q = keys(t, (0, 0), (.4, 1), (1, 0)) if act == "attack" else 0
    for x in (-1, 1): s = x * (math.sin(w) if p.run else 0); H = f.limb((x * 6, 0, 29.6 + b), mix((x * (3 if him else 6.2), 8 + (0 if him else 3 * s) + 4 * q, 23 + b + 5 * q), (x * 13, 0, 37 + b), fl), 7, 7, (x, -.4, -.6), 1.1, m, .9, .8); f.ball(H, 1.5, m)
    if him:
        if fl < .3: f.rod((3.8, 2, 24 + b), (3.8, 20, 25.5 + b), 1.3, "gun", lift=.2)
        f.ball((0, 1.6, 20.6 + b), 2.9, "yellow", lift=.1); f.ball((0, 4.2, 23.4 + b), 2.0, "yellow", lift=.1); f.rod((-.6, 6, 23.2 + b), (.6, 6, 23.2 + b), .8, "fire")
    y = 1.4 + 2 * p.hit; f.rod((0, -.6, 31 + b), (0, .4, 34 + b), 1.1, m); f.ball((0, y, 38.4 + b), 4.5, m, lift=.06); f.rod((-1.6, y + 2.4, 34.8 + b), (1.6, y + 2.4, 34.8 + b), 1.7, m)
    for x in (-1.8, 1.8): f.ball((x, y + 3.6, 38.2 + b), 1.35, "black", lift=-.2)
    f.ball((0, y + 4.3, 36.4 + b), .6, "black"); f.rod((-1.7, y + 3.9, 34.9 + b), (1.7, y + 3.9, 34.9 + b), .5, "black"); return f.done()
def mybones(turn, act, t): return bones(turn, "attack" if act == "fire" else act, t, True)

# ---- He wakes up -------------------------------------------------------------------------------------
# x to the right, y up the screen from the bed's foot, z up from the floor; the mattress is 20 high.
# a and b are the hands and feet on the left and right of the screen as he lies there
WAKE = [  # Time, hip, chest, head, hands a b, feet a b, body turned (0: down the screen, 90: right), face up, head turned, eyes, blanket thrown
    (0,   (0, 17, 24.5), (0, 28, 25), (0, 36.5, 26), (-8.6, 16.5, 23), (8.6, 16.5, 23), (-3, -.4, 23.4), (3, -.4, 23.4), 0, 84, 0, 0, 0),
    (52,  (0, 17, 24.5), (0, 28, 25), (0, 36.5, 26), (-8.6, 16.5, 23), (8.6, 16.5, 23), (-3, -.4, 23.4), (3, -.4, 23.4), 0, 80, 0, 1, 0),
    (74,  (0, 17, 24.5), (0, 28, 25), (-.8, 36.5, 26), (-8.6, 16.5, 23), (8.6, 16.5, 23), (-3, -.4, 23.4), (3, -.4, 23.4), 0, 76, -52, 1, 0),
    (92,  (0, 17, 24.5), (0, 28, 25), (-.8, 36.5, 26), (-8.6, 16.5, 23), (8.6, 16.5, 23), (-3, -.4, 23.4), (3, -.4, 23.4), 0, 76, -52, 1, 0),
    (118, (0, 17, 24.5), (0, 28, 25), (.8, 36.5, 26), (-9, 18, 23), (9, 18, 23), (-3, -.4, 23.4), (3, -.4, 23.4), 0, 76, 52, 1, 0),
    (134, (0, 17, 24.5), (0, 28, 25), (.8, 36.5, 26), (-9.6, 21, 22), (9.6, 21, 22), (-3, -.4, 23.4), (3, -.4, 23.4), 0, 74, 48, 1, 0),
    (164, (0, 16, 24.5), (0, 24.5, 31), (0, 29, 39), (-9.5, 24, 21.5), (9.5, 24, 21.5), (-3, .8, 23), (3, 2.5, 23), 0, 25, 0, 1, .15),
    (178, (0, 16, 24.5), (0, 24.5, 30.6), (0, 29, 38.4), (-9.5, 24, 21.5), (9.5, 24, 21.5), (-3, .8, 23), (3, 2.5, 23), 0, 20, 10, 1, .2),
    (206, (0, 15, 24.5), (0, 16.5, 35.4), (0, 15, 44.4), (-8.5, 11, 24), (8.5, 14, 22), (-3.4, 2, 22.6), (3.4, 3, 22.6), 0, -8, 0, 1, 1),
    (220, (0, 15, 24.5), (0, 16, 35.2), (0, 14.4, 44), (-8, 10, 24), (9, 15, 22), (-3.4, 2, 22.6), (3.4, 3, 22.6), 8, -12, 25, 1, 1),
    (240, (4, 14.5, 24.8), (3, 17, 35.2), (3.4, 16.4, 44.2), (-4, 14, 23), (8.5, 21, 22), (10, 1.5, 25), (13, 3.5, 24), 42, -10, 12, 1, 1),
    (262, (9, 14, 24.3), (8.8, 14.5, 35), (10, 14, 44), (6.5, 6.4, 22), (4.8, 21.5, 22), (17.4, 8.4, 11), (16.6, 13.6, 10), 66, -10, 0, 1, 1),
    (280, (9, 14, 24.3), (10.4, 13.8, 34.6), (13.4, 12.8, 42.6), (15.4, 8.2, 38.6), (4.8, 21.5, 22), (17, 8.4, 9.6), (17.6, 13.6, 10.6), 66, -42, 0, .3, 1),
    (318, (9, 14, 24.3), (10.4, 13.8, 34.2), (13.4, 12.8, 42.0), (15.4, 8.2, 38), (4.8, 21.5, 22), (17.6, 8.4, 10.4), (17, 13.6, 9.6), 66, -46, 0, 0, 1),
    (336, (10, 13.6, 24.2), (12, 13.2, 34.6), (14.6, 12.4, 43.2), (7, 6.4, 22), (6.4, 20.8, 22), (18.4, 8.4, 8.6), (18, 13.4, 8.6), 62, -12, 0, 1, 1),
    (354, (17, 11, 14.4), (18.8, 10.2, 24.6), (21.4, 9, 33), (11.5, 4.6, 22), (15, 17.5, 21.5), (18.6, 7.6, 2.2), (18, 13, 2.2), 55, -26, 0, 1, 1),
    (376, (19, 10, 16.8), (19.4, 9.8, 27.6), (20.2, 9.2, 36.9), (14, 3.6, 21), (22, 17, 22.4), (19, 7.2, 2.2), (18, 12.6, 2.2), 45, -6, 0, 1, 1),
    (388, (21.4, 9.2, 17), (22.6, 8.4, 27.7), (23.8, 7.8, 36.7), (16, 3, 22), (29, 13, 25), (25, 5, 4.6), (18.4, 12.2, 2.2), 38, -8, 0, 1, 1),
    (402, (24, 8, 16.6), (23.4, 8.2, 27.4), (23, 8, 36.8), (16.6, 5, 22), (30.4, 10, 24), (22, 6, 2.2), (23, 11, 4), 25, 0, 0, 1, 1),
    (420, (24, 8, 16.8), (24, 8, 27.8), (24, 7, 37), (17, 5, 20.4), (31, 5, 20.4), (21, 6.4, 2.2), (27, 9.6, 2.2), 12, 0, 0, 1, 1)]
WAKES = WAKE[-1][0] // 4 + 1                    # An image for every fourth picture

def waking(i):
    t = 4 * i; k = next((k for k in range(1, len(WAKE)) if t <= WAKE[k][0]), len(WAKE) - 1); (t0, *A), (t1, *B) = WAKE[k - 1:k + 1]; q = ease((t - t0) / (t1 - t0))
    hip, chest, head, ha, hb, fa, fb = (np.array(mix(a, b, q)) for a, b in zip(A[:7], B[:7])); th, up, look, eyes, gone = (a + (b - a) * q for a, b in zip(A[7:], B[7:]))
    if 22 < t < 30: eyes = 1                    # A first blink
    elif t < 38: eyes = 0
    th, up, look = (math.radians(v) for v in (th, up, look)); Z = np.array((0, 0, 1.)); F = np.array((math.sin(th), -math.cos(th), 0)); S = np.array((math.cos(th), math.sin(th), 0))
    f = Figure(88, 96, 62, 0); flat = min(max((33 - chest[2]) / 8, 0), 1) * (hip[2] > 20)
    def bone(a, c, l, pole):
        """The joint between, and the end that can be reached."""
        d = c - a; n = min(np.linalg.norm(d), 1.99 * l); u = d / np.linalg.norm(d); p = pole - u * pole.dot(u); p /= np.linalg.norm(p); return a + u * n / 2 + p * math.sqrt(l * l - n * n / 4), a + u * n
    r = lambda a, b, *v, **w: f.rod(tuple(a), tuple(b), *v, **w)
    r(hip - 2 * S, hip + 2 * S, 3.4, "gown")
    knees = []
    for s, foot in ((-1, fa), (1, fb)):
        a = hip + 2.6 * s * S; m, e = bone(a, foot, 8.8, .6 * F + Z + .12 * s * S); knees.append(m); u = (e - m) / 8.8; p = .6 * F + Z; toe = p - u * p.dot(u); toe /= np.linalg.norm(toe)
        r(a, m, 2.6, "skin", 2.2); r(m, e, 2.2, "skin", 1.8); r(e, e + 2.7 * toe, 1.9, "skin"); r(a, a + (m - a) * .8, 3.3, "gown", 3.1)      # The gown to the knees
    r(hip + (chest - hip) * .1, chest - (chest - hip) * .1, 4.5, "gown", 5); r(chest - 5.2 * S, chest + 5.2 * S, 3.0, "gown")
    for s, hand in ((-1, ha), (1, hb)):
        a = chest + 6.2 * s * S; m, e = bone(a, hand, 6.5, s * S * (.45 + .55 * flat) - (F + .5 * Z) * (1 - flat)); r(a, m, 2.5, "gown", 2.1); r(m, e, 2.0, "skin", 1.7); f.ball(tuple(e), 1.8, "skin")
    face = math.cos(up) * F + math.sin(up) * Z; crown = -math.sin(up) * F + math.cos(up) * Z; face, side = face * math.cos(look) + S * math.sin(look), S * math.cos(look) - face * math.sin(look)
    at = lambda x, y, z: tuple(head + x * side + y * face + z * crown)
    r(chest, head - 3 * crown, 2.4, "skin"); f.ball(at(0, 0, 0), 4.5, "skin"); f.ball(at(0, -1.5, 1.5), 4.8, "hair"); f.ball(at(0, -3.6, -.5), 4, "hair")
    for j in range(9): a = j * math.pi / 8 - math.pi / 2; f.ball(at(4.6 * math.sin(a), -.4 + 4.4 * math.cos(a), 2.3), 1.3, "white", lift=.05)
    f.ball(at(2.8, 3.2, 2.7), 1, "red")
    for x in (-1.8, 1.8): f.ball(at(x, 4.1, .1), .8, "black") if eyes > .5 else f.rod(at(x - .9, 4.0, -.3), at(x + .9, 4.0, -.3), .45, "dark")
    if gone < 1:                                # The blanket, up to his chest, slides off to the left
        arc = [(-12, 20.6), (-9, 23.5), (-5, 26.6), (0, 28), (5, 26.6), (9, 23.5), (12, 20.6)]
        for j in range(15):
            y = -2 + 1.75 * j * (1 - .5 * gone); q = [(x * (1 - .35 * gone) - 7 * gone, y, 21 + (z - 21) * (1 - .55 * gone)) for x, z in arc]; q = [(x, y, max([z] + [m[2] + 4.5 - .16 * (y - m[1]) ** 2 - .12 * max(0, abs(x - m[0]) - 2) ** 2 for m in knees])) for x, y, z in q]
            for a, b in zip(q, q[1:]): r(a, b, 2, "white" if j > 12 else "gown", lift=0 if j > 12 else -.22)
    return f.done()

# ---- What an explosion throws at the screen ------------------------------------------------------------
FLUNG, TUMBLE = ("boot", "duck", "syringe", "capsule", "bedpan", "head"), 8
def flung(kind, i):
    """One of eight pictures of a thing that turns head over heels, its middle at (22, 22)."""
    a = 2 * math.pi * i / TUMBLE; f = Figure(44, 44, 22, 0); c, s, q, r = math.cos(a), math.sin(a), math.cos(.6), math.sin(.6)
    def at(x, y, z): y, z = y * c - z * s, y * s + z * c; return x * q - z * r, y, x * r + z * q
    rod = lambda a, b, *v, **w: f.rod(at(*a), at(*b), *v, **w); ball = lambda a, *v, **w: f.ball(at(*a), *v, **w)
    if kind == "boot": rod((0, -3, -3), (0, -3, 8), 3.7, "black", 4.2); rod((0, -3, -4), (0, 6, -5), 3.4, "black", 3.0); rod((0, -4.5, -7.4), (0, 6.5, -7.6), 2.6, "rust"); rod((-2.6, -3, 9), (2.6, -3, 9), 2.4, "red"); [rod((-1.8, .8, z), (1.8, .8, z), .8, "bone", lift=.2) for z in (0, 3, 6)]
    elif kind == "duck":
        ball((0, -1, -2), 7, "yellow"); ball((0, -6, 1), 3.4, "yellow"); ball((0, 4.5, 6.5), 4.9, "yellow"); rod((-1.2, 8.8, 6), (1.2, 8.8, 6), 1.7, "fire")
        for x in (-6, 6): rod((x, 0, -1), (x, -4, 0), 2.4, "yellow", 1.4)
        for x in (-2.4, 2.4): ball((x, 7.8, 8.6), 1.1, "black", lift=.3)
    elif kind == "syringe": rod((0, -7, 0), (0, 5, 0), 2.7, "white"); rod((0, -2, 0), (0, 5, 0), 2.8, "glow"); rod((0, 6, 0), (0, 15, 0), .8, "steel"); rod((0, -13, 0), (0, -7, 0), 1.1, "steel"); rod((-3, -13, 0), (3, -13, 0), 1.3, "steel"); rod((-3.6, -7, 0), (3.6, -7, 0), 1.2, "steel")
    elif kind == "capsule": rod((0, -6, 0), (0, 0, 0), 4.6, "red"); rod((0, .6, 0), (0, 6, 0), 4.6, "bone")
    elif kind == "bedpan":
        for j in range(14): t, u = (2 * math.pi * (j + k) / 14 for k in (0, 1)); rod((8 * math.cos(t), 9 * math.sin(t), 2), (8 * math.cos(u), 9 * math.sin(u), 2), 1.6, "steel")
        for e in (2, 5, 7): [rod((e * math.cos(t), e * math.sin(t), -1.5), (e * math.cos(t + .5), e * math.sin(t + .5), -1.5), 1.9, "steel", lift=-.2) for t in np.arange(0, 6.3, .5)]
        rod((0, 10, 2), (0, 15, 2), 2.2, "steel")
    else:
        ball((0, 0, 0), 6.4, "ghoul"); ball((0, -2, 1.6), 6.6, "hair"); rod((-3.4, 1.5, 7), (3.4, 1.5, 7), 2.4, "white"); rod((0, 3.2, 7.6), (0, 3.2, 9), 1, "red"); rod((-1.8, 5.6, -3), (1.8, 5.6, -3), 1.3, "black"); ball((0, -.5, -6.4), 2.4, "red")
        for x in (-2.5, 2.5): ball((x, 5.4, 1), 1.5, "glow", lift=.2)
    return f.done()

# ---- The others --------------------------------------------------------------------------------------
def scrapper(turn, act, t):
    """A raider with a pipe: teal crest, tyre on one shoulder, bare arms. Attack: a swing from over the head."""
    p = Pose(act, t); f = figure(turn, p, .2); b, w, fl = p.b, p.w, p.flail; s = math.sin(w) if p.run else 0
    swing = 1.15 + .22 * s
    if act == "attack": swing = keys(t, (0, 1.1), (.38, 2.75), (.46, 2.8), (.6, -.45), (.72, -.35), (1, 1.1)); f.lean += keys(t, (0, 0), (.42, -.24), (.6, .4), (.75, .3), (1, 0)); f.twist = keys(t, (0, 0), (.42, .5), (.6, -.5), (1, 0))
    legs(f, p, "rust", "black"); f.rod((-4.2, .6, 18.5 + b), (4.2, .6, 18.5 + b), 3.4, "black"); f.rod((0, 0, 18 + b), (0, .6, 28 + b), 4.4, "dark", 5.6 + .3 * p.breath)
    f.rod((3, -3.6, 18 + b), (4 - s, -5.4 - 1.4 * s, 10 + b), 1.8, "red", 1.4)                                                    # A rag at the belt
    f.rod((-6, .4, 29.5 + b), (6, .4, 29.5 + b), 3.2, "dark")
    for a, c in (((-5, 4.4, 30 + b), (4, 4.2, 20 + b)), ((-5, -4.4, 30 + b), (4, -3.8, 20 + b))): f.rod(a, c, 1.4, "black")
    k = b + .8 * p.breath; f.ball((-7.4, .4, 30.5 + k), 4.2, "black", lift=.06)
    for q in ((-12.5, .4, 32), (-9, 4.8, 33), (-9, -4, 33), (-8, .4, 36)): f.rod((-7.4, .4, 30.5 + k), (q[0], q[1], q[2] + k), 1.4, "bone", .8)
    f.ball(f.limb((-7.2, .4, 28 + b), mix((-7.5, 5 - 7 * s, 23 + b + 2 * abs(s)), (-14, 0, 38 + b), fl), 6.4, 6, (-1, -.8, -.4), 2.5, "dark", 2.1, 1.8), 1.9, "black")
    S = (7, .4, 29 + b); H = mix((8.5, .4 + 10 * math.cos(swing), 29 + b + 10 * math.sin(swing)), (14, -3, 38 + b), fl)
    H = tuple(f.limb(S, H, 5.8, 5.6, (1, -.5, -.6), 2.6, "dark", 2.1, 1.9)); f.ball(H, 1.9, "black")
    if fl < .3:
        a = swing - .15 - (.6 if act == "attack" and .5 < t < .75 else 0); e = (H[0] - .6, H[1] + 13 * math.cos(a), H[2] + 13 * math.sin(a)); f.rod((H[0], H[1] - 3 * math.cos(a), H[2] - 3 * math.sin(a)), e, 1.4, "steel"); f.ball(e, 2.3, "steel")
    else: lost(f, p, 0, 0, 1.5, "steel")
    n = b - .4 * (2 * abs(math.sin(w - .1)) if p.run else 0); y = 1.8 + 2 * p.hit
    f.ball((0, y, 37 + n), 4.5, "dark"); f.rod((-2.4, y + 3.2, 37.6 + n), (2.4, y + 3.2, 37.6 + n), 1.3, "black"); f.rod((-1.6, y + 3.2, 34.6 + n), (1.6, y + 3.2, 34.6 + n - (1.2 if act == "attack" else 0)), 1.1, "bone")
    for i in range(8): q = i / 7; d = .9 * math.sin(w * 2 - 2 * q) if p.run else 0; f.rod((0, y + 3.2 - 9.5 * q, 39.5 + 2.6 * math.sin(math.pi * q) + n), (d * q, y + 3.2 - 11.5 * q - (1 if p.run else 0), 43.2 + 3 * math.sin(math.pi * q) + n), 1.5, "teal", 1.0)
    return f.done()

def burner(turn, act, t):
    """A yellow suit, a gas mask, tanks and a flame thrower. Attack: braced, it sweeps from side to side."""
    p = Pose(act, t); f = figure(turn, p, .08); b, w, fl = p.b, p.w, p.flail; g = .5 * math.sin(w * 2) if p.run else 0
    if act == "attack": f.twist = .42 * math.sin(w); g = -1.2 + .5 * math.sin(w * 9); f.lean = .02
    legs(f, p, "yellow", "black", 7, 3.6, 3.2, 17, 6.5); j = b - (.8 * math.sin(w * 2 - .9) if p.run else 0)
    f.rod((0, 0, 18 + b), (0, .4, 28 + b), 5.4, "yellow", 6 + .4 * p.breath); f.rod((-4.6, .8, 20 + b), (4.6, .8, 20 + b), 3.8, "black"); f.rod((-5.8, .4, 29 + b), (5.8, .4, 29 + b), 3.5, "yellow")
    for x in (-3.1, 3.1): f.rod((x, -7.2, 21 + j), (x, -7.2, 32 + j), 3, "red"); f.ball((x, -7.2, 34 + j), 1.8, "steel")
    f.rod((-3, -7.2, 27 + j), (3, -7.2, 27 + j), 3.2, "black", lift=-.05)
    R, L = (5, 5.5 + g, 23.8 + b), (3, 11 + g, 23.8 + b)
    f.ball(f.limb((7, .4, 29 + b), mix(R, (14, -3, 37 + b), fl), 6.8, 6.6, (1, -.7, -.6), 2.9, "yellow", 2.5, 2.1), 2.2, "black"); f.ball(f.limb((-7, .4, 29 + b), mix(L, (-14, 1, 38 + b), fl), 7.8, 7.6, (-1, .2, -.7), 2.9, "yellow", 2.5, 2.1), 2.2, "black")
    if fl < .3: f.rod((4, -2 + g, 23.5 + b), (4, 15 + g, 24 + b), 1.8, "gun"); f.ball((4, 17 + g, 24 + b), 2.4, "gun"); f.ball((4, 19.4 + g, 24.8 + b), 1.2 + .4 * math.sin(w * 5), "fire", lift=.2); f.rod((6, -6, 24 + b), (5.4, 0 + g, 22 + b), 1.0, "gun")
    else: lost(f, p, 0, 0, 1.9, "gun")
    n = b - .3 * (2 * abs(math.sin(w)) if p.run else 0); y = .8 + 2 * p.hit; k = .35 * p.breath
    f.ball((0, y, 37 + n), 5.4, "yellow"); f.ball((0, y + 3.2, 36.4 + n), 3.6, "black"); f.ball((0, y + 6.8, 34.2 + n), 1.9 + k, "gun", lift=.1)
    for x in (-2.1, 2.1): f.ball((x, y + 5.4, 38 + n), 1.5, "fire")
    return f.done()

def employee(turn, act, t, color="red"):
    """One of the makers' own: a white hazmat suit with a hood, a wide visor and the maker's colour, and a
    gun that shoots syringes. Attack: it takes aim, shoots twice, and the gun kicks."""
    p = Pose(act, t); f = figure(turn, p, .06); b, w, fl = p.b, p.w, p.flail; g = .5 * math.sin(w * 2) if p.run else 0
    if act == "attack": k = max(keys(t, (0, 0), (.4, 0), (.44, 1), (.6, 0), (1, 0)), keys(t, (0, 0), (.64, 0), (.68, 1), (.86, 0), (1, 0))); g = -3 * k; f.lean = .05 - .05 * k
    legs(f, p, "white", color, 7.5, 3.4, 3.1, 17, 7); j = b - (.7 * math.sin(w * 2 - .9) if p.run else 0)
    f.rod((0, 0, 18 + b), (0, .4, 28 + b), 5.2, "white", 5.8 + .4 * p.breath); f.rod((-4.4, .8, 19.5 + b), (4.4, .8, 19.5 + b), 3.8, color); f.rod((-5.6, .4, 29 + b), (5.6, .4, 29 + b), 3.4, "white")
    f.rod((-3.6, 3.6, 30 + b), (3.2, 4.6, 21 + b), 1.5, color)                                                                # The maker's stripe
    for z in (20.8, 25.6): [f.ball(((4.9 + .1 * (z - 20)) * math.cos(a), .3 + (4.9 + .1 * (z - 20)) * math.sin(a), z + b), .5, "white", lift=-.35) for a in np.arange(0, 6.3, .2)]      # Where the suit is taped
    f.rod((2.4, 5.0, 26.4 + b), (4.0, 4.4, 26.4 + b), .8, "yellow", lift=.15); f.ball((3.2, 5.6, 26.4 + b), .4, "black")
    f.rod((0, -6.8, 21 + j), (0, -6.8, 30 + j), 3.4, color); f.rod((-3.4, -6.8, 24 + j), (3.4, -6.8, 24 + j), .7, "black"); f.rod((-3.4, -6.8, 28 + j), (3.4, -6.8, 28 + j), .7, "black"); f.ball((0, -6.8, 32.6 + j), 2, "steel"); f.rod((1.6, -7, 32 + j), (3.4, -2, 35 + b), 1.0, "black")    # Air
    R, L = (4.8, 5.2 + g, 25 + b), (2.8, 11.2 + g, 25.4 + b)
    f.ball(f.limb((6.8, .4, 29 + b), mix(R, (14, -3, 37 + b), fl), 6.7, 6.5, (1, -.7, -.6), 2.8, "white", 2.4, 2.1), 2.2, color); f.ball(f.limb((-6.8, .4, 29 + b), mix(L, (-14, 1, 38 + b), fl), 7.7, 7.5, (-1, .2, -.7), 2.8, "white", 2.4, 2.1), 2.2, color)
    if fl < .3: f.rod((4, -1 + g, 25 + b), (4, 11 + g, 25.6 + b), 1.9, "gun"); f.rod((4, 11 + g, 25.6 + b), (4, 17.5 + g, 26 + b), .8, "steel"); f.rod((4, 14.6 + g, 25.8 + b), (4, 15.6 + g, 25.9 + b), 1.3, "gun"); f.rod((4, 3 + g, 28 + b), (4, 7 + g, 28 + b), 1.5, "glow"); f.rod((4, 2 + g, 28 + b), (4, 2.8 + g, 28 + b), 1.6, "steel"); f.rod((4, 7.2 + g, 28 + b), (4, 8 + g, 28 + b), 1.6, "steel"); f.rod((4, 5 + g, 24.4 + b), (4.2, 4 + g, 20.8 + b), 1.0, "black"); f.rod((4, -1 + g, 25 + b), (5.4, -6, 24 + b), .6, "black")
    else: lost(f, p, 0, 0, 1.7, "gun")
    if PART == "head": f = figure(turn, p, .06)
    if PART == "body": f.rod((0, .4, 30 + b), (0, .6, 32 + b), 2.4, "red"); return f.done()
    n = b - .3 * (2 * abs(math.sin(w)) if p.run else 0); y = .8 + 2 * p.hit
    smaller(f, (0, y - .4, 32.4 + n), 1 if PART == "head" else .92); f.ball((0, y, 37.4 + n), 5.3, "white"); f.rod((0, y - 4.6, 33 + n), (0, y - 4.2, 37 + n), 2.6, "white"); f.rod((0, y - 4.4, 39.6 + n), (0, y + 1.8, 42.4 + n), .5, "white", lift=-.3)
    f.rod((-2.9, y + 3.2, 37.7 + n), (2.9, y + 3.2, 37.7 + n), 2.6, "black"); f.rod((-2.6, y + 3.75, 37.8 + n), (2.6, y + 3.75, 37.8 + n), 2.25, "visor"); f.rod((-3.0, y + 5.4, 39.0 + n), (-1.4, y + 5.8, 39.2 + n), .4, "white", lift=.4)
    f.rod((-1.0, y + 4.6, 33.8 + n), (1.0, y + 4.6, 33.8 + n), 1.5, "gun"); [(f.rod((x, y + 4.4, 33.6 + n), (x * 1.5, y + 5.8, 32.8 + n), 1.25, "black"), f.ball((x * 1.55, y + 6.2, 32.7 + n), .85, "steel")) for x in (-1.9, 1.9)]; del f.rod
    return f.done()
def lethe(turn, act, t): return employee(turn, act, t, "red")
def lyssa(turn, act, t): return employee(turn, act, t, "teal")

def smaller(f, neck, k):
    """From here on all is drawn nearer to neck, and as much smaller: heads. Until f.rod is deleted."""
    whole, o = f.rod, np.array(neck, float)
    f.rod = lambda p, q, r, mat, r1=None, lift=0.0, loose=False: whole(tuple(o + (np.array(p) - o) * k), tuple(o + (np.array(q) - o) * k), r * k, mat, None if r1 is None else r1 * k, lift, loose)
def fingers(f, h, way, mat, long=3.0, spread=.9, nail=None):
    """Four of them and a thumb, from the hand at h."""
    h, way = np.array(h, float), np.array(way, float); way /= np.linalg.norm(way) + 1e-9; side = np.cross(way, (0, 0, 1.0)); side /= np.linalg.norm(side) + 1e-9
    for k in (-1.5, -.5, .5, 1.5):
        a = h + side * k * .62 + way * .8; e = a + way * long * (1 - .08 * abs(k)) + side * k * spread * .45 - np.array((0, 0, .5)); f.rod(tuple(a), tuple(e), .62, mat, .48, lift=.05)
        if nail: f.rod(tuple(e), tuple(e + way * 1.2 - np.array((0, 0, .4))), .4, nail, .2, lift=.1)
    f.rod(tuple(h + side * -1.5), tuple(h + side * -2.2 + way * long * .55), .62, mat, .5)
def deadface(f, x, y, z, jaw, back=0, u=0):
    """Of one long dead: cheeks fallen in, eyes that glow deep in their sockets, and a mouth that doesn't close."""
    f.rod((x - 2.6, y + 2.2, z - .6 + u), (x - 1.6, y + 3.4, z - 1.0 + u), 1.05, "ghoul", lift=.1); f.rod((x + 2.6, y + 2.2, z - .6 + u), (x + 1.6, y + 3.4, z - 1.0 + u), 1.05, "ghoul", lift=.1)
    f.rod((x - 1.7, y + 1.6 + back * .15, z - 3.6 + u * .8 - jaw), (x + 1.7, y + 1.6 + back * .15, z - 3.6 + u * .8 - jaw), 1.7, "ghoul"); f.rod((x - 1.2, y + 3.0 + back * .15, z - 2.3 + u * .8 - jaw * .5), (x + 1.2, y + 3.0 + back * .15, z - 2.3 + u * .8 - jaw * .5), .75 + .5 * jaw, "red", lift=-.2)
    for k in (-1.1, -.4, .4, 1.1): f.ball((x + k, y + 3.7 + back * .15, z - 1.75 + u * .8), .36, "bone", lift=.25)
    f.rod((x, y + 3.9, z + .6 + u), (x, y + 4.3, z - .8 + u), .55, "ghoul", .7, lift=.12)
    for k in (-1.75, 1.75): f.ball((x + k, y + 3.15 - back * .25, z + 1.0 + u), 1.5, "socket", lift=-.1); f.ball((x + k, y + 4.15 - back * .25, z + 1.0 + u), 1.08, "glow", lift=.45)
def hand(f, at, to, mat, r=1.35):
    """A fist round what it holds: knuckles and a thumb."""
    f.ball(at, r, mat, lift=.04)
    for k in (-.9, .1, 1.1): f.rod((at[0] + k * .5, at[1] + k, at[2] + .5), (at[0] + k * .5 + to * .9, at[1] + k + .5, at[2] - .7), .62, mat, lift=.03)
def soldier(turn, act, t, mask=False):
    """The army: helmet with a night sight, goggles, a plate carrier with pouches, knee pads, a pack with a radio, a carbine at the
    shoulder. With a mask he is of the gas troop. Attack: he stands still and shoots twice."""
    p = Pose(act, t); f = figure(turn, p, .12); b, w, fl = p.b, p.w, p.flail; g = .5 * math.sin(w * 2) if p.run else 0; up = 4.6 if act == "attack" else 0
    if act == "attack": k = max(keys(t, (0, 0), (.4, 0), (.44, 1), (.6, 0), (1, 0)), keys(t, (0, 0), (.64, 0), (.68, 1), (.86, 0), (1, 0))); g = -2.2 * k; f.lean = .10 - .05 * k
    for side in (-1, 1):                                # Legs with a boot, a shin, a knee pad
        q = w + (0 if side < 0 else math.pi); y, u, toe = side * (-2.6 if p.a is None else -5.2), 0, -.3
        if p.run: y = 8.6 * math.sin(q) - 1.2; u = 7.5 * max(0, math.cos(q + .55)) ** 1.3 + max(0, 1.5 * math.cos(q)); toe = -min(u * .34, 2.6) if math.sin(q) < .5 else 1.2 if u > .5 else 0
        if act == "die": y += 7 * p.tilt / 1.5 * (1 if side > 0 else .3); u = max(0, 5 * math.sin(p.tilt * 2)) * (1 if side > 0 else .5)
        h, c = np.array((side * 2.7, 0, 17.5 + b)), np.array((side * 3.3, y, 3.4 + u)); m = (h + c) / 2; gap = np.linalg.norm(h - c); out = math.sqrt(max(8.6 ** 2 - gap * gap / 4, 0)); m = m + (side * .15 * out, out * .97, .1 * out)
        f.rod(h, m, 3.0, "olive", 2.5); f.rod(m, c, 2.3, "olive", 1.9); f.rod(m + (0, 1.5, .8), m + (0, 1.5, -1.2), 1.75, "gun", lift=-.05); f.rod(m + (0, 0, -.2), m + (0, 0, -.6), 2.5, "black")
        f.rod(c + (0, 0, 1.6), c + (0, 0, -.6), 2.05, "dark", 2.1, lift=-.12); f.rod(c + (0, -.6, -1.4), c + (0, 3.6, -1.5 + toe), 1.75, "dark", 1.5, lift=-.14)
        if side > 0: f.rod(h + (1.9, 0, -2.4), h + (2.1, .5, -5.6), 1.25, "black"); f.rod(h + (2.3, .2, -1.6), h + (2.3, .3, -3), .8, "gun")                                      # The holster
    j = b - (.7 * math.sin(w * 2 - .9) if p.run else 0); f.rod((-3.6, .2, 18.4 + b), (3.6, .2, 18.4 + b), 2.9, "olive"); f.rod((-3.9, .4, 20.2 + b), (3.9, .4, 20.2 + b), 2.75, "black"); f.rod((-1, 3, 20.2 + b), (1, 3, 20.2 + b), .8, "steel")
    f.rod((0, 0, 21 + b), (0, .4, 28.4 + b), 4.0, "olive", 4.7 + .3 * p.breath); f.rod((-5.6, .4, 29.6 + b), (5.6, .4, 29.6 + b), 2.6, "olive")
    f.rod((-2.1, 2.3, 28.6 + b), (-2.1, 2.5, 23.4 + b), 2.5, "sand", lift=-.26); f.rod((2.1, 2.3, 28.6 + b), (2.1, 2.5, 23.4 + b), 2.5, "sand", lift=-.26); f.rod((-2.1, -2, 28.6 + b), (2.1, -2, 24 + b), 3, "sand", lift=-.26)
    for x in (-3.4, -1.1, 1.2, 3.5): f.rod((x, 4.6, 24.4 + b), (x, 4.7, 22.2 + b), 1.05, "sand", lift=-.12); f.rod((x - .5, 5.4, 24.7 + b), (x + .5, 5.4, 24.7 + b), .55, "black")
    f.rod((-3.6, 3.2, 31 + b), (-3.2, 4.6, 26.4 + b), .75, "black"); f.rod((3.6, 3.2, 31 + b), (3.2, 4.6, 26.4 + b), .75, "black"); f.rod((-2.6, 4.9, 27.6 + b), (-2.6, 5, 26 + b), .8, "steel")
    f.rod((-1.9, -6, 22 + j), (-1.9, -5.8, 28.4 + j), 2.9, "olive", lift=-.04); f.rod((1.9, -6, 22 + j), (1.9, -5.8, 28.4 + j), 2.9, "olive", lift=-.04); f.rod((-3.8, -6.2, 31.4 + j), (3.8, -6.2, 31.4 + j), 1.6, "sand", lift=-.2)
    for x in (-2, 2): f.rod((x, -8.3, 29 + j), (x, -8.8, 22.4 + j), .6, "black")
    f.rod((-3.2, -7.6, 24 + j), (-3.2, -7.6, 27 + j), 1.3, "gun"); f.rod((-3.2, -7.6, 28 + j), (-4.4 - .8 * math.sin(w), -9.4, 40 + j), .42, "steel", .3)                                  # Radio
    R, L = (3.6, 3.4 + g, 26 + b + up), (1.8, 10.8 + g, 26.6 + b + up)
    for x, q, away, l in ((1, R, (14, -3, 37 + b), 6.5), (-1, L, (-14, 1, 38 + b), 7.6)):
        H = tuple(f.limb((x * 6.5, .4, 29.4 + b), mix(q, away, fl), l, l - .1, (x, -.6, -.7), 2.35, "olive", 1.95, 1.55)); f.ball((x * 6.7, .4, 30 + b), 2.5, "olive", lift=.03); hand(f, H, -x, "black")
    if fl < .3:
        z = 27.4 + b + up; f.rod((3.7, -4.6 + g, z - .5), (3.6, -1 + g, z), 1.25, "gun", 1.0); f.rod((3.6, -1 + g, z), (3.4, 7.5 + g, z + .3), 1.45, "gun"); f.rod((3.4, 7.5 + g, z + .3), (3.3, 12.5 + g, z + .5), 1.2, "black", lift=.1); f.rod((3.3, 12 + g, z + .5), (3.2, 18.4 + g, z + .8), .62, "steel", lift=-.1); f.ball((3.2, 18.6 + g, z + .8), .95, "gun")
        f.rod((3.5, 4.4 + g, z - 1), (3.6, 5.8 + g, z - 5.2), 1.0, "black", lift=.06); f.rod((3.5, 2 + g, z + 1.9), (3.5, 5.4 + g, z + 2), .85, "black", lift=.1); f.ball((3.5, 5.8 + g, z + 2), .75, "red", lift=.2)
    else: lost(f, p, 0, 0, 1.5, "gun")
    n = b - .3 * (2 * abs(math.sin(w)) if p.run else 0); y = 1.2 + 2 * p.hit
    f.rod((0, .6, 30.6 + b), (0, .8, 33 + b), 1.9, "olive"); f.ball((0, y, 36.4 + n), 3.75, "black" if mask else "skin", lift=.05)
    if mask: f.rod((0, y + 3, 35 + n), (0, y + 5, 34 + n), 1.6, "gun", lift=.12); f.ball((2, y + 3.6, 33.6 + n), 1.5, "steel"); [f.ball((x, y + 3.1, 37 + n), 1.25, "visor", lift=.16) for x in (-1.6, 1.6)]
    else: f.rod((-1.8, y + 2.2, 34.4 + n), (1.8, y + 2.2, 34.4 + n), 1.7, "olive", lift=-.1); f.rod((-2.1, y + 3, 37 + n), (2.1, y + 3, 37 + n), 1.15, "glass" if "glass" in RAMPS else "gun", lift=.16); f.rod((0, y + 3.8, 35.8 + n), (0, y + 3.9, 35.4 + n), .7, "skin")
    f.ball((0, y - .5, 38.8 + n), 4.3, "olive", lift=.02); f.rod((-3.3, y + 1.6, 38.4 + n), (3.3, y + 1.6, 38.4 + n), 1.25, "olive", lift=-.1); f.rod((0, y - 3.6, 36.6 + n), (0, y - 3, 38.4 + n), 2.2, "olive"); f.rod((-3.7, y, 38 + n), (-3.3, y + 1.4, 34 + n), .5, "black"); f.rod((3.7, y, 38 + n), (3.3, y + 1.4, 34 + n), .5, "black")
    f.rod((0, y + 3.4, 40.6 + n), (0, y + 4.4, 41 + n), 1.0, "gun"); f.rod((-1.1, y + 4.6, 41.4 + n), (1.1, y + 4.6, 41.4 + n), .9, "black")
    return f.done()
def soldier2(turn, act, t): return soldier(turn, act, t, True)

def bystander(turn, act, t, lady=False):
    """Somebody who only wanted to go home. Runs with both arms in the air; attack: crouches, the arms over the head."""
    p = Pose(act, t); f = figure(turn, p, .14 if act != "attack" else .3); w, fl = p.w, p.flail; s = math.sin(w) if p.run else 0; low = 6.5 if act == "attack" else 0; b = p.b - low; skin = "skin"
    thighs = []; top, cloth_ = ("red", "cloth") if lady else ("gown", "jeans")
    for side in (-1, 1):
        q = w + (0 if side < 0 else math.pi); y, u, toe = side * -2.2, 0, -.2
        if low: y, u = 1.0, 0
        elif p.run: y = 9.4 * math.sin(q) - 1.2; u = 9 * max(0, math.cos(q + .55)) ** 1.3 + max(0, 1.5 * math.cos(q)); toe = -min(u * .34, 2.6) if math.sin(q) < .5 else 1.2 if u > .5 else 0
        elif act == "die": y += 7 * p.tilt / 1.5 * (1 if side > 0 else .3); u = max(0, 5 * math.sin(p.tilt * 2)) * (1 if side > 0 else .5)
        h, c = np.array((side * 2.3, 0, 17.2 + b)), np.array((side * 2.8, y, 3 + u)); m = (h + c) / 2; gap = np.linalg.norm(h - c); out = math.sqrt(max(8.4 ** 2 - gap * gap / 4, 0)); m = m + (side * .12 * out, out * .98, .1 * out)
        thighs.append((np.array(h), np.array(m))); f.rod(h, m, 2.5, skin if lady else cloth_, 1.9); f.rod(m, c, 1.85, skin if lady else cloth_, 1.3 if lady else 1.6); f.rod(c + (0, -.7, -1.3), c + (0, 3.2, -1.4 + toe), 1.35, "white" if not lady else "black", 1.15); f.rod(c + (0, -.2, -.1), c + (0, 0, -.6), 1.45, "white" if not lady else skin)
    if lady: [f.rod(tuple(h), tuple(h + (m - h) * .72), 2.9, cloth_, 3.3) for h, m in thighs]
    if lady: [f.rod((x * 1.6, 0, 19.4 + b), (x * 2.5, 2.6 * x * s, 12.6 + b), 3.3, cloth_, 3.9) for x in (-1, 0, 1)]; f.rod((-2.6, .2, 20.6 + b), (2.6, .2, 20.6 + b), 2.3, "black")
    else: f.rod((-2.4, .2, 18.6 + b), (2.4, .2, 18.6 + b), 2.9, cloth_); f.rod((-2.6, .2, 20.4 + b), (2.6, .2, 20.4 + b), 2.75, "dark", lift=-.1)
    f.rod((0, 0, 21.4 + b), (0, .4, 28 + b), 3.1 if lady else 3.8, top, 4.0 if lady else 4.7); f.rod((-4.7, .4, 28.9 + b), (4.7, .4, 28.9 + b), 2.2, top)
    if lady: [f.ball((x, 3, 26.4 + b), 1.75, top, lift=.02) for x in (-1.7, 1.7)]; f.rod((-4.4, -1, 30 + b), (3.4, 3.4, 19 + b), .6, "dark"); f.rod((4.4, 1.4, 18.6 + b), (4.6, -1.4, 18.4 + b), 1.9, "dark")
    else: f.rod((0, 4.6, 28.6 + b), (0, 4.4, 21.6 + b), .5, "white"); f.rod((-1.5, 3.4, 30 + b), (1.5, 3.4, 30 + b), .9, "white")
    for x in (-1, 1):
        H = (x * 4.2, 1.6, 41 + b) if low else (x * (9 + 1.4 * math.sin(w * 2 + x)), 2.4 * x * s, 41.4 + b + 1.6 * math.cos(w * 2 + x)); H = tuple(f.limb((x * 5.6, .4, 28.8 + b), mix(H, (x * 14, 0, 36 + b), fl), 7.2, 7.2, (x, -.3, -.2), 1.95, top, 1.6, 1.15, skin)); f.ball(H, 1.3, skin, lift=.05)
        for k in (-1, 0, 1): f.rod(H, (H[0] + k * .95 + x * .3, H[1] + .2, H[2] + 2.1 - .3 * abs(k)), .52, skin, .42, lift=.08)
    n = b - (.3 * (2 * abs(math.sin(w))) if p.run else 0); y = 1.1 + 2 * p.hit; f.rod((0, .6, 29.8 + b), (0, .9, 32.4 + b), 1.55, skin); f.ball((0, y, 36.2 + n), 3.7, skin, lift=.06); f.rod((0, y + 1.2, 34 + n), (0, y + 1.6, 33.6 + n), 2.3, skin); hair = "yellow" if lady else "hair"
    f.ball((0, y - 1.3, 37.6 + n), 3.85, hair); f.ball((0, y - 2.4, 35.8 + n), 3.3, hair); f.rod((-2.4, y + 1.6, 39.2 + n), (2, y + 2, 39 + n), 1.2, hair)
    if lady: q = 1.2 * math.sin(w * 2 - 1) if p.run else 0; f.rod((-2.8, y - .6, 36 + n), (-3 , y - 1, 31.6 + n), 1.3, hair, .9); f.rod((2.8, y - .6, 36 + n), (3, y - 1, 31.6 + n), 1.3, hair, .9); f.rod((0, y - 4, 36.5 + n), (q, y - 6.4 - 1.4 * abs(s), 30.6 + n), 2.1, hair, 1.1)
    for x in (-1.45, 1.45): f.ball((x, y + 3.2, 36.9 + n), .8, "white", lift=.3); f.ball((x, y + 3.9, 36.8 + n), .42, "black"); f.rod((x - .7, y + 3.3, 38.1 + n), (x + .7, y + 3.3, 38.3 + n), .36, "hair")
    f.ball((0, y + 3.5, 34.2 + n), .95, "black", lift=-.1); f.ball((0, y + 4, 35.7 + n), .55, skin, lift=.1); [f.ball((x, y + .2, 36.2 + n), .8, skin) for x in (-3.7, 3.7)]
    return f.done()
def bystander2(turn, act, t): return bystander(turn, act, t, True)

def agent(turn, act, t):
    """A man in black: suit, white shirt, tie, sunglasses, and a pistol that he holds with both hands. He walks upright and
    in no hurry. Attack: he takes aim, shoots twice, and the gun kicks."""
    p = Pose(act, t); f = figure(turn, p, .02); b, w, fl = p.b, p.w, p.flail; g = 0
    if act == "attack": k = max(keys(t, (0, 0), (.4, 0), (.44, 1), (.6, 0), (1, 0)), keys(t, (0, 0), (.64, 0), (.68, 1), (.86, 0), (1, 0))); g = -2.4 * k
    legs(f, p, "black", "black", 7.5, 3.0, 2.6, 17.5, 6); up = 4.5 if act == "attack" else 0; s = math.sin(w * 2 - .8) if p.run else 0
    for x in (-3.4, 0, 3.4): f.rod((x, -.6, 19 + b), (x * 1.2, -1.6 - .8 * s, 14 + b), 2.6, "black", 2.3)                      # The jacket's tails
    f.rod((0, 0, 18.5 + b), (0, .4, 28 + b), 4.3, "black", 5.2); f.rod((-5.8, .4, 29.2 + b), (5.8, .4, 29.2 + b), 3.0, "black")
    f.rod((0, 3.4, 30.4 + b), (0, 4.6, 24 + b), 1.9, "white", 1.0, lift=.05); f.rod((0, 5.2, 30 + b), (0, 5.8, 22.6 + b), .7, "black", .95, lift=.1)
    for x in (-1, 1): f.rod((x * 3.0, 3.4, 30.6 + b), (x * 2.5, 5.2, 27.4 + b), .95, "black", .7, lift=.16); f.rod((x * 2.5, 5.2, 27.4 + b), (x * .5, 5.4, 22.4 + b), .8, "black", .4, lift=.14)      # Lapels; one button; a cloth in the pocket
    f.ball((.3, 5.0, 21.4 + b), .4, "steel", lift=.2); f.rod((2.9, 4.6, 26.4 + b), (4.0, 4.1, 26.6 + b), .45, "white", lift=.2)
    R, L = (1.5, 11 + g, 26 + b + up), (-.4, 10.6 + g, 25.6 + b + up)
    for x, q, away in ((1, R, (14, -3, 37 + b)), (-1, L, (-14, 1, 38 + b))): f.ball(f.limb((x * 6.8, .4, 28.8 + b), mix(q, away, fl), 7.3, 7.1, (x, -.4, -.7), 2.35, "black", 1.95, 1.5), 1.6, "skin", lift=.1)
    if fl < .3:
        f.rod((-.9, 10.4 + g, 26.6 + b + up), (2.0, 10.6 + g, 26.7 + b + up), .6, "white"); [f.rod((-1.5, 11.6 + g + k, 25.4 + b + up + k * .3), (1.9, 11.9 + g + k, 25.6 + b + up + k * .3), .62, "skin", lift=.05) for k in (0, .8, 1.5)]
        f.rod((.6, 11 + g, 27.4 + b + up), (.6, 16.8 + g, 27.8 + b + up), .95, "gun", lift=.1); f.rod((.6, 16.8 + g, 27.8 + b + up), (.6, 17.8 + g, 27.8 + b + up), .55, "steel"); f.ball((.6, 11.6 + g, 28.6 + b + up), .4, "steel", lift=.2)
    else: lost(f, p, 0, 0, 1.3, "gun")
    n = b - .2 * (2 * abs(math.sin(w)) if p.run else 0); y = 1 + 2 * p.hit
    if PART == "head": f = figure(turn, p, .02)
    f.rod((0, .6, 30 + b), (0, .8, 33 + b), 2.0, "red" if PART == "body" else "skin")
    if PART == "body": return f.done()
    smaller(f, (0, y - .6, 33 + n), 1 if PART == "head" else .86); f.ball((0, y, 37.4 + n), 4.35, "skin", lift=.06); f.rod((-1.8, y + 1.6, 34.4 + n), (1.8, y + 1.6, 34.4 + n), 2.2, "skin", lift=.04); f.ball((0, y - 2.6, 39 + n), 4.25, "hair"); f.ball((0, y - 3.6, 36.8 + n), 3.9, "hair"); f.rod((-2.6, y + 1.2, 41.2 + n), (2.8, y + .8, 41.4 + n), 1.2, "hair")
    for x in (-4.2, 4.2): f.ball((x, y - .2, 37 + n), 1.05, "skin")
    for x in (-1.75, 1.75): f.rod((x - .8, y + 4.0, 38.4 + n), (x + .8, y + 4.0, 38.3 + n), 1.05, "visor" if False else "black", lift=-.12); f.rod((x - .9, y + 4.95, 38.9 + n), (x - .2, y + 5.0, 38.9 + n), .32, "white", lift=.3)
    f.rod((-4.2, y + .4, 38.7 + n), (4.2, y + .4, 38.7 + n), .4, "black"); f.rod((0, y + 4.2, 37.8 + n), (0, y + 4.9, 36.4 + n), .55, "skin", .75, lift=.14); f.rod((-1.2, y + 3.9, 34.6 + n), (1.2, y + 3.9, 34.6 + n), .35, "jaw" if "jaw" in RAMPS else "dark", lift=-.2)
    f.rod((4.5, y - .3, 36.4 + n), (3.6, y - 1.8, 32.6 + n), .35, "bone", lift=.2); del f.rod      # What he listens to
    return f.done()
def cook(turn, act, t, lady=False):
    """From the canteen, dead as the rest: a tall hat, an apron that has seen things, and a cleaver, or a ladle. Attack: from
    over the head and down."""
    p = Pose(act, t); f = figure(turn, p, .16); b, w, fl = p.b, p.w, p.flail; s = math.sin(w) if p.run else .2 * math.sin(w); fat = 0 if lady else 1.5
    if p.run: b += .9 * abs(math.sin(w)); p.b = b
    swing = .9 + .25 * s
    if act == "attack": swing = keys(t, (0, .9), (.4, 2.7), (.48, 2.75), (.62, -.5), (.74, -.4), (1, .9)); f.lean += keys(t, (0, 0), (.42, -.2), (.62, .4), (1, 0)); f.twist = keys(t, (0, 0), (.42, .4), (.62, -.4), (1, 0))
    legs(f, p, "gun", "black", 6.8, 3 + fat * .3, 2.6, 16.5, 5); f.rod((-2.6, .3, 17.5 + b), (2.6, .3, 17.5 + b), 3.6 + fat * .6, "gun")
    f.rod((0, 0, 18.5 + b), (0, .4, 27 + b), 4.2 + fat, "white", 4.7 + fat * .7); f.rod((-5.2 - fat * .4, .4, 28.4 + b), (5.2 + fat * .4, .4, 28.4 + b), 2.9, "white")
    k = 1.3 * math.sin(w * 2 - 1) if p.run else 0                                                # The apron, to the knees
    for x in (-3, 0, 3): f.rod((x, 2.6 + fat, 22 + b), (x * 1.25, 3.6 + fat + k, 11 + b), 2.5, "bone", 2.2, lift=.05)
    for q, r in (((-2, 5.6 + fat, 19 + b), 2.1), ((2.2, 5.4 + fat, 15.5 + b), 1.6), ((.6, 5 + fat, 24 + b), 1.7), ((-2.6, 5 + fat + k, 13 + b), 1.1)): f.ball(q, r, "red", lift=.3)
    f.rod((-2.4, 2.4, 30.4 + b), (2.4, 2.4, 30.4 + b), 1.6, "scrubs" if lady else "red", lift=.05); f.rod((0, 4.4, 29.6 + b), (1.6, 5.6 + fat * .6, 26.6 + b), .9, "scrubs" if lady else "red", .5, lift=.1)
    for x in (-1.7, 1.7): [f.ball((x, 4.9 + fat * .9, z + b), .5, "black", lift=.25) for z in (27.4, 25.2)]
    f.rod((-4.4 - fat, .6, 21.6 + b), (4.4 + fat, .6, 21.6 + b), .7, "bone"); f.rod((0, -4.6 - fat, 21.6 + b), (1.6, -5.4 - fat, 18.4 + b), .6, "bone"); f.rod((0, -4.6 - fat, 21.6 + b), (-1.4, -5.4 - fat, 18.8 + b), .6, "bone"); f.gore = 0
    f.ball(f.limb((-5.8 - fat * .4, .4, 27.6 + b), mix((-6.8 - fat, 6 - 4 * s, 21 + b), (-13, 0, 36 + b), fl), 6.8, 6.8, (-1, -.5, -.5), 2.35, "white", 2.0, 1.6), 1.45, "ghoul"); fingers(f, mix((-6.8 - fat, 6 - 4 * s, 21 + b), (-13, 0, 36 + b), fl), (0, 1, -.4), "ghoul", 2.6, 1.0, "bone")
    H = mix((7.4 + fat * .5, .4 + 9.5 * math.cos(swing), 28 + b + 9.5 * math.sin(swing)), (13, -3, 37 + b), fl); H = tuple(f.limb((5.8 + fat * .4, .4, 28 + b), H, 6, 6, (1, -.5, -.6), 2.35, "white", 2.0, 1.6)); f.ball(H, 1.5, "ghoul"); [f.rod((H[0] - 1.1, H[1] + k, H[2] + .6), (H[0] + 1.3, H[1] + k, H[2] + .2), .62, "ghoul", lift=.05) for k in (-.8, 0, .8)]
    if fl < .3:
        a = swing - .1; u = lambda d, e=0: (H[0], H[1] + d * math.cos(a) - e * math.sin(a), H[2] + d * math.sin(a) + e * math.cos(a)); f.rod(u(-1), u(4), 1.2, "hair")
        if lady: f.rod(u(4), u(11), .9, "steel"); f.ball(u(13), 2.7, "steel"); f.ball(u(13, .8), 1.8, "glow", lift=.3)
        else: [f.rod(u(5, e), u(11.5, e), 1.1, "steel", lift=.05) for e in (-3, -1.5, 0)]; f.rod(u(6, -3.6), u(11, -3.6), .9, "red", lift=.1)
    else: lost(f, p, 0, 0, 1.4, "steel")
    if PART == "head": f = figure(turn, p, .16)
    f.rod((0, .6, 29 + b), (0, 1, 32 + b), 2.0, "red" if PART == "body" else "ghoul")
    if PART == "body": return f.done()
    n = b + (.5 * math.sin(w - .8) if p.run else 0); y = 1.8 + (0 if PART == "head" else 1.6 * p.hit); j = .9 * math.sin(w * 2 - 1.4) if p.run else 0
    smaller(f, (0, y - .6, 31.6 + n), 1 if PART == "head" else .9); f.ball((0, y, 36 + n), 4.15 + fat * .25, "ghoul", lift=.06); f.ball((0, y - 2, 36.8 + n), 4.1, "ginger" if lady else "hair"); deadface(f, 0, y, 35.8 + n, .3)
    if lady: f.rod((-1.1, y + 3.6, 33.8 + n), (1.1, y + 3.6, 33.8 + n), .9, "red")
    else: f.rod((-2.2, y + 1.6, 32.6 + n), (2.2, y + 1.6, 32.6 + n), 2.1, "ghoul"); f.rod((0, y + 4.6, 34.8 + n), (-2.8, y + 3.8, 34 + n), 1.0, "black", .6); f.rod((0, y + 4.6, 34.8 + n), (2.8, y + 3.8, 34 + n), 1.0, "black", .6)      # The moustache
    f.rod((-2.6, y - .4, 40 + n), (2.6, y - .4, 40 + n), 2.6, "white"); f.rod((0, y - .6, 41 + n), (j * .5, y - 1, 46 + n), 3.2, "white", 3.6)
    for q in range(5): a = 2 * math.pi * q / 5; f.ball((j + 2.6 * math.cos(a), y - 1.2 + 2.4 * math.sin(a), 48 + n), 2.7, "white")
    [f.rod((3.0 * math.cos(a), y - .6 + 3.0 * math.sin(a), 40.6 + n), (j * .4 + 3.3 * math.cos(a), y - .9 + 3.3 * math.sin(a), 45.4 + n), .55, "white", lift=-.12) for a in np.arange(0, 6.2, .7)]; del f.rod      # Its folds
    return f.done()
def suit(turn, act, t, lady=False):
    """From marketing, and quite alive: a suit, a tie, a smile, and a briefcase. Attack: the briefcase, all the way round."""
    p = Pose(act, t); f = figure(turn, p, .1); b, w, fl = p.b, p.w, p.flail; s = math.sin(w) if p.run else 0; cloth = "gun" if lady else "jeans"
    q = keys(t, (0, 0), (.36, -1), (.6, 1.15), (.75, 1), (1, 0)) if act == "attack" else 0; f.twist = -.75 * q; f.lean += .12 * abs(q)
    if lady: legs(f, p, "skin", "black", 6.6, 2.6, 2.0, 16.5, 6); [f.rod((x, 0, 18.5 + b), (x * 1.2, .5 + .8 * s * x / 3, 11.5 + b), 3.0, cloth, 2.7) for x in (-2.8, 0, 2.8)]
    else: legs(f, p, cloth, "black", 7.5, 3, 2.6, 17, 7)
    f.rod((-2.4, .2, 17.8 + b), (2.4, .2, 17.8 + b), 3.4, cloth); f.rod((0, 0, 18.5 + b), (0, .4, 28 + b), 4.1, cloth, 5.0 - .4 * lady); f.rod((-5.5, .4, 29 + b), (5.5, .4, 29 + b), 3.0 - .3 * lady, cloth)
    f.rod((0, 3.5, 30.2 + b), (0, 4.6, 24 + b), 2.1, "white", 1.0, lift=.05); f.rod((0, 5.2, 29.6 + b), (.5 * s, 5.9, 21.5 + b), .75, "red" if not lady else "yellow", 1.15, lift=.15)
    for x in (-1, 1): f.rod((x * 3.0, 3.2, 30.6 + b), (x * 2.7, 5.0, 27 + b), 1.0, cloth, .7, lift=.16); f.rod((x * 2.7, 5.0, 27 + b), (x * .6, 5.3, 21.6 + b), .8, cloth, .4, lift=.14)
    f.rod((2.8, 4.6, 25.2 + b), (4.0, 4.1, 25.2 + b), .6, "white", lift=.25); f.ball((.2, 5.0, 20.8 + b), .4, "yellow", lift=.2)      # "HELLO, MY NAME IS"
    f.ball(f.limb((-6.4, .4, 28.4 + b), mix((-7, 5 - 5 * s, 20.5 + b + 2 * abs(s)), (-14, 1, 38 + b), fl), 6.8, 6.8, (-1, -.5, -.6), 2.3, cloth, 1.95, 1.5), 1.45, "skin", lift=.1); fingers(f, mix((-7, 5 - 5 * s, 20.5 + b + 2 * abs(s)), (-14, 1, 38 + b), fl), (0, 1, -.7), "skin", 1.9, .5)
    H = mix((7.6 + 2 * abs(q), 3 + 5 * s + 8 * max(q, 0) - 3 * max(-q, 0), 19 + b + 9 * abs(q)), (14, -3, 37 + b), fl); H = tuple(f.limb((6.4, .4, 28.4 + b), H, 7, 7, (1, -.5, -.6), 2.3, cloth, 1.95, 1.5)); f.ball(H, 1.5, "skin", lift=.1); [f.rod((H[0] - 1, H[1] + k, H[2] - .9), (H[0] + 1.2, H[1] + k, H[2] - .9), .6, "skin", lift=.05) for k in (-1.1, -.3, .5, 1.2)]
    if fl < .3:
        d = 5 * abs(q); [f.rod((H[0] + d * .5, H[1] - 4.5 + d, H[2] - e), (H[0] + d * .5, H[1] + 4.5 + d, H[2] - e), 1.55, "leather") for e in np.arange(2.8, 9, .55)]; f.rod((H[0] + d * .5, H[1] - 1.4 + d, H[2] - 1.5), (H[0] + d * .5, H[1] + 1.4 + d, H[2] - 1.5), .5, "black"); [f.ball((H[0] + d * .5 + .5, H[1] + k + d, H[2] - e), .75, "yellow", lift=.15) for k in (-5.4, 5.4) for e in (2.8, 8.8)]; f.rod((H[0] + d * .5 + 1.5, H[1] - 5 + d, H[2] - 5), (H[0] + d * .5 + 1.5, H[1] + 5 + d, H[2] - 5), .3, "leather", lift=-.4); f.ball((H[0] + d * .5 + 1.5, H[1] + d, H[2] - 4), .9, "yellow", lift=.2)
    else: lost(f, p, 0, 0, 2.2, "dark")
    if PART == "head": f = figure(turn, p, .1)
    f.rod((0, .6, 30 + b), (0, .8, 33 + b), 2.0, "red" if PART == "body" else "skin")
    if PART == "body": return f.done()
    n = b - .3 * (2 * abs(math.sin(w)) if p.run else 0); y = 1.2 + 2 * p.hit; smaller(f, (0, y - .6, 33 + n), 1 if PART == "head" else .86); f.ball((0, y, 37.2 + n), 4.35, "skin", lift=.06); f.rod((-1.5, y + 1.5, 34.4 + n), (1.5, y + 1.5, 34.4 + n), 2.1, "skin", lift=.05); hair = "blond" if lady else "hair"
    f.ball((0, y - 2, 39 + n), 4.5, hair); f.ball((0, y - 3.4, 37 + n), 4.0, hair)
    if lady: [f.rod((x, y - 1.5, 38 + n), (x * 1.15, y - 1.8 - .6 * s, 32.5 + n), 2.0, hair, 1.6) for x in (-3.6, 3.6)]
    else: f.rod((-3, y + 1.6, 41 + n), (3, y + .4, 41.6 + n), 1.5, hair)
    for x in (-1.7, 1.7): f.ball((x, y + 3.7, 37.9 + n), .85, "white", lift=.05); f.ball((x, y + 4.2, 37.8 + n), .62, "black"); f.rod((x - .9, y + 3.9, 39.4 + n), (x + .9, y + 3.9, 39.6 + n), .32, "hair" if not lady else "ginger"); lady or f.ball((x * 2.45, y - .2, 37 + n), 1.0, "skin")
    f.rod((0, y + 4.2, 37.4 + n), (0, y + 4.8, 36.2 + n), .5, "skin", .7, lift=.14); f.rod((-1.7, y + 3.7, 35.1 + n), (1.7, y + 3.7, 35.1 + n), .95, "red" if lady else "jaw" if "jaw" in RAMPS else "dark"); f.rod((-1.6, y + 4.2, 35.1 + n), (1.6, y + 4.2, 35.1 + n), .62, "white", lift=.3); del f.rod      # The smile never goes
    return f.done()
def suit2(turn, act, t): return suit(turn, act, t, True)
def director(turn, act, t):
    """The Director: a very large suit, a cigar, and a rubber stamp as big as a bin. Attack: he turns something down."""
    p = Pose(act, t); f = figure(turn, p, .16, 112, 112, 80); w, fl = p.w, p.flail; s = math.sin(w) if p.run else 0; p.b *= 1.3; b = p.b
    q = keys(t, (0, 0), (.4, 1), (.48, 1.05), (.6, -1), (.78, -.92), (1, 0)) if act == "attack" else 0
    if act == "attack": f.lean += -.16 * q if q > 0 else -.3 * q; b -= 3 * max(0, -q); p.b = b; f.twist = .35 * q
    legs(f, p, "jeans", "black", 8.5, 5.4, 4.6, 20, 6); f.rod((-5, 1, 21 + b), (5, 1, 21 + b), 6.6, "jeans"); f.rod((0, 1.5, 22 + b), (0, .8, 34 + b), 10, "jeans", 10.5 + .5 * p.breath); f.rod((-9.5, .5, 38 + b), (9.5, .5, 38 + b), 6, "jeans")
    f.rod((0, 8.6, 38 + b), (0, 11.6, 24 + b), 4.0, "white", 1.6, lift=.05); f.rod((0, 11.6, 37 + b), (.8 * s, 13.4, 20 + b), 1.7, "red", 2.4, lift=.2); f.rod((-6.4, 7.6, 40 + b), (-2, 11, 26 + b), 1.7, "jeans", lift=.12); f.rod((6.4, 7.6, 40 + b), (2, 11, 26 + b), 1.7, "jeans", lift=.12); f.rod((-8, 7.4, 33 + b), (-5.6, 8.6, 33.4 + b), 1.5, "yellow", lift=.2)
    H = (-15, 12 + 6 * s, 24 + b + 2 * abs(s)); H = mix(H, (-11, 1, 62 + b), q) if q > 0 else mix(H, (-9, 22, 17), -q); H = mix(H, (-26, -4, 46 + b), fl); H = tuple(f.limb((-12, .5, 38 + b), H, 13, 12.5, (-1, -.5, -.4), 5.4, "jeans", 4.8, 4.4)); f.ball(H, 4.6, "skin", lift=.05)
    if fl < .3: f.rod((H[0], H[1], H[2] + 7), (H[0], H[1], H[2] - 7), 2.2, "hair"); f.ball((H[0], H[1], H[2] + 9), 3.6, "hair"); f.rod((H[0] - 4.5, H[1], H[2] - 9), (H[0] + 4.5, H[1], H[2] - 9), 4.6, "hair"); f.rod((H[0] - 4.8, H[1], H[2] - 13), (H[0] + 4.8, H[1], H[2] - 13), 4.6, "red")
    G = tuple(f.limb((11, .5, 37 + b), mix((13, 8 - 6 * s, 22 + b), (20, 0, 44 + b), fl), 10, 9.6, (1, -.6, -.4), 4.7, "jeans", 4.1, 3.8)); f.ball(G, 3.9, "skin", lift=.05)
    n = b - .3 * abs(s); f.ball((0, 5, 45.5 + n), 6.6, "skin"); f.rod((-3, 8.6, 41.8 + n), (3, 8.6, 41.8 + n), 3.6, "skin")                               # Two chins
    f.ball((0, 2.4, 48.4 + n), 6.2, "white"); f.ball((0, 1, 45.4 + n), 5.8, "white"); f.ball((0, 5.6, 50 + n), 4.2, "skin", lift=.04)
    for x in (-2.5, 2.5): f.rod((x - 1, 11, 47.6 + n + .3 * abs(x)), (x + 1, 11, 47.6 + n), 1.0, "white", lift=.2); f.ball((x, 11.2, 46 + n), 1.0, "black", lift=.2)
    f.rod((1.4, 11.4, 42.6 + n), (5, 16.4, 43.4 + n), 1.5, "dark"); f.ball((5.4, 17, 43.5 + n), 1.5, "fire", lift=.2)
    return f.done()
def cook2(turn, act, t): return cook(turn, act, t, True)
def inmate(turn, act, t): return staff(turn, act, t, False, hair="white", cloth="gown", style=3)
def ghoul(turn, act, t, cloth="cloth"):
    """Bent and thin; it limps, and its arms hang and reach. Attack: a lunge with both claws."""
    p = Pose(act, t); f = figure(turn, p, .46); b, w, fl = p.b, p.w, p.flail; s = math.sin(w) if p.run else .25 * math.sin(w)
    if p.run: b += .9 * math.sin(w); f.twist = .34 * math.sin(w)                                                             # The limp: one step is lower
    q = keys(t, (0, 0), (.35, -1), (.5, 1.25), (.68, 1), (1, 0)) if act == "attack" else 0; f.lean += .22 * q; b -= 2 * max(0, -q); p.b = b
    legs(f, p, cloth if cloth == "cloth" else "ghoul", "ghoul", 7.2, 2.8, 2.3, 16.5, 5.5); f.rod((-3.6, .5, 17.5 + b), (3.6, .5, 17.5 + b), 3.2, cloth)
    for x in (-3, 2.6): f.rod((x, -2, 16 + b), (x * 1.1, -4 - s * x * .5, 11 + b), 1.6 if cloth == "cloth" else 2.6, cloth, .9 if cloth == "cloth" else 2)
    f.rod((0, 0, 17 + b), (0, .4, 26 + b), 3.6, "ghoul" if cloth == "cloth" else cloth, 4.7 + .3 * p.breath); f.rod((-5, .4, 27.5 + b), (5, .4, 27.5 + b), 2.8, "ghoul")
    for i in range(4): f.ball((0, -4.2, 19 + 2.7 * i + b), 1.2, "bone")
    f.ball((3.4, -3, 25 + b), 1.8, "glow"); f.ball((-3, -3.4, 21.5 + b), 1.4, "glow")
    for x in (-1, 1):
        d = x * s; H = mix((x * (6.4 - 2 * max(q, 0)), 10 + 3.4 * d + 6 * q, 21 + b + 2.4 * d + 9 * max(0, -q)), (x * 13, 0, 36 + b), fl); H = tuple(f.limb((x * 6, .4, 27 + b), H, 7.4, 7.6, (x, -.4, -.5), 2.1, "ghoul", 1.8, 1.6))
        for c in (-1.7, 0, 1.7): f.rod(H, (H[0] + c * (1 + .5 * max(-q, 0)), H[1] + 3.8, H[2] - .8 + max(0, -q) * 2), 1.0, "bone", .6)
    n = b + (.8 * math.sin(w - .8) if p.run else 0); tip = .9 * math.sin(w - .5); y = 3 - 1.5 * p.hit
    f.ball((tip, y, 33 + n), 4.3, "ghoul", lift=.05); jaw = 1.2 + 1.6 * max(q, 0) + .5 * p.breath; f.rod((tip - 1.4, y + 3.4, 31.4 + n), (tip + 1.4, y + 3.4, 31.4 + n - jaw * .4), jaw, "red"); f.rod((tip - 1.4, y + 4.1, 32.2 + n), (tip + 1.4, y + 4.1, 32.2 + n), .8, "bone")
    for x in (-1.8, 1.8): f.ball((tip + x, y + 3.4, 34.4 + n), 1.2, "glow", lift=.25)
    a = w * 2 - 1; f.rod((tip - 2.6, y - 2.5, 35 + n), (tip - 4, y - 7 - math.sin(a), 32.5 + n + math.sin(a)), 1.5, "bone", .8); f.rod((tip + 1.5, y - 3, 35.5 + n), (tip + 2.4, y - 7.5 - math.cos(a), 33 + n), 1.4, "bone", .7)
    return f.done()

PART = None                                     # "body" leaves out the head, "head" all else
def staff(turn, act, t, woman=True, doctor=False, hair="hair", cloth="white", style=0):
    """The hospital's own, long dead: nurses and doctors with grey-green skin, stained clothes and a head
    that hangs to one side. They drag one foot. Attack: a stab with a syringe from over the shoulder."""
    p = Pose(act, t); f = figure(turn, p, .2); b, w, fl = p.b, p.w, p.flail; s = math.sin(w) if p.run else .2 * math.sin(w)
    if p.run: b += .8 * math.sin(w); f.twist = .3 * math.sin(w)
    q = keys(t, (0, 0), (.38, -1), (.55, 1.2), (.7, 1), (1, 0)) if act == "attack" else 0; f.lean += .24 * q; p.b = b
    f.gore = 1 + style + 4 * doctor; ill = style == 3; coat = "white" if doctor else "scrubs" if cloth == "teal" else cloth; cloth = coat if not doctor else cloth; trousers = doctor or not woman and not ill or style == 1; wide = 2.6 if woman else 3.1; big = 0 if woman else .5
    legs(f, p, ("jeans" if doctor else cloth) if trousers else "ghoul", "black" if doctor else "ghoul" if ill else "white", 6.8, wide, 2.2 + big * .6, 16.5, 5)
    f.rod((-2.6, .3, 17.5 + b), (2.6, .3, 17.5 + b), 3.3, "jeans" if doctor else cloth)
    if doctor or not trousers:                                                                     # A coat's tails, or a dress to the knee
        n = 9 if doctor else 11
        for i, x in enumerate((-3.6, -1.9, 0, 1.9, 3.6)): k = 1.4 * math.sin(w * 2 - 1 + x * .3) if p.run else 0; e = n + (1.6, 0, .7, -.5, 1.2)[i]; f.rod((x * .9, -1, 19 + b), (x * 1.3, -2 - k, e + b), 2.3, coat, 1.8); doctor or f.rod((x * .9, 1, 19 + b), (x * 1.25, 1.8 - k * .5, e + b + (0, .9, -.6, 1.1, 0)[i]), 2.2, cloth, 1.8)      # Its hem is torn
    f.rod((0, 0, 18 + b), (0, .4, 27 + b), 3.3 + big, coat, 4.3 + big); f.rod((-4.7 - big, .4, 28.2 + b), (4.7 + big, .4, 28.2 + b), 2.35 + big * .6, coat)
    if woman: [f.ball((x, 2.9, 26 + b), 1.9, coat, lift=.03) for x in (-1.8, 1.8)]
    if not ill: f.rod((-2.6, 2.6, 30 + b), (0, 4.6, 26.6 + b), .8, "white" if coat != "white" else "gown", lift=.12); f.rod((2.6, 2.6, 30 + b), (0, 4.6, 26.6 + b), .8, "white" if coat != "white" else "gown", lift=.12)      # Collar; a badge; a belt
    if not ill and not doctor: f.rod((2.2, 4.7, 25.4 + b), (3.4, 4.2, 25.4 + b), .62, "yellow", lift=.2); [f.ball((3.5 * math.cos(a), 3.4 * math.sin(a), 20.8 + b), .7, "black", lift=.1) for a in np.arange(0, 6.3, .32)]
    if doctor: f.rod((3.0, 4.2, 25.6 + b), (3.0, 4.2, 24 + b), .6, "red", lift=.2); f.rod((3.7, 3.9, 26 + b), (3.7, 3.9, 24.2 + b), .35, "jeans", lift=.3); f.rod((-3.4, 3.4, 20.6 + b), (-1.8, 4.0, 20.4 + b), .5, "white", lift=-.3); f.rod((1.8, 4.0, 20.4 + b), (3.4, 3.4, 20.6 + b), .5, "white", lift=-.3)
    if ill: [f.rod((x, -4.2, z + b), (x * .2, -4.4, z - .4 + b), .4, "white", lift=.2) for x in (-1.6, 1.6) for z in (26, 22.5)]
    f.ball((1.2, 3.3, 22.6 + b), 1.7, "red", lift=-.12)                   # Old blood
    if doctor: f.rod((-2.4, 3.4, 29 + b), (-1, 5, 23.5 + b), .9, "black"); f.rod((2.4, 3.4, 29 + b), (-1, 5, 23.5 + b), .9, "black"); f.ball((-1, 5.4, 23 + b), 1.2, "steel", lift=.2); f.rod((0, 3.6, 28.6 + b), (0, 4.4, 22 + b), 1.0, "teal")
    for x in (-1, 1):
        d = x * s; arm = q if x > 0 else 0
        H = mix((x * 6.6, 8.5 + 3 * d + 7 * max(arm, 0), 22 + b + 2 * d + 13 * max(0, -arm)), (x * 13, 0, 36 + b), fl); H = tuple(f.limb((x * (5.8 + big), .4, 27.6 + b), H, 7, 7.2, (x, -.4, -.5), 1.95 + big * .5, coat, 1.55, 1.15, "white" if doctor else "ghoul")); f.ball(H, 1.35, "ghoul"); way = np.array(H) - np.array((x * (5.8 + big), .4, 27.6 + b)); fingers(f, H, way + (0, 4, 0), "ghoul", 1.6 if x > 0 and not ill else 3.2, 1.2, None if x > 0 and not ill else "bone")
        if x < 0 and not doctor: v = np.array(H) * .55 + np.array((x * 7.4, 2.2, 23 + b)) * .45; f.ball(tuple(v + (0, .6, .9)), .95, "red", lift=.1); f.rod(tuple(v + (0, .2, 1.5)), tuple(v + (0, 1.6, 1.0)), .4, "bone", lift=.2)      # Down to the bone
        if x > 0 and fl < .3 and not ill: a = np.array(H); up = max(0, -q); f.rod(tuple(a + (0, -1.6, -.4)), tuple(a + (0, .6, .4)), .5, "steel"); f.rod((a[0] - 1.1, a[1] - 1.7, a[2] - .4), (a[0] + 1.1, a[1] - 1.7, a[2] - .4), .5, "steel"); f.rod(tuple(a + (0, .8, .5)), tuple(a + (0, 5, .5 + 2 * up)), 1.25, "glow"); f.rod(tuple(a + (0, 5, .5 + 2 * up)), tuple(a + (0, 6, .5 + 2.5 * up)), .9, "white"); f.rod(tuple(a + (0, 6, .5 + 2.5 * up)), tuple(a + (0, 9.6, .5 + 4.2 * up)), .42, "steel", lift=.3)
    if PART == "head": f = figure(turn, p, .2)
    f.rod((0, .6, 29 + b), (0, .9, 31 + b), 1.9, "red" if PART == "body" else "ghoul")
    if PART == "body": return f.done()
    n = b + (.7 * math.sin(w - .8) if p.run else 0); tip = 1.6 + .8 * math.sin(w - .5); y = 2.2 - 1.5 * p.hit; back, u = (2.6, 2.4) if PART == "head" else (0, 0)                      # Alone it looks up, so that the face shows
    f.rod((0, .6, 29 + b), (tip * .5, 1.4, 32 + n), 1.45, "ghoul"); hair = {"rust": "ginger", "black": "raven", "dark": "brown", "white": "grey"}.get(hair, hair); smaller(f, (tip * .5, 1.2, 31.4 + n), 1 if PART == "head" else .88); f.ball((tip, y, 36 + n), 4.05, "ghoul", lift=.06); f.ball((tip, y - 1.4 - back, 37.5 + n - back * .4), 4.6, hair); f.ball((tip, y - 3.2 - back, 35.6 + n), 3.9, hair)
    if woman and style in (0, 2):                                                               # Long hair, in strands
        for x in (-3.4, -1.2, 1.2, 3.4): k = math.sin(w * 2 - 1 + x) if p.run else .3 * math.sin(w + x); f.rod((tip + x, y - 2.8, 36 + n), (tip + x * 1.15 + .5 * k, y - 4.6 - .7 * k, 27.5 + n + abs(x) * .4), 1.8, hair, 1.0)
        for x in (-3.8, 3.8): f.rod((tip + x, y + .6, 37 + n), (tip + x * 1.05, y + 1.6, 30.5 + n), 1.3, hair, .8)
    elif woman: f.ball((tip, y - 5.2, 39.6 + n), 2.4, hair); f.rod((tip, y - 5.6, 39 + n), (tip, y - 8 - (math.sin(w * 2) if p.run else 0), 33 + n), 1.7, hair, .8)            # A tail
    if ill: f.rod((tip - 3.4, y + 1.6, 39.2 + n), (tip + 3.4, y + 1.6, 39.2 + n), 1.5, "white"); f.ball((tip + 2.4, y + 1.8, 40.6 + n), 1.5, "red", lift=.1)      # Bandages
    elif not doctor and style != 1: f.rod((tip - 2.6, y - .6, 42 + n), (tip + 2.6, y - .6, 42 + n), 1.9, "white"); f.rod((tip - .1, y + .9, 42.6 + n), (tip + .1, y + .9, 42.6 + n), 1.0, "red")                # The cap
    deadface(f, tip, y, 36 + n, .3 + 1.5 * max(q, 0), back, u); del f.rod
    return f.done()
def nurse(turn, act, t): return staff(turn, act, t)
def nurse2(turn, act, t): return staff(turn, act, t, hair="rust", cloth="teal", style=1)
def nurse3(turn, act, t): return staff(turn, act, t, hair="black", cloth="gown", style=2)
def nurse4(turn, act, t): return staff(turn, act, t, False, hair="dark", cloth="teal", style=1)
def doctor(turn, act, t): return staff(turn, act, t, True, True, hair="black", style=1)
def doctor2(turn, act, t): return staff(turn, act, t, False, True, hair="hair")

def surgeon(turn, act, t):
    """The Surgeon: the brute in what is left of a surgeon's clothes, with a round saw where a hand was."""
    return brute(turn, act, t, True)
def brute(turn, act, t, doctor=False):
    """The big one: a mutant with one huge arm and an iron jaw. Attack: the arm goes up and comes down on the ground."""
    p = Pose(act, t); f = figure(turn, p, .26, 112, 128 if doctor else 112, 80); w, fl = p.w, p.flail; s = math.sin(w) if p.run else 0; p.b *= 1.4; b = p.b
    q = keys(t, (0, 0), (.4, 1), (.48, 1.05), (.6, -1), (.78, -.92), (1, 0)) if act == "attack" else 0
    if act == "attack": f.lean += -.2 * q if q > 0 else -.34 * q; b -= 3 * max(0, -q); p.b = b; f.twist = .4 * q
    legs(f, p, "rust", "black", 8.5, 5.6, 4.7, 20, 6); f.rod((-6, 1, 21 + b), (6, 1, 21 + b), 6.4, "black"); skin = "white" if doctor else "ghoul"; f.rod((0, 0, 21 + b), (0, .5, 34 + b), 8, skin, 11 + .5 * p.breath); f.rod((-10, .5, 38 + b), (9, .5, 37 + b), 6, skin)
    doctor or f.rod((-9, 9.4, 40 + b), (7, 8.6, 26 + b), 1.8, "hair"); f.rod((-9, -9, 40 + b), (7, -7, 26 + b), 1.8, "teal" if doctor else "hair")
    H = (-15, 13 + 7 * s, 19 + b + 2 * abs(s)); H = mix(H, (-12, -1, 62 + b), q) if q > 0 else mix(H, (-9, 24, 5), -q); H = mix(H, (-26, -4, 46 + b), fl); H = tuple(f.limb((-12, .5, 38 + b), H, 13.5, 13, (-1, -.5, -.4), 7.4, "ghoul", 6.2, 6.8)); f.ball(H, 7, "ghoul", lift=.04)
    v = np.array(H) - np.array((-12, .5, 38 + b)); v /= np.linalg.norm(v)
    for c in () if doctor else (-4, 0, 4): a = np.array(H) + v * 5 + (c, 1, 0); f.rod(a, a + v * 5 + (c * .2, 1.4, 0), 1.9, "bone", .8)
    G = tuple(f.limb((10, .5, 37 + b), mix((13, 9 - 6 * s, 23 + b), (20, 0, 44 + b), fl), 10, 9.6, (1, -.6, -.4), 4.7, "ghoul", 4.1, 3.8)); f.rod((G[0] - 3, G[1], G[2]), (G[0] + 3, G[1], G[2]), 3.5, "steel")
    for i in range(1, 4): f.ball((G[0] + 1.6 * i - 3, G[1] + (1.6 * s * i if p.run else 0), G[2] - 2.6 * i), 1.3, "gun")                         # A broken chain
    for i, (c, r) in enumerate((((-12, -4, 43), 3.4), ((-6, -9, 37), 2.6), ((5, -10, 33), 2.4), ((-18, 0, 35), 2.6), ((8, -5, 41), 2))): f.ball((c[0], c[1], c[2] + b), r * (1 + .14 * math.sin(w * (2 if p.run else 1) + i * 1.7)), "glow", lift=-.05)
    n = b - .3 * abs(s); o = 2.2 if act == "attack" and t > .3 and t < .8 else .5 * p.breath; f.ball((0, 7, 45 + n), 5.6, "ghoul"); f.rod((-2.4, 11.4, 43 + n), (2.4, 11.4, 43 + n), 2, "red"); f.rod((-3, 11, 42 + n - o), (3, 11, 42 + n - o), 2.7, "steel")
    if doctor:
        for x in (-6, -2, 2, 6): f.rod((x, 11.4 - abs(x) * .4, 36 + b), (x * 1.15, 12 - abs(x) * .4, 14 + b), 3.0, "gown" if x != 2 else "red", 2.8)                      # An apron
        f.rod((-7, 7.4, 38 + b), (6, 7.4, 38 + b), 3.2, "gown"); f.rod((-3, 11.6, 42.6 + n - o * .5), (3, 11.6, 42.6 + n - o * .5), 3.1, "teal"); f.ball((0, 6, 48.6 + n), 5.4, "teal"); f.ball((0, 11.5, 50.4 + n), 1.9, "steel", lift=.25)
        a = np.array(H) + v * 9; u = np.cross(v, (1, 0, 0)); u = u / np.linalg.norm(u) * .6 + np.array((.8, 0, 0)); u /= np.linalg.norm(u)      # Askew, so that it shows from all sides
        for i in range(14): q = 2 * math.pi * i / 14 + 2 * w; e = a + (v * math.cos(q) + u * math.sin(q)) * 13; f.rod(tuple(a), tuple(e), 2.0, "steel", 3.0, lift=.04 * (i % 2)); f.rod(tuple(a + (v * math.cos(q) + u * math.sin(q)) * 14.4), tuple(a + (v * math.cos(q + .16) + u * math.sin(q + .16)) * 17.2), 1.3, "red" if i % 5 == 0 else "steel", .5, lift=.12)
        f.gore = 3; f.ball(tuple(a), 3, "gun"); f.ball(tuple(a + (1.6, 0, 1.6)), 1.2, "steel", lift=.2)
        for i in range(6): z = 23 + 2.4 * i + b; f.rod((-1.1, -8.9 - .25 * i, z), (1.1, -8.9 - .25 * i, z + .4), .5, "black"); f.rod((0, -8.8 - .25 * i, z - .8), (0, -8.8 - .25 * i, z + 1.4), .35, "red")      # Sewn up in a hurry
    for x in (-2.4, 2.4): f.ball((x, 11.6, 46.9 + n), 1.4, "fire", lift=.1)
    return f.done()

def hound(turn, act, t):
    """Run: a gallop, the back bends and stretches. Attack: a leap with open jaws."""
    p = Pose(act, t); w = p.w; run, leap = act == "run", act == "attack"; tilt = p.tilt
    f = Figure(80, 72, 46, turn); z = 2.6 * max(0, math.sin(w + .5)) if run else -.4 + .6 * p.breath; bend = math.sin(w) if run else 0; ahead = 0; jaw = .8
    if leap: q = keys(t, (0, -1), (.2, -1), (.5, 1), (.78, .3), (1, -1)); z = 15 * max(0, math.sin(math.pi * min(max((t - .2) / .6, 0), 1))) - 3 * max(0, -q) * (t < .3); bend = -q; jaw = 3 * max(q, 0) + .8
    side = keys(t, (0, 0), (.2, .15), (.6, 1), (1, 1)) if act == "die" else 0; z += keys(t, (0, 0), (.16, 5), (.5, -6), (.62, -5), (.74, -7), (1, -7)) if act == "die" else 0
    l = 1 + .1 * bend * -1; arch = 1.8 * max(bend, 0)
    def P(x, y, h): return (x + side * (h - 6) * .9, y * l, (h - 6) * (1 - side * .8) + 6 + z * (h > 3))
    for x, y, ph in ((-3, 8, 0), (3, 8, .55), (-3.2, -8, math.pi - .5), (3.2, -8, math.pi)):
        front = y > 0
        if run: d = (8.5 if front else 9) * math.sin(w + ph); u = 5.5 * max(0, math.cos(w + ph))
        elif leap: d = (7 if front else -8) * max(-bend, 0) + (-2 if front else 3) * max(bend, 0); u = z * (.9 if t > .22 else 0)
        else: d = (.8 if x > 0 else -.6); u = 0
        if act == "die": d = (5 if front else -5) + 2.5 * math.sin(w * 3 + x) * (1 - t); u = 1
        a, c = P(x, y, 12), P(x * 1.15, y + d, 2 + u); c = (c[0] + side * 7, c[1], max(c[2], 1.6))
        f.limb(a, c, 6, 6.4, (0, -1 if front else 1, .15), 2.5 if not front else 2.2, "fur", 1.7, 1.4); f.rod(c, (c[0], c[1] + 1.8, c[2] - .3), 1.5, "fur")
    f.rod(P(0, -8, 12.5), P(0, 0, 13 + arch), 4, "fur", 4.1); f.rod(P(0, 0, 13 + arch), P(0, 8, 14), 4.1, "fur", 4.9 + .3 * p.breath)
    q = P(0, -11, 14)
    for i in range(1, 5): a = w * (1 if run or leap else 2) - i * .7; e = P((1.6 if not run else .8) * math.sin(a) * i * .6, -11 - 2.2 * i, 14 + (1.0 * i if not run else .3 * i) + 1.5 * math.sin(a)); f.rod(q, e, 1.5 - .15 * i, "fur", 1.4 - .15 * i); q = e
    for i in range(7): y = -9 + 2.9 * i; h = 16.4 + arch * (1 - abs(y) / 10); f.rod(P(0, y, h), P(0, y - 1.4, h + 3), 1.1, "bone", .6)
    for i in range(4): y = -4 + 2.7 * i; [f.rod(P(x * 3.2, y, 15.2 + arch * .6), P(x * 4.0, y + .8, 11.4 + arch * .6), .55, "bone" if i in (1, 2) and x > 0 else "fur", lift=.12) for x in (-1, 1)]
    f.ball(P(3, -4, 14.5 + arch * .5), 2.4, "red"); f.ball(P(-3.4, 1, 14.8 + arch), 1.8, "glow")
    n = -.8 * bend if run else 0; o = 1.6 * p.breath if act == "idle" else 0
    f.rod(P(0, 10, 15), P(0, 12.5, 17.5 + n), 3.2, "fur"); f.rod(P(0, 10.5, 15), P(0, 11, 16), 3.8, "steel"); f.ball(P(0, 14, 18.5 + n), 3.7, "fur", lift=.04); f.rod(P(0, 16, 17.9 + n), P(0, 20.5, 17 + n + jaw * .3), 2.0, "fur", 1.5); f.ball(P(0, 21.6, 17.4 + n + jaw * .3), 1.1, "black")
    f.rod(P(0, 16, 16.6 + n), P(0, 19.6, 15.6 + n - jaw - o * .3), 1.6, "red", 1.1); f.rod(P(-1.2, 19, 16.2 + n), P(1.2, 19, 16.2 + n), .8, "bone")
    for x in (-1, 1): f.rod(P(x * 2.4, 12.6, 21 + n), P(x * 3.4, 10.6 - (1.6 if run else 0), 24 + n), 1.5, "fur", .7); f.ball(P(x * 1.9, 16.6, 20 + n), 1.0, "fire", lift=.1)
    return f.done()

def rat(turn, act, t):
    """They come in packs, out of the sewers. Run: a scurry, the tail whips behind."""
    p = Pose(act, t); w = p.w; run = act != "die"; f = Figure(44, 40, 24, turn); hop = 1.4 * max(0, math.sin(w)) if run else 0; side = keys(t, (0, 0), (.3, .4), (.6, 1), (1, 1)) if not run else 0
    if act == "attack": hop = 7 * max(0, math.sin(math.pi * min(t * 1.6, 1)))
    P = lambda x, y, z: (x + side * z * .5, y, max(1.2, z * (1 - .4 * side) + hop))
    for x, y, h in ((-2, 4, 0), (2, 4, 2.6), (-2.2, -3.6, 3.4), (2.2, -3.6, .8)): d = 2.6 * math.sin(w + h) if run else 0; f.rod(P(x, y, 3), (x * 1.3 + side * 4, y + d, 1), 1.1, "skin", .8)
    f.rod(P(0, -4, 4.2), P(0, 2, 4.4), 3.3, "hair", 2.9); f.rod(P(0, 4, 4.8), P(0, 8.4, 4), 2.4, "hair", 1.1); f.ball(P(0, 9.4, 4), .9, "skin")
    q = P(0, -6.5, 4)
    for i in range(1, 6): e = P(.55 * i * math.sin(w * 1 - i * .9), -6.5 - 2 * i, 3.4 - .3 * i); f.rod(q, e, 1.0, "skin", .8); q = e
    for x in (-1, 1): f.ball(P(x * 2.1, 4, 7), 1.3, "skin"); f.ball(P(x * 1.4, 6.6, 5.6), .9, "glow", lift=.2)
    f.ball(P(0, -2, 7.2), 1.2, "glow")
    return f.done()

def hydra(turn, act, t, heads=3):
    """The Hydra: necks out of a manhole, on the spot. Rise: up they come. Attack: each strikes and spits in
    its turn. Die: they fall over the rim. (0, 0) is the middle of the hole."""
    f = Figure(128, 128, 92, turn); w = 2 * math.pi * t; up = keys(t, (0, .02), (.7, 1.12), (1, 1)) if act == "rise" else 1; fall = keys(t, (0, 0), (.25, .12), (.7, 1), (.82, .9), (1, 1)) if act == "die" else 0
    for n, i in enumerate({3: (-1, 1, 0), 2: (-1, 1), 1: (0,)}[heads]):
        ph = 2.1 * n; q = keys((t - n * .22) % 1, (0, 0), (.16, -.6), (.3, 1), (.42, .8), (.6, 0), (1, 0)) if act == "attack" else 0; k = 1 if i else 1.18; pts = []
        for j in range(15):
            u = j / 14; s = math.sin(w - 3 * u + ph) * (1 - .6 * fall)
            x = i * (3 + 15 * u ** 1.2) + 3.2 * u * s; y = -2 + 3 * math.sin(3.1 * u) * -1.6 + 15 * u * u + 17 * q * u * u + 1.6 * u * s; z = 46 * k * (u - .16 * u ** 4) - 13 * max(q, 0) * u * u
            z = z * up - 7 * (1 - up)
            a = (i * 1.0 if i else .35) ; L = 38 * u * k; z2 = max(2.6, 9 * math.sin(math.pi * min(1, u * 1.7)) if u < .6 else 2.6)          # Fallen: over the rim, flat on the road
            pts.append((x + (L * math.sin(a) - x) * fall, y + (L * math.cos(a) * .9 - y) * fall, z + (z2 - z) * fall))
        for j in range(14):
            if pts[j + 1][2] < -1: continue
            r0, r1 = (5.2 - 2.0 * v / 14 for v in (j, j + 1)); f.rod(pts[j], pts[j + 1], r0, "cloth", r1)
            a = np.array(pts[j + 1]); f.ball(tuple(a + (0, 2.2, -.4)), r1 * .72, "bone", lift=-.12)                                             # The belly
            if j % 2 == 0: f.rod(tuple(a + (0, -r1 * .8, 1)), tuple(a + (0, -r1 - 2.2, 2.6)), 1.1, "bone", .6)
        h = np.array(pts[-1])
        if h[2] < 0: continue
        o = max(q, 0) * 3.4 + (1.6 if act == "rise" and t > .5 else .7) - .4 * fall; H = lambda x, y, z: tuple(h + (x, y, z))
        f.ball(H(0, 1, 1), 4.6, "cloth", lift=.05); f.rod(H(0, 3, 1.4), H(0, 9.5, .4 + o * .25), 3.1, "cloth", 2.0); f.rod(H(0, 3, -1), H(0, 8.2, -1.6 - o), 2.3, "cloth", 1.5)
        if o > 1: f.rod(H(0, 4, -.4), H(0, 8, -.6 - o * .5), 1.5, "glow")
        for x in (-1.5, 1.5): f.rod(H(x, 8.6, -.6 + o * .2), H(x, 8.8, -2.8 + o * .2), .8, "bone", .5); f.ball(H(x * 1.7, 4.6, 3.8), 1.3, "fire" if fall < .5 else "black", lift=.15); f.rod(H(x * 1.8, -1, 3.6), H(x * 3, -6, 6.5), 1.5, "bone", .6)
    return f.done()
def hydra2(turn, act, t): return hydra(turn, act, t, 2)
def hydra1(turn, act, t): return hydra(turn, act, t, 1)

def hole():
    """An open manhole: a rim of iron, bricks inside, and something that glows below."""
    im = np.zeros((26, 36, 4), np.uint8); y, x = np.mgrid[0:26, 0:36] + .5; d = np.hypot((x - 18) / 17, (y - 13) / 12.4); e = np.hypot((x - 18) / 14.2, (y - 13) / 10); i = np.hypot((x - 18) / 14.2, (y - 18) / 10)
    for m, c in ((d <= 1, PROPS["steel"][0]), (d <= .95, PROPS["steel"][1]), ((d <= .95) & (y > 13), PROPS["steel"][2]), (e <= 1, PROPS["gun"][0]), ((e <= 1) & (i > 1), PROPS["hair"][1]), ((e <= 1) & (i > 1) & ((y.astype(int) % 3 == 0) | (x.astype(int) % 6 == 0)), PROPS["hair"][0]), ((e <= 1) & (i < .6), PROPS["olive"][0]), ((e <= .96) & (i < .35), PROPS["glow"][0])): im[m] = (*c, 255)
    return Image.fromarray(im, "RGBA")
def lid(k=0):
    """Its cover, in five steps from flat to on edge."""
    h = max(3, round(20 * math.cos(k * math.pi / 9))); im = np.zeros((h + 3, 30, 4), np.uint8); y, x = np.mgrid[0:h + 3, 0:30] + .5; d = np.hypot((x - 15) / 15, (y - h / 2) / (h / 2)); q = np.hypot((x - 15) / 15, (y - 3 - h / 2) / (h / 2))
    im[q <= 1] = (18, 14, 18, 255); im[d <= 1] = (*PROPS["steel"][1], 255); im[d <= .86] = (*PROPS["gun"][2], 255)
    v = ((y - h / 2) * 20 / h).astype(int); m = d <= .78; im[m & ((x.astype(int) % 4 == 0) ^ (v % 4 == 0))] = (*PROPS["gun"][1], 255); im[(d <= 1) & (d > .86) & (y < h / 2)] = (*PROPS["steel"][2], 255); im[(d < .16)] = (18, 14, 18, 255)
    return Image.fromarray(im, "RGBA")

# The companies whose drugs ended the world. All are invented, with names from Greek; a mark is drawn
# with #, and + is a second colour.
FONT = {k: v.split() for k, v in {
    "D": "##. #.# #.# #.# ##.", "F": "### #.. ##. #.. #..", "W": "#.# #.# ### ### #.#", "J": "..# ..# ..# #.# .#.", "Z": "### ..# .#. #.. ###", "Q": ".#. #.# #.# .#. ..#", " ": "... ... ... ... ...",
    " ": "... ... ... ... ...", "I": "### .#. .#. .#. ###",
    "A": ".#. #.# ### #.# #.#", "E": "### #.. ##. #.. ###", "K": "#.# #.# ##. #.# #.#", "B": "##. #.# ##. #.# ##.", "M": "#.# ### ### #.# #.#", "U": "#.# #.# #.# #.# ###", "C": ".## #.. #.. #.. .##", "G": ".## #.. #.# #.# .##", "O": "### #.# #.# #.# ###", "V": "#.# #.# #.# #.# .#.", "H": "#.# #.# ### #.# #.#", "L": "#.. #.. #.. #.. ###",
    "N": "##. #.# #.# #.# #.#", "P": "##. #.# ##. #.. #..", "R": "##. #.# ##. #.# #.#", "S": ".## #.. .#. ..# ##.",
    "T": "### .#. .#. .#. .#.", "X": "#.# #.# .#. #.# #.#", "Y": "#.# #.# .#. .#. .#."}.items()}
MAKERS = {
    "fuel":   ("ATE", "bone", "fire",     "....#.... ...##.... ..####.#. ..######. .###+###. .##+++##. ..#+++#.. ...###..."),            # Ruin: a fire
    "toxic":  ("KER", "black", "black",   "..#####.. .#######. .#..#..#. .#..#..#. .###.###. ..#####.. ..#.#.#.."),                    # Violent death: a skull
    "rust":   ("ARA", "bone", "sand",     "...###... .##...##. #...+...# #..+++..# #...+...# .##...##. ...###..."),                    # A curse: an eye
    "crate":  ("LETHE", "red",  "bone",     "...####++++... ..#####+++++.. .######++++++. .######++++++. ..#####+++++.. ...####++++..."),   # A capsule
    "crate2": ("LYSSA", "teal", "bone",     "#...##...# ##.####.## .########. .##.##.##. .########. ..##++##.. ...#++#... ....##....")}     # A mad dog

def stamp(a, x, y, rows, ink, ink2, bend=lambda dx: 0, wear=0.0):
    """Paint of a stencil, its middle at x: a little darker to the right, and worn off here and there."""
    rng = np.random.default_rng(len(rows[0]) + y); w = len(rows[0])
    for j, r in enumerate(rows):
        for i, c in enumerate(r):
            px = x - w // 2 + i; py = y + j + bend(px - x)
            if c != "." and rng.random() >= wear: a.rgb[py, px] = PROPS[ink2 if c == "+" else ink][(1 if ink != "black" else 0) + (px - x < 5) if ink != "bone" else 2 + (px - x < 5)]
def write(a, x, y, word, ink, bend=lambda dx: 0, wear=0.0):
    w = 4 * len(word) - 1
    for k, c in enumerate(word): cx = x - w // 2 + 4 * k + 1; stamp(a, cx, y + bend(cx - x), FONT[c], ink, ink, wear=wear)

def solid(kind):
    """Things that stand about, at the same slant, each with its maker's mark and name."""
    a = ga.Art(32, 40)
    name, ink, ink2, mark = MAKERS[kind]; mark = mark.split()
    if kind.startswith("crate"):
        for x in range(4, 28):
            for y in range(8, 36):
                top = y < 24; edge = x in (4, 5, 26, 27) or y in (8, 9, 22, 23, 24, 25, 34, 35); plank = (x - 4) % 6 == 0
                a.rgb[y, x] = PROPS["sand" if edge else "hair"][(2 if edge else 3 - plank) if top else (1 if edge else 2 - plank)]; a.on[y, x] = True
        for y in range(26, 34):                                                                 # A pale board for the name
            for x in range(5, 27): a.rgb[y, x] = PROPS["bone"][2 if y > 26 else 3]
        stamp(a, 16, 12 if len(mark) > 6 else 13, mark, ink, ink2); write(a, 16, 28, name, ink if ink != "teal" else "black")
    else:
        m = {"fuel": "red", "toxic": "yellow", "rust": "rust"}[kind]; r = 9.5
        for z in range(19, -1, -1):
            cy = 13 + z; u = (a.x - 16) / r; v = (a.y - cy) / (r * SI); d = u * u + v * v <= 1
            band = z in (6, 7, 13, 14); lit = np.clip(.5 - .42 * u - .32 * (u > .55) - (.16 if band else 0) + (np.random.default_rng(z).random(a.x.shape) - .5) * .1, 0, .99); a.rgb[d] = np.array(PROPS[m], np.uint8)[(lit * 4).astype(int)][d]; a.on |= d
        u = (a.x - 16) / r; v = (a.y - 13) / (r * SI); d = u * u + v * v; a.rgb[d <= 1] = PROPS[m][3 if kind != "rust" else 2]; a.rgb[d <= .72] = PROPS[m][1]; a.rgb[(d <= .72) & (v > -.45)] = PROPS[m][2]
        a.dots([(12, 10), (13, 10), (20, 15)], "black", 0)
        bend = lambda dx: round(r * SI * (math.sqrt(max(0, 1 - (dx / r) ** 2)) - 1)); wear = 0
        stamp(a, 16, 22 if len(mark) > 7 else 23, mark, ink, ink2, bend, wear); write(a, 16, 32, name, ink, bend, wear)
    return a.done()


WHO = {"suit": suit, "suit2": suit2, "director": director, "cook": cook, "cook2": cook2, "agent": agent, "soldier": soldier, "soldier2": soldier2, "bystander": bystander, "bystander2": bystander2, "survivor": survivor, "torn": torn, "gowned": gowned, "patient": patient, "inmate": inmate, "surgeon": surgeon, "nurse": nurse, "nurse2": nurse2, "nurse3": nurse3, "nurse4": nurse4, "doctor": doctor, "doctor2": doctor2, "scrapper": scrapper, "burner": burner, "lethe": lethe, "lyssa": lyssa, "ghoul": ghoul, "hound": hound, "brute": brute, "rat": rat, "hydra": hydra, "hydra2": hydra2, "hydra1": hydra1}
FOOT = {**{k: 62 for k in ("nurse", "nurse2", "nurse3", "nurse4", "doctor", "doctor2")}, "suit": 62, "suit2": 62, "director": 80, "cook": 62, "cook2": 62, "agent": 62, "soldier": 62, "soldier2": 62, "bystander": 62, "bystander2": 62, "survivor": 62, "torn": 62, "gowned": 62, "patient": 62, "inmate": 62, "surgeon": 80, "scrapper": 62, "burner": 62, "lethe": 62, "lyssa": 62, "ghoul": 62, "hound": 46, "brute": 80, "rat": 24, "hydra": 92, "hydra2": 92, "hydra1": 92}
WHO.update({"bones": bones, "mybones": mybones, **{f"tail{n}": (lambda n: lambda turn, act, t: tail(turn, act, t, n))(n) for n in (1, 2, 3)}}); FOOT.update({k: 62 for k in ("bones", "mybones", "tail1", "tail2", "tail3")})
WIDE = {"director": 112, "surgeon": 112, "hound": 80, "brute": 112, "rat": 44, "hydra": 128, "hydra2": 128, "hydra1": 128}                             # And 88 for all others
ACTS = {"idle": (8, 110), "run": (12, 45), "attack": (12, 55), "die": (14, 65)}      # Frames, and milliseconds each
def part(n, which):
    def f(turn, act, t):
        global PART
        PART = which
        try: return WHO[n](turn, act, t)
        finally: PART = None
    return f
STAFF = ("nurse", "nurse2", "nurse3", "nurse4", "doctor", "doctor2", "inmate", "agent", "lethe", "lyssa", "cook", "cook2", "suit", "suit2")
PARTS = {n + q: part(n, w) for n in STAFF for q, w in (("-", "body"), ("+", "head"))}; FOOT.update({n: 62 for n in PARTS})
WHO.update({n: seller(i) for i, n in enumerate(SELLER)}); FOOT.update({n: 66 for n in SELLER}); WIDE.update({n: 100 for n in SELLER})
def big(n): return n in ("brute", "surgeon", "director") or n.startswith("hydra")
def acts(n): return {**ACTS, "fire": (6, 40), "guns": (18, 144)} if n.startswith(SURVIVOR + SELLER) else {**ACTS, "fire": (8, 45)} if n.startswith("patient") else {**ACTS, "rise": (12, 55)} if n == "hydra" else ACTS

STAFFED = ("nurse", "nurse2", "nurse3", "nurse4", "doctor", "doctor2", "inmate", "cook", "cook2", "agent", "suit", "suit2", "lethe", "lyssa", "hound", "surgeon", "director")
ROAD = ("soldier", "soldier2", "scrapper", "burner", "ghoul", "bystander", "bystander2")     # Those of level 2
_kept = {}
def frame(n, turn, act, i, parts="both"):
    turn %= 8; whole = n.startswith(SELLER); d = turn if turn < 5 or whole else 8 - turn; key = (n, d, act, i, parts)          # What the salesman has on one side is never on the other
    if act == "waking": key not in _kept and _kept.__setitem__(key, waking(i))
    if key not in _kept:
        global FINE
        FINE = n.rstrip("+-") in ROAD + STAFFED or whole or n.startswith(SELLER); c = acts(n)[act][0]; t = i / (c - 1) if act in ("die", "rise") else i / c; who, _, gun = n.partition(":")     # survivor:scatter has another gun
        _kept[key] = WHO[who](d, act, t, parts, gun or "rifle") if who in (*SURVIVOR, *SELLER, "patient") else (WHO.get(n) or PARTS[n])(d, act, t)
    p = _kept[key]; return p if turn < 5 or whole else p.transpose(Image.FLIP_LEFT_RIGHT)

def gif(path, ims, ms, zoom):
    ims = [i.resize((i.width * zoom, i.height * zoom), Image.NEAREST) for i in ims]
    pal = Image.new("RGB", (ims[0].width, ims[0].height * min(4, len(ims))))
    for k in range(min(4, len(ims))): pal.paste(ims[k * len(ims) // min(4, len(ims))], (0, k * ims[0].height))
    pal = pal.quantize(255, dither=Image.Dither.NONE); q = [i.quantize(palette=pal, dither=Image.Dither.NONE) for i in ims]
    q[0].save(path, save_all=True, append_images=q[1:], duration=ms, loop=0)

def show(n):
    """All acts of one character: a row each, five directions."""
    a = acts(n); w, h = (112, 100) if n == "brute" or n.startswith("hydra") else (72, 66); T = 40; out = []
    for tick in range(72):
        im = Image.new("RGBA", (5 * w, len(a) * h), (58, 56, 62, 255)); ms = tick * T
        for r, (act, (c, d)) in enumerate(a.items()):
            if act == "attack" and n in SURVIVOR: act = "run"
            i = ms // d % c if act != "die" else min(ms % (72 * T // 2) // d, c - 1)
            for t in range(5):
                if n in SURVIVOR and list(a)[r] == "attack":                                # Runs one way, shoots another
                    ps = (frame(n, t, "run", ms // 45 % 12, "legs"), frame(n, t + 2, "fire", ms // 40 % 6, "top"))
                else: ps = (frame(n, t, act, i),)
                for p in ps: im.alpha_composite(p, (t * w + (w - p.width) // 2, max(0, r * h + h - 14 - FOOT[n]))) if h * r + h - 14 - FOOT[n] >= 0 else im.alpha_composite(p.crop((0, FOOT[n] + 14 - h, p.width, p.height)), (t * w + (w - p.width) // 2, 0))
        out.append(im.convert("RGB"))
    return out, T

if __name__ == "__main__":
    import multiprocessing as mp
    out = sys.argv[1]; os.makedirs(out, exist_ok=True)
    def one(n):
        ims, ms = show(n); gif(f"{out}/{n}.gif", ims, ms, 3 if n != "brute" else 2)
        a = acts(n); b = 0; cut = 0; c = 0
        im = Image.new("RGB", (14 * (96 if big(n) else 60), len(a) * (96 if big(n) else 76)), (58, 56, 62))
        for r, (act, (k, _)) in enumerate(a.items()):
            if n in SURVIVOR and act == "attack": continue
            for i in range(k):
                for d in range(5):
                    p = frame(n, d, act, i); x0, y0, x1, y1 = p.getchannel("A").getbbox(); b += (x1 - x0 + 15) // 16 * 8 * (y1 - y0); c += 1; cut += x0 == 0 or y0 == 0 or x1 == p.width or y1 == p.height
                p = frame(n, 2 if act != "die" else 3, act, i); W, H = (96, 96) if big(n) else (60, 76); im.paste(p.convert("RGB"), (i * W + (W - p.width) // 2, r * H + H - 20 - FOOT[n]), p)
        im.resize((im.width * 2, im.height * 2), Image.NEAREST).save(f"{out}/{n}_strip.png"); print(f"{n}: {c} frames, {b // 1024} KB of textures" + (f", {cut} cut off" if cut else ""))
    ps = [mp.Process(target=one, args=(n,)) for n in WHO]
    for p in ps: p.start()
    for p in ps: p.join()
