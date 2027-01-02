#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The burning city behind Charon's walkway, for the triangle engine at 640 x 480: houses, clouds, fires, smoke and haze (doc/FOG_SPEC.md there).

The camera is 88 m up, looks straight ahead and goes sideways from 0 to 110 m while the walkway goes by 960 dots. x to the right, y up, z away, in metres;
32 units of the engine are one. Houses nearer than FAR are boxes, those behind are one flat row. charon_city.h hands it over.
"""
import numpy as np
from PIL import Image, ImageDraw
W, H, HOR, FO, CAM, UNIT = 640, 480, 190, 430, 88., 32
LONG, DOTS = 110., 960                                # So far the camera goes, and in dots of the walkway
NEAREST, FAR = 45., 260.
SIZE, PX, PZ = 900, 46, 50                            # The plan, and its blocks
TEXTURE, ADD, BOTH, HOLES, THROUGH = 1 << 31, 1 << 30, 1 << 29, 1 << 28, 1 << 22
FOG, FOG_MOST, FOG_FROM = (92, 68, 65), .68, 84.      # Its colour, how much at most, and where it begins
WHOLE, BROKEN, BURNS = 0, 1, 2
STEP, EACH = 32, 8                                    # Dots: the camera's steps in the table of what can be seen, and how densely that is looked at
FINE = 4
LEAST = 120                                            # A face that never shows more dots than this is left out

def plan():
    """The houses, and how each one that is broken has been torn off at the top."""
    r = np.random.default_rng(12); out = []
    for bz in range(SIZE // PZ):
        for bx in range(SIZE // PX):
            for side in range(2):
                x = bx * PX + side * 18; w = int(r.integers(13, 18)); z = bz * PZ + int(r.integers(0, 5)); d = int(r.integers(24, 36)); far = bz / (SIZE / PZ)
                h = r.uniform(14, 46) + (r.random() < .28) * r.uniform(20, 60) * (.4 + far)
                if bz < 2: h = min(h, 40)
                elif bz < 7 and r.random() < .42: h = r.uniform(85, 150)
                b = dict(turn=0., x0=x - SIZE / 2, x1=x + w - SIZE / 2, z0=float(z), z1=float(z + d), h=float(h), kind=int(r.choice((0, 0, 1, 1, 1, 2, 2))), n=len(out) + 1, edge=([0., 1.], [float(h)] * 2))
                if b["kind"] == BROKEN: high = r.uniform(0, 1.5); r.random(((min(SIZE, z + d) - z) // 3 + 1, (min(SIZE, x + w) - x) // 3 + 1)); b["edge"] = torn(b, high)
                out.append(b)
    for b in out: b["kind"] = WHOLE if b["kind"] == BURNS and b["n"] % 3 else b["kind"]                # Few burn
    tone = np.r_[0, np.random.default_rng(4).normal(size=len(out) + 1)]
    for b in out:
        t = tone[b["n"]]; dark = float(np.interp(b["z0"], (90, 260), (.5, 1.))) * (1.25 if b["kind"] == BURNS else 1)          # The near ones stand dark in front of the haze
        if b["h"] > 84: b["turn"] = float(np.random.default_rng(b["n"] + 900).uniform(18, 42) * (1 if b["n"] % 2 else -1))                      # The tall ones stand at an angle: they turn as one goes by
        b["c"] = min(1., dark) * np.array((62 + t * 16, 60 + t * 14, 66 + t * 12)).clip(20, 120)
    return out
def torn(b, high):
    """{how far along the front, how high}; it is highest at `high`."""
    g = np.random.default_rng(b["n"] + 50); n = int(g.integers(3, 5)); at, up = [0.], []
    for i in range(1, n): u = i / n + g.uniform(-.07, .07); at += [u - .012, u + .012]
    for i in range(n): v = np.clip(1.09 - .62 * abs((i + .5) / n - high), .35, 1) + g.uniform(-.09, .09); a = g.uniform(-.05, .05); up += [v - a, v + a]
    return at + [1.], [float(b["h"] * np.clip(v, .25, 1)) for v in up]
top = lambda b, u: float(np.interp(u, *b["edge"]))

def noise(r, h, w, sy, sx=None):
    n = r.normal(size=(h, w)); f = np.fft.rfft2(n); y, x = np.fft.fftfreq(h)[:, None], np.fft.rfftfreq(w)[None]; n = np.fft.irfft2(f * np.exp(-2 * np.pi ** 2 * ((y * sy) ** 2 + (x * (sx or sy)) ** 2)), (h, w)); return n / n.std()
def windows(r, rows, kind):
    """A wall, 2.6 by 3.4 m a window."""
    a = np.full((rows * 8, 128, 3), 80.) + r.normal(size=(rows * 8, 128))[..., None] * 3; y = np.mgrid[:rows * 8, :128][0]
    for j in range(rows):
        for i in range(16):
            q, v, c = r.random(), j * 3.4, (25, 28, 37)
            if kind == WHOLE and q < .17: c = ((226, 170, 98), (236, 196, 130), (206, 140, 80), (150, 176, 196))[int(q * 1000) % 4]                                        # Somebody is still there
            if kind == BURNS and q < np.clip(1 - v / 38, 0, 1) * .9: g = r.random(); c = (222, np.clip(150 + 45 * g - v * 2.4, 70, 200), 44 + 30 * g)
            a[j * 8 + 2:j * 8 + 7, i * 8 + 2:i * 8 + 7] = c
            if max(c) > 190: a[j * 8 + 4, i * 8 + 2:i * 8 + 7] = np.array(c) * .7
    if kind == BURNS: a = np.where(a[..., :1] > 140, a, a * np.clip(.4 + y / 8 * 3.4 / 50, 0, 1)[..., None])        # Soot
    a[::8] *= .8; return a
def sky(r):
    t = ((np.arange(128) + .5) / 128)[:, None] * np.ones(256); a = np.stack([40 + 66 * t ** 2.2, 42 + 40 * t ** 2.4, 56 + 22 * t ** 2], -1)
    n = noise(r, 128, 256, 7, 24) + .5 * noise(r, 128, 256, 3.5, 9) + .25 * noise(r, 128, 256, 1.6, 3.5)
    for y, h, most, c in ((.34, .24, .75, (66, 60, 68)), (.78, .16, .5, (112, 86, 80)), (.12, .14, .5, (30, 31, 42))):
        m = (np.clip(n * .5 + .2, 0, 1) * np.exp(-((t - y) / h) ** 2) * most)[..., None]; n = np.roll(n, (40, 90), (0, 1)); a = a * (1 - m) + np.array(c) * m
    return np.clip(a + r.uniform(-1.6, 1.6, (128, 256, 1)), 1, 255)
def textures():
    """{name: picture}; where it is black in those of light, and negative in the others, nothing is drawn."""
    r = np.random.default_rng(7); t = {"whole": windows(r, 16, WHOLE), "broken": windows(r, 16, BROKEN), "burns": windows(r, 32, BURNS)}; y, x = np.mgrid[:64, :64]; up = (63 - y) / 63.
    fire = noise(r, 64, 64, 2.5) * .35 + noise(r, 64, 64, 5) * .65
    for k in range(4):
        n = np.roll(fire, -16 * k, 0); f = np.zeros((64, 64))
        for mid, wide, high in ((31, 13, .95), (20, 9, .62), (43, 10, .7)):
            high *= 1 + .14 * np.sin(k * 1.57 + mid); q = up / high; half = wide * np.clip(1 - q, 0, 1) ** .75 * (1 + .15 * n)
            f = np.maximum(f, np.clip(1.25 - np.abs(x - mid - n * 8 * up - 2.5 * up) / np.maximum(half, .5), 0, 1) * np.clip(1.35 - q * 1.05, 0, 1) * (q < 1))
        f = np.floor(np.clip(f * np.clip(up * 14 + .25, 0, 1), 0, 1) * 13 + r.random((64, 64)) * .6) / 13; t[f"flame{k}"] = np.stack([np.clip(f * 2.1, 0, 1) * 235, np.clip(f * 1.55 - .16, 0, 1) * 165, np.clip(f * 1.5 - .75, 0, 1) * 95], -1)
    n = noise(r, 64, 64, 4) * .6 + noise(r, 64, 64, 8) * .5; q = np.clip(1 - np.abs(x - 31.5 - n * 4) / (11 + 20 * up), 0, 1) * np.clip(up * 6, 0, 1) * np.clip(1.02 - up, 0, 1) ** .8 * np.clip(.8 + .35 * n, 0, 1)
    t["smoke"] = np.floor(q * 11 + r.random((64, 64)) * .999)[..., None] / 11 * (np.array((46, 30, 25)) + np.clip(.35 - up, 0, 1)[..., None] * np.array((110, 42, 10)))          # Lit from below; the shape leans
    g = np.clip(1 - np.hypot(x - 31.5, y - 31.5) / 31.5, 0, 1) ** 1.6; t["glow"] = np.floor(g * 14 + r.random((64, 64)) * .999)[..., None] / 14 * np.array((96, 40, 13))
    q = np.full((16, 128, 3), 128.) + r.normal(size=(16, 128))[..., None] * 2; q[10:12] = (120, 44, 36)                   # An airliner's side: cabin windows, a red line
    for i in range(0, 128, 4): q[5:8, i + 1:i + 3] = (226, 170, 98) if r.random() < .4 else (26, 28, 36)
    t["cabin"] = q; yy, xx = np.mgrid[:64, :64]; far = np.hypot(xx - 31.5, yy - 31.5); turn = np.degrees(np.arctan2(xx - 31.5, 31.5 - yy)) % 360
    for k, (hour, minute) in enumerate(((359, 348), (359.5, 354), (0, 0))):      # The clock: two minutes to twelve, one, twelve
        d = np.full((64, 64, 3), (46., 42., 40.)); d[far < 31] = (34, 30, 30); d[far < 28.5] = (232, 212, 160); d[(far > 22.5) & (far < 27.5) & (np.abs((turn + 15) % 30 - 15) < 4)] = (40, 34, 32); d[(far > 26) & (far < 27)] = (120, 100, 74)
        for a, long_, wide in ((hour, 15, 1.9), (minute, 23, 1.25)): a = np.radians(a); along = (xx - 31.5) * np.sin(a) + (31.5 - yy) * np.cos(a); off = np.abs((xx - 31.5) * np.cos(a) - (31.5 - yy) * np.sin(a)); d[(along > -4) & (along < long_) & (off < wide)] = (26, 22, 24)
        t[f"dial{k}"] = d
    q = np.full((32, 32, 3), 128.) + r.normal(size=(32, 32))[..., None] * 5; q[::8] *= .8                                           # The clock tower's stone
    for j in range(4): q[j * 8:j * 8 + 8, (j % 2) * 8::16] *= .84
    t["stone"] = q; t["sky"] = sky(r); t["plain"] = np.full((8, 8, 3), 128.); return t

def faces(houses):
    """{corners, their colours, u v, texture, seen from both sides}, each clockwise as it is seen."""
    out = []
    def face(p, c, image, uv, both=False):
        p = np.array(p, float)
        if b["turn"]: a = np.radians(b["turn"]); mx, mz = (b["x0"] + b["x1"]) / 2, (b["z0"] + b["z1"]) / 2; p = np.c_[mx + (p[:, 0] - mx) * np.cos(a) - (p[:, 2] - mz) * np.sin(a), p[:, 1], mz + (p[:, 0] - mx) * np.sin(a) + (p[:, 2] - mz) * np.cos(a)]
        out.append(dict(p=np.array(p, float), c=np.clip(np.broadcast_to(np.array(c, float), (len(p), 3)), 0, 255), uv=np.array(uv, float), image=image, both=both))
    for b in houses:
        x0, x1, z0, z1, h, kind, c = (b[k] for k in ("x0", "x1", "z0", "z1", "h", "kind", "c")); w = x1 - x0; image = ("whole", "broken", "burns")[kind]; warm = np.array((1.35, 1., .8)) if kind == BURNS else 1.
        u = lambda d: b["n"] * 3 % 16 * 8. + d / 2.6 * 8; v = lambda y: (h - y) / 3.4 * 8; lit = lambda p, k: [c * k * 3.2 * (warm if y > h / 2 else 1) for _, y, _ in p]
        edge = [(x0 + w * q, top(b, q)) for q in b["edge"][0]]; p = [(x, y, z0) for x, y in edge] + [(x1, 0, z0), (x0, 0, z0)]; face(p, lit(p, .62), image, [(u(x - x0), v(y)) for x, y, _ in p])
        back = .82 if kind == BROKEN else 1
        for x, s in ((x0, 0), (x1, 1)):
            y = top(b, s); p = [(x, y * back, z1), (x, y, z0), (x, 0, z0), (x, 0, z1)]; p = [p[1], p[0], p[3], p[2]] if s else p; face(p, lit(p, .38), image, [(u(z - z0), v(y)) for _, y, z in p])
        if kind != BROKEN and h < CAM: face([(x0, h, z1), (x1, h, z1), (x1, h, z0), (x0, h, z0)], c * .95, "plain", [(0, 0)] * 4)
        if kind == BROKEN and h < CAM + 10: [face([(p, q * back, z1), (s, t * back, z1), (s, t, z0), (p, q, z0)], c * .7, "plain", [(0, 0)] * 4, True) for (p, q), (s, t) in zip(edge, edge[1:])]
    return out
def close():
    """What stands right behind the walkway, 52 to 90 m away, and turns the most as one goes by: towers at an angle, round ones with an open crown, a steel frame that has burnt out, a tank on legs. (faces, those that burn, the clock tower)"""
    out, fires = [], []; r = np.random.default_rng(31); tint = np.array((40., 39., 46.))
    def face(p, c, image, uv, both=False): out.append(dict(p=np.array(p, float), c=np.clip(np.broadcast_to(np.array(c, float), (len(p), 3)), 0, 255), uv=np.array(uv, float), image=image, both=both))
    def light(a): return .36 + .46 * max(0., np.cos(a - np.radians(215))) + .12 * max(0., np.cos(a - np.radians(330)))      # The fires are on the left, in front; a: where a wall looks, 270 degrees is towards us
    def prism(pts, y0, y1, image, c=tint, roof=True, floor=False, smooth=False, warm=0., gain=3.2, r1=1.):
        """Walls around a plan that goes round to the left as it is seen from above; r1: how much smaller it is at the top."""
        n = len(pts); pts = np.array(pts, float); mid = pts.mean(0); up = mid + (pts - mid) * r1; along = np.r_[0, np.cumsum(np.hypot(*(np.roll(pts, -1, 0) - pts).T))]; corner = [np.arctan2(*(p - mid)[::-1]) for p in pts]
        for k in range(n):
            a, b, a1, b1 = pts[k], pts[(k + 1) % n], up[k], up[(k + 1) % n]; d = b - a; wall = np.arctan2(-d[0], d[1]); ka, kb = (light(corner[k]), light(corner[(k + 1) % n])) if smooth else (light(wall),) * 2
            hot = np.array((1 + .5 * warm, 1., 1 - .25 * warm)); lo = .8; u0, u1 = along[k] / 2.6 * 8, along[k + 1] / 2.6 * 8; v = (y1 - y0) / 3.4 * 8
            uv = [(u0, 0), (u1, 0), (u1, v), (u0, v)] if image != "plain" else [(0, 0)] * 4
            face([(a1[0], y1, a1[1]), (b1[0], y1, b1[1]), (b[0], y0, b[1]), (a[0], y0, a[1])], [c * ka * gain * hot, c * kb * gain * hot, c * kb * gain * lo, c * ka * gain * lo], image, uv)
        if roof and y1 < CAM: face([(x, y1, z) for x, z in up[::-1]], c * 1.5, "plain", [(0, 0)] * n)
        if floor and y0 > CAM: face([(x, y0, z) for x, z in pts], c * .7, "plain", [(0, 0)] * n)
    def box(x, z, w, d, turn): a = np.radians(turn); return [(x + p * np.cos(a) - q * np.sin(a), z + p * np.sin(a) + q * np.cos(a)) for p, q in ((-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2, d / 2))]
    def ring(x, z, rad, n, a0=0.): return [(x + rad * np.cos(a0 + 2 * np.pi * k / n), z + rad * np.sin(a0 + 2 * np.pi * k / n)) for k in range(n)]
    def tower(x, z, w, d, turn, h, image, steps=1, fire=True):
        """Square, at an angle; each step is smaller than the one below."""
        y = 0.
        for k in range(steps): y1 = h if k == steps - 1 else h * (.72 + .17 * k); q = 1 - .24 * k; prism(box(x, z, w * q, d * q, turn), y, y1, image, warm=image == "burns"); y = y1
        if fire and image == "burns": fires.append((x, z - 2, w * q, h))
    def rotunda(x, z, rad, h, posts=8, n=12):
        """Round, and on its roof a ring of columns that carries a cone: one sees through between them."""
        prism(ring(x, z, rad, n), 0, h, "whole", smooth=True); prism(ring(x, z, rad * 1.08, n), h, h + 1.4, "plain", tint * 1.25, smooth=True, gain=2., floor=True)
        for k in range(posts): a = 2 * np.pi * (k + .5) / posts; prism(box(x + rad * .84 * np.cos(a), z + rad * .84 * np.sin(a), 1.3, 1.3, np.degrees(a)), h + 1.4, h + 11, "plain", tint * 1.2, roof=False, gain=2.)
        prism(ring(x, z, rad, n), h + 11, h + 12.6, "plain", tint * 1.25, smooth=True, gain=2., floor=True); prism(ring(x, z, rad * .98, n), h + 12.6, h + 19, "plain", tint, smooth=True, gain=2., r1=.12)
    def frame(x, z, w, turn, h, every=7.):
        """Burnt out: columns and floors, nothing between them; the top ones have come down."""
        a = np.radians(turn); g = w / 2 - .6; floors = int(h // every); high = {}
        for i in (-1, 0, 1):
            for j in (-1, 0, 1):
                if (i, j) == (0, 0): continue
                top_ = (floors - (0, 1, 2)[int(r.integers(0, 3))]) * every + r.uniform(1, 5); prism(box(x + g * (i * np.cos(a) - j * np.sin(a)), z + g * (i * np.sin(a) + j * np.cos(a)), 1.1, 1.1, turn), 20, top_, "plain", tint * 1.15, roof=False, gain=2.)
        for k in range(4, floors):
            y = k * every; prism(box(x, z, w, w, turn), y - .9, y, "plain", tint * (1.1 if k % 2 else 1.3), gain=2., floor=True, warm=.5 if k < 9 else 0)
        fires.append((x, z, w * .6, (floors - 4) * every))
    def tank(x, z, turn, h):
        """A low house, with a water tank on legs at the height of one's eyes."""
        prism(box(x, z, 24, 18, turn), 0, h, "broken"); a = np.radians(turn)
        for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1)): prism(box(x + 3.4 * (i * np.cos(a) - j * np.sin(a)), z + 3.4 * (i * np.sin(a) + j * np.cos(a)), .8, .8, turn), h, h + 7, "plain", tint * 1.2, roof=False, gain=2.)
        prism(ring(x, z, 5.2, 10), h + 7, h + 16, "plain", tint * np.array((1.35, 1.1, .95)), smooth=True, gain=2., floor=True); prism(ring(x, z, 5.6, 10), h + 16, h + 19.5, "plain", tint, smooth=True, gain=2., r1=.1)
    def clock():
        """Around its own foot: a shaft, the dials at the height of one's eyes, an open belfry and a spire; the dials come last."""
        stone = np.array((36., 33., 33.)); turn = 28; prism(box(0, 0, 9, 9, turn), 0, 81, "stone", stone, roof=False); prism(box(0, 0, 10.4, 10.4, turn), 81, 94, "stone", stone * 1.1, floor=True, roof=False)
        prism(box(0, 0, 12, 12, turn), 94, 95.4, "plain", stone * 1.25, gain=2., floor=True, roof=False); a = np.radians(turn)
        for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1)): prism(box(4 * (i * np.cos(a) - j * np.sin(a)), 4 * (i * np.sin(a) + j * np.cos(a)), 1.5, 1.5, turn), 95.4, 101, "plain", stone * 1.1, roof=False, gain=2.)
        prism(box(0, 0, 11, 11, turn), 101, 102, "plain", stone * 1.25, gain=2., floor=True, roof=False); prism(box(0, 0, 10, 10, turn), 102, 117, "plain", np.array((40., 46., 48.)), gain=2., roof=False, r1=.04)
        for k in range(4):
            b = a + k * np.pi / 2; along, out_ = np.array((np.cos(b), np.sin(b))), np.array((np.sin(b), -np.cos(b))); p, q = out_ * 5.3 - along * 4.6, out_ * 5.3 + along * 4.6
            face([(p[0], 92.3, p[1]), (q[0], 92.3, q[1]), (q[0], 83.1, q[1]), (p[0], 83.1, p[1])], (112,) * 3, "dial0", [(0, 0), (63.9, 0), (63.9, 63.9), (0, 63.9)])
    NEAR_ONES(tower, rotunda, frame, tank); near = out[:]; out.clear(); clock(); return near, fires, out
