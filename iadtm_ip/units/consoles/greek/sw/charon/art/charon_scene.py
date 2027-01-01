#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""A fight that plays by itself, over and over: how Greek's first game could look and move.

    charon_scene.py <out directory>        writes scene.html (60 pictures a second) and scene.gif

This runs on the PC. It records what each picture is made of, as a list of sprites of the kinds that
Greek's sprite engine has (4-bit colour, mirrored, see-through, added light), and scene.html plays that
list. The fight comes from simple rules and a fixed seed, so it is the same each time.
"""
import base64, io, json, math, os, random, sys
import numpy as np
from PIL import Image, ImageEnhance
import charon_art as ga, charon_people as gp, charon_cars as gc, charon_drops as gd

W, H, SI, CO, K = 320, 240, gp.SI, gp.CO, gp.K
rnd = random.Random(7)
loose = random.Random(11)                       # For what flies at the screen: the fight stays the same without it


def double(p):
    """Twice the size, slants kept smooth (the rule of Scale2x): for what is drawn dot by dot."""
    a = np.asarray(p); k = (a.astype(np.uint32) * np.array([1, 1 << 8, 1 << 16, 1 << 24], np.uint32)).sum(2, np.uint32); q = np.pad(k, 1, "edge"); up, down, left, right = q[:-2, 1:-1], q[2:, 1:-1], q[1:-1, :-2], q[1:-1, 2:]
    out = a.repeat(2, 0).repeat(2, 1); m = (up != down) & (left != right); n = np.pad(a, ((1, 1), (1, 1), (0, 0)), "edge"); L, R_ = n[1:-1, :-2], n[1:-1, 2:]
    for j, i, e, src in ((0, 0, left == up, L), (0, 1, up == right, R_), (1, 0, left == down, L), (1, 1, down == right, R_)): c = m & e; out[j::2, i::2][c] = src[c]
    return Image.fromarray(out, "RGBA")

class Atlas:
    """Every picture that the scene uses, once: a mirrored one only counts as a flag."""
    def __init__(self): self.ids, self.ims, self.off, self.bytes, self.seen = {}, [], [], 0, set()
    def get(self, key, make, ax, ay, plain=None, fine=False):
        """fine: make draws it at K dots a unit by itself."""
        if key not in self.ids:
            p = make() if fine or K == 1 else double(make()); ax, ay = int(ax * K), int(ay * K); b = p.getchannel("A").getbbox() or (0, 0, 1, 1); self.ids[key] = len(self.ims)
            self.ims.append(p.crop(b)); self.off.append((b[0] - ax, b[1] - ay))
            if (plain or key) not in self.seen: self.seen.add(plain or key); self.bytes += (b[2] - b[0] + 15) // 16 * 8 * (b[3] - b[1])
        return self.ids[key]
    def pack(self):
        order = sorted(range(len(self.ims)), key=lambda i: -self.ims[i].height); x = y = row = 0; at = [None] * len(order); S = 1024
        for i in order:
            w, h = self.ims[i].size
            if x + w > S: x, y, row = 0, y + row, 0
            at[i] = (x, y, w, h, *self.off[i]); x += w; row = max(row, h)
        im = Image.new("RGBA", (S, y + row))
        for i, a in enumerate(at): im.paste(self.ims[i], a[:2])
        return im, at

A = Atlas(); ga.make()
picture = []                                    # The sprites of the picture that is being made

def draw(i, x, y, add=0, fixed=0, grow=None):
    """fixed: on the screen, not on the road. grow: so many times as wide and as high, from (x, y) out."""
    picture.append((i, round(x * K) / K, round(y * K) / K, add, fixed, *([grow] if grow else [])))
def body(n, turn, act, i, parts="both"):
    turn %= 8; d = turn if turn < 5 or n.startswith(gp.SELLER) else 8 - turn
    return A.get((n, turn, act, i, parts), lambda: gp.frame(n, turn, act, i, parts), gp.WHO and gp.WIDE.get(n.split(":")[0], 88) // 2, gp.FOOT[n.split(":")[0]], (n, d, act, i, parts), True)
def art(n, size=None, turn=0.0, anchor=None):
    def make():
        p = ga.SPRITES[n]
        if size: p = p.resize((max(1, size), max(1, round(size * p.height / p.width))), Image.NEAREST)
        return p.rotate(-turn, Image.NEAREST, expand=True) if turn else p
    p = make(); return A.get((n, size, turn), make, p.width // 2, p.height // 2)

def soft(key, w, h, rgb, steps):
    """An ellipse in steps from its middle out: (share of the radius, opacity)."""
    def make():
        y, x = (np.mgrid[0:h * K, 0:w * K] + .5) / K; d = np.hypot((x - w / 2) / (w / 2), (y - h / 2) / (h / 2)); q = np.zeros((h * K, w * K, 4), np.uint8); q[..., :3] = rgb
        for r, o in sorted(steps, reverse=True): q[d <= r, 3] = o
        return Image.fromarray(q, "RGBA")
    return A.get(key, make, w // 2, h // 2, None, True)
def puff(k, size, rgb):
    def make():
        f = ga.blob_field(9, 4, 32, 3 + 2.6 * k, 7.5 - 1.5 * k); q = np.zeros((32, 32, 4), np.uint8); m = f > .05
        q[m] = (*rgb, 150 - 28 * k); q[m & (f > .45)] = (*[min(255, c + 26) for c in rgb], 165 - 28 * k); return Image.fromarray(q, "RGBA").resize((size, size), Image.NEAREST)
    return A.get(("puff", k, size, rgb), make, size // 2, size // 2)
def air(k):
    """A ring of air, which gets wider."""
    n = 9 + 3 * k; return soft(("air", k), n, n, (211, 216, 216), ((1, 170 - 20 * k), (.72, 60), (.4, 24)))
def splat(k, mat):
    def make():
        g = np.random.default_rng(k); a = ga.Art(40, 26); y, x = np.mgrid[0:26, 0:40] + .5; m = np.zeros((26, 40), bool)
        for _ in range(11): t, d = g.uniform(0, 6.28), g.random() ** .7; r = 5.5 * (1 - d) + 1.2; m |= np.hypot(x - 20 - 15 * d * math.cos(t), (y - 13 - 9 * d * math.sin(t)) * 1.4) < r
        q = np.zeros((26, 40, 4), np.uint8); q[m] = (*mat, 170); q[m & np.roll(m, 1, 0) & np.roll(m, 1, 1) & (g.random(m.shape) < .16)] = (*[min(255, c + 34) for c in mat], 190); return Image.fromarray(q, "RGBA")
    return A.get(("splat", k, mat), make, 20, 13)
GOO, OIL = (62, 96, 30), (74, 20, 18)


# What each is worth. doc/CHARON.md has the rules
POINTS = {"ghoul": 100, "hound": 150, "scrapper": 200, "lethe": 250, "lyssa": 250, "burner": 300, "brute": 2000, "rat": 25, "hydra": 3000, "nurse": 150, "doctor": 200, "agent": 500, "suit": 250}
VEHICLES = {"ambulance": (500, 30), "government": (1000, 34), "army": (1500, 48), "lab": (10000, 110)}     # Points, and what it stands
GOODS = {"fuel": 50, "crate": 25, "crate2": 25}                            # A maker's goods, shot to pieces
CHAIN, STEP, MOST = 150, 3, 5                   # Pictures that a chain lasts, kills a step, highest multiplier

BIG = {k: v.split() for k, v in {
    "0": ".###. ##.## ##.## ##.## ##.## ##.## .###.", "1": "..##. .###. ..##. ..##. ..##. ..##. .####", "2": ".###. ##.## ...## ..##. .##.. ##... #####",
    "3": "####. ...## ...## .###. ...## ...## ####.", "4": "...## ..### .#.## ##.## ##### ...## ...##", "5": "##### ##... ####. ...## ...## ##.## .###.",
    "6": ".###. ##... ####. ##.## ##.## ##.## .###.", "7": "##### ...## ..##. ..##. .##.. .##.. .##..", "8": ".###. ##.## ##.## .###. ##.## ##.## .###.",
    "9": ".###. ##.## ##.## .#### ...## ...## .###.", "x": "..... ..... ##.## .###. ..#.. .###. ##.##"}.items()}
SMALL = {k: v.split() for k, v in {
    "?": "##. ..# .#. ... .#.", "!": ".#. .#. .#. ... .#.", ".": "... ... ... ... .#.", ",": "... ... ... .#. #..", ":": "... .#. ... .#. ...", "@": ".###. #..## #.#.# #.### .##..", "(": ".#. #.. #.. #.. .#.", ")": ".#. ..# ..# ..# .#.",
    "0": "### #.# #.# #.# ###", "1": ".#. ##. .#. .#. ###", "2": "##. ..# .#. #.. ###", "3": "##. ..# .#. ..# ##.", "4": "#.# #.# ### ..# ..#",
    "5": "### #.. ##. ..# ##.", "6": ".## #.. ### #.# ###", "7": "### ..# .#. .#. .#.", "8": "### #.# ### #.# ###", "9": "### #.# ### ..# ##.", "x": "... #.# .#. #.# ..."}.items()}
def glyph(c, big, top, low):
    def make():
        rows = (BIG if big else SMALL)[c]; h, w = len(rows), len(rows[0]); q = np.zeros((h + 2, w + 2, 4), np.uint8); m = np.zeros((h + 2, w + 2), bool)
        for y, r in enumerate(rows):
            for x, v in enumerate(r): m[y + 1, x + 1] = v == "#"
        e = m.copy()
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1): e |= np.roll(m, (dy, dx), (0, 1))
        q[e] = (14, 11, 16, 255); q[m] = (*low, 255); q[:h // 2 + 1][m[:h // 2 + 1]] = (*top, 255); return Image.fromarray(q, "RGBA")
    return A.get(("glyph", c, big, top), make, 0, 0)
GOLD, HOT, PALE = ((255, 226, 120), (240, 158, 46)), ((255, 146, 92), (214, 58, 44)), ((244, 240, 226), (186, 180, 170))
def number(text, x, y, colors):
    """In large digits, on the screen."""
    for c in text: draw(glyph(c, True, *colors), x, y, 0, 1); x += 7
def words(text, x, y, colors, fixed=0):
    """Small, its middle at x: one sprite."""
    def make():
        q = Image.new("RGBA", (4 * len(text) + 1, 7))
        for i, c in enumerate(text): q.alpha_composite(small(c, *colors), (4 * i, 0))
        return q
    draw(A.get(("words", text, colors), make, 2 * len(text), 0), x, y, 0, fixed)
def small(c, top, low):
    rows = SMALL.get(c) or gp.FONT[c]; m = np.pad(np.array([[v == "#" for v in r] for r in rows]), 1); q = np.zeros((*m.shape, 4), np.uint8); e = m.copy()
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1): e |= np.roll(m, (dy, dx), (0, 1))
    q[e] = (14, 11, 16, 255); q[m] = (*low, 255); q[:3][m[:3]] = (*top, 255); return Image.fromarray(q, "RGBA")
def icon(k): p = gd.icon(k); return A.get(("icon", k), lambda: gd.icon(k), p.width // 2, p.height // 2)
def bar(n, of, w, x, y, rgb):
    n = max(1, min(w - 2, round(n * (w - 2) / of))); K = (14, 11, 16, 255)
    draw(A.get(("bar", n, w, rgb), lambda: Image.fromarray(np.array([[K] * w, *[[K] + [(*rgb, 255)] * n + [(52, 44, 48, 255)] * (w - 2 - n) + [K]] * 2, [K] * w], np.uint8), "RGBA"), 0, 0), x, y, 0, 1)
def missile(turn): return A.get(("missile", turn), lambda: turned(gd.icon("missile"), turn), 8, 8)
def turned(p, turn): q = Image.new("RGBA", (17, 17)); q.alpha_composite(p, (8 - p.width // 2, 8 - p.height // 2)); return q.rotate(-turn, Image.NEAREST)
def glob(k): return soft(("glob", k), 9, 9, (150, 232, 80), ((1, 110), (.72, 255))) if k else soft(("glob", 0), 8, 10, (182, 240, 92), ((1, 110), (.7, 255)))
FLAME = (7, 10, 14, 18, 22, 25, 27, 28)

def syringe(turn):
    def make():
        p = Image.new("RGBA", (13, 13)); c = {"s": (178, 186, 186, 255), "g": (150, 232, 80, 255), "w": (244, 246, 240, 255), "k": (18, 14, 18, 255)}
        for y, r in enumerate(("kkkkkkkkk....", "kswgggwkkkkk.", "kswgggwssssss", "kkkkkkkkkkkk.")):
            for x, v in enumerate(r):
                if v in c: p.putpixel((x, y + 4), c[v])
        return p.rotate(-turn, Image.NEAREST)
    return A.get(("syringe", turn), make, 6, 6)
def bullet(turn):
    def make():
        p = Image.new("RGBA", (13, 13)); [p.putpixel((x, y), c) for x in range(2, 11) for y, c in ((5, (252, 183, 58, 255)), (6, (255, 240, 160, 255)), (7, (252, 183, 58, 255))) if y == 6 or 4 < x < 10]
        return p.rotate(-turn, Image.NEAREST)
    return A.get(("bullet", turn), make, 6, 6)

SOUNDS, MOODS = [], []                          # For charon_sound.py: (picture, name, loudness, left to right), and what the music is like
def sound(w, name, x, y=None, loud=1.0):
    """Something is heard, unless it is far outside the picture. It draws no random numbers, so the fight stays the same."""
    z, cx, cy = w.view(); dx, dy = (x - cx) * z / (W / 2), 0 if y is None else (y - cy) * z / (H / 2)
    if abs(dx) < 1.6 and abs(dy) < 1.6: SOUNDS.append((len(MOODS), name, loud / max(1, abs(dx), abs(dy)) ** 2, max(-1, min(1, dx * .7))))

class Fx:
    """Something short: ids for so many ticks each, moving."""
    all = []
    def __init__(self, ids, ticks, x, y, vx=0.0, vy=0.0, add=0, wait=0, drag=1.0, front=True):
        self.ids, self.ticks, self.x, self.y, self.vx, self.vy, self.add, self.t, self.drag, self.front = ids, ticks, x, y, vx, vy, add, -wait, drag, front; Fx.all.append(self)
    def step(self):
        self.t += 1
        if self.t >= 0: self.x += self.vx; self.y += self.vy; self.vx *= self.drag; self.vy *= self.drag
        return self.t < self.ticks * len(self.ids)
    def show(self):
        if self.t >= 0: draw(self.ids[self.t // self.ticks], self.x, self.y, self.add)

def crack(k):
    """Broken glass, fresh or nearly gone."""
    def make():
        g = np.random.default_rng(5); n = 48 * K; q = np.zeros((n, n, 4), np.uint8); c = n / 2; tips = []
        def line(x0, y0, x1, y1, o):
            for t in np.linspace(0, 1, 3 * n): x, y = int(x0 + (x1 - x0) * t), int(y0 + (y1 - y0) * t); 0 <= x < n - 1 and 0 <= y < n and q.__setitem__((y, x), (*RAMP[3], o))
        RAMP = gp.PROPS["white"]; o = (230, 120)[k]
        for i in range(11): a = 2 * math.pi * (i + g.uniform(-.3, .3)) / 11; r = c * g.uniform(.55, .98); m = r * .5; b = a + g.uniform(-.2, .2); p = c + m * math.cos(b), c + m * math.sin(b); line(c, c, *p, o); line(*p, c + r * math.cos(a), c + r * math.sin(a), o); tips.append(p)
        for i, p in enumerate(tips):
            e = tips[(i + 1) % 11]; g.random() < .75 and line(*p, *e, o // 2); g.random() < .8 and line(c + (p[0] - c) * .45, c + (p[1] - c) * .45, c + (e[0] - c) * .45, c + (e[1] - c) * .45, o // 2)
        return Image.fromarray(q, "RGBA")
    return A.get(("crack", k), make, 24, 24, None, True)

class Flung:
    """Something that an explosion throws at whoever watches: it comes nearer and turns, and either hits the glass, sticks and slides down, or flies past."""
    COMES, STICKS = 38, 34
    def __init__(self, w, x, y, wait=0):
        z, cx, cy = w.view(); self.w, self.t = w, -wait; self.x0, self.y0 = (x - cx) * z + W / 2, (y - 14 - cy) * z + H / 2; self.kind = loose.choice(gp.FLUNG); self.glass = loose.random() < .6
        self.x1, self.y1 = (loose.uniform(50, W - 50), loose.uniform(45, H - 90)) if self.glass else (W / 2 + loose.choice((-1, 1)) * loose.uniform(230, 300), loose.uniform(-60, H + 20)); self.big = loose.uniform(2.7, 3.7) if self.glass else 6.0; self.spin = loose.choice((-1, 1)); self.i = 0; self.at = loose.randrange(8)
    def step(self):
        self.t += 1; n = self.t - self.COMES
        if self.t == self.COMES and self.glass: self.w.shake = max(self.w.shake, 5); SOUNDS.append((len(MOODS), "clank", .9, (self.x1 - W / 2) / W)); self.w.count["on the glass"] = self.w.count.get("on the glass", 0) + 1
        return n < 0 or self.glass and n < 110
    def show(self):
        if self.t < 0: return
        n = self.t - self.COMES; f = min(1, self.t / self.COMES); near = 1 / (1 / .55 + (1 / self.big - 1 / .55) * f); q = (near - .55) / (self.big - .55); x = self.x0 + (self.x1 - self.x0) * q; y = self.y0 + (self.y1 - self.y0) * q - 44 * math.sin(math.pi * f) * (1 - q); z, cx, cy = self.w.view()
        put = lambda i, x, y, s: draw(i, cx + (x - W / 2) / z, cy + (y - H / 2) / z, 0, 0, (s / z, s / z))
        if n >= 0: put(crack(int(n > 85)), x, y, 2.0)
        k = (self.at + self.spin * (min(self.t, self.COMES) // 4)) % gp.TUMBLE; down = max(0, n - self.STICKS); y += .5 * down + .05 * down * down
        if y < H + 90: put(A.get(("flung", self.kind, k), lambda: gp.flung(self.kind, k), 22, 22, None, True), x, y, near * (1.12 if 0 <= n < 3 else 1))

def dust(x, y, n, size, v, wait=0, rgb=(112, 104, 98)):
    for i in range(n):
        t = 2 * math.pi * (i + rnd.random() * .6) / n; Fx([puff(k, size, rgb) for k in range(5)], 5, x, y, v * math.cos(t), v * .7 * math.sin(t), wait=wait, drag=.93, front=n > 1)

# The waves: who comes how long after the wave begins, and from where; a manhole that opens; a vehicle that drives
# in. The next one begins when all are gone
NEVER = 1 << 30
WAVES = (
    ((0, "ghoul", 336, 120), (14, "ghoul", 340, 168), (30, "ghoul", 150, 262), (60, "ghoul", -18, 120), (84, "ghoul", 336, 100)),
    ((0, "hole", 0, ("ghoul",) * 3), (40, "ghoul", 336, 150), (70, "scrapper", -20, 176), (110, "scrapper", 340, 120)),
    ((0, "car", 2, 0), (92, "lethe", 262, 72), (112, "lethe", 288, 72), (60, "hound", 60, 268), (76, "hound", 130, 270), (120, "scrapper", 96, -10)),
    ((0, "hole", 0, ("rat",) * 9), (90, "ghoul", -18, 130), (110, "scrapper", 200, 264), (120, "hound", 340, 120)),
    ((0, "car", 3, 0), (96, "lyssa", 40, 194), (112, "lyssa", 62, 194), (128, "lyssa", 20, 194), (40, "burner", 336, 140), (150, "burner", 336, 190)),
    ((0, "brute", 356, 132), (60, "hound", -20, 120), (110, "ghoul", 180, 262), (130, "ghoul", -18, 120)),
    ((0, "hole", 1, ("hydra",)), (260, "hole", 0, ("rat",) * 8)))

class World:
    feud = False                                                       # Whether foes hit each other
    lw, lh, fence, flicker = W, H, True, 16                            # The level's size; whether the survivor keeps away from its edges; its light
    # What a level with walls does in its own way
    def sees(self, x0, y0, x1, y1): return True
    def open(self, x0, y0, x1, y1): return True                      # Whether nothing is in the way, however low
    def solid_at(self, x, y): return False
    def path(self, a, x, y): return x, y
    def keep(self, a, r): pass
    def goal(self, h): return [p[1:] for p in h.PATH if p[0] <= self.t % 1700][-1]
    def shown(self, a): return -6 < a.x < W + 6 and -2 < a.y < H + 14
    def fall(self, x, y, dx):
        a = math.atan2(H / 2 + 20 - y, W / 2 - x) + rnd.uniform(-.7, .7); d = rnd.uniform(26, 38)
        return min(max(x + (d * math.cos(a) if dx is None else dx), 34), W - 34), min(max(y + (d * math.sin(a) if dx is None else 42), 88), 208)
    def over(self): return self.hero.x > W + 14
    def story(self): pass
    def front(self): return []                                         # More to draw between the people: (y, function)
    def above(self): pass
    def mood(self): return 0, 0, 0, .6                                 # What the music is like: Lethe, Lyssa, how far all has fallen apart, loudness
    def trip(self): return None                                        # What a drug does to the picture: (red, green, blue, wider, taller, slant)
    def __init__(self):
        self.t = 0; self.shake = 0.0; self.who, self.shots, self.floor, self.solid = [], [], [], []
        self.hero = Hero(self, -24, 150)
        for k, x, y, r in (("fuel", 222, 128, 9), ("fuel", 124, 214, 9), ("rust", 16, 92, 10), ("toxic", 300, 196, 10), ("rust", 282, 200, 10), ("crate", 304, 98, 13), ("crate2", 278, 96, 13), ("crate", 306, 226, 13)): self.solid.append({"k": k, "x": x, "y": y, "r": r, "hp": 3})
        # Vehicles: kind, where they stop, direction, when they come and from where (0: they stand there)
        self.drops = []; self.holes = [Manhole(self, 98, 112), Manhole(self, 204, 164)]
        self.z, self.cx, self.cy, self.near = 1.0, W / 2, H / 2, 0
        self.cars = [Vehicle(self, *v) for v in (("ambulance", 46, 44, 2, 0, 0), ("lab", 160, 44, 6, 0, 0), ("government", 274, 44, 6, NEVER, 380), ("army", 48, 216, 2, NEVER, -60))]; self.blocks = []
        self.plan, self.waves, self.calm = [], [list(v) for v in WAVES], 0
        self.flung, self.by, self.beaten = [], None, None; self.count = {}; self.score, self.shown_score, self.chain, self.kills, self.best, self.sx, self.sy = 0, 0, 0, 0, 1, 0, 0; self.darts, self.labels = [], []; self.lab_open = False

    # Points: each kill counts the multiplier times; kills in quick succession raise it, a hit ends it
    def times(self): return min(MOST, 1 + self.kills // STEP)
    def earn(self, points, x, y, kill=True):
        if self.beaten: self.count["killed by each other"] = self.count.get("killed by each other", 0) + kill; return      # Not his doing, not his points
        if kill: self.kills += 1; self.chain = CHAIN
        n = points * self.times(); self.best = max(self.best, self.times()); self.score += n; self.labels.append([str(n), x, y, 0, HOT if self.times() > 2 else GOLD if self.times() > 1 else PALE])
    def struck(self):
        """The survivor is hit: the chain is over."""
        if self.hero.safe > 0: return
        self.hero.safe, self.hero.lit = 60, 4
        if self.hero.armour: self.hero.armour = False; self.say("ARMOUR", self.hero.x, self.hero.y - 44, PALE); self.count["saved"] = self.count.get("saved", 0) + 1; return
        sound(self, "ouch", self.hero.x); self.kills = self.chain = 0; self.count["hits"] = self.count.get("hits", 0) + 1
    def say(self, text, x, y, c): self.labels.append([text, x, y, 0, c])
    def leave(self, who, x, y):
        """What a foe, a crate or a vehicle leaves behind."""
        k, often = gd.DROPS.get(who, (None, 0))
        if rnd.random() < often: self.drops.append(Drop(self, k, x, y))
    def hud(self):
        h = self.hero
        for t, x, y, age, c in self.labels: words(t, x, y - min(age, 24) * .6, c)
        number(f"{self.shown_score:06d}", 139, 222, PALE)
        if self.chain > 0:
            if self.times() > 1: number(f"x{self.times()}", 185, 222, HOT if self.times() > 2 else GOLD)
            bar(self.chain, CHAIN, 44, 139, 233, (240, 158, 46))
        draw(icon(h.holds or h.arm), 18, 225, 0, 1)
        if h.ammo and not h.holds: bar(h.ammo, gd.GUNS[h.arm][1], 24, 6, 233, (240, 158, 46))
        x = 306
        for k in ("lyssa", "lethe"):
            if h.drug[k] > 0: draw(icon(k), x, 221, 0, 1); bar(h.drug[k], gd.UPGRADES[k], 18, x - 9, 233, (240, 158, 46)); x -= 24
        if h.armour: draw(icon("armour"), x, 224, 0, 1)
    def camera(self):
        """It goes closer when all foes that live are close, and back when all are gone or one gets away."""
        foes = [a for a in self.who if a.act != "die"]; goal, gx, gy = 1.0, W / 2, H / 2
        if foes:
            box = [(a.x, a.y, 34, 66) if a.k in ("brute", "hydra") else (a.x, a.y, 20, 46) for a in [self.hero] + foes]
            x0, x1, y0, y1 = min(b[0] - b[2] for b in box), max(b[0] + b[2] for b in box), min(b[1] - b[3] for b in box), max(b[1] + 14 for b in box); fit = min(W / (x1 - x0), (H - 12) / (y1 - y0))
            if fit >= 1.42: self.near = min(self.near + 1, 60)
            elif fit < 1.2: self.near = 0
            if self.near > 12: goal = 1.5 if fit >= 1.4 or self.z > 1.4 and fit >= 1.3 else 1.25; gx, gy = (x0 + x1) / 2, (y0 + y1) / 2 + 4
        else: self.near = 0
        v = .05 if goal > self.z else .035; self.z += max(-.012, min(.016, (goal - self.z) * v * 1.6)); self.z = goal if abs(goal - self.z) < .003 else self.z
        self.cx += (gx - self.cx) * .06; self.cy += (gy - self.cy) * .06; self.count["close"] = self.count.get("close", 0) + (self.z > 1.2)
    def view(self): w, h = W / 2 / self.z, H / 2 / self.z; return self.z, min(max(self.cx, w), W - w), min(max(self.cy, h), H - h)

    def boom(self, x, y, big=False):
        self.count["big boom" if big else "boom"] = self.count.get("big boom" if big else "boom", 0) + 1; self.count.setdefault("at", []).append(self.t)
        n = 5 if big else 1; sound(self, "blast", x, y, 1.2 if big else 1)
        for i in range(n):
            a = 2.4 * i; d = 0 if not i else 20; Fx([art(f"boom{k}", 64 if not i or not big else 48) for k in range(6)], 5, x + d * math.cos(a), y - 12 + d * .7 * math.sin(a), 0, -.15, wait=i * 4)
        glow = [soft(("blast", o), 190, 130, (255, 150, 50), ((1, o // 3), (.7, o * 2 // 3), (.4, o))) for o in (90, 72, 48, 27)]; Fx(glow, 6, x, y, add=1, front=False)
        for i in range(14 if big else 7):
            t = rnd.uniform(0, 6.28); v = rnd.uniform(1, 2.8); Fx([soft(("spark", k), 3 - k // 2, 3 - k // 2, c, ((2, 255),)) for k, c in enumerate(((255, 240, 160), (252, 183, 58), (238, 106, 30), (160, 42, 18)))], 7, x, y - 10, v * math.cos(t), v * .7 * math.sin(t) - .4, add=1, drag=.96)
        dust(x, y, 10, 30, 2.0, 6); self.shake = 7 if big else 4
        if not [1 for k, X, Y in self.floor if k == "scorch" and math.hypot(X - x, (Y - y) / SI) < 30]: self.floor.append(("scorch", x, y))       # Black is black: one is enough
        for a in self.who:
            d = math.hypot(a.x - x, (a.y - y) / SI)
            if not self.sees(x, y, a.x, a.y): continue
            if d < 72 and a.act != "die" and a.k == "hydra": a.hurt(12 if big or d < 34 else 1, x, y)
            elif d < 72 and a.act != "die": a.hurt((18 if a.k == "brute" else 60) if big or d < 34 else 1, x, y)

    def busy(self): return self.plan or [a for a in self.who if a.act != "die"] or [m for m in self.holes if m.at < NEVER and m.what]
    def step(self):
        self.t += 1; self.shake *= .88; self.story()
        for c in self.cars: c.step()
        for m in self.holes: m.step()
        self.drops = [d for d in self.drops if d.step()]
        self.blocks = [b for c in self.cars for b in c.blocks()] + [(m.x, m.y, 15) for m in self.holes if m.open]
        self.calm = 0 if self.busy() else self.calm + 1
        if self.waves and self.calm > (50 if self.t > 60 else 30): self.plan = sorted(((self.t + t, *v) for t, *v in self.waves.pop(0)), key=lambda v: v[0]); self.calm = 0
        while self.plan and self.plan[0][0] <= self.t:
            _, k, x, y = self.plan.pop(0)
            if k == "hole": self.holes[x].send(y)
            elif k == "car": self.cars[x].at = self.t
            else: self.who.append(Foe(self, k, x, y))
        self.hero.step()
        for a in self.who: a.step()
        self.chain -= 1
        if self.chain <= 0: self.kills = 0
        self.shown_score += min(self.score - self.shown_score, 10 * -(-(self.score - self.shown_score) // 120))
        for l in self.labels: l[3] += 1
        self.labels = [l for l in self.labels if l[3] < 45]
        for d in self.darts[:]:
            d[0] += d[2]; d[1] += d[3]
            if math.hypot(d[0] - self.hero.x, d[1] - self.hero.y + 16) < 8: self.by = "bullet" if d[4:5] == [2] else "needle"; self.struck(); self.by = None; self.spark(d[0], d[1], "ghoul"); self.darts.remove(d)
            elif self.feud and d[5:] and self.strays(d): self.darts.remove(d)
            elif not (-10 < d[0] < self.lw + 10 and -10 < d[1] < self.lh + 10) or self.solid_at(d[0], d[1] + 16): self.darts.remove(d)
        self.who = [a for a in self.who if getattr(a, "gone", 0) < 200]
        for s in self.shots[:]:
            s[0] += s[2]; s[1] += s[3]; hit = None; s[4] -= 1; s[8] += 1; gun, harm = s[6], gd.GUNS[s[6]][2]; aim = s[5]; hot = gun == "flamer"
            if gun == "rocket": s[2] *= 1.03; s[3] *= 1.03; [Fx([puff(k, 11, (112, 104, 98)) for k in range(5)], 4, s[0] - 2 * s[2], s[1] - 2 * s[3], 0, -.1)] if s[8] % 3 == 0 else None
            for a in self.who:
                r = 16 if a.k in ("brute", "hydra") else 7 if a.k == "rat" else 9
                if a.act not in ("die", "climb") and id(a) not in s[7] and abs(s[0] - a.x) < r + 4 * hot and abs(s[1] - (a.y - (26 if a.k in ("brute", "hydra") else 9 if a.k == "hound" else 5 if a.k == "rat" else 15))) < r + 3 + 4 * hot:
                    s[7].add(id(a)); a.inflate(s[0] - s[2] * 9, s[1] - s[3] * 9) if gun == "pump" and hasattr(a, "inflate") else a.hurt(harm, s[0] - s[2] * 9, s[1] - s[3] * 9); hit = a; self.spark(s[0], s[1], a.k) if not hot or s[8] % 2 else None
                    if not hot: break
            if isinstance(aim, Vehicle) and not hit and id(aim) not in s[7] and abs(s[0] - aim.x) < aim.long / 2 and aim.y - 26 < s[1] < aim.y + 12: s[7].add(id(aim)); aim.hurt(harm); hit = aim; self.spark(s[0], s[1], "steel")
            if isinstance(aim, dict) and aim in self.solid and math.hypot(s[0] - aim["x"], s[1] - aim["y"] + 12) < 9:
                hit = aim; aim["hp"] -= harm; self.spark(s[0], s[1], "steel")
                if aim["hp"] <= 0: self.broken(aim)
            if hit and gun == "rocket": self.boom(s[0], s[1] + 10)
            if not hit and self.solid_at(s[0], s[1] + 16):
                hit = True; self.boom(s[0] - s[2] * 2, s[1] + 12 - s[3] * 2) if gun == "rocket" else hot or self.spark(s[0] - s[2], s[1] - s[3], "steel"); s[4] = -1
            if hit and not hot or s[4] < 0 or not (-20 < s[0] < self.lw + 20 and -20 < s[1] < self.lh + 20): self.shots.remove(s)
        Fx.all = [f for f in Fx.all if f.step()]; self.flung = [f for f in self.flung if f.step()]

        self.camera()

    def strays(self, d):
        """What foes shoot hits those of the other side too, and a red barrel."""
        for a in self.who:
            if SIDES.get(a.k, d[5]) != d[5] and a.act not in ("die", "climb") and abs(d[0] - a.x) < 9 and abs(d[1] - a.y + 15) < 12: self.spark(d[0], d[1], a.k); self.beaten = d[5]; a.hurt(2, d[0] - 9 * d[2], d[1] - 9 * d[3]); self.beaten = None; return True
        for b in self.solid:
            if b["k"] == "fuel" and math.hypot(d[0] - b["x"], d[1] - b["y"] + 12) < 9:
                b["hp"] -= 1; self.spark(d[0], d[1], "steel")
                if b["hp"] <= 0: self.beaten = d[5]; self.broken(b); self.beaten = None
                return True
    def broken(self, b):
        self.solid.remove(b); self.earn(GOODS[b["k"]], b["x"], b["y"] - 30, False)
        if b["k"] == "fuel": self.boom(b["x"], b["y"], True); return
        for i in range(9): t = rnd.uniform(0, 6.28); v = rnd.uniform(.6, 1.9); Fx([soft(("wood", i % 2), 5 - 2 * (i % 2), 2, (147, 114, 63), ((2, 255),))], 26, b["x"], b["y"] - 12, v * math.cos(t), v * .7 * math.sin(t), drag=.93)
        dust(b["x"], b["y"], 7, 20, 1.2); self.leave(b["k"], b["x"], b["y"])

    def spark(self, x, y, k):
        Fx([art(f"boom{i}", z) for i, z in ((1, 9), (2, 12), (4, 13))], 3, x, y, add=1)
        c = ((178, 226, 92), (110, 160, 50), (60, 96, 30)) if k in ("ghoul", "brute", "hydra", "nurse", "doctor") else ((255, 226, 150), (238, 130, 40), (120, 60, 30)) if k == "steel" else ((214, 60, 44), (150, 30, 28), (90, 16, 20))
        for _ in range(4): t = rnd.uniform(0, 6.28); Fx([soft(("bit", i, q), 2, 2, q, ((2, 255),)) for i, q in enumerate(c)], 5, x, y, rnd.uniform(.4, 1.3) * math.cos(t), rnd.uniform(.4, 1.3) * math.sin(t) + .3)

    def show(self):
        for k, x, y in self.floor: draw(k if isinstance(k, int) else soft("scorch", 72, 44, (10, 8, 10), ((1, 60), (.75, 110), (.45, 150))), x, y)
        for m in self.holes: m.show()
        for a in self.who:
            if a.down and (a.gone < 150 or a.gone // 4 % 2): a.show()
        for d in self.drops: d.glow()
        for a in [self.hero] + [a for a in self.who if not a.down and a.k != "hydra" and a.act != "climb"]:
            if getattr(a, "mode", "act") != "act": continue                                      # He lies in his bed
            w = {"brute": 46, "hound": 30, "rat": 14}.get(getattr(a, "k", ""), 22); draw(soft(("shade", w), w, w // 2, (0, 0, 0), ((1, 70), (.8, 120))), a.x + 2, a.y + 1)
        for c in self.cars: c.light()
        for b in self.solid: draw(soft(("shade", 28), 28, 13, (0, 0, 0), ((1, 70), (.8, 120))), b["x"] + 3, b["y"])
        for f in Fx.all:
            if not f.front: f.show()
        for y, _, o in sorted([(self.hero.y, 0, self.hero)] + [(a.y, 1 + i, a) for i, a in enumerate(self.who) if not a.down] + [(d.y, 300 + i, d) for i, d in enumerate(self.drops)] + [(c.y + 12, 200 + i, c) for i, c in enumerate(self.cars)] + [(b["y"], 100 + i, b) for i, b in enumerate(self.solid)] + [(y, 400 + i, f) for i, (y, f) in enumerate(self.front())], key=lambda q: q[:2]):
            if isinstance(o, dict): k = o["k"]; draw(A.get(("solid", k), lambda: SOLID[k], 16, 33), o["x"], o["y"])
            elif callable(o): o()
            else: o.show()
        for s in self.shots:
            if s[6] == "flamer": k = min(7, s[8] // 4); draw(art(f"boom{(1, 1, 2, 2, 3, 3, 4, 5)[k]}", FLAME[k]), s[0], s[1]); continue
            if s[6] == "pump": k = min(3, s[8] // 9); draw(air(k), s[0], s[1]); continue
            if s[6] == "rocket": draw(missile(round(math.degrees(math.atan2(s[3], s[2])) / 22.5) * 22.5 % 360), s[0], s[1]); continue
            a = round(math.degrees(math.atan2(s[3], s[2])) / 11.25) * 11.25 + 90; draw(art("bullet", 6, a % 360), s[0], s[1], 1)
        for x, y, vx, vy, *k in self.darts: draw(glob(self.t // 5 % 2), x, y) if k == [1] else draw((bullet if k[:1] == [2] else syringe)(round(math.degrees(math.atan2(vy, vx)) / 22.5) * 22.5 % 360), x, y)
        for f in Fx.all:
            if f.front: f.show()
        self.above(); [f.show() for f in self.flung]; self.hud()

class Vehicle:
    """It drives in, brakes with a little dust, and stands there with its lights on."""
    def __init__(self, w, kind, x, y, turn, at, start): self.w, self.kind, self.end, self.y, self.turn, self.at, self.start = w, kind, x, y, turn, at, start; self.x = start if at else x; self.on = 0; self.hp = VEHICLES[kind][1]; self.long = gc.LENGTH[kind]; self.lit = self.dying = 0; self.dead = False
    def here(self): return not self.at or self.w.t >= self.at + 80
    def hurt(self, n):
        if self.dead or self.dying or not self.here(): return
        self.hp -= n; self.lit = 2
        if self.kind == "lab" and self.hp < VEHICLES["lab"][1] * .55 and not self.w.lab_open:                          # Its people come out to save it
            self.w.lab_open = True; self.w.plan[:0] = [(self.w.t + 14 * i, "lethe", self.x + d, self.y + 26) for i, d in enumerate((-30, 30, -6, 12))]
        if self.hp <= 0: self.dying = 1
    def end_it(self):
        w = self.w; self.dead = True; w.earn(VEHICLES[self.kind][0], self.x, self.y - (6 if self.kind == "lab" else 24)); w.count["vehicles"] = w.count.get("vehicles", 0) + 1; w.boom(self.x, self.y, True); w.shake = 9 if self.kind == "lab" else 7
        if self.kind == "lab": dust(self.x, self.y, 12, 32, 2.6, 4, (98, 150, 52)); [w.drops.append(Drop(w, k, self.x + 30 * (i - 1), self.y, 54 * (i - 1))) for i, k in enumerate(gd.LAB)]
        else: w.leave(self.kind, self.x, self.y)
    def step(self):
        self.lit -= 1; f = self.hp / VEHICLES[self.kind][1]
        if self.dying:                                                                          # Fire runs along it, then it goes up
            self.dying += 1; n = 96 if self.kind == "lab" else 44
            if self.dying % 7 == 0: Fx([art(f"boom{k}", 34) for k in range(6)], 4, self.x + rnd.uniform(-.45, .45) * self.long, self.y - rnd.uniform(2, 24), 0, -.2); self.w.shake = max(self.w.shake, 2.4)
            if self.dying >= n: self.dying = 0; self.end_it()
        if f < .6 and self.w.t % (22 if self.dead else 11) == 0: Fx([puff(k, 22, (52, 47, 50)) for k in range(5)], 8, self.x + (12 if self.kind != "lab" else 30) * rnd.uniform(-1, 1), self.y - 24, .12, -.45)
        self.on = self.w.t // 14 % 2
        if self.at and self.w.t >= self.at:
            t = min(1, (self.w.t - self.at) / 80); old = self.x; self.x = self.start + (self.end - self.start) * (1 - (1 - t) ** 2.2); d = 1 if self.end > self.start else -1
            if t < 1 and self.w.t % 5 == 0 and abs(self.x - old) > .5: dust(self.x - 34 * d, self.y + 11, 1, 16, .3)
    def blocks(self):
        n = {"lab": 4, "government": 2}.get(self.kind, 3); return [(self.x + (i - (n - 1) / 2) * 26, self.y, 17) for i in range(n)] if self.here() else []
    def light(self):
        l = self.long; draw(A.get(("under", l), lambda: Image.new("RGBA", (l, 13), (0, 0, 0, 120)), l // 2, 0), self.x + 4, self.y + 3)
        if self.kind == "lab" or self.dead: return
        c = (255, 150, 50) if self.kind == "army" else (90, 130, 255) if self.on else (255, 70, 50)
        draw(soft(("beacon", c), 96, 44, c, ((1, 12), (.7, 26), (.4, 44))), self.x + (12 if self.turn == 2 else -12), self.y + 20, 1)
    def show(self):
        on = 2 if self.dead else self.on; _, ax, foot = gc.car(self.kind, self.turn, on); i = A.get(("car", self.kind, self.turn, on), lambda: gc.car(self.kind, self.turn, on)[0], ax, foot); draw(i, self.x, self.y)
        if self.lit > 0: draw(i, self.x, self.y, 1)

class Drop:
    """It flies out in an arc, lies there and shines, and blinks before it is gone."""
    LASTS, FLY = 900, 26
    def __init__(self, w, k, x, y, dx=None):
        self.w, self.k, self.t, self.x0, self.y0 = w, k, 0, x, y; self.x, self.y = x, y; self.x1, self.y1 = w.fall(x, y, dx); self.up = 0
    def step(self):
        self.t += 1; f = min(1, self.t / self.FLY); self.x, self.y = self.x0 + (self.x1 - self.x0) * f, self.y0 + (self.y1 - self.y0) * f; self.up = 34 * 4 * f * (1 - f) + (3 + 1.6 * math.sin(self.t * .09) if f == 1 else 0)
        if self.t == self.FLY: dust(self.x, self.y, 5, 12, .7)
        h = self.w.hero
        if self.t > self.FLY and math.hypot(h.x - self.x, h.y - self.y) < 14: h.take(self.k); return False
        return self.t < self.LASTS
    def seen(self): return self.t < self.LASTS - 150 or self.t // 6 % 2
    def glow(self):
        if self.t >= self.FLY and self.seen(): c = (80, 220, 190) if self.k in gd.UPGRADES else (255, 170, 60); draw(soft(("find", c), 34, 21, c, ((1, 26), (.72, 52), (.42, 88))), self.x, self.y, 1)
    def show(self):
        if self.seen(): draw(icon(self.k), self.x, self.y - 5 - self.up)

class Manhole:
    """Closed; then its cover rattles in steam, flies off, and things climb out."""
    def __init__(self, w, x, y): self.w, self.x, self.y, self.at, self.what = w, x, y, NEVER, []; self.t = -1; self.open = False; self.next = 0
    def send(self, what):
        """What comes out next. The first time the cover has to go."""
        self.what += what
        if self.at == NEVER: self.at = self.w.t + 50
        else: self.next = self.t + 40; dust(self.x, self.y, 7, 16, .8, 0, (98, 150, 52))
    def step(self):
        w = self.w; self.t = w.t - self.at
        if -60 < self.t < 0 and self.t % 12 == 0: Fx([puff(k, 15, (98, 150, 52)) for k in range(5)], 6, self.x + rnd.uniform(-10, 10), self.y - 2, 0, -.5)
        if self.t == 0: self.open = True; w.shake = max(w.shake, 3); dust(self.x, self.y, 9, 18, 1.3); w.count["sewers"] = w.count.get("sewers", 0) + 1
        if self.t == 34: dust(self.x + 31, self.y + 5, 5, 12, .7); w.shake = max(w.shake, 1.6)
        if self.t >= 10 and self.what and self.t >= self.next:
            k = self.what.pop(0); a = Hydra(w, self.x, self.y) if k == "hydra" else Foe(w, k, self.x, self.y + 1); self.next = self.t + (9 if k == "rat" else 46); w.who.append(a)
            if k != "hydra": a.climb(rnd.uniform(-1.2, 1.2))
    def show(self):
        if self.t < 0: r = self.t > -44; draw(A.get("lid0", gp.lid, 15, 11), self.x + (r and self.t // 2 % 2), self.y - (r and self.t // 3 % 2)); return
        draw(A.get("hole", gp.hole, 18, 13), self.x, self.y); draw(soft("below", 46, 34, (98, 196, 55), ((1, 16), (.7, 34), (.4, 60))), self.x, self.y - 3, 1)
        f = min(1, self.t / 34); k = 0 if f == 1 else (0, 1, 2, 3, 4, 3, 2, 1)[self.t // 3 % 8]; draw(A.get(f"lid{k}", lambda: gp.lid(k), 15, gp.lid(k).height // 2), self.x + 31 * f, self.y + 5 * f - 46 * 4 * f * (1 - f))

SOLID = {k: gp.solid(k) for k in ("fuel", "toxic", "rust", "crate", "crate2")}
def way(dx, dy): return round(math.degrees(math.atan2(dx, -dy / SI)) / 45) % 8
def push(w, a, r):
    for x, y, q in [(b["x"], b["y"], b["r"]) for b in w.solid] + w.blocks:
        dx, dy = a.x - x, (a.y - y) / SI; d = math.hypot(dx, dy) + 1e-6
        if d < q + r: a.x += dx / d * (q + r - d) * .5 + dy / d * .5; a.y += (dy / d * (q + r - d) * .5 - dx / d * .5) * SI
    w.keep(a, r)

def coarse(i, b):
    """The image i in blocks of b by b dots: it is stored small, and the engine makes it b times as large. Colours are its own."""
    p = A.ims[i]; ox, oy = (round(-v) for v in A.off[i]); x0, y0 = -ox % b, -oy % b; w, h = (p.width + x0 + b - 1) // b, (p.height + y0 + b - 1) // b
    def make():
        big = Image.new("RGBA", (w * b, h * b)); big.paste(p, (x0, y0)); a = np.asarray(big); q = np.zeros((h, w, 4), np.uint8)
        for y in range(h):
            for x in range(w):
                c = a[y * b:y * b + b, x * b:x * b + b].reshape(-1, 4); c = c[c[:, 3] > 127]
                if 5 * len(c) >= 2 * b * b: v, n = np.unique(c, axis=0, return_counts=True); q[y, x] = v[n.argmax()]
        return Image.fromarray(q, "RGBA")
    return A.get(("coarse", i, b), make, (ox + x0) / b / K, (oy + y0) / b / K, None, True)
class Hero:
    holds = None                                                       # What he has in his hands and takes for a gun
    pix = 0                                                            # Pictures that he is in large dots for, after a hit
    def put(self, i, x, y, add=0):
        b = 8 if self.pix > 20 else 4 if self.pix > 9 else 2 if self.pix > 0 else 1
        draw(i, x, y, add) if b == 1 else draw(coarse(i, b), x, y, add, 0, (b, b))
    k, STRIDE, safe, lit, who = "survivor", 38, 0, 0, "survivor"
    def __init__(self, w, x, y): self.w, self.x, self.y, self.go, self.hold, self.phase, self.aim, self.turned, self.gun, self.recoil, self.vx, self.vy, self.idle, self.want = w, x, y, 2, 0, 0.0, 2, 0, 0, 99, 0, 0, 0, None; self.arm, self.ammo, self.drug, self.armour = "rifle", 0, {"lyssa": 0, "lethe": 0}, False
    PATH = ((0, 128, 150), (170, 172, 176), (290, 120, 128), (400, 150, 196), (520, 200, 160), (610, 150, 118), (720, 110, 186), (820, 190, 196), (930, 120, 130), (1060, 90, 170), (1200, 150, 200), (1330, 200, 176), (1450, 140, 124), (1570, 90, 176), (1700, 190, 190))
    def take(self, k):
        sound(self.w, "take", self.x); self.w.count["took " + k] = self.w.count.get("took " + k, 0) + 1; self.w.say(gd.NAMES.get(k, k.upper()), self.x, self.y - 46, GOLD); Fx([soft(("ring", o), 46, 30, (255, 226, 120), ((1, o), (.7, o // 2))) for o in (90, 60, 30)], 4, self.x, self.y, add=1, front=False)
        if k in gd.GUNS: self.arm, self.ammo, self.gun = k, gd.GUNS[k][1], 8
        elif k == "armour": self.armour = True
        else: self.drug[k] = gd.UPGRADES[k]
    def targets(self):
        """What else is worth a shot when no foe is close: crates, vehicles, and at the very end the laboratory."""
        w = self.w; quiet = not w.busy()
        t = [(math.hypot(b["x"] - self.x, b["y"] - self.y), b["x"], b["y"] - 12, b) for b in w.solid if b["k"].startswith("crate") and w.sees(self.x, self.y, b["x"], b["y"])] + [(math.hypot(c.x - self.x, c.y - self.y) + 20, c.x, c.y - 8, c) for c in w.cars if c.here() and not c.dead and not c.dying and c.kind != "ambulance" and (c.kind != "lab" or w.lab_open or quiet and not w.waves and not [q for q in w.cars if q.kind in ("government", "army") and not q.dead])]
        return min(t, key=lambda q: q[0], default=None)
    def step(self):
        w = self.w
        for k in self.drug: self.drug[k] -= 1
        foes = [a for a in w.who if a.act != "die" and w.shown(a)]; near = min(foes, key=lambda a: math.hypot(a.x - self.x, a.y - self.y) + (0 if a is self.want else 14), default=None)
        self.want = near; quiet = not w.busy(); other = self.targets(); far = gd.GUNS[self.arm][3]; done = quiet and not w.waves and not other and not [c for c in w.cars if c.dying] and not w.drops
        if done: gx, gy = (self.x, self.y) if w.t < getattr(self, "rest", w.__dict__.setdefault("rest", w.t + 100)) and w.t < w.rest else (380, 150)
        else: gx, gy = w.goal(self)
        find = min([q for q in w.drops if q.t > q.FLY and (q.k not in gd.GUNS or self.ammo < 12 or quiet)], key=lambda q: math.hypot(q.x - self.x, q.y - self.y), default=None)
        if quiet and other and not done: gx, gy = min(max(other[1], 60), 250), other[2] + 74 if other[2] < 120 else other[2] - 66
        if find and (quiet or math.hypot(find.x - self.x, find.y - self.y) < 130): gx, gy = find.x, find.y
        gx, gy = w.path(self, gx, gy); dx, dy = gx - self.x, gy - self.y; d = math.hypot(dx, dy); fx, fy = (dx / d, dy / d) if d > (4 if find else 7) else (0, 0)
        for a in foes:
            q = math.hypot(a.x - self.x, a.y - self.y) + .1; r = 66 if a.k == "brute" else 74 if a.k == "hydra" else 56 if a.k == "burner" else 20
            if q < r: k = 3.2 * (1 - q / r); fx -= (a.x - self.x) / q * k; fy -= (a.y - self.y) / q * k
        if not done and not find and w.fence:
            fx += max(0, 40 - self.x) * .04 * (w.t > 90) - max(0, self.x - 250) * .04; fy += max(0, 92 - self.y) * .05 - max(0, self.y - 206) * .05
        self.hold -= 1
        if self.hold <= 0:
            g = way(fx, fy) if math.hypot(fx, fy) > .35 else None
            if g != self.go: self.go, self.hold = g, 14
        v = 1.2; self.vx, self.vy = (v * math.sin(self.go * math.pi / 4), -v * SI * math.cos(self.go * math.pi / 4)) if self.go is not None else (0, 0)
        if not w.fence and self.go is not None: q = math.hypot(fx, fy / SI) + .01; self.vx, self.vy = (v * fx / q, v * fy / q) if math.hypot(fx, fy) > .35 else (0, 0)      # Round corners: any way
        self.x += self.vx; self.y += self.vy; push(w, self, 8); target = None
        if near: target = (near.x + near.vx * 6, near.y + near.vy * 6 - (24 if near.k in ("brute", "hydra") else 8 if near.k == "hound" else 5 if near.k == "rat" else 15), None)
        if other and (not near or math.hypot(near.x - self.x, near.y - self.y) > (110 if near.k != "hydra" else 200)): target = other[1:]
        for b in w.solid:
            if b["k"] == "fuel" and w.sees(self.x, self.y, b["x"], b["y"]) and math.hypot(self.x - b["x"], self.y - b["y"]) > 66 and sum((2 if a.k == "brute" else 1) for a in foes if math.hypot(a.x - b["x"], a.y - b["y"]) < 46) > 1: target = (b["x"], b["y"] - 12, b)
        self.safe -= 1; self.lit -= 1; self.pix -= 1; self.gun -= 1; self.recoil += 1; self.turned -= 1; want = way(target[0] - self.x, target[1] + 16 - self.y) if target else self.go if self.go is not None else self.aim
        if w.t < 60 or done and self.go is None: want = [2, 1, 2, 3, 3, 2][w.t // 40 % 6] if self.go is None else want
        if want != self.aim and self.turned <= 0: self.aim = (self.aim + (1 if (want - self.aim) % 8 <= 4 else -1)) % 8; self.turned = 3
        if target and self.gun <= 0 and want == self.aim and math.hypot(target[0] - self.x, target[1] - self.y) < far + 10:
            a = self.aim * math.pi / 4; c, s = math.cos(a), math.sin(a); mx, my = 3.8 * c + 18 * s, -3.8 * s + 18 * c; X, Y = self.x + mx, self.y - my * SI - 26 * CO
            t = math.atan2(target[1] - Y, target[0] - X) + rnd.uniform(-.03, .03) * (3 if self.arm in ("repeater", "flamer") else 1); v = {"flamer": 2.6, "rocket": 2.6, "pump": 3.4}.get(self.arm, 5.2)
            if self.arm == "pole": w.swing(self)
            for q in () if self.arm == "pole" else ((-.26, -.13, 0, .13, .26) if self.arm == "scatter" else (0,)): w.shots.append([X, Y, v * math.cos(t + q), v * math.sin(t + q), far // v if self.arm != "rocket" else 90, target[2], self.arm, set(), 0])
            self.gun = gd.GUNS[self.arm][0] // (2 if self.drug["lyssa"] > 0 else 1); self.recoil = 0; w.count[self.arm] = w.count.get(self.arm, 0) + 1; fired = self.arm; sound(w, {"pole": "swing", "pump": "pfft"}.get(fired, fired), self.x)
            if self.ammo: self.ammo -= 1; self.arm = self.arm if self.ammo else "rifle"
            g = round(math.degrees(t) / 22.5) * 22.5 + 90; q = math.radians(g - 90); z = 20 if fired == "scatter" else 14; fired in ("flamer", "pole", "pump") or Fx([art("flash0", z, g % 360), art("flash1", z, g % 360)], 2, X + 6 * math.cos(q), Y + 6 * math.sin(q), add=1)
            fired in ("pole", "pump") or Fx([soft(("lamp", o), 84, 52, (255, 170, 80), ((1, o // 3), (.65, o * 2 // 3), (.35, o))) for o in (48, 24)], 2, X, self.y - my * SI, add=1, front=False)
        back = self.go is not None and (self.go - self.aim) % 8 in (3, 4, 5); old = self.phase
        if self.go is not None:
            self.phase = (self.phase + (-1 if back else 1) * 12 * v / self.STRIDE) % 12; self.idle = 0
            if int(old / 6) != int(self.phase / 6): dust(self.x, self.y, 1, 12, .2)
        else: self.idle += 1
    def show(self):
        if self.pix <= 0 and self.safe > 0 and self.safe // 4 % 2 and self.lit <= 0: return                       # Blinks: nothing can hit it
        arm = self.holds or self.arm; me = self.who + ("" if arm == "rifle" else ":" + arm)
        if self.drug["lyssa"] > 0 and (self.drug["lyssa"] > 90 or self.drug["lyssa"] // 6 % 2): draw(soft("rage", 40, 26, (80, 220, 190), ((1, 40), (.7, 80))), self.x, self.y, 1)
        i = int(self.phase); swing = self.arm == "pole"; firing = self.recoil < (24 if swing else 14); back = self.go is not None and (self.go - self.aim) % 8 in (3, 4, 5)
        if self.go is None:
            k = self.idle // 7 % 8; self.put(body(self.who, self.aim, "idle", k, "legs"), self.x, self.y); up = 0
        else: self.put(body(self.who, self.go + (4 if back else 0), "run", i, "legs"), self.x, self.y); up = 1
        if firing: b = 2 * abs(math.sin(2 * math.pi * i / 12 + .35)) + .4 if up else 0; self.put(body(me, self.aim, "fire", min(7, self.recoil // 3) if swing else min(5, self.recoil // 2), "top"), self.x, self.y - b * CO)
        elif up: self.put(body(me, self.aim, "run", i, "top"), self.x, self.y)
        else: self.put(body(me, self.aim, "idle", self.idle // 7 % 8, "top"), self.x, self.y)

KIND = {"ghoul": (.8, 5, 31, 34), "scrapper": (1.1, 7, 33, 36), "burner": (.62, 12, 78, 34), "lethe": (.7, 6, 128, 36), "lyssa": (.7, 6, 128, 36), "hound": (1.65, 4, 48, 46), "brute": (.62, 52, 50, 44), "rat": (1.5, 1, 20, 15), "nurse": (.95, 5, 30, 30), "doctor": (.8, 7, 30, 30), "agent": (.75, 9, 140, 34), "suit": (.95, 6, 31, 34), "hydra": (0, 66, 150, 1)}  # Speed, hits, reach, stride
SIDES = {"agent": 1, "suit": 2, "lethe": 2, "lyssa": 2, "burner": 2}                   # The men in black and the makers' people shoot each other
class Foe:
    foe = None
    def prey(self):
        """Whom it is after: the survivor, or someone of the other side who is nearer."""
        w, h = self.w, self.w.hero; side = SIDES.get(self.k)
        if not side: return h
        if self.foe and self.foe.act == "die": self.foe = None
        if (w.t + int(self.stride) + id_of(w, self)) % 16 == 0:
            q = [(math.hypot(a.x - self.x, a.y - self.y), i, a) for i, a in enumerate(w.who) if SIDES.get(a.k, side) != side and a.act not in ("die", "climb")]; busy = getattr(h, "watch", False); q = [v for v in q if busy and v[0] < 460 or v[0] < 240 and w.sees(self.x, self.y, v[2].x, v[2].y)]
            self.foe = min(q)[2] if q and (busy or min(q)[0] < 1.5 * math.hypot(h.x - self.x, h.y - self.y)) else None
        return self.foe or h
    def __init__(self, w, k, x, y, look=None): self.look = look or k; self.w, self.k, self.x, self.y = w, k, x, y; self.v, self.hp, self.reach, self.stride = KIND[k]; self.act, self.c, self.turn, self.lit, self.vx, self.vy, self.down, self.rest, self.px, self.py = "run", rnd.random() * 12, 2, 0, 0, 0, False, 0, 0, 0; self.turned = 0
    def hurt(self, n, x, y):
        self.hp -= n; self.lit = 2; d = math.hypot(self.x - x, self.y - y) + .1; k = .25 if self.k == "brute" else 1.5; self.px, self.py = (self.x - x) / d * k, (self.y - y) / d * k
        if self.hp <= 0 and self.act != "die":
            self.w.earn(POINTS[self.k], self.x, self.y - (56 if self.k == "brute" else 40)); self.act, self.c, self.vx, self.vy = "die", 0.0, 0, 0; self.turn = way(x - self.x, y - self.y); self.px *= 1.3; self.py *= 1.3; self.w.leave(self.k, self.x, self.y)
    def climb(self, a): self.act, self.c, self.turn, self.dx, self.dy = "climb", 0.0, 4 + round(a), -math.sin(a), math.cos(a) * SI
    def step(self):
        w, h = self.w, self.prey(); self.lit -= 1; calm = w.hero.drug["lethe"] > 0 and h is w.hero
        if self.act == "climb":                                                                 # Out of a manhole: up, and one step away from it
            self.c += 1 / (30 if self.k != "rat" else 12)
            if self.c > .6: self.x += self.dx * (1.3 if self.k != "rat" else 3); self.y += self.dy * (1.3 if self.k != "rat" else 3)
            if self.c >= 1: self.act, self.c = "run", 0.0
            return
        self.x += self.px; self.y += self.py; self.px *= .82; self.py *= .82
        dx, dy = h.x - self.x, h.y - self.y; d = math.hypot(dx, dy / SI) + .1
        if self.act == "die":
            old = self.c; self.c += 1 / (4 if self.k != "brute" else 5.5)
            if old < 9 <= self.c:
                dust(self.x, self.y, 14 if self.k == "brute" else 2 if self.k == "rat" else 6, 16 if self.k != "brute" else 30, .8 if self.k != "brute" else 1.6); self.k == "rat" or w.floor.append((splat(len(w.floor) % 4, GOO if self.k in ("ghoul", "brute", "nurse", "doctor") else OIL), self.x - 9 * math.sin(self.turn * math.pi / 4), self.y + 7 * math.cos(self.turn * math.pi / 4)))
                if self.k == "brute": w.shake = 5
                if self.k == "burner": w.boom(self.x, self.y)
            if self.c >= 13: self.c = 13.0; self.down = True; self.gone = getattr(self, "gone", 0) + 1
            return
        if self.act == "attack":
            old = self.c; self.c += 1 / (3.2 if self.k != "brute" else 4.5); self.vx = self.vy = 0
            if self.k == "hound" and 2.4 < self.c < 9: self.vx, self.vy = self.lx, self.ly; self.x += self.vx; self.y += self.vy
            if self.k == "burner" and int(old * 2) != int(self.c * 2):
                a = self.turn * math.pi / 4; s, c = math.sin(a), math.cos(a); X, Y = self.x + 4 * c + 20 * s, self.y - (20 * c - 4 * s) * SI - 24 * CO; t = self.ang + .3 * math.sin(2 * math.pi * self.c / 12); v = 2.1
                Fx([art(f"boom{i}", z) for i, z in ((1, 7), (1, 10), (2, 14), (2, 18), (3, 22), (3, 25), (4, 27), (5, 28))], 5, X, Y, v * math.cos(t), v * math.sin(t), drag=.975)
                if rnd.random() < .35: Fx([soft(("lamp", o), 84, 52, (255, 170, 80), ((1, o // 3), (.65, o * 2 // 3), (.35, o))) for o in (48, 24)], 4, X + 26 * math.cos(t), Y + 20 + 26 * math.sin(t), add=1, front=False)
            if self.k in ("lethe", "lyssa", "agent") and (old < 5 <= self.c or old < 8 <= self.c):
                a = self.turn * math.pi / 4; s, c = math.sin(a), math.cos(a); X, Y = self.x + 4 * c + 17 * s, self.y - (17 * c - 4 * s) * SI - 26 * CO
                t = math.atan2(h.y - 16 - Y, h.x - X) + rnd.uniform(-.12, .12); v = 3.4 if self.k == "agent" else 2.3; w.darts.append([X, Y, v * math.cos(t), v * math.sin(t), 2 if self.k == "agent" else 0, SIDES[self.k]]); dust(X, Y, 1, 10, .3); sound(w, "pistol" if self.k == "agent" else "dart", X, Y)
            if self.k in ("ghoul", "scrapper", "hound", "rat", "nurse", "doctor") and old < 7.5 <= self.c and d < self.reach * .8 or self.k == "burner" and int(old) != int(self.c) and self.c > 6 and d < 62 or self.k == "suit" and old < 7.5 <= self.c and d < self.reach:
                if h is w.hero: w.struck()
                else: w.beaten = SIDES[self.k]; h.hurt(1, self.x, self.y); w.beaten = None
            if self.k == "brute" and old < 7.4 <= self.c:
                a = self.turn * math.pi / 4; X, Y = self.x + 26 * math.sin(a), self.y - 26 * SI * math.cos(a); dust(X, Y, 14, 26, 2.2); sound(w, "stomp", X, Y, .8); w.shake = 6; [w.struck()] if math.hypot(h.x - X, (h.y - Y) / SI) < 30 else None; w.floor.append((A.get("denied", denied, 30, 12), X, Y) if self.look == "director" else (A.get("crater", crater, 24, 15), X, Y))
            if self.c >= (24 if self.k == "burner" else 12): self.act, self.c, self.rest = "run", 0.0, 40
            return
        blind = not w.sees(self.x, self.y, h.x, h.y)
        if blind or d > 44 and not w.open(self.x, self.y, h.x, h.y): X, Y = w.path(self, h.x, h.y); dx, dy = X - self.x, Y - self.y; d = max(self.reach + 1, math.hypot(dx, dy / SI) + .1)
        g = way(dx, dy); self.rest -= 1; self.turned -= 1
        if g != self.turn and self.turned <= 0: self.turn = (self.turn + (1 if (g - self.turn) % 8 <= 4 else -1)) % 8; self.turned = 5
        if d < self.reach and self.rest <= 0 and not calm and not blind and g == self.turn and 6 < self.x < w.lw - 6:
            self.k in ("ghoul", "nurse", "doctor", "brute", "hound") and sound(w, "bark" if self.k == "hound" else "groan", self.x, self.y); self.act, self.c = "attack", 0.0; w.count[self.k] = w.count.get(self.k, 0) + 1; self.lx, self.ly = dx / d * 2.1, dy / d * 2.1; a = self.turn * math.pi / 4; self.ang = math.atan2(dy, dx); return
        if d < 17 and not blind: self.vx = self.vy = 0; return
        sx = sy = 0
        for a in w.who:
            if a is not self and a.act != "die":
                q = math.hypot(a.x - self.x, (a.y - self.y) / SI) + .1; r = 34 if "brute" in (a.k, self.k) else 22
                if q < r: sx += (self.x - a.x) / q * (1 - q / r) * 1.6; sy += (self.y - a.y) / q * (1 - q / r) * 1.6
        ux, uy = dx / d + sx, dy / d + sy; n = math.hypot(ux, uy / SI) + .1; v = self.v * (.4 if calm else 1); self.vx, self.vy = v * ux / n, v * uy / n
        self.x += self.vx; self.y += self.vy; push(w, self, 6)
        old = self.c; self.c = (self.c + 12 * v / self.stride) % 12
        if self.k == "brute" and int(old / 6) != int(self.c / 6): dust(self.x, self.y, 5, 14, .6); w.shake = max(w.shake, 1.6)
        elif self.k == "hound" and self.c < old: dust(self.x, self.y, 1, 12, .2)
    def show(self):
        if self.act == "climb":
            k = max(0, 7 - int(self.c * 12)) if self.c < .6 else 0; t = self.turn; cut = lambda: hidden(gp.frame(self.look, t, "attack", 4), gp.FOOT[self.k] * K, k * K * (5 if self.k != "rat" else 2))
            draw(A.get(("climb", self.look, t, k), cut, gp.WIDE.get(self.k, 88) // 2, gp.FOOT[self.k], None, True), self.x, self.y); return
        if self.w.hero.drug["lethe"] > 0 and self.act != "die" and self.k != "rat": words("?", self.x, self.y - (66 if self.k in ("brute", "hydra") else 48), GOLD)
        i = body(self.look, self.turn, self.act, int(self.c) % 12 if self.act != "die" else int(self.c)); draw(i, self.x, self.y)
        if self.lit > 0: draw(i, self.x, self.y, 1)

def denied():
    """What the Director's stamp leaves on the floor."""
    q = np.zeros((24, 60, 4), np.uint8); c = (*gp.PROPS["red"][1], 230); q[:2] = q[-2:] = c; q[:, :2] = q[:, -2:] = c
    for i, ch in enumerate("DENIED"):
        for y, r in enumerate(gp.FONT[ch]):
            for x, v in enumerate(r):
                if v == "#": q[5 + 3 * y:8 + 3 * y, 4 + 9 * i + 2 * x:6 + 9 * i + 2 * x] = c
    q[np.random.default_rng(4).random((24, 60)) < .12] = 0; return Image.fromarray(q, "RGBA")
