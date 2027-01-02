"""How the dead staff move."""
import math
from charon_moves import ease, kick
def keys(t, *pts):
    for (a, u), (b, v) in zip(pts, pts[1:]):
        if t <= b: return u + (v - u) * ease((t - a) / (b - a))
    return pts[-1][1]
def sway(t, n=1): w = 2 * math.pi * t; return (1.8 * math.sin(n * w - .9), 1.5 * math.sin(n * w - 1.8))
def stand(t):
    """Waiting for nobody: she hangs over one hip, her head rolls, the fingers twitch."""
    w = 2 * math.pi * t; tw = kick(t, .62, .05)
    return dict(up=-4 + .5 * math.sin(2 * w), side=2.2 * math.sin(w), roll=3 + 2 * math.sin(w), lean=8 + 2 * math.sin(w + .6), twist=6 + 3 * math.sin(w - .4), hips=-5, tip=14 + 7 * math.sin(w - 1.0) - 16 * tw, nod=5 + 3 * math.sin(2 * w), look=8 * math.sin(w - .7), jaw=.35 + .25 * math.sin(w) + .5 * tw, hair=sway(t),
                wrist=((20, 14 + 2 * math.sin(w), 100 + 2 * tw), (21, 20 + 2 * math.sin(w - .5), 110)), feet=((9, -7, 0, 0), (8, 8, 0, 0)))
def walk(t):
    """Her left leg steps, the right one is dragged after it: a long step, a fall into it, and a haul."""
    u = t % 1; w = 2 * math.pi * t; fast = ease(u / .42)
    l = (22 - 44 * ease((u - .42) / .58)) if u > .42 else -22 + 44 * fast; lz = 13 * math.sin(math.pi * u / .42) if u < .42 else 0; lt = 20 * math.sin(math.pi * u / .42) * (1 - 2 * u / .42) if u < .42 else 0
    r = 14 - 40 * ease(u / .5) if u < .5 else -26 + 40 * ease((u - .5) / .5); rz = 1.2 * math.sin(math.pi * (u - .5) / .5) if u > .5 else 0; rt = 24 * ease((u - .2) / .3) if u < .5 else 24 + 20 * math.sin(math.pi * (u - .5) / .5) - 24 * ease((u - .8) / .2)
    dip = math.sin(2 * math.pi * (u - .30)); reach = math.sin(w - .8)
    return dict(up=-6 - 3.2 * dip, side=3.2 * math.sin(w - .6), roll=6 * math.sin(w - .5), lean=14 + 4 * dip, twist=10 * math.sin(w + .9), hips=-9 * math.sin(w + .9), tip=13 + 9 * math.sin(w - 1.3), nod=4 + 5 * math.sin(w - 1.9), look=-5 * math.sin(w + .9), jaw=.5 + .4 * math.sin(w - 1.2), hair=(2.6 * math.sin(w - 1.7), 3.2 * math.sin(w - 2.4) - 1),
                wrist=((20 + 2 * reach, 25 + 5 * reach, 116 + 4 * math.sin(w - 1.5)), (22, 29 - 6 * reach, 126 + 5 * math.sin(w - .2))), feet=((9, r, rz, rt), (7, l, lz, lt)))
def stab(t):
    """The needle level beside her hip, then straight ahead with her weight behind it, twice, the second time deep; then she presses."""
    k = keys(t, (0, 0), (.20, -1), (.27, .72), (.37, -.45), (.45, 1.12), (.50, 1), (.68, 1), (1, 0)); b, f = max(0, -k), max(0, k); n = keys(t, (0, 0), (.14, 1), (.74, 1), (1, 0)); step = keys(t, (0, 0), (.20, -.3), (.27, .6), (.37, .5), (.45, 1), (.72, 1), (1, 0)); p = keys(t, (0, 0), (.50, 0), (.64, 1), (.80, 1), (1, 0)); shake = math.exp(-abs(t - .47) * 30) * math.sin(t * 160)
    y = -3 * b + (18 + 22 * f) * (1 - b); x = 20 * (1 - f) + 5 * f; z = 110 + 15 * f
    return dict(up=-5 - 7 * max(step, 0) + 1.5 * b, lean=8 - 4 * b + 20 * f, twist=(6 - 2 * n) - 26 * b * n * -1 + 32 * f, hips=-5 - 8 * b + 14 * f, roll=2, tip=12 - 10 * n + 8 * p, nod=4 - 9 * n - 4 * f + 3 * shake, look=-(18 * b * n + 24 * f), jaw=.35 + .45 * b + .75 * f - .5 * p, needle=n, press=p, hair=(1.5 * k, 5 * f - 6 * b),
                wrist=((21 + 4 * f, 16 - 18 * f + 12 * b, 108 - 4 * f), (x + shake, y, z)), feet=((9, -8 - 12 * max(step, 0), 0, 24 * max(step, 0)), (8, 8 + 20 * step, 7 * math.sin(math.pi * min(1, max(0, (t - .20) / .08))), 0)))
def die(t):
    """Shot: thrown back, her arms after her; she lands flat, and one hand still reaches up."""
    a = ease(t / .12); f = min(1, max(0, (t - .08) / .34)) ** 2; land = max(0, t - .42); rock = math.exp(-land * 8) * math.sin(land * 30) if land else 0; w = ease((t - .46) / .2); last = ease((t - .56) / .14) * (1 - ease((t - .80) / .12)); fling = ease(t / .18)
    return dict(fall=88 * f + 6 * rock, slide=66 * f, bounce=-7 * f + 3 * abs(rock), lean=8 * (1 - a) - 20 * a * (1 - f), up=-4 * (1 - f), tip=14 - 30 * a * (1 - f) + 16 * w, nod=4 - 24 * a * (1 - f), look=30 * w, twist=-14 * a * (1 - w), jaw=.5 + .6 * a, hair=(3 * a, 6 * a * (1 - w)), needle=0,
                wrist=((22 + 20 * fling - 4 * w, 10 - 14 * w, 112 + 36 * fling - 10 * w), (24 + 16 * fling - 12 * last, 20 - 34 * w + 40 * last, 120 + 22 * fling - 8 * last)), feet=((9 + 4 * w, -8 + 26 * a * (1 - w) + 6 * w, 22 * f * (1 - w), -10 * w), (8 + 3 * w, 8 + 14 * a * (1 - w), 12 * f * (1 - w), -14 * w)))