CLOCK = 63, 51                                        # Where the clock tower stands
def NEAR_ONES(tower, rotunda, frame, tank):
    tower(-34, 70, 19, 19, 33, 104, "broken"); rotunda(-6, 64, 9.5, 88); tower(20, 84, 17, 17, 40, 112, "whole", 2); frame(38, 66, 19, 27, 106)
    tank(70, 80, -24, 70); rotunda(90, 84, 10, 96); tower(110, 72, 18, 18, -36, 98, "burns"); frame(138, 74, 20, -20, 112); tower(160, 66, 20, 20, 30, 108, "whole")
def project(p, x): return np.c_[W / 2 + (p[:, 0] - x) * FO / p[:, 2], HOR - (p[:, 1] - CAM) * FO / p[:, 2]]
def look(faces_):
    """How many dots of each face are seen from each place, EACH dots apart, FINE times as fine across: there are gaps one dot wide. What the walkway's floor always covers doesn't count."""
    out = []; open_ = np.ones((H, FINE * W), bool); open_[338:388] = False; eye = np.array((0., CAM, 0.)); flat = []
    for q in faces_: p = q["p"]; n = sum(np.cross(p[k] - p[0], p[k + 1] - p[0]) for k in range(1, len(p) - 1)); flat.append((n, n @ (p[0] - eye)))
    for at in range(0, DOTS + STEP + 1, EACH):
        x = at * LONG / DOTS; near = np.zeros((H, FINE * W), np.float32); who = np.zeros((H, FINE * W), np.int32)
        for i, f in enumerate(faces_):
            q = project(f["p"], x); area = sum(q[k - 1][0] * q[k][1] - q[k][0] * q[k - 1][1] for k in range(len(q))); n, d = flat[i]; d = d - n[0] * x
            if not ((area > 0 or f["both"]) and abs(d) > 1e-6): continue
            a, b = max(0, int(FINE * q[:, 0].min())), min(FINE * W, int(FINE * q[:, 0].max()) + 2); u, v = max(0, int(q[:, 1].min())), min(H, int(q[:, 1].max()) + 2)
            if a >= b or u >= v: continue
            im = Image.new("1", (b - a, v - u)); ImageDraw.Draw(im).polygon([(FINE * s - a, t - u) for s, t in q], fill=1)
            z = ((n[0] * (np.arange(a, b) / FINE - W / 2) / FO)[None] - (n[1] * (np.arange(u, v) - HOR) / FO)[:, None] + n[2]) / d; m = np.asarray(im) & (z > near[u:v, a:b]); near[u:v, a:b][m] = z[m]; who[u:v, a:b][m] = i + 1
        out.append(np.bincount(who[open_], minlength=len(faces_) + 1)[1:])
    return np.array(out)

