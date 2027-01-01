# Author: Kyle D. Gilsdorf
"""The rides in the lift, for the triangle engine: the glass lift on the hospital's front, the city that burns, a pit in the street that the basement's
door is in, and who pays for the ride. The look is that of the scene lift in units/graphics/triangle_engine/scripts/triangle_engine_scenes.py.

write(put, words, say) puts the textures and, for each ride, a table of flat shapes into art.bin and their addresses into charon_art.h; charon_ride.h has
the camera, and draws what moves by itself: doors and flames. The table of a ride, in words:
    points      {x, y}, {z, 0} in 1/512 m, each point once: first those that stand still, then those that go up with the lift
    shapes      TRI_A's flags and in bits 2:0 how many corners; the texture, as TRI_B has it; {point 0, point 1}, {point 2, point 3}. What is solid comes first
    corners     {U, V} in 1/16 texel, RGB: of all shapes, one after the other. The engine keeps them, so they are written once a ride
Lengths here are in m: x to the right, y up from the street, z away from us. The floors are 3.5 high; the basement's is below the street.
"""
import math, os, sys
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../../../graphics/triangle_engine/scripts"))
import triangle_engine_scenes as ts, charon_styx, charon_hospital as gh
ink = ts.ink
TEXTURE, HOLES, ADD, BOTH, FRONT = 1 << 31, 1 << 28, 1 << 30, 1 << 29, 1 << 25
WX, WZ, TALL, PIT, DEEP, NEAR_ = .95, 5.5, 10.5, 4.2, -3.95, -4                 # The hospital's corner and height; the pit's right side, bottom and near end
LASTS, RISES = 156, (18, 118)                                                   # In 1/30 s; charon_ride.h has them too

def camera(ride, t):
    f = min(1, max(0, (t - RISES[0]) / (RISES[1] - RISES[0]))); f = f * f * (3 - 2 * f); up = 3.5 * (ride - 1) + .6 + 3.5 * f; yaw = .30 - .10 * f
    return up, (-5 * math.sin(yaw), up + 2.1, 5 - 5 * math.cos(yaw)), yaw