STABS = {"thermo": ((0, 0), (.24, -1.15), (.32, 1.0), (.38, 1.25), (.68, 1.1), (1, 0)),
         "big": ((0, 0), (.26, -1.1), (.34, .9), (.40, 1.15), (.72, 1.05), (1, 0)),                     # One, slow, and deep; then she presses
         "stand": ((0, 0), (.20, -1), (.28, 1.0), (.42, -.6), (.50, 1.3), (.66, 1.2), (1, 0)),               # Two, and the second goes a long way
         "scissors": ((0, 0), (.12, -.9), (.19, .8), (.27, -.5), (.34, .95), (.42, -.5), (.49, 1.1), (.64, 1), (1, 0))}      # Three, quick
def thrust(t, arm="big"):
    """Level, at belly height, drawn back beside her hip and straight in, with her weight behind it."""
    K = STABS[arm]; k = keys(t, *K); b, f = max(0, -k), max(0, k); last = max(a for a, v in K if v > .7 and a < .6); first = next(a for a, v in K if v > .7); long = {"big": 1, "stand": 1.25, "scissors": .8, "thermo": 1.15}[arm]
    step = keys(t, (0, 0), (first - .08, -.25), (first, .6), (last - .06, .55), (last, 1), (.72, 1), (1, 0)) * long; p = keys(t, (0, 0), (last + .03, 0), (.66, 1), (.84, 1), (1, 0)); sh = math.exp(-abs(t - last) * 26) * math.sin(t * 170) * (abs(t - last) < .15); st = max(step, 0)
    fwd = {"big": 16, "stand": 14, "scissors": 20, "thermo": 15}[arm]; w = {"big": .8, "stand": 1, "scissors": 1, "thermo": 1}[arm]
    return dict(arm=arm, at=(13.5 + 2 * b - 11.5 * min(f, 1), fwd - 15 * b + 23 * f + 6 * st, 103 - 3 * f + sh), aim=(5 if arm != "stand" else 3) * (1 - f) + 1.5 * sh, turnto=4 * b, up=-5 - 8 * st + 1.5 * b, lean=8 - 7 * b + 19 * f * w, twist=-16 * b + 12 * f, hips=-8 * b + 8 * f, tip=9 - 6 * b + 7 * p, nod=5 - 11 * f + 3 * sh, look=14 * b - 10 * f, jaw=.35 + .4 * b + .8 * f - .5 * p, press=p if arm == "big" else 0,
                hair=(1.5 * k, 5 * f - 6 * b), feet=((9, -8 - 13 * st, 0, 26 * st), (8, 8 + 22 * step, 7 * math.sin(math.pi * min(1, max(0, (t - first + .08) / .08))), 0)))
def shoot(t):
    """Up to the eye, held there a moment, one needle, the gun kicks; then he looks where it went."""
    u = keys(t, (0, 0), (.22, 1), (.66, 1), (1, 0)); k = kick(t, .36, .09); j = kick(t, .41, .12); see = keys(t, (0, 0), (.50, 0), (.62, 1), (.80, 1), (1, 0))
    return dict(arm="gun", free=1, at=(18 - 10 * u, 24 + 12 * u - 8 * k, 112 + 27 * u + 2 * k), aim=10 * (1 - u) + 20 * k, turnto=4 * (1 - u), up=-4 - 2 * u, lean=8 - 5 * u - 7 * k, twist=6 + 16 * u - 6 * k, hips=-5 + 6 * u, roll=2, tip=14 - 2 * u + 8 * see, nod=5 - 6 * u - 7 * j + 4 * see, look=-10 * u + 16 * see, jaw=.3 + .5 * k + .5 * see, hair=(0, 4 * k), wrist=((21, 15 - 14 * u, 102), (0, 0, 0)), feet=((9, -8 - 4 * u, 0, 0), (8, 9 + 4 * u, 0, 0)))
def tap(t):
    """He needs both arms and his whole back to get it up, it nearly takes him over; and then it comes down by itself."""
    k = keys(t, (0, 0), (.30, 1), (.42, 1.06), (.49, -.12), (.56, 0), (.74, 0), (1, 0)); d = keys(t, (0, 0), (.42, 0), (.49, 1), (.74, 1), (1, 0)); b = kick(t, .49, .07); w = math.sin(t * 90) * (.28 < t < .43)
    return dict(arm="hammer", at=(11 - 5 * k + w, 31 - 12 * k + 10 * d, 53 + 60 * max(k, 0) + 6 * b), aim=-68 + 150 * k + 9 * b, turnto=0, up=-5 + 3 * k - 9 * d, lean=9 - 30 * k + 16 * d, roll=2 + 1.5 * w, twist=4 - 4 * k, hips=-5, tip=10 - 8 * k + 5 * d, nod=5 - 6 * k - 10 * d, look=0, jaw=.3 + .5 * k + .4 * b, hair=(w, 4 * b - 3 * k), feet=((9, -8 - 7 * d, 0, 14 * d), (8, 8 + 9 * d, 0, 0)))
STILL = dict(lean=1., tip=0., nod=0., look=0., roll=0., twist=0., hips=0., side=0., up=-1., jaw=0., hair=(0., 0.), press=0., needle=0)
def stands(t, arm):
    """He waits. Once he turns his head, and that is all of him that moves."""
    look = keys(t, (0, 0), (.3, 0), (.38, 24), (.62, 24), (.70, 0), (1, 0)); p = dict(STILL, arm=arm, look=look, feet=((8, 0, 0, 0), (8, 0, 0, 0)), free=1)
    if arm == "pistol": p.update(at=(3, 20, 88), aim=-62., turnto=0., free=0, wrist=((0, 0, 0), (0, 0, 0)))
    if arm == "case": p.update(at=(25, 3, 74), aim=0., turnto=0., wrist=((21, 2, 99), (0, 0, 0)))
    if arm == "umbrella": p.update(at=(19, 22, 61), aim=-84., turnto=0., wrist=((18, 2, 99), (0, 0, 0)))
    return p
GUNS = ("pills", "darts", "flare", "frost", "lens")
def guards(t, arm):
    """He breathes, heavily, and swings his head from one side to the other, since he sees little in there."""
    w = 2 * math.pi * t; return dict(STILL, arm=arm, up=-3 + .9 * math.sin(2 * w), side=1.5 * math.sin(w), lean=6 + 1.6 * math.sin(2 * w), twist=12, hips=-4, look=-12 + 15 * math.sin(w), tip=4 * math.sin(w - .8), jaw=.2 + .2 * math.sin(2 * w), hair=(1.2 * math.sin(2 * w), math.cos(2 * w)), flick=6 * w, at=(11, 20 + .5 * math.sin(2 * w), 104 + 1.0 * math.sin(2 * w - .5)), aim=-14 + 2 * math.sin(2 * w), turnto=4, feet=((11, -7, 0, 0), (11, 8, 0, 0)))