MID = LONG / 2
def row(houses, z, name, t, w=512, h=128, y0=-10., y1=118.):
    """Houses far away as one flat picture at z."""
    half = 1.06 * z * W / 2 / FO + 56; s = 3; im = Image.new("RGB", (w * s, h * s), (1, 2, 3)); dr = ImageDraw.Draw(im); g = np.random.default_rng(int(z))
    for b in sorted(houses, key=lambda b: -b["z0"]):
        at = lambda x, y, k: (((x - MID) * k + half) / (2 * half) * w * s, (y1 - (CAM + (y - CAM) * k)) / (y1 - y0) * h * s); k, l = z / b["z0"], z / b["z1"]; col = lambda f: tuple(int(v) for v in np.clip(b["c"] * 2 * f, 4, 255)); x0, x1, high = b["x0"], b["x1"], b["h"]
        for x, side in ((x0, 0), (x1, 1)):
            if (x > MID) != bool(side) : q = top(b, side); dr.polygon([at(x, q, k), at(x, q, l), at(x, 0, l), at(x, 0, k)], fill=col(.36))
        if high < CAM: dr.polygon([at(x0, high, k), at(x0, high, l), at(x1, high, l), at(x1, high, k)], fill=col(.8))
        dr.polygon([at(x0 + (x1 - x0) * u, top(b, u), k) for u in b["edge"][0]] + [at(x1, 0, k), at(x0, 0, k)], fill=col(.55))
        for _ in range(26):
            u, v = g.random(), g.random(); y = top(b, u) * (1 - v) - 2; c = (255, int(190 - 90 * v), 60) if b["kind"] == BURNS and v < .45 else (230, 200, 130) if b["kind"] == WHOLE and g.random() < .12 else col(.3)
            if y > 2: p, q = at(x0 + (x1 - x0) * (.08 + .84 * u), y, k); dr.rectangle([p, q, p + 1.8, q + 2.2], fill=c)
    a = np.asarray(im.resize((w, h), Image.BOX)).astype(float); a[(np.asarray(im) == (1, 2, 3)).all(-1).reshape(h, s, w, s).mean((1, 3)) > .5] = -1; t[name] = a
    return [dict(p=[(p, y1, z), (q, y1, z), (q, y0, z), (p, y0, z)], uv=[(u, 0), (u + w / 4, 0), (u + w / 4, h - .1), (u, h - .1)], c=[(128,) * 3] * 4, image=name, flags=HOLES) for j in range(4) for p, q, u in ((MID - half + half * j / 2, MID - half + half * (j + 1) / 2, w / 4 * j),)]

