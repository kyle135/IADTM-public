#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The hero of Charon: the salesman who disputes his bill. A sheet of him, to be judged before the game changes.

    charon_salesman.py <out directory>          salesman_sheet.png, salesman.gif

He is a figure of charon_people.py, and is drawn for all eight directions: what he has on one side is never mirrored to the other. The bracelet is
at his left, the thermometer hangs out of the right corner of his mouth. "Low" is the same figure seen from less high up than in the game, to see his face.
"""
import math, multiprocessing, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont
import charon_people as gp
from charon_people import keys, mix

gp.RAMPS.update(foot=[(120, 70, 44), (186, 124, 84), (226, 170, 122), (246, 204, 160)], shorts=[(84, 72, 50), (138, 120, 84), (184, 164, 120), (220, 204, 164)], sandal=[(48, 26, 14), (92, 52, 28), (134, 82, 46), (174, 116, 70)], aloha=[(120, 78, 12), (198, 142, 22), (242, 196, 48), (255, 230, 120)], lens=[(96, 8, 16), (170, 18, 28), (228, 44, 44), (255, 170, 150)], wire=[(58, 44, 20), (112, 86, 34), (168, 132, 56), (228, 196, 112)], hibis=[(120, 14, 24), (196, 30, 36), (236, 74, 54), (255, 150, 110)], leaf=[(20, 74, 44), (34, 118, 62), (66, 168, 84), (132, 210, 120)], bloom=[(176, 70, 20), (240, 128, 36), (255, 178, 66), (255, 222, 130)], petal=[(150, 40, 84), (226, 84, 128), (250, 140, 168), (255, 204, 214)], camel=[(74, 50, 30), (134, 94, 54), (186, 142, 88), (226, 190, 136)], lining=[(48, 18, 44), (92, 34, 74), (140, 58, 106), (180, 92, 138)], suit=[(26, 28, 38), (44, 48, 62), (68, 74, 92), (98, 106, 126)],
    slick=[(48, 18, 12), (92, 38, 22), (134, 60, 34), (176, 92, 54)], jaw=[(64, 40, 32), (104, 72, 54), (146, 106, 80), (170, 128, 98)], case=[(44, 24, 16), (84, 46, 28), (124, 72, 42), (164, 106, 64)])
gp.materials()
for k in ("aloha",): gp.BRIGHT[k] = .10       # Under a lamp or in a cellar: his shirt is seen
MARKS = ("red", "teal", "fire", "yellow", "rust")         # Lethe, Lyssa, Ate, Ker, Ara: on his case, each scratched out

GUNS = ((0, 5), (.04, 5), (.08, 5), (.13, 14), (.24, 4), (.27, 5), (.31, 8), (.38, 4), (.41, 5), (.45, 18), (.56, 4), (.59, 5), (.63, 8), (.7, 24), (.78, 26), (.9, 5), (.94, 5), (.97, 5))      # When, and for how many pictures
MET = {}
def salesman(turn, act, t, wear=0, gun=None, parts="both"):
    """act: stand, bill, walk, run, aim, guns (at whoever is watching). wear: 0 his Hawaiian shirt, 1 torn, 2 the hospital's gown; the tie survives all of it.
    In the game he also has "idle", "fire" and "die", with a gun; and his legs and the rest of him are apart, since he runs one way and shoots another."""
    p = gp.Pose("run" if act in ("walk", "run") else act if act in ("fire", "die") else "idle", t); w = p.w; walk, run = act == "walk", act == "run"
    if walk: p.b = .7 * abs(math.sin(w + .35)) - .5; p.twist *= .55
    f = gp.figure(turn, p, .13 if run else .07, w=100, h=100, foot=66); f.most = 256; b = p.b; up = b + .5 * p.breath
    fl = p.flail; rec = keys(t, (0, 0), (.12, 4.2), (.4, 1.6), (1, 0)) if act == "fire" else 0; f.lean -= rec * .018; g = -rec + (.6 * math.sin(w * 2) if run else 0) + .4 * p.breath
    coat = "aloha" if wear < 2 else "gown"; pace = 1 if run else .45 if walk else 0
    # Legs: shorts to the knee, bare calves, sandals
    for side in (-1, 1) if parts != "top" else ():
        a = w + (0 if side < 0 else math.pi); reach, kick = (8.5, 8.5) if run else (5.4, 2.6)
        if pace: y = reach * math.sin(a) - 1; rise = kick * max(0, math.cos(a + .55)) ** 1.3 + max(0, (1.5 if run else .6) * math.cos(a)); toe = -min(rise * .34, 2.6) if math.sin(a) < .5 else 1.0
        else: y, rise, toe = (1.6 if side > 0 else -1.2) if p.a is None else -4.5 * side, 0, 0
        if act == "die": y += 7 * p.tilt / 1.5 * (1 if side > 0 else .3); rise = max(0, 5 * math.sin(p.tilt * 2)) * (1 if side > 0 else .5)
        hip, foot = np.array((side * 2.6, 0, 17 + b)), np.array((side * 3.2, y, 2.4 + rise)); long = 8.7 if pace else 7.6
        c = f.limb(tuple(hip), tuple(foot), long, long, (side * .18, 1, .1), 2.0, "skin", 1.7, 1.25); c = np.array(c)
        u = c - hip; k = np.linalg.norm(u); u /= k; pole = np.array((side * .18, 1, .1)); q = pole - u * pole.dot(u); q /= np.linalg.norm(q); knee = hip + u * k / 2 + q * math.sqrt(max(long * long - k * k / 4, 0))
        shin = c - knee; f.rod(tuple(knee + shin * .22 + (0, -.55, 0)), tuple(knee + shin * .55 + (0, -.35, 0)), 1.75, "skin", 1.35); f.ball(tuple(knee + (0, .35, 0)), 1.7, "skin", lift=.05)
        f.rod(tuple(hip), tuple(hip + (knee - hip) * .84), 2.65, "shorts", 2.55, lift=.03); v = knee - hip; f.rod(tuple(hip + v * .84), tuple(hip + v * .9), 2.6, "shorts", lift=-.1); down = np.array((0, 0, toe * .5))
        for x in (-.8, .8): f.rod(c + (x, -1.2, -2.0), c + down + (x, 4.6, -2.2), 1.15, "sandal", lift=-.12)      # The sole
        f.rod(c + (0, -.5, -.2), c + down + (0, 3.0, -.5), 1.45, "foot", 1.35, lift=.1)
        for i, x in enumerate((-1.3, -.65, 0, .65, 1.35)): f.ball(c + down + (x, 4.7 - .25 * abs(x + side * -.6), -.8), .55 if x * side > -1 else .75, "foot", lift=.2)
        for y0, z0 in ((2.7, .75), (.9, 1.35)): f.rod(c + down * .5 + (-1.5, y0, z0 - .9), c + down * .5 + (0, y0, z0), .42, "sandal", lift=-.1); f.rod(c + down * .5 + (0, y0, z0), c + down * .5 + (1.5, y0, z0 - .9), .42, "sandal", lift=-.1)
        f.rod(c + (0, 0, 2.2), c, 1.5, "foot")
    if parts != "top": f.rod((-2, 0, 17 + b), (2, 0, 17 + b), 3.4, "shorts")
    if parts == "legs": return f.done()
    # Body: the shirt, loose over a small belly and never tucked in; its hem is late
    sway = (1.9 if run else .9) * math.sin(w * 2 - 1.1) if pace else .35 * math.sin(w); drag = 5.4 * pace; belly = .25 * p.breath
    f.rod((-2.6, .5, 17.4 + b), (2.6, .5, 17.4 + b), 3.9, "shorts")
    if wear < 2:                                    # The belt, just under the hem
        ring = [(5.9 * math.cos(math.pi * i / 12), .5 + 4.1 * math.sin(math.pi * i / 12), 17.7 + b) for i in range(25)]
        for u, v in zip(ring, ring[1:]): f.rod(u, v, .75, "case", lift=.1)
        f.rod((-.7, 4.9, 17.7 + b), (.7, 4.9, 17.7 + b), .85, "yellow", lift=.3)
    if wear < 2:
        body = [((0, 0, 23 + b), (0, .8, 28 + up), 4.5, 4.9), ((-1.2, 2.4 + belly, 23 + b), (1.2, 2.4 + belly, 23 + b), 4.0, 4.0), ((-3.2, .2, 21.6 + b), (-4.4, .3, 28 + up), 3.0, 3.2), ((3.2, .2, 21.6 + b), (4.4, .3, 28 + up), 3.0, 3.2)]
        for u, v, r0, r1 in body: f.rod(u, v, r0, coat, r1)
        hem = []                                    # All round, wider at the bottom; torn, some of it is missing
        for i in range(24):
            a = 2 * math.pi * i / 24; c, q = math.cos(a), math.sin(a); back = max(0, -q)
            if wear == 1 and i in (3, 4, 14, 15, 20): continue
            u, v = (4.7 * c, 3.3 * q + .5 + 1.5 * max(q, 0), 23.5 + b), (5.0 * c, 3.8 * q + .5 + 1.5 * max(q, 0) - (drag * .5 + sway * .6) * (.2 + back), 19.8 + b + drag * .3 * back + (1.0 if wear and i % 2 else 0))
            hem.append((u, v, 2.0, 1.9)); f.rod(u, v, 2.0, coat, 1.9)
        def onto(prims, o, d):                      # Where a ray from outside, towards o, meets the cloth
            key = (tuple(o), tuple(d), tuple(prims))    # The same for all eight directions
            if key not in MET:
                x = np.array(o) + np.array(d) * np.arange(12, 0, -.15)[:, None]; u, v, r0, r1 = (np.array(q, float) for q in zip(*prims)); a = v - u
                t = np.clip(((x[:, None] - u) * a).sum(2) / ((a * a).sum(1) + 1e-9), 0, 1); hit = (np.linalg.norm(x[:, None] - u - a * t[..., None], axis=2) < r0 + (r1 - r0) * t).any(1)
                MET[key] = x[hit.argmax()] if hit.any() else None
            return None if MET[key] is None else MET[key].copy()
        def flower(prims, o, d, size, mat):         # Flat on the cloth: five petals, a heart, two leaves
            c = onto(prims, o, d)
            if c is None: return
            d = np.array(d, float); e1 = np.cross(d, (0, 0, 1)); e1 /= np.linalg.norm(e1); e2 = np.cross(e1, d); c = c - d * .35; size *= 1.0 if gp.K > 2 else 1.12
            for a in (2.6, 5.6): f.rod(tuple(c + (e1 * math.cos(a) + e2 * math.sin(a)) * size * .8), tuple(c + (e1 * math.cos(a) + e2 * math.sin(a)) * size * 1.75 - d * .3), .55 * size, "leaf", .25, lift=.05)
            for k in range(5): a = 2 * math.pi * k / 5 + size; f.ball(tuple(c + (e1 * math.cos(a) + e2 * math.sin(a)) * size * .72), .58 * size, mat, lift=.12)
            f.ball(tuple(c + d * .35), .42 * size, "red" if mat == "white" else "yellow", lift=.2)
        for i, (a, z, size) in enumerate(((56, 22, 1.5), (118, 25.4, 1.35), (130, 18.6, 1.3), (62, 27.2, 1.1), (62, 16.6, 1.3), (20, 25, 1.4), (12, 18.4, 1.35), (165, 23, 1.4), (175, 17, 1.2), (215, 17, 1.4), (255, 18, 1.5), (295, 16.6, 1.4), (335, 20, 1.4), (200, 27, 1.3), (340, 27.4, 1.2), (40, 16.4, 1.2))):
            if wear == 1 and i in (1, 6, 9) or gp.K <= 2 and i in (1, 4, 6, 8, 11, 13, 15): continue        # So small, too many are only noise
            z = 20.2 + (z - 16.4) * .66; a = math.radians(a); flower(body + hem, (0, .4, z + b), (math.cos(a), math.sin(a), 0), size, ("hibis", "petal", "white")[i % 3])
        line = [c for c in (onto(body + hem, (0, .4, z + b), (0, 1, 0)) for z in np.arange(29, 18, -.6)) if c is not None]      # Buttoned up: the edge of its front, and the buttons
        for u, v in zip(line, line[1:]): f.rod(tuple(u + (0, -.45, 0)), tuple(v + (0, -.45, 0)), .85, coat, lift=.2); f.rod(tuple(u + (-.95, -.3, 0)), tuple(v + (-.95, -.3, 0)), .24, coat, lift=-.55)
        for c in line[4::4]: f.ball(tuple(c + (.1, .1, 0)), .6, "white", lift=.2)
        for x in (-1, 1): f.rod((x * 3.4, 3.4, 31.2 + up), (x * 2.3, 5.3, 28.4 + up), 1.2, coat, .7, lift=.25)                  # The points of its collar
        if wear == 1:                               # Torn: the undershirt shows
            f.rod((-4.8, 2.6, 28.5 + up), (-1.6, 5.4, 22.5 + up), 2.0, "white", 1.4, lift=.08); f.rod((3.4, 4.0, 22.5 + b), (1.8, 5.6, 20.8 + b), 1.5, "white", .9, lift=.05); f.ball((-3.0, 5.6, 26 + up), 1.2, "red", lift=.2); f.ball((-5.2, -2.0, 22 + b), 1.9, "white")
    else:
        f.ball((0, 2.6 + belly, 22.6 + b), 4.0, "gown", lift=.03)
        f.rod((0, .2, 18 + b), (0, .8, 28 + up), 4.6, "gown", 5.2)
        for x in (-3.4, 0, 3.4): q = sway * .8; f.rod((x, -.8, 19 + b), (x * 1.25, -1.6 - q - drag * .3, 11.5 + b), 3.0, "gown", 2.7, lift=-.05); f.rod((x, 1.2, 19 + b), (x * 1.2, 1.9 - q * .5, 12 + b), 2.8, "gown", 2.5)
        f.ball((3, 4.8, 23 + up), 1.5, "red", lift=.1); f.ball((-2, 5.2, 20 + b), 1.0, "red", lift=.1)
    f.rod((-5.4, .3, 29.3 + up), (5.4, .3, 29.3 + up), 2.7 + .2 * p.breath, coat)
    # His sample case, on straps: brass corners, five marks, each scratched out
    j = -.6 * pace * math.sin(w * 2 - .9); q = lambda x, y, z: (x, -5.2 - y, z + up + j)
    for x in np.arange(-5.4, 5.5, .6): f.rod(q(x, 0, 20.4), q(x, 0, 31), 1.7, "case"); f.rod(q(x, 2, 20.4), q(x, 2, 31), 1.5, "case")
    for x in (-5.8, 5.8):
        for z in (20.2, 31.2): f.ball(q(x, 1.6, z), 1.7, "yellow")
    f.rod(q(-1.8, 1, 33.2), q(1.8, 1, 33.2), .8, "gun")
    for i, m in enumerate(MARKS):
        x, z = ((-3.4, 28.6), (0, 28.6), (3.4, 28.6), (-1.7, 24), (1.7, 24))[i]; f.rod(q(x - .4, 2.9, z), q(x + .4, 2.9, z), 1.6, m, lift=.2)
        for s in (-1, 1): f.rod(q(x - 1.5, 4.4, z - 1.3 * s), q(x + 1.5, 4.4, z + 1.3 * s), .3, "gun", lift=-.1)
    for x in (-4.9, 4.9): f.rod((x, 3.2, 24 + up), (x * .98, 2.2, 31.8 + up), 1.0, "case", lift=.05)
    # Arms. The hospital's bracelet is on the left
    k = math.sin(w)
    if gun: R, L = mix((4.4, 4.6 + g, 24.6 + up), (13, -4, 37 + b), fl), mix((3, 11.8 + g, 25 + up), (-13, 2, 39 + b), fl)
    elif act == "bill": R, L = (3.2, 9.0, 26 + up), (-3.2, 9.0, 26.6 + up)
    elif act == "aim": R, L = (4.2, 5.4, 25 + up), (2.4, 11.6, 25.6 + up)
    elif act == "guns":                             # Up, right, left, both, and down again
        s0 = min(max(min(t / .14, (1 - t) / .12), 0), 1); s0 = s0 * s0 * (3 - 2 * s0); shot = lambda *at: sum(math.exp(-(t - x) / .045) for x in at if t >= x)
        kr, kl = shot(.24, .56), shot(.38, .56); go = lambda h, a, k: tuple(np.array(h) * (1 - s0) + np.array(a) * s0 + np.array((0, -1.4, 2.4)) * k)
        R, L = go((6.9, 2.4, 18.6 + up), (8.6, 7.6, 28.6 + up), kr), go((-7.6, .8, 17.6 + up), (-8.6, 7.6, 28.6 + up), kl)
    elif run: R, L = (7.0, 1.5 + 8 * k, 23.5 + up + 3 * max(k, 0)), (-7.0, 1.5 - 8 * k, 23.5 + up + 3 * max(-k, 0))
    elif walk: R, L = (6.9, 2.4, 18.6 + up), (-7.8, .6 - 5 * k, 18.8 + up + .8 * abs(k))         # One hand in his pocket: he isn't in a hurry
    else: R, L = (6.9, 2.4, 18.6 + up), (-7.6, .8, 17.6 + up)
    for side, hand in ((1, R), (-1, L)):
        s = (side * 6.6, .4, 29 + up); pole = (side, -.9, -.4)
        u = np.array(hand, float) - np.array(s); u[1] -= 2.5; u /= np.linalg.norm(u); sleeve = [((side * 6.5, .3, 29.3 + up), tuple(np.array(s) + (side * 1.3, 0, 0) + u * 4.2), 2.9, 2.75)]
        if wear < 2:
            f.rod(*sleeve[0][:2], 2.9, coat, 2.75 if not wear or side > 0 else 1.6)
            if not wear or side > 0: flower(sleeve, tuple(np.array(s) + u * 1.6), (side * .92, .39, 0), 1.25, "hibis"); flower(sleeve, tuple(np.array(s) + u * 1.2), (side * .6, -.8, 0), 1.1, "petal")
        else: f.ball((side * 6.9, .3, 29.4 + up), 2.9, coat)
        if gun: pole = (1, -.7, -.6) if side > 0 else (-1, .2, -.7)
        e = f.limb(s, hand, 6.7 if side > 0 or not gun else 7.8, 6.6 if side > 0 or not gun else 7.6, pole, 2.05, "skin", 1.85, 1.3); f.ball(e, 1.5, "skin")
        if act != "guns" or s0 <= .5:                                   # Knuckles and a thumb
            h = np.array(e); way = h - np.array(s); way /= np.linalg.norm(way)
            for k_ in (-1, 0, 1): f.rod(tuple(h + np.array((0, k_ * .95, 0)) + way * .5), tuple(h + np.array((-side * .5, k_ * .85, 0)) + way * 2.3), .62, "foot", .5)
            f.rod(tuple(h + np.array((-side * .9, .9, 0))), tuple(h + np.array((-side * 1.5, 1.5, 0)) + way * 1.3), .6, "foot", .5)
        d = np.array(e) - np.array(s); el = np.array(s) + d / 2; u = np.array(pole, float); u -= d * u.dot(d) / d.dot(d); u /= np.linalg.norm(u); el = el + u * math.sqrt(max(6.65 ** 2 - d.dot(d) / 4, 0)); d = np.array(e) - el; d /= np.linalg.norm(d); e1 = np.cross(d, (0, 0, 1.0)); e1 = e1 / (np.linalg.norm(e1) + 1e-9); e2 = np.cross(e1, d)
        def band(at, r, thick, mat):                # Thin and flat round the wrist
            o = np.array(e) - d * at; ring = [tuple(o + (e1 * math.cos(math.pi * i / 6) + e2 * math.sin(math.pi * i / 6)) * r) for i in range(13)]
            for u, v in zip(ring, ring[1:]): f.rod(u, v, thick, mat, lift=.1)
            return o
        if side > 0 and act != "walk" and wear < 2: o = band(1.6, 1.75, .5, "yellow"); f.ball(tuple(o + (.9, 1.3, .5)), .75, "bone", lift=.25)      # A gold watch. It has stopped
        if side < 0: band(1.6, 1.75, .5, "white")   # The hospital's bracelet
    if act == "guns" and s0 > .5:
        for side, hand, k in ((1, R, kr), (-1, L, kl)):
            h = np.array(hand); d = np.array((side * .8, .5, .3 + .9 * k)); d /= np.linalg.norm(d); up1 = np.array((-side * .1, -.15, 1.0))
            f.rod(tuple(h + d * .8), tuple(h + d * 5.6), .95, "foot", .75, lift=.25); f.rod(tuple(h), tuple(h + up1 * (3.9 - 1.5 * min(k, 1))), .95, "foot", .75, lift=.2)
    if act == "bill":                                                                       # It is long. He has read it before
        u = [(0, 9.6, 29.5 + up), (0, 10.6, 25 + up), (0, 10.2, 19 + up), (0, 9.4 + .4 * math.sin(w), 13 + up), (0, 10.4 + .8 * math.sin(w), 8.5 + up)]
        for a, c in zip(u, u[1:]):
            for x in np.arange(-3, 3.1, .75): f.rod((x, a[1], a[2]), (x, c[1], c[2]), .62, "white", lift=.12)
        for i, z in enumerate(np.arange(10, 29, 2.1)): f.rod((-2.6, 10.1, z + up), (1.4 - (i % 3), 10.1, z + up), .4, "gun"); f.rod((-2.6, 11.4, z + up), (1.4 - (i % 3), 11.4, z + up), .4, "gun")
        f.rod((.6, 11.4, 9 + up), (2.6, 11.4, 9 + up), .7, "red")
    if act == "aim": g = lambda y, z: (3.6, y, z + up); f.rod(g(-1, 24.6), g(9, 25.6), 2.0, "gun"); f.rod(g(9, 25.6), g(18, 26), 1.4, "gun", lift=.12); f.rod(g(5, 24), g(6.5, 19.6), 1.5, "gun")
    if gun: gp.weapon(f, p, gun, g, up, rec, act, t)
    # The tie: round his neck like a scarf, its wide end behind him
    f.rod((-2.5, 1.9, 32 + up), (2.5, 1.9, 32 + up), 3.1, "red"); f.ball((.6, 5.0, 31 + up), 1.5, "red", lift=.1)
    q = (-2.2, -2.6, 32.6 + up)
    for i in range(1, 7):
        a = w * (2 if run else 1) - i * .95; far = 2.9 * i if run else 1.9 * i if walk else .75 * i; fall = (.3 if run else 1.5 if walk else 2.4) * i
        e = (-2.8 - .85 * i - .5 * math.sin(a), -3.6 - far - (1.9 if not pace else 0), 32.6 + up - fall + .4 * i * math.sin(a) * (1 if pace else .3)); r = 1.15 + .17 * i if i < 6 else .5; f.rod(q, e, 1.1 + .17 * (i - 1), "red", r, lift=.04 if i % 2 else -.06); q = e
    # The head, pushed forward: sunglasses, stubble, what is left of his hair, and the thermometer
    n = up - (.35 * 2 * abs(math.sin(w - .1)) if run else 0) - .4; y = 2.7 + 2 * p.hit
    neck, whole, small = np.array((0, y - .6, 33.2 + n)), f.rod, .84      # Drawn large, and set on his shoulders smaller: a grown man's head
    f.rod = lambda p, q, r, mat, r1=None, lift=0.0, loose=False: whole(tuple(neck + (np.array(p) - neck) * small), tuple(neck + (np.array(q) - neck) * small), r * small, mat, None if r1 is None else r1 * small, lift, loose)
    f.ball((0, y, 37.6 + n), 4.3, "skin"); f.ball((0, y + 1.0, 35.4 + n), 3.3, "jaw"); f.ball((0, y + 2.6, 33.8 + n), 1.7, "jaw", lift=.06); f.rod((-3.0, y + 2.4, 36.6 + n), (-2.2, y + 3.5, 36.2 + n), 1.2, "skin", lift=.05); f.rod((3.0, y + 2.4, 36.6 + n), (2.2, y + 3.5, 36.2 + n), 1.2, "skin", lift=.05)
    f.rod((-1.4, y + 3.2, 34.6 + n), (1.4, y + 3.2, 34.6 + n), 1.3, "jaw", lift=-.05)
    f.ball((0, y - .7, 38.9 + n), 4.45, "skin", lift=.04)                                    # His hair has gone from the front: a high forehead, and further back at the temples
    f.ball((-1.0, y + 1.6, 42.0 + n), .8, "skin", lift=.35)
    f.ball((0, y - 2.7, 39.3 + n), 4.35, "slick"); f.ball((0, y - 3.2, 37.4 + n), 4.1, "slick")
    f.rod((0, y - 1.6, 42.6 + n), (0, y + .1, 42.9 + n), 1.0, "slick", .6)                   # What is left of the middle
    for x in (-4.2, 4.2): f.rod((x, y - 2.0, 39.4 + n), (x, y - .5, 38.4 + n), 1.15, "slick", .9); f.rod((x, y - .5, 38.4 + n), (x, y + .5, 36.4 + n), .8, "slick", .5)
    for x in (-4.3, 4.3): f.ball((x, y - .2, 37.2 + n), 1.2, "skin")
    for x in (-1.95, 1.95):                                                                  # Red sunglasses in a wire frame
        for i in range(5): r = 1.72 - .1 * i; f.ball((x, y + 3.35 + .16 * i, 38.5 + n), r, "lens", lift=.02)
        ring = [(x + 1.8 * math.cos(math.pi * k / 8), y + 4.2 - .1 * abs(x) - .5 * abs(math.sin(math.pi * k / 8)), 38.5 + n + 1.7 * math.sin(math.pi * k / 8)) for k in range(17)]
        for u, v in zip(ring, ring[1:]): f.rod(u, v, .2, "wire", lift=.1)
        o = math.copysign(1, x); f.rod((x + 1.75 * o, y + 4.0, 38.9 + n), (4.5 * o, y + .2, 38.4 + n), .27, "wire", lift=.1); f.ball((x - .5, y + 5.05, 39.1 + n), .36, "white", lift=.3)
    f.rod((-.4, y + 4.7, 38.9 + n), (.4, y + 4.7, 38.9 + n), .27, "wire", lift=.1)
    f.rod((0, y + 4.2, 38.4 + n), (0, y + 5.1, 36.9 + n), .6, "skin", .95, lift=.14); f.rod((-1.5, y + 4.3, 35.2 + n), (1.3, y + 4.4, 35.0 + n), .35, "jaw", lift=-.3)      # Nose and mouth
    f.rod((.8, y + 4.0, 34.9 + n), (2.9, y + 7.4, 34.0 + n), .55, "white", lift=.2); f.ball((3.1, y + 7.7, 33.9 + n), .85, "red", lift=.25)
    del f.rod; return f.done()

# ---- The sheet -------------------------------------------------------------------------------------
GAME, LOW = 52, 16
def render(job):
    k, slant, turn, act, t, wear = job; gp.FINE = True; gp.K = k; gp.SI, gp.CO = math.sin(math.radians(slant)), math.cos(math.radians(slant)); return job, salesman(turn, act, t, wear)
def text(d, x, y, s, size, c=(232, 224, 196)): d.text((x, y), s, c, ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf", size), anchor="ma")

def says(d, x, y):                                   # His line, in a bubble above his head
    d.rounded_rectangle((x - 88, y - 28, x + 88, y + 2), 8, (240, 236, 220), (20, 18, 24), 2); d.polygon([(x - 8, y + 1), (x + 8, y + 1), (x, y + 11)], (240, 236, 220)); text(d, x, y - 22, "ASK YOUR DOCTOR", 17, (150, 24, 30))

if __name__ == "__main__":
    out = sys.argv[1]; os.makedirs(out, exist_ok=True); LOOKS = (("FRONT", 4), ("LEFT", 6), ("BACK", 0), ("RIGHT", 2), ("AT A SLANT", 5))
    A = [(8, LOW, d, "stand", .2, 0) for _, d in LOOKS]
    B = [(4, LOW, 5, "stand", .2, 1), (4, LOW, 1, "stand", .2, 1), (4, LOW, 5, "stand", .2, 2), (4, LOW, 1, "stand", .2, 2), (4, LOW, 5, "bill", .2, 0), (4, LOW, 3, "aim", .2, 0), (4, LOW, 2, "walk", .22, 0), (4, LOW, 6, "run", .22, 0), (4, LOW, 4, "guns", .75, 0)]
    C = [(2, GAME, d, a, .15, 0) for a in ("stand", "walk", "run") for d in range(8)]
    MS = {"stand": (8, 110), "walk": (12, 75), "run": (12, 45)}; D = [(4, LOW, d, a, i / n, 0) for a, (n, _) in MS.items() for d in (4, 6, 0, 2) for i in range(n)]; E = [(4, LOW, i / 3, "stand", .2, 0) for i in range(24)]; G = [(2, GAME, d, a, i / n, 0) for a, (n, _) in MS.items() for d in range(8) for i in range(n)]
    H = [(4, LOW, 4, "guns", i / 36, 0) for i in range(36)] + [(2, GAME, d, "guns", i / 36, 0) for d in range(8) for i in range(36)]
    with multiprocessing.Pool(12) as pool: P = dict(pool.map(render, A + B + C + D + E + G + H, 4))
    im = Image.new("RGB", (1900, 1700), (44, 42, 50)); d = ImageDraw.Draw(im); text(d, 950, 14, "THE SALESMAN", 40, (240, 170, 60)); text(d, 950, 66, "EMPLOYEE OF THE MONTH. DISPUTES HIS BILL.", 18)
    def put(im, q, x, foot, zoom=1): p = P[q]; p = p.resize((p.width * zoom, p.height * zoom), Image.NEAREST); im.paste(p.convert("RGB"), (int(x - p.width / 2), int(foot - 66 * q[0] * zoom)), p)
    for i, (n, _) in enumerate(LOOKS): put(im, A[i], 200 + 375 * i, 500); text(d, 200 + 375 * i, 530, n, 20)
    for i, q in enumerate(B): put(im, q, 110 + 208 * i, 800)
    for i, n in enumerate(("SHIRT TORN", "", "SHIRT GONE", "", "READS HIS BILL", "ARMED", "WALKS", "RUNS", "FINGER GUNS")): text(d, 110 + 208 * i, 824, n, 16)
    says(d, 1774, 606)
    text(d, 950, 880, "FROM THE GAME'S CAMERA, TWICE AS LARGE", 18, (240, 170, 60))
    for i, q in enumerate(C): put(im, q, 230 + 212 * (i % 8), 1130 + 240 * (i // 8), 2)
    for i, n in enumerate(("STAND", "WALK", "RUN")): text(d, 60, 1060 + 240 * i, n, 18)
    im.save(f"{out}/salesman_sheet.png")
    films = []                                      # All that moves: turning, and each act from four sides, and from the game's camera
    for k in range(72):
        fr = Image.new("RGB", (1500, 970), (44, 42, 50)); d = ImageDraw.Draw(fr); ms = 50 * k; text(d, 110, 20, "TURNS", 18); put(fr, E[k // 2 % 24], 110, 330)
        for r, (a, (n, each)) in enumerate(MS.items()):
            j = ms // each % n if a != "stand" else k // 3 % n; j = k % n if a == "run" else j
            if r: text(d, 60 if False else 240 + 480 * (r - 1) + 240, 20, {"walk": "WALKS", "run": "RUNS"}[a], 18)
            if r: [put(fr, (4, LOW, t, a, j / n, 0), 280 + 480 * (r - 1) + 130 * c, 330) for c, t in enumerate((4, 6, 0, 2))]
            [put(fr, (2, GAME, t, a, j / n, 0), 110 + 146 * t, 490 + 140 * r) for t in range(8)]
        put(fr, (4, LOW, 4, "guns", k // 2 / 36, 0), 1350, 330); [put(fr, (2, GAME, t, "guns", k // 2 / 36, 0), 110 + 146 * t, 910) for t in range(8)]
        text(d, 1350, 20, "WHEN YOU LEAVE HIM STANDING", 14)
        if .2 < k / 72 < .88: says(d, 1350, 112)
        text(d, 620, 372, "FROM THE GAME'S CAMERA", 16, (240, 170, 60)); films.append(fr)
    pal = Image.new("RGB", (1500, 1940)); pal.paste(films[0], (0, 0)); pal.paste(films[20], (0, 970)); pal = pal.quantize(255, dither=Image.Dither.NONE); q = [f.quantize(palette=pal, dither=Image.Dither.NONE) for f in films]
    q[0].save(f"{out}/salesman.gif", save_all=True, append_images=q[1:], duration=50, loop=0)
