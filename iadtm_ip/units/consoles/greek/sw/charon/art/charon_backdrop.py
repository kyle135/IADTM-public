# Author: Kyle D. Gilsdorf
"""What is behind the road, in space, for the triangle engine at 640 x 480: the houses, the gaps between them, the bridge's way
to the railway, its train, the city.

write(put, words, say, layers) puts textures and tables into art.bin and their addresses into charon_art.h; charon_backdrop.h has the camera.
All is in dots, two to a unit of the map: x along the street, y up from the foot of the fronts, z away from us, 0 at the fronts. At z = 0 a dot is a dot
of the sprites, so a front stands on the pavement as its picture did.
"""
import numpy as np
import charon_road as road, charon_street as st
from charon_ride import TEXTURE, HOLES, ADD, BOTH
AWAY = 600                                            # From the camera to the fronts
RAIL_Z, RAIL_Y = 370, 184                             # Where the railway is, and how high its wheels
HOUSES = [(*h, wall, deep) for h, wall, deep in zip(road.HOUSES, ("brick", "stone", "brick", "brick", "soot", "stone"), (230, 320, 220, 240, 300, 230))]     # From, to, how high; its sides, how deep it is
BURNS = 4                                             # This one is on fire
TONGUES = 4                                           # Pictures of its flames
CARRIAGES = 8
EYE = 372                                             # The highest the camera gets
LAYERS = 107, 116, 128                                    # The nearest row is cut at these heights: what is below is left out while the railway hides it
FOOT = 0, 243, 520                                    # Where the city's rows begin: what is lower the row before hides
FLAME = (34, 10, 3), (78, 24, 8), (140, 52, 14), (196, 98, 30), (226, 160, 78)       # Added to what is behind them
GROUND = 14, 15, 21                                   # As good as black: what is behind all

def noise(r, h, w, size):
    """Smooth, without a seam, about 0."""
    a = r.normal(size=(h, w)); f = np.fft.rfft2(a); y, x = np.fft.fftfreq(h)[:, None], np.fft.rfftfreq(w)[None]; a = np.fft.irfft2(f * np.exp(-(x * x + y * y) * (size * 4) ** 2), (h, w)); return (a - a.mean()) / a.std()

def brick(r, h, w, c, step=(6, 14)):
    y, x = np.mgrid[0:h, 0:w]; row = y // step[0]; x = x + row % 2 * (step[1] // 2); a = np.array(c, float) * (.9 + .16 * r.random((h, w // 2 + 2))[row, x // step[1] % (w // 2)])[..., None] * (1 + .05 * r.normal(size=(h, w)) + .10 * noise(r, h, w, 9))[..., None]
    a[(y % step[0] == 0) | (x % step[1] == 0)] *= .55; return a