def id_of(w, a): return w.who.index(a)
def hidden(p, foot, down):
    """Moved down by so many dots, and nothing of it below the ground."""
    q = Image.new("RGBA", p.size); q.alpha_composite(p.crop((0, 0, p.width, foot - down + 3 * K)), (0, down)); return q

class Hydra(Foe):
    """It stays in its manhole. Three heads: one is gone after each third of what it stands."""
    def __init__(self, w, x, y): super().__init__(w, "hydra", x, y); self.act, self.turn, self.heads, self.px, self.idle = "rise", 4, 3, 0, 0
    def hurt(self, n, x, y):
        if self.act == "die": return
        super().hurt(n, x, y); self.px = self.py = 0; want = max(1, math.ceil(self.hp / 22))
        if self.act == "die": self.turn = 4; self.heads = 1; self.w.shake = 6; return
        while self.heads > want and self.act != "rise":
            self.heads -= 1; w = self.w; w.shake = 5; w.say("HEAD", self.x, self.y - 60, HOT); w.count["heads"] = w.count.get("heads", 0) + 1
            for i in range(16): t = rnd.uniform(0, 6.28); v = rnd.uniform(.6, 2.4); Fx([soft(("bit2", k), 4 - k, 4 - k, c, ((2, 255),)) for k, c in enumerate(((178, 226, 92), (110, 160, 50), (60, 96, 30)))], 8, self.x, self.y - 34, v * math.cos(t), v * .8 * math.sin(t), drag=.95)
            w.floor.append((splat(len(w.floor) % 4, GOO), self.x + rnd.uniform(-34, 34), self.y + rnd.uniform(16, 26)))
    def step(self):
        w, h = self.w, self.w.hero; self.lit -= 1; dx, dy = h.x - self.x, h.y - self.y; calm = h.drug["lethe"] > 0
        if self.act == "die":
            self.c += 1 / 5
            if self.c >= 13: self.c = 13.0; self.down = True; self.gone = min(getattr(self, "gone", 0) + 1, 100)                         # It stays
            return
        if self.act == "rise":
            self.c += 1 / 5
            if self.c >= 11: self.act, self.c = "idle", 0.0
            return
        g = way(dx, dy); self.turned -= 1; old = self.c; self.c += (1 / 4.5 if self.act == "attack" else 1 / 7) * (.4 if calm else 1)
        if g != self.turn and self.turned <= 0 and self.act == "idle": self.turn = (self.turn + (1 if (g - self.turn) % 8 <= 4 else -1)) % 8; self.turned = 7
        if self.act == "attack":
            for n in range(self.heads):                                                       # Each head spits as it comes forward
                k = 3.7 + 2.64 * n
                if old < k <= self.c:
                    a = self.turn * math.pi / 4; X, Y = self.x + 30 * math.sin(a), self.y - 30 * SI * math.cos(a) - 20; t = math.atan2(h.y - 16 - Y, h.x - X) + (n - 1) * .2; w.darts.append([X, Y, 2 * math.cos(t), 2 * math.sin(t), 1])
            if old < 4 <= self.c and math.hypot(dx, dy / SI) < 44: w.struck()
            if self.c >= 12: self.act, self.c, self.rest = "idle", 0.0, 50
            return
        self.c %= 8; self.rest -= 1
        if self.rest <= 0 and not calm: self.act, self.c = "attack", 0.0; w.count["hydra"] = w.count.get("hydra", 0) + 1
    def show(self):
        n = "hydra" + ("" if self.heads == 3 or self.act == "rise" else str(self.heads)); i = body(n, self.turn, self.act, int(self.c) % 12 if self.act != "die" else int(self.c)); draw(i, self.x, self.y)
        if self.lit > 0: draw(i, self.x, self.y, 1)
        if self.w.hero.drug["lethe"] > 0 and self.act != "die": words("?", self.x, self.y - 66, GOLD)

