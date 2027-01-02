# Author: Kyle D. Gilsdorf
"""How the people of the road die: for each a silly way, a scary one, and one without a head. Written as in charon_staff_dies.py."""
import math
from charon_staff_dies import film, base, wob, lerp, ease, KNEEL, SIT, LAID, BACK, FRONT, AHEAD, REST2, ATT
LIES = {k: v for k, v in BACK.items() if k not in ("wrist", "feet")}; PRONE = {k: v for k, v in FRONT.items() if k not in ("wrist", "feet")}
def alive(who, hands, **k):
    """As they stood a moment ago. What they held is from now on a thing of its own."""
    import charon_roadfolk as f
    return {**base(None, (0, 0, 0)), **f.MOVES[who][0](.25), "loose": 1, "stay": 1., "free": 0, "elbow": None, "flash": 0., "wrist": hands, "toes": (9., 9.), **k}
def bump(p, t, a, h=5, f=16): p["bounce"] += h * abs(wob(t, a, 40, f)); return p
def legs_go(p, t, a, b, n, far=13, high=7, base_=(9, 9)):
    """Steps between a and b, n of them."""
    if not a < t < b: return p
    w = math.pi * (t - a) / (b - a) * n; s, c = math.sin(w), math.cos(w); p["feet"] = ((base_[0], -far * c, max(0, high * s), 9 * max(0, s)), (base_[1], far * c, max(0, -high * s), 9 * max(0, -s))); p["roll"] = p.get("roll", 0) + 3 * s; return p
GUN = ((7, 20, 122), (9, 33, 126)); DROP = dict(at=(40, 24, 4), aim=0., turnto=32., lay=88.)
def soldier_silly(t):
    """One falls as one was taught: heels together, a salute, and like a plank."""
    hand = (9, 11, 168)
    p = film(t, (0, "s", alive("soldier", GUN)), (.07, "h", dict(lean=-9., jaw=.9, wrist=((28, 12, 130), (28, 12, 130)), at=(28, 28, 80), aim=30.)), (.17, "f", dict(DROP, lean=3., wrist=REST2, jaw=.1, twist=0., hips=0., look=0.)), (.25, "h", dict(feet=ATT, lean=-3., up=2., roll=0., side=0., tip=0., nod=-4.)), (.34, "h", dict(wrist=(hand, REST2[1]))), (.60, "s", dict(wrist=(hand, REST2[1]))), (.64, "s", dict(fall=2.)), (.80, "f", dict(LIES, up=2., wrist=(hand, REST2[1]), feet=ATT, nod=0.)), (.90, "s", dict(nod=0.)), (1, "s", dict(wrist=((27, 4, 132), REST2[1]), tip=12.)))
    return bump(p, t, .80, 6)
def soldier_scary(t):
    """His finger doesn't know yet. He goes down, and it empties the magazine into the sky."""
    f = max(0, math.sin(t * 2 * math.pi * 24)) * (.16 < t < .74) * (1 if t < .52 or int(t * 60) % 3 == 0 else 0); g = ((5, 18, 124), (6, 30, 128))
    p = film(t, (0, "s", alive("soldier", GUN, loose=0, stay=0.)), (.07, "h", dict(lean=-14., jaw=1., nod=-8.)), (.16, "s", dict(aim=14., twist=-14.)), (.34, "f", dict(up=-42., feet=KNEEL, lean=-8., aim=38., hips=0., twist=-8., look=0., roll=0.)), (.50, "s", dict(lean=-22., aim=58., nod=-16., tip=14.)), (.64, "f", dict(LIES, up=-4., feet=((15, 10, 2, -8), (9, 22, 20, -30)), at=(6, 22, 122), aim=-4., nod=6., tip=0., jaw=.6)), (.80, "s", dict(tip=-16.)), (1, "s", dict(tip=-20., look=-34., jaw=.3, feet=((15, 4, 2, -10), (9, 4, 2, -12)))))
    p["flash"] = f; p["lean"] -= 2.4 * f; p["aim"] += 3 * f; return bump(p, t, .64)