def pane(a, x, y, w, h, lit):
    """A window in a side wall, seen so much from the side that little of it shows."""
    a[y - 3:y + h + 4, x - 3:x + w + 3] = (70, 70, 74); a[y:y + h, x:x + w] = (24, 30, 42) if not lit else np.linspace((226, 176, 92), (150, 96, 44), h)[:, None]; a[y:y + h, x + w // 2 - 1:x + w // 2 + 1] = (44, 42, 44); a[y + h // 2:y + h // 2 + 2, x:x + w] = (44, 42, 44); a[y + h + 1:y + h + 4, x - 5:x + w + 5] = (88, 88, 92)

def city(r, far, h=256, w=256):
    """Fronts of a row of the city: far 0 to 2. The farther, the more of the low cloud is before it."""
    y, x = np.mgrid[0:h, 0:w]; c = np.array((34, 36, 50)) * (.9 - .12 * far); a = np.broadcast_to(c, (h, w, 3)).copy() * (1 + .05 * noise(r, h, w, 6))[..., None]; on = r.random((h // 12 + 1, w // 10 + 1)); k = on[y // 12, x // 10]; q = (x % 10 > 4) & (y % 12 > 5); a[q] = np.array((22, 25, 38)); tone = r.random(on.shape)[y // 12, x // 10][..., None]
    a[q & (k < .24)] = (np.array((236, 176, 92)) * (1 - tone) + np.array((180, 168, 132)) * tone)[q & (k < .24)] * (.95 - .12 * far); a[q & (k > .985)] = (110, 150, 168); a[:3] = np.array((62, 64, 78)); a[(x % 64 == 0) | (y % 48 == 47)] *= .8; fog = .16 + .17 * far; return a * (1 - fog) + np.array((58, 62, 78)) * fog

class Space:
    """Corners and triangles, with an own matrix for each group."""
    def __init__(self, white): self.white = white; self.corners, self.triangles, self.runs = [], [], []; self.layers, self.layer, self.known = [], 0, {}
    def into(self, n): self.layer = n                 # What comes now belongs to a layer that may be left out, 1 on; 0: to none
    def begin(self): self.known = {}; self.runs.append([len(self.corners), 0, len(self.triangles), 0])
    def end(self): self.runs[-1][1], self.runs[-1][3] = len(self.corners), len(self.triangles)
    def face(self, p, c, image=None, uv=None, flags=0):
        """Four corners, clockwise as seen; c: how bright, 128 as it is, one for all or one for each."""
        at = []; c = np.clip(np.rint(np.broadcast_to(np.array(c, float).reshape(-1, 3) if np.ndim(c) else np.full((1, 3), float(c)), (4, 3))), 0, 255).astype(int); uv = uv or [(0, 0)] * 4
        if image is None: image, c = self.white, c // 2         # One colour: a white texture, so that the palette tints it too
        for (x, y, z), (u, v), q in zip(p, uv, c): assert max(map(abs, (x, y, z))) < 32768 and 0 <= u < 4096 and 0 <= v < 4096; q = (round(x), round(y), round(z), round(u * 16), round(v * 16), *map(int, q)); new = q not in self.known; at.append(self.known.setdefault(q, len(self.corners))); self.corners.extend([q] * new)
        for i in (1, 2): (self.layers if self.layer else self.triangles).append((flags | TEXTURE, image, at[0], at[i], at[i + 1]) + (self.layer,) * (self.layer > 0))
    def front(self, x0, x1, y0, y1, z, c, image=None, uv=(0, 0, 0, 0), flags=0): u0, u1, v0, v1 = uv; self.face([(x0, y1, z), (x1, y1, z), (x1, y0, z), (x0, y0, z)], c, image, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)], flags)
    def top(self, x0, x1, y, z0, z1, c, image=None, uv=(0, 0, 0, 0)): u0, u1, v0, v1 = uv; self.face([(x0, y, z1), (x1, y, z1), (x1, y, z0), (x0, y, z0)], c, image, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)])
    def left(self, x, y0, y1, z0, z1, c, image=None, uv=(0, 0, 0, 0)): u0, u1, v0, v1 = uv; self.face([(x, y1, z1), (x, y1, z0), (x, y0, z0), (x, y0, z1)], c, image, [(u1, v0), (u0, v0), (u0, v1), (u1, v1)])      # A side that looks to the left; u from the front on
    def right(self, x, y0, y1, z0, z1, c, image=None, uv=(0, 0, 0, 0)): u0, u1, v0, v1 = uv; self.face([(x, y1, z0), (x, y1, z1), (x, y0, z1), (x, y0, z0)], c, image, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)])
    def box(self, x0, x1, y0, y1, z0, z1, c): c = np.array(c, float); self.front(x0, x1, y0, y1, z0, c); self.left(x0, y0, y1, z0, z1, c * .62); self.right(x1, y0, y1, z0, z1, c * .7); self.top(x0, x1, y1, z0, z1, c * 1.25)