def shapes():
    houses = plan(); near = sorted((b for b in houses if 66 < b["z0"] < FAR), key=lambda b: b["z0"]); far = [b for b in houses if b["z0"] >= FAR]; t = textures(); f, fires, clock = close(); f += faces(near); seen = look(f)
    for i, q in enumerate(f): q["seen"] = seen[:, i] > 0; q["flags"] = BOTH if q["both"] else 0
    solid = sorted((q for i, q in enumerate(f) if seen[:, i].max() >= FINE * LEAST), key=lambda q: q["p"][:, 2].min())
    solid += row(far, 440., "far", t)
    z = 870.; high = CAM + HOR * z / FO + 1; solid += [dict(p=[(x, high, z), (x + 360, high, z), (x + 360, CAM, z), (x, CAM, z)], uv=[(u, 0), (u + 128, 0), (u + 128, 127.9), (u, 127.9)], c=[(128,) * 3] * 4, image="sky", flags=0, through=True) for j in range(4) for x, u in ((MID - 720 + 360 * j, 128 * j),)]
    kept = {id(b) for b in near for q in solid if "seen" in q and b["z0"] - 6 <= q["p"][:, 2].min() <= b["z1"] and b["x0"] - 9 <= q["p"][:, 0].min() <= b["x1"]}; light, flames = [], []
    for x, z, w, h in sorted([((b["x0"] + b["x1"]) / 2, b["z0"], b["x1"] - b["x0"], b["h"]) for b in near if b["kind"] == BURNS and id(b) in kept] + fires, key=lambda q: -q[1]):
        big = min(w, 15)
        for to, image, half, lean, y0, y1, d, c in ((light, "smoke", .42 * w, 1.5 * w, h, h + 3.3 * w, .5, int(165 * np.exp(-(z + 1.5) / 900))), (light, "glow", .9 * w, 0, h - .8 * w, h + w, -1, 118), (flames, "flame0", .62 * big, 0, h - .6, h + 1.15 * big, 1.5, 128)):
            if to is light and (z > 120 or image == "smoke" and h < 95): continue                                # Far away only the flame is seen
            to.append(dict(p=[(x - half + lean, y1, z + d), (x + half + lean, y1, z + d), (x + half, y0, z + d), (x - half, y0, z + d)], uv=[(0, 0), (63.9, 0), (63.9, 63.9), (0, 63.9)], c=[(c,) * 3] * 4, image=image, flags=ADD | HOLES, through=True))
    for q in clock: q["flags"] = 0
    return t, solid, light, flames, clock