def trudges(t, arm):
    """Wide steps in boots that are too large. What is on his back swings after him; the dog trots."""
    w = 2 * math.pi * t; c_, s = math.cos(w), math.sin(w); q = 19; dog = arm == "darts"; b = 1.5 if dog else 1
    return dict(guards(0, arm), up=-4 + 2.0 * b * math.cos(2 * w), side=3.0 * s, roll=5.0 * s / b, lean=9 + 1.5 * math.cos(2 * w - .6) + 4 * dog, twist=12 + 7 * c_, hips=-8 * c_, look=-12 - 5 * c_, tip=-4 * s, nod=3 * b * math.cos(2 * w - .5), jaw=.25 + .35 * max(0, s) * b, hair=(2.2 * math.sin(w - 1.0), 2.5 * math.cos(2 * w - 1)), flick=6 * w, at=(11 + 1.5 * s, 20 + 2 * c_, 104 + 1.8 * b * math.cos(2 * w - .8)), aim=-14 + 4 * math.cos(2 * w - .9), turnto=4 + 4 * c_, feet=((10, -q * c_, max(0, 9 * b * s), 20 * max(0, s) * -c_ + 6 * max(0, c_)), (10, q * c_, max(0, -9 * b * s), 20 * max(0, -s) * c_ + 6 * max(0, -c_))))
def serves(t, arm):
    """Up to the shoulder; one, and one more, because there's an offer on."""
    u = keys(t, (0, 0), (.22, 1), (.72, 1), (1, 0)); k = kick(t, .34, .07) + kick(t, .54, .07); h = {"pills": 1.5, "darts": .9, "flare": 1.2, "frost": .6, "lens": .7}[arm]; sh = math.sin(t * 190) * (.3 < t < .68) * (arm == "frost"); p = guards(0, arm)
    p.update(at=(11 - 4 * u, 20 + 6 * u - 7 * h * k, 104 + 25 * u + 2.5 * h * k + .6 * sh), aim=-14 + 12 * u + 11 * h * k, turnto=4 - 4 * u, up=-3 - 4 * u + 1.5 * k, lean=6 + 7 * u - 7 * h * k, twist=12 + 6 * u - 7 * h * k, look=-12 - 6 * u, nod=5 * u - 5 * k, jaw=.2 + .9 * k, hair=(0, 5 * k), flick=40 * t, feet=((11, -7 - 6 * u, 0, 10 * u), (11, 8 + 6 * u, 0, 0))); return p
def offers(t, how="stand"):
    """Breathe in. He is in no hurry; the other hand says that it is all right."""
    w = 2 * math.pi * t; p = trudges(t, "mask") if how == "walk" else guards(t, "mask"); c_ = math.cos(w) * (how == "walk"); u = keys(t, (0, 0), (.20, .15), (.40, 1), (.66, 1), (1, 0)) if how == "stab" else 0
    p.update(free=1, nod=4 + 5 * u, lean=p["lean"] - 3 + 15 * u, look=.35 * p["look"], twist=-4 - 12 * u + .5 * p["twist"] * (how == "walk"), tip=p["tip"] + 9 + 4 * u, at=(9 - 5 * u, 27 + 15 * u + 1.5 * c_, 116 + 14 * u + .8 * math.sin(2 * w)), aim=4 + 6 * u, turnto=3., wrist=((17 - 2 * u, 25 + 3 * u, 124 + 3 * math.sin(w if how != "stab" else 0)), (0, 0, 0)), hands=("claw", "claw"), feet=((11, -7 - 7 * u, 0, 14 * u), (11, 8 + 9 * u, 0, 0)) if how != "walk" else p["feet"]); return p
def walked(t, how="stand"):
    """It pulls. He leans against it, and then he doesn't any more."""
    w = 2 * math.pi * t; p = trudges(t, "darts") if how == "walk" else guards(t, "leash"); u = keys(t, (0, 0), (.16, -.5), (.34, 1), (.60, 1), (1, 0)) if how == "stab" else 0; j = math.sin(2 * w) * (how != "stab")
    p.update(arm="leash", free=1, lean=-5 + 20 * u + 2 * j, twist=-14 - 10 * u, hips=p["hips"], nod=p["nod"] + 8 * (u < 0), jaw=p["jaw"] + .8 * max(0, u), at=(11 - 4 * u, 31 + 10 * u + 1.5 * j, 104 + 22 * max(0, u) - 8 * min(0, u) + 1.2 * j), aim=-20 + 60 * max(0, u), turnto=0., wrist=((24, -2 - 8 * math.cos(w) * (how == "walk"), 104), (0, 0, 0)), feet=((11, -10 - 4 * u, 0, 8 * max(0, u)), (11, 11 + 5 * u, 0, 0)) if how != "walk" else p["feet"]); return p
def hugs(t, how="stand"):
    """Arms open, all the way over to you. Then they close."""
    w = 2 * math.pi * t; p = trudges(t * .5 if False else t, "flare") if how == "walk" else guards(t, "flare"); u = keys(t, (0, 0), (.22, -.35), (.42, 1), (.70, 1), (1, 0)) if how == "stab" else 0; s_ = math.sin(w) * (how == "walk"); v = max(0, u)
    p.update(arm="hug", at=None, loose=1, free=1, twist=6 * s_, look=.3 * p["look"], tip=12 + 3 * s_, lean=4 + 17 * v + 8 * min(0, u), nod=2 + 8 * v, jaw=.3 + .8 * v, up=p["up"] - 3 * v, hands=("claw", "claw"), wrist=((37 - 31 * v - 8 * min(0, u), 21 + 9 * v, 138 - 10 * v + 3 * math.sin(w + .6)), (37 - 30 * v - 8 * min(0, u), 21 + 13 * v, 138 - 2 * v - 3 * math.sin(w + .6)))); 
    if how == "stab": p["feet"] = ((11, -7 - 8 * v, 0, 16 * v), (11, 8 + 12 * v, 0, 0))
    return p
