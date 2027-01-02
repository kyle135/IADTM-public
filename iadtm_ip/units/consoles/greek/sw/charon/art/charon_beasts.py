"""Those who go on four legs: the hound that the makers tried everything on, and the rats, each with an ear on its back. Bodies and movements, in the way of charon_staff.py. y is ahead, z is up, in cm."""
import math, numpy as np, charon_figure as c, charon_staff as body
from charon_figure import V, F, ball, cone, box, Part, turn, frame, inside, joint, waves, two, both, noise3
from charon_staff_moves import keys
from charon_moves import ease
c.RGB.update({"fur": (62, 50, 40), "mange": (112, 82, 68), "rib": (126, 100, 82), "ratfur": (74, 68, 60), "ratskin": (138, 96, 84), "earskin": (158, 112, 92), "tag": (160, 120, 34), "strap": (52, 34, 24), "amber2": (206, 132, 34), "redeye": (150, 30, 22), "nose": (22, 20, 22), "ivory": (168, 156, 120)})
c.SHINE.update({**{k: (.03, 8) for k in ("fur", "mange", "rib", "ratfur", "ratskin", "earskin", "strap")}, "tag": (.1, 14), "amber2": (0, 1), "redeye": (.2, 24), "nose": (.25, 24), "ivory": (.1, 12)})
_colour = c.colour
def colour(m, p, n):
    if m not in ("fur", "mange", "rib", "ratfur", "ratskin", "earskin"): return _colour(m, p, n)
    q = np.tile(V(*c.RGB[m]), (len(p), 1)); x, y, z = p.T
    if m in ("fur", "ratfur"):                                                                      # Hair that lies backwards, and where it has gone
        q *= (1 + .20 * np.sin(x * 2.3 + z * 1.9 + 2.5 * noise3(p, 4, 7)) * (.5 + .5 * noise3(p, 3, 9)) + .12 * noise3(p, 1.3, 3))[:, None]; k = np.clip((noise3(p, 8.5 if m == "fur" else 5, 61) - .22) * 5, 0, 1)[:, None]; q = q * (1 - k) + k * V(*c.RGB["mange" if m == "fur" else "ratskin"]) * (1 + .08 * noise3(p, 1.5, 4))[:, None]
        k = np.clip((noise3(p, 6, 15) - .48) * 6, 0, .85)[:, None]; q = q * (1 - k) + k * V(84, 20, 16)
    else: q *= (1 + .09 * noise3(p, 4, 3))[:, None]; v = np.abs(noise3(p, 5, 33)); q *= (1 - .25 * np.clip(1 - v / .08, 0, 1))[:, None]; q -= np.clip(noise3(p, 5, 21) - .2, 0, 1)[:, None] * V(10, 46, 40)
    return q