FLIGHT, LEAVES = 300, 90                              # Pictures that the plane takes, and when it comes
def plane():
    """An airliner that comes down burning, once in each crossing: (what is solid, smoke, flames), in metres around its middle; its nose looks to -x, and +z is away from us."""
    solid, smoke, flames = [], [], []; white = np.array((118., 116., 122.)); red = np.array((120., 34., 26.)); soot = np.array((38., 34., 34.))
    def face(p, c, both=False, image="plain", uv=None, flags=0, to=solid, **more): to.append(dict(p=np.array(p, float), c=np.clip(np.broadcast_to(np.array(c, float), (len(p), 3)), 0, 255), uv=uv or [(0, 0)] * len(p), image=image, flags=flags | (BOTH if both else 0), **more))
    n = 8; rings = [(-19.5, .5, -.5), (-17.6, 1.5, -.25), (-14.5, 2.15, 0), (8, 2.15, 0), (19, .5, 1.1)]
    at = lambda k, a: (rings[k][0], rings[k][2] + rings[k][1] * np.sin(a), rings[k][1] * np.cos(a)); tone = lambda k, a: (soot if k == 4 else white) * (.62 + .5 * max(0, np.sin(a)) + .15 * max(0, -np.cos(a)))
    for k in range(4):
        for i in range(n): a, b = 2 * np.pi * i / n, 2 * np.pi * (i + 1) / n; side = k == 2 and i in (3, 4); v = (0, 8) if i == 3 else (8, 15.9); u = (0, 127.9); face([at(k, a), at(k + 1, a), at(k + 1, b), at(k, b)], [tone(k, a), tone(k + 1, a), tone(k + 1, b), tone(k, b)], image="cabin" if side else "plain", uv=[(u[0], v[0]), (u[1], v[0]), (u[1], v[1]), (u[0], v[1])] if side else None)
    for s in (-1, 1):
        face([(-5, -.9, s * 1.8), (1.5, -.9, s * 1.8), (8.6, .3, s * 15.5), (6.4, .3, s * 15.5)], [white * .8, white * .8, white * .55, white * .55], True); face([(13.5, 1.3, s * .7), (17, 1.3, s * .7), (19.4, 1.9, s * 6.2), (17.6, 1.9, s * 6.2)], white * .6, True)
        x, y, z, l, q = -2.2, -2.2, s * 5.6, 4.4, 1.05                                     # An engine
        for i in range(6): a, b = np.pi * i / 3, np.pi * (i + 1) / 3; e = lambda v, a: (x + v, y + q * np.sin(a), z + q * np.cos(a)); face([e(0, a), e(l, a), e(l, b), e(0, b)], (soot * 1.6 if s < 0 else white) * (.55 + .4 * max(0, np.sin(a + .5))))
    face([(12.2, 1.6, 0), (17.5, 1.6, 0), (20.3, 8.3, 0), (17.4, 8.3, 0)], red, True)
    def trail(x0, x1, y0, y1, z, h0, h1, image, c, to): face([(x1, y1 - h1, z), (x1, y1 + h1, z), (x0, y0 + h0, z), (x0, y0 - h0, z)], (c,) * 3, True, image, [(0, 0), (63.9, 0), (63.9, 63.9), (0, 63.9)], ADD | HOLES, to, through=True)         # The flame's foot is in front
    trail(.4, 14, -2.2, -1, -5.7, .9, 3.4, "flame0", 128, flames); trail(7.5, 29, .2, 2.4, -1.3, 1.3, 5.2, "flame0", 128, flames); trail(4, 52, 0, 9, -2.6, 3.5, 9, "smoke", 200, smoke)
    face([(-9, 8, -5.8), (9, 8, -5.8), (9, -11, -5.8), (-9, -11, -5.8)], (96,) * 3, True, "glow", [(0, 0), (63.9, 0), (63.9, 63.9), (0, 63.9)], ADD | HOLES, smoke, through=True)
    return solid, smoke, flames