def watches(t, how="stand"):
    """He stands there, and nothing moves, not even his breath. Only the lid, once. How did he get so close?"""
    w = 2 * math.pi * t; b = keys(t, (0, 1), (.46, 1), (.50, 0), (.54, 1), (1, 1)) if how == "stand" else 1; u = keys(t, (0, 0), (.20, .5), (.36, .9), (.45, 1.9), (.66, 1.8), (1, 0)) if how == "stab" else 0; up_ = min(1, u); dn = max(0, u - .9); g = how == "walk"; c_, s_ = math.cos(w) * g, math.sin(w) * g
    hid = (8, -18, 101); over = (17, 8, 172); low = (5, 38, 122); at = tuple(a + (o - a) * up_ + (l - o) * dn for a, o, l in zip(hid, over, low))
    return dict(STILL, arm="scalpel", free=1, loose=0, up=-1 - 5 * g - 4 * dn, side=0, lean=4 + 8 * g - 8 * up_ + 26 * dn, roll=0, twist=-4 + 10 * up_ - 18 * dn, hips=-7 * c_, look=0, tip=9 - 9 * up_, nod=-15 + 8 * g + 2 * dn, jaw=b, hair=(0, 0), at=at, aim=-72 + 132 * up_ - 90 * dn, turnto=-15 * (1 - up_), wrist=((11, 38, 132 - 8 * dn), (0, 0, 0)), feet=((8, -19 * c_, max(0, 4 * s_), 14 * max(0, s_) * -c_), (8, 19 * c_, max(0, -4 * s_), 14 * max(0, -s_) * c_)) if g else ((8, -2 - 10 * dn, 0, 16 * dn), (8, 2 + 12 * dn, 0, 0)))
def bounds(t, how="walk"):
    """On hands and feet, and far too fast. Hands, feet, hands, feet."""
    from charon_staff import turn, V
    w = 2 * math.pi * t; g = how == "walk"; a = math.cos(w) * g; up = -40 + 5 * math.sin(w) * g + (1.2 * math.sin(w) if not g else 0); ln = 80 - 9 * math.sin(w - .7) * g; R = turn("x", -ln); down = lambda s, y, z: tuple((R.T @ (V(0, y, z) - V(0, 0, 82 + up)) + V(0, 0, 92))[1:])
    hand = lambda o: (17, *down(0, 54 + 20 * math.cos(w + o) * g, 7 + 13 * max(0, -math.sin(w + o)) * g)); foot = lambda o: (12, -26 - 18 * math.cos(w + 2.6 + o) * g, 2 + 12 * max(0, math.sin(w + 2.6 + o)) * g, 52)
    if how == "stab":                                                                              # He jumps, hands first
        u = keys(t, (0, 0), (.20, -.35), (.42, 1), (.62, 1), (.80, .1), (1, 0)); v = max(0, u); up = -40 + 15 * u; ln = 80 - 16 * v; R = turn("x", -ln); hand = lambda o: (17 - 5 * v, *down(0, 56 + 22 * v, 7 + 48 * v)); foot = lambda o: (12, -26 - 24 * v, 2 + 14 * v, 52 + 20 * v); a = -v
    return dict(STILL, arm="stiff", loose=1, up=up, lean=ln, side=0, roll=0, twist=0, hips=0, nod=-52 - 6 * a, look=0 if how != "stand" else 30 * math.sin(w), tip=5 * math.sin(w), jaw=.9 + .4 * a, hair=(0, 3 * a), wrist=(hand(0), hand(.7)), feet=(foot(0), foot(.7)))
def sells(t, arm):
    """Waiting, they can't keep still: a small bounce, a look to both sides, and the smile."""
    w = 2 * math.pi * t; p = dict(STILL, arm=arm, free=1, up=-1.5 + .9 * math.cos(2 * w), side=1.2 * math.sin(w), lean=2 + math.sin(w), twist=3 * math.sin(w - .5), look=12 * math.sin(w), tip=4 * math.sin(w + .6), jaw=.05, feet=((8, -2, 0, 0), (8, 3, 0, 0)))
    if arm == "club": p.update(at=(19, 4, 124 + .8 * math.cos(2 * w)), aim=130. + 3 * math.sin(w), turnto=-6., wrist=((20, 8, 101), (0, 0, 0)))
    if arm == "laptop": k = math.sin(4 * w); p.update(at=(5, 24, 113 + .5 * math.cos(2 * w)), aim=-4., turnto=-10., open=1., nod=13 + 2 * math.sin(w), look=5 + 4 * math.sin(w), wrist=((-1 + 2.5 * k, 17, 118 + 1.4 * max(0, math.sin(12 * w))), (0, 0, 0)))
    if arm == "chart": p.update(at=(9, 19, 120 + 1.2 * math.cos(2 * w)), aim=112. + 2 * math.sin(w), turnto=5 * math.sin(w), free=0, wrist=((0, 0, 0), (0, 0, 0)))
    return p
def struts(t, arm):
    """A hand is already out to shake yours. The trainee runs to keep up, and his chart sways."""
    w = 2 * math.pi * t; c_, s = math.cos(w), math.sin(w); q = 21 if arm != "laptop" else 17; h = 11 if arm != "laptop" else 8
    p = dict(sells(0, arm), up=-3.5 + 1.8 * math.cos(2 * w), side=0, lean=7 if arm != "chart" else 12, twist=8 * c_, hips=-7 * c_, roll=2.5 * s, look=-4 * c_, tip=3 * s, nod=2 * math.cos(2 * w), hair=(0, 1.2 * math.cos(2 * w - 1)), feet=((8, -q * c_, max(0, h * s), 24 * max(0, s) * -c_ + 7 * max(0, c_)), (8, q * c_, max(0, -h * s), 24 * max(0, -s) * c_ + 7 * max(0, -c_))))
    if arm == "club": p.update(at=(19, 4 - 2 * c_, 124 + 1.4 * math.cos(2 * w - .6)), aim=130 + 5 * math.cos(2 * w - .8), wrist=((20, 15 + 12 * c_, 108 + 4 * c_), (0, 0, 0)))
    if arm == "laptop": k = math.sin(4 * w); p.update(at=(5 + .8 * s, 24, 113 + 1.5 * math.cos(2 * w - .5)), aim=-4 + 2 * math.cos(2 * w), turnto=-10., open=1., lean=4, nod=13 + 2 * math.cos(2 * w), look=5 - 3 * c_, hips=-10 * c_, wrist=((-1 + 2.5 * k, 17, 118 + 1.5 * math.cos(2 * w - .5) + 1.4 * max(0, math.sin(12 * w))), (0, 0, 0)))
    if arm == "chart": p.update(at=(8 + 1.5 * s, 17, 121 + 2.5 * math.cos(2 * w - .7)), aim=110 + 6 * math.cos(2 * w - 1.0), turnto=7 * s, lay=8 * math.sin(w - .6))
    return p
