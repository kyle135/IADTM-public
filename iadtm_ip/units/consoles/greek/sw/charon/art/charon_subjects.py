# Author: Kyle D. Gilsdorf
"""The boss of the road: the three out of the tubes of the laboratory truck, in the way of charon_staff.py. Bodies and movements; y is ahead, z is up, in cm.
    volunteer: he signed something. Skin has grown over his face; the hoses that fed him are still in him, and he swings them.
    effect:    a side effect. A long head, six arms, no legs, and nobody at the makers' remembers whose idea it was.
    suit:      an account manager who dissolved. What is left of him fills his suit, and his glasses float where he used to look out."""
import math, numpy as np, charon_figure as c
from charon_figure import V, F, ball, cone, box, Part, turn, frame, inside, joint, cloth, waves, two, both, noise3, HEM
from charon_staff_moves import keys
c.RGB.update({"x_skin": (122, 118, 94), "x_rib": (128, 122, 98), "x_wrap": (132, 128, 110), "x_hose": (44, 46, 46), "x_steel": (104, 108, 106), "x_hole": (26, 18, 18), "x_raw": (112, 44, 38), "x_pale": (98, 108, 94), "x_spot": (86, 96, 84), "x_eye": (196, 255, 120), "x_claw": (38, 40, 34), "x_gum": (88, 34, 40), "x_tooth": (176, 172, 138), "x_cloth": (42, 48, 60), "x_trouser": (38, 43, 54), "x_shirt": (140, 144, 130), "x_tie": (92, 26, 24), "x_goo": (62, 104, 40), "x_deep": (40, 92, 36), "x_shoe": (30, 26, 25), "x_rim": (122, 100, 50), "x_lens": (176, 214, 168), "x_badge": (168, 166, 152)})
c.SHINE.update({**{k: (.035, 9) for k in ("x_skin", "x_rib", "x_pale", "x_spot", "x_raw")}, **{k: (.03, 8) for k in ("x_wrap", "x_cloth", "x_trouser", "x_shirt", "x_tie", "x_badge")}, **{k: (.12, 16) for k in ("x_hose", "x_steel", "x_claw", "x_shoe", "x_rim", "x_tooth", "x_gum")}, "x_hole": (0, 1), "x_eye": (0, 1), "x_goo": (.16, 20), "x_deep": (.20, 22), "x_lens": (.35, 30)})
OURS = {k for k in c.RGB if k.startswith("x_")}
_colour = c.colour
def colour(m, p, n):
    if m not in OURS: return _colour(m, p, n)
    q = np.tile(V(*c.RGB[m]), (len(p), 1)); x, y, z = p.T
    if m in ("x_skin", "x_rib", "x_pale", "x_spot"):                                                # Too long in the liquid: blotches, veins, and green where it ran down
        q *= (1 + .12 * noise3(p, 7, 4) + .06 * noise3(p, 1.6, 6))[:, None]; v = np.abs(noise3(p, 6.5, 33)); q = q * (1 - .42 * np.clip(1 - v / .075, 0, 1)[:, None]) ; k = np.clip(noise3(p, 9, 21) - .12, 0, 1)[:, None]; q += k * (V(14, -40, -18) if m in ("x_skin", "x_rib") else V(-34, -18, 20))
        k = np.clip((noise3(p * V(1, 1, .3), 5, 51) - .25) * 3, 0, .6)[:, None]; q = q * (1 - k) + k * V(66, 104, 50)
    elif m in ("x_cloth", "x_trouser"):                                                             # A good suit, soaked from the inside
        q *= (1 + .06 * noise3(p, 6, 3))[:, None]; q[np.abs((x + 400) % 3.6 - 1.8) < .24] *= 1.4; k = np.clip((noise3(p * V(1, 1, .45), 8, 15) - .08) * 2.6, 0, .7)[:, None]; q = q * (1 - k) + k * V(30, 62, 30)
    elif m in ("x_shirt", "x_wrap"): q *= (1 + .07 * noise3(p, 4, 3))[:, None]; k = np.clip((noise3(p, 7, 12) + .1) * 1.8, 0, .7)[:, None]; q = q * (1 - k) + k * V(84, 112, 58)
    elif m == "x_hose": q *= (1 + .10 * noise3(p, 5, 3))[:, None]
    elif m == "x_steel": q *= (1 + .12 * noise3(p, 4, 3))[:, None]; k = np.clip((noise3(p, 5, 9) - .15) * 3, 0, .7)[:, None]; q = q * (1 - k) + k * V(84, 50, 32)
    elif m == "x_goo": k = np.clip(noise3(p, 4, 9) * 1.4, -.4, 1)[:, None]; q = q * (1 + .35 * k)
    elif m == "x_tie": q *= (1 + .3 * (np.sin(x * 1.5 + z * 1.5) > .5))[:, None]
    return q
c.colour = colour
REST = dict(up=0., side=0., lean=0., roll=0., twist=0., hips=0., nod=0., look=0., tip=0., jaw=0., spin=0., fall=0., slide=0., bounce=0., hand=((24, 16, 96), (24, 16, 96)), feet=((9, 0, 0, 0), (9, 0, 0, 0)), whip=((0, 0, 0), (0, 0, 0)), drag=0., gush=0., slosh=(0., 0.), arms=None, tail=0., wide=1., shift=(0., 0., 0.), fill=1., spill=(0., 0., 0.))
E = (np.eye(3, dtype=F), V(0, 0, 0)); _ball, _cone = ball, cone
def line(pts, n=12):
    """A soft curve through these points."""
    p = [V(*a) for a in pts]; p = [2 * p[0] - p[1], *p, 2 * p[-1] - p[-2]]; o = []
    for i in range(1, len(p) - 2):
        for u in np.arange(n) / n: a, b, d, e = p[i - 1:i + 3]; o.append(.5 * (2 * b + (d - a) * u + (2 * a - 5 * b + 4 * d - e) * u * u + (3 * b - a - 3 * d + e) * u ** 3))
    return [*o, p[-2]]
