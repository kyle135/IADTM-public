#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The Styx, which lies between every two levels: pictures of it, to judge it by before the game has it.

    charon_styx.py <triangle engine's model> <out directory>      writes styx.gif, 640 x 480, and styx.png

The ferry goes down the river, below ground, where the makers pour away what they can't sell. The triangle engine draws the river, its walls, what floats
in it and the boat; he and those who wade towards him are sprites. x to the right, y up from the water, z down the river, in metres; it repeats every 32 m."""
import math, os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../../../graphics/triangle_engine/scripts"))
import numpy as np
from PIL import Image
import triangle_engine_scenes as ts
import charon_people as gp, charon_hospital as gh
class List(ts.List):
    """Cut a little earlier than the other scenes: this camera's middle is higher, and a corner has to fit into 16 bits."""
    wide = 1850
    def poly(self, points, colors, uv=None, image=None, flags=0):
        keep = len(self.known); super().poly(points, colors, uv, image, flags)
        assert all(-32768 <= v < 32768 for c in list(self.known)[keep:] for v in c[:2]) and all(0 <= v < 65536 for c in list(self.known)[keep:] for v in (c[2], c[6], c[7])), (points, list(self.known)[keep:])
ink = ts.ink; ROUND, WIDE, HIGH = 32, 4.0, 5.2; FAR = 34
POURS = (("crate", (230, 60, 50)), ("crate2", (50, 200, 180)), ("fuel", (255, 130, 40)), ("toxic", (190, 220, 60)), ("rust", (200, 150, 70)))      # Lethe, Lyssa, Ate, Ker, Ara