def soldier_gone(t):
    """Nobody has told him to stop. He marches, turns about, marches, and is dismissed."""
    a = (t - .24) * 2 * math.pi / .15; sw = math.sin(a) * (.24 < t < .72)
    p = film(t, (0, "s", alive("soldier", GUN, only="body")), (.07, "h", dict(lean=-9., wrist=((28, 12, 130), (28, 12, 130)), at=(28, 28, 80), aim=30.)), (.17, "f", dict(DROP, lean=0., wrist=REST2, twist=0., hips=0., up=2., feet=ATT, roll=0.)), (.46, "s", dict(spin=0.)), (.53, "s", dict(spin=180.)), (.66, "s", dict(spin=180.)), (.73, "s", dict(spin=360.)), (.78, "s", dict(feet=ATT, wrist=REST2)), (.92, "f", dict(LIES, wrist=REST2, feet=ATT)), (1, "s", dict(roll=0.)))
    if .24 < t < .74: s, c = math.sin(a), math.cos(a); p["feet"] = ((8, 24 * max(0, s), 22 * max(0, s), -14 * max(0, s)), (8, 24 * max(0, -s), 22 * max(0, -s), -14 * max(0, -s))); p["wrist"] = ((21, 3 - 26 * s, 101 + 12 * max(0, -s)), (21, 3 + 26 * s, 101 + 12 * max(0, s)))
    return bump(p, t, .92)
def soldier2_silly(t):
    """Down. And up. And down. And up. The third one is too much."""
    lo, hi = dict(PRONE, feet=((8, -2, 0, 50), (8, 2, 0, 54)), wrist=((25, 12, 138), (25, 12, 138))), None
    p = film(t, (0, "s", alive("soldier2", GUN)), (.07, "h", dict(lean=-9., wrist=((28, 12, 130), (28, 12, 130)), at=(28, 28, 80), aim=30.)), (.15, "f", dict(DROP, lean=6., wrist=((22, 22, 120), (22, 22, 120)), twist=0., hips=0., look=0., roll=0.)), (.28, "f", dict(lo, nod=-10., tip=0.)), (.34, "s", dict(nod=-16.)))
    up_ = 0
    for a, b, h in ((.35, .45, 1), (.50, .62, .9), (.68, .86, .42)):
        if a <= t <= b: up_ = h * math.sin(math.pi * (t - a) / (b - a)) ** .8
    if t > .68: up_ += .035 * math.sin(t * 190) * (t < .86)
    if t > .28: p["fall"] = -88 + 19 * up_; p["bounce"] += 8 * up_; p["wrist"] = ((25, 12 + 33 * up_, 138 + 2 * up_), (25, 12 + 33 * up_, 138 + 2 * up_)); p["nod"] = -14 + 10 * (t > .86) * min(1, (t - .86) * 12)
    if t > .86: k = min(1, (t - .86) / .1); p["look"] = 50 * k; p["wrist"] = lerp(p["wrist"], ((33, 6, 128), (30, 8, 150)), k)
    return bump(p, t, .28, 5)
def soldier2_scary(t):
    """It is in the mask with him. He can't get it off."""
    g = ((6, 15, 160), (6, 15, 158)); sh = math.sin(t * 170) * (.2 < t < .72)
    p = film(t, (0, "s", alive("soldier2", GUN)), (.07, "h", dict(lean=-9., wrist=((28, 12, 130), (28, 12, 130)), at=(28, 28, 80), aim=30.)), (.17, "f", dict(DROP, lean=8., wrist=g, twist=0., look=0.)), (.27, "h", dict(twist=24., look=10., nod=-16., lean=-4., feet=((11, -10, 0, 0), (9, 10, 0, 0)))), (.37, "h", dict(twist=-26., look=-10., nod=10., lean=16., feet=((9, 10, 0, 0), (12, -8, 0, 0)))), (.48, "f", dict(up=-42., feet=KNEEL, twist=0., look=0., lean=10., nod=-20., hips=0., roll=0.)), (.60, "s", dict(lean=-20., nod=-32.)), (.70, "h", dict(lean=-26., nod=-36., wrist=((7, 17, 158), (7, 17, 156)))),
             (.76, "s", dict(wrist=((19, 8, 112), (7, 17, 154)), lean=-10., nod=-10.)), (.88, "f", dict(PRONE, feet=FRONT["feet"], wrist=((22, 8, 134), (8, 12, 166)), nod=0., tip=18.)), (1, "s", dict(look=46.)))
    p["tip"] += 7 * sh; p["look"] += 6 * math.sin(t * 130) * (.2 < t < .72); p["wrist"] = tuple((x + .8 * sh, y, z) for x, y, z in p["wrist"]); return bump(p, t, .88, 4)
