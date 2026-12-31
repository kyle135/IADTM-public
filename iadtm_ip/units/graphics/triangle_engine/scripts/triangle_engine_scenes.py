#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Scenes to judge the triangle engine by: writes their lists, has the model draw them, and puts Greek's sprites in front.

    triangle_engine_scenes.py <model> <out directory> [scene ...]       pill, lift, corridor, affine (the corridor, bent as on a PS1)

Each gives <scene>.gif, 640 x 480, and <scene>.png, eight pictures of it at half the size. A real program would work the corners out
in whole numbers on the SH-2; here NumPy does. Cameras look along +z, y is up; colours are 0 to 255, and 128 leaves a texture as it is.
"""
import math, os, subprocess, sys
ART = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../consoles/greek/sw/charon/art"); sys.path.insert(0, ART); os.environ.update(LEVEL="charon_hospital", HI="2")
import numpy as np
from PIL import Image
import charon_people as gp, charon_hospital as gh
W, H, NEAR, F = 320, 240, .5, 260                     # The picture, the nearest depth, and dots across at depth 1
TEXTURE, ADD, BOTH, FRONT, HOLES = 1, 2, 4, 8, 16
ink = lambda m, i=1: tuple(int(v) for v in gh.ink(m, i))

class Texture:
    """All textures of a scene, with one palette."""
    def __init__(self): self.data, self.pal = bytearray(), [(0, 0, 0)]
    def add(self, a):
        h, w = a.shape[:2]; at = len(self.data); assert w & w - 1 == 0 and h & h - 1 == 0; u, inv = np.unique(a.reshape(-1, 3), axis=0, return_inverse=True)
        place = [self.pal.index(c) if c in self.pal[1:] else self.pal.append(c) or len(self.pal) - 1 for c in map(tuple, u.tolist())]; assert len(self.pal) <= 256
        self.data += np.array(place, np.uint8)[inv.reshape(-1)].tobytes(); return at, h.bit_length() - 1 << 4 | w.bit_length() - 1

class List:
    wide = 2000                                       # Where shapes are cut, in dots from the middle; with the middle at 160 only up to 1,887 fit
    def __init__(self, tex, back): self.tex, self.back, self.known, self.tris, self.mid, self.level = tex, back, {}, [], W / 2, H / 2; self.look((0, 0, 0))
    def look(self, eye, yaw=0.0, pitch=0.0):
        a, b, c, d = math.cos(yaw), math.sin(yaw), math.cos(pitch), math.sin(pitch); self.eye = np.array(eye, float); self.m = np.array([[1, 0, 0], [0, c, -d], [0, d, c]]) @ np.array([[a, 0, -b], [0, 1, 0], [b, 0, a]])
    def poly(self, points, colors, uv=None, image=None, flags=0):
        """A flat shape of 3 corners or more, clockwise as seen; what is nearer than NEAR or more than `wide` dots away from the middle is cut off."""
        p = np.c_[(np.asarray(points, float) - self.eye) @ self.m.T, np.broadcast_to(colors, (len(points), 3)), np.zeros((len(points), 2)) if uv is None else uv]; out = []
        for side in ((0, 0, 1, -NEAR), (F, 0, self.wide, 0), (-F, 0, self.wide, 0), (0, F, self.wide, 0), (0, -F, self.wide, 0)):
            e = p[:, :3] @ side[:3] + side[3]; out = list(p) if (e >= 0).all() else []
            if not out:
                for a, b, k, m in zip(p, np.roll(p, -1, 0), e, np.roll(e, -1)):
                    if k >= 0: out.append(a)
                    if (k >= 0) != (m >= 0): out.append(a + (b - a) * k / (k - m))
                if len(out) < 3: return
            p = np.array(out)
        q = p; x, y = self.mid + F * q[:, 0] / q[:, 2], self.level - F * q[:, 1] / q[:, 2]
        if x.max() < 0 or x.min() > W or y.max() < 0 or y.min() > H: return
        n = [self.known.setdefault(c, len(self.known)) for c in (tuple(int(v) for v in np.rint((X * 16, Y * 16, 65535 * NEAR / c[2], *np.clip(c[3:6], 0, 255), c[6] * 16, c[7] * 16))) for X, Y, c in zip(x, y, q))]      # Each corner once
        self.tris += [(n[0], n[i], n[i + 1], flags | (TEXTURE if image else 0), *(image or (0, 0))) for i in range(1, len(q) - 1)]
    def at(self, p): x, y, z = self.m @ (np.array(p, float) - self.eye); return self.mid + F * x / z, self.level - F * y / z
    def box(self, x0, x1, y0, y1, z0, z1, c, flags=0):
        """What is seen of a box from its front, right and above."""
        c = np.array(c, float); q = lambda p, v: self.poly(p, np.minimum(c * v, 255), flags=flags | BOTH)
        q([(x0, y1, z0), (x1, y1, z0), (x1, y0, z0), (x0, y0, z0)], 1); q([(x1, y1, z0), (x1, y1, z1), (x1, y0, z1), (x1, y0, z0)], .6); q([(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)], 1.35)
    def words(self):
        pal = [r << 16 | g << 8 | b for r, g, b in self.tex.pal] + [0] * (256 - len(self.tex.pal)); back = [int(r) << 16 | int(g) << 8 | int(b) for r, g, b in self.back]
        return b"".join((np.array([0x33495254, len(self.known), len(self.tris), len(self.tex.data), *pal, *back], "<u4").tobytes(), np.array(list(self.known), "<i4").tobytes(), np.array(self.tris, "<u4").tobytes(), bytes(self.tex.data)))

def shades(*stops): at, c = zip(*stops); return np.stack([np.interp(np.arange(H), at, [q[i] for q in c]) for i in range(3)], 1)
def turn(p, a, b, c=0.0):
    """Points turned about x, then z, then y."""
    p = np.asarray(p, float); x = lambda t: np.array([[1, 0, 0], [0, math.cos(t), -math.sin(t)], [0, math.sin(t), math.cos(t)]]); z = lambda t: np.array([[math.cos(t), -math.sin(t), 0], [math.sin(t), math.cos(t), 0], [0, 0, 1]]); y = lambda t: np.array([[math.cos(t), 0, math.sin(t)], [0, 1, 0], [-math.sin(t), 0, math.cos(t)]])
    return p @ x(a).T @ z(b).T @ y(c).T
SUN = np.array((-.5, .7, -.55)); SUN = SUN / np.linalg.norm(SUN)
def pill(l, at, size, angles, image=None, ends=((190, 40, 36), (226, 214, 186)), around=16, rings=4, bright=1.0, flags=0):
    """Two half balls and what is between them, along y."""
    prof = [(math.sin(t), 1.15 + math.cos(t)) for t in np.linspace(0, math.pi / 2, rings + 1)] + [(1, 0)]; prof += [(r, -y) for r, y in prof[-2::-1]]; n, P, N = len(prof), [], []
    for i in range(around + 1):
        t = 2 * math.pi * i / around
        for r, y in prof: P.append((r * math.cos(t), y, r * math.sin(t))); N.append((r * math.cos(t), math.copysign(max(0, abs(y) - 1.15), y), r * math.sin(t)))
    P = turn(P, *angles) * size + at; N = turn(N, *angles); d = N @ SUN; half = SUN + np.array((0, 0, -1)); half = half / np.linalg.norm(half); s = np.clip(N @ half, 0, 1) ** 18; far = np.array([y for _, y in prof] * (around + 1))
    for i in range(around):
        for k in range(n - 1):
            q = [i * n + k, (i + 1) * n + k, (i + 1) * n + k + 1, i * n + k + 1]; q = q[1:] if k == 0 else q[:3] if k == n - 2 else q
            c = np.array([(np.array((128, 128, 128)) if image else np.array(ends[0 if k < n // 2 else 1])) * bright * (.42 + .75 * max(0, d[j])) + 110 * s[j] * bright for j in q]); u = [(256 * (j // n) / around, 32 - 27.8 * far[j] / 2.15 * 1.1) for j in q]
            l.poly(P[q], c, u, image, flags)
def label():
    a = np.zeros((64, 256, 3), np.uint8); a[:32], a[32:] = ink("red", 2), ink("bone", 2); a[30:34] = ink("bone", 1); gh.letters(a, 20, 14, "LYSSA", ink("bone", 3), 2); gh.letters(a, 148, 14, "LYSSA", ink("bone", 3), 2); gh.letters(a, 14, 40, "BITE THE DAY", ink("red", 1), 1); gh.letters(a, 142, 40, "BITE THE DAY", ink("red", 1), 1); return a

AWAY = 0                                              # He turns his back to us
def person(who, turn_, act, i, x, y): p = gp.frame(who, turn_, act, i); return p, 2 * x - p.width // 2, 2 * (y - gp.FOOT[who.split(":")[0]])
def scene_pill(t, n):
    """A large pill tumbles behind him, and small ones go round him: behind him, then in front."""
    tex = scene_pill.tex = getattr(scene_pill, "tex", None) or Texture(); im = scene_pill.im = getattr(scene_pill, "im", None) or tex.add(label()); l = List(tex, shades((0, (8, 6, 16)), (150, (40, 14, 34)), (185, (96, 30, 36)), (186, (22, 18, 26)), (240, (10, 9, 14)))); a = 2 * math.pi * t / n
    pill(l, (0, .55, 9), 1.45, (.35 * math.sin(a), a + .6, .4 + a), im)
    for i in range(6):
        b = a + math.pi * i / 3; z = 6.2 + 1.7 * math.sin(b); c = (((200, 48, 40), (226, 214, 186)), ((44, 150, 140), (226, 214, 186)), ((226, 170, 50), (60, 60, 70)))[i % 3]
        pill(l, (2.35 * math.cos(b), -1.35 + .15 * math.sin(2 * b), z), .2, (2 * a + i, 3 * a + i, a), None, c, 8, 2, flags=FRONT if z < 6.2 else 0)
    return l, [person("survivor", 4, "idle", t // 5 % 8, 160, 208)]

def windows(g, dark, lit):
    a = np.zeros((64, 64, 3), np.uint8); a[:] = dark
    for y in range(3, 64, 8):
        for x in range(3, 64, 8): a[y:y + 4, x:x + 4] = lit[int(g.integers(0, len(lit)))] if g.random() < .28 else tuple(v * 6 // 10 for v in dark)
    return a
def city():
    """What stands outside, once: (x, z, width, depth, height, which walls, on fire)."""
    g = np.random.default_rng(5); out = []
    for i in range(-5, 6):
        for k in range(8): out.append((i * 5.2 + g.uniform(-.8, .8), 9 + k * 6.4 + g.uniform(-1, 1), g.uniform(2.2, 3.8), g.uniform(2.2, 3.8), g.uniform(2.5, 6) + 3.4 * (g.random() < .25) + .5 * k, int(g.integers(0, 3)), g.random() < .3))
    return out
def scene_lift(t, n):
    """A small glass lift on the front of the hospital, from floor two to floor three as in level 1. Its open side is to the wall, where each floor has a door; he goes in there. The city burns beyond the corner."""
    me = scene_lift
    if not hasattr(me, "tex"):
        me.tex, g = Texture(), np.random.default_rng(2); fire = [ink("fire", 1), ink("fire", 2), ink("fire", 3)]; me.walls = [me.tex.add(windows(g, c, fire)) for c in ((58, 44, 52), (72, 50, 48), (46, 42, 58))]; me.city = city()
        s = np.zeros((64, 64, 3), np.uint8); s[:] = (38, 28, 34); s[:, 28:36] = (58, 44, 46); s[28:36] = (58, 44, 46); s[::8, 31:33] = ink("fire", 1); s[31:33, ::8] = ink("fire", 1); me.street = me.tex.add(s); me.front, me.side, me.sign, *me.floor = (me.tex.add(q) for q in hospital())
    part = lambda a, b: min(1, max(0, (t - a) / (b - a)))
    f = part(18, 118); f = f * f * (3 - 2 * f); up = 4.1 + 3.5 * f; yaw = .30 - .10 * f; g = np.random.default_rng(100 + t // 2); l = List(me.tex, shades((0, (12, 8, 16)), (60, (44, 14, 24)), (110, (128, 38, 22)), (150, (226, 112, 38)), (240, (120, 40, 24)))); l.mid, l.level = 118, 44; l.look((5 * math.sin(-yaw), up + 2.1, 5 - 5 * math.cos(yaw)), yaw)     # Round the lift, from above; the lens is moved down, not tilted, so what is upright stays upright
    dim = lambda z, c: np.array(c) * max(.28, 1 - z / 75) + np.array((70, 22, 8)) * min(1, z / 60)             # Far away is smoke
    for z in range(-10, 60, 14):
        for x in range(-42, 42, 14): l.poly([(x, 0, z + 14), (x + 14, 0, z + 14), (x + 14, 0, z), (x, 0, z)], [dim(z + 14, (120, 120, 120))] * 2 + [dim(z, (120, 120, 120))] * 2, [(0, 0), (128, 0), (128, 128), (0, 128)], me.street)
    for x, z, w, d, h, k, burns in me.city:
        if x - w / 2 < 1.5 and z - d / 2 < 16: continue                                                        # The hospital stands there
        x0, x1, z0, z1 = x - w / 2, x + w / 2, z - d / 2, z + d / 2; im = me.walls[k]; v = 8 * round(h * 1.6)
        for q, c, m in (([(x0, h, z0), (x1, h, z0), (x1, 0, z0), (x0, 0, z0)], 118, w), ([(x0, h, z1), (x0, h, z0), (x0, 0, z0), (x0, 0, z1)], 78, d), ([(x1, h, z0), (x1, h, z1), (x1, 0, z1), (x1, 0, z0)], 150, d)):
            low = dim(z, (c * 1.5, c * 1.05, c * .8)); high = dim(z, (c, c, c)); u = 8 * max(1, round(m * 1.6)); l.poly(q, [high, high, low, low], [(0, 0), (u, 0), (u, v), (0, v)], im)
        l.poly([(x0, h, z1), (x1, h, z1), (x1, h, z0), (x0, h, z0)], dim(z, (44, 34, 40)))
        if burns:
            for i in range(3):
                p = x0 + w * (i + .5) / 3; e = g.uniform(.7, 1.9); s = g.uniform(-.25, .25); z_ = z0 + d * .5
                l.poly([(p + s, h + e, z_), (p + w * .28, h, z_), (p - w * .28, h, z_)], [(60, 10, 0), (255, 150, 40), (255, 150, 40)], flags=ADD | BOTH)
            for e in (-3, 3): l.poly([(x, h + 4.6, z0), (x + e, h, z0), (x, h, z0)], [(0, 0, 0), (0, 0, 0), (84, 28, 5)], flags=ADD | BOTH)          # Its glow, above the roof
    wx, wz, tall = .95, 5.5, 10.5                                                                             # The hospital's corner; its floors are 3.5 high
    for k in range(3):
        a, b = 3.5 * k, 3.5 * k + 3.5; c = [np.array((128, 126, 128)) * v + np.array((30, 8, 0)) * (2 - k) / 2 for v in (1, .66)]
        l.poly([(wx - 10.5, b, wz), (wx, b, wz), (wx, a, wz), (wx - 10.5, a, wz)], c[0], [(0, 0), (192, 0), (192, 64), (0, 64)], me.front)
        l.poly([(wx, b, wz), (wx, b, wz + 10.5), (wx, a, wz + 10.5), (wx, a, wz)], [c[1], c[1] * .7, c[1] * .7, c[1]], [(0, 0), (192, 0), (192, 64), (0, 64)], me.side)
        if k == 1: l.poly([(-2.3, b + .47, wz - .03), (-.70, b + .47, wz - .03), (-.70, b + .07, wz - .03), (-2.3, b + .07, wz - .03)], (150, 150, 150) if t % 50 not in (7, 8, 12) else (70, 70, 70), [(0, 0), (128, 0), (128, 32), (0, 32)], me.sign)
        l.poly([(-1.08, a + 1.75, wz - .02), (-.70, a + 1.75, wz - .02), (-.70, a + 1.37, wz - .02), (-1.08, a + 1.37, wz - .02)], c[0], [(0, 0), (32, 0), (32, 32), (0, 32)], me.floor[k])
        y, o = a + .6, (0, 1 - part(2, 14), part(120, 132) - part(154, 166))[k]; face = lambda x0, x1, y0, y1, z, q, flags=0: l.poly([(x0, y1, z), (x1, y1, z), (x1, y0, z), (x0, y0, z)], q, flags=flags | BOTH)      # Its door, and how far it is open
        face(-.36, .36, y - .02, y + .98, wz - .02, (54, 62, 68)); face(-.29, .29, y, y + .9, wz - .03, [(120, 92, 50), (120, 92, 50), (250, 214, 140), (250, 214, 140)]); w = .285 * (1 - o); inside = FRONT if k == 2 and t > 152 else 0
        for q0, q1 in ((-.29, -.29 + w), (.29 - w, .29)):
            if w > .01: face(q0, q1, y, y + .9, wz - .04, [ink("teal", 2)] * 2 + [ink("teal", 1)] * 2, inside)
        if w > .1: [face(x - .03, x + .03, y + .5, y + .76, wz - .045, (206, 196, 140), inside) for x in (-.29 + w * .55, .29 - w * .55)]
        face(-.10, .10, y + .92, y + .96, wz - .03, (90, 230, 120) if o > 0 else (200, 50, 40))
    l.poly([(wx - 10.5, tall, wz + 10.5), (wx, tall, wz + 10.5), (wx, tall, wz), (wx - 10.5, tall, wz)], (52, 50, 56))
    steel, light, x0, x1, z0, z1 = np.array(ink("steel", 0)) * 1.25, np.array(ink("steel", 1)), -.50, .50, 4.62, 5.40; top = up + 1.06
    for x in (-.62, .54): l.box(x, x + .08, 0, tall + .5, 5.24, 5.32, steel)                                   # Two rails beside the doors, and what holds them to the wall
    for i in range(int(tall / .7)): [l.box(x - .02, x + .10, .25 + .7 * i, .33 + .7 * i, 5.30, wz, light) for x in (-.62, .54)]
    for x in (-.05, .03): l.box(x, x + .02, top, tall + .3, 5.0, 5.02, (20, 20, 24))
    l.box(-.7, .7, tall + .3, tall + .5, 4.95, 5.2, steel); [l.box(x, x + .1, tall + .1, tall + .3, 4.95, 6.2, steel) for x in (-.7, .6)]
    for i in range(6): a, b = x0 + (x1 - x0) * i / 6, x0 + (x1 - x0) * (i + 1) / 6; l.poly([(a, up, wz - .05), (b, up, wz - .05), (b, up, z0), (a, up, z0)], light * (.75 if i % 2 else .62))     # The cabin: its floor, as far as the wall; that side is open
    for x in (x0, x1 - .05): l.box(x, x + .05, up, top, z1 - .05, z1, steel)
    for x in (x0, x1): l.poly([(x, top, z1), (x, top, z0), (x, up, z0), (x, up, z1)], (12, 30, 32), flags=ADD | BOTH)                                                       # Glass
    l.box(x0, x0 + .03, up + .42, up + .46, z0, z1, light)
    for x in (x0, x1 - .05): l.box(x, x + .05, up, top, z0, z0 + .05, light, FRONT)                              # And what is in front of him
    l.box(x0, x1, up + .36, up + .40, z0, z0 + .03, light, FRONT)
    l.box(x0 - .03, x1 + .03, up - .12, up + .02, z0 - .02, z0, light, FRONT); l.box(x1, x1 + .03, up - .12, up + .02, z0, z1, light, FRONT)
    l.box(x0 - .03, x1 + .03, top, top + .1, z0 - .03, z1 + .03, light, FRONT); l.box(-.13, .13, top + .1, top + .18, 4.9, 5.12, steel, FRONT)
    go = part(134, 152); u, v = l.at((0, up, 5.02 + .43 * go)); return l, [person("survivor", AWAY, "run" if 0 < go < 1 else "idle", t // 2 % 8 if 0 < go < 1 else t // 6 % 8, round(u), round(v))] if t < 166 else []
def hospital():
    """Its front and its side, a floor high, and its sign."""
    g = np.random.default_rng(8); out = []; night = [(28, 40, 50), (150, 170, 120), (28, 40, 50), (206, 196, 140)]
    for panes in ((4,), (22,)):
        a = np.zeros((64, 64, 3), np.uint8); a[:] = (122, 132, 126); a[::16] = (106, 116, 112); a[:, ::32] = (106, 116, 112); a[54:60] = ink("teal", 1); a[60:] = (70, 78, 78)
        for i, x in enumerate(panes): a[13:43, x - 1:x + 21] = (62, 72, 74); a[14:42, x:x + 20] = night[3 if len(out) == 0 else 0]; a[14:42, x + 9:x + 11] = (62, 72, 74); a[43:45, x - 2:x + 22] = (160, 168, 160)
        for _ in range(7): x, y = int(g.integers(0, 60)), int(g.integers(0, 40)); a[y:y + int(g.integers(4, 12)), x] = (92, 98, 92)
        out.append(a)
    b = np.zeros((32, 128, 3), np.uint8); b[:] = (24, 34, 38); b[1:31, 1:127] = (18, 74, 72); gh.letters(b, 11, 9, "ASCLEPIUS", (226, 240, 226), 3); out.append(b)
    for rows in ((".#.", "##.", ".#.", ".#.", "###"), ("###", "..#", "###", "#..", "###"), ("###", "..#", "###", "..#", "###")):              # 1, 2, 3
        b = np.zeros((32, 32, 3), np.uint8); b[:] = ink("teal", 1); b[2:30, 2:30] = (222, 228, 214)
        for y, row in enumerate(rows):
            for x, q in enumerate(row):
                if q == "#": b[6 + 4 * y:10 + 4 * y, 10 + 4 * x:14 + 4 * x] = ink("teal", 0)
        out.append(b)
    return out
def cabin(x, y, front):
    """The glass lift, as wide as those of the level (96 dots) and a little more; y is its floor. Two sprites: behind those in it, and in front."""
    a = np.zeros((480, 640, 4), np.uint8); s = [ink("steel", i) for i in range(3)]; k = ink("black", 0); x0, x1, top = x - 56, x + 56, y - 104
    def box(x0, y0, x1, y1, c, alpha=255): a[y0:y1, x0:x1] = (*c, alpha)
    if not front:
        box(x0, top, x1, y, (70, 120, 124), 90); box(x0 + 4, y - 26, x1 - 4, y, s[0]); [box(q, y - 25, q + 14, y - 1, tuple(v * 8 // 10 for v in s[1])) for q in range(x0 + 5, x1 - 14, 15)]; box(x0 + 4, top + 12, x1 - 4, top + 16, (255, 226, 150)); return Image.fromarray(a, "RGBA"), 0, 0
    for i in range(18): a[top + 18 + i, x0 + 14 + 18 - i:x0 + 22 + 18 - i] = a[top + 26 + i, x0 + 28 + 18 - i:x0 + 31 + 18 - i] = (220, 240, 240, 70)                  # The glass
    for q in (x0, x1 - 8): box(q - 1, top, q + 9, y, k); box(q, top, q + 8, y, s[0]); box(q + 1, top, q + 5, y, s[1]); box(q + 1, top, q + 2, y, s[2])
    box(x0 - 5, top - 9, x1 + 5, top + 12, k); box(x0 - 4, top - 8, x1 + 4, top + 11, s[1]); box(x0 - 4, top - 8, x1 + 4, top - 5, s[2]); box(x0 - 4, top + 8, x1 + 4, top + 11, s[0]); box(x - 14, top - 17, x + 14, top - 8, k); box(x - 13, top - 16, x + 13, top - 8, s[0])
    box(x0 - 5, y - 1, x1 + 5, y + 15, k); box(x0 - 4, y, x1 + 4, y + 14, s[1]); box(x0 - 4, y, x1 + 4, y + 3, s[2]); box(x0 - 4, y + 10, x1 + 4, y + 14, s[0]); return Image.fromarray(a, "RGBA"), 0, 0

def scene_corridor(t, n):
    """Along a corridor of the hospital, and round its corner lights."""
    me = scene_corridor
    if not hasattr(me, "tex"):
        me.tex = Texture(); g = np.random.default_rng(4); f = np.zeros((64, 64, 3), np.uint8); f[:] = (88, 102, 106)
        for y in range(0, 64, 16):
            for x in range(0, 64, 16): f[y + 1:y + 16, x + 1:x + 16] = (96, 112, 116) if (x + y) // 16 % 2 else (74, 88, 94)
        for _ in range(5): x, y = g.integers(4, 52, 2); f[y:y + 5, x:x + 8] = (92, 40, 38)
        w = np.zeros((64, 64, 3), np.uint8); w[:] = (150, 164, 156); w[:4] = (90, 104, 104); w[30:] = (56, 116, 112); w[30:33] = (206, 214, 200); w[60:] = (34, 50, 54); w[8:24, 40:54] = (122, 134, 128); gh.letters(w, 4, 12, "ATE", ink("red", 2), 1)
        d = w.copy(); d[6:60, 12:52] = (60, 74, 80); d[8:60, 14:50] = (104, 130, 132); d[14:28, 20:44] = (24, 34, 44); d[34:37, 16:48] = (150, 170, 170); c = np.zeros((32, 32, 3), np.uint8); c[:] = (64, 72, 74); c[0] = c[:, 0] = (44, 50, 54); c[8:24, 6:26] = (236, 240, 214)
        me.floor, me.wall, me.door, me.top = (me.tex.add(q) for q in (f, w, d, c))
    f = t / n; z0 = 24 * f; l = List(me.tex, shades((0, (4, 4, 8)), (240, (4, 4, 8)))); l.look((.55 * math.sin(4 * math.pi * f), 1.25 + .05 * math.sin(24 * math.pi * f), z0), .16 * math.sin(4 * math.pi * f + .8)); first = int(z0 // 3)
    def lit(z): return np.array((132, 136, 136)) * max(0, 1 - (z - z0) / 25) * (1 if int(z // 3) % 8 != 5 or t // 3 % 2 else .45)
    for k in range(first - 1, first + 9):
        a, b = 3 * k, 3 * k + 3; na, nb = lit(a), lit(b); s = me.door if k % 3 == 1 else me.wall; r = me.door if k % 4 == 2 else me.wall; up, uv = 2.6, [(0, 0), (64, 0), (64, 64), (0, 64)]
        l.poly([(-1.6, 0, b), (1.6, 0, b), (1.6, 0, a), (-1.6, 0, a)], [nb, nb, na, na], uv, me.floor); l.poly([(-1.6, up, a), (1.6, up, a), (1.6, up, b), (-1.6, up, b)], [na, na, nb, nb], [(0, 0), (32, 0), (32, 32), (0, 32)], me.top)
        l.poly([(-1.6, up, a), (-1.6, up, b), (-1.6, 0, b), (-1.6, 0, a)], [na, nb, nb, na], uv, s); l.poly([(1.6, up, b), (1.6, up, a), (1.6, 0, a), (1.6, 0, b)], [nb, na, na, nb], uv, r)
    pill(l, (.2 * math.sin(6 * math.pi * f), 1.2, z0 + 5.5), .2, (0, 6 * math.pi * f, 4 * math.pi * f), None, around=10, rings=3); return l, []
SCENES = {"pill": (scene_pill, 96), "lift": (scene_lift, 180), "corridor": (scene_corridor, 120), "affine": (scene_corridor, 120)}

def main():
    model, out = sys.argv[1:3]; os.makedirs(out, exist_ok=True)
    for name in sys.argv[3:] or SCENES:
        f, n = SCENES[name]; lists, sprites = zip(*(f(t, n) for t in range(n))); open(f"{out}/{name}.lst", "wb").write(b"".join(l.words() for l in lists))
        print(name + ":", subprocess.run([model, f"{out}/{name}.lst", f"{out}/{name}.raw", *(["affine"] if name == "affine" else [])], check=True, capture_output=True, text=True).stdout.strip(), flush=True)
        q = np.fromfile(f"{out}/{name}.raw", "<u4").reshape(n, H, W); pics = []
        for d, who in zip(q, sprites):
            d = d.repeat(2, 0).repeat(2, 1); rgb = np.stack([d >> 16 & 255, d >> 8 & 255, d & 255], 2).astype(np.uint8); p = Image.fromarray(rgb).convert("RGBA"); [p.alpha_composite(i, (x, y)) for i, x, y in who]
            pics.append(Image.fromarray(np.where((d >> 24)[..., None] > 0, rgb, np.asarray(p)[..., :3])))
        sheet = Image.new("RGB", (1280, 480)); [sheet.paste(pics[i * n // 8].resize((320, 240), Image.BOX), (i % 4 * 320, i // 4 * 240)) for i in range(8)]; sheet.save(f"{out}/{name}.png")
        pics[0].save(f"{out}/{name}.gif", save_all=True, append_images=pics[1:], duration=40, loop=0); os.remove(f"{out}/{name}.raw")
if __name__ == "__main__": main()