def flight():
    """For each picture the plane's matrix, 5 words, and where it is, 3, x from the middle of the screen: it rolls towards us, and its nose drops. It comes by right outside, nearer than any house."""
    out = []; fix = lambda v: int(round(v * 16384)) & 0xFFFF
    for k in range(FLIGHT):
        t = k / FLIGHT; roll = np.radians(24 + 26 * t + 3 * np.sin(k * .11)); pitch = np.radians(4 + 12 * t); yaw = np.radians(-16 + 30 * t); c, s = np.cos, np.sin
        m = np.array(((c(yaw), 0, s(yaw)), (0, 1, 0), (-s(yaw), 0, c(yaw)))) @ np.array(((c(pitch), -s(pitch), 0), (s(pitch), c(pitch), 0), (0, 0, 1))) @ np.array(((1, 0, 0), (0, c(roll), s(roll)), (0, -s(roll), c(roll))))
        a = [fix(v) for v in m.ravel()]; out += [a[0] << 16 | a[1], a[2] << 16 | a[3], a[4] << 16 | a[5], a[6] << 16 | a[7], a[8] << 16] + [int(round(v * UNIT * 256)) for v in (64 - 158 * t, 100 - 4 * t - 11 * t ** 2, 47 - 3 * t)]
    return out

FALL, FALLS, STRIKES = 200, 140, (90, 130)            # Pictures: the clock tower's fall, when it begins, and when the hands jump; on the way back
def place(m, at): a = [int(round(v * 16384)) & 0xFFFF for v in np.ravel(m)]; return [a[0] << 16 | a[1], a[2] << 16 | a[3], a[4] << 16 | a[5], a[6] << 16 | a[7], a[8] << 16] + [int(round(v * UNIT * 256)) for v in at]
def wreck():
    """On the way back the plane hangs in the steel frame, its tail out towards the walkway."""
    c, s = np.cos, np.sin; yaw, pitch, roll = np.radians((38, 24, 16)); m = np.array(((c(yaw), 0, s(yaw)), (0, 1, 0), (-s(yaw), 0, c(yaw)))) @ np.array(((c(pitch), -s(pitch), 0), (s(pitch), c(pitch), 0), (0, 0, 1))) @ np.array(((1, 0, 0), (0, c(roll), s(roll)), (0, -s(roll), c(roll))))
    return place(m, (47, 91, 57))