def soldier2_gone(t):
    """He has lost his helmet. That will be taken out of his pay. He feels about for it."""
    p = film(t, (0, "s", alive("soldier2", GUN, only="body")), (.07, "h", dict(lean=-9., wrist=((28, 12, 130), (28, 12, 130)), at=(28, 28, 80), aim=30.)), (.17, "f", dict(DROP, lean=0., wrist=REST2, twist=0., hips=0.)), (.25, "s", dict(wrist=((11, 2, 161), (11, 2, 161)))), (.34, "s", dict(wrist=((8, 4, 158), (8, 4, 158)))), (.46, "f", dict(up=-44., feet=KNEEL, lean=52., wrist=((24, 26, 158), (24, 26, 158)))), (.80, "s", dict(twist=0.)), (.90, "f", dict(PRONE, feet=FRONT["feet"], wrist=((30, 8, 138), (26, 10, 156)))), (1, "s", dict(roll=0.)))
    if .24 < t < .35: p["wrist"] = tuple((x + 3 * math.sin(t * 190), y, z) for x, y, z in p["wrist"])
    if .46 < t < .80: a = (t - .46) * 2 * math.pi / .17; p["twist"] += 26 * math.sin(a * .5); p["wrist"] = ((24 + 7 * math.sin(a), 26 + 4 * math.cos(a), 158 + 7 * max(0, math.sin(2 * a))), (24 - 7 * math.sin(a), 26 - 4 * math.cos(a), 158 + 7 * max(0, -math.sin(2 * a))))
    return bump(p, t, .90, 4)
ME = ((21, 18, 124), (12, 10, 138)); MDROP = dict(at=(50, 20, 6), aim=0., turnto=20., lay=90.)
def scrapper_silly(t):
    """He leans on it, one leg over the other, as if nothing had happened. Nothing holds the meter."""
    cool = ((9, 0, 0, 0), (-5, 9, 4, 40))
    p = film(t, (0, "s", alive("scrapper", ME)), (.08, "h", dict(lean=-9., jaw=1., wrist=((32, 12, 130), (20, 12, 140)))), (.20, "s", dict(at=(-33, 8, 50), aim=90., turnto=0., lean=0., twist=0., hips=0., look=0., roll=0., tip=0., jaw=.2, wrist=(REST2[0], (30, 8, 116)))), (.32, "s", dict(at=(36, 8, 50), feet=cool, roll=8., side=5., wrist=((12, 13, 103), (32, 7, 112)), tip=-8.)), (.48, "s", dict(look=-26., nod=-6.)), (.58, "s", dict(look=12., jaw=.6)), (.64, "s", dict(roll=10.)),
             (.76, "f", dict(at=(66, 8, 8), aim=6., turnto=-80., lay=90., roll=20., side=16., tip=18., jaw=1.2, wrist=((30, 10, 140), (36, 8, 116)))), (.88, "f", dict(LIES, side=10., wrist=((36, 2, 138), (34, 2, 112)), feet=LAID, tip=0., jaw=.9, look=0., nod=0.)), (1, "s", dict(tip=10., jaw=.4)))
    return bump(p, t, .88, 6)