def tube(pts, r, r2=None, n=8): q = line(pts, n); r2 = r if r2 is None else r2; k = len(q) - 1; return [cone(a, b, r + (r2 - r) * i / k, r + (r2 - r) * (i + 1) / k) for i, (a, b) in enumerate(zip(q, q[1:]))]
def frames(q):
    """Hips, chest and head of somebody on two legs."""
    h = frame(turn("z", q["hips"]) @ turn("y", q["roll"]), (0, 0, 90), (q["side"], 0, 88 + q["up"])); u = frame(turn("z", q["twist"]) @ turn("x", -q["lean"]) @ turn("y", -q["roll"] * .6), (0, 0, 94), (q["side"], 0, 92 + q["up"]))
    return h, u, inside(u, frame(turn("z", q["look"]) @ turn("x", q["lean"] * .7 - q["nod"]) @ turn("y", q["tip"]), (0, 0, 150), (0, 2, 149)))
def volunteer(pose={}):
    q = {**REST, **pose}; P = []; h, u, H = frames(q); add = lambda *a, fr=E, **k: P.append(Part(*a, fr=fr, **k)); w = lambda f, *p: f[0] @ V(*p) + f[1]
    # A head, and nothing on it: where eyes were the skin dips, and where the mouth was goes a hose
    add("x_skin", 3, ball((0, -1.5, 171), (8.0, 9.6, 10.5)), ball((0, 2.2, 162.5), (6.2, 6.6, 8.0)), *two(lambda s: ball((s * 5.0, 4.4, 163.5), (2.3, 2.8, 2.2))), cone((-4.6, 7.0, 170.4), (4.6, 7.0, 170.4), 1.5), fr=H); add("x_raw", .7, *two(lambda s: ball((s * 3.3, 8.0, 166.6), (2.2, .9, 1.5))), fr=H); add("x_hole", .3, *two(lambda s: cone((s * 1.6, 8.9, 166.5), (s * 5.0, 8.1, 166.9), .5, .35)), fr=H)
    add("x_steel", .5, *[cone((3.6 * math.cos(a), 8.0, 158.4 + 3.2 * math.sin(a)), (3.6 * math.cos(a + .7), 8.0, 158.4 + 3.2 * math.sin(a + .7)), 1.1) for a in np.arange(9) * .7], fr=H); add("x_steel", .1, *two(lambda s: ball((s * 7.9, 0, 166), (1.5, 2.2, 2.2))), fr=H)
    add("x_skin", 2.2, cone((0, -1, 144), (0, .5, 160), 4.6, 4.0), *two(lambda s: cone((s * 2.4, 2.4, 156), (s * 2.0, 4.0, 145), .9)), *two(lambda s: cone((s * 2, -1, 149), (s * 15, -2, 144.5), 3.0, 2.8)), fr=u)
    add("x_skin", 7, ball((0, 0, 133), (15.0, 9.2, 13)), ball((0, -.5, 114), (10.0, 7.0, 13)), fr=u); add("x_skin", 6, ball((0, 0, 94), (11.5, 8.4, 9)), fr=h)
    for i in range(6): z = 139 - 5.0 * i; r_ = 1 - .05 * i; add("x_rib", 1.0, *both(lambda s: [cone((s * 1.6, 9.3 - .25 * i, z), (s * 9.6 * r_, 7.3 - .3 * i, z - 1.6), 1.0, 1.25), cone((s * 9.6 * r_, 7.3 - .3 * i, z - 1.6), (s * 14.0 * r_, 0, z + 1.5), 1.25, 1.0)]), fr=u)
    add("x_rib", 1.2, *two(lambda s: cone((s * 1.5, 7.6, 143.5), (s * 13.5, 3.4, 146), 1.5, 1.3)), *[ball((0, -9.0, 142 - 6 * i), (1.7, 1.9, 2.0)) for i in range(7)], fr=u)
    add("x_wrap", 3, ball((0, 0, 90), (13.0, 9.8, 8.5)), *two(lambda s: cone((s * 6.5, 0, 88), (s * 8.2, .5, 78), 8.2, 7.4)), fr=h, push=waves(.5, .3, .3, 1.7, 1.2, 4, 3)); add("x_wrap", 1, cone((5, 9, 90), (7.5, 11, 70 + 2 * q["drag"]), 2.6, 1.6, .5), fr=h)
    for i, s in enumerate((-1, 1)):                                                                 # Long thin arms, and in each hand a hose of his own
        sh, hd = w(u, s * 16.5, -1, 142), w(u, s * q["hand"][i][0], *q["hand"][i][1:]); el, hd = joint(sh, hd, 34, 33, V(s * .9, -.7, -.5)); add("x_skin", 2.2, ball(sh, (5.2, 5.4, 5.2)), cone(sh, el, 4.0, 2.9), ball(el, (3.5,) * 3), cone(el, el + (hd - el) * .35, 3.1, 3.3), cone(el + (hd - el) * .35, hd, 3.3, 2.1)); d = (hd - el) / np.linalg.norm(hd - el); add("x_skin", 1, ball(hd + d * 4, (3.3, 3.5, 3.5)), *[cone(hd + d * 4 + V(k * 1.6, 1.2, 1.4), hd + d * 7.5 + V(k * 1.5, .8, -2.2), 1.15, .9) for k in (-1, 0, 1)])
        a = hd + d * 5; far, off, z_ = q["whip"][i]; f = V(s * .15, 1, 0); end = V(a[0] + s * (12 + off), a[1] + 12 + 88 * far, max(4, 4 + z_)) if far > .02 else V(a[0] + s * (9 + off), a[1] - 46 - 8 * q["drag"], 4)
        mid = (a + end) / 2 + V(s * 5, 0, 0) + (V(0, 6, 26 * (1 - far) + 8) if far > .02 else V(0, 12, -a[2] * .36)); pts = [w(u, s * 7, -9, 134), (w(u, s * 15, -34, 120) + a) / 2 + V(s * 15, -22, -6), a - d * 9 + V(0, -3, 0), a + d * 3, mid, end]; add("x_hose", .5, *tube(pts, 2.5, 2.3, 7)); e_ = V(*end) - mid; e_ /= np.linalg.norm(e_); add("x_steel", .6, cone(V(*end) - e_ * 3, V(*end) + e_ * 5, 4.3, 4.3), cone(V(*end) + e_ * 5, V(*end) + e_ * 11, 3.2, 2.9), cone(V(*end) + e_ * 11 + V(-4.6, 0, 0), V(*end) + e_ * 11 + V(4.6, 0, 0), 1.3))
    g = q["drag"]; m = w(H, 0, 9, 158.4)                                                            # From his mouth over his shoulder, and two more that drag behind him
    add("x_hose", .5, *tube([m - H[0] @ V(0, 2, 0), m + H[0] @ V(0, 8, -2), w(u, 15, 15, 146), w(u, 21, -4, 153), w(u, 15, -26, 128), (16 + 4 * g, -50, 34), (22 + 7 * g, -74, 4), (14 - 6 * g, -104, 3.5)], 2.7, 2.5, 6)); add("x_hose", .5, *tube([w(u, -3, -8, 118), w(u, -6, -26, 112), (-13 - 4 * g, -42, 30), (-16 - 8 * g, -66, 3.5), (-26 + 8 * g, -92, 3.5)], 2.3, 2.1, 6))
    add("x_steel", .5, cone((14 - 6 * g, -104, 4), (12 - 8 * g, -112, 4), 4.2), cone((-26 + 8 * g, -92, 4), (-28 + 9 * g, -99, 4), 3.8)); add("x_steel", .5, *[ball(w(u, x, -8.6, z), (4.0, 2.2, 4.0)) for x, z in ((-7, 134), (7, 134), (-3, 118))]); add("x_raw", .6, *[ball(w(u, x, -8.0, z), (5.3, 1.9, 5.3)) for x, z in ((-7, 134), (7, 134), (-3, 118))])
    legs(add, q, h, "x_skin", 6.2, 3.8, bare=True); return P