c.colour = colour
REST = dict(up=0., pitch=0., bend=0., twist=0., over=0., spin=0., nod=0., look=0., tip=0., jaw=.3, tail=(0., 0., 0.), legs=((0., 0.),) * 4, side=0., ahead=0., only="", ears=0., rear=0.)
def hound(pose={}):
    """legs: front left and right, hind left and right: how far ahead of where it stands, and how high."""
    q = {**REST, **pose}; P = []; b = q["bend"]; W = frame(turn("z", q["spin"]), (0, 0, 0), (q["side"], q["ahead"], 0)); k_ = q["over"] / 90
    B = inside(W, frame(turn("y", q["over"]) @ turn("x", q["pitch"]), (0, 0, 58), (0, 0, 58 + q["up"] - 42 * min(1, abs(k_))))); now = [B]; add = lambda *a, fr=None, **k: P.append(Part(*a, fr=now[0] if fr is None else fr, **k))
    hz = lambda y: b * (1 - (y / 30) ** 2)                                                          # The back arches
    add("fur", 6, ball((0, 21, 59 + .3 * b), (11.5, 18, 17)), ball((0, 30, 63), (9.5, 10, 13)), cone((0, 8, 62 + b), (0, -18, 65 + .8 * b), 9.0, 7.0), ball((0, -27, 62), (9.0, 13, 12.5)), push=waves(.5, 1.6, 1.0, 1.2, 1.4, 4, 3))
    add("fur", 1.5, *[ball((0, y, 75.2 + hz(y) - .012 * (y - 8) ** 2 * .6), (2.0, 2.6, 2.4)) for y in range(-30, 31, 6)])                                                       # Its spine
    for i in range(6):                                                                              # And what it hasn't been fed
        y = 27 - 5.6 * i; r_ = 1 - .05 * i; add("rib", .8, *both(lambda s: [cone((s * 6.5 * r_, y + 1, 72 + .5 * b), (s * 12.0 * r_, y - 1, 61 + .4 * b), 1.0, 1.25), cone((s * 12.0 * r_, y - 1, 61 + .4 * b), (s * 8.5 * r_, y + .5, 47.5 + 1.6 * i + .4 * b), 1.25, .8)]))
    add("mange", 1.5, ball((8.4, -14, 64 + .8 * b), (2.6, 8.5, 6.5))); [add("nose", .2, cone((10.9, -20 + 2.6 * i, 67.5 - .5 * i + .8 * b), (11.1, -19 + 2.6 * i, 62.5 - .5 * i + .8 * b), .5)) for i in range(6)]; add("flesh", .4, cone((11.0, -21, 65.4 + .8 * b), (11.0, -5, 62.4 + .8 * b), .8, .6))      # Shaved, opened, closed again
    add("flesh", .8, ball((-9.6, 2, 62 + b), (2.0, 6.5, 6.0))); add("ivory", .2, *[cone((-11.3, 5 - 3.6 * i, 67 + b), (-11.5, 4.5 - 3.6 * i, 57.5 + b), .8) for i in range(3)])      # And here nobody did
    N = inside(B, frame(turn("z", q["look"] * .4) @ turn("x", -q["nod"] * .4), (0, 32, 66), (0, 32, 66))); add("fur", 4, cone((0, 30, 67), (0, 47, 81), 9.2, 6.6), fr=N)
    add("strap", .3, *[cone((7.9 * math.cos(a), 40.5 - 4.4 * math.sin(a), 75 + 6.9 * math.sin(a)), (7.9 * math.cos(a + .5), 40.5 - 4.4 * math.sin(a + .5), 75 + 6.9 * math.sin(a + .5)), 1.3) for a in np.arange(13) * .5], fr=N)
    H = inside(N, frame(turn("z", q["look"] * .6) @ turn("y", q["tip"]) @ turn("x", -q["nod"] * .6), (0, 47, 82), (0, 47, 82))); now[0] = H; j = 2 + 7 * q["jaw"]
    add("fur", 3, ball((0, 50, 85), (7.4, 8.6, 7.4)), cone((0, 56, 83.6), (0, 68, 81), 4.7, 3.6), *two(lambda s: ball((s * 4.2, 53, 82), (3.0, 4.6, 4.0)))); add("mange", 1.2, cone((0, 60, 84.4), (0, 69, 82.6), 2.9, 2.3)); add("nose", .5, ball((0, 72.2, 82.4), (2.3, 1.9, 1.8)))
    JW = inside(H, frame(turn("x", -q["jaw"] * 24), (0, 53, 79), (0, 53, 79))); add("fur", 1.5, cone((0, 53, 77.6), (0, 67, 76.6), 3.9, 2.4), fr=JW); add("gum", .4, cone((0, 56, 78.8), (0, 66.5, 77.8), 2.8, 1.8), fr=JW); add("flesh", .6, cone((0, 57, 80), (.8, 69.5, 78.4 - 1.5 * q["jaw"]), 1.9, 1.5, .5), fr=JW)
    for s in (-1, 1):
        add("ivory", .2, *[cone((s * (3.4 - .11 * k * 2), 58.5 + 2.5 * k, 79.9), (s * (3.3 - .11 * k * 2), 58.7 + 2.5 * k, 77.2 - 1.6 * (k == 4)), .85, .2) for k in range(5)]); add("ivory", .2, *[cone((s * (2.7 - .2 * k), 58.5 + 2.6 * k, 78.4), (s * (2.8 - .2 * k), 58.7 + 2.6 * k, 80.9 + 1.2 * (k == 3)), .75, .2) for k in range(4)], fr=JW)
        add("socket", .3, ball((s * 4.5, 56.4, 86.6), (2.1, 1.9, 1.8))); add("amber2", .1, ball((s * 5.0, 57.3, 86.8), (1.25, 1.3, 1.2)))
        ea = V(s * 5.0, 46.5, 90.5); tp = ea + V(s * (3.5 + 2 * q["ears"]), -3.5 - 5 * q["ears"], 10.5 if s < 0 else 7.0); add("fur", 1, cone(ea, tp, 3.0, .8 if s < 0 else 1.7)); add("mange", .3, cone(ea + V(s * .6, 1.7, .5), tp + V(0, .8, -1.5), 1.7, .5))
        if s > 0: add("tag", .2, box(tuple(ea + V(3.4, .8, 4.6)), (.9, 2.4, 2.8), .4))
    add("strap", .3, *[cone((5.3 * math.cos(a), 61, 81.4 + 4.9 * math.sin(a)), (5.3 * math.cos(a + .5), 61, 81.4 + 4.9 * math.sin(a + .5)), 1.0) for a in np.arange(8) * .5 - .4], cone((-5.3, 61, 79.5), (-7.0 - .2 * q["tail"][1], 60, 69), .9, .7)); now[0] = B          # The muzzle: it has bitten through it
    E = W if not k_ else B
    def limb(i, at, hind):
        s = -1 if i % 2 == 0 else 1; dy, dz = q["legs"][i]; top = V(s * 7.6, *at); fx = V(s * 8.2, at[0] + (1 if not hind else -4) + dy, 3 + dz)
        if not k_: wr = lambda p: W[0].T @ ((B[0] @ p + B[1]) - W[1]); top = wr(top)
        if not hind:
            el, an = joint(top, fx + V(0, -1.5, 5), 25, 29, V(s * .15, -1, 0)); add("fur", 2.5, ball(top, (4.6, 8, 9.5)), cone(top, el, 5.4, 3.7), cone(el, an, 3.5, 2.3), fr=E); add("fur", 1.2, ball(fx + V(0, 2.2, -.6), (3.5, 5.2, 2.7)), cone(an, fx, 2.4, 2.9), fr=E)
        else:
            hk = fx + V(0, -9 - .18 * dz, 17); kn, hk = joint(top, hk, 25, 26, V(s * .15, 1, .1)); add("fur", 3, ball(top, (5.2, 9.5, 10.5)), cone(top, kn, 7.4, 4.6), cone(kn, hk, 4.0, 2.2), fr=E); add("fur", 1.2, cone(hk, fx + V(0, -1, 1), 2.3, 2.5), ball(fx + V(0, 2.2, -.6), (3.3, 5.2, 2.6)), fr=E)
        add("nose", .2, *[cone(fx + V(o, 6.6, -1.0), fx + V(o * 1.1, 9.2, -2.2), .8, .25) for o in (-1.9, 0, 1.9)], fr=E)
    limb(0, (25, 55), 0); limb(1, (25, 55), 0); limb(2, (-28, 60), 1); limb(3, (-28, 60), 1)
    a, sw, cu = q["tail"]; p0 = V(0, -38, 68); add("fur", 1.5, *[cone(p0 + V(sw * (u / 4) ** 2, -7.5 * u, -a * u + cu * u * u), p0 + V(sw * ((u + 1) / 4) ** 2, -7.5 * (u + 1), -a * (u + 1) + cu * (u + 1) ** 2), 2.9 - .5 * u, 2.4 - .5 * u) for u in range(4)]); return P