def scrapper_scary(t):
    """He finds it funny. He can't stop, and he looks at you all the time."""
    l = math.sin(t * 2 * math.pi * 17) * (.24 < t < .86) * (1 - .6 * max(0, (t - .6) / .26)); y_ = 27
    p = film(t, (0, "s", alive("scrapper", ME)), (.08, "h", dict(lean=-12., jaw=1., wrist=((32, 12, 130), (20, 12, 140)))), (.22, "f", dict(up=-42., feet=KNEEL, at=(0, y_, 50), aim=90., turnto=0., lean=12., twist=0., hips=0., look=0., roll=0., tip=0., nod=6., wrist=((3, 16, 112), (3, 16, 124)))), (.32, "s", dict(lean=16., nod=14., jaw=.5)), (.42, "h", dict(nod=-16., jaw=1.3, tip=10., lean=8.)), (.58, "s", dict(tip=-12., lean=12.)), (.72, "s", dict(tip=14., lean=20., nod=-20., jaw=1.5)), (.86, "s", dict(lean=26., nod=-22., tip=4.)), (.90, "h", dict(jaw=.9)), (1, "s", dict(nod=24., jaw=.5, lean=30., tip=16.)))
    p["lean"] += 2.2 * l; p["jaw"] += .3 * l; p["up"] += .8 * l; p["nod"] += 2 * l; return p
def scrapper_gone(t):
    """A parking meter has two strings, if one wants it to. He plays to the end."""
    w = (t - .22) * 2 * math.pi / .075; go = .24 < t < .80; s = math.sin(w)
    p = film(t, (0, "s", alive("scrapper", ME, only="body")), (.08, "h", dict(lean=-10.)), (.22, "s", dict(at=(-6, 19, 108), aim=16., turnto=-74., lay=90., lean=-4., twist=0., hips=0., roll=0., look=0., wrist=((6, 21, 106), (27, 22, 122)), feet=((15, -4, 0, 0), (14, 12, 0, 0)), up=-3.)), (.44, "s", dict(lean=-16.)), (.52, "s", dict(lean=10., wrist=((6, 21, 106), (34, 22, 128)))), (.62, "f", dict(up=-43., feet=((13, -38, 3, 78), (13, -36, 3, 78)), lean=-22.)), (.78, "s", dict(lean=-30.)), (.82, "h", dict(wrist=((30, 10, 176), (30, 16, 128)))), (.93, "f", dict(LIES, up=-6., at=(-4, 19, 112), feet=((16, 20, 26, -40), (15, 22, 26, -40)), wrist=((36, 2, 150), (30, 12, 124)))), (1, "s", dict(feet=((17, 6, 2, -10), (15, 6, 2, -10)))))
    p["stay"] = 0.
    if go: x, y, z = p["wrist"][0]; p["wrist"] = ((x, y, z + 11 * s), p["wrist"][1]); p["roll"] += 5 * math.sin(w / 4); p["lean"] += 5 * abs(math.sin(w / 2)); p["twist"] += 5 * math.sin(w / 4)
    return bump(p, t, .93, 4)