def legs(add, q, h, m, r0, r1, bare=False):
    for i, s in enumerate((-1, 1)):
        fx, fy, fz, toe = q["feet"][i]; top = h[0] @ V(s * 7.0, 0, 88) + h[1]; f = frame(turn("z", -s * 9) @ turn("x", -toe), (0, 5 if toe > 0 else -4, 0), (s * fx, fy + (5 if toe > 0 else -4), fz)); ank = f[0] @ V(0, -1, 9) + f[1]; kn, an = joint(top, ank, 41, 40, V(s * .15, 1, 0)); d = (an - kn) / np.linalg.norm(an - kn)
        if bare: add(m, 2, cone(top, kn, r0, r1), ball(kn + V(0, .8, 0), (4.3, 4.3, 4.6)), cone(kn, kn + d * 14 - V(0, 1, 0), 3.9, 4.2), cone(kn + d * 14 - V(0, 1, 0), an, 4.2, 2.5)); add(m, 2, ball((0, 5.5, 3), (4.1, 7.2, 3.0)), ball((0, -3, 3.8), (3.3, 4.0, 3.9)), *[cone((-3 + 1.5 * k, 11, 2), (-3.4 + 1.7 * k, 14.2 - .5 * k, 1.5), 1.15, .9) for k in range(5)], fr=f)
        else:
            add(m, 2, cone(top, kn, r0, r1), cone(kn, an, r1, r1 - .4), push=cloth([(kn, 9, .8, (.35, .3, .3)), ((kn + an) / 2, 15, .7, (.6 * s, .25, .06)), (an, 8, 1.0, (.2 * s, .2, .9))]), cut=(HEM, (*kn, *d, 37, .6))); add("x_shoe", 2.2, ball((s * .5, 7, 3.6), (4.6, 8.4, 3.7)), ball((0, -2.8, 4.2), (3.9, 5, 4.6)), fr=f); add("x_goo", 1.5, ball((s, 1, 9.5), (4.7, 5.0, 2.0)), ball((s * 4.4, 3, 6), (1.2, 1.8, 3.6)), fr=f)