def drives(t):
    """Two hundred yards, and you are the ball. Then he watches where it went."""
    b = keys(t, (0, 0), (.30, 1), (.36, 1.04), (.44, 0), (1, 0)); f = keys(t, (0, 0), (.36, 0), (.44, .5), (.54, 1), (.70, 1), (1, 0)); g = keys(t, (0, 0), (.16, 1), (.78, 1), (1, 0)); see = keys(t, (0, 0), (.52, 0), (.60, 1), (.74, 1), (.9, 0), (1, 0)); p = sells(0, "club")
    p.update(free=0, at=(19 - 15 * g - 9 * b * -1 - 6 * f * g, 4 + 25 * g - 12 * b + 4 * f, 124 - 24 * g + 26 * b + 22 * f * f), aim=130 * (1 - g) + g * (-46 + 106 * b + 92 * f * f), turnto=-6 - 84 * b + 100 * f * g, lay=-90 * g, up=-1.5 - 7 * g + 3 * b + 3 * f, lean=2 + 16 * g - 14 * b - 14 * f, twist=-42 * b + 46 * f, hips=-16 * b + 30 * f, roll=-3 * b + 3 * f, look=34 * b - 20 * f, nod=10 * g - 8 * b - 16 * see, jaw=.05 + .6 * f, feet=((10, -5 * g, 0, 26 * f), (10, 5 * g + 4 * f, 0, 0))); return p
def closes(t):
    """It snaps shut: the meeting is over. Then the edge of it, from above, with both hands."""
    o = 1 - keys(t, (0, 0), (.06, 0), (.14, 1), (.84, 1), (1, 0)); b = keys(t, (0, 0), (.14, 0), (.33, 1), (.38, 1.05), (.45, 0), (1, 0)); f = keys(t, (0, 0), (.38, 0), (.45, 1.06), (.50, 1), (.70, 1), (.92, 0), (1, 0)); g = max(b, f); sh = math.exp(-abs(t - .46) * 24) * math.sin(t * 150) * (abs(t - .46) < .15); p = sells(0, "laptop")
    p.update(free=0 if .14 < t < .90 else 1, open=o, at=(5 - 4 * g, 24 - 8 * b + 15 * f, 113 + 48 * b + 2 * f), aim=-4 + 110 * b - 14 * f + 3 * sh, turnto=-10 * (1 - g), lay=0, up=-1.5 + 2 * b - 9 * f, lean=2 - 12 * b + 22 * f, twist=-6 * b + 8 * f, nod=13 - 20 * b - 16 * f + 3 * sh, look=5 * (1 - g), jaw=.05 + .9 * g, hair=(1.5 * b, 6 * f - 5 * b), feet=((9, -7 * g - 7 * f, 0, 20 * f), (8, 7 * g + 13 * f, 0, 0))); return p
def presents(t):
    """Up it goes, and then it goes down, on you."""
    b = keys(t, (0, 0), (.30, 1), (.36, 1.05), (.46, 0), (1, 0)); f = keys(t, (0, 0), (.36, 0), (.46, 1.06), (.50, 1), (.70, 1), (1, 0)); sh = math.exp(-abs(t - .47) * 24) * math.sin(t * 150) * (abs(t - .47) < .15); p = sells(0, "chart")
    p.update(at=(9 - 5 * max(b, f), 17 - 6 * b + 18 * f, 122 + 26 * b - 10 * f), aim=112 + 12 * b - 110 * f + 3 * sh, turnto=0, up=-1.5 + 3 * b - 9 * f, lean=2 - 12 * b + 22 * f, nod=-8 * b - 8 * f + 3 * sh, jaw=.05 + .8 * max(b, f), hair=(0, 5 * f - 4 * b), feet=((9, -7 * max(b, f) - 7 * f, 0, 20 * f), (8, 7 * max(b, f) + 13 * f, 0, 0))); return p
def strides(t, arm):
    """In no hurry, in step with the others, and his head as if on a rail."""
    w = 2 * math.pi * t; u = t % 1; c_ = math.cos(w); s = math.sin(w); l = lambda v: (max(0, 8 * math.sin(v)), 15 * max(0, math.sin(v)) * -math.cos(v) * -1)
    p = dict(stands(0, arm), up=-3 + 1.1 * math.cos(2 * w), lean=3, twist=4 * c_, hips=-5 * c_, roll=1.5 * s, feet=((7, -19 * c_, max(0, 8 * s), 15 * max(0, s) * -c_ + 5 * max(0, c_)), (7, 19 * c_, max(0, -8 * s), 15 * max(0, -s) * c_ + 5 * max(0, -c_))))
    if arm == "pistol": p.update(at=(3, 21, 90 + math.cos(2 * w)), aim=-58., turnto=0)
    if arm == "case": p.update(at=(25, 3 - 6 * c_, 74 + math.cos(2 * w)), aim=-5 * c_, wrist=((21, 2 + 12 * c_, 100), (0, 0, 0)))
    if arm == "umbrella": k = -c_; p.update(at=(19, 22 + 8 * k, 62 + 4 * max(0, s)), aim=-84 + 12 * k, wrist=((18, 2 - 11 * k, 100), (0, 0, 0)))
    return p
def aims(t):
    """Both hands, two shots, not a muscle in his face."""
    u = keys(t, (0, 0), (.20, 1), (.74, 1), (1, 0)); k = kick(t, .34, .06) + kick(t, .54, .06); p = stands(0, "pistol")
    p.update(at=(3 - 1 * u, 20 + 17 * u - 5 * k, 88 + 50 * u + 3 * k), aim=-62 * (1 - u) + 13 * k, up=-1 - 3 * u, lean=1 + 4 * u - 4 * k, twist=-3 * u, nod=2 * u, feet=((8 + u, -9 * u, 0, 0), (8 + u, 9 * u, 0, 0))); return p
def lunges(t):
    """With the point, like a fencer: out, a turn of the wrist, and back to where he stood."""
    b = keys(t, (0, 0), (.22, 1), (.32, 0), (1, 0)); f = keys(t, (0, 0), (.24, 0), (.34, 1), (.60, 1), (.90, 0), (1, 0)); g = keys(t, (0, 0), (.20, 1), (.66, 1), (.96, 0), (1, 0)); tw = math.sin(min(1, max(0, (t - .38) / .2)) * math.pi * 4) * (.38 < t < .58); p = stands(0, "umbrella")
    p.update(at=(19 - 9 * f + 1.5 * tw, 22 + 10 * g - 16 * b + 22 * f, 61 + 47 * g + 4 * f), aim=-84 * (1 - g) + 6 * b * g, turnto=2 * tw, up=-1 - 11 * f + b, lean=1 + 15 * f - 4 * b, twist=-14 * b + 24 * f, hips=-6 * b + 10 * f, look=10 * b - 20 * f, nod=-8 * f, wrist=((20 + 12 * f, 2 - 14 * f, 100 + 16 * f), (0, 0, 0)), feet=((9, -6 * g - 14 * f, 0, 20 * f), (8, 6 * g + 24 * f, 6 * math.sin(math.pi * min(1, max(0, (t - .24) / .10))), 0))); return p