FL = ((9, 18, 101), (10, 30, 106)); FDROP = dict(at=(38, 24, 4), aim=0., turnto=34.)
def burner_silly(t):
    """Stop. Drop. And roll. He has taught it to schoolchildren for twenty years."""
    p = film(t, (0, "s", alive("burner", FL)), (.07, "h", dict(lean=-9., wrist=((30, 12, 130), (30, 12, 130)), burn=.3)), (.15, "f", dict(FDROP, lean=0., twist=0., hips=0., look=0., wrist=REST2, feet=ATT, burn=.7)), (.20, "h", dict(wrist=(REST2[0], (16, 40, 138)))), (.30, "s", dict(wrist=(REST2[0], (16, 41, 138)))), (.42, "f", dict(LIES, wrist=((7, 14, 128), (7, 15, 124)), feet=ATT)), (.60, "s", dict(burn=.5)), (.78, "s", dict(burn=.15)), (.80, "s", dict(burn=0.)), (.86, "s", dict(wrist=((7, 14, 128), (20, 30, 132)))), (.92, "s", dict(wrist=((7, 14, 128), (20, 30, 132)))), (1, "f", dict(wrist=((30, 2, 120), (34, 2, 130)), tip=14.)))
    a = 360 * ease(min(1, max(0, (t - .45) / .15))) - 360 * ease(min(1, max(0, (t - .62) / .16)))      # About himself: his hips, his chest, and his feet about the same line
    c_, s_ = math.cos(math.radians(a)), math.sin(math.radians(a)); p["hips"] = a; p["twist"] = a; p["side"] = .16 * a; p["feet"] = tuple((g * (g * x * c_ - y * s_ + p["side"]), g * x * s_ + y * c_, z, d) for g, (x, y, z, d) in zip((-1, 1), p["feet"]))
    p["flick"] = 70 * t; return bump(p, t, .42, 4)
def burner_scary(t):
    """It comes back up the hose. First the mask glows; then he kneels there and burns, and doesn't move at all."""
    sh = math.sin(t * 200) * (.14 < t < .40)
    p = film(t, (0, "s", alive("burner", FL)), (.07, "h", dict(lean=-9., wrist=((26, 14, 122), (26, 14, 122)), at=(24, 28, 80), aim=20.)), (.16, "f", dict(FDROP, lean=4., twist=0., hips=0., wrist=((11, 15, 124), (11, 15, 128)))), (.28, "s", dict(lean=-14., nod=-24., wrist=((8, 15, 150), (8, 15, 154)), burn=.3)), (.40, "h", dict(burn=1., lean=-20., nod=-30., wrist=((36, 6, 140), (36, 6, 140)))), (.54, "f", dict(up=-42., feet=KNEEL, lean=4., nod=0., wrist=((20, 6, 99), (20, 6, 99)), look=0., tip=0.)), (.88, "s", dict(lean=10., nod=20.)), (1, "s", dict(burn=.8, nod=26.)))
    p["tip"] += 4 * sh; p["lean"] += 1.5 * sh; p["flick"] = 70 * t; return p
def burner_gone(t):
    """Nobody holds the hose any more; it holds him."""
    a = max(0, t - .12); sp = 900 * ease(min(1, a / .62)); go = .12 < t < .72
    p = film(t, (0, "s", alive("burner", FL, only="body", loose=0, stay=0.)), (.07, "h", dict(lean=-9.)), (.14, "s", dict(lean=-6., twist=0., hips=0., look=0., aim=0., turnto=0.)), (.70, "s", dict(lean=-16., aim=10.)), (.76, "s", dict(lean=6., aim=-20.)), (.90, "f", dict(PRONE, feet=FRONT["feet"], at=(11, 26, 128), aim=0.)), (1, "s", dict(roll=0.)))
    p["spin"] = sp; p["flash"] = (.8 + .2 * math.sin(t * 90)) * go + (.5 * (.78 < t < .80)); p["flick"] = 60 * t
    if go: w = a * 62; p["feet"] = ((11, 10 * math.cos(w), max(0, 10 * math.sin(w)), 0), (11, -10 * math.cos(w), max(0, -10 * math.sin(w)), 0)); p["roll"] = 7 * math.sin(a * 31); p["aim"] += 9 * math.sin(a * 44)
    return bump(p, t, .90, 4)
