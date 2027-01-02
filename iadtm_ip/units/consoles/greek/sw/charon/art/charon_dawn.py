#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What stands in the water on the first crossing of Charon's Styx, before anything has gone wrong, for the triangle engine at 640 x 480: white columns, some
broken, two that still carry their beam, a round temple, islands with cypresses, and the sun, which doesn't move with the camera.

One camera for all, sprites too: the eye is EYE metres above the water and looks level across the river. What is x along, y high and z away is at column
320 + FO (x - camera) / z and row SEA + FO (EYE - y) / z, so each thing meets the water at a line of its own, and is seen upside down below that. Priority 0:
the sky, 1: what stands, 2: what the water shows. Clouds, boat, lilies, flowers and the water's ripples are sprites.
Things are in groups, each with a matrix: its own units for a metre, and how fast the camera passes it (islands faster than they should be).
"""
import math, os, collections
import numpy as np
from PIL import Image
W, H = 640, 480
TEXTURE, ADD, HOLES = 1 << 31, 1 << 30, 1 << 28
ALL = [(0, 0), (1, 0), (1, 1), (0, 1)]

def noise(r, h, w, s): n = r.normal(size=(h, w)); f = np.fft.rfft2(n); y, x = np.fft.fftfreq(h)[:, None], np.fft.rfftfreq(w)[None]; n = np.fft.irfft2(f * np.exp(-2 * np.pi ** 2 * ((y * s) ** 2 + (x * s) ** 2)), (h, w)); return n / n.std()
grey = lambda a: np.repeat(a[..., None], 3, 2)
def palette(t):
    colors, out = [(0, 0, 0)], {}; light = [n for n in t if n.startswith("glow") or n.startswith("flame")]; stone = [n for n in ("near", "mid", "far", "flat") if n in t]
    for names, few in ((stone, 64), ([n for n in t if n not in light + stone], 110), (light, 70)):
        hole = lambda a: a.sum(-1) == 0 if names is light else (a < 0).any(-1); px = np.concatenate([np.clip(np.rint(t[n][~hole(t[n])]), 0, 255).astype(np.uint8) for n in names])
        pal = np.array(Image.fromarray(np.resize(px, (len(px) // 256 + 1, 256, 3)), "RGB").quantize(few, kmeans=2, dither=0).getpalette()[:few * 3]).reshape(-1, 3); first = len(colors); colors += map(tuple, pal.tolist())
        for n in names: d = ((np.clip(t[n], 0, 255)[..., None, :] - pal) ** 2).sum(-1).argmin(-1) + first; d[hole(t[n])] = 0; out[n] = d.astype(np.uint8)
    return out, colors

SEA, FO, EYE, WAY, STEP = 236, 640., 2.45, 28., 1.
SUN, FAR = (446, 206), 4000.
#       Where, how far, half as thick, high, broken, ivy, strips around and texture
COLUMNS = ((-9.6, 16, .66, 12, 0, 3.5, 7, "near"), (8.9, 18.5, .66, 8, 1, 2, 7, "near"), (27, 16.5, .66, 12, 0, 3, 7, "near"), (-7, 34, .62, 9, 1, 1.8, 4, "mid"), (5.4, 36, .62, 11.5, 0, 0, 4, "mid"), (20, 35, .62, 11.5, 0, 2, 4, "mid"), (26.6, 35, .62, 11.5, 0, 0, 4, "mid"), (33, 36, .62, 6, 1, 1.5, 4, "mid"),
    (38.5, 47, .62, 10, 0, 0, 4, "mid"), (46, 47, .62, 10, 0, 0, 4, "mid"), (-36, 75, .6, 11.5, 0, 0, 4, "far"), (-7.2, 75, .6, 11.5, 0, 0, 4, "far"), (-.7, 75, .6, 11.5, 0, 0, 4, "far"), (10.5, 78, .6, 11.5, 0, 0, 4, "far"), (17, 78, .6, 11.5, 0, 0, 4, "far"), (59, 75, .6, 11.5, 0, 0, 4, "far"))
ramp = lambda t, s: np.array([np.interp(t, [a for a, _ in s], [c[i] for _, c in s]) for i in range(3)])
row = lambda y, z: SEA + FO * (EYE - y) / z
def textures():
    r = np.random.default_rng(11); t = {}
    for name, w, h, flutes, k in (("near", 64, 128, 10, 1.), ("mid", 32, 128, 6, .7), ("far", 16, 64, 0, .5)):
        y, x = np.mgrid[:h, :w]; a = 122 * (1 + k * (.045 * noise(r, h, w, 5) + .02 * r.normal(size=(h, w))))
        if flutes: a *= 1 - .24 * k * (.5 + .5 * np.cos((x + .5) / w * 2 * np.pi * flutes)) ** 1.5
        a[(y % (h // 2)) == 0] *= 1 - .22 * k; t[name] = grey(np.clip(a, 1, 255))
    t["flat"] = grey(np.clip(122 * (1 + .04 * noise(r, 32, 32, 3)), 1, 255))
    y, x = np.mgrid[:64, :64]; n = np.tile(noise(r, 64, 64, 2.6), 1) + .5 * noise(r, 64, 64, 1.1); v = np.clip(.5 + .22 * n, 0, 1); a = np.stack([np.interp(v, (0, .5, 1), c) for c in ((44, 92, 150), (78, 120, 168), (66, 82, 104))], -1)
    long = 26 + 20 * np.sin(x / 64 * 4 * np.pi + 1) + 14 * np.sin(x / 64 * 10 * np.pi); a[(y > long + 10 * n) | ((n < -.55) & (y > 7))] = -1; t["ivy"] = a
    y, x = np.mgrid[:64, :32]; u = (63 - y) / 63.; half = 12.5 * np.sin(np.pi * np.clip(u, 0, 1) ** .62) ** .8 + 1.2; f = noise(r, 64, 32, 1.3); lit = np.clip(.5 + (x - 15.5) / 26 + .16 * f, 0, 1)
    a = np.stack([np.interp(lit, (0, 1), c) for c in ((34, 128), (54, 122), (62, 92))], -1); a[np.abs(x - 15.5) > half + .8 * f] = -1; t["cypress"] = a
    y, x = np.mgrid[:32, :256]; top = 31 - 27 * np.clip(1 - ((x - 127.5) / 127) ** 2, 0, 1) ** .75 + 1.6 * np.interp(x[0], np.arange(0, 257, 9), r.normal(size=29)); g = noise(r, 32, 256, 3); lit = np.clip(.45 + .13 * g + .3 * (x - 128) / 128 - (y - top) / 60, 0, 1)
    a = np.stack([np.interp(lit, (0, 1), c) for c in ((84, 168), (94, 150), (96, 118))], -1); a[y < top] = -1; a[(y > 27 + .8 * g) & (y >= top)] = (150, 136, 128); t["island"] = a
    y, x = np.mgrid[:64, :64]; d = np.hypot(x - 31.5, y - 31.5); a = np.full((64, 64, 3), -1.); a[d < 31.5] = (128, 121, 104); t["sun"] = a
    y, x = np.mgrid[:128, :128]; t["glow"] = grey(np.floor(np.clip(1 - np.hypot(x - 63.5, y - 63.5) / 63.5, 0, 1) ** 1.7 * 30 + r.random((128, 128)) * .999) * 6.7)
    a = np.zeros((128, 128, 3))
    for _ in range(26): a[int(r.integers(0, 128)), int(r.integers(0, 128))] = r.uniform(70, 190)
    for _ in range(2): u, v = (int(i) for i in r.integers(4, 124, 2)); a[v, u - 1:u + 2] = 110; a[v - 1:v + 2, u] = 110; a[v, u] = 250
    t["glow_stars"] = a
    return t
class Dawn:
    NAME, MIRROR, TURN = "DAWN", .80, {}         # TURN: of each group that turns where its middle is along the river, how far it reaches and how far away it is
    GROUPS = collections.OrderedDict(near=(128, 1.), sky=(8, 0.), far=(40, 6.), temple=(128, 1.), drop=(128, 1.), ripples=(128, 1.))           # Units for a metre, and the camera's metres for one of its own
    SKY = (0, (34, 40, 86)), (.30, (76, 80, 142)), (.58, (156, 128, 170)), (.80, (226, 172, 158)), (1, (252, 220, 174))
    DEEP = (0, (214, 186, 186)), (.35, (88, 132, 160)), (1, (22, 68, 100))
    MIST, DARK, HALF, LIT = np.array((240, 200, 180.)), np.array((108, 98, 146.)), np.array((190, 174, 190.)), np.array((255, 236, 208.))
    textures = staticmethod(textures)
    def __init__(self):
        self.t = self.textures(); self.solid, self.leaves, self.light = [], [], []; self.rng = np.random.default_rng(4); self.group = "near"
        for c in COLUMNS: self.column(*c)
        self.beam(38.5, 46, 47, 10.9); self.beam(20, 26.6, 35, 12.2); self.beam(-7.2, -.7, 75, 12.2); self.beam(10.5, 17, 78, 12.2); self.group = "temple"; self.temple(-16, 62, 7, 6, 3); self.temple(13.8, 26.5, 8, 8, 4); self.temple(33.5, 66, 7, 6, 3); self.group = "far"
        for x, z, wide, high, trees, tint, haze in ((-210, 620, 170, 17, (-.8, -.1, .3, .6), (150, 134, 182), .30), (262, 600, 120, 20, (-.72, .05, .3, .6), (132, 122, 174), .26), (20, 800, 90, 10, (-.6, .1, .5), (168, 146, 184), .45), (560, 640, 130, 18, (-.7, -.2, .1, .6), (144, 128, 178), .30)): self.island(x, z, wide, high, trees, np.array(tint, float), haze)
        self.group = "near"; self.pipe(33, 20, 1.75)
        self.group = "sky"; s = FAR / FO; at = lambda x, y: ((x - W / 2) * s, (SEA - y) * s + EYE); x, y = at(*SUN)
        self.sheet(self.solid, x - 38 * s, x + 38 * s, y - 38 * s, y + 38 * s, FAR, (255, 255, 252), "sun", flags=HOLES, mirror=1, rows=999)
        self.sheet(self.light, x - 160 * s, x + 160 * s, EYE, y + 140 * s, FAR - 20, (54, 40, 16), "glow", flags=ADD | HOLES, uv=[(0, 0), (127.9, 0), (127.9, 76), (0, 76)], mirror=1, rows=999)
        for j in range(5): a, b = at(j * 128, 0), at(j * 128 + 128, 128); self.sheet(self.light, a[0], b[0], b[1], a[1], FAR, [(128,) * 3, (128,) * 3, (20,) * 3, (20,) * 3], "glow_stars", flags=ADD | HOLES)
        self.sheet(self.light, x - 46 * s, x + 46 * s, -230 * s, 60 * s, FAR - 30, (70, 54, 26), "glow", flags=ADD | HOLES)            # The sun's road on the water
    def sky(self, r): return ramp(np.clip((r if r < SEA else 2 * SEA - r) / SEA, 0, 1), self.SKY)
    def water(self, r): t = np.clip((r - SEA) / (H - SEA), 0, 1); k = .86 - .30 * t; return self.sky(r) * k + ramp(t, self.DEEP) * (1 - k)
    def lines(self): return [np.clip(self.sky(y) if y < SEA else self.water(y), 0, 255) for y in range(H)]
    def misty(self, c, y, z, haze=None): h = np.clip((z - 20) / 130, 0, .5) if haze is None else haze; c = np.asarray(c, float); return c * (1 - h) + self.MIST * h
    def lit(self, nx, y, z): q = np.clip(.50 + .50 * nx, 0, 1); return self.misty(self.DARK + (self.HALF - self.DARK) * q / .5 if q < .5 else self.HALF + (self.LIT - self.HALF) * (q - .5) / .5, y, z)
    def quad(self, to, p, c, image, uv=ALL, flags=0, mirror=0, rows=26.):
        """Four corners, clockwise as seen, the upper two first; mirror: it is seen in the water too, in rows of about so many dots."""
        h, w = self.t[image].shape[:2]; uv = [(u * (w - .1), v * (h - .1)) for u, v in uv] if uv is ALL else uv; p = np.array(p, float); c = np.broadcast_to(np.array(c, float), (4, 3)).copy(); uv = np.array(uv, float); g = self.group; sky = g == "sky"
        put = lambda p, c, uv, ways, pri: to.append(dict(p=p, c=np.clip(c, 0, 255), uv=uv, image=image, flags=flags | pri << 25, ways=ways)); put(p, c, uv, [g] * 4, 0 if sky else 1)
        if not mirror: return
        tall = (p[:2, 1].mean() - p[2:, 1].mean()) * FO / p[0, 2]; n = max(1, round(tall / rows)); at = [k / n for k in range(n + 1)]; cut = lambda a, k: (a[3] + (a[0] - a[3]) * k, a[2] + (a[1] - a[2]) * k); ripples = lambda q: "ripples" if g == "near" and int(round(q[1] * FO / q[2] / 70.)) & 1 else g; edge = EYE if sky else 0.
        def shown(k, q):                      # What the water gives back, less of it the farther it is from where the thing stands
            if flags & ADD: return k * .5
            r = row(2 * edge - q[1], q[2]); under = self.water(min(H, r)); m = self.MIRROR * np.clip(1 - (r - row(edge, q[2])) / 330, .25, 1); return k * m + under * (1 - m)
        for a, b in zip(at, at[1:]):          # a is nearer to the edge, so it's the upper one in the water
            (l0, r0), (l1, r1) = cut(p, a), cut(p, b); (c0, d0), (c1, d1) = cut(c, a), cut(c, b); (u0, v0), (u1, v1) = cut(uv, a), cut(uv, b); four = [l0, r0, r1, l1]
            put(np.array([(q[0], 2 * edge - q[1], q[2]) for q in four]), np.array([shown(k, q) for k, q in zip((c0, d0, d1, c1), four)]), np.array([u0, v0, v1, u1]), [ripples(q) for q in four], 0 if sky else 2)
    def sheet(self, to, x0, x1, y0, y1, z, c, image, **k): self.quad(to, [(x0, y1, z), (x1, y1, z), (x1, y0, z), (x0, y0, z)], c, image, **k)
    def drum(self, x, z, r0, r1, y0, y1, image, n, mirror=0, to=None, tops=None, v=None, green=False, rows=26., wide=184):
        """The side of a drum that can be seen, in n strips: r0, y0 below; r1, y1 above. tops: how high each of its corners is."""
        h, w = self.t[image].shape[:2]; v = v or (lambda y: (20 - y) * FO / z); turn = lambda k: math.radians(wide) * (k / n - .5)
        for k in range(n):
            a, b = turn(k), turn(k + 1); ya, yb = (tops[k], tops[k + 1]) if tops is not None else (y1, y1); p = [(x + r1 * math.sin(a), ya, z - r1 * math.cos(a)), (x + r1 * math.sin(b), yb, z - r1 * math.cos(b)), (x + r0 * math.sin(b), y0, z - r0 * math.cos(b)), (x + r0 * math.sin(a), y0, z - r0 * math.cos(a))]
            c = [self.misty(np.array((112, 116, 122)) * (.74 + .36 * math.sin(q)), y, z) if green else self.lit(math.sin(q), y, z) for q, y in ((a, ya), (b, yb), (b, y0), (a, y0))]; u0, u1 = (w * (q / math.pi + 1) for q in (a, b))
            if green: u0, u1 = w * k / n, w * (k + 1) / n - .1 * (k + 1 == n)
            self.quad(self.solid if to is None else to, p, c, image, [(u0, v(ya)), (u1, v(yb)), (u1, v(y0)), (u0, v(y0))], HOLES if green else 0, mirror, rows)
    def lid(self, x, z, r0, r1, y, n, mirror=0):
        """The flat ring between r0 and r1: its upper side if it is below the eye, else its lower one."""
        up = y < EYE; c = self.misty(self.LIT * .93 if up else self.DARK * 1.05, y, z)
        for k in range(n):
            a, b = (math.pi * 2 * (q / n - .5) for q in (k, k + 1)); at = lambda r, q: (x + r * math.sin(q), y, z - r * math.cos(q)); p = [at(r0, a), at(r0, b), at(r1, b), at(r1, a)] if up else [at(r1, a), at(r1, b), at(r0, b), at(r0, a)]; self.quad(self.solid, p, c, "flat", [(8 + 8 * k, 8), (16 + 8 * k, 8), (16 + 8 * k, 12), (8 + 8 * k, 12)], 0, mirror, 999)
    def column(self, x, z, r, top, broken, ivy, n, image):
        far = image == "far"; r1 = r * .86; tops = top + self.rng.uniform(-.75, .1, n + 1) if broken else None; flat = lambda y: (20 - y) * 24
        self.drum(x, z, r * 1.42, r * 1.42, 0, .30, "flat", n, int(z < 30), v=flat, rows=999); far or self.lid(x, z, r * .98, r * 1.42, .30, n)
        if z < 30: self.drum(x, z, r * 1.22, r * 1.12, .30, .58, "flat", n, v=flat)
        self.drum(x, z, r, r1, 0., top if broken else top + .34, image, n, 1, tops=tops, rows=999. if far else 70. if z < 30 else 999.)
        if not broken: z > 40 or self.drum(x, z, r1, r * 1.2, top, top + .34, "flat", n, v=flat); self.drum(x, z, r * 1.42, r * 1.42, top + .34 * (z <= 40), top + .78, "flat", n, 1, v=flat, rows=999); z > 30 or self.lid(x, z, r, r * 1.42, top + .34, n)
        if ivy: self.drum(x, z, r * 1.2, r * 1.2, top - ivy, top + (-.25 if broken else .3), "ivy", 4, to=self.leaves, v=lambda y: np.clip((top + .3 - y) / (ivy + .3) * 63.9, 0, 63.9), green=True, mirror=1, rows=999)
    def beam(self, x0, x1, z, y0):
        y1, r = y0 + 1.1, .7; c = [self.lit(q, y, z) for q, y in ((.0, y1), (.4, y1), (.3, y0), (-.2, y0))]; self.quad(self.solid, [(x0 - .9, y1, z - r), (x1 + 1, y1 - .3, z - r), (x1 + .6, y0, z - r), (x0 - .9, y0, z - r)], c, "flat", [(0, 0), (126, 0), (126, 14), (0, 14)], 0, 1, 999)
        self.quad(self.solid, [(x0 - .9, y0, z - r), (x1 + .6, y0, z - r), (x1 + .6, y0, z + r), (x0 - .9, y0, z + r)], self.lit(-.9, y0, z), "flat")
    def temple(self, x, z, posts=8, n=6, rings=4):
        r, base, top, flat, close = 5., 1.2, 7.2, lambda y: (20 - y) * (24 if z < 40 else 8), z < 40; flat_ = 999.
        steps = 3 if close else 1
        m = len(self.solid)
        for k in range(steps): self.drum(x, z, r * (1.23 - .09 * k), r * (1.14 - .09 * k) if close else r * 1.05, base * k / steps, base * (k + 1) / steps, "flat", n, int(k == 0), v=flat, rows=flat_)          # Steps, their tops and fronts in one: dark below, light above
        for q in self.solid[m:] if close else []: q["c"] = np.clip(q["c"] * np.array((1.08, 1.08, .62, .62) if q["p"][:, 1].min() >= 0 else (.8, .8, 1, 1))[:, None], 0, 255)
        self.lid(x, z, 0., r * 1.05, base, n)
        if close: self.lid(x, z, 0., r * 1.03, top, n)            # The ceiling
        for k in range(posts):
            q = 2 * math.pi * (k + .5) / posts; cx, cz = x + r * .88 * math.sin(q), z - r * .88 * math.cos(q); back = math.cos(q) < 0; w = .40
            if close:
                m = len(self.solid); self.drum(cx, cz, w, w * .88, base, top, "mid", 2 if back else 3, int(not back), v=flat, rows=999.); self.back(m, .80 if back else 1.)
                if not back: self.block(cx, cz, w * 1.35, base, base + .3); self.block(cx, cz, w * 1.35, top - .3, top)
                continue
            self.quad(self.solid, [(cx - w, top, cz), (cx + w, top, cz), (cx + w, base, cz), (cx - w, base, cz)], [self.lit(e, y, z) * (.84 if back else 1.) for e, y in ((-.7, top), (.9, top), (.9, base), (-.7, base))], "far", [(0, 0), (15.9, 0), (15.9, 26), (0, 26)], 0, 1, flat_)
        close and self.drum(x, z, r * 1.02, r * 1.06, top, top + .6, "flat", n, 1, v=flat, rows=flat_); self.drum(x, z, r * 1.06, r * 1.1, top + .6 * close, top + 1., "flat", n, 1, v=flat, rows=flat_); at = (0, .42, .84, 1.22, math.pi / 2) if rings == 4 else (0, .55, 1.08, math.pi / 2); up = [r * .99 * max(0, math.cos(a)) for a in at]; hi = [top + 1 + r * .74 * math.sin(a) for a in at]
        for k in range(rings): self.drum(x, z, up[k], up[k + 1], hi[k], hi[k + 1], "flat", n, int(k < rings - 1), v=flat, rows=flat_)
    def back(self, first, k):
        for q in self.solid[first:]: q["c"] = q["c"] * k
    def block(self, x, z, r, y0, y1): self.sheet(self.solid, x - r, x + r, y0, y1, z - r, [self.lit(e, y1, z) for e in (-.3, .8, .7, -.5)], "flat")
    def pipe(self, x, z, high):
        """The makers' first one: it stands in the water, bends to the left and lets one drop fall now and then; the drop has a matrix of its own."""
        k = len(self.solid); self.drum(x, z, .15, .15, 0, high, "flat", 3, 1, rows=999);
        for a, b, y0, y1 in ((-.19, .19, high - .02, high + .3), (-.75, -.19, high, high + .28), (-.84, -.72, high - .05, high + .33)): self.sheet(self.solid, x + a, x + b, y0, y1, z - .16, [self.lit(e, high, z) for e in (.5, .5, -.8, -.8)], "flat")
        for q in self.solid[k:]: q["c"] = np.clip(q["c"] * np.array((.62, .56, .50)), 0, 255)
        self.group = "drop"; c = (150, 255, 70); self.sheet(self.leaves, x - .87, x - .69, high - .22, high - .04, z - .2, c, "sun", flags=HOLES); self.sheet(self.light, x - 1.13, x - .43, high - .48, high + .22, z - .22, (60, 110, 24), "glow", flags=ADD | HOLES)
    def island(self, x, z, wide, high, trees, tint, haze):
        mist = lambda c, y: self.misty(c, y, z, haze); self.sheet(self.solid, x - wide, x + wide, 0, high, z, [mist(tint * k, y) for k, y in ((1.02, high), (1.16, high), (1.10, 0), (.98, 0))], "island", flags=HOLES, mirror=1, rows=999)
        for k, q in enumerate(trees): h = 17 + 6 * math.sin(k * 2.4 + x); d = z + (-14, 9, 16)[k % 3]; b = high * .84 * (1 - q * q) ** .75 - 2; self.sheet(self.solid, x + q * wide - h * .19, x + q * wide + h * .19, b, b + h, d, mist(tint * .92, b), "cypress", flags=HOLES, mirror=1, rows=999)