def slams(t):
    """The case comes round at the end of its chain. He looks as if he were handing it over."""
    b = keys(t, (0, 0), (.28, 1), (.40, 0), (1, 0)); f = keys(t, (0, 0), (.28, 0), (.42, 1), (.60, 1), (.92, 0), (1, 0)); p = stands(0, "case"); up_ = max(b, f); sh = math.exp(-abs(t - .42) * 26) * math.sin(t * 160) * (abs(t - .42) < .14)
    p.update(at=(25 + 9 * b - 17 * f, 3 - 16 * b + 32 * f, 74 + 22 * b + 40 * f), aim=12 * f + 2 * sh, turnto=-20 * b + 74 * f, lay=-58 * b - 20 * f, up=-1 - 5 * f - 1 * b, lean=1 - 5 * b + 12 * f, twist=-30 * b + 30 * f, hips=-10 * b + 12 * f, look=24 * b - 26 * f, nod=-5 * f, wrist=((22 + 8 * b, 4 + 12 * b - 14 * f, 102 + 8 * b), (0, 0, 0)), feet=((9, -8 * up_ - 6 * f, 0, 14 * f), (9, 8 * up_ + 10 * f, 0, 0))); return p
def blow(t, arm):
    """One hand. The chef from above; the canteen lady and her ladle, and the bedpan, from the side; the plaster arm comes over like a tree."""
    hit = {"cleaver": .40, "ladle": .42, "pan": .38, "cast": .46}[arm]; b = keys(t, (0, 0), (hit - .12, 1), (hit - .06, 1.05), (hit, 0), (1, 0)); f = keys(t, (0, 0), (hit - .05, 0), (hit, 1.08), (hit + .06, 1), (.72, 1), (1, 0)); sh = math.exp(-abs(t - hit - .01) * 26) * math.sin(t * 170) * (abs(t - hit) < .15); st = max(f, 0); lh = (21 + 6 * b, 16 + 12 * b - 20 * f, 108 + 8 * b - 4 * f)
    p = dict(arm=arm, free=1, up=-5 + 2 * b - 7 * st, lean=8 - 12 * b + 16 * f, twist=6 - 20 * b + 26 * f, hips=-5 - 7 * b + 10 * f, roll=2, tip=12 - 8 * b - 6 * f, nod=5 - 6 * b - 6 * f + 3 * sh, look=12 * b - 16 * f, jaw=.3 + .6 * b + .5 * f, hair=(1.5 * (f - b), 5 * f - 6 * b), wrist=(lh, (0, 0, 0)), feet=((9, -8 - 11 * st, 0, 22 * st), (8, 8 + 17 * st, 7 * math.sin(math.pi * min(1, max(0, (t - hit + .1) / .1))), 0)))
    if arm == "cleaver": p.update(at=(19 - 5 * b - 11 * f, 22 - 20 * b + 24 * f, 106 + 56 * b - 14 * f + sh), aim=38 + 88 * b - 62 * f + 2 * sh, turnto=4)
    if arm == "ladle": p.update(at=(17 + 14 * b - 15 * f, 20 - 16 * b + 16 * f, 106 + 20 * b + 6 * f), aim=16 + 24 * b - 14 * f, turnto=-10 - 78 * b + 72 * f + 3 * sh)
    if arm == "pan": p.update(at=(20 + 15 * b - 16 * f, 20 - 14 * b + 20 * f, 108 + 14 * b + 18 * f), aim=10 + 10 * b, turnto=-8 - 62 * b + 46 * f + 3 * sh, lay=-80 * max(b, f))
    if arm == "cast": p.update(loose=1, free=0, wrist=(lh, (22 - 6 * b - 14 * f, 22 - 16 * b + 24 * f, 112 + 66 * b - 2 * f + 2 * sh)), up=p["up"] - 2 * f, lean=p["lean"] + 6 * f)
    return p
def waddle(t):
    """He can't bend anything. He goes from one foot to the other, like a wardrobe being moved."""
    w = 2 * math.pi * t; s = math.sin(w); l, r_ = 9 * math.sin(w - 1.57), -9 * math.sin(w - 1.57)
    return dict(arm="stiff", loose=1, up=-.5 + .8 * math.cos(2 * w), side=5 * s, roll=-11 * s, lean=2, twist=10 * math.cos(w), hips=8 * math.cos(w), tip=-5 * math.sin(w - .5), nod=2, look=4 * math.cos(w), jaw=.3 + .2 * math.sin(w), hair=(2 * math.sin(w - 1.4), 1), wrist=((15 - 2 * s, 41, 134 + 3 * s), (15 - 2 * s, 41, 134 - 3 * s)), feet=((8, -r_ * -1, max(0, 6 * s), 0), (8, l * 1, max(0, -6 * s), 0)))
def waits(t): w = 2 * math.pi * t; return dict(waddle(0), side=1.5 * math.sin(w), roll=-3 * math.sin(w), twist=0, hips=0, look=10 * math.sin(w - .6), tip=3 * math.sin(w), up=-.5, wrist=((15, 41, 133 + math.sin(w)), (15, 41, 133 - math.sin(w))), feet=((8, 0, 0, 0), (8, 0, 0, 0)))
def topple(t):
    """He lets himself fall against you, arms first, and only just comes back up."""
    b = keys(t, (0, 0), (.26, 1), (.42, 0), (1, 0)); f = keys(t, (0, 0), (.28, 0), (.42, 1), (.60, 1), (.90, 0), (1, 0)); sh = math.exp(-abs(t - .43) * 24) * math.sin(t * 150) * (abs(t - .43) < .15)
    return dict(waits(0), lean=0, fall=8 * b - 27 * f + 2 * sh, slide=-3 * f, bounce=2.5 * f, jaw=.3 + 1.0 * f, nod=-12 * f + 3 * sh, wrist=((15, 38 + 3 * f, 134 + 18 * b - 2 * f), (15, 38 + 3 * f, 134 + 18 * b - 2 * f)), feet=((8, 0, 0, 24 * f), (8, 10 * f, 0, 20 * f)))