CL = ((21, 24, 110), (24, 30, 106))
def ghoul_silly(t):
    """The rest of him is dead. The arm is from somebody else, and has plans."""
    p = film(t, (0, "s", alive("ghoul", CL)), (.08, "h", dict(up=-8., lean=-6., jaw=1.3, wrist=((32, 12, 140), (34, 12, 140)))), (.26, "f", dict(LIES, up=-4., wrist=((30, 2, 120), (36, 2, 124)), feet=LAID, nod=0., jaw=.6, tip=0., look=0.)), (.36, "s", dict(tip=10.)), (.44, "s", dict(wrist=((30, 2, 120), (26, 42, 138)))), (.50, "s", dict(wrist=((30, 2, 120), (26, 43, 138)))), (.58, "s", dict(wrist=((30, 2, 120), (9, 20, 158)))), (.70, "s", dict(wrist=((30, 2, 120), (9, 20, 158)))), (.76, "s", dict(wrist=((30, 2, 120), (24, 44, 140)))), (.90, "s", dict(wrist=((30, 2, 120), (24, 44, 140)))), (1, "f", dict(wrist=((30, 2, 120), (38, 2, 128)))))
    x, y, z = p["wrist"][1]
    if .58 < t < .70: y -= 4 * max(0, math.sin((t - .58) * 2 * math.pi / .04)); p["nod"] += 5 * max(0, math.sin((t - .58) * 2 * math.pi / .04))       # It pats his cheek
    if .76 < t < .90: x += 9 * math.sin((t - .76) * 2 * math.pi / .05)                                # And waves to you
    p["wrist"] = (p["wrist"][0], (x, y, z)); return bump(p, t, .26)
def ghoul_scary(t):
    """On his face; and then he comes on, faster than he ran."""
    p = film(t, (0, "s", alive("ghoul", CL)), (.07, "h", dict(up=-14., lean=10., jaw=1.3, nod=-20.)), (.18, "f", dict(PRONE, feet=FRONT["feet"], wrist=((26, 10, 138), (30, 10, 140)), nod=0., look=30., jaw=.3)), (.34, "s", dict(look=34.)), (.38, "h", dict(look=0., nod=-44., jaw=1.6)), (.72, "s", dict(nod=-46.)), (.80, "s", dict(wrist=((20, 12, 176), (22, 14, 180)))), (.90, "s", dict(nod=-20., jaw=1.)), (1, "f", dict(nod=0., tip=22., jaw=.5, look=20.)))
    if .38 < t < .74:
        a = (t - .38) * 2 * math.pi / .12; s = math.sin(a); p["slide"] += 74 * (t - .38) / .36; p["twist"] = 18 * s; p["roll"] = 8 * s; p["wrist"] = ((24, 10 + 3 * abs(s), 154 + 24 * s), (26, 10 + 3 * abs(s), 154 - 24 * s)); p["tip"] = -12 * s; p["bounce"] += 3 * abs(s)
        f = p["feet"]; p["feet"] = ((16, -2, 14 + 14 * s, 50), (16, 2, 14 - 14 * s, 54))
    elif t >= .74: p["slide"] += 74
    return bump(p, t, .18, 4)
def ghoul_gone(t):
    """He hardly used it. He goes on, round and round, and no longer knows after whom."""
    w = (t - .1) * 2 * math.pi / .16; a, s = math.cos(w), math.sin(w); k = min(1, max(0, (t - .08) / .06)) * (t < .74)
    p = film(t, (0, "s", alive("ghoul", CL, only="body")), (.07, "h", dict(up=-10., lean=10.)), (.14, "s", dict(up=-22., lean=46., spin=0.)), (.74, "s", dict(spin=560.)), (.80, "s", dict(up=-26., lean=40., spin=575.)), (.92, "f", dict(PRONE, feet=FRONT["feet"], wrist=((28, 8, 140), (34, 8, 150)))), (1, "s", dict(roll=0.)))
    if k: p.update(up=-22 + 5 * math.sin(2 * w), roll=8 * s, twist=15 * a, hips=-14 * a, wrist=((21 + 3 * s, 23 + 17 * a, 108 + 6 * s), (24 - 3 * s, 27 - 15 * a, 104 - 8 * s)), feet=((11, -22 * a, max(0, 15 * s), 32 * max(0, s) * -a), (11, 22 * a, max(0, -15 * s), 32 * max(0, -s) * a)))
    return bump(p, t, .92, 4)