def effect(pose={}):
    """arms: of each of the six, where its hand is: x outward, y ahead, z up. It stands on the four behind."""
    q = {**REST, **pose}; P = []; add = lambda *a, fr=E, **k: P.append(Part(*a, fr=fr, **k)); w = lambda f, *p: f[0] @ V(*p) + f[1]
    B = frame(turn("z", q["twist"]) @ turn("x", -q["lean"]) @ turn("y", q["roll"]), (0, 0, 72), (q["side"], 0, 72 + q["up"]))
    # The trunk comes up from behind, bent like a question
    sp = [(0, -44 + q["tail"] * .2, 46), (0, -30, 62), (0, -12, 74), (0, 4, 92), (0, 8, 108)]; add("x_pale", 5, *tube(sp, 9.0, 8.0, 3), ball((0, -8, 79), (12, 15, 11)), ball((0, 4, 97), (11.5, 9, 12)), fr=B, push=waves(.5, .9, .5, .9, 1.5, 6, 3)); pts = line(sp, 4); add("x_spot", 1.2, *[ball(a + V(0, -5.5 - .12 * i, 6.4 - .28 * i), (2.0, 2.4, 2.6)) for i, a in enumerate(pts[1:])], fr=B)
    for i in range(4): add("x_spot", 1.0, *both(lambda s: [cone((s * 2, 12.0 - 2.2 * i, 100 - 5.5 * i), (s * 10.5, 7 - 3.2 * i, 99 - 5.5 * i), 1.1, 1.3)]), fr=B)
    tl = q["tail"]; add("x_pale", 3, *tube([(0, -40, 50), (tl * .5, -60, 38), (tl * 1.4, -82, 30), (tl * .6, -104, 36), (-tl * .5, -120, 50)], 8.0, 1.6, 4), fr=B); add("x_claw", .5, cone((-tl * .5, -120, 50), (-tl * .9, -128, 62), 2.2, .3), fr=B)
    H = inside(B, frame(turn("z", q["look"]) @ turn("x", q["lean"] * .7 - q["nod"]) @ turn("y", q["tip"]), (0, 6, 112), (0, 8, 112))); J = q["jaw"]
    add("x_pale", 3.2, cone((0, 8, 104), (0, 8, 116), 5.2, 4.8), fr=B); add("x_pale", 4, ball((0, 9, 126), (9.4, 9.6, 9.5)), ball((0, -5, 138), (10.4, 15, 11.5)), ball((0, -19, 146), (8.8, 11.5, 9.4)), cone((0, 14, 120), (0, 17, 116), 5.2, 3.6), fr=H); add("x_spot", 1, *[ball((0, 6 - 8.5 * i, 140.4 + 3.6 * i - .6 * i * i), (1.7, 3.4, 1.7)) for i in range(4)], fr=H)
    JW = inside(H, frame(turn("x", -26 * J), (0, 6, 117), (0, 6, 117))); add("x_pale", 1.6, cone((0, 7, 114.5), (0, 16.5, 112.5), 4.9, 3.1), fr=JW); add("x_gum", .4, cone((0, 9, 116.4), (0, 16, 114.6), 3.6, 2.5), fr=JW); add("x_tooth", .1, *[cone((x, 17.3 - .32 * x * x, 114.0), (x * 1.05, 17.7 - .32 * x * x, 116.8), .42, .08) for x in np.linspace(-3.5, 3.5, 10)], fr=JW); add("x_tooth", .1, *[cone((x, 19.0 - .32 * x * x, 115.4), (x * 1.05, 19.2 - .32 * x * x, 112.6 - 1.2 * (abs(x) > 2.4)), .42, .08) for x in np.linspace(-3.9, 3.9, 11)], fr=H)
    add("x_hole", .8, *two(lambda s: ball((s * 5.6, 14.2, 127.0), (4.3, 3.0, 5.0))), fr=H); add("x_eye", .2, *two(lambda s: ball((s * 5.5, 16.5, 126.6), (1.1 + .5 * J, 1.0, 1.1 + .9 * J))), fr=H)
    if q.get("only") == "reach": P[:] = [v for v in P if v.fr is H or v.fr is JW]
    root = ((9.5, 9, 102), (11, -4, 86), (9.5, -26, 68)); size_ = ((25, 27), (37, 40), (35, 38)); A = q["arms"]
    for i, s in enumerate((-1, 1)):
        for k in range(3 if q.get("only") != "reach" else 1):
            a = w(B, s * root[k][0], *root[k][1:]); x, y, z = A[k][i]; hd = w(B, s * x, y, z) if k == 0 else V(s * x, y, z); pole = V(s * 1.0, -.3, -.2) if k == 0 else V(s * .75, .25 if k == 1 else -.5, 1.0); el, hd = joint(a, hd + V(0, 0, 3), *size_[k], pole); r = (3.0, 4.2, 4.2)[k]; add("x_pale", 2.2, ball(a, (r + 1.6,) * 3), cone(a, el, r, r * .66), ball(el, (r * .86,) * 3), cone(el, hd, r * .70, r * .48)); d = (hd - el) / np.linalg.norm(hd - el); add("x_spot", .4, cone(el, el - d * 5 + V(s * 2, 0, 1), 1.9, .3))
            for j in (-1, 0, 1, 2):                                                                 # Fingers that are too long
                o = V(s * .5 + j * .55 * s, 1, 0); o = o / np.linalg.norm(o); m = hd + o * 5.5 + V(0, 0, 1.5 if k else 2.5); e_ = hd + o * 12 + V(0, 0, -2.4 if k else -2 - 2 * J); add("x_pale", .6, cone(hd, m, 1.5, 1.1), cone(m, e_, 1.1, .8)); add("x_claw", .2, cone(e_, e_ + o * 3.5 + V(0, 0, -1), .8, .15))
    return P