def rat(pose={}):
    q = {**REST, **pose}; P = []; W = frame(turn("z", q["spin"]), (0, 0, 0), (q["side"], q["ahead"], 0)); o = q["over"]; B = inside(W, frame(turn("y", o) @ turn("x", q["pitch"] + q["rear"]), (0, -12 if q["rear"] else 0, 11), (0, -12 if q["rear"] else 0, 11 + q["up"]))); now = [B]; add = lambda *a, fr=None, **k: P.append(Part(*a, fr=now[0] if fr is None else fr, **k)); b = q["bend"]
    add("ratfur", 4, ball((0, -7, 11.5 + .5 * b), (8.6, 12, 9.4)), ball((0, 6, 11 + .3 * b), (7.0, 9.5, 7.8)), push=waves(.5, 1.8, 1.0, 1.2, 1.2, 3, 3))
    H = inside(B, frame(turn("z", q["look"]) @ turn("y", q["tip"]) @ turn("x", -q["nod"]), (0, 13, 12), (0, 13, 12))); now[0] = H; add("ratfur", 2, ball((0, 17, 12), (5.4, 6.6, 5.3)), cone((0, 20, 11.5), (0, 27, 10), 3.9, 1.9)); add("earskin", .4, ball((0, 28.6, 10.2), (1.3, 1.2, 1.1)))
    add("gum", .3, ball((0, 24.5, 8.0 - q["jaw"]), (1.9, 2.4, 1.0 + q["jaw"]))); add("ivory", .1, *two(lambda s: cone((s * .7, 26.8, 8.8), (s * .6, 26.9, 5.4), .75, .5))); add("ivory", .1, *two(lambda s: cone((s * .6, 25.6, 5.6 - 2 * q["jaw"]), (s * .5, 26.0, 8.0 - 2 * q["jaw"]), .6, .4))); add("ratskin", .8, cone((0, 19, 8 - q["jaw"]), (0, 25, 6.6 - 2 * q["jaw"]), 2.0, 1.2))
    for s in (-1, 1): add("redeye", .2, ball((s * 3.6, 20.4, 14.2), (1.3, 1.3, 1.3))); add("ratskin", .5, ball((s * 5.0, 13.8, 16.6), (3.1, 1.2, 3.4))); add("earskin", .2, ball((s * 5.0, 14.6, 16.6), (2.0, .8, 2.3)))
    now[0] = B; zt = 20.2 + .6 * b; e = lambda u, v, w=0: V(-1.2 + w, -5 + u, zt + v)               # The ear: somebody's. It stands up a little, and it listens
    ring = [e(5.6 * math.cos(a) * (1 if a < 3.3 else .8), 4.6 + 5.0 * math.sin(a)) for a in np.arange(9) * .62 - .7]; add("earskin", 1.0, ball(e(0, 3.8), (1.3, 5.2, 5.6)), cone(e(0, -2), e(0, 2), 3.4, 2.6)); add("earskin", .5, *[cone(u, v, 1.35) for u, v in zip(ring, ring[1:])], ball(e(-1.6, -.2, .6), (1.7, 2.3, 2.3))); add("flesh", .5, ball(e(.6, 4.0, 1.1), (.7, 2.2, 2.6)), ball(e(.6, 4.0, -1.1), (.7, 2.2, 2.6))); add("nose", .1, *[cone(e(-5 + 2.4 * i, -2.0, 2.9), e(-4.6 + 2.4 * i, -4.0, 4.6), .35) for i in range(5)])
    for i, (x, y) in enumerate(((-5.5, 9), (5.5, 9), (-6.6, -11), (6.6, -11))):
        dy, dz = q["legs"][i]; to = V(x * 1.15, y + 2 + dy, 1.2 + dz - (0 if o or q["rear"] else q["up"])); add("ratfur", 1.5, cone((x * .9, y, 9), to + V(0, -1.5, 2.5), 3.0 if i < 2 else 4.4, 1.3)); add("ratskin", .4, ball(to + V(0, 1, 0), (1.5, 2.9 + (i > 1), 1.0)), *[cone(to + V(k, 2.5, 0), to + V(k * 1.7, 5.0, -.5), .5, .25) for k in (-1, 0, 1)])
    a, sw, cu = q["tail"]; p0 = V(0, -17.5, 9); at = lambda u: p0 + V(sw * math.sin(u * .8 + .3) * u / 3, -6.2 * u, -min(7, 2.6 * u) + cu * u * u); add("ratskin", .8, *[cone(at(u), at(u + 1), 1.9 - .24 * u, 1.66 - .24 * u) for u in range(6)]); return P