HUG = ((13, 24, 110), (13, 25, 121))
def bystander_silly(t):
    """At last a quiet place, and something soft for his head. He has enough of it for years."""
    p = film(t, (0, "s", alive("bystander", HUG)), (.08, "h", dict(lean=-10., jaw=1.2)), (.20, "s", dict(lean=4., look=-40., nod=6., jaw=.3, twist=0., hips=0., roll=0.)), (.30, "s", dict(look=40.)), (.38, "s", dict(look=0., nod=10.)), (.50, "s", dict(up=-44., feet=KNEEL, lean=10.)), (.62, "s", dict(up=-68., feet=((10, 82, 2, -66), (9, 84, 2, -70)), lean=6., nod=4.)), (.70, "s", dict(pack=(0, -15, 166), wrist=((16, -6, 162), (16, -6, 166)), lean=-6.)), (.84, "s", dict(lean=-80., wrist=((16, -6, 162), (16, -6, 166)), nod=18., jaw=.2)), (.92, "s", dict(wrist=((8, 15, 112), (8, 16, 116)), jaw=.1)), (1, "s", dict(jaw=.7, tip=8.)))
    return p
def bystander_scary(t):
    """He holds out a hand. To you; there is nobody else."""
    sh = math.sin(t * 160) * (.3 < t < .78)
    p = film(t, (0, "s", alive("bystander", HUG)), (.08, "h", dict(lean=-10., jaw=1.3)), (.22, "f", dict(up=-42., feet=KNEEL, lean=12., twist=0., hips=0., look=0., roll=0., nod=-8.)), (.36, "s", dict(wrist=(HUG[0], (30, 36, 184)), nod=-26., jaw=.9)), (.52, "s", dict(wrist=(HUG[0], (28, 38, 192)), lean=18., jaw=.5)), (.60, "s", dict(jaw=1.1)), (.76, "s", dict(lean=26., wrist=(HUG[0], (27, 40, 172)), nod=-14., jaw=.4)), (.90, "f", dict(PRONE, feet=FRONT["feet"], wrist=((14, 14, 120), (16, 12, 186)), pack=(4, 15, 126), nod=-6., tip=14.)), (1, "s", dict(look=44., nod=0., jaw=.2)))
    p["wrist"] = (p["wrist"][0], tuple(v + .9 * sh for v in p["wrist"][1])); p["tip"] += 1.5 * sh; return bump(p, t, .90, 3)
def bystander_gone(t):
    """Something is missing up there. He has just the thing."""
    p = film(t, (0, "s", alive("bystander", HUG, only="body")), (.08, "h", dict(lean=-9.)), (.18, "s", dict(lean=0., twist=0., hips=0., roll=0., up=0., feet=ATT)), (.26, "s", dict(wrist=(HUG[0], (8, 4, 160)))), (.34, "s", dict(wrist=(HUG[0], (6, 4, 158)))), (.40, "s", dict(wrist=HUG)), (.54, "s", dict(pack=(0, 4, 172), wrist=((13, 7, 164), (13, 7, 168)))), (.62, "s", dict(pack=(0, 1, 169), wrist=((13, 4, 161), (13, 4, 165)))), (.70, "s", dict(wrist=REST2)), (.76, "s", dict(twist=18.)), (.82, "s", dict(twist=-14.)), (.86, "s", dict(twist=0.)), (.96, "f", dict(LIES, wrist=REST2, feet=LAID)), (1, "s", dict(roll=0.)))
    if .26 < t < .35: x, y, z = p["wrist"][1]; p["wrist"] = (p["wrist"][0], (x + 4 * math.sin(t * 170), y, z))
    return bump(p, t, .96, 4)
