# Author: Kyle D. Gilsdorf
"""What is behind the road, in space, for the triangle engine at 640 x 480: the first house, the gap beside it, the railway, the city.

write(put, words, say, layers) puts textures and tables into art.bin and their addresses into charon_art.h; charon_backdrop.h has the camera.
All is in dots, two to a unit of the map: x along the street, y up from the foot of the fronts, z away from us, 0 at the fronts. At z = 0 a dot is a dot
of the sprites, so a front stands on the pavement as its picture did.
"""
import numpy as np
import charon_road as road, charon_street as st
from charon_ride import TEXTURE, HOLES
AWAY = 600                                            # From the camera to the fronts
DEEP, STONE_DEEP, RAIL_Z, RAIL_Y = 230, 320, 370, 184 # How deep the houses are; where the railway is, and how high its wheels
X0, X1 = road.HOUSES[0][:2]; NEXT, HIGH = road.HOUSES[1][0], road.HOUSES[1][2]; LOW = road.HOUSES[0][2]
CARRIAGES = 8
FOOT = 0, 110, 260                                    # Where the city's rows begin: what is lower the row before hides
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
    def __init__(self, white): self.white = white; self.corners, self.triangles, self.runs = [], [], []
    def begin(self): self.runs.append([len(self.corners), 0, len(self.triangles), 0])
    def end(self): self.runs[-1][1], self.runs[-1][3] = len(self.corners), len(self.triangles)
    def face(self, p, c, image=None, uv=None, flags=0):
        """Four corners, clockwise as seen; c: how bright, 128 as it is, one for all or one for each."""
        n = len(self.corners); c = np.clip(np.rint(np.broadcast_to(np.array(c, float).reshape(-1, 3) if np.ndim(c) else np.full((1, 3), float(c)), (4, 3))), 0, 255).astype(int); uv = uv or [(0, 0)] * 4
        if image is None: image, c = self.white, c // 2         # One colour: a white texture, so that the palette tints it too
        for (x, y, z), (u, v), q in zip(p, uv, c): assert max(map(abs, (x, y, z))) < 32768 and 0 <= u < 4096 and 0 <= v < 4096; self.corners.append((round(x), round(y), round(z), round(u * 16), round(v * 16), *map(int, q)))
        for i in (1, 2): self.triangles.append((flags | TEXTURE, image, n, n + i, n + i + 1))
    def front(self, x0, x1, y0, y1, z, c, image=None, uv=(0, 0, 0, 0), flags=0): u0, u1, v0, v1 = uv; self.face([(x0, y1, z), (x1, y1, z), (x1, y0, z), (x0, y0, z)], c, image, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)], flags)
    def top(self, x0, x1, y, z0, z1, c, image=None, uv=(0, 0, 0, 0)): u0, u1, v0, v1 = uv; self.face([(x0, y, z1), (x1, y, z1), (x1, y, z0), (x0, y, z0)], c, image, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)])
    def left(self, x, y0, y1, z0, z1, c, image=None, uv=(0, 0, 0, 0)): u0, u1, v0, v1 = uv; self.face([(x, y1, z1), (x, y1, z0), (x, y0, z0), (x, y0, z1)], c, image, [(u1, v0), (u0, v0), (u0, v1), (u1, v1)])      # A side that looks to the left; u from the front on
    def right(self, x, y0, y1, z0, z1, c, image=None, uv=(0, 0, 0, 0)): u0, u1, v0, v1 = uv; self.face([(x, y1, z0), (x, y1, z1), (x, y0, z1), (x, y0, z0)], c, image, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)])
    def box(self, x0, x1, y0, y1, z0, z1, c): c = np.array(c, float); self.front(x0, x1, y0, y1, z0, c); self.left(x0, y0, y1, z0, z1, c * .62); self.right(x1, y0, y1, z0, z1, c * .7); self.top(x0, x1, y1, z0, z1, c * 1.25)