def textures(layers):
    """{name: a picture of 2^n by 2^m}: the road's own ones in its own colours, the others in what is left of 255."""
    r = np.random.default_rng(21); own = {}; rgb = lambda n: np.asarray(layers[n][0])[..., :3]; house = rgb("house")
    for i, (x0, x1, h, *_) in enumerate(HOUSES): a = np.zeros((256 if h > 128 else 128, 512 if x1 - x0 > 256 else 256, 3), np.uint8); a[:h, :x1 - x0] = house[-h:, x0:x1]; own[f"front{i}"] = a
    for n in ("train", "burn0", "burn1", "burn2", "burn3"): p = rgb(n); a = np.zeros((128, 256, 3), np.uint8); a[:p.shape[0], :p.shape[1]] = p; own[n] = a
    new = {}; a = brick(r, 256, 256, (82, 50, 42)); new["brick"] = a
    y = np.mgrid[0:256, 0:256][0]; n = np.clip(1.25 - y / 110 + .25 * noise(r, 256, 256, 12), 0, .85)[..., None]; new["soot"] = brick(r, 256, 256, (84, 54, 45)) * (1 - n) + np.array((16, 14, 15)) * n      # Black where the fire comes out
    a = np.array((92, 91, 90)) * (1 + .07 * r.normal(size=(256, 256)) + .12 * noise(r, 256, 256, 7))[..., None]; y, x = np.mgrid[0:256, 0:256]; a[y % 32 == 0] *= .6; a[(x + y // 32 % 2 * 24) % 48 == 0] *= .7
    for k, u in enumerate((24, 92, 168)): pane(a, u, 18, 30, 36, k != 1); pane(a, u, 84, 30, 36, k == 1)
    new["stone"] = a
    a = np.array((47, 48, 53)) * (1 + .10 * r.normal(size=(128, 128)) + .14 * noise(r, 128, 128, 6))[..., None]; a[:, ::64] *= .7; a[::43] *= .75; new["roof"] = a
    g = road.girder(176, 24).copy(); a = np.zeros((32, 128, 3)); a[:24] = g[:24, :128]; a = np.zeros((32, 256, 3)); q = road.girder(264, 24); a[:24] = q[:, :256]; new["girder"] = a
    q = road.track(256, 128); new["track"] = q * (.74, .78, .88)
    for far in range(3): new[f"city{far}"] = city(r, far)
    n = np.clip(noise(r, 128, 512, 9) * .30 + .35, 0, 1)[..., None] * np.linspace(1, .55, 128)[:, None, None]; new["cloud"] = np.array((30, 33, 46)) * (1 - n) + np.array((74, 78, 94)) * n
    from PIL import Image
    k = len(np.unique(np.concatenate([a.reshape(-1, 3) for a in own.values()]), axis=0)); new = {n: np.clip(np.rint(a), 0, 255).astype(np.uint8) for n, a in new.items()}; fitted = {}; grey = "stone", "roof", "girder"
    for names, few in ((grey, 34), ([n for n in new if n not in grey], 250 - k - 34 - len(FLAME))):                      # Apart, or the city's blue and the bricks' red take the grey's place
        flat = np.concatenate([new[n].reshape(-1, 3) for n in names]); pal = Image.fromarray(flat[:len(flat) // 512 * 512].reshape(-1, 512, 3), "RGB").quantize(few, kmeans=3, dither=0); fitted.update({n: np.asarray(Image.fromarray(new[n], "RGB").quantize(palette=pal, dither=0).convert("RGB")) for n in names})
    y, x = np.mgrid[0:64, 0:64]; a = np.zeros((64, 64, 3), np.uint8); a[:] = (1, 2, 3); a[(x % 6 < 1) | (np.abs(y - 3) < 2)] = (52, 54, 62); fitted["fence"] = a
    n = noise(r, 64, 128, 2.2); n = n * .55 + noise(r, 64, 128, 5) * .6; y, x = np.mgrid[0:64, 0:128]                            # Flames: a cloud that rises by a quarter of its height from picture to picture
    for k in range(TONGUES):
        f = (y / 64) * 1.5 - .62 + .42 * np.roll(n, -k * 64 // TONGUES, 0) - .9 * np.clip(np.abs(x - 63.5) / 64 - .55, 0, 1) * 2; a = np.zeros((64, 128, 3), np.uint8); a[:] = (1, 2, 3)
        for least, c in zip((.0, .16, .34, .54, .76), FLAME): a[f > least] = c
        fitted[f"flame{k}"] = a
    fitted["white"] = np.full((8, 8, 3), 255, np.uint8)
    return {**own, **fitted}

def space(image):
    s = Space(image["white"]); r = np.random.default_rng(5); s.begin()
    fires = []
    for i, (x0, x1, h, wall, deep) in enumerate(HOUSES):
        first, last = i == 0, i == len(HOUSES) - 1; l, e = x0 - 500 * first, x1 + 500 * last; roof, warm = image["roof"], np.array((1.5, 1.0, .7)) if i == BURNS else 1       # At its ends the street goes on
        s.front(x0, x1, 0, h, 0, 128, image[f"front{i}"], (0, x1 - x0, 0, h))
        if first: s.front(l, x0, 0, h, 0, 70, image[wall], (0, 250, 0, h))
        if last: s.front(x1, e, 0, h, 0, 70, image[wall], (0, 250, 0, h))
        for a, b, c in ((x0, x1, [[150] * 3] * 2 + [[120] * 3] * 2),) + ((l, x0, 120),) * first + ((x1, e, 120),) * last:
            if i == BURNS: [s.top(u, v, h - 7, y, z, 130, roof, (0, (v - u) / 1.6, 0, (z - y) / 1.6)) for u, v, y, z in ((a, b, 6, 40), (a, b, 220, deep), (a, a + 90, 40, 220), (b - 70, b, 40, 220))]; continue         # Around the hole
            s.top(a, b, h - 7, 6, deep, c, roof, (0, (b - a) / 1.6, 0, deep / 1.6))
        s.top(l, e, h, 0, 6, (78, 80, 84))           # The parapet; the high houses have none at the back, where the railway and the city already cost the line enough
        if h < 190: s.front(l, e, h - 7, h, deep - 6, (40, 41, 46)); s.top(l, e, h, deep - 6, deep, (70, 72, 78))
        if not last: s.left(x1 - 6, h - 7, h, 6, deep - 6, (36, 37, 42)); s.top(x1 - 6, x1, h, 6, deep - 6, (74, 76, 81)); s.right(x1, 0, h, 0, deep, np.array([[92] * 3, [62] * 3, [30] * 3, [64] * 3]) * warm, image[wall], (0, min(deep, 250), 0, h))
        if not first: s.right(x0 + 6, h - 7, h, 6, deep - 6, (40, 41, 46)); s.top(x0, x0 + 6, h, 6, deep - 6, (74, 76, 81)); s.left(x0, 0, h, 0, deep, np.array([[62] * 3, [108] * 3, [70] * 3, [32] * 3]) * warm, image[wall], (0, min(deep, 250), 0, h))
        unit = lambda x, z, w, d, t, c: ([s.box(x, x + w, h - 7, h - 7 + t, z, z + d, c)], [s.front(x + 3, x + w - 10, h - 3 + q, h - 1 + q, z - 1, (34, 35, 40)) for q in (2, 7, 12)])           # For the air, with slits
        def chimney(x, z): s.box(x, x + 30, h - 7, h + 33, z, z + 30, (92, 64, 46)); s.top(x + 4, x + 26, h + 34, z + 4, z + 26, (20, 18, 20))
        def aerial(x, z): s.box(x, x + 6, h - 7, h + 62, z, z + 6, (70, 72, 78)); s.box(x - 14, x + 20, h + 48, h + 51, z + 1, z + 5, (64, 66, 72)); s.box(x - 18, x + 24, h + 34, h + 37, z + 1, z + 5, (64, 66, 72))
        def tank(x, z):                               # Water, on legs
            for a in (0, 40): s.box(x + a, x + a + 5, h - 7, h + 22, z, z + 5, (58, 54, 52))
            s.box(x - 4, x + 50, h + 22, h + 66, z - 4, z + 40, (86, 62, 48)); s.front(x - 4, x + 50, h + 34, h + 37, z - 5, (40, 34, 32)); s.front(x - 4, x + 50, h + 52, h + 55, z - 5, (40, 34, 32))
        def door(x, z): s.box(x, x + 54, h - 7, h + 34, z, z + 60, (74, 73, 74)); s.front(x + 16, x + 38, h - 7, h + 24, z - 1, (30, 28, 30))                                                       # Where the stairs come out
        if i == 0: unit(x0 + 40, 70, 46, 40, 20, (84, 88, 92)); chimney(x0 + 150, 120); unit(x0 + 262, 60, 58, 44, 22, (76, 80, 86)); s.box(x0 + 290, x0 + 306, h + 15, h + 19, 72, 90, (52, 54, 60)); aerial(x0 + 210, 150)
        if i == 1: door(x0 + 60, 110); tank(x0 + 190, 150); unit(x0 + 290, 70, 50, 40, 20, (84, 88, 92))
        if i == 2: unit(x0 + 24, 70, 46, 40, 20, (76, 80, 86)); chimney(x0 + 120, 130)
        if i == 3: unit(x0 + 30, 60, 58, 44, 22, (84, 88, 92)); s.box(x0 + 120, x0 + 138, h - 7, h + 44, 90, 108, (96, 98, 102)); s.top(x0 + 123, x0 + 135, h + 45, 93, 105, (18, 17, 18)); unit(x0 + 190, 110, 46, 40, 20, (76, 80, 86)); aerial(x0 + 160, 170)
        if i == 4:                                    # Its roof has fallen in, and it burns in there
            s.top(x0 + 90, x0 + 290, h - 6, 40, 220, [(150, 54, 16)] * 2 + [(255, 150, 60)] * 2); chimney(x0 + 20, 120)
            for a, b, z in ((104, 112, 90), (176, 184, 60), (246, 253, 110)): s.box(x0 + a, x0 + b, h - 7, h + 12 + a % 17, z, z + 50, (30, 22, 20))                                 # What is left of the beams
            fires += [(x0 + 184, x0 + 296, h - 8, h + 92, 190), (x0 + 84, x0 + 190, h - 8, h + 70, 100)]
        if i == 5: unit(x0 + 30, 80, 46, 40, 20, (84, 88, 92)); door(x0 + 130, 110)
    for (_, x0, _, _, deep), (x1, _, _, _, more) in zip(HOUSES, HOUSES[1:]):                                                             # The gaps
        back = max(deep, more); wide = x1 - x0
        if wide < 99: s.top(x0, x1, 0, 0, back, [(10, 10, 14)] * 2 + [(34, 32, 36)] * 2); s.front(x0, x1, 0, 42, 40, 128, image["fence"], (0, wide, 0, 42), HOLES); continue
        s.top(x0, x1, 0, 0, RAIL_Z, [[56] * 3] * 2 + [[108] * 3] * 2, image["roof"], (0, 127, 0, 250)); s.front(x0, x1, 0, 42, 12, 128, image["fence"], (0, wide, 0, 42), HOLES)            # A yard, with the bridge above it
        s.box(x0 + 52, x0 + 142, 0, 44, 170, 220, (96, 50, 34)); [s.front(x0 + 52 + q, x0 + 54 + q, 2, 42, 169, (52, 28, 22)) for q in range(10, 90, 13)]; s.box(x0 + 154, x0 + 176, 0, 26, 110, 128, (58, 70, 66)); s.box(x0 + 22, x0 + 40, 0, 24, 90, 106, (70, 52, 42))
        b0, b1 = road.BRIDGE; high = st.WALL - road.RAIL  # Its sprite begins at the fronts, this is the way from there to the railway
        deck = lambda x, y, to: [(x, high - y, 0), (x, RAIL_Y - y, to)]
        (p, q), (u, v) = deck(b0, 0, RAIL_Z + 30), deck(b1, 0, RAIL_Z + 30); s.face([q, v, u, p], [[96] * 3] * 2 + [[128] * 3] * 2, image["track"], [(0, 0), (127.9, 0), (127.9, 255.9), (0, 255.9)])
        for x, left in ((b0, 1), (b1, 0)):
            (p, q), (u, v) = deck(x, 0, RAIL_Z), deck(x, 24, RAIL_Z); s.face([q, p, u, v] if left else [p, q, v, u], 110 if left else 80, image["girder"], [(255.9, 0), (0, 0), (0, 24), (255.9, 24)] if left else [(0, 0), (255.9, 0), (255.9, 24), (0, 24)])
        for x in (b0 + 6, b1 - 20): s.box(x, x + 14, 0, high - 50, 200, 214, (56, 58, 62))
    for x in range(-600, 2800, 512): s.front(x, x + 512, RAIL_Y - 40, RAIL_Y, RAIL_Z, 128, image["girder"], (0, 255.9, 0, 24)); s.top(x, x + 512, RAIL_Y, RAIL_Z, RAIL_Z + 30, (66, 68, 74))       # The railway
    a = -600; hidden = [(x0 + 60, x1 - 60) for x0, x1, h, *_ in HOUSES if h > 190] + [(2800, 2800)]                             # The wall under it: what the city's rows leave out is behind it. Behind the high houses nobody ever sees it
    for b, c in hidden:
        n = max(1, round((b - a) / 500)); [s.front(a + (b - a) * k / n, a + (b - a) * (k + 1) / n, 0, RAIL_Y - 38, RAIL_Z + 40, [[58] * 3] * 2 + [[34] * 3] * 2, image["stone"], (0, (b - a) / n / 2, 126, 200)) for k in range(n)]; a = c
    for x in range(-560, 2800, 256): s.front(x, x + 22, 0, RAIL_Y - 40, RAIL_Z + 20, [(54, 56, 60)] * 2 + [(22, 23, 28)] * 2)
    for far, (z, wide, deep, low, high) in enumerate(((820, (170, 330), 40, 285, 345), (1500, (260, 480), 90, 470, 610))):                                  # Two rows with sides and roofs, and one that is flat
        x = -1100 - 500 * far
        while x < 3100 + 700 * far:
            w, h = int(r.uniform(*wide)), int(r.uniform(low, high)); u = float(r.integers(0, 12) * 10); v = float(r.integers(0, 8) * 12); k = 1.9 + .9 * far; z0 = z + int(r.integers(0, 21 if far == 0 else 90)); i = image[f"city{far}"]; light = [124, 124, 124]; foot = 62; y0 = FOOT[far] if far else RAIL_Y - (EYE - RAIL_Y) * (z0 + deep - RAIL_Z - 30) // (AWAY + RAIL_Z + 30)
            lay = [y0] + list(LAYERS) * (far == 0) + [h]; at = lambda y: (h - y) / k + v; mix = lambda hi, lo, y: [lo + (hi - lo) * (y - y0) / (h - y0)] * 3; left, right = x + w >= 500, x <= 1300         # Only the sides that can be seen
            for n, (a, b) in enumerate(zip(lay, lay[1:])):
                s.into(len(lay) - 2 - n)
                s.front(x, x + w, a, b, z0, [mix(124, foot, b)] * 2 + [mix(124, foot, a)] * 2, i, (u, u + w / k, at(b), at(a))); side = [mix(88, 44, b)] * 2 + [mix(88, 44, a)] * 2
                if left: s.left(x, a, b, z0, z0 + deep, side, i, (u, u + deep / k, at(b), at(a)))
                if right: s.right(x + w, a, b, z0, z0 + deep, side, i, (u, u + deep / k, at(b), at(a)))
            s.into(0)
            s.top(x, x + w, h, z0, z0 + deep, (38 + 8 * far, 41 + 8 * far, 54 + 10 * far)); x += w + int(r.uniform(4, 24))
    x = -2600
    while x < 5200: w, h = int(r.uniform(380, 700)), int(r.uniform(700, 1150)); u = float(r.integers(0, 12) * 10); s.front(x, x + w, FOOT[2], h, 2600 + int(r.integers(0, 90)), 120, image["city2"], (u, u + w / 3.8, 0, (h - FOOT[2]) / 3.8)); x += w
    for x in range(-5000, 8000, 4096): s.front(x, x + 4096, 850, 2000, 4200, 128, image["cloud"], (0, 511.9, 0, 127.9))
    s.first = []                                      # Where in the list the layers begin, the upmost first
    for n in range(1, len(LAYERS) + 1): s.first.append(len(s.triangles)); s.triangles += [t[:5] for t in s.layers if t[5] == n]
    solid = len(s.triangles)          # The upper layer, then the lower one
    for x0, x1, y0, y1, z in fires: s.front(x0, x1, y0, y1, z, 128, image["flame0"], (0, 127.9, 0, 63.9), HOLES | ADD)       # Light comes after all that is solid, the farther first
    s.end(); s.begin()                                # The train: each carriage as large as its picture was before the houses
    k = (AWAY + RAIL_Z + 30) / AWAY; [s.front(-212 * i * k, (208 - 212 * i) * k, 0, 66 * k, RAIL_Z + 30, 128, image["train"], (0, 208, 0, 66)) for i in range(CARRIAGES)]; s.end(); s.solid = solid; s.flame = image["flame0"]; return s

STEP = 32                                             # The street in steps of so many dots, and what the camera can see from each
LEFT = 64                                             # The first begins so far to the left of 0
SPARE = 16                                            # Dots: what is rounded, and the sway on Lethe
EYES = 180, 400                                       # The camera is never lower or higher
def seen(s, n, far=2200):
    """For each step of the camera the runs of the first n triangles that it can see at the smallest zoom, 1: (where each step's begin, all runs).

    A corner is beside the screen if it is more than 320 dots from the middle, which are 320 (AWAY + z) / AWAY in the street. A triangle is out of
    sight if all its corners are beyond the same edge, or if it shows its back to the camera from everywhere in the step. A gap of up to 2 triangles isn't worth a run of its own.
    """
    c = np.array([q[:3] for q in s.corners], float); half = (320 + SPARE) * (AWAY + c[:, 2]) / AWAY; t = np.array([q[2:5] for q in s.triangles[:n]])
    low, high = (c[:, 0] - half)[t].min(1), (c[:, 0] + half)[t].max(1); first, runs = [], []
    p, q, r = (c[t[:, k]] for k in range(3)); away = np.cross(q - p, r - p); both = np.array([bool(v[0] & BOTH) for v in s.triangles[:n]])
    back = lambda x, y: ((np.array((x, y, -AWAY)) - p) * away).sum(1) <= 0      # Corners are clockwise as seen. This grows evenly with x and y, so the corners of where the camera can be are enough
    for at in range(-LEFT, far, STEP):
        first.append(len(runs)); mine = []
        hides = np.logical_and.reduce([back(x, y) for x in (at - 1, at + STEP + 1) for y in EYES]) & ~both
        for i in np.flatnonzero((low <= at + STEP) & (high >= at) & ~hides):
            if mine and i - mine[-1][1] <= 2: mine[-1][1] = int(i) + 1
            else: mine.append([int(i), int(i) + 1])
        runs += [v for q in mine for v in q] + [0xFFFF]
    return first, runs

def write(put, words, say, layers):
    import triangle_engine_scenes as ts
    pictures = textures(layers); tex = ts.Texture(); at, image = [], {}
    for n, a in pictures.items():
        b = np.asarray(a); hole = (b == (1, 2, 3)).all(-1)
        a0, _ = tex.add(np.where(hole[..., None], b[~hole][0], b)); h, w = b.shape[:2]; d = np.frombuffer(bytes(tex.data[a0:a0 + h * w]), np.uint8).copy(); d[hole.reshape(-1)] = 0; tex.data[a0:a0 + h * w] = d.tobytes(); image[n] = len(at); at.append((a0, w.bit_length() - 1, h.bit_length() - 1))
    s = space(image); base = put(bytes(tex.data), 64); rgb = lambda c: int(c[0]) << 16 | int(c[1]) << 8 | int(c[2])
    say("/* What is behind the road: charon_backdrop.py describes it */")
    say("static const u32 BEHIND_TEXTURE[] = {" + ", ".join(f"TE_TEXTURE(0x{base + a:X}, {w}, {h})" for a, w, h in at) + "};"); say("static const u32 BEHIND_COLOR[] = {" + ", ".join(f"0x{rgb(c):06X}" for c in tex.pal) + "};")
    w = [v for x, y, z, u, v_, *c in s.corners for v in ((x & 0xFFFF) << 16 | y & 0xFFFF, (z & 0xFFFF) << 16, u << 16 | v_, rgb(c))] + [v for a, i, p, q, t in s.triangles for v in (a | q << 11 | p, i << 16 | t)]
    (c0, c1, t0, t1), (d0, d1, u0, u1) = s.runs
    say(f"enum {{ BEHIND_AWAY = {AWAY}, BEHIND_ALL = 0x{rgb(GROUND):06X}, BEHIND_CORNERS = {len(s.corners)}, BEHIND_STILL = {c1}, BEHIND_TRIANGLES = {u1}, BEHIND_SOLID = {s.solid}, BEHIND_CITY = {AWAY + 880}, BEHIND_RAIL_BACK = {AWAY + RAIL_Z + 30}, BEHIND_STILL_PAIRS = {2 * t1}, BEHIND_TONGUES = {TONGUES}, BEHIND_FAR = {AWAY + RAIL_Z + 30}, BEHIND_RAIL = {RAIL_Y} }};")
    say("static const s16 BEHIND_LAYER[][2] = {" + ", ".join("{%d, %d}" % q for q in zip(LAYERS[::-1], s.first)) + "};   /* Below which height a layer of the nearest row of the city is, where it and those below it begin */")
    first, runs = seen(s, s.solid); say(f"enum {{ BEHIND_STEP = {STEP}, BEHIND_LEFT = {LEFT} }};")
    say("static const u16 BEHIND_SEEN[] = {" + ", ".join(map(str, first)) + "};         /* For each step of the camera where its runs begin */")
    say("static const u16 BEHIND_RUN[] = {" + ", ".join(map(str, runs)) + "};          /* From and to of the triangles that can be seen; 65535 ends a step's */")
    say(f"#define BEHIND ((const u32 *)0x{put(words(w)):08X}u)        /* Of each corner its place, texture place and colour, 4 words; then its triangles */")
    print(f"behind the road: {len(at)} textures, {len(tex.data)} bytes, {len(tex.pal)} colours, {len(s.corners)} corners, {len(s.triangles)} triangles"); assert len(tex.pal) <= 256 and len(s.corners) + 32 < 2048
