#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The salesman, large, for the title: one body whose parts flow into each other, in cloth that folds. Units are centimetres; x to the right, y to whoever looks, z up.

    charon_figure.py OUT [dots a centimetre] [turn in degrees]"""
import ctypes, math, os, subprocess, sys
import numpy as np
from PIL import Image
F = np.float32; V = lambda *a: np.array(a, F)
def noise3(p, s, seed=0):
    """Smooth noise, -1 to 1."""
    q = p / s + seed * 7.3; i = np.floor(q).astype(np.int64); f = (q - i).astype(F); f = f * f * (3 - 2 * f); out = np.zeros(len(p), F)
    for k in range(8):
        o = np.array((k & 1, k >> 1 & 1, k >> 2)); j = i + o; h = (j[:, 0] * 374761393 + j[:, 1] * 668265263 + j[:, 2] * 1274126177) & 0xFFFFFFFF; h = ((h ^ h >> 13) * 1103515245) & 0xFFFFFFFF; w = np.prod(np.where(o, f, 1 - f), axis=1); out += w * (((h >> 8) & 0xFFFF) / 32767.5 - 1).astype(F)
    return out
# ---- Shapes: how far is a point from it
# Each has its kind, its numbers, and its edges; charon_figure.c knows how far a point is from it
def ball(c, e): c, e = V(*c), V(*e); return (0, *c, *e, 0, 0, 0), c - e, c + e
def cone(a, b, r, r2=None, flat=1.0):
    """flat: how deep it is for its width."""
    a, b = V(*a), V(*b); r2 = r if r2 is None else r2; R = max(r, r2); return (1, *a, *b, r, r2, flat), np.minimum(a, b) - R, np.maximum(a, b) + R
def box(c, e, r): c, e = V(*c), V(*e); return (2, *c, *e, r, 0, 0), c - e, c + e
class Part:
    """Shapes that flow into each other by k; then cut by others, and pushed by folds."""
    def __init__(self, m, k, *shapes, cut=None, push=None, grow=1.0, fr=None, swing=None):
        self.m, self.k, self.s, self.cut, self.push, self.fr, self.swing = m, k, shapes, cut, push, fr, swing; self.lo = np.min([s[1] for s in shapes], 0) - grow; self.hi = np.max([s[2] for s in shapes], 0) + grow
    size = 1.0
    def local(self, p):
        if self.fr is not None: p = (p - self.fr[1]) @ self.fr[0]
        if self.size != 1: p = p / self.size
        if self.swing is not None: f = np.clip((125 - p[:, 2]) / 40, 0, 1.2) ** 1.5; p = p - np.stack([self.swing[0] * f, self.swing[1] * f, 0 * f], 1)
        return p
    def flat(self):
        """As charon_figure.c reads it."""
        kind, pu, cl = self.push or (0, (), ()); cut, cu = self.cut or (0, ()); R, T = self.fr if self.fr is not None else (np.eye(3), (0, 0, 0)); fill = lambda v: [*v, *[0] * (8 - len(v))]
        return [len(self.s), kind, len(cl), cut, self.fr is not None, self.swing is not None, self.k, self.size, *self.lo, *self.hi, *np.ravel(R), *T, *(self.swing or (0, 0)), *fill(pu), *fill(cu), *[v for q in self.s for v in q[0]], *[v for q in cl for v in q]]
def core():
    """charon_figure.c, built when it has changed."""
    at = os.path.dirname(os.path.abspath(__file__)); src = f"{at}/charon_figure.c"; to = os.path.abspath(f"{at}/../../../build"); so = f"{to}/libcharon_figure.so"; os.makedirs(to, exist_ok=True)
    if not os.path.exists(so) or os.path.getmtime(so) < os.path.getmtime(src): subprocess.run(["gcc", "-O3", "-march=native", "-ffast-math", "-shared", "-fPIC", "-o", f"{so}.{os.getpid()}", src, "-lm"], check=True); os.replace(f"{so}.{os.getpid()}", so)
    return ctypes.CDLL(so)
two = lambda f: [f(s) for s in (-1, 1)]
def both(f): return [x for s in (-1, 1) for x in f(s)]
# ---- Him
def cloth(at, seam=0):
    """Folds that come from where it is held or bent: where, how far about it, how high, and which way they go."""
    return 2, (seam,), [(*c, r, a, *d) for c, r, a, d in at]
def waves(a, x, y, z, m=0, s=1, seed=0): return 1, (a, x, y, z, m, s, seed), ()
HAIR, BELT, HEM, CLOG, OPEN, NECK, OPEN2 = 1, 2, 3, 4, 5, 6, 7       # What charon_figure.c can cut away
def turn(axis, deg):
    a = math.radians(deg); c, q = math.cos(a), math.sin(a); return np.array({"x": ((1, 0, 0), (0, c, -q), (0, q, c)), "y": ((c, 0, q), (0, 1, 0), (-q, 0, c)), "z": ((c, -q, 0), (q, c, 0), (0, 0, 1))}[axis], F)
def frame(R, pivot, to, g=1.0): return R, V(*to) - R @ V(*pivot) * g
def inside(outer, fr): return outer[0] @ fr[0], outer[0] @ fr[1] + outer[1]
def joint(a, c, l1, l2, pole):
    """Where the knee or the elbow is, and how far the end gets."""
    a, c, pole = V(*a), V(*c), V(*pole); d = c - a; n = float(np.linalg.norm(d)); u = d / n; n = min(n, (l1 + l2) * .998); k = (l1 * l1 - l2 * l2 + n * n) / (2 * n); q = pole - u * (pole @ u); q /= np.linalg.norm(q); return a + u * k + q * math.sqrt(max(l1 * l1 - k * k, 0)), a + u * n
REST = dict(up=0, side=0, lean=0, roll=0, twist=0, hips=0, nod=0, look=0, tip=0, breath=0, belly=0, swing=0, sway=0, brow=0, hands=("gun", "gun"), wrist=((27, 13, 133), (27, 13, 133)), pitch=(0, 0), feet=((9.9, 0, 0, 0), (9.9, 0, 0, 0)), cigar=1, big=(1, 1, 1), lens=1)      # big: head, hands and feet, for a small picture from high up
def him(pose={}):
    """pose: what is other than in REST. Of pairs his right side, which is at the left of the picture, comes first; feet: x, y, z and how far the toes point down."""
    q = {**REST, **pose}; P = []; br, be = q["breath"], q["belly"]; wear = q.get("wear", 0); gown = wear == 2; torn = wear == 1; cloth_ = "gown" if gown else "torn" if torn else "suit"; summer = wear in (3, 4); rag = wear == 4; top_ = "gown" if gown else "ragged" if rag else "shirt"; sandals = q.get("sandals", summer)      # 3 his shirt and shorts, 4 the same torn
    hipsf = frame(turn("z", q["hips"]) @ turn("y", q["roll"]), (0, 0, 88), (q["side"], 0, 78 + q["up"])); upf = frame(turn("z", q["twist"]) @ turn("x", -q["lean"]) @ turn("y", -q["roll"] * .6), (0, 0, 92), (q["side"], 0, 82 + q["up"])); headf = inside(upf, frame(turn("z", q["look"]) @ turn("x", q["lean"] * .7 - q["nod"]) @ turn("y", q["tip"]), (0, -1, 151), (0, .6 + .18 * q["lean"], 148.4 - .06 * abs(q["lean"]) + .4 * br), q["big"][0]))
    now = [headf]; add = lambda *a, fr=None, **k: P.append(Part(*a, fr=now[0] if fr is None else fr, **k))
    # The head: heavy, going down into the neck
    add("skin", 2.4, ball((0, -1.2, 170), (7.9, 9.5, 9.4)), ball((0, 2.2, 163.5), (6.7, 7.4, 8)), ball((0, 4.0, 156.8), (5.0, 5.0, 4.2)), *two(lambda s: ball((s * 4.3, 3.2, 158.4), (3.3, 4.2, 4.4))), *two(lambda s: ball((s * 4.1, 6.7, 163), (2.7, 2.4, 2.3))), cone((-4.6, 7.4, 169.9), (4.6, 7.4, 169.9), 1.3),
        cone((0, 8.6, 168), (0, 11.4, 162.6), 1.1, 1.9), *two(lambda s: ball((s * 1.7, 10.6, 161.9), (1.3, 1.5, 1.1))), ball((0, 3.4, 153.6), (6.0, 5.4, 3.6)))
    add("skin", .8, *both(lambda s: [ball((s * 8.3, -1.2, 165.4), (1.3, 2.7, 3.5)), ball((s * 8.2, -.2, 162.6), (1.0, 1.5, 1.5))]))
    add("skin", 3, cone((0, -1.5, 143), (0, .6, 155), 7.6, 6.9), *two(lambda s: cone((s * 3, -1.5, 152), (s * 14, -2, 145.5), 5.0, 3.6)), fr=upf)
    add("lip", .5, cone((-2.3, 9.0, 157.9), (2.3, 9.0, 157.9), .75), cone((-1.5, 9.2, 157.0), (1.5, 9.2, 157.0), .85))
    add("hair", .8, *both(lambda s: [cone((0, 11.2, 160.1), (s * 3.0, 10.4, 159.3), 1.45, 1.4, .9), cone((s * 3.0, 10.4, 159.3), (s * 5.3, 8.4, 156.2), 1.4, .7, .9)]), push=waves(.16, 6, 0, 4))
    add("hair", 1.5, ball((0, -2.6, 169.6), (8.9, 9.4, 9.7)), cut=(HAIR, ()), push=waves(.22, 0, 2.2, 1.4, 2, 4, 3))      # What is left of it
    add("hair", .6, *two(lambda s: cone((s * 7.7, 1.4, 166.5), (s * 7.1, 3.4, 160.5), 1.0, 1.25, 1)), push=waves(.12, 0, 0, 5))
    add("hair", .5, *two(lambda s: cone((s * 1.7, 9.0, 171.1 + q["brow"]), (s * 6.2, 6.8, 171.5 + q["brow"] * .8), .62, .38)))
    for s in (-1, 1): add("gold", .2, ball((s * 3.75 * (1 + .12 * (q["lens"] > 1)), 9.0 + .8 * (q["lens"] - 1), 166.9), (3.35 * q["lens"], .7 * q["lens"], 3.0 * q["lens"]))); add("lens", .2, ball((s * 3.75 * (1 + .12 * (q["lens"] > 1)), 9.35 + 1.0 * (q["lens"] - 1), 166.9), (3.0 * q["lens"], .85 * q["lens"], 2.65 * q["lens"]))); add("gold", .2, cone((s * 6.9, 8.4, 167.6), (s * 8.4, -.6, 167.2), .28))
    add("gold", .2, cone((-1, 9.7, 167.6), (1, 9.7, 167.6), .32))
    if q["cigar"] and q["lens"] > 1: add("cigar", .2, cone((-2.2, 9.6, 157.6), (-5.6, 16.4, 158.4), 1.3, 1.5)), add("ember", .2, ball((-5.9, 17.1, 158.5), (1.5, 1.4, 1.5)))      # A stump, for the game
    elif q["cigar"]: add("cigar", .2, cone((-2.2, 9.6, 157.6), (-7.6, 20.5, 158.9), 1.05, 1.25)), add("gold", .2, cone((-3.9, 13.0, 158.0), (-4.5, 14.2, 158.15), 1.28)), add("ash", .2, cone((-7.6, 20.5, 158.9), (-8.3, 21.9, 159.1), 1.15, 1.0)), add("ember", .2, ball((-8.35, 22.1, 159.1), (1.0, .9, 1.0)))
    for v in P:
        if v.fr is headf: v.size = q["big"][0]
    now[0] = upf; drop = (q["sway"], q["swing"])
    # Under the shirt
    add("skin", 4, ball((0, -.2, 135), (15, 8.6, 14)), *two(lambda s: ball((s * 5.6, 4.0, 133), (6.4, 4.6, 5.6))))
    if summer: add(top_, 6, cone((-15.5, -1.5, 142), (15.5, -1.5, 142), 6.4), ball((0, -.4, 132), (17.2, 11.0, 16)), ball((0, 5.6 + .5 * br, 107 + be), (17.0 + .3 * br, 16.0 + .4 * br, 15.4)), ball((0, 1.6, 97 + .4 * be), (17.4, 12.8, 9)), cut=(NECK, ()), push=cloth([((0, 21, 108), 9, .4, (1.1, 0, .25)), ((-9, 10, 126), 9, .45, (.8, 0, .5)), ((9, 10, 126), 9, .45, (-.8, 0, .5)), ((14, 8, 97), 9, .5, (.9, 0, .2)), ((-14, 8, 97), 9, .5, (.9, 0, .2))], 1))
    elif not gown: add("shirt", 6, ball((0, -.2, 132), (15.8, 10.2, 16)), ball((0, 5.6 + .5 * br, 107 + be), (16.2 + .3 * br, 15.4 + .4 * br, 15.2)), ball((0, 2, 96 + .4 * be), (15.5, 11.5, 9)), cut=(NECK, ()), push=cloth([((0, 21, 110), 8, .32, (1.1, 0, .25)), ((0, 9, 123), 7, .35, (.5, 0, 1.0)), ((9, 12, 97), 9, .4, (.4, 0, 1.1)), ((-9, 12, 97), 9, .4, (-.4, 0, 1.1))], 1))
    for s in (-1, 1) if not gown else (): add(top_, 1.2, cone((s * 4.6, 5.2, 149), (s * 8.6, 9.4, 143), 2.3, 2.6, .36), cone((s * 8.6, 9.4, 143), (s * 15.5, 10.6, 139.8), 2.6, .5, .36), cone((s * 4.6, 5.2, 149), (s * 2.2, 9.6, 128), 1.6, 1.0, .5))
    now[0] = hipsf; legs_ = len(P)
    if not gown: add("belt", .5, ball((0, -.6, 91), (17.2, 12.6, 16)), cut=(BELT, ())); add("gold", .4, box((0, 11.9, 90.6), (3.0, 1.0, 2.5), .7))
    # Trousers: too short, so his ankles show
    thigh = []; w_ = hipsf
    for i, s in enumerate((-1, 1)):
        fx, fy, fz, toe = q["feet"][i]; top = hipsf[0] @ V(s * 8.0, 0, 86) + hipsf[1]; Rf = turn("z", -s * 9) @ turn("x", -toe); gf = q["big"][2]; foot = frame(Rf, (0, 6 if toe > 0 else -4, 0), (s * fx, fy + (6 if toe > 0 else -4), fz), gf); ank = Rf @ V(0, -1, 9) * gf + foot[1]; kn, an = joint(top, ank, 35.5, 34.5, (s * .22, 1, 0)); sh = (an - kn) / np.linalg.norm(an - kn); folds = cloth([(kn, 9, .4, (.35 * s, .3, .3)), ((top + kn) / 2 + V(0, 5, 6), 11, .3, (.7 * s, 0, .25)), (kn + sh * 17, 15, .35, (.6 * s, .25, .06))]); thigh.append((top, kn))
        R0 = (np.eye(3, dtype=F), V(0, 0, 0)); short = torn and i == 1                               # Of the torn suit, his left leg ends below the knee in rags
        if gown or summer: add("leg", 1.2, cone(top, kn, 7.6, 5.0), cone(kn, kn + sh * 13 - V(0, 1.0, 0), 4.9, 5.0), cone(kn + sh * 13 - V(0, 1.0, 0), an, 5.0, 3.0), fr=R0)
        if summer: add("kaki", 2.0, cone(top, top + (kn - top) * 1.0, 10.0, 10.4), cut=(HEM, (*top, *((kn - top) / np.linalg.norm(kn - top)), 29 - 8 * (rag and i == 0), 3.0 if rag and i == 0 else .3)), push=cloth([((top + kn) / 2 + V(s * 3, 7, 0), 13, .7, (.9, .2, .25))]), fr=R0)
        elif not gown: add(cloth_, 1.2, cone(top, kn, 8.9, 6.6), cone(kn, kn + sh * 28, 6.6, 6.7), cut=(HEM, (*kn, *sh, 7 if short else 24.5, 2.6 if short else .4)), push=folds, fr=R0)
        if not gown and not summer: add("leg", 1.2, cone(kn + sh * (2 if short else 18), kn + sh * 20, 4.9 if short else 4.2, 4.5), cone(kn + sh * 20, an, 4.5 if short else 4.2, 3.0), fr=R0)
        add("skin", .5, ball((0, -1, 9), (.1, .1, .1)), fr=foot); add("skin", 1.0, ball((2.8, -1, 8.4), (1.2, 1.4, 1.4)), ball((-2.8, -1, 8.8), (1.2, 1.4, 1.4)), cone((0, -1, 9), (0, 3, 5), 3.0, 3.2), fr=foot)
        if sandals:                                                                                 # A bare foot on a sole, two straps, five toes
            add("leg", 2.5, ball((s * .6, 5.5, 4.4), (4.7, 7.6, 2.9)), ball((0, -3, 4.6), (3.9, 4.6, 3.6)), fr=foot); add("leg", .5, *[ball((s * (-3.2 + 1.75 * k), 13.2 - .55 * k * (k > 0), 3.6), (1.25 if k == 0 else .98, 2.3, 1.25)) for k in range(5)], fr=foot)
            add("sandal", 1.5, box((s * .6, 3.4, 1.3), (5.4, 12.2, 1.3), 1.2), fr=foot); add("sandal", .4, cone((-5.0 + s * .6, 8.2, 3.0), (s * .6, 7.4, 7.9), 1.3, 1.3, .6), cone((s * .6, 7.4, 7.9), (5.0 + s * .6, 8.2, 3.0), 1.3, 1.3, .6), cone((-4.4, -1.5, 4.0), (0, 1.6, 8.9), 1.1, 1.1, .6), cone((0, 1.6, 8.9), (4.4, -1.5, 4.0), 1.1, 1.1, .6), fr=foot)
        else: add("clog", 4, ball((s * 1.0, 8.5, 4.2), (6.2, 9, 5.0)), ball((0, -3, 3.4), (4.9, 6.2, 4.6)), cut=(CLOG, ()), fr=foot); add("clog", .8, *[cone((g * 4.9, 2.5, 6.4), (g * 4.0, -6.2, 7.0), .75, .75) for g in (-1, 1)], fr=foot); add("clog", 2, box((s * .6, 3, 1.3), (5.9, 12, 1.3), 1.2), fr=foot)
        for v in P:
            if v.fr is foot: v.size = gf
    R0 = (np.eye(3, dtype=F), V(0, 0, 0)); mid = V(0, 0, 0)
    if gown:                                                                                        # It hangs to his knees, and swings after him
        low = [t + (k - t) * 1.12 for t, k in thigh]; at_ = hipsf[0] @ V(0, 0, 92) + hipsf[1]; fr_ = (low[0] + low[1]) / 2; dn = (fr_ - at_) / np.linalg.norm(fr_ - at_); long = np.linalg.norm(fr_ - at_) * .84
        add("gown", 7, cone(hipsf[0] @ V(-5, 0, 92) + hipsf[1], low[0] + V(-3, 0, 0), 12.0, 12.4), cone(hipsf[0] @ V(5, 0, 92) + hipsf[1], low[1] + V(3, 0, 0), 12.0, 12.4), cone(at_, fr_, 12.5, 13.0), fr=R0, cut=(HEM, (*at_, *dn, long, .5)), push=cloth([(fr_ + V(g * 8, 10, 8), 20, .9, (1.1, .2, .06)) for g in (-1, 0, 1)]))
    elif summer: add("kaki", 5, *[cone(hipsf[0] @ V(g * 6, -1, 90) + hipsf[1], t + (k - t) * .35, 10.8, 10.0, 1) for g, (t, k) in zip((-1, 1), thigh)], ball(hipsf[0] @ V(0, -1, 89) + hipsf[1], (16.2, 11.6, 9)), fr=R0, push=cloth([(hipsf[0] @ V(0, 9, 82) + hipsf[1], 9, .5, (.8, 0, .5))]))
    else: add(cloth_, 5, *[cone(hipsf[0] @ V(g * 6, -1, 90) + hipsf[1], t + (k - t) * .35, 10.6, 8.6, 1) for g, (t, k) in zip((-1, 1), thigh)], ball(hipsf[0] @ V(0, -1, 89) + hipsf[1], (16.4, 11.6, 9)), fr=R0, push=cloth([(hipsf[0] @ V(0, 9, 82) + hipsf[1], 9, .5, (.8, 0, .5))]))
    tops_ = len(P)
    # The jacket hangs open
    now[0] = upf
    if gown:
        add("gown", 7, cone((-15.5, -1.5, 142), (15.5, -1.5, 142), 6.6), ball((0, -.4, 132), (17.4, 11.2, 16)), ball((0, 5.4 + .5 * br, 107 + be), (17.2 + .3 * br, 16.2 + .4 * br, 15.8)), ball((0, 1.5, 95), (17.6, 13.0, 11)), cut=(NECK, ()), push=cloth([((0, 21, 104), 12, .5, (1.1, 0, .2)), ((-10, 10, 126), 10, .5, (.8, 0, .5)), ((10, 10, 126), 10, .5, (-.8, 0, .5))]))
        for s in (-1, 1): add("strap", .6, cone((s * 13.2, 2, 149.3), (s * 13.6, 9.6, 138), 1.5, 1.5, .6), cone((s * 13.6, 9.6, 138), (s * 17.0, 6, 116), 1.5, 1.4, .6), cone((s * 17.0, 6, 116), (s * 15, -11, 112), 1.4, 1.4, .6))
    elif summer:
        for s in (-1, 1): add("strap", .6, cone((s * 13.2, 2, 149.0), (s * 13.6, 9.8, 138), 1.5, 1.5, .6), cone((s * 13.6, 9.8, 138), (s * 17.0, 6, 116), 1.5, 1.4, .6), cone((s * 17.0, 6, 116), (s * 15, -11, 112), 1.4, 1.4, .6))
    else: add(cloth_, 6, cone((-16.5, -2, 142.5), (16.5, -2, 142.5), 6.8), ball((0, -1.0, 131), (19.8, 12.4, 17)), ball((0, .2, 108), (18.8, 12.6, 19)), ball((0, .8, 92), (20.6, 12.8, 12)), cut=(OPEN, ()),
        push=cloth([((s * 17, 6, 108), 11, .6, (.5 * s, 0, .75)) for s in (-1, 1)] + [((s * 15, 8, 134), 8, .5, (.55 * s, 0, .8)) for s in (-1, 1)] + [((s * 17, 9, 90), 9, .5, (1.1, 0, .1)) for s in (-1, 1)]))
    if not gown and not summer: P[-1].swing = drop
    for s in (-1, 1):
        if not gown and not summer: add("lapel" if not torn else "torn", 1.0, cone((s * 6.4, 5.0, 149.5), (s * 11.4, 9.9, 139), 2.0, 3.6, .30), cone((s * 11.4, 9.9, 139), (s * 12.4, 11.2, 131), 3.6, 3.7, .30), cone((s * 12.4, 11.2, 131), (s * 11.9, 12.6, 113), 3.6, .7, .30))
        # Arms. The hands have a frame of their own, which the wrist turns
        i = (s + 1) // 2; wx, wy, wz = q["wrist"][i]; sh = (s * 18.5, -2, 141.5 + .3 * br); el, wr = joint(sh, (s * wx, wy, wz), 23, 20.5, (s * .9, -.35, -1)); u = (wr - el) / np.linalg.norm(wr - el); kind = q["hands"][i]
        bare = gown or summer or torn and i == 0                                                              # The right sleeve is gone at the shoulder of the torn one; the gown has short ones
        if bare: add("skin", 1.2, ball(sh, (5.6, 5.4, 5.6)), cone(sh, el, 5.3, 4.3), cone(el, el + u * 8, 4.3, 4.4), cone(el + u * 8, wr, 4.4, 2.9), fr=upf)
        if bare: v_ = (el - sh) / np.linalg.norm(el - sh); off = torn or rag and i == 0; add(top_ if summer else cloth_, 1.5, ball(sh, (6.9, 6.7, 6.9)), cone(sh, sh + v_ * (19 if summer else 15), 6.7, 7.4 if summer else 7.0), cut=(HEM, (*sh, *v_, 5.5 if off else 14.5 if summer else 11, 2.4 if off else .3)), fr=upf)
        else: add(cloth_, 3.5, ball(sh, (6.8, 6.6, 6.8)), cone(sh, el, 6.3, 5.3), cone(el, wr, 5.4, 4.5), push=cloth([(el, 7, .75, (.35 * s, .2, .9)), ((el + wr) / 2, 6, .5, u * .9), ((s * 21, 2, 136), 6, .5, (.8 * s, 0, .5))]), cut=(HEM, (*wr, *u, .5, 0)))
        if kind == "gun": Rh = turn("x", q["pitch"][i])
        else: y_ = u; x_ = np.cross(y_, V(0, 0, 1)); x_ /= np.linalg.norm(x_); Rh = np.stack([x_, y_, np.cross(x_, y_)], 1) @ turn("y", s * 70)
        hf = inside(upf, frame(Rh, (0, 0, 0), wr)); add("skin", 1.1, cone(wr - u * 3, wr + u * 2.5, 2.9, 2.6))
        if kind == "gun":
            h = V(-s * .4, 4.5, 4.2); add("skin", 1.1, cone((0, .5, .5), h, 2.7, 2.6), ball(h + V(0, 1.2, .6), (2.5, 3.9, 3.9)), cone(h + V(s * .4, 3.2, 2.9), h + V(s * 1.7, 8.0, 4.6), 1.25, 1.1), cone(h + V(s * 1.7, 8.0, 4.6), h + V(s * 2.9, 12.4, 5.6), 1.1, .9), cone(h + V(-s * 1.0, 1.2, 3.2), h + V(-s * 2.0, 2.0, 7.2), 1.3, 1.1), cone(h + V(-s * 2.0, 2.0, 7.2), h + V(-s * 1.9, 1.5, 10.8), 1.1, .85), fr=hf)
            for j in range(3): a = h + V(s * (1.0 - .25 * j), 3.9 - .35 * j, .9 - 2.1 * j); add("skin", .6, cone(a, a + V(-s * .6, 3.1, .1), 1.15, 1.1), cone(a + V(-s * .6, 3.1, .1), a + V(-s * 2.5, 1.9, -.2), 1.1, .95), fr=hf)
        else:
            add("skin", 1.1, cone((0, 0, 0), (0, 4.5, 0), 2.6, 3.0), ball((0, 6, 0), (3.5, 3.6, 2.6)), cone((-3, 3.5, 1), (-2.2, 7.5, 2.6), 1.3, 1.0), fr=hf)
            for j in range(4): a = V(-2.7 + 1.8 * j, 8.6 - .3 * abs(j - 1.5), .6); add("skin", .5, cone(a, a + V(0, .3, -2.9), 1.15, 1.05), cone(a + V(0, .3, -2.9), a + V(0, -2.4, -3.4), 1.05, .9), fr=hf)
        for v in P:
            if v.fr is hf: v.size = q["big"][1]
    add("case", 1, box((0, -16.5, 134), (16, 5.5, 17), 2.5)); [add("gold", .5, box((s * 14.2, -16.5, 149), (2.6, 6.1, 2.6), 1.4)) for s in (-1, 1)]
    if q.get("gun"):                                                                                # Held in both hands, level however far he leans; y along the barrel, from the grip
        l_ = math.radians(q["lean"] * .9 + q.get("rise", 0)); G = frame(np.array(((1, 0, 0), (0, math.cos(l_), -math.sin(l_)), (0, math.sin(l_), math.cos(l_))), F), (0, 0, 0), q["hold"], 1.0); G = inside(upf, G); rod = lambda m, a_, b_, r0, r1=None: add(m, .3, cone(a_, b_, r0, r0 if r1 is None else r1), fr=G); blk = lambda m, c_, h_, k_=.8: add(m, .4, box(c_, h_, k_), fr=G); g_ = q["gun"]
        if g_ == "rifle": blk("case", (0, -9, -1), (1.7, 9, 3.2)); blk("steel", (0, 8, .6), (2.0, 11, 2.8)); rod("steel", (0, 18, 1.4), (0, 46, 1.4), 1.15); rod("case", (0, 17, -.4), (0, 30, 0), 2.2); blk("steel", (0, 8, -6), (1.4, 2.4, 5)); rod("steel", (0, 2, 5.2), (0, 14, 5.2), 1.5)
        if g_ == "scatter": blk("case", (0, -8, -1), (1.9, 8, 3.4)); blk("steel", (0, 6, .5), (2.6, 7, 3)); [rod("steel", (x_, 12, 1.4), (x_, 38, 1.4), 2.0) for x_ in (-2.0, 2.0)]; rod("red", (0, 18, -1.6), (0, 29, -1.6), 2.7)
        if g_ == "repeater": blk("steel", (0, 4, 1), (3.4, 11, 4)); [rod("steel", (3 * math.cos(a_), 14, 1 + 3 * math.sin(a_)), (3 * math.cos(a_), 44, 1 + 3 * math.sin(a_)), .95) for a_ in np.arange(5) * 2 * math.pi / 5]; rod("gold", (0, 24, 1), (0, 26, 1), 4.2); rod("gold", (0, 40, 1), (0, 42, 1), 4.2); blk("red", (-5.5, 3, -4), (3.4, 5, 5))
        if g_ == "rocket": rod("steel", (0, -26, 7), (0, 40, 7), 5.2); rod("red", (0, 40, 7), (0, 52, 7), 5.6, 1.2); rod("gold", (0, -30, 7), (0, -24, 7), 6.6, 5.6); blk("case", (0, 4, 0), (1.6, 2.4, 4)); blk("case", (0, 22, 0), (1.6, 2.4, 4))
        if g_ == "pump": rod("glass", (0, -6, 5), (0, 16, 5), 5.4); rod("steel", (0, 16, 5), (0, 40, 3), 2.2, 1.5); rod("gold", (0, 38, 3), (0, 44, 3), 2.2, 4.4); rod("gold", (0, -12, 5), (0, -7, 5), 3.0, 5.6); blk("case", (0, 2, -2), (1.6, 2.6, 4)); rod("red", (0, 22, 0), (0, 30, -.5), 2.8)
    if q.get("pole"): u_, v_ = V(*q["pole"][0]), V(*q["pole"][1]); w_ = (v_ - u_) / np.linalg.norm(v_ - u_); R_ = frame(np.stack([np.cross(w_, V(1, 0, 0)) / np.linalg.norm(np.cross(w_, V(1, 0, 0))), V(1, 0, 0) - w_ * w_[0], w_], 1), (0, 0, 0), v_); add("case", .6, cone(u_, v_, 1.7, 1.9), fr=(np.eye(3, dtype=F), V(0, 0, 0))); add("case", 1, box((0, 0, 14), (8, 1.1, 20), 1.0), fr=R_)      # A paddle: its grip, and where the blade begins
    if q.get("only"): legs = {id(v) for v in P[legs_:tops_]}; P = [v for v in P if (id(v) in legs) == (q["only"] == "legs")]      # So that he can run one way and shoot another
    return P
RGB = {"kaki": (150, 134, 98), "sandal": (82, 52, 32), "ragged": (190, 142, 44), "leg": (168, 118, 90), "torn": (92, 116, 132), "gown": (122, 142, 138), "strap": (86, 52, 32), "hull": (92, 64, 46), "deck": (112, 84, 60), "chrome": (150, 156, 164), "vinyl": (44, 122, 120), "foam": (206, 176, 96), "white": (186, 188, 180), "tar": (34, 30, 32), "amber": (255, 176, 74), "steel": (66, 70, 78), "red": (142, 44, 34), "glass": (86, 158, 92), "skin": (176, 124, 92), "lip": (140, 78, 64), "hair": (84, 42, 26), "gold": (158, 122, 54), "lens": (128, 18, 22), "cigar": (84, 52, 32), "ash": (134, 130, 122), "ember": (255, 130, 40), "shirt": (196, 148, 46), "belt": (176, 170, 154), "suit": (98, 124, 142), "lapel": (108, 134, 152), "clog": (112, 130, 52), "case": (92, 56, 34)}
SHINE = {"kaki": (.03, 8), "sandal": (.08, 12), "ragged": (.02, 6), "leg": (.08, 14), "torn": (.03, 6), "gown": (.03, 8), "strap": (.06, 10), "hull": (.05, 9), "deck": (.03, 8), "chrome": (.55, 36), "vinyl": (.16, 20), "foam": (.0, 4), "white": (.12, 20), "tar": (.05, 8), "amber": (.2, 9), "steel": (.22, 22), "red": (.10, 14), "glass": (.35, 40), "skin": (.10, 14), "lip": (.12, 16), "hair": (.10, 12), "gold": (.5, 26), "lens": (.55, 50), "cigar": (.05, 8), "ash": (0, 1), "ember": (0, 1), "shirt": (.02, 6), "belt": (.10, 12), "suit": (.03, 6), "lapel": (.04, 6), "clog": (.06, 9), "case": (.08, 10)}
def colour(m, p, n):
    """What is printed or grown on it."""
    c = np.tile(V(*RGB[m]), (len(p), 1)); x, y, z = p.T
    if m == "skin":
        t = noise3(p, 5, 4); c *= (1 + .05 * t + .035 * noise3(p, .9, 6))[:, None]; red = np.exp(-((np.abs(x) - 4.4) ** 2 / 7 + (z - 163) ** 2 / 7)) * (y > 4) + np.exp(-(x ** 2 / 4 + (z - 162.2) ** 2 / 5)) * (y > 9) + .5 * np.exp(-((np.abs(x) - 8.4) ** 2 / 2 + (z - 165) ** 2 / 9)) * (z > 158); c += red[:, None] * V(22, -14, -14)
        beard = np.clip(1.15 - np.hypot(x / 7.4, (z - 156.8) / 5.8) ** 2, 0, 1) * (y > 0) * (z > 150) * (z < 163); c *= (1 - .34 * beard * (.75 + .35 * noise3(p, .45, 8)))[:, None]; c += beard[:, None] * V(-6, 0, 6)
        q = np.exp(-(x / 5.2) ** 2 - ((z - 133) / 7.5) ** 2) * (y > 3) * (z < 147); s = np.sin(x * 5.2 + 2.6 * noise3(p, 2.2, 3) + np.sin(z * 1.7)) * np.sin(z * 2.1 + x * 1.8 + 3 * noise3(p, 1.6, 11)); c *= (1 - .55 * q * np.clip(s * 1.6 + .25, 0, 1))[:, None]
    if m in ("shirt", "ragged"):                                                                                # Hibiscus: five petals each, and leaves
        g = 9.2; z = z / (1.9 if n else 1); x = x / (1.9 if n else 1); r = np.round(z / g); u = x + (r % 2) * g / 2; k = np.round(u / g); h = (k * 127.1 + r * 311.7); dx, dz = u - k * g + 1.1 * np.sin(h), z - r * g + 1.1 * np.cos(h * 1.3); a, d = np.arctan2(dz, dx) + h, np.hypot(dx, dz); edge = 3.5 * (.62 + .38 * np.abs(np.cos(2.5 * a))); kind = ((k * 3 + r * 5) % 3).astype(int)
        leaf = (np.abs(np.sin(a * 1.0 + .6)) > .93) & (d < 5.2) & (d > 2.4); c[leaf] = V(74, 92, 48); m_ = d < edge; c[m_] = np.array(((150, 46, 40), (176, 92, 92), (188, 176, 150)), F)[kind[m_]] * (.78 + .22 * np.clip(d[m_] / 3, 0, 1))[:, None]; c[d < .8] = V(206, 168, 70)
        c *= (1 + .04 * np.sin(x * 9) * np.sin(z * 9))[:, None]
    if m == "leg": c *= (1 + .05 * noise3(p, 5, 4) + .04 * noise3(p, .9, 6))[:, None]; h_ = np.sin(x * 5.2 + 2.6 * noise3(p, 2.2, 3)) * np.sin(z * 2.1 + 3 * noise3(p, 1.6, 11)); c *= (1 - .28 * np.clip(h_ * 1.6, 0, 1))[:, None]
    if m == "torn":                                                                                # Slit, singed and bloody
        g_ = noise3(p * np.array((1.0, 1.0, .55), F), 4.6, 21); c *= (1 + .06 * noise3(p, 7, 3))[:, None]; dirt = np.clip(noise3(p, 9, 13) + .15, 0, 1); c = c * (1 - .42 * dirt[:, None]); rim = (g_ > .40) & (g_ <= .50); hole = g_ > .50; c[rim] = V(30, 34, 38); c[hole] = V(150, 102, 76); b_ = noise3(p, 6.5, 33) > .52; c[b_ & ~hole] = V(92, 26, 24)
    if m == "gown":                                                                                # The hospital's print, and what it has been through
        u_, v_ = x + 3.5 * (np.round(z / 7) % 2), z; d_ = np.hypot((u_ + 3.5) % 7 - 3.5, (v_ + 3.5) % 7 - 3.5); c *= (1 + .05 * noise3(p, 6, 3))[:, None]; c[d_ < 1.25] = V(62, 94, 104); s_ = np.clip(noise3(p, 9, 17) - .15, 0, 1); c *= (1 - .45 * s_)[:, None] * V(1, .97, .86); c[noise3(p, 6, 41) > .62] = V(98, 34, 28)
    if m in ("suit", "lapel"):
        c *= (1 + .05 * noise3(p, 7, 3) + .035 * np.sin(x * 7 + z * 7) * np.sin(x * 7 - z * 7))[:, None]; strap = (np.abs(np.abs(x) - 14.6) < 1.5) & (y > 0) & (z > 108) & (m == "suit") & (np.abs(x) < 18); c[strap] = V(86, 52, 32); stain = np.clip(noise3(p, 6, 13) - .35, 0, 1) * np.clip((40 - z) / 36, 0, 1); c *= (1 - .5 * stain)[:, None]
    if m in ("shirt", "ragged") and n: c = np.clip((c - 100) * 1.35 + 112, 20, 255)
    if m == "kaki": c *= (1 + .05 * noise3(p, 6, 3) + .03 * np.sin(z * 8))[:, None]; s_ = np.clip(noise3(p, 8, 23) - .25, 0, 1); c *= (1 - .4 * s_)[:, None]
    if m == "ragged": g_ = noise3(p * np.array((1.0, 1.0, .55), F), 4.6, 21); dirt = np.clip(noise3(p, 9, 13) + .05, 0, 1); c = c * (1 - .38 * dirt[:, None]); rim = (g_ > .18) & (g_ <= .28); hole = g_ > .28; c[rim] = V(60, 40, 18); c[hole] = V(160, 110, 82); c[(noise3(p, 6.5, 33) > .34) & ~hole] = V(104, 26, 22)
    if m in ("shirt", "ragged"): b_ = (np.abs(x) < .55) & (y > 6) & (z < 132); c[b_] *= .62; k_ = (np.hypot(x, (z + 4) % 8 - 4) < 1.15) & (y > 6) & (z < 131); c[k_] = V(222, 214, 190)
    if m == "case":                                                                                 # Stickers from five makers, and worn leather
        c *= (1 + .10 * noise3(p, 3, 5))[:, None]
        for i_, (a_, b_, w_, h_, t_, k_) in enumerate(((-7, 141, 5, 3.4, .2, (226, 190, 70)), (6, 142, 4.2, 4.2, -.3, (64, 168, 156)), (-5, 130, 4.4, 3.6, -.15, (206, 72, 52)), (7, 130, 5, 3.2, .25, (222, 212, 184)), (0, 121, 5.4, 2.8, -.08, (116, 158, 74)))):
            u = (x - a_) * math.cos(t_) + (z - b_) * math.sin(t_); v = (z - b_) * math.cos(t_) - (x - a_) * math.sin(t_); w_, h_ = w_ * (1.15 if n else 1), h_ * (1.3 if n else 1); on = (np.abs(u) < w_) & (np.abs(v) < h_) & (y < -20); c[on] = k_; c[on & (np.abs(v) < h_ * .28) & (np.abs(u) < w_ * .7)] *= .45
    if m in ("hull", "deck", "carved", "oak"): g_ = noise3(p * np.array((.06, 1, 1), F), 2.2, 5); c *= (1 + .16 * g_ + .10 * noise3(p, 9, 7))[:, None]
    if m == "deck": c[np.abs((x + 400) % 24 - 12) < .7] *= .45
    if m == "vinyl": c *= (1 + .12 * noise3(p, 6, 9) + .05 * noise3(p, 1.2, 4))[:, None]
    if m == "clog": q = np.hypot((x + 1.6) % 3.2 - 1.6, (y - 8) % 3.2 - 1.6) < .62; c[q & (z > 6.3) & (y > 5)] = V(26, 30, 14)
    if m == "ash": c *= (1 + .25 * noise3(p, .6, 2))[:, None]
    return c
GLOWS = ("flame", "hot", "visor", "screen", "board", "arrow")                # These give light themselves
BODY = core()
def draw(scale=3.0, turned=-9, tilt=7, ss=2, pose={}, game=False, size=(104, 184, 178), wide=1.0, parts=None, light=None):
    P = him(pose) if parts is None else parts; k = scale * ss; W, H = round(size[0] * scale) * ss, round(size[1] * scale) * ss; a, b = math.radians(turned), math.radians(tilt); R = np.array(((math.cos(a), -math.sin(a), 0), (math.sin(a), math.cos(a), 0), (0, 0, 1)), F) @ np.array(((1, 0, 0), (0, math.cos(b), -math.sin(b)), (0, math.sin(b), math.cos(b))), F)
    ray = R @ V(0, -1, 0); ux, uz = R @ V(1, 0, 0), R @ V(0, 0, 1); X, Z = np.meshgrid((np.arange(W) + .5) / k - size[0] / 2, size[2] - (np.arange(H) + .5) / k); o = X.reshape(-1, 1).astype(F) * ux + (Z.reshape(-1, 1).astype(F) - 90) * uz + V(0, 0, 90) - ray * (115 if parts is None else 190)
    BIG = V(1 / wide, 1 / wide, 1)
    fa = math.radians(pose.get('fall', 0)); FR = turn('x', pose.get('fall', 0)); pv = V(0, -9, 0); up_ = V(0, pose.get('slide', 0), 13 * math.sin(fa) + pose.get('bounce', 0))         # He goes over backwards, about his heels, and ends on his case
    there = (lambda p: p * BIG) if not fa and not pose.get('bounce') else (lambda p: (p * BIG - pv - up_) @ FR + pv)
    key = R @ (V(-.52, .62, .58) if not game else V(-.46, .58, .68)); key = key if light is None else R @ V(*light); key /= np.linalg.norm(key); rim = R @ V(.80, -.38, .46); rim /= np.linalg.norm(rim)
    w_ = np.array([*BIG, *pv, *up_, *np.ravel(FR), bool(fa or pose.get("bounce")), *[v for q in P for v in q.flat()]], F); o = np.ascontiguousarray(o, F); out = np.zeros((W * H, 10), F); ptr = lambda a: np.ascontiguousarray(a, F).ctypes.data_as(ctypes.POINTER(ctypes.c_float)); ray, key = V(*ray), V(*key)
    BODY.figure(ptr(w_), len(P), ptr(o), W * H, ptr(ray), ptr(key), ctypes.c_float(232 if parts is None else 380), out.ctypes.data_as(ctypes.POINTER(ctypes.c_float)))
    i = np.nonzero(out[:, 0])[0]; p = o[i] + out[i, 1:2] * ray; n = out[i, 2:5]; part = out[i, 5].astype(int); amb, shade = out[i, 6], out[i, 7]; M = np.array([q.m for q in P])[part]
    col = np.zeros_like(p); nl = n @ key; half = key - ray; half /= np.linalg.norm(half); nh = np.clip(n @ half, 0, 1); rl = np.clip(n @ rim, 0, 1) * np.clip(1 + n @ ray, 0, 1) ** 1.5
    for m in np.unique(M):
        w = M == m; c = np.zeros((w.sum(), 3), F); j_ = part[w]
        for v in np.unique(j_): c[j_ == v] = colour(m, P[v].local(there(p[w][j_ == v])), game)
        l = nl[w]; sh = shade[w]; wrap = .30 if m == "skin" else .10; dif = np.clip((l + wrap) / (1 + wrap), 0, 1) * (sh if m != "skin" else .12 + .88 * sh); q = c * ((.17 + .15 * n[w][:, 2:3]) * amb[w][:, None] * V(.82, .95, 1.15) + dif[:, None] * .98 * V(1.05, 1.0, .90) * (.55 + .45 * amb[w][:, None]))
        if m == "skin": g = np.exp(-((l - .05) / .22) ** 2) * (.3 + .7 * sh); q += g[:, None] * V(20, 4, 0)
        a_, b_ = SHINE[m]; q += (a_ * nh[w] ** b_ * sh * 190)[:, None] * V(1, .95, .85); q += (rl[w] * amb[w])[:, None] * V(34, 48, 56) * (.9 if m != "lens" else 2); col[w] = V(255, 150, 56) if m == "ember" else c * (1.15 if m != "board" and m != "arrow" else .82) if m in GLOWS else q
    e_ = [v for v in P if v.m == "ember"]
    if e_: g = np.exp(-((e_[0].local(there(p)) - V(-8.3, 22, 159.1)) ** 2).sum(1) / 90); col += g[:, None] * V(60, 26, 6) * (M != "ember")[:, None]
    if game: col = 255 * (np.clip(col, 0, 255) / 255 * 1.12 + .015) ** .95
    out = np.zeros((H * W, 4), F); out[i, :3] = np.clip(col, 0, 255); out[i, 3] = 1; out = out.reshape(H, W, 4); out = out.reshape(H // ss, ss, W // ss, ss, 4) if not H % ss and not W % ss else out[:H // ss * ss, :W // ss * ss].reshape(H // ss, ss, W // ss, ss, 4)
    al = out[..., 3:].sum((1, 3)); rgb = (out[..., :3] * out[..., 3:]).sum((1, 3)) / np.maximum(al, 1e-6); al = al[..., 0] / ss / ss; q = np.zeros((*al.shape, 4), np.uint8); q[..., :3] = rgb; q[..., 3] = (al >= .5) * 255
    if game:
        on = q[..., 3] > 0; e = np.zeros_like(on)
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)): w = np.roll(on, (dy, dx), (0, 1)) & ~on & ~e; q[w, :3] = np.roll(q[..., :3], (dy, dx), (0, 1))[w] * .22; e |= w
        q[e, 3] = 255
    return Image.fromarray(q, "RGBA")
if __name__ == "__main__": im = draw(float(sys.argv[2]) if len(sys.argv) > 2 else 3.0, float(sys.argv[3]) if len(sys.argv) > 3 else -9, ss=int(sys.argv[4]) if len(sys.argv) > 4 else 2); im.save(sys.argv[1]); print(im.size, im.getbbox())