def textures(layers):
    """{name: a picture of 2^n by 2^m}: the road's own ones in its own colours, the others in what is left of 255."""
    r = np.random.default_rng(21); own = {}; rgb = lambda n: np.asarray(layers[n][0])[..., :3]; house = rgb("house")
    a = np.zeros((256, 512, 3), np.uint8); a[:LOW, :X1 - X0] = house[-LOW:, X0:X1]; own["front"] = a
    for n in ("train", "burn0", "burn1", "burn2", "burn3"): p = rgb(n); a = np.zeros((128, 256, 3), np.uint8); a[:p.shape[0], :p.shape[1]] = p; own[n] = a
    new = {}; a = brick(r, 256, 256, (82, 50, 42)); new["brick"] = a
    a = np.array((92, 91, 90)) * (1 + .07 * r.normal(size=(256, 256)) + .12 * noise(r, 256, 256, 7))[..., None]; y, x = np.mgrid[0:256, 0:256]; a[y % 32 == 0] *= .6; a[(x + y // 32 % 2 * 24) % 48 == 0] *= .7
    for k, u in enumerate((24, 92, 168)): pane(a, u, 18, 30, 36, k != 1); pane(a, u, 84, 30, 36, k == 1)
    new["stone"] = a
    a = np.array((47, 48, 53)) * (1 + .10 * r.normal(size=(128, 128)) + .14 * noise(r, 128, 128, 6))[..., None]; a[:, ::64] *= .7; a[::43] *= .75; new["roof"] = a
    g = road.girder(176, 24).copy(); a = np.zeros((32, 128, 3)); a[:24] = g[:24, :128]; a = np.zeros((32, 256, 3)); q = road.girder(264, 24); a[:24] = q[:, :256]; new["girder"] = a
    for far in range(3): new[f"city{far}"] = city(r, far)
    n = np.clip(noise(r, 128, 512, 9) * .30 + .35, 0, 1)[..., None] * np.linspace(1, .55, 128)[:, None, None]; new["cloud"] = np.array((30, 33, 46)) * (1 - n) + np.array((74, 78, 94)) * n
    from PIL import Image
    k = len(np.unique(np.concatenate([a.reshape(-1, 3) for a in own.values()]), axis=0)); new = {n: np.clip(np.rint(a), 0, 255).astype(np.uint8) for n, a in new.items()}; fitted = {}; grey = "stone", "roof", "girder"
    for names, few in ((grey, 34), ([n for n in new if n not in grey], 250 - k - 34)):                      # Apart, or the city's blue and the bricks' red take the grey's place
        flat = np.concatenate([new[n].reshape(-1, 3) for n in names]); pal = Image.fromarray(flat[:len(flat) // 512 * 512].reshape(-1, 512, 3), "RGB").quantize(few, kmeans=3, dither=0); fitted.update({n: np.asarray(Image.fromarray(new[n], "RGB").quantize(palette=pal, dither=0).convert("RGB")) for n in names})
    y, x = np.mgrid[0:64, 0:64]; a = np.zeros((64, 64, 3), np.uint8); a[:] = (1, 2, 3); a[(x % 6 < 1) | (np.abs(y - 3) < 2)] = (52, 54, 62); fitted["fence"] = a; fitted["white"] = np.full((8, 8, 3), 255, np.uint8)
    return {**own, **fitted}

def space(image):
    s = Space(image["white"]); r = np.random.default_rng(5); s.begin()
    L, H = X0 - 500, LOW                              # It goes on to the left, where the road ends
    s.front(X0, X1, 0, H, 0, 128, image["front"], (0, X1 - X0, 0, H))                                       # The pharmacy
    s.top(X0, X1, H - 7, 6, DEEP, [[150] * 3] * 2 + [[120] * 3] * 2, image["roof"], (0, (X1 - X0) / 1.6, 0, DEEP / 1.6)); s.top(L, X0, H - 7, 6, DEEP, 120, image["roof"], (0, 312, 0, DEEP / 1.6))
    s.top(L, X1, H, 0, 6, (78, 80, 84)); s.front(L, X1, H - 7, H, DEEP - 6, (40, 41, 46)); s.top(L, X1, H, DEEP - 6, DEEP, (70, 72, 78)); s.left(X1 - 6, H - 7, H, 6, DEEP - 6, (36, 37, 42)); s.top(X1 - 6, X1, H, 6, DEEP - 6, (74, 76, 81))
    s.right(X1, 0, H, 0, DEEP, [[92] * 3, [46] * 3, [30] * 3, [70] * 3], image["brick"], (0, DEEP, 0, H))
    for x, z, w, d, h, c in ((40, 70, 46, 40, 20, (84, 88, 92)), (150, 120, 30, 30, 40, (92, 64, 46)), (262, 60, 58, 44, 22, (76, 80, 86))): s.box(x, x + w, H - 7, H - 7 + h, z, z + d, c)
    for x in (44, 266): [s.front(x + 3, x + 36, H - 3 + q, H - 1 + q, 59 if x > 99 else 69, (34, 35, 40)) for q in (2, 7, 12)]                     # Their slits
    s.top(154, 176, H + 34, 124, 146, (20, 18, 20)); s.box(290, 306, H + 15, H + 19, 72, 90, (52, 54, 60))                                        # The chimney's mouth, a fan
    s.box(210, 216, H - 7, H + 62, 150, 156, (70, 72, 78)); s.box(196, 230, H + 48, H + 51, 151, 155, (64, 66, 72)); s.box(192, 234, H + 34, H + 37, 151, 155, (64, 66, 72))      # An aerial
    s.left(NEXT, 0, HIGH, 0, STONE_DEEP, [[56] * 3, [110] * 3, [74] * 3, [34] * 3], image["stone"], (0, 250, 0, HIGH))                                      # The next house's side: its front is still a sprite
    s.top(X1, NEXT, 0, 0, STONE_DEEP, [(10, 10, 14)] * 2 + [(34, 32, 36)] * 2); s.front(X1, NEXT, 0, 42, 40, 128, image["fence"], (0, NEXT - X1, 0, 42), HOLES)          # The gap
    for x in range(-600, 2800, 512): s.front(x, x + 512, RAIL_Y - 40, RAIL_Y, RAIL_Z, 128, image["girder"], (0, 255.9, 0, 24)); s.top(x, x + 512, RAIL_Y, RAIL_Z, RAIL_Z + 60, (66, 68, 74))       # The railway
    for x in range(-560, 2800, 256): s.front(x, x + 22, 0, RAIL_Y - 40, RAIL_Z + 20, [(54, 56, 60)] * 2 + [(22, 23, 28)] * 2)
    for far, (z, wide, deep, low, high) in enumerate(((820, (150, 300), 130, 190, 330), (1500, (210, 420), 200, 330, 620))):                                  # Two rows with sides and roofs, and one that is flat
        x = -1100 - 500 * far
        while x < 3100 + 700 * far:
            w, h = int(r.uniform(*wide)), int(r.uniform(low, high)); u = float(r.integers(0, 12) * 10); v = float(r.integers(0, 8) * 12); k = 1.9 + .9 * far; z0 = z + int(r.integers(0, 90)); i = image[f"city{far}"]; light = [124, 124, 124]; foot = 62; y0 = FOOT[far]; v1 = v + (h - y0) / k
            s.front(x, x + w, y0, h, z0, [light] * 2 + [[foot] * 3] * 2, i, (u, u + w / k, v, v1)); side = [[88] * 3] * 2 + [[44] * 3] * 2
            if x > 1300: s.left(x, y0, h, z0, z0 + deep, side, i, (u, u + deep / k, v, v1))           # Only the side that can be seen
            elif x + w < 500: s.right(x + w, y0, h, z0, z0 + deep, side, i, (u, u + deep / k, v, v1))
            else: s.left(x, y0, h, z0, z0 + deep, side, i, (u, u + deep / k, v, v1)); s.right(x + w, y0, h, z0, z0 + deep, side, i, (u, u + deep / k, v, v1))
            s.top(x, x + w, h, z0, z0 + deep, (38 + 8 * far, 41 + 8 * far, 54 + 10 * far)); x += w + int(r.uniform(16, 90))
    x = -2600
    while x < 5200: w, h = int(r.uniform(260, 560)), int(r.uniform(560, 1150)); u = float(r.integers(0, 12) * 10); s.front(x, x + w, FOOT[2], h, 2600 + int(r.integers(0, 90)), 120, image["city2"], (u, u + w / 3.8, 0, (h - FOOT[2]) / 3.8)); x += w + int(r.uniform(0, 120))
    for x in range(-5000, 8000, 4096): s.front(x, x + 4096, 480, 2000, 4200, 128, image["cloud"], (0, 511.9, 0, 127.9))
    s.end(); s.begin()                                # The train: each carriage as large as its picture was before the houses
    k = (AWAY + RAIL_Z + 30) / AWAY; [s.front(-212 * i * k, (208 - 212 * i) * k, 0, 66 * k, RAIL_Z + 30, 128, image["train"], (0, 208, 0, 66)) for i in range(CARRIAGES)]; s.end(); return s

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
    say(f"enum {{ BEHIND_AWAY = {AWAY}, BEHIND_ALL = 0x{rgb(GROUND):06X}, BEHIND_CORNERS = {len(s.corners)}, BEHIND_STILL = {c1}, BEHIND_TRIANGLES = {u1}, BEHIND_STILL_PAIRS = {2 * t1}, BEHIND_FAR = {AWAY + RAIL_Z + 30}, BEHIND_RAIL = {RAIL_Y} }};")
    say(f"#define BEHIND ((const u32 *)0x{put(words(w)):08X}u)        /* Of each corner its place, texture place and colour, 4 words; then its triangles */")
    print(f"behind the road: {len(at)} textures, {len(tex.data)} bytes, {len(tex.pal)} colours, {len(s.corners)} corners, {len(s.triangles)} triangles"); assert len(tex.pal) <= 256 and len(s.corners) + 32 < 2048