def suit(pose={}):
    q = {**REST, **pose}; P = []; h, u, H = frames(q); add = lambda *a, fr=E, **k: P.append(Part(*a, fr=fr, **k)); w = lambda f, *p: f[0] @ V(*p) + f[1]; sx, sy = q["slosh"]; g = q["gush"]; fl = .22 + .78 * q["fill"]; full = q["fill"] > .55
    def ball(c_, e, k=1): return _ball(c_, (e[0], e[1] * (fl if k else 1), e[2]) if len(e) == 3 else e)
    def cone(a, b, r, r2=None, flat=1.0): return _cone(a, b, r, r2, flat * fl)
    add("x_cloth", 6, ball((0, 0, 132), (18.5, 11, 15)), ball((0, 1.5, 113), (16.5, 12.5, 15)), cone((-13, -1, 144.5), (13, -1, 144.5), 5.6), fr=u, push=cloth([((6, 12, 112), 14, 1.0, (.5, .1, .6)), ((-8, 11, 124), 14, .8, (.7, .1, .4)), ((0, -11, 122), 16, .8, (.5, .1, .5))])); add("x_cloth", 6, ball((0, .5, 95), (16.5, 12.5, 12)), cone((-7, 0, 92), (-10, 0, 80), 10.5, 11.0), cone((7, 0, 92), (10, 0, 80), 10.5, 11.0), fr=h, cut=(HEM, (0, 0, 92, 0, 0, -1, 16, .8)))
    add("x_shirt", 1, cone((0, 10.4, 143), (0, 13.3, 118), 5.4, .8, .45), fr=u); add("x_cloth", .7, *both(lambda s: [cone((s * 6.2, 9.0, 147), (s * 7.0, 12.0, 133), 2.2, 2.8, .5), cone((s * 7.0, 12.0, 133), (s * .6, 14.2, 117), 2.8, .9, .5)]), fr=u); add("x_rim", .2, *[ball((1.2, 14.4, z), (1.1, .7, 1.1)) for z in (114, 105)], fr=u)
    # An open collar, and what is in there stands up to the brim
    ring = [(7.4 * math.cos(a), .6 + 6.8 * math.sin(a), 150.5 - 1.8 * math.sin(a)) for a in np.arange(13) * .4835]; add("x_shirt", .8, *[cone(a, b, 2.1) for a, b in zip(ring, ring[1:])], *two(lambda s: cone((s * 1.2, 8.6, 149.5), (s * 5.6, 9.2, 143.5), 1.9, .5)), fr=u)
    t = q["drag"]; top = lambda x, y, z: V(x + sx * (z - 148) / 12, y + sy * (z - 148) / 12, z)
    if full:
        add("x_goo", 3.2, ball((0, .6, 149.5), (6.9, 6.4, 4.0)), ball(top(-1.5, 1, 154 + 3 * g), (4.6, 4.6, 5 + 3 * g)), ball(top(2.6, 0, 158 + 4 * g), (3.0, 3.0, 4.2)), fr=u); add("x_goo", .7, *[ball(top(4.2 * math.sin(2.4 * i + t), 3.6 * math.cos(1.9 * i + t), 162 + 6.5 * i + 2.0 * math.sin(t + 2 * i)), (1.9 - .25 * i,) * 3) for i in range(4)], fr=u); add("x_goo", 1.5, *[cone((x, 9.4, 148), (x * 1.1, 12.2, z), 1.3, 1.6) for x, z in ((-4.2, 137), (3.4, 131))], cone((-10, 8.2, 146), (-12, 11.6, 126), 1.5, 1.9), fr=u)
    # His glasses, where he used to be
    gz = 168 + 1.4 * math.sin(t) + 5 * g; G = frame(turn("z", 35), (0, 8, 168), q["spill"], 1.45) if q["spill"][2] > 0 else inside(u, frame(turn("z", q["look"]) @ turn("x", q["lean"] * .8 - q["nod"]) @ turn("y", q["tip"] + 5 * math.sin(t + 1)), (0, 0, 168), (sx * 1.5, 2 + sy * 1.5, gz), 1.45))
    for s in (-1, 1): add("x_rim", .1, *[cone((s * 4.9 + 3.9 * math.cos(a), 8, 168 + 3.3 * math.sin(a)), (s * 4.9 + 3.9 * math.cos(a + .6), 8, 168 + 3.3 * math.sin(a + .6)), .8) for a in np.arange(11) * .6], cone((s * 8.8, 8, 169), (s * 9.6, -4, 169), .7, .6), fr=G); add("x_lens", .1, ball((s * 4.9, 8, 168), (3.5, .4, 2.9)), fr=G)
    add("x_rim", .1, cone((-1.2, 8.3, 168.6), (1.2, 8.3, 168.6), .8), fr=G)
    for v in P:
        if v.fr is G: v.size = 1.45
    k = [(0, 9.8, 146), (1.0 + .4 * sx, 15 + 2 * g, 141 + 4 * g), (-1.5 + sx, 18 + 5 * g, 131 + 12 * g), (1.5 + 1.5 * sx, 18 + 9 * g, 119 + 20 * g)]; add("x_tie", .6, *[cone(a, b, r0, r1, .4) for (a, b), r0, r1 in zip(zip(k, k[1:]), (1.7, 2.6, 3.4), (2.6, 3.4, 3.9))], ball((0, 9.8, 146.6), (2.3, 1.8, 2.2)), fr=u); add("x_badge", .2, box((9.5, 12.4, 128), (3.4, .5, 2.4), .4), fr=u); add("x_tie", .1, box((9.5, 12.9, 129.2), (3.4, .4, .8), .2), fr=u)
    for i, s in enumerate((-1, 1)):                                                                 # Sleeves with no hands in them. It runs out of there
        sh, hd = w(u, s * 18.5, -1, 142), w(u, s * q["hand"][i][0], *q["hand"][i][1:]); el, hd = joint(sh, hd, 29, 28, V(s * .9, -.7, -.5)); d = (hd - el) / np.linalg.norm(hd - el); add("x_cloth", 3, ball(sh, (7.4, 7.6, 7.2)), cone(sh, el, 6.8, 5.8), cone(el, hd, 5.8, 5.6), push=cloth([(el, 8, 1.1, (.35 * s, .2, .9)), ((el + hd) / 2, 8, .7, d * .9)]), cut=(HEM, (*hd, *d, -3, .4))); add("x_shirt", .3, cone(hd - d * 5, hd - d * .5, 5.0, 4.9)); add("x_hole", .1, cone(hd - d * 1, hd + d * .2, 4.2))
        if full: add("x_goo", 2.6, ball(hd + d * .5, (4.3, 4.3, 4.3)), *([ball(hd + d * (4 + 3 * j) + V(0, 0, -.8 * j * j), (3.4 - .5 * j,) * 3) for j in range(4)] if g < .2 else [cone(hd, hd + d * 20 * g, 4.4, 5.4), cone(hd + d * 20 * g, hd + d * 42 * g + V(0, 0, -5 * g), 5.4, 3.0), *[ball(hd + d * (46 * g + 5 * j) + V(3 * math.sin(9 * j + t), 2, -6 * g - 3 * j), (2.8 - .5 * j,) * 3) for j in range(4)]]))
    legs(add, q, h, "x_trouser", 9.0, 6.8); return P