def fall():
    """The clock tower trembles, leans and falls to the left, the way he goes, past the windows and the wreck."""
    out = []
    for k in range(FALL):
        t = k / FALL; a = np.radians(.5 * np.sin(k * 1.3) * min(1, k / 40) * (t < .3) + 78 * max(0, (t - .18) / .82) ** 2.3); c, s = np.cos(a), np.sin(a); out += place(((c, -s, 0), (s, c, 0), (0, 0, 1)), (CLOCK[0], 0, CLOCK[1]))
    return out

def palette(t):
    """One for all: ({name: picture of numbers}, colours). Number 0 isn't drawn."""
    colors, out = [(0, 0, 0)], {}; light = [n for n in t if n.startswith("flame") or n in ("glow", "smoke")]
    for names, few in ((light, 48), (["sky"], 44), ([n for n in t if n not in light and n != "sky"], 160)):
        hole = lambda a: a.sum(-1) == 0 if names is light else (a < 0).any(-1)
        px = np.concatenate([np.clip(np.rint(t[n][~hole(t[n])]), 0, 255).astype(np.uint8) for n in names]); im = Image.fromarray(np.resize(px, (len(px) // 256 + 1, 256, 3)), "RGB").quantize(few, kmeans=2, dither=0)
        pal = np.array(im.getpalette()[:few * 3]).reshape(-1, 3); first = len(colors); colors += map(tuple, pal.tolist())
        for n in names: d = ((np.clip(t[n], 0, 255)[..., None, :] - pal) ** 2).sum(-1).argmin(-1) + first; d[hole(t[n])] = 0; out[n] = d.astype(np.uint8)
    return out, colors
def behind():
    """Each line's colour where there is no house: the sky, and the streets in the haze."""
    out = []
    for y in range(H):
        t = y / HOR
        if y < HOR: out.append((40 + 66 * t ** 2.2, 42 + 40 * t ** 2.4, 56 + 22 * t ** 2)); continue
        f = np.clip(FOG_MOST * (1 - FOG_FROM * (y - HOR + .5) / (CAM * FO)), 0, 1); out.append(np.array((40, 40, 46)) * (1 - f) + np.array(FOG) * f)
    return out

def write(put, words, say):
    t, solid, light, flames, clock = shapes(); numbers, colors = palette(t); image = {n: i for i, n in enumerate(t)}; rgb = lambda c: int(c[0]) << 16 | int(c[1]) << 8 | int(c[2]); assert all(image[f"flame{k}"] == image["flame0"] + k for k in range(4))
    data, place = bytearray(), []
    for n in t: a = numbers[n]; place.append((len(data), a.shape[1].bit_length() - 1, a.shape[0].bit_length() - 1)); data += a.tobytes(); data += bytes(-len(data) % 64)
    known, tris, seen, steps = {}, [], [], DOTS // STEP + 1; every = STEP // EACH
    wing, trail, burning = plane(); corner = lambda p, q, c: (*(round(float(v) * UNIT) for v in p), *(round(float(v) * 16) for v in q), *(int(round(float(v))) for v in c))
    for s in solid + light + flames:
        for z in zip(s["p"], s["uv"], s["c"]): known.setdefault((0, *corner(*z)), len(known))
    still = len(known)                                # The plane's own corners come after them: they have a matrix of their own
    for q in clock: [known.setdefault((2, *corner(*z)), len(known)) for z in zip(q["p"], q["uv"], q["c"])]
    foot = len(known)
    for s in clock + wing + solid + light + trail + flames + burning:
        at = []; mine = 2 if any(s is q for q in clock) else int(any(s is q for q in wing + trail + burning))
        for p, q, c in zip(s["p"], s["uv"], s["c"]):
            k = corner(p, q, c); assert all(abs(v) < 32768 for v in k[:3]) and all(0 <= v < 65536 for v in k[3:5]); at.append(known.setdefault((int(mine), *k), len(known)))
        if mine: from_ = [False] * steps                # Handed over by itself, while it is there
        elif "seen" in s:
            p = np.array(s["p"], float); side = abs(p[1, 0] - p[0, 0]) < .01 and not s["both"]; edge = p[0, 0] * DOTS / LONG             # A side is a line one dot wide when the camera passes it, which can be between two places
            from_ = [bool(s["seen"][max(0, k * every - 5):(k + 1) * every + 6].any()) or side and k * STEP - 2 * EACH < edge < (k + 1) * STEP + 2 * EACH for k in range(steps)]
        else: x = np.array([project(np.array(s["p"], float), a * LONG / DOTS)[:, 0] for a in range(0, DOTS + STEP + 1, EACH)]); from_ = [bool((x[k * every:(k + 1) * every + 1].max(1) > -2).any() and (x[k * every:(k + 1) * every + 1].min(1) < W + 2).any()) for k in range(steps)]
        for i in range(1, len(at) - 1): tris.append((s["flags"] | TEXTURE | at[i] << 11 | at[0], image[s["image"]] << 16 | at[i + 1] | (THROUGH if s.get("through") else 0))); seen.append(from_)
    first, runs = [], []
    for k in range(steps):
        mine = []; first.append(len(runs))
        for i in range(len(tris)):
            if not seen[i][k]: continue
            if mine and i == mine[-1][1]: mine[-1][1] = i + 1
            else: mine.append([i, i + 1])
        runs += [v for m in mine for v in m] + [0xFFFF]
    corners = list(known); base = put(bytes(data), 64); flame = len(tris) - 2 * len(flames + burning); count = lambda f: sum(len(q["p"]) - 2 for q in f); wings = count(clock + wing); trails = count(clock + wing + solid + light); assert all(image[f"dial{k}"] == image["dial0"] + k for k in range(3)); burn = len(tris) - count(burning); assert len(corners) <= 2048 and len(colors) <= 256
    w = [v for _, x, y, z, p, q, *c in corners for v in ((x & 0xFFFF) << 16 | y & 0xFFFF, (z & 0xFFFF) << 16, p << 16 | q, rgb(c))] + [v for a in tris for v in a] + flight() + wreck() + fall(); cut = min(65535, round(NEAREST * UNIT * 256)); begin = 65535 * cut / (256 * UNIT * FOG_FROM)          # The register has 16 bits: what is cut off begins nearer than what there is
    say("/* The city behind the walkway: charon_city.py describes it */")
    say("static const u32 CITY_TEXTURE[] = {" + ", ".join(f"TE_TEXTURE(0x{base + a:X}, {p}, {q})" for a, p, q in place) + "};"); say("static const u32 CITY_COLOR[] = {" + ", ".join(f"0x{rgb(c):06X}" for c in colors) + "};"); say("static const u32 CITY_LINE[] = {" + ", ".join(f"0x{rgb(c):06X}" for c in behind()) + "};")
    say(f"enum {{ CITY_CORNERS = {len(corners)}, CITY_TRIANGLES = {len(tris)}, CITY_FLAMES = {flame}, CITY_STEP = {STEP}, CITY_FOCAL = {FO}, CITY_LEVEL = {HOR}, CITY_UP = {round(CAM * UNIT * 256)}, CITY_NEAREST = {cut}, CITY_LONG = {round(LONG * UNIT * 256)}, CITY_DOTS = {DOTS}, CITY_STILL = {still}, CITY_FOOT = {foot}, CITY_CLOCK = {count(clock)}, CITY_DIALS = {count(clock) - 8}, CITY_FALL = {FALL}, CITY_FALLS = {FALLS}, CITY_STRIKES = {STRIKES[0]}, CITY_STRIKES_TO = {STRIKES[1]}, CITY_CLOCK_X = {round(CLOCK[0] * UNIT * 256)}, CITY_CLOCK_Z = {round(CLOCK[1] * UNIT * 256)}, CITY_WINGS = {wings}, CITY_TRAIL = {trails}, CITY_TRAIL_TO = {trails + count(trail)}, CITY_BURNING = {burn}, CITY_FLIGHT = {FLIGHT}, CITY_LEAVES = {LEAVES} }};")
    say(f"enum {{ CITY_FOG_FROM = {int(begin)}, CITY_FOG_STEP = {int(255 * FOG_MOST * 65536 / begin)} }};"); say(f"#define CITY_FOG 0x{int(255 * FOG_MOST) << 24 | rgb(FOG):08X}u")
    say("static const u16 CITY_SEEN[] = {" + ", ".join(map(str, first)) + "};         /* For each step of the camera where its runs begin */"); say("static const u16 CITY_RUN[] = {" + ", ".join(map(str, runs)) + "};          /* From and to of the triangles that can be seen; 65535 ends a step's */")
    say(f"#define CITY ((const u32 *)0x{put(words(w)):08X}u)        /* As BEHIND */")
    print(f"behind the walkway: {len(t)} textures, {len(data)} bytes, {len(colors)} colours, {len(corners)} corners, {len(tris)} triangles, at most {max(sum(s[k] for s in seen) for k in range(steps))} at once")