AIR = ((22, 9, 172), (22, 9, 172))
def bystander2_silly(t):
    """She faints, looks whether anyone will catch her, goes back a step, and faints there."""
    brow = ((8, 14, 168), (26, -4, 118))
    p = film(t, (0, "s", alive("bystander2", AIR)), (.08, "h", dict(lean=-9., jaw=1.2)), (.20, "s", dict(wrist=brow, lean=-12., nod=-16., twist=0., hips=0., look=0., roll=0., jaw=.4, up=1., feet=((8, 0, 0, 0), (8, 6, 0, 0)))), (.32, "s", dict(fall=7., lean=-15.)), (.38, "h", dict(fall=0., lean=0., nod=4., look=-60., jaw=.1, wrist=((12, 14, 140), (22, 4, 104)))), (.48, "s", dict(look=-64.)), (.54, "s", dict(look=40.)), (.62, "s", dict(look=0., nod=0.)), (.70, "s", dict(wrist=brow, lean=-12., nod=-16., jaw=.5)), (.84, "f", dict(LIES, wrist=((8, 13, 168), (34, 2, 120)), feet=LAID, nod=0.)), (1, "s", dict(tip=14., jaw=.2)))
    if .54 < t < .66: p = legs_go(p, t, .54, .66, 2, 8, 6, (8, 8))
    return bump(p, t, .84, 4)
def bystander2_scary(t):
    """She sits down, takes hold of her knees, and rocks; slower; and not any more."""
    knees = ((11, 34, 1, 0), (10, 35, 1, 0)); arms_ = ((6, 33, 112), (6, 34, 116)); r = math.sin(2 * math.pi * (1 - (1 - min(1, max(0, (t - .34) / .48))) ** 1.8) * 3.6) * (1 - min(1, max(0, (t - .34) / .48))) * (t > .34)
    p = film(t, (0, "s", alive("bystander2", AIR)), (.08, "h", dict(lean=-9., jaw=1.3)), (.18, "s", dict(wrist=((8, 15, 122), (8, 15, 118)), nod=20., lean=8., twist=0., hips=0., roll=0., look=0.)), (.32, "f", dict(up=-68., feet=knees, lean=16., wrist=arms_, nod=16., jaw=.4)), (.50, "s", dict(nod=-10., jaw=.7)), (.72, "s", dict(nod=-4., jaw=.3)), (.84, "s", dict(nod=22., lean=24., jaw=.2)), (1, "s", dict(nod=34., tip=14., lean=28.)))
    p["lean"] += 11 * r; p["nod"] -= 4 * r; return p
def bystander2_gone(t):
    """And what can I get you? She writes it down, thanks you, and goes to tell the kitchen."""
    p = film(t, (0, "s", alive("bystander2", AIR, only="body")), (.08, "h", dict(lean=-9.)), (.20, "s", dict(lean=0., twist=0., hips=0., roll=0., up=1., feet=((8, 0, 0, 0), (8, 5, 0, 0)), wrist=((21, 3, 99), (21, 3, 99)))), (.28, "s", dict(wrist=((4, 22, 128), (6, 21, 122)), lean=5.)), (.54, "s", dict(wrist=((4, 22, 128), (6, 21, 122)), roll=4.)), (.60, "s", dict(wrist=((23, 5, 101), (23, 5, 101)), lean=12., up=-9., feet=((8, -12, 0, 20), (8, 9, 0, 0)))), (.68, "s", dict(lean=0., up=1., roll=0., feet=((8, 0, 0, 0), (8, 5, 0, 0)))), (.78, "s", dict(spin=160.)), (.92, "f", dict(PRONE, feet=FRONT["feet"], wrist=((23, 8, 120), (27, 10, 152)))), (1, "s", dict(roll=0.)))
    if .30 < t < .54: a, b = p["wrist"]; p["wrist"] = ((a[0] + 2.6 * math.sin(t * 190) - 5 * ((t * 11) % 1 - .5), a[1] + 1.2, a[2] + 1.5 * math.sin(t * 260)), b); p["twist"] = 5 * math.sin(t * 22)
    return bump(p, t, .92, 4)
NAMES = ("soldier", "soldier2", "scrapper", "burner", "ghoul", "bystander", "bystander2")
DEATHS = {n: (globals()[n + "_silly"], globals()[n + "_scary"]) for n in NAMES}; GONE = {n: globals()[n + "_gone"] for n in NAMES}