# ---- How they move
W = lambda t: 2 * math.pi * t
def volunteer_walk(t):
    """Feet that haven't been used in years. Behind him it drags."""
    w = W(t); a, s = math.cos(w), math.sin(w); return dict(up=-7 + 2.4 * math.cos(2 * w), side=3.4 * s, roll=5 * s, lean=15 + 2 * math.cos(2 * w - .6), twist=9 * a, hips=-8 * a, look=-7 * a, tip=11 * math.sin(w - .9), nod=8 + 4 * math.cos(2 * w - 1), hand=((25 + 2 * s, 16 + 9 * a, 104 + 3 * s), (25 - 2 * s, 16 - 9 * a, 104 - 3 * s)), whip=((0, 4 * s, 0), (0, -4 * s, 0)), drag=math.sin(w - 1.2), feet=((10, -20 * a, max(0, 11 * s), 18 * max(0, s) * -a), (10, 20 * a, max(0, -11 * s), 18 * max(0, -s) * a)))
def volunteer_stab(t):
    """Back with both, and then one after the other, flat over the ground."""
    b = keys(t, (0, 0), (.22, 1), (.34, 0), (1, 0)); one = keys(t, (0, 0), (.24, 0), (.38, 1), (.52, .9), (.70, 0), (1, 0)); two_ = keys(t, (0, 0), (.38, 0), (.52, 1), (.66, .9), (.86, 0), (1, 0)); st = keys(t, (0, 0), (.25, -.2), (.40, 1), (.70, 1), (1, 0))
    return dict(up=-7 - 6 * max(0, st), lean=14 - 22 * b + 15 * max(one, two_), twist=-26 * b + 30 * one - 34 * two_ * (1 - .3 * one), hips=-8 * b + 9 * one - 9 * two_, nod=8 - 16 * b, tip=10 - 16 * one + 20 * two_, hand=((25 + 9 * b - 9 * one, 14 - 26 * b + 34 * one, 104 + 62 * b + 8 * one), (25 + 9 * b - 9 * two_, 14 - 26 * b + 34 * two_, 104 + 62 * b + 8 * two_)), whip=((one, -12 * one, 62 * one * (1 - one) * 4 + 20 * one), (two_, -12 * two_, 62 * two_ * (1 - two_) * 4 + 20 * two_)), drag=math.sin(W(t)), feet=((11, -10 - 8 * max(0, st), 0, 16 * max(0, st)), (11, 8 + 22 * st, 6 * math.sin(math.pi * min(1, max(0, (t - .27) / .12))), 0)))
def crawl(t, amp=1.):
    w = W(t); o = ((0., math.pi), (math.pi * .9, -.3)); f = lambda k, i: (math.cos(w + o[k][i]), max(0, -math.sin(w + o[k][i]))); m = [(40 + 2 * f(0, i)[1], 14 + 20 * f(0, i)[0] * amp, 13 * f(0, i)[1] * amp) for i in (0, 1)]; h = [(36, -52 + 18 * f(1, i)[0] * amp, 12 * f(1, i)[1] * amp) for i in (0, 1)]; return [None, m, h]
def effect_walk(t):
    """Four of them walk, as a spider does; the other two are already feeling for you."""
    w = W(t); A = crawl(t); A[0] = [(17 + 3 * math.sin(w), 30 + 5 * math.cos(w), 106 + 5 * math.sin(2 * w)), (17 - 3 * math.sin(w), 30 - 5 * math.cos(w), 106 + 5 * math.sin(2 * w + 1.5))]; return dict(up=2.5 * math.cos(2 * w), side=2 * math.sin(w), twist=5 * math.cos(w), roll=3 * math.sin(w), lean=6 + 2 * math.cos(2 * w), look=-7 * math.cos(w), tip=8 * math.sin(w - .6), nod=3 * math.cos(2 * w - .8), jaw=.3 + .2 * math.sin(2 * w), tail=12 * math.sin(w - .8), arms=A)
def effect_stab(t):
    """Up, until it is as tall as a door; and then down on you with everything that it has."""
    r = keys(t, (0, 0), (.30, 1), (.36, 1), (.46, 0), (1, 0)); d = keys(t, (0, 0), (.36, 0), (.47, 1), (.68, 1), (1, 0)); sh = math.sin(t * 120) * (.47 < t < .7) * (1 - (t - .47) / .23); A = crawl(0, 0); A[0] = [(17 + 15 * r - 9 * d, 30 - 12 * r + 20 * d, 106 + 28 * r - 20 * d + 2 * sh)] * 2; A[1] = [(40 - 2 * r - 20 * d, 14 + 18 * r + 44 * d, 92 * r + 30 * d * (1 - d) * 4)] * 2
    return dict(up=14 * r - 12 * d, lean=6 - 42 * r + 30 * d, nod=-14 * r + 8 * d, look=6 * sh, tip=8 * sh, jaw=.3 + .5 * r + .8 * d, tail=10 * r * math.sin(t * 20), arms=A)
def suit_walk(t):
    """He walks as he always did, late for something. What is in him arrives a little after."""
    w = W(t); a, s = math.cos(w), math.sin(w); return dict(up=-3 + 2.6 * math.cos(2 * w), side=2.4 * s, roll=4 * s, lean=6, twist=11 * a, hips=-9 * a, look=-9 * a, nod=2, tip=4 * s, hand=((25, 8 + 17 * a, 99 + 3 * a), (25, 8 - 17 * a, 99 - 3 * a)), slosh=(3.4 * math.sin(w - 1.3), 2.5 * math.cos(2 * w - 1.2) - 1), drag=w, feet=((9, -23 * a, max(0, 9 * s), 22 * max(0, s) * -a), (9, 23 * a, max(0, -9 * s), 22 * max(0, -s) * a)))
def suit_stab(t):
    """He offers you his hand. Both. Then it comes."""
    o = keys(t, (0, 0), (.20, 1), (.74, 1), (1, 0)); g = keys(t, (0, 0), (.30, 0), (.42, 1), (.62, .85), (.74, 0), (1, 0)); b = keys(t, (0, 0), (.24, 1), (.36, 0), (1, 0)); sh = math.sin(t * 150) * g
    return dict(up=-3 - 5 * o, lean=6 - 15 * b + 10 * g, twist=.8 * sh, nod=3 - 12 * b + 8 * g, tip=5 * sh, hand=((25 - 14 * o, 8 + 36 * o - 18 * b, 99 + 27 * o + sh), (25 - 14 * o, 8 + 36 * o - 18 * b, 99 + 27 * o - sh)), gush=g, slosh=(1.5 * sh, -5 * b + 4 * g), drag=W(t * 2), feet=((11, -12 * o, 0, 10 * g), (11, 15 * o, 0, 0)))