def gait(t, reach, high, o): w = 2 * math.pi * t; return tuple((reach * math.cos(w + a), high * max(0, -math.sin(w + a))) for a in o)
def still(t): w = 2 * math.pi * t; return dict(up=-6 + .6 * math.sin(2 * w), nod=-20 + 3 * math.sin(w), look=10 * math.sin(w), jaw=.35 + .15 * math.sin(4 * w), tail=(6, 2 * math.sin(w), 0), legs=((3, 0), (-3, 0), (4, 0), (-3, 0)), ears=.2)
def runs(t):
    """A gallop: gathered under itself, then stretched all the way out. Its head stays level, since it is looking at you."""
    w = 2 * math.pi * t; s = math.sin(w - .5); return dict(up=-5 + 4.5 * math.sin(w + .6), pitch=7 * math.sin(w), bend=5 * s, nod=-16 - 6 * math.sin(w), jaw=.55 + .2 * s, tail=(1 - 3 * s, 2.5 * math.sin(w), .5), ears=.7, legs=gait(t, 27, 17, (.0, .55, 2.5, 3.0)))
def leaps(t):
    """Down, off, and the teeth come first."""
    c_ = keys(t, (0, 0), (.16, 1), (.24, 0), (1, 0)); a = keys(t, (0, 0), (.18, 0), (.30, 1), (.60, 1), (.74, 0), (1, 0)); arc = math.sin(math.pi * min(1, max(0, (t - .2) / .55))); bite = keys(t, (0, .3), (.2, .4), (.42, 1.25), (.58, 1.2), (.63, 0), (.9, .3), (1, .35)); ld = keys(t, (0, 0), (.70, 0), (.78, 1), (1, 0)); sh = math.sin(t * 90) * (.62 < t < .9) * (1 - (t - .62) / .28)
    return dict(up=-6 - 15 * c_ + 22 * arc - 7 * ld, pitch=-8 * c_ + 22 * a * (1 - min(1, max(0, (t - .3) / .4)) * 1.8), bend=7 * c_ - 3 * a, nod=-20 + 14 * c_ - 8 * a, look=14 * sh, tip=12 * sh, jaw=bite, ears=1., tail=(4 - 9 * a, 3 * sh, .4), legs=((6 * c_ + 34 * a + 6 * ld, 20 * arc), (-2 * c_ + 30 * a - 4 * ld, 23 * arc), (10 * c_ - 30 * a + 8 * ld, 16 * arc), (4 * c_ - 34 * a, 14 * arc)))