class Shapes:
    def __init__(self): self.solid, self.light = [], []
    def poly(self, points, colors, uv=None, image=None, flags=0, moves=0, rides=7):
        """Clockwise as seen. Kept for those rides that see it from somewhere, and not at all if none does."""
        p = np.array(points, float); c = np.clip(np.rint(np.broadcast_to(np.array(colors, float), (len(p), 3))), 0, 255).astype(int); seen = 0
        for ride in range(3):
            for t in range(0, LASTS + 1, 3):
                up, eye, yaw = camera(ride, t); q = p + np.outer([moves >> i & 1 for i in range(len(p))], (0, up, 0)) - eye; x, y, z = q[:, 0] * math.cos(yaw) - q[:, 2] * math.sin(yaw), q[:, 1], q[:, 0] * math.sin(yaw) + q[:, 2] * math.cos(yaw)
                if rides >> ride & 1 and (flags & BOTH or np.dot(np.cross(q[1] - q[0], q[2] - q[0]), q[0]) < 0) and (z > .5).any() and (118 * z + 260 * x > -500).any() and (202 * z - 260 * x > -500).any() and (44 * z - 260 * y > -500).any() and (196 * z + 260 * y > -500).any(): seen |= 1 << ride; break
        if seen: (self.light if flags & ADD else self.solid).append((flags | (TEXTURE if image is not None else 0) | seen << 8 | moves << 4 | len(p), image or 0, p, c, np.zeros((len(p), 2)) if uv is None else np.array(uv, float)))
    def box(self, x0, x1, y0, y1, z0, z1, c, flags=0, moves=0):
        c = np.array(c, float); q = lambda p, v: self.poly(p, np.minimum(c * v, 255), flags=flags | BOTH, moves=15 * moves)
        q([(x0, y1, z0), (x1, y1, z0), (x1, y0, z0), (x0, y0, z0)], 1); q([(x1, y1, z0), (x1, y1, z1), (x1, y0, z1), (x1, y0, z0)], .6); q([(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)], 1.35)
    def table(self, ride):
        """Its words, and how many points stand still, points, solid shapes, shapes and corners there are."""
        still, moving, shapes, corners, n = {}, {}, [], [], []
        for q in (self.solid, self.light):
            for flags, image, p, c, uv in q:
                if not flags >> 8 + ride & 1: continue
                s = np.rint(p * 512).astype(int); assert abs(s).max() < 32768
                shapes.append((flags & 0xFFC00007, image << 16, [(flags >> 4 + i & 1, (moving if flags >> 4 + i & 1 else still).setdefault(tuple(int(v) for v in s[i]), len(moving if flags >> 4 + i & 1 else still))) for i in range(len(p))]))
                for i in range(len(p)): corners += [int(uv[i][0] * 16) << 16 | int(uv[i][1] * 16), int(c[i][0]) << 16 | int(c[i][1]) << 8 | int(c[i][2])]
            n.append(len(shapes))
        out = [v for q in (still, moving) for x, y, z in q for v in ((x & 0xFFFF) << 16 | y & 0xFFFF, (z & 0xFFFF) << 16)]
        for a, b, p in shapes: k = [i + m * len(still) for m, i in (*p, p[-1])[:4]]; out += [a, b, k[0] << 16 | k[1], k[2] << 16 | k[3]]
        return out + corners, (len(still), len(still) + len(moving), *n, len(corners) // 2)

class Textures(ts.Texture):
    def __init__(self): super().__init__(); self.at = []
    def add(self, a): at, _ = super().add(a); self.at.append((at, a.shape[1].bit_length() - 1, a.shape[0].bit_length() - 1)); return len(self.at) - 1

def deep():
    """The hospital below the street: bare concrete, pipes, damp. And what holds the street back."""
    g = np.random.default_rng(12); out = []
    for pipes in (True, False):
        a = np.zeros((64, 64, 3), np.uint8); a[:] = (84, 88, 86); a[::32] = (66, 70, 70); a[:, ::32] = (66, 70, 70); a[1::32] = (98, 102, 98)
        for _ in range(9): x, y = int(g.integers(0, 60)), int(g.integers(4, 40)); a[y:y + int(g.integers(8, 24)), x:x + 2] = (66, 74, 66)
        for x, y in g.integers(2, 60, (12, 2)): a[y:y + 2, x:x + 2] = (66, 70, 70)
        if pipes:
            for y, m in ((8, "teal"), (15, "rust")): a[y:y + 4] = ink(m, 1); a[y] = ink(m, 2); a[y + 4] = (48, 50, 50); a[y - 1:y + 5, 20:24] = ink("steel", 0)
        out.append(a)
    return out

def shapes():
    tex, s = Textures(), Shapes(); g = np.random.default_rng(2); fire = [ink("fire", i) for i in (1, 2, 3)]; walls = [tex.add(ts.windows(g, c, fire)) for c in ((58, 44, 52), (72, 50, 48), (46, 42, 58))]
    a = np.zeros((64, 64, 3), np.uint8); a[:] = (38, 28, 34); a[:, 28:36] = (58, 44, 46); a[28:36] = (58, 44, 46); a[::8, 31:33] = ink("fire", 1); a[31:33, ::8] = ink("fire", 1); street = tex.add(a)
    front, _, sign, *number = ts.hospital(); front, sign = tex.add(front), tex.add(sign); b = number[0].copy(); b[2:30, 2:30] = (222, 228, 214)
    for y, row in enumerate(("##.", "#.#", "##.", "#.#", "##.")):
        for x, q in enumerate(row):
            if q == "#": b[6 + 4 * y:10 + 4 * y, 10 + 4 * x:14 + 4 * x] = ink("teal", 0)
    number = [tex.add(q) for q in (b, *number)]; cellar, earth = (tex.add(q) for q in deep())
    dim = lambda z, c: np.array(c) * max(.28, 1 - z / 75) + np.array((70, 22, 8)) * min(1, max(0, z) / 60)             # Far away is smoke
    def paid(name):                                                             # A maker's poster as a texture, and how much of it is one
        p = np.asarray(gh.poster(name))[..., :3]; h, w = p.shape[:2]; q = np.zeros((64, 128 if w <= 128 else 256, 3), np.uint8); q[:h, :w] = p; return tex.add(q), w, h
    def board(name, x, y, z, wide, bright=150):                                 # It faces the hospital; x and y are its middle
        im, w, h = paid(name); x0, x1, y0, y1 = x - wide / 2, x + wide / 2, y - wide * h / w / 2, y + wide * h / w / 2; s.poly([(x0, y1, z), (x1, y1, z), (x1, y0, z), (x0, y0, z)], (bright, bright, bright), [(0, 0), (w, 0), (w, h), (0, h)], im); return x0, x1, y0, y1
    xs = sorted({*range(-42, 43, 14), PIT}); zs = sorted({*range(-10, 61, 14), NEAR_, WZ})                             # The street, but for the pit
    for z0, z1 in zip(zs, zs[1:]):
        for x0, x1 in zip(xs, xs[1:]):
            if x1 <= PIT and x0 >= -14 and z0 >= NEAR_ and z1 <= WZ: continue
            u0, v0 = (x0 + 42) % 14 / 14 * 128, (z0 + 10) % 14 / 14 * 128; u1, v1 = u0 + (x1 - x0) / 14 * 128, v0 + (z1 - z0) / 14 * 128; c = [dim(z, (120, 120, 120)) for z in (z1, z0)]
            s.poly([(x0, 0, z1), (x1, 0, z1), (x1, 0, z0), (x0, 0, z0)], [c[0], c[0], c[1], c[1]], [(u0, v1), (u1, v1), (u1, v0), (u0, v0)], street)
    fires = []
    for x, z, w, d, h, k, burns in ts.city():
        if x - w / 2 < 1.5 and z - d / 2 < 16: continue                         # The hospital stands there
        x0, x1, z0, z1 = x - w / 2, x + w / 2, z - d / 2, z + d / 2; v = 8 * round(h * 1.6)
        for q, c, m in (([(x0, h, z0), (x1, h, z0), (x1, 0, z0), (x0, 0, z0)], 118, w), ([(x0, h, z1), (x0, h, z0), (x0, 0, z0), (x0, 0, z1)], 78, d), ([(x1, h, z0), (x1, h, z1), (x1, 0, z1), (x1, 0, z0)], 150, d)):
            low, high, u = dim(z, (c * 1.5, c * 1.05, c * .8)), dim(z, (c, c, c)), 8 * max(1, round(m * 1.6)); s.poly(q, [high, high, low, low], [(0, 0), (u, 0), (u, v), (0, v)], walls[k])
        s.poly([(x0, h, z1), (x1, h, z1), (x1, h, z0), (x0, h, z0)], dim(z, (44, 34, 40)))
        if burns:
            fires.append((x0, h, z0 + d * .5, w))
            for e in (-3, 3): s.poly([(x, h + 4.6, z0), (x + e, h, z0), (x, h, z0)], [(0, 0, 0), (0, 0, 0), (84, 28, 5)], flags=ADD | BOTH)
    c = (110, 112, 110); s.poly([(WX - 10.5, 0, WZ), (WX, 0, WZ), (WX, DEEP, WZ), (WX - 10.5, DEEP, WZ)], c, [(0, 0), (192, 0), (192, 72), (0, 72)], cellar)                                                      # The pit
    s.poly([(WX, 0, WZ), (PIT, 0, WZ), (PIT, DEEP, WZ), (WX, DEEP, WZ)], (92, 92, 92), [(0, 0), (60, 0), (60, 72), (0, 72)], earth)
    s.poly([(PIT, 0, WZ), (PIT, 0, NEAR_), (PIT, DEEP, NEAR_), (PIT, DEEP, WZ)], [(70, 70, 70), (40, 40, 40), (40, 40, 40), (70, 70, 70)], [(0, 0), (176, 0), (176, 72), (0, 72)], earth)
    s.poly([(WX - 10.5, DEEP, WZ), (PIT, DEEP, WZ), (PIT, DEEP, NEAR_), (WX - 10.5, DEEP, NEAR_)], (30, 32, 34)); s.box(WX, PIT + .15, 0, .10, WZ, WZ + .2, (120, 120, 112))
    x0, x1, y0, y1 = board("lethe2", 2.60, -1.45, WZ - .05, 2.9, 128)
    for k in range(3):                                                          # The hospital's front
        a, b = 3.5 * k, 3.5 * k + 3.5; c = np.array((128, 126, 128)) + np.array((30, 8, 0)) * (2 - k) / 2
        s.poly([(WX - 10.5, b, WZ), (WX, b, WZ), (WX, a, WZ), (WX - 10.5, a, WZ)], c, [(0, 0), (192, 0), (192, 64), (0, 64)], front)
        if k == 1: s.poly([(-2.3, b + .47, WZ - .03), (-.70, b + .47, WZ - .03), (-.70, b + .07, WZ - .03), (-2.3, b + .07, WZ - .03)], (150, 150, 150), [(0, 0), (128, 0), (128, 32), (0, 32)], sign)
    for k in range(-1, 3):                                                      # Each floor's number, and its door without what moves
        a = 3.5 * k; y = a + .6; face = lambda x0, x1, y0, y1, z, q: s.poly([(x0, y1, z), (x1, y1, z), (x1, y0, z), (x0, y0, z)], q)
        s.poly([(-1.08, a + 1.75, WZ - .02), (-.70, a + 1.75, WZ - .02), (-.70, a + 1.37, WZ - .02), (-1.08, a + 1.37, WZ - .02)], (128, 128, 128), [(0, 0), (32, 0), (32, 32), (0, 32)], number[k + 1])
        face(-.36, .36, y - .02, y + .98, WZ - .02, (54, 62, 68)); face(-.29, .29, y, y + .9, WZ - .03, [(120, 92, 50), (120, 92, 50), (250, 214, 140), (250, 214, 140)])
    for name, x, y, z, wide, foot in (("ker2", 6.6, 5.9, 11.5, 5.0, 0), ("lyssa2", 5.6, 9.3, 11.5, 4.4, 0)):                                                                                                          # Boards in the city
        x0, x1, y0, y1 = board(name, x, y, z, wide); s.box(x0 - .1, x1 + .1, y0 - .1, y1 + .1, z + .03, z + .2, (40, 34, 38))
        for q in (x0 + .5, x1 - .6): s.box(q, q + .12, foot, y0, z + .1, z + .2, (52, 44, 48))
    steel, light, x0, x1, z0, z1 = np.array(ink("steel", 0)) * 1.25, np.array(ink("steel", 1)), -.50, .50, 4.62, 5.40; low = DEEP
    for x in (-.62, .54): s.box(x, x + .08, low, TALL + .5, 5.24, 5.32, steel)                                         # Two rails, and what holds them to the wall
    for i in range(-5, int(TALL / .7)): [s.box(x - .02, x + .10, .25 + .7 * i, .33 + .7 * i, 5.30, WZ, light) for x in (-.62, .54)]
    for x in (-.05, .03): s.poly([(x, TALL + .3, 5.0), (x + .03, TALL + .3, 5.0), (x + .03, 1.06, 5.0), (x, 1.06, 5.0)], (20, 20, 24), flags=BOTH, moves=12)                                                          # Its cables: only their lower end goes up
    s.box(-.7, .7, TALL + .3, TALL + .5, 4.95, 5.2, steel); [s.box(x, x + .1, TALL + .1, TALL + .3, 4.95, 6.2, steel) for x in (-.7, .6)]
    box = lambda *q, flags=0: s.box(*q, flags=flags, moves=1); top = 1.06       # The cabin, from its floor up; its side to the wall is open
    for i in range(6): a, b = x0 + (x1 - x0) * i / 6, x0 + (x1 - x0) * (i + 1) / 6; s.poly([(a, 0, WZ - .05), (b, 0, WZ - .05), (b, 0, z0), (a, 0, z0)], light * (.75 if i % 2 else .62), moves=15)
    for x in (x0, x1 - .05): box(x, x + .05, 0, top, z1 - .05, z1, steel)
    box(x0, x0 + .03, .42, .46, z0, z1, light)
    for x in (x0, x1 - .05): box(x, x + .05, 0, top, z0, z0 + .05, light, flags=FRONT)                                 # What is in front of him
    box(x0, x1, .36, .40, z0, z0 + .03, light, flags=FRONT); box(x0 - .03, x1 + .03, -.12, .02, z0 - .02, z0, light, flags=FRONT); box(x1, x1 + .03, -.12, .02, z0, z1, light, flags=FRONT)
    box(x0 - .03, x1 + .03, top, top + .1, z0 - .03, z1 + .03, light, flags=FRONT); box(-.13, .13, top + .1, top + .18, 4.9, 5.12, steel, flags=FRONT)
    for x in (x0, x1): s.poly([(x, top, z1), (x, top, z0), (x, 0, z0), (x, 0, z1)], (12, 30, 32), flags=ADD | BOTH, moves=15)                                                                                         # Glass
    return tex, s, fires

def write(put, words, say):
    tex, s, fires = shapes(); rgb = lambda c: int(c[0]) << 16 | int(c[1]) << 8 | int(c[2]); water, tags, (poster, wet, street) = charon_styx.river(tex, Shapes, TEXTURE, ADD, BOTH); at = put(bytes(tex.data), 64); rides = [s.table(r) for r in range(3)] + [water.table(0)]
    say("/* The rides in the lift: charon_ride.py describes these */")
    say("static const u32 RIDE_TEXTURE[] = {" + ", ".join(f"TE_TEXTURE(0x{at + a:X}, {w}, {h})" for a, w, h in tex.at) + "};"); say("static const u32 RIDE_COLOR[] = {" + ", ".join(f"0x{rgb(c):06X}" for c in tex.pal) + "};")
    back = ts.shades((0, (12, 8, 16)), (60, (44, 14, 24)), (110, (128, 38, 22)), (150, (226, 112, 38)), (240, (120, 40, 24))); say("static const u32 RIDE_BACK[] = {" + ", ".join(f"0x{rgb(np.rint(c)):06X}" for c in back) + "};")
    say("/* Of each ride: where its table is, how many points stand still, points, solid shapes, shapes, corners, and which fires it sees */")
    def sees(ride, f):                                                          # As far as a flame gets, and the lens
        for t in range(0, LASTS + 1, 2):
            up, eye, yaw = camera(ride, t); p = np.array([(x, y, f[2]) for x in (f[0], f[0] + f[3]) for y in (f[1], f[1] + 1.9)]) - eye; x, z = p[:, 0] * math.cos(yaw) - p[:, 2] * math.sin(yaw), p[:, 0] * math.sin(yaw) + p[:, 2] * math.cos(yaw)
            if (z > .5).any() and (118 * z + 260 * x > 0).any() and (202 * z - 260 * x > 0).any() and (44 * z - 260 * p[:, 1] > 0).any() and (196 * z + 260 * p[:, 1] > 0).any(): return True
        return False
    seen = [sum(1 << i for i, f in enumerate(fires) if sees(r, f)) for r in range(3)] + [0]; say("static const struct { const u32 *table; u16 still, points, solid, shapes, corners; u32 fires; } RIDE[4] = {        /* The last is the river Styx */")
    for (q, n), f in zip(rides, seen): say(f"    {{ (const u32 *)0x{put(words(q)):08X}u, {', '.join(map(str, n))}, 0x{f:X} }},")
    say("};"); say(f"enum {{ RIDE_POINTS = {max(n[1] for _, n in rides)}, RIDE_SHAPES = {max(n[3] for _, n in rides)} }};"); assert len(fires) <= 32 and max(n[4] + 9 * f.bit_count() for (_, n), f in zip(rides, seen)) <= 1900
    say(f"enum {{ RIDE_DOOR_0 = 0x{rgb(ink('teal', 1)):06X}, RIDE_DOOR_1 = 0x{rgb(ink('teal', 2)):06X} }};")
    say("/* What burns: the roof's left side, height, depth, width, in 1/512 m */"); say("static const s16 RIDE_FIRE[][4] = {" + ", ".join("{%s}" % ", ".join(str(round(512 * v)) for v in f) for f in fires) + "};")
    say(f"enum {{ RIDE_LASTS = {2 * LASTS}, RIDE_RISES = {2 * RISES[0]}, RIDE_THERE = {2 * RISES[1]} }};")
    say("/* The Styx, charon_styx.py: which of its shapes belong to which pipe, the first of the five makers' posters, and what each pours away */"); say(f"static const u8 STYX_PIPE[] = {{{', '.join(map(str, tags))}}};"); say(f"enum {{ STYX_POSTER = {poster}, STYX_WATER = {wet}, STYX_STREET = {street} }};        /* STREET: the address of all five, seen on the second crossing */"); say("static const u32 STYX_POURS[5] = {" + ", ".join(f"0x{rgb(c):06X}" for _, c in charon_styx.POURS) + "};")
    say("static const u32 STYX_BACK[] = {" + ", ".join(f"0x{rgb(np.rint(c)):06X}" for c in ts.shades((0, (6, 5, 12)), (60, (0, 0, 0)), (240, (0, 0, 0)))) + "};")
    print(f"the rides: {len(tex.at)} textures, {len(tex.data)} bytes, {len(tex.pal)} colours; of each: points that stand still, points, solid shapes, shapes, corners {[n for _, n in rides]}, fires {[f.bit_count() for f in seen]}")