# ---- How they get out. At 0 the glass goes; each begins behind and above where he ends up
from charon_staff_dies import film, wob
OUT = (0., -42., 46.)                                                                               # From the road to the tube's rim
def put(q, i, x, y, z):
    """Where that place in the world is for his arm."""
    u = frames({**REST, **q})[1]; p = u[0].T @ (V((-1, 1)[i] * x, y, z) - u[1]); return (float(p[0]) * (-1, 1)[i], float(p[1]), float(p[2]))
FOURS = ((10, -44, 4, 78), (10, -42, 4, 78))
def volunteer_out(t):
    """Out with the flood, onto his hands and knees. He coughs, as far as one can with a hose in there; then he hauls himself up by what hangs from him, and finds you."""
    p = film(t, (0, "s", dict(shift=OUT, up=-16., lean=20., nod=-10., tip=10., hand=((16, 30, 150), (16, 30, 150)), feet=((8, -14, 0, 30), (9, -10, 0, 30)), drag=0., twist=0., roll=0., side=0., look=0., hips=0.)),
             (.13, "f", dict(shift=(0., -12., 0.), up=-44., lean=70., nod=-20., feet=FOURS)), (.20, "h", dict(up=-52., lean=84., nod=14., shift=(0., -4., 0.))), (.28, "s", dict(up=-46., lean=72., nod=22.)), (.52, "s", dict(up=-46., lean=70., nod=26.)),
             (.62, "s", dict(up=-36., lean=52., nod=10., twist=12., feet=((12, 16, 0, 0), (10, -36, 3, 70)), shift=(0., 0., 0.))), (.74, "s", dict(up=-18., lean=34., nod=20., twist=-6., feet=((12, 8, 0, 0), (11, -20, 0, 30)))), (.86, "s", dict(up=-7., lean=17., nod=26., twist=0., tip=18., feet=((11, -6, 0, 0), (11, 8, 0, 0)))), (.90, "s", dict(nod=26.)), (.94, "h", dict(nod=-6., tip=-14., look=0.)), (1, "s", dict(tip=6., nod=8., lean=15.)))
    if .28 < t < .54: k = abs(math.sin((t - .28) / .26 * math.pi * 3)) ** 3; p["lean"] += 9 * k; p["up"] += 4 * k; p["nod"] += 16 * k
    if .62 < t < .88: p["side"] = 2.5 * math.sin(t * 60); p["roll"] = 4 * math.sin(t * 47)
    d = keys(t, (0, 0), (.10, 1), (.52, 1), (.64, 0), (1, 0)); g = [put(p, i, 21, 42 - p["shift"][1] * .0, 5 - p["shift"][2]) for i in (0, 1)]; h = keys(t, (0, 0), (.54, 0), (.64, 1), (.80, 1), (.90, 0), (1, 0)); up_ = ((18, 22, 150 + 8 * math.sin(t * 60)), (18, 26, 140 - 8 * math.sin(t * 60))); rest_ = ((25, 16, 104), (25, 16, 104)); free = tuple(tuple(a + (b - a) * h for a, b in zip(rest_[i], up_[i])) for i in (0, 1)); first = p["hand"]
    p["hand"] = tuple(tuple((f_ if t < .1 else o) * (1 - d) + w_ * d for f_, o, w_ in zip(first[i], free[i], g[i])) for i in (0, 1)); fl = max(0, 1 - t / .3); p["whip"] = ((fl * .9, -20 * math.sin(t * 40), 70 * fl), (fl * .8, 16 * math.sin(t * 34), 50 * fl)); p["drag"] = math.sin(t * 20) * fl; return p
def effect_path(t):
    """Where it is while it gets out, for whoever moves it: how far from the tube to where it lands, how far up the picture from there (in dots of the map), and how high above the ground its shadow lies."""
    up_ = keys(t, (0, 0), (.20, .12), (.40, 1), (.66, 1), (1, 1)); j = min(1, max(0, (t - .66) / .12)); return j, (1 - j) * (34 + 66 * up_) + 26 * math.sin(math.pi * j) * (j < 1), (1 - j) * 60 + 26 * math.sin(math.pi * j)