STEPS = int(WAY // STEP) + 1
def seen(q, dawn):
    p = q["p"]; u, fast = dawn.GROUPS[q["ways"][0]]; turns = dawn.TURN.get(q["ways"][0]); out = []
    if not fast: return [True] * STEPS
    for k in range(STEPS):
        xs, turned = [], False
        for c in (STEP * k, STEP * (k + 1)): x, y = W / 2 + (p[:, 0] - c * fast) * FO / p[:, 2], row(p[:, 1], p[:, 2]); xs += x.tolist(); turned |= sum(x[i - 1] * y[i] - x[i] * y[i - 1] for i in range(4)) > -3
        if turns: m, reach, z = turns; xs = [W / 2 + (m + e * reach - STEP * (k + b)) * FO / z for e in (-1, 1) for b in (0, 1)]; y = np.array([1., 2.])          # It is seen from both sides, and anywhere on its way round
        out.append((turned or turns is not None) and max(xs) > -6 and min(xs) < W + 6 and y.min() < H and y.max() > 0)
    return out
HOW = {"ripples": 1, "drop": 2, "wheel": 3, "wheel_m": 4}          # Groups with a movement of their own: dawn_triangles() in charon_dawn.h
def one(dawn, put, words):
    """A ride's tables, all of them in the DDR, and the C text of its dawn_t."""
    numbers, colors = palette(dawn.t); image = {n: i for i, n in enumerate(dawn.t)}; rgb = lambda c: int(c[0]) << 16 | int(c[1]) << 8 | int(c[2]); data, place, groups = bytearray(), [], dawn.GROUPS
    for n in dawn.t: a = numbers[n]; place.append((len(data), a.shape[1].bit_length() - 1, a.shape[0].bit_length() - 1)); data += a.tobytes(); data += bytes(-len(data) % 64)
    for part in (dawn.solid, dawn.leaves, dawn.light): part[:] = [q for q in part if any(seen(q, dawn))]          # What never shows from anywhere isn't handed over
    near = lambda q: q["p"][:, 2].min() * groups[q["ways"][0]][0]; dawn.solid.sort(key=near); dawn.leaves.sort(key=near); dawn.light.sort(key=lambda q: -near(q)); order = [dawn.solid, dawn.leaves, dawn.light]; own = {n: {} for n in groups}
    for q in sum(order, []):
        low = np.floor(q["uv"][:, 1].min() / 128) * 128; q["at"] = [(w, own[w].setdefault((*(round(float(v) * groups[w][0]) for v in (p[0], p[1] - EYE, p[2])), *(round(float(v) * 16) for v in (uv[0], uv[1] - low)), *(int(round(float(v))) for v in c)), len(own[w]))) for w, p, uv, c in zip(q["ways"], q["p"], q["uv"], q["c"])]
    begin, corners = {}, []
    for n in groups: begin[n] = len(corners); corners += list(own[n])
    tris, table = [], []
    for q in sum(order, []):
        a, b, c, d = (begin[w] + n for w, n in q["at"]); i = image[q["image"]] << 16; f = q["flags"] | TEXTURE; two = [((f | b << 11 | a, i | c), (0, 1, 2)), ((f | c << 11 | a, i | d), (0, 2, 3))]
        two = [t for t, k in two if min(np.abs(q["p"][k[j]] - q["p"][k[j - 1]]).max() for j in range(3)) > 1e-3]; tris += two; table += [seen(q, dawn)] * len(two)            # None that is only a line
    first, runs = [], []
    for k in range(STEPS):
        mine = []; first.append(len(runs))
        for i in range(len(tris)):
            if table[i][k]:
                if mine and i == mine[-1][1]: mine[-1][1] = i + 1
                else: mine.append([i, i + 1])
        runs += [a << 16 | b for a, b in mine] + [0xFFFFFFFF]
    most = max(sum(s[k] for s in table) for k in range(len(first))); print(f"{dawn.NAME}: {len(dawn.t)} textures, {len(data)} bytes, {len(colors)} colours, {len(corners)} corners, {len(tris)} triangles, at most {most} at once, {4 * len(runs)} bytes of runs")
    assert len(corners) <= 2048 and most <= 1024 and len(colors) <= 256 and all(abs(v) < 32768 for c in corners for v in c[:3]) and all(0 <= v < 65536 for c in corners for v in c[3:5])
    base = put(bytes(data), 64); assert base + len(data) <= 0x8000000; w = [v for x, y, z, p, q, *c in corners for v in ((x & 0xFFFF) << 16 | y & 0xFFFF, (z & 0xFFFF) << 16, p << 16 | q, rgb(c))] + [v for t in tris for v in t]
    table = lambda w: f"(const u32 *)0x{put(words(w)):08X}u"; wheel = getattr(dawn, "WHEEL", (0, EYE))
    return "{ " + ", ".join([table([base + a | p - 3 << 3 | q - 3 for a, p, q in place]), table([rgb(c) for c in colors]), table([rgb(c) for c in dawn.lines()]), table(first), table(runs), table(w)] + [str(v) for v in (len(place), len(colors), len(corners), len(tris), len(groups), list(dawn.t).index("fall0") if "fall0" in dawn.t else 255, round(wheel[0] * 128), round((wheel[1] - EYE) * 128), round((-wheel[1] - EYE) * 128))]) + ", { " + ", ".join(f"{{ {begin[n]}, {begin[n] + len(own[n]) - 1}, {u}, {int(f)}, {HOW.get(n, 0)} }}" for n, (u, f) in groups.items()) + " } }"
def write(put, words, say, rides):
    """rides: what stands in the water on each of them"""
    say("/* What the triangle engine draws on the rides over the Styx: art/charon_dawn.py. seen: for each metre of the way where its runs begin; run: from << 16 | to, all bits end them; data: the corners' words, then the triangles';\n   fall: the first of the four textures of what runs, 255: nothing runs; x, y, under: the middle of the wheel, and of its image in the water. A group: its corners, units for a metre, how fast the camera passes it, and how it moves */")
    say("typedef struct { const u32 *texture, *color, *line, *seen, *run, *data; u16 textures, colors, corners, triangles, groups, fall; s16 x, y, under; struct { u16 first, last; u8 unit, fast, how; } group[8]; } dawn_t;"); say("static const dawn_t DAWN[] = { " + ",\n    ".join(one(d, put, words) for d in rides) + " };")
    say(f"enum {{ DAWN_WAY = {int(WAY)}, DAWN_STEP = {int(STEP)}, DAWN_FOCAL = {int(FO)}, DAWN_SEA = {SEA}, DAWN_NEAREST = 65535 }};    /* The most its 16 bits hold */")
