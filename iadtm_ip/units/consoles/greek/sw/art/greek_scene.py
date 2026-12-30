#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""A fight that plays by itself, over and over: how Greek's first game could look and move.

    greek_scene.py <out directory>        writes scene.html (60 pictures a second) and scene.gif

This runs on the PC. It records what each picture is made of, as a list of sprites of the kinds that
Greek's sprite engine has (4-bit colour, mirrored, see-through, added light), and scene.html plays that
list. The fight comes from simple rules and a fixed seed, so it is the same each time.
"""
import base64, io, json, math, os, random, sys
import numpy as np
from PIL import Image, ImageEnhance
import greek_art as ga, greek_people as gp, greek_cars as gc

W, H, SI, CO = 320, 240, gp.SI, gp.CO
rnd = random.Random(7)


class Atlas:
    """Every picture that the scene uses, once: a mirrored one only counts as a flag."""
    def __init__(self): self.ids, self.ims, self.off, self.bytes, self.seen = {}, [], [], 0, set()
    def get(self, key, make, ax, ay, plain=None):
        if key not in self.ids:
            p = make(); b = p.getchannel("A").getbbox() or (0, 0, 1, 1); self.ids[key] = len(self.ims)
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

def draw(i, x, y, add=0): picture.append((i, round(x), round(y), add))
def body(n, turn, act, i, parts="both"):
    turn %= 8; d = turn if turn < 5 else 8 - turn
    return A.get((n, turn, act, i, parts), lambda: gp.frame(n, turn, act, i, parts), gp.WHO and (112 if n == "brute" else 80 if n == "hound" else 88) // 2, gp.FOOT[n], (n, d, act, i, parts))
def art(n, size=None, turn=0.0, anchor=None):
    def make():
        p = ga.SPRITES[n]
        if size: p = p.resize((max(1, size), max(1, round(size * p.height / p.width))), Image.NEAREST)
        return p.rotate(-turn, Image.NEAREST, expand=True) if turn else p
    p = make(); return A.get((n, size, turn), make, p.width // 2, p.height // 2)

def soft(key, w, h, rgb, steps):
    """An ellipse in steps from its middle out: (share of the radius, opacity)."""
    def make():
        y, x = np.mgrid[0:h, 0:w] + .5; d = np.hypot((x - w / 2) / (w / 2), (y - h / 2) / (h / 2)); q = np.zeros((h, w, 4), np.uint8); q[..., :3] = rgb
        for r, o in sorted(steps, reverse=True): q[d <= r, 3] = o
        return Image.fromarray(q, "RGBA")
    return A.get(key, make, w // 2, h // 2)
def puff(k, size, rgb):
    def make():
        f = ga.blob_field(9, 4, 32, 3 + 2.6 * k, 7.5 - 1.5 * k); q = np.zeros((32, 32, 4), np.uint8); m = f > .05
        q[m] = (*rgb, 150 - 28 * k); q[m & (f > .45)] = (*[min(255, c + 26) for c in rgb], 165 - 28 * k); return Image.fromarray(q, "RGBA").resize((size, size), Image.NEAREST)
    return A.get(("puff", k, size, rgb), make, size // 2, size // 2)
def splat(k, mat):
    def make():
        g = np.random.default_rng(k); a = ga.Art(40, 26); y, x = np.mgrid[0:26, 0:40] + .5; m = np.zeros((26, 40), bool)
        for _ in range(11): t, d = g.uniform(0, 6.28), g.random() ** .7; r = 5.5 * (1 - d) + 1.2; m |= np.hypot(x - 20 - 15 * d * math.cos(t), (y - 13 - 9 * d * math.sin(t)) * 1.4) < r
        q = np.zeros((26, 40, 4), np.uint8); q[m] = (*mat, 170); q[m & np.roll(m, 1, 0) & np.roll(m, 1, 1) & (g.random(m.shape) < .16)] = (*[min(255, c + 34) for c in mat], 190); return Image.fromarray(q, "RGBA")
    return A.get(("splat", k, mat), make, 20, 13)
GOO, OIL = (62, 96, 30), (74, 20, 18)


# What each is worth. doc/GREEK_GAME.md has the rules
POINTS = {"ghoul": 100, "hound": 150, "scrapper": 200, "lethe": 250, "lyssa": 250, "burner": 300, "brute": 2000}
GOODS = {"fuel": 50}                            # A maker's goods, shot to pieces
CHAIN, STEP, MOST = 150, 3, 5                   # Pictures that a chain lasts, kills a step, highest multiplier

BIG = {k: v.split() for k, v in {
    "0": ".###. ##.## ##.## ##.## ##.## ##.## .###.", "1": "..##. .###. ..##. ..##. ..##. ..##. .####", "2": ".###. ##.## ...## ..##. .##.. ##... #####",
    "3": "####. ...## ...## .###. ...## ...## ####.", "4": "...## ..### .#.## ##.## ##### ...## ...##", "5": "##### ##... ####. ...## ...## ##.## .###.",
    "6": ".###. ##... ####. ##.## ##.## ##.## .###.", "7": "##### ...## ..##. ..##. .##.. .##.. .##..", "8": ".###. ##.## ##.## .###. ##.## ##.## .###.",
    "9": ".###. ##.## ##.## .#### ...## ...## .###.", "x": "..... ..... ##.## .###. ..#.. .###. ##.##"}.items()}
SMALL = {k: v.split() for k, v in {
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
def number(text, x, y, big, colors):
    for c in text: draw(glyph(c, big, *colors), x, y); x += 7 if big else 4

def syringe(turn):
    def make():
        p = Image.new("RGBA", (13, 13)); c = {"s": (178, 186, 186, 255), "g": (150, 232, 80, 255), "w": (244, 246, 240, 255), "k": (18, 14, 18, 255)}
        for y, r in enumerate(("kkkkkkkkk....", "kswgggwkkkkk.", "kswgggwssssss", "kkkkkkkkkkkk.")):
            for x, v in enumerate(r):
                if v in c: p.putpixel((x, y + 4), c[v])
        return p.rotate(-turn, Image.NEAREST)
    return A.get(("syringe", turn), make, 6, 6)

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

def dust(x, y, n, size, v, wait=0):
    for i in range(n):
        t = 2 * math.pi * (i + rnd.random() * .6) / n; Fx([puff(k, size, (112, 104, 98)) for k in range(5)], 5, x, y, v * math.cos(t), v * .7 * math.sin(t), wait=wait, drag=.93, front=n > 1)

class World:
    def __init__(self):
        self.t = 0; self.shake = 0.0; self.who, self.shots, self.floor, self.solid = [], [], [], []
        self.hero = Hero(self, -24, 150)
        for k, x, y, r in (("fuel", 222, 128, 9), ("fuel", 124, 214, 9), ("rust", 16, 92, 10), ("toxic", 300, 196, 10), ("rust", 282, 200, 10), ("crate", 304, 98, 13), ("crate2", 278, 96, 13), ("crate", 306, 226, 13)): self.solid.append({"k": k, "x": x, "y": y, "r": r, "hp": 3})
        # Vehicles: kind, where they stop, direction, when they come and from where (0: they stand there)
        self.cars = [Vehicle(self, *v) for v in (("ambulance", 46, 44, 2, 0, 0), ("lab", 160, 44, 6, 0, 0), ("government", 274, 44, 6, 470, 380), ("army", 48, 216, 2, 770, -60))]; self.blocks = []
        self.plan = [(50, "ghoul", 336, 120), (62, "ghoul", 340, 168), (80, "ghoul", 150, 262), (120, "ghoul", -18, 120), (150, "ghoul", 336, 100), (190, "ghoul", 96, -10),
                     (330, "scrapper", 340, 150), (340, "scrapper", 338, 116), (350, "scrapper", -20, 176), (390, "hound", 60, 268), (410, "hound", 130, 270), (440, "scrapper", 96, -10), (470, "ghoul", -18, 130),
                     (560, "lethe", 262, 72), (585, "lethe", 288, 72), (640, "burner", 336, 168), (660, "burner", -18, 140), (680, "ghoul", 180, 262), (720, "hound", 340, 120), (740, "ghoul", 226, -10), (770, "scrapper", 200, 264),
                     (980, "brute", 356, 132), (866, "lyssa", 40, 194), (884, "lyssa", 62, 194), (902, "lyssa", 20, 194), (1040, "hound", -20, 180), (1110, "ghoul", -18, 120), (1240, "scrapper", 110, 266), (1270, "hound", 190, 268)]
        self.count = {}; self.score, self.shown_score, self.chain, self.kills, self.best, self.sx, self.sy = 0, 0, 0, 0, 1, 0, 0; self.darts, self.labels = [], []

    # Points: each kill counts the multiplier times; kills in quick succession raise it, a hit ends it
    def times(self): return min(MOST, 1 + self.kills // STEP)
    def earn(self, points, x, y, kill=True):
        if kill: self.kills += 1; self.chain = CHAIN
        n = points * self.times(); self.best = max(self.best, self.times()); self.score += n; self.labels.append([str(n), x, y, 0, HOT if self.times() > 2 else GOLD if self.times() > 1 else PALE])
    def struck(self):
        """The survivor is hit: the chain is over."""
        if self.hero.safe > 0: return
        self.hero.safe, self.hero.lit = 60, 4; self.kills = self.chain = 0; self.count["hits"] = self.count.get("hits", 0) + 1
    def hud(self):
        for t, x, y, age, c in self.labels: number(t, x - 2 * len(t) - self.sx, y - min(age, 24) * .6 - self.sy, False, c)
        number(f"{self.shown_score:06d}", 139 - self.sx, 222 - self.sy, True, PALE)
        if self.chain > 0:
            if self.times() > 1: number(f"x{self.times()}", 185 - self.sx, 222 - self.sy, True, HOT if self.times() > 2 else GOLD)
            n = max(1, self.chain * 20 // CHAIN); draw(A.get(("bar", n), lambda: Image.fromarray(np.array([[(14, 11, 16, 255)] * 44, *[[(14, 11, 16, 255)] + [(240, 158, 46, 255)] * (2 * n) + [(52, 44, 48, 255)] * (42 - 2 * n) + [(14, 11, 16, 255)]] * 2, [(14, 11, 16, 255)] * 44], np.uint8), "RGBA"), 0, 0), 139 - self.sx, 233 - self.sy)

    def boom(self, x, y, big=False):
        self.count["big boom" if big else "boom"] = self.count.get("big boom" if big else "boom", 0) + 1; self.count.setdefault("at", []).append(self.t)
        n = 5 if big else 1
        for i in range(n):
            a = 2.4 * i; d = 0 if not i else 20; Fx([art(f"boom{k}", 64 if not i or not big else 48) for k in range(6)], 5, x + d * math.cos(a), y - 12 + d * .7 * math.sin(a), 0, -.15, wait=i * 4)
        glow = [soft(("blast", o), 190, 130, (255, 150, 50), ((1, o // 3), (.7, o * 2 // 3), (.4, o))) for o in (90, 72, 48, 27)]; Fx(glow, 6, x, y, add=1, front=False)
        for i in range(14 if big else 7):
            t = rnd.uniform(0, 6.28); v = rnd.uniform(1, 2.8); Fx([soft(("spark", k), 3 - k // 2, 3 - k // 2, c, ((2, 255),)) for k, c in enumerate(((255, 240, 160), (252, 183, 58), (238, 106, 30), (160, 42, 18)))], 7, x, y - 10, v * math.cos(t), v * .7 * math.sin(t) - .4, add=1, drag=.96)
        dust(x, y, 10, 30, 2.0, 6); self.shake = 7 if big else 4
        self.floor.append(soft("scorch", 72, 44, (10, 8, 10), ((1, 60), (.75, 110), (.45, 150))) and ("scorch", x, y)); 
        for a in self.who:
            d = math.hypot(a.x - x, (a.y - y) / SI)
            if d < 72 and a.act != "die": a.hurt((18 if a.k == "brute" else 60) if big or d < 34 else 1, x, y)

    def step(self):
        self.t += 1; self.shake *= .88
        for c in self.cars: c.step()
        self.blocks = [b for c in self.cars for b in c.blocks()]
        while self.plan and self.plan[0][0] <= self.t: _, k, x, y = self.plan.pop(0); self.who.append(Foe(self, k, x, y))
        self.hero.step()
        for a in self.who: a.step()
        self.chain -= 1
        if self.chain <= 0: self.kills = 0
        self.shown_score += min(self.score - self.shown_score, 10 * -(-(self.score - self.shown_score) // 120))
        for l in self.labels: l[3] += 1
        self.labels = [l for l in self.labels if l[3] < 45]
        for d in self.darts[:]:
            d[0] += d[2]; d[1] += d[3]
            if math.hypot(d[0] - self.hero.x, d[1] - self.hero.y + 16) < 8: self.struck(); self.spark(d[0], d[1], "ghoul"); self.darts.remove(d)
            elif not (-10 < d[0] < W + 10 and -10 < d[1] < H + 10): self.darts.remove(d)
        self.who = [a for a in self.who if getattr(a, "gone", 0) < 200]
        for s in self.shots[:]:
            s[0] += s[2]; s[1] += s[3]; hit = None; s[4] -= 1
            for a in self.who:
                r = 16 if a.k == "brute" else 9
                if a.act != "die" and abs(s[0] - a.x) < r and abs(s[1] - (a.y - (26 if a.k == "brute" else 9 if a.k == "hound" else 15))) < r + 3: hit = a; break
            if hit: hit.hurt(1, s[0] - s[2] * 9, s[1] - s[3] * 9); self.spark(s[0], s[1], hit.k)
            for b in self.solid:
                if s[5] is b and math.hypot(s[0] - b["x"], s[1] - b["y"] + 12) < 9:
                    hit = b; b["hp"] -= 1; self.spark(s[0], s[1], "steel")
                    if b["hp"] <= 0: self.solid.remove(b); self.earn(GOODS[b["k"]], b["x"], b["y"] - 30, False); self.boom(b["x"], b["y"], True)
            if hit or s[4] < 0 or not (-20 < s[0] < W + 20 and -20 < s[1] < H + 20): self.shots.remove(s)
        Fx.all = [f for f in Fx.all if f.step()]

    def spark(self, x, y, k):
        Fx([art(f"boom{i}", z) for i, z in ((1, 9), (2, 12), (4, 13))], 3, x, y, add=1)
        c = ((178, 226, 92), (110, 160, 50), (60, 96, 30)) if k in ("ghoul", "brute") else ((255, 226, 150), (238, 130, 40), (120, 60, 30)) if k == "steel" else ((214, 60, 44), (150, 30, 28), (90, 16, 20))
        for _ in range(4): t = rnd.uniform(0, 6.28); Fx([soft(("bit", i, q), 2, 2, q, ((2, 255),)) for i, q in enumerate(c)], 5, x, y, rnd.uniform(.4, 1.3) * math.cos(t), rnd.uniform(.4, 1.3) * math.sin(t) + .3)

    def show(self):
        for k, x, y in self.floor: draw(k if isinstance(k, int) else soft("scorch", 72, 44, (10, 8, 10), ((1, 60), (.75, 110), (.45, 150))), x, y)
        for a in self.who:
            if a.down and (a.gone < 150 or a.gone // 4 % 2): a.show()
        for a in [self.hero] + [a for a in self.who if not a.down]:
            w = {"brute": 46, "hound": 30}.get(getattr(a, "k", ""), 22); draw(soft(("shade", w), w, w // 2, (0, 0, 0), ((1, 70), (.8, 120))), a.x + 2, a.y + 1)
        for c in self.cars: c.light()
        for b in self.solid: draw(soft(("shade", 28), 28, 13, (0, 0, 0), ((1, 70), (.8, 120))), b["x"] + 3, b["y"])
        for f in Fx.all:
            if not f.front: f.show()
        for y, _, o in sorted([(self.hero.y, 0, self.hero)] + [(a.y, 1 + i, a) for i, a in enumerate(self.who) if not a.down] + [(c.y + 12, 200 + i, c) for i, c in enumerate(self.cars)] + [(b["y"], 100 + i, b) for i, b in enumerate(self.solid)], key=lambda q: q[:2]):
            if isinstance(o, dict): k = o["k"]; draw(A.get(("solid", k), lambda: SOLID[k], 16, 33), o["x"], o["y"])
            else: o.show()
        for s in self.shots: a = round(math.degrees(math.atan2(s[3], s[2])) / 11.25) * 11.25 + 90; draw(art("bullet", 6, a % 360), s[0], s[1], 1)
        for x, y, vx, vy in self.darts: draw(syringe(round(math.degrees(math.atan2(vy, vx)) / 22.5) * 22.5 % 360), x, y)
        for f in Fx.all:
            if f.front: f.show()
        self.hud()

class Vehicle:
    """It drives in, brakes with a little dust, and stands there with its lights on."""
    def __init__(self, w, kind, x, y, turn, at, start): self.w, self.kind, self.end, self.y, self.turn, self.at, self.start = w, kind, x, y, turn, at, start; self.x = start if at else x; self.on = 0
    def here(self): return not self.at or self.w.t >= self.at + 80
    def step(self):
        self.on = self.w.t // 14 % 2
        if self.at and self.w.t >= self.at:
            t = min(1, (self.w.t - self.at) / 80); old = self.x; self.x = self.start + (self.end - self.start) * (1 - (1 - t) ** 2.2); d = 1 if self.end > self.start else -1
            if t < 1 and self.w.t % 5 == 0 and abs(self.x - old) > .5: dust(self.x - 34 * d, self.y + 11, 1, 16, .3)
    def blocks(self):
        n = {"lab": 4, "government": 2}.get(self.kind, 3); return [(self.x + (i - (n - 1) / 2) * 26, self.y, 17) for i in range(n)] if self.here() else []
    def light(self):
        l = {"lab": 114, "government": 68, "army": 84, "ambulance": 80}[self.kind]; draw(A.get(("under", l), lambda: Image.new("RGBA", (l, 26), (0, 0, 0, 120)), l // 2, 13), self.x + 4, self.y + 3)
        if self.kind == "lab": return
        c = (255, 150, 50) if self.kind == "army" else (90, 130, 255) if self.on else (255, 70, 50)
        draw(soft(("beacon", c), 96, 44, c, ((1, 12), (.7, 26), (.4, 44))), self.x + (12 if self.turn == 2 else -12), self.y + 20, 1)
    def show(self):
        _, ax, foot = gc.car(self.kind, self.turn, self.on); draw(A.get(("car", self.kind, self.turn, self.on), lambda: gc.car(self.kind, self.turn, self.on)[0], ax, foot), self.x, self.y)

SOLID = {k: gp.solid(k) for k in ("fuel", "toxic", "rust", "crate", "crate2")}
def way(dx, dy): return round(math.degrees(math.atan2(dx, -dy / SI)) / 45) % 8
def push(w, a, r):
    for x, y, q in [(b["x"], b["y"], b["r"]) for b in w.solid] + w.blocks:
        dx, dy = a.x - x, (a.y - y) / SI; d = math.hypot(dx, dy) + 1e-6
        if d < q + r: a.x += dx / d * (q + r - d) * .5 + dy / d * .5; a.y += (dy / d * (q + r - d) * .5 - dx / d * .5) * SI

class Hero:
    STRIDE, safe, lit = 38, 0, 0
    def __init__(self, w, x, y): self.w, self.x, self.y, self.go, self.hold, self.phase, self.aim, self.turned, self.gun, self.recoil, self.vx, self.vy, self.idle, self.want = w, x, y, 2, 0, 0.0, 2, 0, 0, 99, 0, 0, 0, None
    PATH = ((0, 128, 150), (170, 172, 176), (290, 120, 128), (400, 150, 196), (520, 200, 160), (610, 150, 118), (720, 110, 186), (820, 190, 196), (930, 120, 130), (1060, 90, 170), (1200, 150, 200), (1330, 200, 176), (1450, 140, 124), (1570, 90, 176), (1700, 190, 190))
    def step(self):
        w = self.w; foes = [a for a in w.who if a.act != "die" and -6 < a.x < W + 6 and -2 < a.y < H + 14]; near = min(foes, key=lambda a: math.hypot(a.x - self.x, a.y - self.y) + (0 if a is self.want else 14), default=None)
        self.want = near; done = not w.plan and not [a for a in w.who if a.act != "die"]
        if done: gx, gy = (self.x, self.y) if w.t < getattr(self, "rest", w.__dict__.setdefault("rest", w.t + 100)) and w.t < w.rest else (380, 150)
        else: gx, gy = [p[1:] for p in self.PATH if p[0] <= w.t][-1]
        dx, dy = gx - self.x, gy - self.y; d = math.hypot(dx, dy); fx, fy = (dx / d, dy / d) if d > 7 else (0, 0)
        for a in foes:
            q = math.hypot(a.x - self.x, a.y - self.y) + .1; r = 66 if a.k == "brute" else 56 if a.k == "burner" else 20
            if q < r: k = 3.2 * (1 - q / r); fx -= (a.x - self.x) / q * k; fy -= (a.y - self.y) / q * k
        if not done:
            fx += max(0, 40 - self.x) * .04 * (w.t > 90) - max(0, self.x - 250) * .04; fy += max(0, 92 - self.y) * .05 - max(0, self.y - 206) * .05
        self.hold -= 1
        if self.hold <= 0:
            g = way(fx, fy) if math.hypot(fx, fy) > .35 else None
            if g != self.go: self.go, self.hold = g, 14
        v = 1.2; self.vx, self.vy = (v * math.sin(self.go * math.pi / 4), -v * SI * math.cos(self.go * math.pi / 4)) if self.go is not None else (0, 0)
        self.x += self.vx; self.y += self.vy; push(w, self, 8); target = None
        if near: target = (near.x + near.vx * 6, near.y + near.vy * 6 - (24 if near.k == "brute" else 8 if near.k == "hound" else 15), None)
        for b in w.solid:
            if b["k"] == "fuel" and math.hypot(self.x - b["x"], self.y - b["y"]) > 66 and sum((2 if a.k == "brute" else 1) for a in foes if math.hypot(a.x - b["x"], a.y - b["y"]) < 46) > 1: target = (b["x"], b["y"] - 12, b)
        self.safe -= 1; self.lit -= 1; self.gun -= 1; self.recoil += 1; self.turned -= 1; want = way(target[0] - self.x, target[1] + 16 - self.y) if target else self.go if self.go is not None else self.aim
        if w.t < 60 or done and self.go is None: want = [2, 1, 2, 3, 3, 2][w.t // 40 % 6] if self.go is None else want
        if want != self.aim and self.turned <= 0: self.aim = (self.aim + (1 if (want - self.aim) % 8 <= 4 else -1)) % 8; self.turned = 3
        if target and self.gun <= 0 and want == self.aim and math.hypot(target[0] - self.x, target[1] - self.y) < 190:
            a = self.aim * math.pi / 4; c, s = math.cos(a), math.sin(a); mx, my = 3.8 * c + 18 * s, -3.8 * s + 18 * c; X, Y = self.x + mx, self.y - my * SI - 26 * CO
            t = math.atan2(target[1] - Y, target[0] - X) + rnd.uniform(-.03, .03); w.shots.append([X, Y, 5.2 * math.cos(t), 5.2 * math.sin(t), 60, target[2]]); self.gun = 8; self.recoil = 0
            g = round(math.degrees(t) / 22.5) * 22.5 + 90; q = math.radians(g - 90); Fx([art("flash0", 14, g % 360), art("flash1", 14, g % 360)], 2, X + 6 * math.cos(q), Y + 6 * math.sin(q), add=1)
            Fx([soft(("lamp", o), 84, 52, (255, 170, 80), ((1, o // 3), (.65, o * 2 // 3), (.35, o))) for o in (48, 24)], 2, X, self.y - my * SI, add=1, front=False)
        back = self.go is not None and (self.go - self.aim) % 8 in (3, 4, 5); old = self.phase
        if self.go is not None:
            self.phase = (self.phase + (-1 if back else 1) * 12 * v / self.STRIDE) % 12; self.idle = 0
            if int(old / 6) != int(self.phase / 6): dust(self.x, self.y, 1, 12, .2)
        else: self.idle += 1
    def show(self):
        if self.safe > 0 and self.safe // 4 % 2 and self.lit <= 0: return                       # Blinks: nothing can hit it
        i = int(self.phase); firing = self.recoil < 14; back = self.go is not None and (self.go - self.aim) % 8 in (3, 4, 5)
        if self.go is None:
            k = self.idle // 7 % 8; draw(body("survivor", self.aim, "idle", k, "legs"), self.x, self.y); up = 0
        else: draw(body("survivor", self.go + (4 if back else 0), "run", i, "legs"), self.x, self.y); up = 1
        if firing: b = 2 * abs(math.sin(2 * math.pi * i / 12 + .35)) + .4 if up else 0; draw(body("survivor", self.aim, "fire", min(5, self.recoil // 2), "top"), self.x, self.y - b * CO)
        elif up: draw(body("survivor", self.aim, "run", i, "top"), self.x, self.y)
        else: draw(body("survivor", self.aim, "idle", self.idle // 7 % 8, "top"), self.x, self.y)

KIND = {"ghoul": (.8, 5, 31, 34), "scrapper": (1.1, 7, 33, 36), "burner": (.62, 12, 78, 34), "lethe": (.7, 6, 128, 36), "lyssa": (.7, 6, 128, 36), "hound": (1.65, 4, 48, 46), "brute": (.62, 52, 50, 44)}  # Speed, hits, reach, stride
class Foe:
    def __init__(self, w, k, x, y): self.w, self.k, self.x, self.y = w, k, x, y; self.v, self.hp, self.reach, self.stride = KIND[k]; self.act, self.c, self.turn, self.lit, self.vx, self.vy, self.down, self.rest, self.px, self.py = "run", rnd.random() * 12, 2, 0, 0, 0, False, 0, 0, 0; self.turned = 0
    def hurt(self, n, x, y):
        self.hp -= n; self.lit = 2; d = math.hypot(self.x - x, self.y - y) + .1; k = .25 if self.k == "brute" else 1.5; self.px, self.py = (self.x - x) / d * k, (self.y - y) / d * k
        if self.hp <= 0 and self.act != "die":
            self.w.earn(POINTS[self.k], self.x, self.y - (56 if self.k == "brute" else 40)); self.act, self.c, self.vx, self.vy = "die", 0.0, 0, 0; self.turn = way(x - self.x, y - self.y); self.px *= 1.3; self.py *= 1.3
    def step(self):
        w, h = self.w, self.w.hero; self.lit -= 1; self.x += self.px; self.y += self.py; self.px *= .82; self.py *= .82
        dx, dy = h.x - self.x, h.y - self.y; d = math.hypot(dx, dy / SI) + .1
        if self.act == "die":
            old = self.c; self.c += 1 / (4 if self.k != "brute" else 5.5)
            if old < 9 <= self.c:
                dust(self.x, self.y, 6 if self.k != "brute" else 14, 16 if self.k != "brute" else 30, .8 if self.k != "brute" else 1.6); w.floor.append((splat(len(w.floor) % 4, GOO if self.k in ("ghoul", "brute") else OIL), self.x - 9 * math.sin(self.turn * math.pi / 4), self.y + 7 * math.cos(self.turn * math.pi / 4)))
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
            if self.k in ("lethe", "lyssa") and (old < 5 <= self.c or old < 8 <= self.c):
                a = self.turn * math.pi / 4; s, c = math.sin(a), math.cos(a); X, Y = self.x + 4 * c + 17 * s, self.y - (17 * c - 4 * s) * SI - 26 * CO
                t = math.atan2(h.y - 16 - Y, h.x - X) + rnd.uniform(-.12, .12); w.darts.append([X, Y, 2.3 * math.cos(t), 2.3 * math.sin(t)]); dust(X, Y, 1, 10, .3)
            if self.k in ("ghoul", "scrapper", "hound") and old < 7.5 <= self.c and d < self.reach * .8 or self.k == "burner" and int(old) != int(self.c) and self.c > 6 and d < 62: w.struck()
            if self.k == "brute" and old < 7.4 <= self.c:
                a = self.turn * math.pi / 4; X, Y = self.x + 26 * math.sin(a), self.y - 26 * SI * math.cos(a); dust(X, Y, 14, 26, 2.2); w.shake = 6; [w.struck()] if math.hypot(h.x - X, (h.y - Y) / SI) < 30 else None; w.floor.append((A.get("crater", crater, 24, 15), X, Y))
            if self.c >= (24 if self.k == "burner" else 12): self.act, self.c, self.rest = "run", 0.0, 40
            return
        g = way(dx, dy); self.rest -= 1; self.turned -= 1
        if g != self.turn and self.turned <= 0: self.turn = (self.turn + (1 if (g - self.turn) % 8 <= 4 else -1)) % 8; self.turned = 5
        if d < self.reach and self.rest <= 0 and g == self.turn and 6 < self.x < W - 6:
            self.act, self.c = "attack", 0.0; w.count[self.k] = w.count.get(self.k, 0) + 1; self.lx, self.ly = dx / d * 2.1, dy / d * 2.1; a = self.turn * math.pi / 4; self.ang = math.atan2(dy, dx); return
        if d < 17: self.vx = self.vy = 0; return
        sx = sy = 0
        for a in w.who:
            if a is not self and a.act != "die":
                q = math.hypot(a.x - self.x, (a.y - self.y) / SI) + .1; r = 34 if "brute" in (a.k, self.k) else 22
                if q < r: sx += (self.x - a.x) / q * (1 - q / r) * 1.6; sy += (self.y - a.y) / q * (1 - q / r) * 1.6
        ux, uy = dx / d + sx, dy / d + sy; n = math.hypot(ux, uy / SI) + .1; self.vx, self.vy = self.v * ux / n, self.v * uy / n
        self.x += self.vx; self.y += self.vy; push(w, self, 6)
        old = self.c; self.c = (self.c + 12 * self.v / self.stride) % 12
        if self.k == "brute" and int(old / 6) != int(self.c / 6): dust(self.x, self.y, 5, 14, .6); w.shake = max(w.shake, 1.6)
        elif self.k == "hound" and self.c < old: dust(self.x, self.y, 1, 12, .2)
    def show(self):
        i = body(self.k, self.turn, self.act, int(self.c) % 12 if self.act != "die" else int(self.c)); draw(i, self.x, self.y)
        if self.lit > 0: draw(i, self.x, self.y, 1)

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
    return im.convert("RGB")

def run():
    """Pictures: (shake x, shake y, light 0 to 16, sprites)."""
    global picture
    w = World(); out = []; end = None
    while end is None or w.t < end:
        w.step(); a = w.t * 2.4; w.sx, w.sy = round(w.shake * math.cos(a)), round(w.shake * .7 * math.sin(a * 1.3)); picture = []; w.show(); assert w.t < 3000, "the fight does not end"
        if end is None and hasattr(w, "rest") and w.hero.x > W + 14: end = w.t + 40
        light = min(16, w.t // 2, 16 if end is None else (end - w.t) // 2); out.append((w.sx, w.sy, light, [p for p in picture if on(p)]))
        if w.t % 120 == 0: print(f"{w.t:5} hero {w.hero.x:4.0f},{w.hero.y:4.0f}  alive", " ".join(f"{a.k}:{a.act}:{a.hp}" for a in w.who if a.act != "die"))
    print("attacks and explosions:", w.count, "score", w.score, "best multiplier", w.best); return out
def on(p): i, x, y, _ = p; w, h = A.ims[i].size; ox, oy = A.off[i]; return -8 < x + ox + w and x + ox < W + 8 and -8 < y + oy + h and y + oy < H + 8

def paint(bg, pic, cache={}):
    """One picture, the way the engine puts it together."""
    sx, sy, light, sprites = pic; c = np.asarray(bg)[16 - sy:16 - sy + H, 16 - sx:16 - sx + W].astype(np.int32).copy()
    for i, x, y, add in sprites:
        if i not in cache: cache[i] = np.asarray(A.ims[i]).astype(np.int32)
        q = cache[i]; X, Y = x + A.off[i][0] + sx, y + A.off[i][1] + sy; x0, y0, x1, y1 = max(X, 0), max(Y, 0), min(X + q.shape[1], W), min(Y + q.shape[0], H)
        if x0 >= x1 or y0 >= y1: continue
        s = q[y0 - Y:y1 - Y, x0 - X:x1 - X]; d = c[y0:y1, x0:x1]; a = s[..., 3:]; d[:] = np.minimum(255, d + s[..., :3] * a // 255) if add else d + (s[..., :3] - d) * a // 255
    return Image.fromarray((c * light // 16).astype(np.uint8), "RGB")

PAGE = """<!DOCTYPE html><html lang="en"><meta charset="utf-8"><title>Greek: the fight on the road</title>
<style>html,body{margin:0;height:100%;background:#0b0a0c}body{display:grid;place-items:center}canvas{image-rendering:pixelated;image-rendering:crisp-edges;image-rendering:pixelated;display:block}</style>
<canvas id="c" width="320" height="240"></canvas><script>
const AT=@AT@,N=@N@,bg=new Image,at=new Image,c=document.getElementById("c"),g=c.getContext("2d");
const raw=atob("@LIST@"),buf=new Uint8Array(raw.length);for(let i=0;i<raw.length;i++)buf[i]=raw.charCodeAt(i);
const L=new Int16Array(buf.buffer),from=[];for(let i=0,p=0;i<N;i++){from.push(p);p+=4+4*L[p+3]}
function fit(){const k=Math.min(innerWidth/320,innerHeight/240),z=k>=1?Math.floor(k):k;c.style.width=320*z+"px";c.style.height=240*z+"px"}addEventListener("resize",fit);fit();
function show(n){let p=from[n];const sx=L[p],sy=L[p+1],light=L[p+2],m=L[p+3];p+=4;g.imageSmoothingEnabled=false;
 g.globalCompositeOperation="source-over";g.drawImage(bg,sx-16,sy-16);
 for(let i=0;i<m;i++,p+=4){const a=AT[L[p]];g.globalCompositeOperation=L[p+3]?"lighter":"source-over";g.drawImage(at,a[0],a[1],a[2],a[3],L[p+1]+a[4]+sx,L[p+2]+a[5]+sy,a[2],a[3])}
 if(light<16){g.globalCompositeOperation="source-over";g.fillStyle="rgba(0,0,0,"+(1-light/16)+")";g.fillRect(0,0,320,240)}}
bg.src="@BG@";at.src="@ATLAS@";
Promise.all([bg.decode(),at.decode()]).then(()=>{const h=location.hash.slice(1);if(h){show(+h%N);return}const t0=performance.now();(function f(t){show(Math.floor(Math.max(0,t-t0)*.06)%N);requestAnimationFrame(f)})(t0)});
</script></html>"""

if __name__ == "__main__":
    out = sys.argv[1]; os.makedirs(out, exist_ok=True); pics = run(); bg = ground(); im, at = A.pack()
    L = []
    for sx, sy, light, s in pics: L += [sx, sy, light, len(s)]; [L.extend(p) for p in s]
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