def effect_out(t):
    """Its hands come round the frame and hold on. Then it goes up, not down: out of the tube and onto the roof, as fast as a spider. Up there it turns round, sits quite still, ticks once or twice; and jumps."""
    fold = [(16, 30, 2), (32, 14, 0), (27, -24, 0)]; wide = [(38, 18, 142), (52, 24, 0), (46, -58, 0)]; fly = [(34, 44, 130), (52, 34, 52), (46, -52, 44)]; go = [(17, 32, 106), (41, 16, 0), (36, -52, 0)]
    c_ = crawl(t * 11, 1.25); walk_ = [(17, 40 + 8 * math.sin(t * 69), 84), c_[1][0], c_[2][0]]
    p = film(t, (0, "s", dict(up=-30., lean=34., nod=-16., jaw=.1, tail=0., look=0., tip=0., roll=0., twist=0., side=0., spin=0.)), (.10, "s", dict(up=-26., lean=40., tip=-16.)), (.19, "s", dict(up=-22., lean=46., tip=18.)), (.24, "s", dict(up=-14., lean=30., spin=70., tip=0.)), (.30, "s", dict(spin=180., up=-12., lean=34., nod=-10.)), (.40, "s", dict(spin=180.)), (.47, "s", dict(spin=345., up=-26., lean=40.)), (.50, "s", dict(spin=360., up=-38., lean=52., nod=18.)), (.60, "s", dict(nod=18., up=-38.)), (.655, "s", dict(up=-46., lean=58., nod=-12., jaw=.3)),
             (.70, "h", dict(up=6., lean=12., nod=-18., jaw=1.4)), (.78, "s", dict(up=0., lean=26., jaw=1.5)), (.81, "h", dict(up=-44., lean=54., nod=-26.)), (.90, "h", dict(up=14., lean=-28., nod=-22.)), (.95, "s", dict(up=12., lean=-24.)), (1, "s", dict(up=0., lean=7., nod=0., jaw=.35)))
    sets = [(0, fold), (.20, fold), (.25, walk_), (.43, walk_), (.49, fold), (.655, fold), (.70, fly), (.77, fly), (.81, [(30, 40, 3), wide[1], wide[2]]), (.90, wide), (.95, wide), (1, go)]
    for (u, m), (v, n) in zip(sets, sets[1:]):
        if t <= v: break
    k = min(1, max(0, (t - u) / (v - u))); k = k * k * (3 - 2 * k); A = [tuple(x + (y - x) * k for x, y in zip(a, b)) for a, b in zip(m, n)]
    if .25 <= t <= .43: A2 = [[walk_[0]] * 2, c_[1], c_[2]]
    else: A2 = [[w] * 2 for w in A]
    if A[0][2] < 60:                                                                                # The front hands on the ground too, wherever the chest is
        B = frame(turn("z", p["twist"]) @ turn("x", -p["lean"]) @ turn("y", p["roll"]), (0, 0, 72), (p["side"], 0, 72 + p["up"])); g = tuple(map(float, B[0].T @ (V(*A[0]) - B[1]))); A2[0] = [g, g]
    if t < .21: A2[0] = [(24 + 3 * math.sin(t * 40 + i), 30 + 10 * min(1, max(0, t / .05 - i)), 100 + 10 * min(1, max(0, t / .05 - i))) for i in (0, 1)]
    if .50 < t < .64: q = (abs(math.sin(t * 62)) > .9) * 1.; p["tip"] = 26 * q * (1 if t < .57 else -1); p["look"] = 20 * q
    if .88 < t < .96: p["look"] = 4 * math.sin(t * 190)
    p["tail"] = (16 * math.sin(t * 70) if .22 < t < .44 else 6 * math.sin(t * 16)); p["arms"] = A2; return p
def suit_out(t):
    """A suit slides out, and there is nobody in it. Then what ran out with it runs back in: a sleeve, a leg, the chest. He gets up like the thing that waves in front of a car dealer's; and straightens his tie."""
    flat_ = dict(up=-82., lean=90., nod=0., feet=((15, -70, 3, 74), (17, -66, 3, 74)))
    p = film(t, (0, "s", dict(shift=(0., -46., 40.), up=-30., lean=30., fill=.0, hand=((16, 10, 96), (16, 10, 96)), feet=((9, -8, 0, 20), (9, -8, 0, 20)), nod=0., tip=0., twist=0., roll=0., hips=0., look=0., slosh=(0., 0.))), (.14, "f", dict(flat_, shift=(0., -58., 3.), hand=((33, 2, 168), (38, 2, 134)))), (.36, "s", dict(fill=.0)), (.44, "s", dict(fill=.35, hand=((33, 8, 168), (38, 2, 134)))), (.50, "s", dict(fill=.6, hand=((36, 2, 160), (34, 16, 150)))),
             (.58, "s", dict(fill=.9, up=-44., lean=64., feet=((12, -30, 3, 60), (12, -26, 3, 60)), shift=(0., 0., 0.), hand=((24, 30, 120), (24, 30, 120)))), (.68, "h", dict(fill=1.08, up=3., lean=-22., hand=((26, 10, 186), (28, -4, 182)), feet=((9, 0, 0, 0), (9, 2, 0, 0)))), (.84, "s", dict(fill=1., lean=-4., hand=((28, 8, 176), (28, 6, 160)))), (.90, "s", dict(lean=4., up=-2., hand=((24, 6, 99), (24, 6, 99)))), (.95, "s", dict(hand=((2, 21, 140), (4, 20, 131)), nod=8.)), (1, "s", dict(nod=0.)))
    w = keys(t, (0, 0), (.64, 0), (.70, 1), (.84, .5), (.90, 0), (1, 0)); p["roll"] += 15 * w * math.sin(t * 48); p["twist"] += 20 * w * math.sin(t * 39 + 1); p["hand"] = tuple((a + 8 * w * math.sin(t * 55 + 2 * i), b + 14 * w * math.sin(t * 44 + i), c_ - 26 * w * max(0, math.sin(t * 61 + 2.5 * i))) for i, (a, b, c_) in enumerate(p["hand"])); p["slosh"] = (6 * w * math.sin(t * 48 - 1), 3 * w); p["drag"] = 20 * t
    drop = min(1, t / .2); p["spill"] = (26 + 10 * drop, 12 + 14 * drop, max(4., 60 * (1 - drop ** 2)) + 7 * abs(wob(t, .2, 50, 16))) if t < .84 else (0., 0., 0.); return p
WHO = {"volunteer": dict(body=volunteer, scale=1.52), "effect": dict(body=effect, scale=1.58), "suit": dict(body=suit, scale=1.46)}
MOVES = {n: {k: globals()[f"{n}_{k}"] for k in ("walk", "stab")} for n in WHO}
SIZE = (380, 440, 250)
def seen(pose):
    """As the game sees it, from above: they look up."""
    return dict(pose, nod=pose.get("nod", 0) - 24, lean=pose.get("lean", 0) * .8)
def draw(who, scale, turned, tilt, ss, pose, size=SIZE):
    k = WHO[who]["scale"]; P = WHO[who]["body"](pose); sh = pose.get("shift")
    if sh:
        for v in P: R, T = v.fr if v.fr is not None else E; v.fr = (R, T + V(*sh))
    return c.draw(scale * k, turned + pose.get("spin", 0), tilt, ss, {n: w for n, w in pose.items() if n not in ("fall", "slide", "bounce")}, True, size, 1.12, parts=P)
