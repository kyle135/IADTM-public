#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""A road in 3D, to judge the geometry unit by (doc/GEOMETRY_UNIT_SPEC.md): writes what a program would write to its registers, has the
model draw it, and puts Greek's sprites in front.

    triangle_engine_road.py <geometry model> <model> <out directory>

First from above, as the game is seen; then the camera comes down and follows an ambulance. Gives road.gif, road.png, road.txt (figures of each
picture) and road.geo (the writes). The same shapes also go through the older way, NumPy's floating point and the triangle engine alone, and it
prints how far the two are apart. 256 units are a metre; x to the right, y up, z along the road.
"""
import math, os, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from PIL import Image
import triangle_engine_scenes as ts
from triangle_engine_scenes import W, H, NEAR, F, TEXTURE, ADD, BOTH, FRONT, ink
import charon_hospital as gh
UNIT, N, LONG, AHEAD = 256, 180, 16, 8                 # Pictures; a piece of the road, in metres, and how many are ahead
Rx = lambda a: np.array([[1, 0, 0], [0, math.cos(a), -math.sin(a)], [0, math.sin(a), math.cos(a)]])
Ry = lambda a: np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]])

class Mesh:
    """Flat shapes about a point of their own; its corners stay in the engine as long as it is there."""
    def __init__(self): self.polys = []
    def poly(self, points, colors, uv=None, image=None, flags=0): self.polys.append((np.rint(np.asarray(points, float) * UNIT).astype(int), np.clip(np.broadcast_to(np.asarray(colors, float), (len(points), 3)), 0, 255).astype(int), np.zeros((len(points), 2), int) if uv is None else np.array(uv), image, flags))
    def box(self, x0, x1, y0, y1, z0, z1, c, front=None, side=None, back=None, uv=(64, 64)):
        """Without its underside. side, front and back: textures."""
        c = np.array(c, float); q = [(0, 0), (uv[0], 0), uv, (0, uv[1])]
        def face(p, v, im=None): self.poly(p, np.full(3, 128 * v) if im else c * v, q if im else None, im)
        face([(x0, y1, z0), (x1, y1, z0), (x1, y0, z0), (x0, y0, z0)], .85, back); face([(x1, y1, z1), (x0, y1, z1), (x0, y0, z1), (x1, y0, z1)], .8, front)
        face([(x1, y1, z0), (x1, y1, z1), (x1, y0, z1), (x1, y0, z0)], .62, side); face([(x0, y1, z1), (x0, y1, z0), (x0, y0, z0), (x0, y0, z1)], 1, side); face([(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)], 1.25)
    def round(self, x, z, r, y0, y1, c, n=8, lid=1.3):
        c = np.array(c, float); p = [(x + r * math.sin(2 * math.pi * i / n), z + r * math.cos(2 * math.pi * i / n)) for i in range(n)]
        for i in range(n):
            (a, b), (d, e) = p[i], p[(i + 1) % n]; s = .75 - .3 * math.sin(2 * math.pi * (i + .5) / n); self.poly([(d, y1, e), (a, y1, b), (a, y0, b), (d, y0, e)], c * s)
        self.poly([(a, y1, b) for a, b in p], c * lid)
    def pack(self):
        """Its corners, each once: {place, u v, colour}; and its triangles."""
        if not hasattr(self, "packed"):
            known, tris = {}, []
            for p, c, uv, image, flags in self.polys:
                n = [known.setdefault((*map(int, a), *map(int, b), *map(int, k)), len(known)) for a, b, k in zip(p, uv, c)]; tris += [(n[0], n[i], n[i + 1], image, flags) for i in range(1, len(n) - 1)]
            self.packed = list(known), tris
        return self.packed

class Program:
    """What the program on the SH-2 would write. It writes only what has changed."""
    def __init__(self, tex): self.has, self.at, self.images, self.tex, self.pictures = {}, {}, {}, tex, []
    def put(self, adr, v, always=False):
        v = int(v) & 0xFFFFFFFF
        if always or self.has.get(adr) != v: self.has[adr] = v; self.out.append((adr, v))
    def image(self, im):
        if im is None: return 0
        if im not in self.images: n = self.images[im] = len(self.images); self.put(0x40, n, True); self.put(0x44, im[0] | (im[1] & 15) - 3 << 3 | (im[1] >> 4) - 3, True)
        return self.images[im]
    def room(self, key, n):
        """Corners for a mesh: the first gap that is large enough."""
        if key not in self.at:
            a = 0
            for s, e in sorted(self.at.values()):
                if s - a >= n: break
                a = e
            assert a + n <= 2048, "no corners left"; self.at[key] = a, a + n
        return self.at[key][0]
    def picture(self, eye, look, level, back, things):
        """things: (key, mesh, turned by, at), solid ones first; those with light come last."""
        self.out = []; two = lambda a, b: (int(a) & 0xFFFF) << 16 | int(b) & 0xFFFF; keys = {k for k, *_ in things}; self.at = {k: v for k, v in self.at.items() if k in keys}
        self.put(0x20, 3); self.put(0x70, two(F * 16, F * 16)); self.put(0x74, two(W * 8, level * 16)); self.put(0x78, NEAR * UNIT * 256)
        if not self.pictures:
            self.put(0x48, 0, True); [self.put(0x4C, r << 16 | g << 8 | b, True) for r, g, b in self.tex.pal]
        rows = [int(r) << 16 | int(g) << 8 | int(b) for r, g, b in back]
        for y, v in enumerate(rows):
            if self.has.get(("back", y)) != v:
                if self.has.get("back") != y: self.put(0x50, y, True)
                self.has["back", y] = v; self.has["back"] = y + 1; self.put(0x54, v, True)
        assert len(things) <= 32, "no matrices left"; light = False
        for k, (key, mesh, R, T) in enumerate(things):
            corners, tris = mesh.pack(); a = self.room(key, len(corners)); m = np.rint(look @ R * 16384).astype(int).ravel(); assert abs(m).max() < 32768; t = np.rint(look @ (np.array(T, float) - eye) * UNIT * 256).astype(int); b = 0x1000 + 32 * k
            for i, v in enumerate((two(m[0], m[1]), two(m[2], m[3]), two(m[4], m[5]), two(m[6], m[7]), two(m[8], 0), *t)): self.put(b + 4 * i, v)
            for i, (x, y, z, u, v, r, g, l) in enumerate(corners):
                n = a + i; self.put(0x4000 + 8 * n, two(x, y)); self.put(0x4004 + 8 * n, two(z, 0)); self.put(0x8008 + 16 * n, two(u * 16, v * 16)); self.put(0x800C + 16 * n, r << 16 | g << 8 | l)
            im = {t[3]: self.image(t[3]) for t in tris}; self.put(0x7C, k << 27 | a + len(corners) - 1 << 11 | a, True); spare = max(e for _, e in self.at.values())
            if any(t[4] & ADD for t in tris) and not light: light = True; self.out += [(0xFFFFFFFC, spare), (0xFFFFFFFD, 0)]        # Everything solid has to be there first
            for p, q, r, image, f in tris: self.put(0x30, bool(image) << 31 | bool(f & ADD) << 30 | bool(f & BOTH) << 29 | bool(f & FRONT) << 25 | a + q << 11 | a + p, True); self.put(0x34, im[image] << 16 | a + r, True)
        self.most = max(getattr(self, "most", 0), spare)
        if not light: self.out.append((0xFFFFFFFC, spare))
        self.out.append((0xFFFFFFFD, 0)); self.put(0x28, 1, True); self.pictures.append(self.out)
    def words(self): t = bytes(self.tex.data) + bytes(-len(self.tex.data) % 4); return b"".join((np.array([0x314F4547, len(self.pictures), len(t)], "<u4").tobytes(), t, *(np.array([len(p), *(v for w in p for v in w)], "<u4").tobytes() for p in self.pictures)))

# ---- What there is ----
def textures(tex):
    g = np.random.default_rng(11); fire = [ink("fire", 1), ink("fire", 2), ink("fire", 3)]; im = {}
    a = np.zeros((128, 128, 3), np.uint8); a[:] = (66, 62, 64)
    for _ in range(700): x, y = g.integers(0, 126, 2); a[y:y + 2, x:x + 2] = ((58, 54, 57), (74, 70, 70))[int(g.integers(0, 2))]
    for _ in range(5):                                                                                           # Cracks
        x, y = map(int, g.integers(10, 118, 2))
        for _ in range(26): a[y % 128, x % 128] = (36, 32, 36); x += int(g.integers(-1, 2)); y += 1
    a[:, 4:7] = a[:, 121:124] = (150, 142, 124); a[8:56, 62:66] = a[72:120, 62:66] = (206, 164, 62); im["road"] = tex.add(a)
    a = np.zeros((32, 32, 3), np.uint8); a[:] = (112, 104, 100); a[::16] = a[:, ::16] = (82, 76, 76); a[5:9, 20:25] = (92, 84, 82); im["walk"] = tex.add(a)
    for i, c in enumerate(((104, 74, 66), (92, 86, 82), (76, 74, 92))): im["wall", i] = tex.add(ts.windows(g, c, fire))
    a = np.zeros((32, 64, 3), np.uint8); a[:] = (226, 226, 214); a[21:25] = ink("red", 2); gh.letters(a, 6, 7, "ASCLEPIUS", ink("teal", 1), 1); im["ambulance"] = tex.add(a)
    a = np.zeros((32, 32, 3), np.uint8); a[:] = (206, 206, 196); a[3:16, 3:15] = a[3:16, 17:29] = (34, 58, 74); a[:, 15:17] = (110, 110, 106); a[24:28, 2:8] = a[24:28, 24:30] = ink("red", 3); im["doors"] = tex.add(a)
    for name, c in (("LETHE", "red"), ("LYSSA", "teal")): a = np.zeros((32, 64, 3), np.uint8); a[:] = ink(c, 1); a[2:30, 2:62] = ink(c, 2); gh.letters(a, 8, 9, name, (236, 230, 206), 2); im[name] = tex.add(a)
    a = np.zeros((32, 32, 3), np.uint8); a[:] = (120, 84, 46); a[::8] = (74, 50, 28); a[:, :3] = a[:, 29:] = (148, 106, 60); im["crate"] = tex.add(a); return im
def piece(k, im, far):
    """Sixteen metres of the road: 0 to LONG along z; far: without what is small. It reaches 3 cm into the next one, so that no gap shows."""
    g = np.random.default_rng(900 + k); m = Mesh(); e = LONG + 8 / UNIT; half = LONG / 2
    for a, b in ((0, half), (half, e)): m.poly([(-4, 0, b), (4, 0, b), (4, 0, a), (-4, 0, a)], (128, 128, 128), [(0, 0), (128, 0), (128, 128), (0, 128)], im["road"])
    for s in (-1, 1):
        x0, x1 = sorted((s * 4, s * 7)); m.poly([(x0, .18, e), (x1, .18, e), (x1, .18, 0), (x0, .18, 0)], (128, 128, 128), [(0, 0), (48, 0), (48, 256), (0, 256)], im["walk"]); q = [(s * 4, .18, 0), (s * 4, .18, e), (s * 4, 0, e), (s * 4, 0, 0)]; m.poly(q if s > 0 else [q[1], q[0], q[3], q[2]], (128, 120, 112))
        z = 0
        for w in ((9, 6) if g.random() < .5 else (6, 9)):
            h = float(g.choice([5, 8, 11])); im_ = im["wall", int(g.integers(0, 3))]; deep = 6; u, v = 8 * round(w * .8), 8 * round(h * .8); d = 8 * round(deep * .8); hot = np.array((40, 8, -12)) * (g.random() < .5); c = np.array((128, 122, 118)); xs = s * 7
            q = [(xs, h, z), (xs, h, z + w), (xs, 0, z + w), (xs, 0, z)]; m.poly(q if s > 0 else [q[1], q[0], q[3], q[2]], [c, c, c + hot, c + hot], [(0, 0), (u, 0), (u, v), (0, v)], im_)
            a, b = sorted((xs, xs + s * deep)); m.poly([(a, h, z), (b, h, z), (b, 0, z), (a, 0, z)], [c * .7, c * .7, c * .7 + hot, c * .7 + hot], [(0, 0), (d, 0), (d, v), (0, v)], im_); m.poly([(a, h, z + w), (b, h, z + w), (b, h, z), (a, h, z)], (58, 50, 54)); z += w + .5
        if far: continue
        m.box(s * 4.5 - .06, s * 4.5 + .06, .18, 4.4, 3, 3.12, (74, 78, 84)); a, b = sorted((s * 4.5, s * 3.1)); m.box(a, b, 4.4, 4.52, 3, 3.12, (74, 78, 84))
    if far: return m
    if k % 3 == 1:                                                                                              # A wreck
        s = 1 if g.random() < .5 else -1; x, z, c = s * 2.6, 6 + g.uniform(0, 4), ((96, 54, 34), (70, 74, 78), (56, 70, 84))[int(g.integers(0, 3))]; m.burns = x, z + 3.4; m.box(x - .9, x + .9, .15, .85, z, z + 4.2, c); m.box(x - .75, x + .75, .85, 1.45, z + 1.1, z + 3.1, (38, 40, 46))
    if k % 2 == 0:
        for _ in range(2): x, z = g.uniform(4.6, 6.2) * g.choice([-1, 1]), g.uniform(5, 14); m.box(x - .4, x + .4, .18, .98, z, z + .8, (150, 108, 62), *[im["crate"]] * 3, uv=(32, 32))
    if k % 3 == 2:
        for i in range(2): m.round(-3.2 + .8 * i, 9 + .5 * i, .32, 0, .95, ((150, 46, 36), (44, 120, 116))[i])
    return m
def van(im, side, back, c, long=5.6, tall=2.7):
    m = Mesh(); m.box(-1.1, 1.1, .45, tall, 0, long - 1.7, c, None, side, back, (64, 32) if side else (32, 32)); m.box(-1.05, 1.05, .45, tall - .75, long - 1.7, long, np.array(c) * .9); m.poly([(1.0, tall - .8, long + .01), (-1.0, tall - .8, long + .01), (-1.0, tall - 1.5, long + .01), (1.0, tall - 1.5, long + .01)], (40, 70, 92))
    if back: m.box(-.9, .9, tall, tall + .16, long - 2.4, long - 2.1, (60, 90, 220))
    return m
def wheel():
    m = Mesh(); n = 8; p = [(.5 * math.cos(2 * math.pi * i / n), .5 * math.sin(2 * math.pi * i / n)) for i in range(n)]
    for i in range(n): (a, b), (c, d) = p[i], p[(i + 1) % n]; m.poly([(-.14, a, b), (.14, a, b), (.14, c, d), (-.14, c, d)], (30 + 16 * (i % 2),) * 3, flags=BOTH)
    for x in (-.14, .14): m.poly([(x, a, b) for a, b in p], [(120, 122, 126) if i % 4 == 0 else (52, 54, 58) for i in range(n)], flags=BOTH)
    return m
def flame():
    m = Mesh(); [m.poly([(x + s, h, 0), (x + .3, 0, 0), (x - .3, 0, 0)], [(50, 8, 0), (255, 150, 40), (255, 150, 40)], flags=ADD | BOTH) for x, h, s in ((-.5, 1.1, .1), (-.1, 1.7, -.12), (.2, 1.2, .15), (.55, .9, -.08))]; return m

def scene(t, me={}):
    """The camera, and what is where, in metres: (key, mesh, turned by, at)."""
    if not me:
        me["tex"] = ts.Texture(); im = me["im"] = textures(me["tex"]); me["pieces"] = {}; me["van"] = van(im, im["ambulance"], im["doors"], (214, 214, 204)); me["truck"] = van(im, im["LYSSA"], None, (52, 84, 88), 7.4, 3.2); me["wheel"] = wheel(); me["flame"] = flame()
        me["crate"] = Mesh(); me["crate"].box(-.4, .4, -.4, .4, -.4, .4, (150, 108, 62), *[im["crate"]] * 3, uv=(32, 32)); me["crate"].poly([(-.4, -.4, -.4), (.4, -.4, -.4), (.4, -.4, .4), (-.4, -.4, .4)], (90, 64, 36))
    part = lambda a, b: (lambda q: q * q * (3 - 2 * q))(min(1, max(0, (t - a) / (b - a)))); down = part(60, 105); go = .16 * t + .35 * max(0, t - 85) + .10 * max(0, min(t - 60, 25))
    pitch = -math.radians(52 * (1 - down) + 5 * down); high, behind = 11.5 * (1 - down) + 1.5 * down, 9 * (1 - down) + 7.5 * down; sway = down * .9 * math.sin(t / 17); yaw = down * .10 * math.sin(t / 17 + 1); eye = np.array((sway, high, go - behind)); look = Rx(pitch) @ Ry(yaw).T; level = 120 * (1 - down) + 104 * down
    hor = level + F * math.tan(pitch); back = ts.shades((hor - 200, (24, 14, 24)), (hor - 70, (112, 40, 26)), (hor - 6, (214, 112, 46)), (hor + 2, (150, 78, 46)), (hor + 60, (60, 44, 44))); one = np.eye(3); solid, light = [], []; first = math.floor(eye[2] / LONG)
    for k in range(first, first + AHEAD + 1):
        far = k * LONG - eye[2] > 64
        if (k, far) not in me["pieces"]: me["pieces"][k, far] = piece(k, me["im"], far)
        if look[2] @ (np.array((0, 0, k * LONG)) - eye) > 140 or (pitch < -.6 and k * LONG > eye[2] + 45): continue             # Far off: the program needn't hand it over
        solid.append((("piece", k, far), me["pieces"][k, far], one, (0, 0, k * LONG)))
        if hasattr(me["pieces"][k, far], "burns"): x, z = me["pieces"][k, far].burns; light.append((("flame", k), me["flame"], one * [[1], [.75 + .25 * math.sin(t * 1.3 + k)], [1]], (x, .8, k * LONG + z)))
    z = go + 5 + 26 * (1 - part(70, 110)) - 2.5 * part(120, 165); x = 1.7 + .3 * math.sin(t / 9); solid.append((("van", 0), me["van"], Ry(.05 * math.cos(t / 9)), (x, 0, z)))
    for i, (a, b) in enumerate(((-1, 1.1), (1, 1.1), (-1, 4.6), (1, 4.6))): solid.append((("wheel", i), me["wheel"], Rx(t * .55), (x + a, .5, z + b)))
    z2 = go + 95 - .75 * max(0, t - 95)
    if z2 > eye[2] - 8 and t > 95: solid.append((("truck", 0), me["truck"], Ry(math.pi), (-1.9, 0, z2)))
    for i in range(3):                                                                                            # Crates that fall off the ambulance
        a = t - 118 - 17 * i
        if 0 <= a < 40: y = max(.4, 2.6 + .10 * a - .011 * a * a); solid.append((("crate", i), me["crate"], Ry(.12 * a) @ Rx(-.2 * a if y > .4 else 0), (1.6 + (.05 if i % 2 else -.06) * a, y, (go - .51 * a) + 4.6 + .3 * a)))
    who = []
    if t < 88:
        at = lambda p: (lambda q: (round(W / 2 + F * q[0] / q[2]), round(level - F * q[1] / q[2])))(look @ (np.array(p, float) - eye)); far = look[2] @ (np.array((0, 0, go)) - eye)
        for w, d, act, p in (("survivor", 0, "run", (0, 0, go)), ("lethe", 4, "run", (-2.4, 0, go + 5.4 - .03 * t)), ("lyssa", 4, "attack", (2.6, .0, go + 6.2 - .02 * t)), ("nurse", 5, "run", (3.4, 0, go + 2.6 - .02 * t))): who.append((w, d, act, *at(p)))
    return me["tex"], eye, look, level, back, solid + light, who

def older(tex, eye, look, level, back, things):
    """The same through NumPy and the triangle engine alone."""
    l = ts.List(tex, back); l.eye, l.m, l.level, l.wide = eye, look, round(level * 16) / 16, 1800
    for _, mesh, R, T in things:
        for p, c, uv, image, flags in mesh.polys: l.poly(p / UNIT @ R.T + T, c, uv, image, flags)
    return l.words()

def main():
    geometry, model, out = sys.argv[1:4]; os.makedirs(out, exist_ok=True); p, lists, people = None, [], []
    for t in range(N):
        tex, eye, look, level, back, things, who = scene(t); p = p or Program(tex); p.picture(eye, look, level, back, things); lists.append(older(tex, eye, look, level, back, things)); people.append(who)
    open(f"{out}/road.geo", "wb").write(p.words()); open(f"{out}/road.lst", "wb").write(b"".join(lists)); run = lambda *a: subprocess.run(a, check=True, stdout=subprocess.PIPE, text=True).stdout.strip()
    print("road:", run(geometry, f"{out}/road.geo", f"{out}/road.raw", f"{out}/road.txt"), f"; at most {p.most} corners kept", sep=""); print("road, the older way:", run(model, f"{out}/road.lst", f"{out}/road_old.raw"))
    a, b = (np.fromfile(f"{out}/{n}.raw", "<u4").reshape(N, H, W) for n in ("road", "road_old")); split = lambda d: np.stack([d >> 16 & 255, d >> 8 & 255, d & 255], 3).astype(int); far = np.abs(split(a) - split(b)).max(3); per = (far > 16).mean((1, 2)); print(f"apart by more than 16 of 255: {100 * per.mean():.2f}% of all dots, {100 * per.max():.2f}% in picture {per.argmax()}")
    k = int(per.argmax()); Image.fromarray(np.vstack([split(a)[k], split(b)[k], np.repeat((far[k] > 16)[..., None] * 255, 3, 2)]).astype(np.uint8)).save(f"{out}/road_apart.png"); pics = []
    for d, who in zip(a, people):
        d = d.repeat(2, 0).repeat(2, 1); q = Image.fromarray(np.stack([d >> 16 & 255, d >> 8 & 255, d & 255], 2).astype(np.uint8)).convert("RGBA")
        for w, turn_, act, x, y in sorted(who, key=lambda v: v[4]): i, X, Y = ts.person(w, turn_, act, len(pics) // 2 % 12, x, y); s = Image.new("RGBA", q.size); s.paste(i, (X, Y)); q.alpha_composite(s)
        pics.append(q.convert("RGB"))
    sheet = Image.new("RGB", (1280, 720)); [sheet.paste(pics[min(N - 1, i * N // 11)].resize((320, 240), Image.BOX), (i % 4 * 320, i // 4 * 240)) for i in range(12)]; sheet.save(f"{out}/road.png"); pics[0].save(f"{out}/road.gif", save_all=True, append_images=pics[1:], duration=40, loop=0); os.remove(f"{out}/road.raw"); os.remove(f"{out}/road_old.raw")
if __name__ == "__main__": main()