def hound_scary(t):
    """On its side. Its legs go on running, and then they have got there."""
    f = ease(min(1, t / .20)) if t < .20 else 1; k = max(0, 1 - max(0, t - .2) / .62); w = 2 * math.pi * (3.6 * min(t, .82) - 1.6 * min(t, .82) ** 2); o = (0., .6, 2.5, 3.1); hit = math.exp(-abs(t - .2) * 14) * math.sin((t - .2) * 60) * (t > .2)
    return dict(over=86 * f + 4 * hit, up=-6 * (1 - f) - 4 * f + 3 * abs(hit), nod=-16 + 18 * f - 26 * ease(max(0, (t - .5) / .2)) * (t < .84) * k - 10 * (t > .84), look=14 * k * math.sin(w), jaw=.3 + .8 * k * abs(math.sin(w * .5)) + .25 * (1 - k), tail=(2, 5 * k * math.sin(w), 0), ears=.5, bend=4 * k * math.sin(w), legs=tuple(((24 * k * math.cos(w + a) + 3, 6 + 10 * k * max(0, -math.sin(w + a)))) for a in o))
def hound_silly(t):
    """There is something behind it. Round and round; it has it! It was its own, and now it is off."""
    sp = 1080 * (1 - (1 - min(1, t / .52)) ** 1.7); g = t < .52; f = ease(min(1, max(0, (t - .74) / .12))); w = 2 * math.pi * 5 * min(t, .52) / .52; up_ = math.exp(-max(0, t - .86) * 30) * math.sin(max(0, t - .86) * 50) * 4
    return dict(spin=sp, up=-5 - 5 * f + abs(up_), over=-86 * f, look=-62 * (1 - ease(min(1, max(0, (t - .5) / .1)))), nod=-12 + 10 * f - 8 * (.56 < t < .72), tip=-14 * g, jaw=.8 * g + .05, bend=2, tail=(-2, -24 if g else 0, .4) if t < .56 else (1, 0, 0), ears=1 - .6 * (t > .52), legs=gait(w / 2 / math.pi, 13 * g, 12 * g, (0., 3.1, 3.1, 0.)) if g else tuple((v * (1 - f) + 6 * f, 5 * f) for v in (3, -3, 4, -3)))