def carried(p, arm, t, moving):
    """How she holds it on the way: the matron across her belly, the long one low like a lance, the young one in one hand, the other reaching."""
    w = 2 * math.pi * t; s, c_ = math.sin(w - .7), math.cos(w - .7); m_ = 1 if moving else .35; side = p.get("side", 0); p = dict(p, arm=arm, needle=0)
    if arm == "big": p.update(at=(12 + side, 13 + 2 * m_ * s, 101 + 3 * m_ * c_), aim=-14 + 5 * m_ * s, turnto=26 + 5 * m_ * s)
    if arm == "stand": p.update(at=(14 + side, 12 + 3 * m_ * s, 97 + 3 * m_ * c_), aim=-7 + 4 * m_ * s, turnto=7 + 4 * m_ * c_)
    if arm == "thermo": p.update(at=(12 + side, 12 + 3 * m_ * s, 108 + 3 * m_ * c_), aim=34 + 5 * m_ * s, turnto=16 + 4 * m_ * c_)
    if arm == "gun": p.update(at=(18 + side, 24 + 3 * m_ * s, 112 + 3 * m_ * c_), aim=10 + 8 * m_ * s, turnto=4, free=1)
    if arm == "cleaver": p.update(at=(20 + side, 20 + 4 * m_ * s, 106 + 4 * m_ * c_), aim=38 + 9 * m_ * s, turnto=4, free=1)
    if arm == "ladle": p.update(at=(18 + side, 20 + 4 * m_ * s, 106 + 3 * m_ * c_), aim=16 + 5 * m_ * s, turnto=-10 + 5 * m_ * c_, free=1)
    if arm == "pan": p.update(at=(20 + side, 20 + 4 * m_ * s, 108 + 3 * m_ * c_), aim=10 + 5 * m_ * s, turnto=-8, lay=8 * m_ * s, free=1)
    if arm == "cast": p.update(loose=1, wrist=(p["wrist"][0], (23, 14 + 5 * m_ * s, 101 + 3 * m_ * c_)), roll=p["roll"] - 2)
    if arm == "hammer":                                                                             # It is his walking stick
        u = t % 1; f = ease(u / .42) if u < .42 else 1 - ease((u - .42) / .58); f = f if moving else .55; up_ = 5 * math.sin(math.pi * u / .42) * (u < .42) * moving; p.update(at=(11, 20 + 22 * f, 53 + up_), aim=-76 + 14 * f, turnto=0, lean=p["lean"] + 2 * f); return p
    if arm == "scissors": p.update(at=(19 + side, 19 + 5 * m_ * s, 100 + 4 * m_ * c_), aim=6 + 9 * m_ * s, turnto=6, free=1)
    return p
def fallen(t, arm):
    """Her weapon leaves her hands as she goes over, and lies beside her."""
    p = die(t); a = ease((t - .04) / .36); p.update(arm=arm, at=(13 + 19 * a, 14 - 18 * a - 4, 101 - 24 * a + 26 * math.sin(math.pi * a)), aim=-10 + 88 * a, turnto=18 * a, loose=int(t > .05), free=0, needle=0); return p
def quick(t): p = walk(t); p["lean"] += 5; p["up"] -= 1.5; return p
def looms(t, arm):
    """He fills the corridor and breathes. The saw runs; the blade waits."""
    w = 2 * math.pi * t; b = math.sin(2 * w); op = arm == "saw"; p = dict(STILL, arm=arm, free=1, up=-5 + 1.0 * b, side=1.8 * math.sin(w), lean=(15 if op else 5) + 2 * b, twist=8 if op else 4, hips=-3, roll=2.5 * math.sin(w), look=-8 + 9 * math.sin(w - .6), tip=(10 if op else 0) + 3 * math.sin(w - 1), nod=(-7 if op else 2) + 2 * b, jaw=.3 + .25 * b, flick=8 * w, hair=(1.2 * math.sin(w), b), feet=((13, -6, 0, 0), (13, 8, 0, 0)))
    if 1: p.update(at=(27, 20 + b, 84 + 1.5 * b), aim=-24 + 2 * b, turnto=-6., wrist=((27, 13, 96 + 2 * b), (0, 0, 0)))
    if not op: p.update(at=(27, 15 + b, 92 + b), aim=-38 + b, turnto=-4., wrist=((25, 7, 101 + b), (0, 0, 0)), hands=("fist", "claw"))
    return p
def lumbers(t, arm):
    """Each step is heard on the floor below."""
    w = 2 * math.pi * t; c_, s = math.cos(w), math.sin(w); op = arm == "saw"; p = looms(0, arm); q = 20
    p.update(up=-6 - 2.2 * math.cos(2 * w - .5), side=4.5 * s, roll=7 * s, lean=(18 if op else 8) + 2 * math.cos(2 * w - .6), twist=6 + 9 * c_, hips=-8 * c_, look=-6 - 5 * c_, tip=(9 if op else 0) - 5 * s, nod=(-6 if op else 2) + 2.5 * math.cos(2 * w - .5), jaw=.3 + .3 * max(0, s), flick=8 * w, hair=(2.4 * math.sin(w - 1), 2 * math.cos(2 * w - 1)), feet=((13, -q * c_, max(0, 9 * s), 16 * max(0, s) * -c_ + 6 * max(0, c_)), (13, q * c_, max(0, -9 * s), 16 * max(0, -s) * c_ + 6 * max(0, -c_))))
    if 1: p.update(at=(27, 20 - 5 * c_, 84 + 2.5 * math.cos(2 * w - .8)), aim=-24 + 4 * s, wrist=((27, 12 + 13 * c_, 97 + 4 * c_), (0, 0, 0)))
    if not op: p.update(at=(27, 15 - 6 * c_, 92 + 2.5 * math.cos(2 * w - .8)), aim=-38 + 5 * s, turnto=-4.)
    return p
def crushes(t, arm):
    """All the way up, a moment in which you could still leave, and down. Then he has to pull it out of the floor."""
    op = arm == "saw"; b = keys(t, (0, 0), (.38, 1), (.53, 1.06), (.617, 0), (1, 0)); f = keys(t, (0, 0), (.53, 0), (.617, 1.05), (.67, 1), (.80, 1), (1, 0)); sh = math.exp(-abs(t - .625) * 22) * math.sin(t * 150) * (abs(t - .625) < .16); p = looms(0, arm); g = max(b, f); mix = lambda r, a, d: tuple(x + (y - x) * b + (z - x) * f for x, y, z in zip(r, a, d))
    p.update(up=-5 + 4 * b - 17 * f, lean=(15 if op else 5) - 24 * b + 26 * f, twist=8 * (1 - g) - 12 * b + 14 * f, hips=-3 - 4 * b + 6 * f, roll=0, look=-8 * (1 - g), tip=(10 if op else 0) * (1 - g), nod=(-7 if op else 2) * (1 - g) + 8 * b - 16 * f + 3 * sh, jaw=.3 + .7 * b + .5 * f, flick=8 * 2 * math.pi * t, hair=(0, 5 * f - 5 * b), feet=((13, -6 - 10 * f, 0, 18 * f), (13, 8 + 14 * f, 0, 0)))
    if 1: p.update(at=mix((27, 20, 84), (22, -6, 176), (12, 44, 62)), aim=-24 + b * 130 - f * 34 + 3 * sh, turnto=-6 * (1 - g), wrist=((27 + 6 * b, 13 + 10 * b - 20 * f, 96 + 24 * b + 10 * f), (0, 0, 0)))
    if not op: p.update(at=mix((27, 15, 92), (24, -4, 172), (9, 42, 66)), aim=-38 + b * 150 - f * 14 + 3 * sh, turnto=-4 + 8 * f)
    return p