def textures(tex):
    g = np.random.default_rng(3); w = np.zeros((64, 64, 3), float); w[:] = (20, 58, 56); y, x = np.mgrid[:64, :64]
    for k in range(5): f = np.sin(2 * np.pi * (y * (k + 2) + 6 * np.sin(2 * np.pi * (x * (k % 3 + 1) / 64 + k / 5)) * 1.0) / 64); w[f > .93 - .03 * k] += (10, 22, 20)
    w = (w // 10 * 10).astype(np.uint8); b = np.zeros((64, 64, 3), np.uint8); b[:] = (34, 32, 40)
    for r in range(4):
        for c in range(-1, 2): v = g.integers(0, 3) * 7; q = 32 * c + 16 * (r % 2); b[16 * r + 1:16 * r + 16, max(0, q + 1):max(0, q + 32)] = (74 + v, 68 + v, 78 + v); b[16 * r + 1, max(0, q + 1):max(0, q + 32)] = (106, 98, 108)
    out = {"water": tex.add(w), "brick": tex.add(b)}
    a = np.full((64, 128, 3), (192, 184, 160), np.uint8); a[:3] = a[-3:] = a[:, :3] = a[:, -3:] = (48, 40, 40); gh.letters(a, 16, 8, "DELIVERIES", (120, 24, 24), 2)      # Where all five of them live
    gh.letters(a, 24, 27, "ALL FIVE", (48, 40, 40), 2); gh.letters(a, 32, 48, "ONE OVERHEAD WAY", (48, 40, 40), 1); out["street"] = tex.add(a)
    for n in ("lethe", "lyssa2", "ate2", "ker2", "ara"): p = np.asarray(gh.poster(n).convert("RGB").resize((128, 64), Image.NEAREST)) // 24 * 24; out[n] = tex.add(p.astype(np.uint8))
    return out

def boat(l, x, y, z, roll):
    """From behind: a stern board, two sides that meet at the bow, planks across, and a lamp."""
    wood = np.array(((60, 36, 26), (104, 64, 38), (146, 94, 52), (178, 122, 70)), float); T = lambda p: np.array([(x + a * math.cos(roll) - b * math.sin(roll), y + b * math.cos(roll) + a * math.sin(roll), z + c) for a, b, c in p])
    ribs = [(.46, .42, 0), (.60, .36, .8), (.52, .40, 1.7), (.05, .66, 2.7)]; F = ts.BOTH
    for (w0, h0, a), (w1, h1, b) in zip(ribs, ribs[1:]):
        l.poly(T([(-w0 * .8, .06, a), (-w1 * .8, .06, b), (w1 * .8, .06, b), (w0 * .8, .06, a)]), wood[1], flags=F)
        for s in (-1, 1): l.poly(T([(s * w0, h0, a), (s * w1, h1, b), (s * w1 * .7, -.1, b), (s * w0 * .7, -.1, a)]), wood[0 if s < 0 else 1], flags=F); l.poly(T([(s * w0, h0, a), (s * w1, h1, b), (s * (w1 - .07), h1, b), (s * (w0 - .07), h0, a)]), wood[3], flags=F)
    l.poly(T([(-.46, .42, 0), (.46, .42, 0), (.32, -.1, 0), (-.32, -.1, 0)]), wood[1], flags=F | ts.FRONT); l.poly(T([(-.46, .42, 0), (.46, .42, 0), (.45, .35, -.01), (-.45, .35, -.01)]), wood[3], flags=F | ts.FRONT)
    p = T([(0, .66, 2.7), (0, 1.35, 2.75)]); l.poly([p[0] - (.03, 0, 0), p[1] - (.03, 0, 0), p[1] + (.03, 0, 0), p[0] + (.03, 0, 0)], wood[0], flags=F)
    c = p[1]; q = lambda r, z_, col: [l.poly([c + (0, 0, z_), c + (r * math.cos(t), r * math.sin(t), z_), c + (r * math.cos(t + 1.0472), r * math.sin(t + 1.0472), z_)], [col, (0, 0, 0), (0, 0, 0)], flags=F | ts.ADD) for t in np.arange(6) * 1.0472]
    l.box(c[0] - .08, c[0] + .08, c[1] - .1, c[1] + .1, c[2] - .05, c[2] + .05, (255, 220, 120)); q(.9, -.2, (120, 80, 30))

def styx(t, n):
    me = styx
    if not hasattr(me, "tex"): me.tex = ts.Texture(); me.im = textures(me.tex)
    f = t / n; z0 = ROUND * f; steer = 1.1 * math.sin(2 * math.pi * f); l = List(me.tex, ts.shades((0, (6, 5, 12)), (100, (16, 12, 24)), (120, (34, 18, 30)), (240, (8, 18, 22)))); l.level = 100
    l.look((steer * .8, 2.15, z0), .10 * math.cos(2 * math.pi * f), 0); fog = lambda z: max(0, 1 - ((z - z0) / FAR)) ** 1.15; W, B = me.im["water"], me.im["brick"]; first = int(z0 // 4) - 1
    lit = lambda z, c: np.array(c, float) * fog(z)
    for k in range(first + 9, first - 1, -1):
        a, b = 4 * k, 4 * k + 4; na, nb = lit(a, (150, 150, 150)), lit(b, (150, 150, 150)); s = 64 * f * 2 % 64
        for j in range(4): u, v = -WIDE + 2 * j, -WIDE + 2 * j + 2; l.poly([(u, 0, b), (v, 0, b), (v, 0, a), (u, 0, a)], [nb, nb, na, na], [(0, s), (64, s), (64, s + 64), (0, s + 64)], W)
        for side in (-1, 1):
            x = side * WIDE; e = side * (WIDE + 1.6); uv = [(0, 0), (64, 0), (64, 128), (0, 128)]
            l.poly([(x, .35, b), (e, .35, b), (e, .35, a), (x, .35, a)], [nb * .9, nb * .9, na * .9, na * .9], [(0, 0), (32, 0), (32, 64), (0, 64)], B, ts.BOTH); l.poly([(x, .35, a), (x, .35, b), (x, -.05, b), (x, -.05, a)], [na * .5, nb * .5, nb * .3, na * .3], flags=ts.BOTH)
            l.poly([(e, HIGH, a), (e, HIGH, b), (e, .35, b), (e, .35, a)], [na * .35, nb * .35, nb * .8, na * .8], uv, B, ts.BOTH)
        m = k % 8
        if m % 2 == 0:                                                                          # A pillar on each side, and an arch across
            for side in (-1, 1):
                q = side * (WIDE + .35); c = lit(a, (128, 124, 134)); l.poly([(q - .45, HIGH, a), (q + .45, HIGH, a), (q + .45, .35, a), (q - .45, .35, a)], [c * .5, c * .5, c, c], [(0, 0), (32, 0), (32, 128), (0, 128)], B, ts.BOTH); i = q - side * .45; l.poly([(i, HIGH, a), (i, HIGH, a + .9), (i, .35, a + .9), (i, .35, a)], [c * .3, c * .3, c * .55, c * .55], [(0, 0), (32, 0), (32, 128), (0, 128)], B, ts.BOTH)
            arc = [(math.cos(v) * (WIDE + .8), 3.4 + 1.8 * math.sin(v)) for v in np.linspace(0, math.pi, 7)]; c = lit(a, (120, 114, 126))
            for (xa, ya), (xb, yb) in zip(arc, arc[1:]): l.poly([(xa, ya + .55, a), (xb, yb + .55, a), (xb, yb, a), (xa, ya, a)], [c * .5, c * .5, c * .8, c * .8], [(0, 0), (64, 0), (64, 16), (0, 16)], B, ts.BOTH)
        else:                                                                                   # A pipe, and what its maker pours away; his poster over it
            who = (m // 2 + (k // 8) * 0) % 5; side = -1 if m % 4 == 1 else 1; e = side * (WIDE + 1.55); g = POURS[who][1]; c = a + 2; dim = fog(c); name = ("lethe", "lyssa2", "ate2", "ker2", "ara")[who]
            order = [(e, 4.4, c - 2), (e, 4.4, c + 2), (e, 2.8, c + 2), (e, 2.8, c - 2)]; order = order if side < 0 else [order[1], order[0], order[3], order[2]]
            l.poly(order, np.array((150, 150, 150)) * dim, [(0, 0), (128, 0), (128, 64), (0, 64)], me.im[name], ts.BOTH)
            px = side * (WIDE + .7); st = np.array((86, 92, 100)) * dim; ring = [(math.cos(v) * .42, 1.9 + .42 * math.sin(v)) for v in np.linspace(0, 2 * math.pi, 9)]
            for (ua, ya), (ub, yb) in zip(ring, ring[1:]): l.poly([(px, ya, c + ua), (px, yb, c + ub), (e, yb, c + ub), (e, ya, c + ua)], [st * (.5 + .5 * max(0, (ya - 1.5))), st * (.5 + .5 * max(0, yb - 1.5)), st * .5, st * .5], flags=ts.BOTH)
            pour = [(px, 1.85), (px - side * .25, 1.7), (px - side * .55, 1.1), (px - side * .75, 0)]; wob = .05 * math.sin(t * 1.3 + k)
            for (xa, ya), (xb, yb) in zip(pour, pour[1:]): col = np.array(g) * dim; l.poly([(xa, ya, c - .3), (xa, ya, c + .3), (xb, yb, c + .36 + wob), (xb, yb, c - .36 + wob)], [col * .8, col * .5, col * .7, col], flags=ts.BOTH)
            glow = px - side * .8; r = 1.5 + .15 * math.sin(t * .9 + k)
            for v in np.arange(8) * math.pi / 4: l.poly([(glow, .03, c), (glow + r * math.cos(v), .03, c + 1.6 * r * math.sin(v)), (glow + r * math.cos(v + math.pi / 4), .03, c + 1.6 * r * math.sin(v + math.pi / 4))], [np.array(g) * .75 * dim, (0, 0, 0), (0, 0, 0)], flags=ts.BOTH | ts.ADD)
    rng = np.random.default_rng(8)                                                              # What floats
    for i in range(9):
        zz, xx, p = ROUND * i / 9 + rng.uniform(-1, 1), rng.uniform(-2.9, 2.9), rng.uniform(0, 6); zz += ROUND * math.ceil((z0 + 1.2 - zz) / ROUND)
        if zz > z0 + 28 or abs(xx - steer) < 1.0 and zz < z0 + 7: continue
        bob = .06 * math.sin(4 * math.pi * f + p); d = fog(zz); c = POURS[i % 5][1]
        if i % 3 == 2: l.box(xx - .32, xx + .32, -.1 + bob, .42 + bob, zz - .3, zz + .3, np.array((132, 92, 52)) * d); l.box(xx - .33, xx + .33, .12 + bob, .2 + bob, zz - .31, zz + .3, np.array(c) * .8 * d)
        else: ts.pill(l, (xx, .08 + bob, zz), .24 if i % 2 else .34, (1.45, p, p + 2 * math.pi * f), None, (c, (226, 214, 186)), 8, 2, bright=d)
    bz = z0 + 3.3; by = .04 * math.sin(6 * math.pi * f); bx = steer * 1.15; boat(l, bx, by, bz, -.10 * math.cos(2 * math.pi * f))
    for s in (-1, 1): l.poly([(bx + s * .4, .02, bz + .3), (bx + s * 1.5, .02, bz - 1.6), (bx + s * 1.1, .02, bz - 1.7)], [(60, 110, 104), (0, 0, 0), (0, 0, 0)], flags=ts.BOTH | ts.ADD)             # Its wake
    who = []
    for i, (kind, xx, zz) in enumerate((("nurse", -2.2, 9), ("inmate", 1.6, 15), ("doctor", -.6, 23), ("nurse3", 2.6, 28))):          # Those who wade: up to the hips in it
        zz += ROUND * math.ceil((z0 + 4.6 - zz) / ROUND)
        if zz > z0 + 26: continue
        X, Y = l.at((xx, 0, zz)); p = gp.frame(kind, 4, "run", (t // 3 + 5 * i) % gp.acts(kind)["run"][0]); foot = 2 * gp.FOOT[kind]; p = p.crop((0, 0, p.width, foot - 15)); s = 2 * ts.F * 1.8 / (zz - z0) / 64; q = np.asarray(p.resize((max(1, round(p.width * s)), max(1, round(p.height * s))), Image.NEAREST)).copy(); q[..., :3] = q[..., :3] * min(1, fog(zz) * 1.25); who.append((zz, Image.fromarray(q, "RGBA"), round(2 * X - q.shape[1] / 2), round(2 * Y - q.shape[0])))
    who = [w[1:] for w in sorted(who, key=lambda w: -w[0])]; X, Y = l.at((bx, by + .06, bz + .55)); p = gp.frame("survivor", 0, "fire" if t % 24 < 8 else "idle", t % 24 // 2 if t % 24 < 8 else t // 5 % 8); s = 1.5
    p = p.resize((round(p.width * s), round(p.height * s)), Image.NEAREST); who.append((p, round(2 * X - p.width / 2), round(2 * Y - s * 2 * gp.FOOT["survivor"])))
    return l, who
# ---- For the game: 16 m of the river, once and then as far as one sees ----------------------------------
def river(tex, Shapes, TEXTURE, ADD, BOTH):
    """The tunnel as shapes for sw/charon/charon_ride.h, from z = -8 to 48 m. What a maker pours away is white here, and his poster the first of five:
    the game gives both their maker. Returns the shapes, and for each of them the number of its pipe, or 0."""
    class All(Shapes):
        def poly(self, points, colors, uv=None, image=None, flags=0):
            p = np.array(points, float); c = np.clip(np.rint(np.broadcast_to(np.array(colors, float), (len(p), 3))), 0, 255).astype(int)
            (self.light if flags & ADD else self.solid).append((flags | (TEXTURE if image is not None else 0) | 1 << 8 | len(p), image or 0, p, c, np.zeros((len(p), 2)) if uv is None else np.array(uv, float))); (self.tag_light if flags & ADD else self.tag_solid).append(self.pipe)
    s = All(); s.tag_solid, s.tag_light, s.pipe = [], [], 0; t = ts.Texture(); textures(t)
    im = {}; h = {"water": (64, 64), "brick": (64, 64)}; at = 0; pal = np.array(t.pal, np.uint8)
    for n in ("water", "brick", "street", "lethe", "lyssa2", "ate2", "ker2", "ara"): a, b = h.get(n, (64, 128)); im[n] = tex.add(pal[np.frombuffer(bytes(t.data[at:at + a * b]), np.uint8).reshape(a, b)]); at += a * b
    W, B = im["water"], im["brick"]; g = lambda v: (v, v, v + 6); F = BOTH; e_, uv = WIDE + 1.6, [(0, 0), (64, 0), (64, 128), (0, 128)]
    for k in range(-2, 12):
        a, b = 4 * k, 4 * k + 4
        for u, v in ((-WIDE, 0), (0, WIDE)): s.poly([(u, 0, b), (v, 0, b), (v, 0, a), (u, 0, a)], g(150), [(0, 0), (128, 0), (128, 64), (0, 64)], W, F)
    for k in range(-1, 6):
        a, b = 8 * k, 8 * k + 8
        for side in (-1, 1):
            x, e = side * WIDE, side * e_
            for m in (a, a + 4): s.poly([(x, .35, m + 4), (e, .35, m + 4), (e, .35, m), (x, .35, m)], g(130), [(0, 0), (32, 0), (32, 64), (0, 64)], B, F); s.poly([(e, HIGH, m), (e, HIGH, m + 4), (e, .35, m + 4), (e, .35, m)], [g(50), g(50), g(118), g(118)], uv, B, F)
            s.poly([(x, .35, a), (x, .35, b), (x, -.05, b), (x, -.05, a)], [g(70), g(70), g(36), g(36)], flags=F)
            q = side * (WIDE + .35); s.poly([(q - .45, HIGH, a), (q + .45, HIGH, a), (q + .45, .35, a), (q - .45, .35, a)], [g(64), g(64), g(128), g(128)], [(0, 0), (32, 0), (32, 128), (0, 128)], B, F); i = q - side * .45; s.poly([(i, HIGH, a), (i, HIGH, a + .9), (i, .35, a + .9), (i, .35, a)], [g(38), g(38), g(72), g(72)], [(0, 0), (32, 0), (32, 128), (0, 128)], B, F)
        arc = [(math.cos(v) * (WIDE + .8), 3.4 + 1.8 * math.sin(v)) for v in np.linspace(0, math.pi, 7)]
        for (xa, ya), (xb, yb) in zip(arc, arc[1:]): s.poly([(xa, ya + .55, a), (xb, yb + .55, a), (xb, yb, a), (xa, ya, a)], [g(62), g(62), g(98), g(98)], [(0, 0), (64, 0), (64, 16), (0, 16)], B, F)
        side = -1 if k % 2 else 1; e = side * (WIDE + 1.55); c = a + 4.4; px = side * (WIDE + .7); s.pipe = k + 2           # Its poster, the pipe, what comes out of it, and the light of that on the water
        o = [(e, 4.4, c - 2), (e, 4.4, c + 2), (e, 2.8, c + 2), (e, 2.8, c - 2)]; o = o if side < 0 else [o[1], o[0], o[3], o[2]]; s.poly(o, g(150), [(0, 0), (128, 0), (128, 64), (0, 64)], im["lethe"], F)
        s.pipe = 0; ring = [(math.cos(v) * .42, 1.9 + .42 * math.sin(v)) for v in np.linspace(0, 2 * math.pi, 7)]
        for (ua, ya), (ub, yb) in zip(ring, ring[1:]): s.poly([(px, ya, c + ua), (px, yb, c + ub), (e, yb, c + ub), (e, ya, c + ua)], [(40 + 40 * max(0, ya - 1.5),) * 3, (40 + 40 * max(0, yb - 1.5),) * 3, (40,) * 3, (40,) * 3], flags=F)
        s.pipe = k + 2; pour = [(px, 1.85), (px - side * .25, 1.7), (px - side * .55, 1.1), (px - side * .75, 0)]
        for (xa, ya), (xb, yb) in zip(pour, pour[1:]): s.poly([(xa, ya, c - .3), (xa, ya, c + .3), (xb, yb, c + .36), (xb, yb, c - .36)], [(200,) * 3, (130,) * 3, (180,) * 3, (255,) * 3], flags=F)
        x = px - side * .8; r = 1.6
        for i in range(3): v, w, u = (math.pi * (2 * i + d) / 6 * side + math.pi / 2 * side for d in (0, 1, 2)); s.poly([(x, .03, c)] + [(x + r * math.cos(q) * -1 * 1.0, .03, c + 1.6 * r * math.sin(q)) for q in (v, w, u)], [(190,) * 3, (0,) * 3, (0,) * 3, (0,) * 3], flags=F | ADD)
        s.pipe = 0
    return s, s.tag_solid + s.tag_light, (im["lethe"], W, im["street"])

if __name__ == "__main__": ts.SCENES = {"styx": (styx, 120)}; ts.main()