def rat_still(t): w = 2 * math.pi * t; return dict(up=.4 * math.sin(4 * w), look=14 * math.sin(w), nod=6 + 3 * math.sin(8 * w), jaw=.1, tail=(0, 3 * math.sin(w), 0))
def rat_runs(t): w = 2 * math.pi * t; return dict(up=1.0 + 1.6 * abs(math.sin(w)), pitch=5 * math.sin(2 * w), bend=2.5 * math.sin(2 * w), look=5 * math.sin(w), side=.8 * math.sin(w), jaw=.25, tail=(0, 6 * math.sin(w - .8), .05), legs=gait(t, 7.5, 4.5, (0., 3.14, 3.4, .3)))
def rat_leaps(t): c_ = keys(t, (0, 0), (.2, 1), (.3, 0), (1, 0)); a = math.sin(math.pi * min(1, max(0, (t - .24) / .5))); return dict(up=-3 * c_ + 17 * a, pitch=-6 * c_ + 24 * a * (1 if t < .5 else -.2), nod=-10 * a, jaw=keys(t, (0, .1), (.3, .3), (.46, 1.6), (.6, 1.5), (.64, 0), (1, .2)), tail=(0, 5 * c_, .15 * a), legs=((8 * a, 6 * a), (8 * a, 6 * a), (-9 * a + 2 * c_, 2 * a), (-9 * a + 2 * c_, 2 * a)))
def rat_scary(t):
    """On its back; it kicks, and what is on its back still listens."""
    f = ease(min(1, t / .22)); k = max(0, 1 - t / .85); s = math.sin(t * 130) * k; return dict(over=178 * f, up=14 * math.sin(math.pi * min(1, t / .22)) + 5 * f, nod=-22 * f, look=18 * s, jaw=.3 + .7 * k, tail=(0, 8 * s + 4, 0), legs=tuple((3 * math.sin(t * 150 + 1.7 * i) * k + 1, 4 * f + 2 * math.sin(t * 140 + i) * k) for i in range(4)))
def rat_silly(t):
    """It stands up, a paw on its heart, takes its leave, and goes over backwards like an actor."""
    r = ease(min(1, max(0, (t - .08) / .18))); f = min(1, max(0, (t - .62) / .16)) ** 2; w = math.sin(t * 24) * (.28 < t < .6); b_ = 3 * abs(math.sin(max(0, t - .78) * 40)) * math.exp(-max(0, t - .78) * 20)
    return dict(rear=72 * r + 92 * f, up=9 * r - 4 * f + b_, tip=8 * w, nod=44 * r * (1 - f), look=10 * w, jaw=.1 + .9 * (.4 < t < .66), tail=(0, 4, 0), legs=((1 + 2 * r, 7 * r + 2 * w), (1 + 9 * r * (t < .44), 7 * r), (3 * r, -2 * r * (1 - f)), (3 * r, -2 * r * (1 - f))))
WHO = {"hound": dict(body=hound, scale=1.0, size=(230, 260, 170)), "rat": dict(body=rat, scale=1.25, size=(190, 220, 130))}
LIES = {"hound": (.86, .20), "rat": (.78, .22)}        # When each comes to the ground, as a part of its two deaths
MOVES = {"hound": dict(stand=still, walk=runs, stab=leaps), "rat": dict(stand=rat_still, walk=rat_runs, stab=rat_leaps)}; DEATHS = {"hound": (hound_silly, hound_scary), "rat": (rat_silly, rat_scary)}
def draw(who, scale, turned, tilt, ss, pose): w = WHO[who]; return c.draw(scale * w["scale"], turned, tilt, ss, {}, True, w["size"], 1.0, parts=w["body"](pose))