def presides(t, arm):
    """Straight as a flagpole, his belly first, one hand behind his back. The blade lies on his shoulder, and he looks down at you."""
    w = 2 * math.pi * t; b = math.sin(w)
    return dict(STILL, arm=arm, free=1, up=.4 * b, lean=-7 + 1.2 * b, twist=-10, hips=6, roll=-2, side=-1.5, look=16 + 10 * math.sin(w - .8), tip=-4, nod=-9 + 2 * math.sin(w - .8), jaw=.1 + .1 * b, hair=(0, 0), hands=("fist", "claw"), wrist=((9, -17, 100), (0, 0, 0)), at=(20, 9 + .4 * b, 117 + .8 * b), aim=122 + b, turnto=-16., lay=64., feet=((9, -2, 0, 0), (14, 7, 0, 0)))
def struts(t, arm):
    """He has people who hurry for him. Long straight legs, heels first, and the belly goes ahead."""
    w = 2 * math.pi * t; c_, s = math.cos(w), math.sin(w); q = 17
    return dict(presides(0, arm), up=-2 + 1.6 * math.cos(2 * w), lean=-6 + 1.2 * math.cos(2 * w - .6), twist=-4 + 6 * c_, hips=-5 * c_, roll=-1 + 3 * s, side=1.8 * s, look=4 - 4 * c_, tip=-3 - 2 * s, nod=-8 + 1.5 * math.cos(2 * w - .6), at=(20, 9 - 1.5 * c_, 117 + 1.5 * math.cos(2 * w - .7)), aim=122 + 3 * math.cos(2 * w - 1), wrist=((9, -17, 100), (0, 0, 0)),
                feet=((10, -q * c_, max(0, 7 * s), 20 * max(0, s) * -c_ + 9 * max(0, c_)), (10, q * c_, max(0, -7 * s), 20 * max(0, -s) * c_ + 9 * max(0, -c_))))
def cuts(t, arm):
    """Off the shoulder, both hands on it, high, a look at where the line should be; and down comes the blade, straight, as it did in the office."""
    b = keys(t, (0, 0), (.36, 1), (.53, 1.05), (.617, 0), (1, 0)); f = keys(t, (0, 0), (.53, 0), (.617, 1.05), (.67, 1), (.80, 1), (1, 0)); g = max(b, f); sh = math.exp(-abs(t - .625) * 22) * math.sin(t * 150) * (abs(t - .625) < .16); p = presides(0, arm); m_ = lambda r, a, d: tuple(x + (y - x) * b + (z - x) * f for x, y, z in zip(r, a, d)); o = 1 - min(1, g)
    p.update(up=1.5 * b - 9 * f, lean=-7 - 9 * b + 29 * f, twist=-10 * o + 4 * f, hips=6 * o, roll=-2 * o, side=-1.5 * o, look=16 * o, tip=-4 * o, nod=-9 * o - 2 * b - 14 * f + 3 * sh, jaw=.1 + .2 * b + .8 * f, free=int(not .12 < t < .90), at=m_((20, 9, 117), (4, 6, 176), (3, 42, 84)), aim=122 * o + 128 * b - 30 * f + 3 * sh, turnto=-16 * o, lay=64 * o, hands=("fist" if g < .3 else "claw", "claw"), feet=((9 + 2 * g, -2 - 11 * f, 0, 18 * f), (14 - 2 * g, 7 + 17 * f, 6 * math.sin(math.pi * min(1, max(0, (t - .54) / .07))), 0)))
    return p
ARM = {"surgeon": "saw", "director": "cutter", "nurse": "big", "nurse2": "scissors", "nurse3": "stand", "nurse4": "thermo", "doctor": "gun", "doctor2": "hammer", "patient": "cast", "patient2": "pan", "patient3": "stiff", "cook": "cleaver", "cook2": "ladle", "agent": "pistol", "agent2": "case", "agent3": "umbrella", "suit": "club", "suit2": "laptop", "suit3": "chart", "lethe": "mask", "lyssa": "leash", "pet": "pet", "ate": "hug", "ker": "frost", "ara": "scalpel"}
def moves(who):
    from charon_roadfolk import MOVES
    if who in MOVES: return {"walk": (MOVES[who][0], 2), "stab": (MOVES[who][1], 2)}
    a = ARM[who]
    if a == "cutter": return {"stand": (lambda t: presides(t, a), 1), "walk": (lambda t: struts(t, a), 2), "stab": (lambda t: cuts(t, a), 2)}
    if a in ("saw", "cutter", "cane"): return {"stand": (lambda t: looms(t, a), 1), "walk": (lambda t: lumbers(t, a), 2), "stab": (lambda t: crushes(t, a), 2)}
    if a in ("pistol", "case", "umbrella"): return {"stand": (lambda t: stands(t, a), 1), "walk": (lambda t: strides(t, a), 2), "stab": ({"pistol": aims, "case": slams, "umbrella": lunges}[a], 2)}
    if a in ("mask", "leash", "pet", "hug", "scalpel"): f = {"hug": hugs, "scalpel": watches, "mask": offers, "leash": walked, "pet": bounds}[a]; return {k: ((lambda t, k=k: f(t, k)), n) for k, n in (("stand", 1), ("walk", 2), ("stab", 2))}
    if a in GUNS: return {"stand": (lambda t: guards(t, a), 1), "walk": (lambda t: trudges(t, a), 2), "stab": (lambda t: serves(t, a), 2)}
    if a in ("club", "laptop", "chart"): return {"stand": (lambda t: sells(t, a), 1), "walk": (lambda t: struts(t, a), 2), "stab": ({"club": drives, "laptop": closes, "chart": presents}[a], 2)}
    if a == "stiff": return {"stand": (waits, 1), "walk": (waddle, 2), "stab": (topple, 2)}
    return {"stand": (lambda t: carried(stand(t), a, t, False), 1), "walk": (lambda t: carried(quick(t) if who == "nurse2" else walk(t), a, t, True), {"nurse": 2, "nurse2": 3, "nurse3": 2}.get(who, 2)), "stab": ((lambda t: blow(t, a)) if a in ("cleaver", "ladle", "pan", "cast") else tap if a == "hammer" else (lambda t: shoot(t)) if a == "gun" else (lambda t: thrust(t, a)), 2), "die": (lambda t: fallen(t, a), 1)}