def crater():
    g = np.random.default_rng(2); q = np.zeros((30, 48, 4), np.uint8)
    for k in range(9):
        t, x, y = 2 * math.pi * k / 9, 24.0, 15.0
        for _ in range(int(g.uniform(10, 20))): q[int(y) % 30, int(x) % 48] = (16, 14, 18, 230); q[(int(y) + 1) % 30, int(x) % 48] = (92, 90, 98, 120); t += g.uniform(-.4, .4); x += math.cos(t); y += .62 * math.sin(t)
    y, x = np.mgrid[0:30, 0:48] + .5; m = np.hypot((x - 24) / 11, (y - 15) / 7) < 1; q[m] = (22, 20, 24, 210); return Image.fromarray(q, "RGBA")

def ground():
    """The floor: 16 dots more on each side, for the shaking."""
    P = 16; im = Image.new("RGBA", (W + 2 * P, H + 2 * P))
    for y in range(0, im.height, 64):
        for x in range(0, im.width, 64): im.paste(ga.SPRITES[f"road{(x // 64 * 3 + y // 64) % 2}"], (x, y))
    im = ImageEnhance.Brightness(im).enhance(.86)
    def put(n, x, y, t=0): p = ga.SPRITES[n].rotate(-t, Image.NEAREST, expand=True); im.alpha_composite(p, (max(0, x + P - p.width // 2), max(0, y + P - p.height // 2)))
    for y in range(-8, H + 32, 48): put("stripe", 160, y)
    put("puddle", 262, 172); put("skull", 74, 132, 20); put("skull", 226, 222, -35)
    return (double(im) if K > 1 else im).convert("RGB")

LEVEL, GROUND = World, True                      # What run() plays; whether ground() lies under it
def run():
    """Pictures: (shake x, shake y, light 0 to 16, sprites)."""
    global picture
    w = LEVEL(); out = []; end = None; SOUNDS.clear(); MOODS.clear()
    while end is None or w.t < end:
        w.step(); MOODS.append(w.mood()); a = w.t * 2.4; w.sx, w.sy = round(w.shake * math.cos(a)), round(w.shake * .7 * math.sin(a * 1.3)); picture = []; w.show(); assert w.t < 40000, "the fight does not end"
        if end is None and w.over(): end = w.t + 40
        light = min(w.flicker, w.t // 2, 16 if end is None else (end - w.t) // 2); trip = w.trip(); out.append((w.sx, w.sy, light, [p for p in picture if on(p, w.view() if trip is None else (w.view()[0] * .8, *w.view()[1:]))], w.view(), *([trip] if trip else [])))
        if w.t % 120 == 0: print(f"{w.t:5} hero {w.hero.x:4.0f},{w.hero.y:4.0f}  alive", " ".join(f"{a.k}:{a.act}:{a.hp}" for a in w.who if a.act != "die"))
    print("attacks and explosions:", w.count, "score", w.score, "best multiplier", w.best); return out
def on(p, view):
    i, x, y, _, fixed, *g = p; gx, gy = g[0] if g else (1, 1); w, h, ox, oy = (v / K * q for v, q in zip((*A.ims[i].size, *A.off[i]), (gx, gy, gx, gy))); z, cx, cy = (1, W / 2, H / 2) if fixed or GROUND else view; x -= cx - W / 2 / z; y -= cy - H / 2 / z
    return -8 < x + ox + w and x + ox < W / z + 8 and -8 < y + oy + h and y + oy < H / z + 8

def place(pic, size, wide=2, tall=K):
    """Where the engine draws each sprite, the front one last, on a screen of wide * W by tall * H dots:
    (image, x, y, width, height, u0, v0, add, which steps), cut off at the screen's edge, and the steps of U
    and V for a dot, and of U for a line. All start on one grid, so that nothing shakes against the rest while it
    zooms. A trip makes it wider or taller, and slants it round the middle line; not the score. Steps 0 are the
    picture's, 1 are for what doesn't zoom, and those from 2 on belong to one sprite with a size of its own."""
    sx, sy, _, sprites, (z, cx, cy) = pic[:5]; out = []; _, _, _, qx, qy, lean = pic[5] if len(pic) > 5 else (1, 1, 1, 1, 1, 0); steps = [(a := round(65536 * K / wide / z / qx), round(65536 * K / tall / z / qy), -round(a * lean)), (round(65536 * K / wide), round(65536 * K / tall), 0)]
    for i, x, y, add, fixed, *g in ([(-1, -16, -16, 0, 0)] if GROUND else []) + sprites:
        q = 1 if fixed else z; w, h, ox, oy = (v / K for v in (*size(i), *(A.off[i] if i >= 0 else (0, 0)))); a, d, _ = steps[fixed]
        if g: (gx, gy), (a, d, _) = g[0], steps[0]; w, h, ox, oy = w * gx, h * gy, ox * gx, oy * gy; fixed = len(steps); a, d = round(a / gx), round(d / gy); steps.append((a, d, -round(a * lean)))
        l, t = (x + ox, y + oy) if fixed == 1 else ((x + ox + sx - cx) * z * qx + W / 2, (y + oy + sy - cy) * z * qy + H / 2); l *= wide; t *= tall; q, r, k = (1, 1, 0) if fixed == 1 else (z * qx, z * qy, lean)
        y0, y1 = max(0, math.ceil(t - .5)), min(H * tall, math.ceil(t + h * r * tall - .5)); s0, s1 = k * (y0 + .5 - H * tall / 2), k * (y1 - .5 - H * tall / 2)
        x0, x1 = max(0, math.ceil(l + min(s0, s1) - .5)), min(wide * W, math.ceil(l + w * q * wide + max(s0, s1) - .5))
        if x0 < x1 and y0 < y1: u0 = round((x0 + .5 - s0 - l) * a); out.append((i, x0, y0, x1 - x0, y1 - y0, u0 if k else max(0, u0), max(0, round((y0 + .5 - t) * d)), add, fixed))
    return out, steps
def texels(s, steps, size):
    """The rows and columns of its image that a sprite of place() shows, and which of its dots have any."""
    i, _, _, w, h, u0, v0, _, fixed = s; a, d, b = steps[fixed]; v = (v0 + d * np.arange(h) >> 16)[:, None]; u = u0 + a * np.arange(w)[None] + (b * np.arange(h)[:, None] if b else 0) >> 16; W1, H1 = size(i); return u.clip(0, W1 - 1), v.clip(0, H1 - 1), (v < H1) & (u >= 0) & (u < W1)

def paint(bg, pic, cache={}, n=1):
    """One picture, the way the engine puts it together, 320 dots wide, or n times that."""
    size = lambda i: bg.size if i < 0 else A.ims[i].size; placed, steps = place(pic, size, n, n); c = np.zeros((H * n, W * n, 3), np.int32); light = pic[2]
    for s in placed:
        i, x, y, w, h, _, _, add, _ = s
        if i not in cache: cache[i] = np.asarray((bg.convert("RGBA") if i < 0 else A.ims[i])).astype(np.int32)
        u, v, on_ = texels(s, steps, size); q = cache[i][v, u]; d = c[y:y + h, x:x + w]; a = q[..., 3:] * on_[..., None]; d[:] = np.minimum(255, d + q[..., :3] * a // 255) if add else d + (q[..., :3] - d) * a // 255
    return Image.fromarray((c * light / 16 * np.array(pic[5][:3] if len(pic) > 5 else (1, 1, 1))).clip(0, 255).astype(np.uint8), "RGB")

PAGE = """<!DOCTYPE html><html lang="en"><meta charset="utf-8"><title>Greek: the fight on the road</title>
<style>html,body{margin:0;height:100%;background:#0b0a0c}body{display:grid;place-items:center}canvas{image-rendering:pixelated;image-rendering:crisp-edges;image-rendering:pixelated;display:block}</style>
<canvas id="c" width="640" height="480"></canvas><script>
const AT=@AT@,N=@N@,bg=new Image,at=new Image,c=document.getElementById("c"),g=c.getContext("2d");
const raw=atob("@LIST@"),buf=new Uint8Array(raw.length);for(let i=0;i<raw.length;i++)buf[i]=raw.charCodeAt(i);
const L=new Int16Array(buf.buffer),from=[];for(let i=0,p=0;i<N;i++){from.push(p);p+=7+4*L[p+3]}
function fit(){const k=Math.min(innerWidth/320,innerHeight/240),z=k>=1?Math.floor(k):k;c.style.width=320*z+"px";c.style.height=240*z+"px"}addEventListener("resize",fit);fit();
function show(n){let p=from[n];const sx=L[p],sy=L[p+1],light=L[p+2],m=L[p+3],z=L[p+4]/8192,cx=L[p+5]/64,cy=L[p+6]/64;p+=7;g.setTransform(2*z,0,0,2*z,320-2*z*cx,240-2*z*cy);g.imageSmoothingEnabled=false;
 g.globalCompositeOperation="source-over";g.drawImage(bg,sx-16,sy-16);
 for(let i=0,f=0;i<m;i++,p+=4){const a=AT[L[p]],b=L[p+3]>>1;if(b!=f){f=b;g.setTransform(2,0,0,2,0,0)}g.globalCompositeOperation=L[p+3]&1?"lighter":"source-over";g.drawImage(at,a[0],a[1],a[2],a[3],L[p+1]+a[4]+(b?0:sx),L[p+2]+a[5]+(b?0:sy),a[2],a[3])}g.setTransform(2,0,0,2,0,0);
 if(light<16){g.globalCompositeOperation="source-over";g.fillStyle="rgba(0,0,0,"+(1-light/16)+")";g.fillRect(0,0,320,240)}}
bg.src="@BG@";at.src="@ATLAS@";
Promise.all([bg.decode(),at.decode()]).then(()=>{const h=location.hash.slice(1);if(h){show(+h%N);return}const t0=performance.now();(function f(t){show(Math.floor(Math.max(0,t-t0)*.06)%N);requestAnimationFrame(f)})(t0)});
</script></html>"""

if __name__ == "__main__":
    out = sys.argv[1]; os.makedirs(out, exist_ok=True); pics = run(); bg = ground(); im, at = A.pack()
    L = []
    for sx, sy, light, s, (z, cx, cy) in pics: s = sorted(s, key=lambda p: p[4]); L += [sx, sy, light, len(s), round(z * 8192), round(cx * 64), round(cy * 64)]; [L.extend((*p[:3], p[3] + 2 * p[4])) for p in s]
    def url(p): b = io.BytesIO(); p.save(b, "PNG", optimize=True); return "data:image/png;base64," + base64.b64encode(b.getvalue()).decode()
    page = PAGE.replace("@AT@", json.dumps(at, separators=(",", ":"))).replace("@N@", str(len(pics))).replace("@LIST@", base64.b64encode(np.array(L, "<i2").tobytes()).decode()).replace("@BG@", url(bg)).replace("@ATLAS@", url(im))
    open(f"{out}/scene.html", "w").write(page)
    ims = [paint(bg, p) for p in pics[::2]]; n = len(ims)
    ts = [int(v) for v in os.environ["LOOK"].split(",")] if "LOOK" in os.environ else [(k * n + n // 2) // 24 * 2 for k in range(24)]
    look = Image.new("RGB", (4 * W, 6 * H))
    for k, v in enumerate(ts[:24]): look.paste(ims[min(n - 1, v // 2)], (k % 4 * W, k // 4 * H))
    look.save(f"{out}/look.png"); pal = look.quantize(255, dither=Image.Dither.NONE); q = [i.resize((2 * W, 2 * H), Image.NEAREST).quantize(palette=pal, dither=Image.Dither.NONE) for i in ims]
    q[0].save(f"{out}/scene.gif", save_all=True, append_images=q[1:], duration=[(30, 30, 40)[i % 3] for i in range(n)], loop=0)
    most = max(len(p[3]) for p in pics)
    print(f"{len(pics)} pictures, {len(pics) / 60:.1f} s; at most {most} sprites in one; {A.bytes // 1024} KB of textures at 4 bits; atlas {im.size}")
