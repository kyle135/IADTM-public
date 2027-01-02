"""How each of them dies: one silly way, which comes seldom, and one to be afraid of. Each is a few poses and the times at which they are reached; what a pose doesn't name stays as it was."""
import math
from charon_moves import ease
def lerp(a, b, k): return tuple(lerp(u, v, k) for u, v in zip(a, b)) if isinstance(a, tuple) else a + (b - a) * k
def film(t, *poses):
    """(time, how it gets there, pose): "s" softly, "f" falling, faster and faster, "h" hard and at once."""
    now = dict(poses[0][2])
    for (a, _, _), (b, how, p) in zip(poses, poses[1:]):
        k = 1 if t >= b else max(0, (t - a) / (b - a)); k = {"s": ease(k), "f": k * k, "h": 1 - (1 - k) ** 3}[how]
        for n, v in p.items(): now[n] = lerp(now.get(n, 0 if not isinstance(v, tuple) else v), v, k) if not isinstance(v, str) else v
        if t < b: break
    return now
F0 = ((9, -7, 0, 0), (8, 8, 0, 0)); KNEEL = ((9, -40, 3, 78), (9, -38, 3, 78)); SIT = ((13, 46, 2, -24), (12, 50, 2, -30)); FLAT = ((10, -2, 0, 30), (9, 2, 0, 34))
def base(arm, at, aim=0., turnto=0.): return dict(arm=arm, at=at, aim=aim, turnto=turnto, loose=1, up=-4., side=0., lean=8., roll=3., twist=4., hips=-5., tip=12., nod=5., look=0., jaw=.4, press=0., hair=(0., 0.), fall=0., slide=0., bounce=0., spin=0., wrist=((21, 20, 108), (21, 22, 112)), feet=F0)
def wob(t, a, n, f): return 0 if t < a else math.exp(-(t - a) * f) * math.sin((t - a) * n)
AHEAD = ((12, 63, 2, -66), (11, 65, 2, -70)); LAID = ((8, 0, 2, -12), (7, 1, 2, -14)); DOWN = dict(fall=88., slide=66., bounce=-7., up=0., lean=0., roll=0., twist=0., hips=0.)
START = dict(only="body", stay=1.); UP = ((12, 10, 158), (12, 10, 158)); LOW = ((21, 4, 101), (21, 4, 101)); BACK = dict(fall=88., slide=66., bounce=-7., up=0., lean=0., roll=0., twist=0., hips=0., wrist=((34, 2, 126), (30, 2, 112)), feet=LAID); FRONT = dict(fall=-88., slide=-52., bounce=28., up=-3., lean=0., roll=0., twist=0., hips=0., feet=((9, -2, 0, 50), (11, 2, 0, 54)), wrist=((25, 10, 142), (23, 10, 156)))
def matron_silly(t):
    """She sits down hard, wonders where her syringe is, looks up, and finds it."""
    p = film(t, (0, "s", base("big", (13, 14, 101), -10.)), (.07, "h", dict(lean=-14., jaw=1., wrist=((34, 14, 138), (34, 14, 140)), at=(14, 20, 150), aim=60., nod=-10.)), (.20, "f", dict(up=-70., lean=4., feet=SIT, wrist=((27, 4, 92), (27, 4, 92)), at=(8, 10, 300), aim=420., nod=10., hair=(0., -5.))),
             (.30, "s", dict(look=42., tip=4., jaw=.3, nod=2., hair=(0., 0.))), (.40, "s", dict(look=-42.)), (.47, "s", dict(look=0., tip=0.)), (.55, "s", dict(nod=-34., jaw=.9, at=(0, 2, 330), aim=630.)), (.62, "f", dict(at=(0, 2, 146))), (.64, "h", dict(nod=12., at=(0, 5, 138), jaw=.1, tip=0., wrist=((34, 10, 112), (34, 10, 112)), press=0.)),
             (.74, "s", dict(press=1., tip=9., jaw=.8)), (.86, "f", dict(lean=-82., at=(0, -124, 22), aim=724., wrist=((36, 0, 134), (36, 0, 134)), tip=0., nod=0., bounce=3.)), (1, "s", dict(tip=14., feet=((17, 47, 1, -14), (16, 50, 1, -18)))))
    p["up"] += 7 * abs(wob(t, .20, 40, 16)); p["nod"] += 14 * wob(t, .64, 60, 22); p["tip"] += 9 * wob(t, .64, 46, 16); return p
def matron_scary(t):
    """Down on her face; and then the arms begin to pull."""
    lie = dict(fall=-88., slide=-58., bounce=29., up=-2., lean=0., feet=((9, -2, 0, 50), (9, 2, 0, 54)), roll=0., twist=0., hips=0.)
    p = film(t, (0, "s", base("big", (13, 14, 101), -10.)), (.08, "h", dict(lean=26., jaw=1., up=-10., wrist=((10, 16, 108), (10, 16, 110)), at=(20, 24, 90), aim=-30.)), (.20, "f", dict(up=-42., feet=KNEEL, lean=20., at=(34, 20, 30), aim=-5., turnto=60.)), (.31, "f", dict(lie, wrist=((24, 8, 150), (26, 8, 146)), nod=-8., at=(40, 25, 70), aim=-90., turnto=0.)),
             (.44, "s", dict(nod=-44., look=10., jaw=.5)), (.53, "h", dict(wrist=((12, 9, 184), (26, 8, 136)), twist=12., tip=-10.)), (.63, "s", dict(slide=-40., wrist=((15, 8, 158), (22, 8, 150)), twist=-4., jaw=1.)), (.70, "h", dict(wrist=((18, 8, 146), (11, 9, 184)), twist=-12., tip=12.)), (.81, "s", dict(slide=-22., wrist=((22, 8, 136), (15, 8, 156)), twist=0.)), (.86, "f", dict(nod=0., look=34., tip=20., jaw=.7)), (1, "s", dict(wrist=((22, 8, 138), (17, 8, 160)))))
    return p
def long_silly(t):
    """The stand stays where it is; she goes down it, round and round."""
    k = ease((t - .12) / .58); g = max(0, k); a = math.radians(0); H = 62 - 2 * 0
    p = film(t, (0, "s", base("stand", (14, 12, 97), -7., 7.)), (.12, "h", dict(at=(4, 19, 46), aim=90., turnto=0., lean=6., jaw=1., wrist=((-3, 18, 138), (4, 18, 124)), nod=-12., feet=((9, 0, 0, 0), (9, 4, 0, 0)))), (.70, "s", dict(up=-71., spin=1080., lean=12., wrist=((-3, 17, 160), (4, 17, 148)), feet=((24, 34, 1, -10), (24, 30, 1, -10)), hair=(7., -3.), jaw=.5, at=(4, 23, 46))), (.80, "s", dict(tip=24., hair=(0., 0.), look=-14., wrist=((-3, 17, 166), (4, 17, 130)))),
             (.90, "f", dict(wrist=((22, 12, 104), (20, 16, 98)), lean=30., tip=34., nod=18., jaw=.2)), (1, "s", dict(tip=38.)))
    p["tip"] += 6 * math.sin(t * 50) * (.12 < t < .70); return p
def long_scary(t):
    """Her back gives way, not her legs. She stands like that, her head upside down, and looks."""
    p = film(t, (0, "s", base("stand", (14, 12, 97), -7., 7.)), (.07, "h", dict(lean=-18., jaw=1., wrist=((30, 10, 150), (32, 10, 150)), at=(24, 20, 90), aim=-30.)), (.20, "f", dict(lean=-104., up=-16., feet=((15, 2, 0, 0), (15, 12, 0, 0)), wrist=((24, -20, 176), (24, -20, 176)), at=(40, 30, 16), aim=0., turnto=64., hair=(0., -4.), nod=-14.)), (.34, "s", dict(tip=-26., jaw=.6)), (.42, "h", dict(tip=30., look=8., wrist=((26, -22, 172), (20, -10, 180)))), (.50, "h", dict(tip=-34., look=-8., jaw=1.)),
             (.62, "s", dict(tip=0., nod=-30., feet=((15, 8, 0, 0), (15, 16, 0, 0)))), (.74, "f", dict(up=-70., lean=-90., feet=((22, 20, 0, 0), (23, 26, 0, 0)), wrist=((38, 2, 150), (36, 0, 160)), nod=0., jaw=.5)), (1, "s", dict(look=40., tip=10., feet=((27, 30, 0, 0), (17, 36, 0, -6)))))
    p["up"] += 1.2 * math.sin(t * 90) * (.2 < t < .62); return p
def young_silly(t):
    """Round and round, slower and slower, a moment upright, and down like a plank. One foot isn't dead yet."""
    sp = 1440 * (1 - (1 - min(1, t / .46)) ** 2); out = math.sin(math.pi * min(1, t / .46)) ** .6
    p = film(t, (0, "s", base("scissors", (19, 19, 100), 6., 6.)), (.05, "h", dict(jaw=1., lean=0., up=0., at=(40, 30, 140), aim=40., wrist=((43, 0, 134), (43, 0, 134)))), (.30, "s", dict(at=(120, 60, 200), aim=900., hair=(10., 0.))), (.46, "s", dict(wrist=((20, 4, 101), (20, 4, 101)), at=(190, 60, 2), aim=900., hair=(0., 0.), feet=((7, 0, 0, 0), (7, 0, 0, 0)), roll=0., twist=0., hips=0., tip=0., nod=0., lean=0.)), (.53, "s", dict(tip=8., fall=3.)),
             (.66, "f", dict(fall=-89., slide=-62., bounce=27., tip=0., nod=4., feet=((7, -2, 0, 50), (7, -2, 0, 50)))), (1, "s", dict(look=10.)))
    p["spin"] = -sp; p["bounce"] += 5 * abs(wob(t, .66, 34, 12)); kick_ = math.sin(math.pi * min(1, max(0, (t - .74) / .07))) + .8 * math.sin(math.pi * min(1, max(0, (t - .84) / .06)))
    p["feet"] = (p["feet"][0], (p["feet"][1][0], p["feet"][1][1] - 30 * kick_, 26 * kick_, p["feet"][1][3] + 20 * kick_)); return p
def young_scary(t):
    """On her knees, her head on her chest, and still. Then not."""
    p = film(t, (0, "s", base("scissors", (19, 19, 100), 6., 6.)), (.08, "h", dict(lean=-12., jaw=1., wrist=((30, 12, 130), (30, 12, 130)), at=(26, 24, 80), aim=-20.)), (.20, "f", dict(up=-42., feet=KNEEL, lean=10., wrist=((19, 2, 98), (19, 2, 98)), at=(34, 26, 2), aim=0., turnto=50., nod=14.)), (.30, "s", dict(lean=30., nod=34., tip=16., jaw=.2)), (.52, "s", dict(lean=32.)), (.56, "h", dict(lean=2., up=-36., nod=-22., tip=-14., jaw=1.3, wrist=((12, 42, 136), (13, 43, 132)), hair=(0., 8.))), (.68, "s", dict(tip=14., wrist=((16, 43, 128), (10, 42, 140)))),
             (.80, "f", dict(fall=-88., slide=-44., bounce=27., up=-6., lean=4., feet=((9, -2, 0, 50), (11, 2, 0, 54)), nod=0., tip=24., wrist=((22, 20, 150), (24, 22, 146)), jaw=.5)), (1, "s", dict(tip=28., jaw=.3)))
    p["look"] = p.get("look", 0) + (5 * math.sin(t * 120) if .56 < t < .74 else 0); return p
def orderly_silly(t):
    """It flies up, turns over, and comes down in his mouth. He is as surprised as anyone; then it holds him up."""
    hang = ((19, 34, 117), (19, 34, 117)); toes = ((9, 0, 0, 52), (9, 2, 0, 52))
    p = film(t, (0, "s", base("thermo", (12, 12, 108), 34., 16.)), (.07, "h", dict(lean=-10., jaw=1., nod=-8., wrist=((36, 14, 140), (36, 14, 140)), at=(10, 36, 190), aim=130., turnto=8.)), (.20, "s", dict(at=(0, 44, 268), aim=300., turnto=0., nod=-30., tip=0., wrist=((26, 8, 104), (26, 8, 104)))), (.32, "f", dict(inmouth=1., aim=360., nod=0., jaw=.9, lean=0., roll=0., twist=0., hips=0.)),
             (.34, "h", dict(wrist=((40, 4, 128), (40, 4, 128)), lean=-7., feet=((9, 0, 0, 0), (9, 0, 0, 0)))), (.46, "s", dict(lean=0., wrist=((21, 2, 100), (21, 2, 100)))), (.60, "s", dict(fall=-5., wrist=((21, 2, 100), (21, 2, 100)))), (.75, "f", dict(fall=-60., slide=-44., bounce=12., up=0., feet=toes, wrist=((30, 30, 140), (30, 30, 140)))), (.86, "s", dict(wrist=hang)), (1, "s", dict(wrist=hang)))
    p["at"] = tuple(a + b for a, b in zip(p["at"], (0, 0, 5 * wob(t, .32, 70, 14)))); p["aim"] += 6 * wob(t, .32, 70, 14); p["fall"] += 4 * abs(wob(t, .75, 40, 13)); sw = 7 * math.sin((t - .75) * 30) * math.exp(-(t - .75) * 9) * (t > .75); p["wrist"] = tuple((x, y + sw, z) for x, y, z in p["wrist"]); return p
def orderly_scary(t):
    """The neck goes first. What is below it hasn't heard yet, and keeps walking."""
    w = 2 * math.pi * (t - .22) / .17; go = 1 if .22 < t < .66 else 0
    p = film(t, (0, "s", base("thermo", (12, 12, 108), 34., 16.)), (.06, "h", dict(nod=-40., jaw=1.2, lean=-6., at=(26, 30, 70), aim=0.)), (.13, "f", dict(nod=-98., tip=24., at=(40, 30, 3), turnto=70., wrist=((24, 14, 104), (25, 14, 106)))), (.22, "s", dict(lean=10., up=-7.)), (.66, "s", dict(wrist=((16, 38, 120), (17, 40, 128)), tip=-18., lean=14.)), (.76, "f", dict(up=-42., feet=KNEEL, lean=4.)), (.84, "s", dict(tip=10.)),
             (.95, "f", dict(at=(40, 26, 80), aim=-90., turnto=10., fall=-88., slide=-50., bounce=30., up=-4., lean=0., nod=-20., look=60., tip=0., feet=((9, -2, 0, 50), (11, 2, 0, 54)), wrist=((26, 10, 140), (24, 10, 156)))), (1, "s", dict(look=64.)))
    if go: a = math.sin(w); p["feet"] = ((9, -20 * math.cos(w), max(0, 13 * a), 14 * max(0, a)), (8, 20 * math.cos(w), max(0, -13 * a), 14 * max(0, -a))); p["up"] += 2 * math.cos(2 * w); p["tip"] += 15 * math.sin(w - .8); p["nod"] += 7 * math.sin(2 * w - 1); p["roll"] = 7 * a
    return p
def doctor_silly(t):
    """She takes her own pulse, finds none, and does what has to be done."""
    shake = 20 * math.sin((t - .40) * 75) * (.40 < t < .57)
    p = film(t, (0, "s", base("gun", (18, 24, 112), 10., 4.)), (.06, "h", dict(lean=-8., jaw=.9, at=(36, 30, 90), aim=60.)), (.14, "f", dict(at=(44, 30, 4), aim=0., lay=90., turnto=60.)), (.20, "s", dict(lean=6., wrist=((3, 26, 124), (9, 25, 121)), nod=16., tip=-8., jaw=.1, roll=0.)), (.40, "s", dict(tip=6.)), (.57, "s", dict(tip=0., nod=6., jaw=.3)),
             (.68, "s", dict(up=-68., feet=AHEAD, lean=2., wrist=((24, -14, 96), (24, -14, 96)), nod=4., hips=0., twist=0.)), (.80, "s", dict(lean=-86., wrist=((24, 4, 110), (24, 4, 110)), nod=6.)), (.92, "s", dict(wrist=((3, 15, 124), (4, 17, 120)), nod=2., feet=((8, 65, 2, -64), (8, 65, 2, -64)), jaw=0.)), (1, "s", dict(nod=0.)))
    p["look"] += shake; return p
def doctor_scary(t):
    """Something in her still pulls, and it pulls the wrong way."""
    j = (math.sin(t * 210) + math.sin(t * 133)) * 2.2 * (.24 < t < .74)
    p = film(t, (0, "s", base("gun", (18, 24, 112), 10., 4.)), (.07, "h", dict(lean=18., wrist=((8, 14, 112), (8, 15, 116)), jaw=.8, at=(36, 30, 80), aim=40.)), (.18, "f", dict(up=-42., feet=((12, -40, 3, 78), (12, -38, 3, 78)), at=(46, 34, 4), aim=0., lay=90., turnto=70.)), (.30, "s", dict(lean=-26., nod=-24., wrist=((30, -6, 120), (30, -6, 122)), jaw=1.)), (.52, "s", dict(lean=-58., nod=-40., jaw=1.5, wrist=((36, -8, 132), (36, -8, 136)))), (.74, "s", dict(lean=-96., nod=-52., jaw=1.7, wrist=((30, -14, 160), (30, -14, 164)))),
             (.80, "h", dict(nod=-10., jaw=.9, lean=-100.)), (.92, "f", dict(wrist=((38, 2, 146), (36, 0, 156)), look=36., tip=12., up=-46.)), (1, "s", dict(look=42.)))
    p["lean"] += j; p["tip"] += 2 * j; p["look"] += 1.6 * j; p["wrist"] = tuple((x_, y_ + j * s_, z_ + 1.5 * j) for (x_, y_, z_), s_ in zip(p["wrist"], (1, -1))); return p
CANE = dict(arm="hammer", at=(11, 31, 53), aim=-69., turnto=0.)
def old_silly(t):
    """He tests his own reflex. It's excellent."""
    a, b_ = (.34, .60); leg = film(t, (0, "s", dict(f=(8., 8., 0., 0.))), (a, "s", dict(f=(8., 8., 0., 0.))), (a + .05, "h", dict(f=(8., 52., 44., -50.))), (a + .13, "s", dict(f=(8., 8., 0., 0.))), (b_, "s", dict(f=(8., 8., 0., 0.))), (b_ + .05, "h", dict(f=(8., 44., 108., -80.))))["f"]
    hit = dict(at=(9, 46, 52), aim=-118., lean=14., wrist=(0, 0, 0)); rest = dict(at=(13, 34, 76), aim=-14., lean=-2.)
    p = film(t, (0, "s", dict(base("hammer", (11, 31, 53), -69.), loose=0, free=0)), (.08, "h", dict(lean=-8., jaw=1.)), (.24, "s", dict(at=(11, 32, 74), aim=-22., lean=2., jaw=.3, nod=10.)), (a, "h", dict(at=(9, 42, 74), aim=-76., lean=8.)), (a + .06, "h", dict(jaw=1., nod=4., lean=-4., at=(13, 32, 78), aim=-20.)), (.50, "s", dict(nod=14., jaw=.5)), (b_, "h", dict(at=(9, 42, 74), aim=-76., lean=8., jaw=.8)), (b_ + .06, "h", dict(lean=-10., jaw=1.6, nod=-10., at=(24, 34, 120), aim=30.)),
             (.80, "f", dict(DOWN, stoop=.5, at=(46, 30, 4), aim=0., lay=90., turnto=35., nod=6., jaw=.5)), (1, "s", dict(look=0.)))
    if t > b_ + .06: p["loose"] = 1; p["stay"] = 1; k = min(1, (t - b_ - .06) / .14); up_ = ((24, 8, 150), (24, 12, 156)); dn = ((28, 2, 112), (24, 2, 108)); p["wrist"] = lerp(up_, dn, k * k); again = math.sin(math.pi * min(1, max(0, (t - .89) / .09))); leg = lerp(leg, (8., 0., 2., -12.), k * k); leg = lerp(leg, (8., 50., 46., -50.), again); p["feet"] = ((8, 0, 2 * k, -12 * k), leg)
    else: p["feet"] = ((9, -7, 0, 0), leg)
    p["bounce"] += 6 * abs(wob(t, .80, 38, 15)); return p
def old_scary(t):
    """For forty years he couldn't stand up straight. Now he can. Then his head turns, and goes on turning."""
    c = lambda a: wob(t, a, 90, 26)
    p = film(t, (0, "s", dict(base("hammer", (11, 31, 53), -69.), stay=1.)), (.07, "h", dict(stoop=1.25, jaw=.9, wrist=((22, 12, 110), (22, 12, 110)), at=(28, 40, 40), aim=-40.)), (.16, "f", dict(at=(42, 42, 4), aim=0., lay=90., turnto=35., wrist=((20, 8, 100), (20, 8, 100)), up=-6.)), (.24, "s", dict(jaw=.3)), (.26, "h", dict(stoop=.6)), (.34, "s", dict(stoop=.62)), (.36, "h", dict(stoop=.12, up=-2.)), (.43, "s", dict(stoop=.14)), (.45, "h", dict(stoop=-.28, up=1., lean=0., wrist=((20, 1, 98), (20, 1, 98)), nod=0., tip=0., roll=0., hips=0., twist=0., feet=((7, 0, 0, 0), (7, 0, 0, 0)))),
             (.54, "s", dict(jaw=1.1, nod=8.)), (.62, "s", dict(look=80.)), (.67, "s", dict(look=84.)), (.70, "h", dict(look=130., tip=10.)), (.75, "s", dict(look=132.)), (.78, "h", dict(look=178., tip=0., jaw=1.4)), (.84, "s", dict(fall=-4.)), (.95, "f", dict(FRONT, stoop=0., jaw=.8, nod=0., wrist=((22, 2, 102), (22, 2, 102)), feet=((7, -2, 0, 50), (7, -2, 0, 50)))), (1, "s", dict(jaw=.3)))
    for a in (.26, .36, .45, .70, .78): p["tip"] += 9 * c(a); p["wrist"] = tuple((x, y, z + 5 * c(a)) for x, y, z in p["wrist"])
    p["bounce"] += 4 * abs(wob(t, .95, 50, 20)); return p
# Without a head: the weapon that swells heads leaves the rest of them standing, and the rest doesn't know yet.
def matron_gone(t):
    """Her hands go up to hold her head, and meet."""
    p = film(t, (0, "s", dict(base("big", (13, 14, 101), -10.), **START)), (.08, "h", dict(lean=-8., wrist=((34, 12, 130), (34, 12, 130)), at=(36, 24, 60), aim=-60.)), (.18, "f", dict(at=(44, 22, 5), aim=0., turnto=70.)), (.30, "s", dict(lean=0., wrist=((19, 6, 164), (19, 6, 164)))), (.35, "h", dict(wrist=((3, 7, 164), (3, 7, 164)))), (.45, "s", dict(wrist=((17, 6, 172), (17, 6, 172)))), (.50, "h", dict(wrist=((3, 7, 174), (3, 7, 174)))), (.62, "s", dict(wrist=((5, 9, 155), (4, 8, 156)), lean=4.)), (.72, "s", dict(wrist=LOW)), (.80, "f", dict(up=-70., feet=SIT, lean=6.)), (.86, "s", dict(lean=0.)), (1, "f", dict(lean=-84., wrist=((34, 4, 130), (34, 4, 120)))))
    p["up"] += 6 * abs(wob(t, .80, 40, 16)); return p
def long_gone(t):
    """She goes on, her hands in front of her, as one does in the dark."""
    w = 2 * math.pi * (t - .14) / .2; go = .14 < t < .68
    p = film(t, (0, "s", dict(base("stand", (14, 12, 97), -7., 7.), **START)), (.07, "h", dict(lean=-10., wrist=((30, 10, 140), (30, 10, 140)), at=(40, 24, 60), aim=-20.)), (.16, "f", dict(at=(46, 34, 4), aim=0., turnto=20., lean=8., wrist=((15, 40, 134), (15, 40, 134)))), (.68, "s", dict(lean=12.)), (.80, "f", dict(up=-42., feet=KNEEL, wrist=((20, 24, 120), (20, 24, 120)))), (.94, "f", FRONT), (1, "s", dict(roll=0.)))
    if go: a = math.sin(w); p["feet"] = ((9, -20 * math.cos(w), max(0, 11 * a), 14 * max(0, a)), (8, 20 * math.cos(w), max(0, -11 * a), 14 * max(0, -a))); p["up"] += 2 * math.cos(2 * w); p["roll"] = 6 * a; p["wrist"] = ((15 + 7 * a, 40, 134 + 5 * math.cos(w)), (15 - 7 * a, 40, 134 - 5 * math.cos(w)))
    return p
def young_gone(t):
    """One turn on her toes, and a bow, and she doesn't come up again."""
    p = film(t, (0, "s", dict(base("scissors", (19, 19, 100), 6., 6.), **START)), (.06, "h", dict(at=(36, 30, 130), aim=70., lean=-4., wrist=((40, 2, 134), (40, 2, 134)))), (.20, "f", dict(at=(60, 40, 3), aim=360., turnto=40.)), (.44, "s", dict(spin=-720., lean=0., up=0., feet=((6, 0, 0, 20), (6, 0, 0, 20)))), (.54, "s", dict(feet=((7, -10, 0, 16), (7, 6, 0, 0)), up=-5., wrist=((40, 6, 140), (36, 10, 146)))), (.72, "s", dict(lean=62., wrist=((42, -10, 130), (6, 22, 118)), up=-8.)), (.82, "s", dict(lean=70.)), (.92, "f", dict(up=-46., feet=KNEEL, lean=76., wrist=((30, 30, 150), (26, 30, 150)))), (1, "s", dict(up=-52., lean=86.)))
    return p
def orderly_gone(t):
    """He still wants his temperature. There is nowhere to put the thing."""
    jab = lambda y: dict(at=(3, y + 5, 162), wrist=((21, 6, 104), (6, y - 13, 154)))
    p = film(t, (0, "s", dict(base("thermo", (12, 12, 108), 34., 16.), **START)), (.06, "h", dict(lean=-8.)), (.20, "s", dict(jab(58), lean=0., aim=184., turnto=0., roll=0.)), (.27, "h", jab(46)), (.34, "s", jab(60)), (.41, "h", jab(44)), (.48, "s", jab(58)), (.60, "s", dict(at=(34, 24, 90), aim=268., wrist=((21, 6, 104), (27, 10, 106)))), (.68, "s", dict(wrist=((2, 8, 162), (27, 10, 106)))), (.74, "s", dict(wrist=((6, 7, 168), (27, 10, 106)))), (.78, "s", dict(wrist=((21, 4, 101), (24, 6, 104)))), (.92, "f", dict(BACK, at=(46, 30, 4), aim=360., turnto=40.)), (1, "s", dict(roll=0.)))
    p["bounce"] += 6 * abs(wob(t, .92, 40, 16)); return p
def doctor_gone(t):
    """A pulse at the neck. She is a long time over it."""
    p = film(t, (0, "s", dict(base("gun", (18, 24, 112), 10., 4.), **START)), (.07, "h", dict(lean=-9., at=(36, 30, 90), aim=60., wrist=((32, 10, 130), (32, 10, 130)))), (.16, "f", dict(at=(44, 30, 4), aim=0., lay=90., turnto=60.)), (.28, "s", dict(lean=4., wrist=((21, 4, 102), (7, 8, 146)), roll=0.)), (.44, "s", dict(wrist=((21, 4, 102), (8, 8, 147)))), (.52, "s", dict(wrist=((21, 4, 102), (3, 9, 154)))), (.58, "s", dict(wrist=((21, 4, 102), (1, 8, 160)))), (.68, "s", dict(wrist=LOW, lean=0.)), (.80, "f", dict(up=-42., feet=KNEEL, lean=10.)), (.96, "f", FRONT), (1, "s", dict(roll=0.)))
    return p
def old_gone(t):
    """He puts his glasses straight."""
    p = film(t, (0, "s", dict(base("hammer", (11, 31, 53), -69.), **START)), (.07, "h", dict(lean=-9., at=(28, 40, 40), aim=-40., wrist=((32, 10, 130), (32, 10, 130)))), (.16, "f", dict(at=(42, 42, 4), aim=0., lay=90., turnto=35.)), (.28, "s", dict(stoop=.6, lean=2., wrist=((9, 12, 160), (9, 12, 160)), roll=0.)), (.36, "s", dict(wrist=((9, 12, 165), (9, 12, 165)))), (.44, "s", dict(wrist=((4, 4, 162), (9, 14, 160)))), (.54, "s", dict(wrist=((12, 2, 156), (4, 4, 166)))), (.64, "s", dict(wrist=((34, 14, 120), (34, 14, 120)), lean=-4.)), (.74, "s", dict(wrist=LOW, lean=0., feet=((7, 0, 0, 0), (7, 0, 0, 0)))), (.90, "f", BACK), (1, "s", dict(roll=0.)))
    p["bounce"] += 5 * abs(wob(t, .90, 40, 16)); return p
# The patients
CAST = lambda: dict(base("cast", None), at=None, wrist=((20, 15, 104), (23, 14, 101)))
def dropped(p, how="s", **k): return p
def cast_silly(t):
    """The plaster is heavier than he remembers. It goes round, and he goes with it, and it meets his own head."""
    p = film(t, (0, "s", CAST()), (.08, "h", dict(lean=-10., jaw=1., wrist=((30, 12, 128), (34, 10, 120)))), (.20, "s", dict(wrist=((22, 4, 104), (38, -6, 110)), twist=-26., lean=0., nod=4.)), (.44, "f", dict(spin=-360., wrist=((34, 4, 130), (38, 8, 150)), twist=10., jaw=.6)), (.50, "f", dict(wrist=((30, 6, 120), (5, 9, 181)), look=-10.)), (.53, "h", dict(nod=20., tip=-18., jaw=.1, twist=0.)), (.60, "s", dict(nod=0., tip=0., look=0., wrist=((22, 2, 102), (17, 12, 150)), jaw=.3)), (.68, "s", dict(tip=10., fall=4., wrist=((21, 2, 101), (22, 4, 101)), roll=0., hips=0., feet=((7, 0, 0, 0), (7, 0, 0, 0)))),
             (.82, "f", dict(DOWN, wrist=((26, 2, 108), (34, 2, 132)), jaw=.6, tip=0.)), (1, "s", dict(feet=LAID, tip=14.)))
    p["tip"] += 12 * wob(t, .53, 60, 14); p["bounce"] += 6 * abs(wob(t, .82, 38, 14)); return p
def cast_scary(t):
    """He sits down, pulls up his knees, and rocks, as he has done for years. Then he notices you."""
    rock = math.sin((t - .28) * 2 * math.pi * 9) * (.28 < t < .72) * min(1, (t - .28) * 12); up_ = ((9, 27, 0, 0), (9, 29, 0, 0))
    p = film(t, (0, "s", CAST()), (.08, "h", dict(lean=18., jaw=.9, wrist=((8, 15, 112), (16, 17, 112)))), (.22, "f", dict(up=-68., feet=up_, lean=18., wrist=((8, 34, 112), (12, 36, 108)), roll=0., hips=0., twist=0., tip=0.)), (.28, "s", dict(nod=18., jaw=.2, lean=20.)), (.72, "s", dict(lean=20.)), (.74, "h", dict(lean=12., nod=-8., jaw=.2)), (.84, "s", dict(tip=34., jaw=1.3)), (.96, "f", dict(lean=-84., feet=((16, 46, 1, -30), (14, 52, 1, -40)), wrist=((34, 2, 130), (30, 2, 120)), tip=20., nod=0., jaw=.8)), (1, "s", dict(jaw=.6)))
    p["lean"] += 13 * rock; p["nod"] += 3 * rock; return p
def pan_silly(t):
    """She looks into it, looks at you, and puts it on."""
    hold = ((20, 22, 120), (17, 22, 120))
    p = film(t, (0, "s", base("pan", (20, 20, 108), 10., -8.)), (.07, "h", dict(lean=-10., jaw=1., at=(20, 26, 126), aim=30., wrist=((30, 10, 130), (22, 14, 122)))), (.20, "s", dict(at=(4, 18, 118), aim=10., turnto=0., lean=4., nod=20., jaw=.2, wrist=((13, 26, 116), (13, 26, 116)), tip=0., roll=0.)), (.34, "s", dict(nod=18.)), (.40, "s", dict(nod=-6.)), (.46, "s", dict(nod=-4., hat=.49, wrist=((13, 14, 160), (13, 14, 160)))), (.52, "h", dict(hat=1., wrist=((11, 6, 172), (11, 6, 172)), nod=6.)), (.60, "s", dict(nod=0., wrist=((21, 3, 101), (21, 3, 101)), lean=0., feet=((7, 0, 0, 0), (7, 0, 0, 0)), hips=0., twist=0.)), (.66, "s", dict(wrist=((21, 3, 101), (11, 11, 166)))), (.72, "s", dict(fall=3.)),
             (.86, "f", dict(DOWN, wrist=((24, 2, 104), (22, 2, 104)), tip=0., jaw=.5)), (1, "s", dict(feet=LAID, tip=-10.)))
    p["tip"] += 14 * wob(t, .52, 80, 16) + 16 * wob(t, .86, 80, 14); p["bounce"] += 6 * abs(wob(t, .86, 38, 14)); return p
def pan_scary(t):
    """She hides her face. Then she doesn't."""
    face = ((4.5, 13, 161), (4.5, 13, 161))
    p = film(t, (0, "s", dict(base("pan", (20, 20, 108), 10., -8.), stay=1.)), (.08, "h", dict(lean=-9., jaw=.9, wrist=((28, 12, 128), (28, 12, 128)), at=(34, 30, 70), aim=-30.)), (.18, "f", dict(at=(44, 28, 4), aim=0., turnto=40., wrist=face, lean=10., nod=12., jaw=.1, look=0., tip=0.)), (.34, "f", dict(up=-42., feet=KNEEL, lean=16., roll=0., twist=0.)), (.58, "s", dict(lean=18.)), (.61, "h", dict(wrist=((17, 16, 166), (17, 16, 166)), lean=2., nod=-16., jaw=2.3, hair=(0., 5.))), (.80, "s", dict(tip=16., jaw=2.0)), (.94, "f", dict(FRONT, wrist=((18, 12, 160), (20, 10, 162)), jaw=1., tip=20., nod=0.)), (1, "s", dict(jaw=.7)))
    if .22 < t < .58: p["lean"] += 1.6 * math.sin(t * 130); p["up"] += .8 * math.sin(t * 130 + 1)
    if .61 < t < .84: p["look"] += 4 * math.sin(t * 150)
    return p
BOARD = lambda: dict(base("stiff", None), at=None, lean=0., up=-.5, roll=0., twist=0., hips=0., tip=0., nod=0., feet=((8, 0, 0, 0), (8, 0, 0, 0)), wrist=((15, 41, 133), (15, 41, 133)))
def stiff_silly(t):
    """Like a skittle: back, and forth, and nearly, and no. And then the other way."""
    p = film(t, (0, "s", BOARD()), (.05, "h", dict(fall=12., jaw=1.)), (.14, "s", dict(fall=-9., jaw=.3)), (.24, "s", dict(fall=15., jaw=1.)), (.35, "s", dict(fall=-14., jaw=.4)), (.48, "s", dict(fall=21., jaw=1.2)), (.60, "s", dict(fall=0., jaw=.2)), (.68, "s", dict(fall=0., look=0.)), (.72, "s", dict(fall=-4.)), (.88, "f", dict(fall=-64., slide=-44., bounce=13., feet=((8, -2, 0, 46), (8, -2, 0, 46)), jaw=.9)), (1, "s", dict(nod=12.)))
    f = p["fall"] if t < .72 else 0; p["feet"] = p["feet"] if t >= .72 else tuple((x, y, max(0, -f) * .0, max(0, -f) * 1.0) for x, y, _, _ in p["feet"]); p["fall"] += 6 * abs(wob(t, .88, 44, 12)); return p
def stiff_scary(t):
    """The plaster stays up a while. What was in it has gone."""
    p = film(t, (0, "s", BOARD()), (.07, "h", dict(lean=-7., jaw=1.)), (.16, "s", dict(lean=0., jaw=.2)), (.30, "s", dict(nod=6.)), (.33, "h", dict(wrist=((15, 41, 133), (21, 6, 98)))), (.44, "s", dict(nod=8.)), (.47, "h", dict(wrist=((21, 6, 98), (21, 6, 98)))), (.58, "s", dict(nod=10.)), (.61, "h", dict(nod=46., tip=18.)), (.70, "s", dict(up=-3.)), (.82, "f", dict(up=-70., lean=74., feet=((20, 20, 0, 0), (22, 26, 0, 0)), wrist=((30, 12, 142), (34, 6, 136)), nod=30.)), (1, "s", dict(lean=90., tip=30.)))
    for a in (.33, .47, .61): p["tip"] += 7 * wob(t, a, 70, 18); p["roll"] += 3 * wob(t, a, 50, 18)
    return p
# The kitchen
def cook_silly(t):
    """He tastes it. He thinks. It is the best he has ever made."""
    p = film(t, (0, "s", dict(base("cleaver", (20, 20, 106), 38., 4.), stay=1.)), (.08, "h", dict(lean=-9., jaw=.9, at=(34, 28, 80), aim=-30., wrist=((28, 12, 126), (28, 12, 126)))), (.18, "f", dict(at=(44, 30, 3), aim=0., lay=90., turnto=35., lean=4., wrist=((21, 5, 102), (3, 17, 110)), nod=18., jaw=.1, roll=0.)), (.27, "s", dict(nod=20., wrist=((21, 5, 102), (2, 16, 114)))), (.35, "s", dict(wrist=((21, 5, 102), (2, 15, 153)), nod=-2., jaw=.6, tip=0.)), (.40, "s", dict(jaw=0., wrist=((21, 5, 102), (3, 17, 149)))), (.50, "s", dict(look=16., tip=10., nod=-6.)), (.55, "s", dict(look=0., tip=0., nod=2., wrist=((21, 5, 102), (2, 14, 155)), jaw=.1)), (.62, "h", dict(wrist=((30, 10, 120), (30, 26, 160)), nod=-14., jaw=.9, lean=-6.)), (.72, "s", dict(wrist=((32, 8, 116), (34, 20, 158)), nod=-16., fall=3.)),
             (.87, "f", dict(DOWN, wrist=((32, 2, 112), (30, 2, 130)), nod=0., jaw=.5)), (1, "s", dict(feet=LAID, tip=10.)))
    p["bounce"] += 7 * abs(wob(t, .87, 34, 12)); return p
def cook_scary(t):
    """On his knees he goes on chopping. There is nothing there. Slower; and slower."""
    hits = (.30, .38, .47, .58, .72); up_ = dict(at=(13, 26, 124), aim=70., lean=4., nod=4.); dn = dict(at=(11, 34, 80), aim=-34., lean=26., nod=10.)
    P_ = [(0, "s", dict(base("cleaver", (20, 20, 106), 38., 4.), loose=0, free=1)), (.08, "h", dict(lean=-9., jaw=1., wrist=((30, 12, 126), (0, 0, 0)))), (.20, "f", dict(up=-42., feet=KNEEL, jaw=.3, wrist=((18, 26, 104), (0, 0, 0)), at=(13, 24, 100), aim=40., lean=12., roll=0., twist=0., turnto=0., look=0., tip=0.))]
    for n, h in enumerate(hits): r_ = 1 - .17 * n; P_ += [(h - .04, "s", dict(at=(13, 26, 80 + 44 * r_ - 42 * 0), aim=-34 + 104 * r_, lean=26 - 20 * r_, nod=8.)), (h, "f", dict(at=(11, 34, 70), aim=-38., lean=27., nod=12.))]
    p = film(t, *P_, (.80, "s", dict(nod=-22., lean=20., tip=20., jaw=1.)), (.96, "f", dict(FRONT, nod=0., jaw=.5, tip=20., lean=0.)), (1, "s", dict(jaw=.3)))
    if t > .80: p["loose"] = 1; p["stay"] = 0; k = (t - .80) / .2; p["wrist"] = lerp(((18, 26, 104), (16, 34, 100)), ((25, 10, 142), (20, 10, 158)), min(1, max(0, (t - .80) / .16)) ** 2); p["at"] = lerp((11, 34, 70), (34, 22, 150), min(1, (t - .80) / .16) ** 2); p["aim"] = lerp(-38., 84., min(1, (t - .80) / .16) ** 2)
    return p
def soup_silly(t):
    """She has never eaten her own soup. Once has to be the first time."""
    p = film(t, (0, "s", dict(base("ladle", (18, 20, 106), 16., -10.), loose=0, free=1)), (.08, "h", dict(lean=-8., jaw=.9, wrist=((28, 12, 126), (0, 0, 0)))), (.20, "s", dict(at=(24, 34, 124), aim=8., turnto=62., lean=2., nod=12., jaw=.2, wrist=((21, 5, 102), (0, 0, 0)), roll=0., tip=0., look=0.)), (.30, "s", dict(nod=-2.)), (.38, "s", dict(at=(27, 27, 150), turnto=68., aim=6., jaw=.9, nod=-8.)), (.44, "s", dict(at=(29, 24, 155), aim=16., turnto=72., nod=-14.)), (.50, "s", dict(jaw=0., nod=2., at=(27, 32, 130), aim=8.)), (.60, "s", dict(nod=0.)), (.63, "h", dict(nod=-10., jaw=1.7, lean=-6.)), (.70, "s", dict(jaw=1.4, lean=-2., feet=((7, 0, 0, 0), (7, 0, 0, 0)))))
    if t > .70:
        k = min(1, (t - .70) / .16); q = film(t, (.70, "s", dict(p)), (.86, "f", dict(DOWN, jaw=.9, nod=0., at=(48, 34, 5), aim=0., turnto=20.)), (1, "s", dict(feet=LAID, tip=-12.))); p = q; p["loose"] = 1; p["stay"] = 1; p["wrist"] = lerp(((21, 5, 102), (18, 24, 126)), ((30, 2, 118), (34, 2, 130)), k * k)
    sh = (.50 < t < .63) * math.sin(t * 190) * (t - .50) * 26; p["look"] += sh; p["tip"] += .6 * sh; p["bounce"] += 7 * abs(wob(t, .86, 34, 12)); return p
def soup_scary(t):
    """Kneeling, she stirs the floor. It has to be stirred, or it burns."""
    k = (t - .24); ph = 2 * math.pi * (4.2 * k - 2.6 * k * k) / .55 * .62 if t > .24 else 0.; on = min(1, max(0, (t - .22) / .05)); cx, cy = 7 * math.cos(ph), 7 * math.sin(ph)
    p = film(t, (0, "s", dict(base("ladle", (18, 20, 106), 16., -10.), loose=0, free=0)), (.08, "h", dict(lean=-8., jaw=.9)), (.22, "f", dict(up=-42., feet=KNEEL, lean=20., at=(3, 36, 54), aim=-74., turnto=0., nod=14., tip=16., jaw=.3, roll=0., twist=0., look=0.)), (.72, "s", dict(tip=24., nod=16.)), (.76, "h", dict(nod=-24., jaw=.2, tip=24.)), (.84, "s", dict(jaw=1.3)), (.96, "f", dict(FRONT, nod=0., jaw=.4, tip=10.)), (1, "s", dict(jaw=.3)))
    if .22 < t < .76: p["at"] = (3 + cx * on, 36 + cy * on, 54); p["lean"] += 3 * math.sin(ph) * on; p["twist"] = -4 * math.cos(ph) * on
    if t > .84: p["loose"] = 1; p["stay"] = 1; a = min(1, (t - .84) / .12); p["at"] = lerp((3, 36, 54), (40, 50, 5), a * a); p["aim"] = lerp(-74., 0., a * a); p["turnto"] = 40 * a * a; p["wrist"] = lerp(((10, 30, 120), (10, 34, 112)), ((25, 10, 142), (23, 10, 156)), a * a)
    return p
def cast_gone(t):
    """He wants to knock on his head. He misses it, and the arm takes him along."""
    p = film(t, (0, "s", dict(CAST(), only="body")), (.10, "h", dict(lean=-8., wrist=((32, 10, 130), (30, 10, 120)))), (.24, "s", dict(lean=0., wrist=((21, 4, 102), (26, 6, 176)))), (.30, "f", dict(wrist=((21, 4, 102), (0, 8, 168)))), (.40, "s", dict(wrist=((21, 4, 102), (26, 6, 176)))), (.46, "f", dict(wrist=((21, 4, 102), (-4, 9, 162)))), (.58, "s", dict(wrist=((20, 4, 102), (34, -8, 160)), twist=-24.)), (.72, "f", dict(spin=300., wrist=((32, 6, 128), (30, 24, 130)), twist=14., lean=12.)), (.80, "f", dict(up=-42., feet=KNEEL)), (.94, "f", FRONT), (1, "s", dict(roll=0.)))
    return p
def pan_gone(t):
    """It fits. She goes on as if nothing had happened."""
    w = 2 * math.pi * (t - .50) / .16; go = .50 < t < .80
    p = film(t, (0, "s", dict(base("pan", (20, 20, 108), 10., -8.), only="body")), (.09, "h", dict(lean=-9., at=(20, 26, 126), wrist=((30, 10, 130), (22, 14, 122)))), (.20, "s", dict(at=(4, 18, 118), aim=10., turnto=0., lean=2., wrist=((13, 26, 116), (13, 26, 116)), roll=0.)), (.32, "s", dict(hat=.49, wrist=((14, 14, 152), (14, 14, 152)))), (.38, "h", dict(hat=1., wrist=((12, 8, 156), (12, 8, 156)))), (.50, "s", dict(wrist=((20, 16, 106), (20, 20, 110)), lean=8.)), (.80, "s", dict(lean=8.)), (.94, "f", dict(BACK)), (1, "s", dict(roll=0.)))
    if go: a = math.sin(w); p["feet"] = ((9, -18 * math.cos(w), max(0, 11 * a), 14 * max(0, a)), (8, 18 * math.cos(w), max(0, -11 * a), 14 * max(0, -a))); p["up"] += 2 * math.cos(2 * w); p["roll"] = 5 * a
    return p
def stiff_gone(t):
    """It makes no difference to him. It takes him a while to fall, too."""
    from charon_staff_moves import waddle
    p = dict(BOARD(), only="body"); u = min(t, .62) / .22; q = waddle(u); k = ease((t - .62) / .08) if t > .62 else 0
    for n in ("side", "roll", "twist", "hips", "up"): p[n] = q[n] * (1 - k)
    p["feet"] = lerp(q["feet"][0], (8, 0, 0, 0), k), lerp(q["feet"][1], (8, 0, 0, 0), k); p["wrist"] = lerp(q["wrist"][0], (15, 41, 133), k), lerp(q["wrist"][1], (15, 41, 133), k)
    f = min(1, max(0, (t - .72) / .18)) ** 2; p.update(fall=88 * f, slide=66 * f, bounce=-7 * f + 7 * abs(wob(t, .90, 40, 14)), lean=p["lean"] * (1 - f)); return p
def cook_gone(t):
    """He takes off his hat to you. That was up there as well."""
    p = film(t, (0, "s", dict(base("cleaver", (20, 20, 106), 38., 4.), **START)), (.08, "h", dict(lean=-9., at=(34, 28, 80), aim=-30., wrist=((28, 12, 126), (28, 12, 126)))), (.18, "f", dict(at=(44, 30, 3), aim=0., lay=90., turnto=35., lean=0., wrist=((21, 5, 102), (21, 5, 102)), roll=0.)), (.30, "s", dict(wrist=((21, 5, 102), (8, 6, 176)))), (.38, "s", dict(wrist=((21, 5, 102), (12, 10, 184)))), (.52, "s", dict(wrist=((14, 14, 112), (26, 30, 124)), lean=34.)), (.62, "s", dict(lean=36.)), (.74, "s", dict(lean=0., wrist=((21, 5, 102), (10, 8, 172)))), (.80, "s", dict(wrist=((21, 5, 102), (21, 5, 102)))), (.93, "f", dict(BACK)), (1, "s", dict(roll=0.)))
    p["bounce"] += 7 * abs(wob(t, .93, 40, 16)); return p
def soup_gone(t):
    """There is a hole, and she has soup."""
    p = film(t, (0, "s", dict(base("ladle", (18, 20, 106), 16., -10.), loose=0, free=1, only="body")), (.08, "h", dict(lean=-8., wrist=((28, 12, 126), (0, 0, 0)))), (.22, "s", dict(at=(24, 34, 124), aim=8., turnto=62., lean=0., wrist=((21, 5, 102), (0, 0, 0)), roll=0.)), (.34, "s", dict(at=(33, 18, 160), turnto=78., aim=4.)), (.42, "s", dict(at=(34, 14, 164), turnto=80., lay=-95.)), (.56, "s", dict(at=(34, 14, 164))), (.66, "s", dict(at=(24, 30, 120), lay=0., turnto=50.)))
    if t > .66:
        k = min(1, max(0, (t - .70) / .2)) ** 2; p = film(t, (.66, "s", dict(p)), (.70, "s", dict(feet=((7, 0, 0, 0), (7, 0, 0, 0)))), (.90, "f", dict(BACK, at=(48, 34, 5), aim=0., turnto=20.)), (1, "s", dict(roll=0.))); p["loose"] = 1; p["stay"] = 1; p["wrist"] = lerp(((21, 5, 102), (20, 20, 118)), ((34, 2, 126), (30, 2, 112)), k)
    p["bounce"] += 7 * abs(wob(t, .90, 40, 16)); return p
# The men in black
def man(arm, **k):
    from charon_staff_moves import stands
    return {**base(arm, (0, 0, 0)), **stands(0, arm), **k}
REST2 = ((21, 3, 99), (21, 3, 99)); ATT = ((7, 0, 0, 0), (7, 0, 0, 0))
def agent_silly(t):
    """He looks at his watch. Not yet. Not yet. Now."""
    watch = ((-2, 21, 130), (21, 3, 99))
    p = film(t, (0, "s", man("pistol", stay=1., loose=1, free=0, wrist=((8, 18, 104), (8, 18, 104)))), (.07, "h", dict(lean=-9., wrist=((30, 10, 126), (30, 10, 126)), at=(30, 28, 70), aim=-30.)), (.16, "f", dict(at=(42, 30, 3), aim=0., lay=90., turnto=35., lean=0., wrist=REST2)), (.25, "s", dict(wrist=watch, nod=20., look=12.)), (.38, "s", dict(nod=20.)), (.43, "s", dict(nod=0., look=0.)), (.50, "s", dict(nod=0.)), (.55, "s", dict(nod=20., look=12.)), (.62, "s", dict(nod=20.)), (.66, "h", dict(nod=26.)), (.70, "s", dict(wrist=REST2, nod=0., look=0., feet=ATT)),
             (.84, "f", dict(DOWN, wrist=REST2)), (1, "s", dict(nod=0.)))
    p["bounce"] += 5 * abs(wob(t, .84, 40, 16)); tap = max(0, math.sin((t - .40) * 2 * math.pi * 14)) * (.40 < t < .54); f = p["feet"]; p["feet"] = (f[0], (f[1][0], f[1][1], f[1][2], f[1][3] - 16 * tap)); return p
def agent_scary(t):
    """He falls. Then that is taken back. It happens again, and this time it is allowed."""
    def fell(u): return film(u, (0, "s", man("pistol", stay=1., loose=1, free=0, wrist=((8, 18, 104), (8, 18, 104)))), (.2, "h", dict(lean=-10., wrist=((32, 10, 130), (32, 10, 130)), at=(34, 30, 70), aim=-30., jaw=.8)), (.55, "f", dict(at=(46, 34, 3), aim=0., lay=90., turnto=35., up=-42., feet=KNEEL, lean=10., wrist=((21, 8, 100), (21, 8, 100)), jaw=.2)), (1, "f", dict(FRONT, look=40., jaw=0.)))
    u = t / .28 if t < .28 else 1 if t < .36 else 1 - ease((t - .36) / .26) if t < .62 else 0 if t < .70 else min(1, (t - .70) / .22)
    p = fell(min(1, max(0, u))); j = (.36 < t < .62); p["tip"] += j * 5 * math.sin(t * 260); p["look"] += j * 5 * math.sin(t * 190); return p
def agent_gone(t):
    """A finger to his ear. He can't hear you very well."""
    p = film(t, (0, "s", man("pistol", only="body", stay=1., loose=1, free=0, wrist=((8, 18, 104), (8, 18, 104)))), (.07, "h", dict(lean=-9., wrist=((30, 10, 126), (30, 10, 126)), at=(30, 28, 70), aim=-30.)), (.16, "f", dict(at=(42, 30, 3), aim=0., lay=90., turnto=35., lean=0., wrist=REST2)), (.27, "s", dict(wrist=((21, 3, 99), (10, 1, 162)))), (.38, "s", dict(wrist=((2, 18, 140), (10, 1, 162)), lean=5.)), (.60, "s", dict(wrist=((2, 18, 142), (10, 1, 162)))), (.72, "s", dict(wrist=REST2, lean=0., feet=ATT)), (.88, "f", dict(BACK, wrist=REST2)), (1, "s", dict(roll=0.)))
    if .38 < t < .60: p["roll"] += 2.5 * math.sin(t * 90)
    p["bounce"] += 5 * abs(wob(t, .88, 40, 16)); return p
def case_silly(t):
    """He puts down the case, sits on it, and waits to be called. Nobody calls him."""
    sit = ((9, 30, 0, 0), (8, 31, 0, 0))
    p = film(t, (0, "s", man("case", loose=1, stay=1., wrist=((21, 2, 99), (23, 3, 97)))), (.07, "h", dict(lean=-9., wrist=((30, 10, 126), (28, 6, 108)))), (.20, "s", dict(at=(0, -10, 27), turnto=90., wrist=((21, 3, 99), (14, -12, 92)), lean=6.)), (.32, "f", dict(up=-50., feet=sit, lean=2., wrist=((9, 27, 100), (9, 27, 100)))), (.44, "s", dict(look=-34.)), (.54, "s", dict(look=34.)), (.60, "s", dict(look=0.)), (.66, "s", dict(wrist=((-2, 22, 128), (9, 27, 100)), nod=20.)), (.74, "s", dict(wrist=((9, 27, 100), (9, 27, 100)), nod=0.)), (.80, "s", dict(lean=-6.)),
             (.94, "f", dict(up=-70., lean=-88., feet=((9, 36, 26, -60), (8, 37, 27, -64)), wrist=((12, 24, 108), (12, 24, 108)), at=(0, 16, 15.5), lay=90.)), (1, "s", dict(nod=0.)))
    p["up"] += 4 * abs(wob(t, .32, 40, 18)); return p
def case_scary(t):
    """He stays as he is. Only his mouth opens, and goes on opening."""
    p = film(t, (0, "s", man("case", wrist=((21, 2, 99), (0, 0, 0)))), (.07, "h", dict(lean=-8.)), (.18, "s", dict(lean=0.)), (.30, "s", dict(tip=-8.)), (.36, "h", dict(tip=34., jaw=.3)), (.60, "s", dict(jaw=3.4, nod=-8.)), (.72, "s", dict(jaw=3.8, nod=-12.)), (.74, "h", dict(jaw=0., tip=0., nod=0.)), (.82, "s", dict(jaw=0.)))
    if t > .82: k = min(1, (t - .82) / .14) ** 2; p["loose"] = 1; p["stay"] = 1; p.update(fall=-88 * k, slide=-52 * k, bounce=28 * k, feet=((8, -2 * k, 0, 50 * k), (8, -2 * k, 0, 50 * k)), wrist=lerp(((21, 2, 99), (22, 3, 98)), ((22, 2, 102), (26, 4, 106)), k), at=lerp((25, 3, 74), (32, 40, 4), k), lay=90 * k)
    if .36 < t < .74: p["look"] += 3 * math.sin(t * 170); p["tip"] += 2 * math.sin(t * 210)
    return p
def case_gone(t):
    """Form is form: he does up his button and straightens his tie."""
    p = film(t, (0, "s", man("case", only="body", loose=1, stay=1., wrist=((21, 2, 99), (23, 3, 97)))), (.07, "h", dict(lean=-9., wrist=((30, 10, 126), (30, 8, 112)))), (.18, "f", dict(at=(34, 20, 26), lean=0., wrist=REST2)), (.30, "s", dict(wrist=((3, 20, 112), (3, 20, 112)))), (.40, "s", dict(wrist=((3, 21, 114), (3, 21, 110)))), (.50, "s", dict(wrist=((5, 15, 141), (4, 15, 143)))), (.60, "s", dict(wrist=((6, 15, 139), (2, 15, 146)))), (.70, "s", dict(wrist=REST2, feet=ATT)), (.76, "s", dict(fall=3.)), (.90, "f", dict(FRONT, wrist=REST2)), (1, "s", dict(roll=0.)))
    p["roll"] += 3 * math.sin(t * 60) * (.30 < t < .62); return p
def rain_silly(t):
    """She puts up her umbrella, and it takes her along. Then it turns inside out."""
    up_ = dict(at=(9, 15, 172), aim=90.)
    p = film(t, (0, "s", man("umbrella", wrist=((18, 2, 99), (0, 0, 0)))), (.07, "h", dict(lean=-8.)), (.18, "s", dict(up_, lean=0., turnto=0.)), (.24, "h", dict(open=1., nod=-12.)), (.30, "s", dict(feet=((6, 0, -4, 26), (6, 0, -4, 26)))), (.56, "s", dict(bounce=62., up=0., nod=0.)), (.66, "s", dict(bounce=66., look=0.)), (.69, "h", dict(open=.3, nod=-20.)), (.72, "s", dict(nod=16.)))
    if t > .24: w = (t - .24) * 24; p["roll"] = 5 * math.sin(w) * min(1, (t - .24) * 8) * (t < .72); p["side"] = 5 * math.sin(w) * (t < .72)
    if t > .72: k = min(1, (t - .72) / .14) ** 2; q = dict(DOWN); p["loose"] = 1; p["stay"] = 1; p.update({n: lerp(p.get(n, 0.), v, k) for n, v in q.items()}); p.update(at=lerp((9, 15, 236), (44, 30, 8), k), aim=lerp(90., 0., k), turnto=30 * k, wrist=lerp(((21, 2, 102), (12, 16, 178)), ((28, 2, 118), (30, 2, 128)), k), feet=lerp(((6, 0, 0, 26), (6, 0, 0, 26)), LAID, k), nod=16 * (1 - k), jaw=.9 * k, bounce=lerp(66., -7., k) + 7 * abs(wob(t, .86, 34, 12)))
    return p
def rain_scary(t):
    """Lying down, she sits up, perfectly straight, looks at you, puts her glasses straight, and lies down again."""
    flat = dict(fall=88., slide=66., bounce=-7., wrist=REST2, feet=((7, 0, 2, -12), (7, 0, 2, -12)), up=0., lean=0.)
    p = film(t, (0, "s", man("umbrella", loose=1, stay=1., wrist=((18, 2, 99), (20, 18, 99)))), (.07, "h", dict(lean=-10., wrist=((32, 10, 130), (32, 10, 130)), at=(30, 28, 60), aim=-60.)), (.22, "f", dict(flat, at=(42, 28, 4), aim=0., turnto=30.)), (.42, "s", dict(look=0.)), (.54, "s", dict(lean=84., nod=-4., wrist=((21, 3, 99), (21, 3, 99)))), (.60, "s", dict(look=0.)), (.62, "h", dict(look=38.)), (.72, "s", dict(wrist=((21, 3, 99), (7, 14, 164)))), (.78, "s", dict(wrist=((21, 3, 99), (7, 14, 166)))), (.84, "s", dict(wrist=REST2, look=0.)), (.96, "s", dict(lean=0., nod=0.)), (1, "s", dict(nod=0.)))
    p["bounce"] += 5 * abs(wob(t, .22, 44, 18)); return p
def rain_gone(t):
    """It is raining, from her. She has an umbrella."""
    p = film(t, (0, "s", man("umbrella", only="body", wrist=((18, 2, 99), (0, 0, 0)))), (.07, "h", dict(lean=-8.)), (.20, "s", dict(at=(9, 15, 150), aim=90., lean=0., turnto=0.)), (.26, "h", dict(open=1.)), (.38, "s", dict(at=(9, 15, 146))), (.48, "s", dict(wrist=((10, 32, 138), (0, 0, 0)))), (.62, "s", dict(wrist=((12, 33, 140), (0, 0, 0)))), (.72, "s", dict(wrist=((21, 3, 99), (0, 0, 0)), feet=ATT)))
    if t > .72: k = min(1, (t - .74) / .16) ** 2 if t > .74 else 0; p["loose"] = 1; p["stay"] = 1; p.update({n: lerp(p.get(n, 0.), v, k) for n, v in BACK.items() if n not in ("wrist", "feet")}); p.update(at=lerp((9, 15, 146), (40, 46, 36), k), aim=lerp(90., 20., k), turnto=-20 * k, wrist=lerp(((21, 3, 99), (11, 16, 148)), ((26, 2, 112), (30, 2, 128)), k), feet=lerp(ATT, LAID, k)); p["bounce"] += 5 * abs(wob(t, .90, 40, 16))
    return p
# The business people
def seller(arm, **k):
    from charon_staff_moves import sells
    return {**base(arm, (0, 0, 0)), **sells(0, arm), **k}
def club_silly(t):
    """One last putt. It goes in. He is very pleased."""
    p = film(t, (0, "s", seller("club", loose=0., free=0.)), (.07, "h", dict(lean=-10., jaw=.9)), (.20, "s", dict(at=(2, 30, 82), aim=-64., turnto=0., lay=-90., lean=20., nod=18., up=-4., jaw=0., feet=((10, 0, 0, 0), (10, 0, 0, 0)))), (.29, "s", dict(turnto=-30.)), (.34, "h", dict(turnto=34.)), (.40, "s", dict(nod=6., look=-50., lean=10.)), (.52, "s", dict(look=-54.)))
    if t > .52: p = film(t, (.52, "s", dict(p, loose=1., stay=1., free=0., wrist=((8, 28, 100), (8, 28, 100)))), (.58, "h", dict(at=(36, 24, 3), aim=0., turnto=20., wrist=((21, 8, 104), (17, 12, 176)), lean=-4., up=-1., look=0., nod=-12., jaw=.8)), (.63, "s", dict(wrist=((21, 8, 104), (17, 16, 146)))), (.68, "h", dict(wrist=((21, 8, 104), (17, 12, 178)))), (.76, "s", dict(nod=-14.)), (.90, "f", dict(BACK, nod=0., jaw=.3)), (1, "s", dict(tip=8.)))
    p["bounce"] += 5 * abs(wob(t, .90, 40, 16)); return p
def club_scary(t):
    """He wants to see who that was. His head goes round, all the way, and the rest of him leaves without it knowing where."""
    w = 2 * math.pi * (t - .46) / .15; go = .46 < t < .82
    p = film(t, (0, "s", seller("club", loose=1., stay=1., free=0., wrist=((21, 8, 104), (20, 16, 112)))), (.07, "h", dict(lean=14., wrist=((28, 20, 120), (28, 20, 120)), at=(34, 20, 60), aim=40.)), (.17, "f", dict(at=(44, 18, 3), aim=0., turnto=40., lean=4., wrist=REST2)), (.26, "s", dict(look=70.)), (.30, "h", dict(look=96.)), (.36, "s", dict(look=100.)), (.41, "h", dict(look=180., nod=-4.)), (.46, "s", dict(jaw=.5)), (.82, "s", dict(jaw=.9, lean=10., tip=10.)), (.95, "f", dict(FRONT, wrist=((27, 12, 140), (26, 10, 128)), tip=0.)), (1, "s", dict(tip=6.)))
    if go: a = math.sin(w); p["feet"] = ((8, -17 * math.cos(w), max(0, 10 * a), 12 * max(0, a)), (8, 17 * math.cos(w), max(0, -10 * a), 12 * max(0, -a))); p["roll"] += 5 * a; p["wrist"] = ((21, 3 + 8 * math.cos(w), 100), (21, 3 - 8 * math.cos(w), 100))
    return p
def club_gone(t):
    """He runs a hand through his hair."""
    p = film(t, (0, "s", seller("club", only="body", loose=1., stay=1., free=0., wrist=((21, 8, 104), (20, 16, 112)))), (.07, "h", dict(lean=-10., wrist=((30, 10, 126), (30, 10, 126)), at=(34, 20, 60), aim=40.)), (.17, "f", dict(at=(44, 18, 3), aim=0., turnto=40., lean=0., wrist=REST2)), (.28, "s", dict(wrist=((21, 3, 99), (6, 13, 166)))), (.36, "s", dict(wrist=((21, 3, 99), (6, -9, 166)))), (.42, "s", dict(wrist=((21, 3, 99), (6, 14, 160)))), (.50, "s", dict(wrist=((21, 3, 99), (6, -8, 156)))), (.56, "s", dict(wrist=((4, 12, 158), (5, 10, 156)))), (.68, "s", dict(wrist=((4, 8, 154), (5, 10, 155)))), (.74, "h", dict(wrist=((28, 10, 130), (28, 10, 130)))), (.88, "f", dict(BACK)), (1, "s", dict(roll=0.)))
    p["bounce"] += 5 * abs(wob(t, .88, 40, 16)); return p
TYPES = lambda t: (-1 + 3 * math.sin(t * 90), 17, 118 + 1.5 * max(0, math.sin(t * 260)))
def mail_silly(t):
    """One more mail. Send. Then she shuts it, and then she is out of the office."""
    p = film(t, (0, "s", seller("laptop", loose=0., free=1.)), (.07, "h", dict(lean=-9., jaw=.9)), (.14, "s", dict(lean=6., jaw=0., nod=18.)), (.42, "s", dict(nod=20.)), (.48, "s", dict(nod=6., wrist=((10, 18, 158), (0, 0, 0)))), (.52, "h", dict(nod=22., wrist=((-4, 17, 117), (0, 0, 0)))), (.58, "s", dict(nod=4.)), (.66, "s", dict(open=0., wrist=((2, 26, 122), (0, 0, 0)))))
    if .09 < t < .42: p["wrist"] = (TYPES(t), (0, 0, 0))
    if t > .66: p = film(t, (.66, "s", dict(p, loose=1., wrist=((2, 26, 120), (5, 22, 112)))), (.74, "s", dict(at=(0, 15, 122), aim=90., turnto=0., wrist=((4, 18, 118), (4, 18, 124)), nod=-4., lean=0.)), (.90, "f", dict({k: v for k, v in BACK.items() if k != "wrist"})), (1, "s", dict(roll=0., nod=0.)))
    p["bounce"] += 5 * abs(wob(t, .90, 40, 16)); return p
def mail_scary(t):
    """She agrees. She goes on agreeing, faster and faster, all the way down. Then she looks up."""
    p = film(t, (0, "s", seller("laptop", loose=1., stay=1., free=0., wrist=((12, 17, 112), (5, 22, 110)))), (.07, "h", dict(lean=12., wrist=((8, 15, 112), (8, 15, 116)), at=(26, 28, 60), aim=-40., open=.8)), (.16, "f", dict(at=(36, 28, 3), aim=0., turnto=30.)), (.24, "s", dict(lean=4., wrist=REST2)), (.50, "s", dict(up=-16., lean=10.)), (.60, "f", dict(up=-42., feet=KNEEL, lean=12., wrist=((20, 6, 98), (20, 6, 98)))), (.68, "s", dict(nod=40., lean=24.)), (.78, "s", dict(nod=40.)), (.81, "h", dict(nod=-30., jaw=1.4)), (.88, "s", dict(nod=-32.)), (.97, "f", dict(FRONT, nod=0., jaw=.6, look=50.)), (1, "s", dict(jaw=.5)))
    if .20 < t < .68: k = (t - .20) / .48; p["nod"] += (16 + 12 * k) * math.sin(k * k * 62 + k * 16); p["hair"] = (0., 6 * math.sin(k * k * 62 + k * 16 - .8))
    return p
def mail_gone(t):
    """It doesn't stop her. She types on, holds it up to what isn't there, and types on."""
    p = film(t, (0, "s", seller("laptop", only="body", loose=0., free=1.)), (.07, "h", dict(lean=-9.)), (.14, "s", dict(lean=2.)), (.36, "s", dict(lean=2.)), (.44, "s", dict(at=(3, 27, 148), aim=6., wrist=((14, 20, 146), (0, 0, 0)), lean=-3.)), (.56, "s", dict(at=(3, 24, 150))), (.64, "s", dict(at=(5, 24, 113), aim=-4., lean=2.)), (.76, "s", dict(lean=2.)))
    if .10 < t < .37 or .63 < t < .76: p["wrist"] = (TYPES(t), (0, 0, 0))
    if t > .76: p = film(t, (.76, "s", dict(p, loose=1., stay=1., wrist=((4, 18, 116), (5, 22, 112)))), (.92, "f", dict(BACK, at=(34, 34, 3), aim=0., turnto=24.)), (1, "s", dict(roll=0.)))
    p["bounce"] += 5 * abs(wob(t, .92, 40, 16)); return p
def chart_silly(t):
    """Sales go down. He goes with them."""
    p = film(t, (0, "s", seller("chart", loose=0., free=0.)), (.07, "h", dict(lean=-9., jaw=.9)), (.20, "s", dict(lean=0., nod=-22., jaw=.3)), (.34, "s", dict(at=(5, 24, 122), aim=56., nod=-10.)), (.44, "s", dict(aim=50.)), (.60, "f", dict(at=(3, 32, 106), aim=-22., lean=26., nod=14., jaw=.9)), (.70, "s", dict(nod=18., look=0.)), (.74, "s", dict(nod=-6., look=0.)))
    if t > .74: p = film(t, (.74, "s", dict(p, loose=1., stay=1., wrist=((12, 26, 100), (12, 26, 100)))), (.90, "f", dict(FRONT, at=(3, 26, 3), aim=0., wrist=((30, 10, 150), (30, 10, 150)), nod=0.)), (1, "s", dict(look=20.)))
    p["bounce"] += 5 * abs(wob(t, .90, 40, 16)); return p
def chart_scary(t):
    """He holds on to it. He is dead for a good while before he lets go."""
    p = film(t, (0, "s", seller("chart", loose=0., free=0.)), (.07, "h", dict(lean=14., jaw=1.)), (.16, "f", dict(at=(3, 25, 74), aim=90., turnto=0., lean=22., up=-14., nod=30., feet=((11, -10, 0, 20), (10, -4, 0, 10)))), (.26, "s", dict(tip=24., jaw=.6)), (.50, "s", dict(tip=-20., up=-18.)), (.54, "h", dict(nod=-14., tip=0., jaw=1.5)), (.66, "s", dict(nod=-16.)), (.70, "h", dict(nod=40., jaw=.4)), (.80, "s", dict(up=-42., feet=KNEEL, at=(3, 24, 50), lean=26.)))
    if .16 < t < .80: p["roll"] += 5 * math.sin((t - .16) * 22); p["turnto"] += 4 * math.sin((t - .16) * 22)
    if t > .80: p = film(t, (.80, "s", dict(p, loose=1., stay=1., wrist=((14, 22, 120), (14, 22, 132)))), (.95, "f", dict(FRONT, at=(28, 24, 3), aim=0., turnto=-30., wrist=((28, 12, 142), (22, 14, 156)), nod=0., tip=10.)), (1, "s", dict(tip=14.)))
    return p
def chart_gone(t):
    """He has something else to show in its place."""
    p = film(t, (0, "s", seller("chart", only="body", loose=0., free=0.)), (.07, "h", dict(lean=-9.)), (.18, "s", dict(at=(12, 22, 122), lean=0.)), (.34, "s", dict(at=(0, 13, 106), aim=92., turnto=0.)), (.42, "s", dict(at=(0, 13, 103))), (.48, "s", dict(turnto=26.)), (.56, "s", dict(turnto=-26.)), (.62, "s", dict(turnto=0., feet=ATT)), (.66, "s", dict(aim=80.)), (.70, "s", dict(aim=92.)), (.74, "s", dict(up=-1.)), (.90, "f", dict({k: v for k, v in BACK.items() if k != "wrist"})), (1, "s", dict(roll=0.)))
    p["bounce"] += 5 * abs(wob(t, .90, 40, 16)); return p
# The makers' people: each dies of what his firm sells
def guard(arm, **k):
    from charon_staff_moves import guards
    return {**base(arm, (0, 0, 0)), **guards(0, arm), **k}
DROPS = dict(at=(42, 26, 5), aim=0., turnto=34.); HELD = ((18, 20, 112), (18, 20, 112))
def hit(arm, **k): return [(0, "s", guard(arm, loose=1., stay=1., wrist=HELD, **k)), (.07, "h", dict(lean=-10., jaw=1., wrist=((30, 12, 130), (30, 12, 130)), at=(28, 28, 80), aim=30.)), (.17, "f", dict(DROPS, lean=2., twist=0., look=0., jaw=.2, wrist=REST2))]
def lethe_silly(t):
    """What was he going to do? He scratches his head, goes one way, goes the other. Ah yes."""
    p = film(t, *hit("mask"), (.27, "s", dict(wrist=((21, 3, 99), (8, 6, 174)), tip=-12., look=10.)), (.38, "s", dict(tip=-12.)), (.44, "s", dict(wrist=REST2, look=70., tip=0., spin=50.)), (.52, "s", dict(look=40.)), (.60, "s", dict(look=-70., spin=-50.)), (.66, "s", dict(look=-40.)), (.71, "s", dict(look=0., spin=0.)), (.74, "h", dict(wrist=((21, 3, 99), (14, 20, 162)), nod=-10.)), (.79, "s", dict(nod=-10.)), (.91, "f", dict(BACK, nod=0.)), (1, "s", dict(tip=8.)))
    if .27 < t < .38: p["wrist"] = (p["wrist"][0], (8, 6 + 3 * math.sin(t * 150), 174))
    p["bounce"] += 5 * abs(wob(t, .91, 40, 16)); return p
def lethe_scary(t):
    """He lies down as if to sleep, quite peacefully. Then his legs go on walking."""
    w = 2 * math.pi * (t - .58) / .13; go = min(1, max(0, (t - .56) / .04)) * (1 - min(1, max(0, (t - .90) / .08)))
    p = film(t, *hit("mask"), (.28, "s", dict(tip=18., nod=12., up=-8.)), (.44, "f", dict(up=-44., feet=KNEEL, lean=8., wrist=((18, 10, 104), (18, 10, 104)))), (.54, "f", dict(FRONT, wrist=((7, 10, 168), (8, 10, 170)), look=60., nod=0., tip=0.)), (1, "s", dict(look=64.)))
    if go: f = p["feet"]; p["feet"] = tuple((a, b - 20 * go * math.sin(w + o), z + go * (9 + 9 * math.cos(w + o)), d) for (a, b, z, d), o in zip(f, (0, math.pi))); p["roll"] += 5 * go * math.sin(w)
    return p
def lethe_gone(t):
    """He had it a moment ago. He goes through his pockets."""
    p = film(t, *hit("mask", only="body"), (.25, "s", dict(wrist=((9, 15, 126), (9, 15, 126)))), (.32, "s", dict(wrist=((12, 14, 100), (12, 14, 100)))), (.39, "s", dict(wrist=((9, -14, 98), (9, -14, 98)), twist=12.)), (.46, "s", dict(wrist=((9, 15, 126), (9, 15, 126)), twist=0.)), (.54, "s", dict(lean=36., wrist=((18, 20, 96), (18, 20, 96)), twist=34.)), (.62, "s", dict(twist=-34.)), (.68, "s", dict(lean=0., twist=0., wrist=REST2)), (.74, "s", dict(wrist=((30, 16, 118), (30, 16, 118)))), (.90, "f", dict(BACK)), (1, "s", dict(roll=0.)))
    if .2 < t < .46: p["wrist"] = tuple((x, y + 2 * math.sin(t * 170), z) for x, y, z in p["wrist"])
    p["bounce"] += 5 * abs(wob(t, .90, 40, 16)); return p
def lyssa_silly(t):
    """Three times round, as dogs do, and then he lies down."""
    k = ease((t - .20) / .46); p = film(t, *hit("leash"), (.24, "s", dict(up=-22., lean=40., wrist=((15, 22, 100), (15, 22, 100)), feet=((11, -8, 0, 10), (11, 8, 0, 0)))), (.66, "s", dict(up=-30.)), (.76, "f", dict(up=-44., feet=KNEEL, lean=54., wrist=((14, 20, 128), (14, 20, 128)))), (.86, "f", dict(FRONT, wrist=((12, 8, 168), (12, 8, 168)), look=-50., twist=0.)), (1, "s", dict(look=-60., jaw=.1)))
    w = k * 6 * math.pi * 2; p["spin"] = 1080 * k; g = .2 < t < .68
    if g: f = p["feet"]; p["feet"] = ((11, -8 + 9 * math.sin(w), 5 * max(0, math.cos(w)), 0), (11, 8 - 9 * math.sin(w), 5 * max(0, -math.cos(w)), 0))
    return p
def lyssa_scary(t):
    """He is down on all fours, and for a moment that is what he is."""
    j = (.30 < t < .74); p = film(t, *hit("leash"), (.30, "f", dict(up=-44., feet=KNEEL, lean=66., wrist=((16, 14, 176), (16, 14, 176)), nod=-50.)), (.50, "s", dict(nod=-56., jaw=1.2)), (.58, "s", dict(lean=54., jaw=.2, nod=-30.)), (.66, "h", dict(lean=82., jaw=2.0, nod=-66., slide=14.)), (.74, "s", dict(jaw=.3)), (.78, "h", dict(jaw=1.6)), (.90, "f", dict(FRONT, slide=-30., wrist=((24, 8, 166), (20, 8, 172)), nod=0., jaw=.6)), (1, "s", dict(tip=14., jaw=.2)))
    if j: p["look"] = 24 * math.sin(t * 90) * (t < .58); p["tip"] = 7 * math.sin(t * 200); p["roll"] += 3 * math.sin(t * 160)
    return p
def lyssa_gone(t):
    """It itches, where his ear was."""
    p = film(t, *hit("leash", only="body"), (.27, "s", dict(up=-50., feet=((14, 24, 0, 0), (14, 24, 0, 0)), lean=12., wrist=((9, 26, 84), (9, 26, 84)))), (.34, "s", dict(wrist=((9, 26, 84), (9, 4, 160)), roll=10.)), (.62, "s", dict(wrist=((9, 26, 84), (9, 4, 160)))), (.70, "s", dict(wrist=((9, 26, 84), (9, 26, 84)), roll=0.)), (.90, "f", dict(up=-70., lean=-84., feet=((14, 44, 2, -20), (13, 46, 2, -24)), wrist=((32, 4, 128), (30, 4, 120)))), (1, "s", dict(roll=0.)))
    if .34 < t < .62: a = math.sin(t * 190); p["wrist"] = (p["wrist"][0], (9 + 1.5 * a, 4 + 4 * a, 160 + 2 * a)); p["roll"] += 1.5 * a
    return p
def ate_silly(t):
    """Is it warm in here? He waves some air at himself. It is him. He pats it out, nearly."""
    p = film(t, *hit("hug", flick=0.), (.26, "s", dict(wrist=((21, 3, 99), (10, 22, 156)))), (.42, "s", dict(wrist=((21, 3, 99), (10, 22, 156)), burn=.35)), (.47, "h", dict(nod=24., burn=.5)), (.50, "h", dict(wrist=((9, 15, 122), (9, 15, 122)), burn=.55)), (.66, "s", dict(burn=.12)), (.70, "s", dict(burn=0., nod=0., wrist=REST2)), (.76, "s", dict(nod=0.)), (.90, "f", dict(BACK)), (.94, "s", dict(burn=0.)), (1, "s", dict(burn=.3)))
    p["flick"] = t * 70
    if .26 < t < .44: p["wrist"] = (p["wrist"][0], (10 + 7 * math.sin(t * 120), 22, 156))
    if .48 < t < .66: a = math.sin(t * 130); p["wrist"] = ((9, 14 + 4 * a, 118 + 8 * math.sin(t * 40)), (9, 14 - 4 * a, 116 - 8 * math.sin(t * 40)))
    p["bounce"] += 5 * abs(wob(t, .90, 40, 16)); return p
def ate_scary(t):
    """He burns. He doesn't seem to mind. He comes on, a step, another, and goes out."""
    w = 2 * math.pi * (t - .30) / .20; go = .30 < t < .70; p = film(t, *hit("hug", flick=0.), (.30, "s", dict(burn=.9, lean=10., wrist=((16, 34, 128), (16, 34, 130)))), (.56, "s", dict(burn=1.)), (.70, "s", dict(up=-8., lean=14., nod=14.)), (.78, "f", dict(up=-44., feet=KNEEL, wrist=((20, 10, 98), (20, 10, 98)))), (.84, "s", dict(nod=22.)), (.95, "f", dict(FRONT, nod=0., burn=.7)), (1, "s", dict(burn=.55)))
    p["flick"] = t * 70
    if go: a = math.sin(w); p["feet"] = ((10, -13 * math.cos(w), max(0, 7 * a), 0), (10, 13 * math.cos(w), max(0, -7 * a), 0)); p["roll"] += 6 * a; p["slide"] = 0.
    return p
def ate_gone(t):
    """A candle. He holds a hand over it, to warm it, and then somebody blows it out."""
    p = film(t, *hit("hug", only="body", flick=0., burn=0.), (.24, "h", dict(burn=1.5)), (.36, "s", dict(wrist=((21, 3, 99), (5, 14, 182)))), (.56, "s", dict(wrist=((5, 14, 180), (5, 14, 182)), burn=1.6)), (.64, "s", dict(wrist=((9, 20, 150), (9, 20, 150)))), (.68, "h", dict(burn=1.01)), (.70, "h", dict(burn=0., wrist=REST2)), (.78, "s", dict(up=-3.)), (.92, "f", dict(BACK, burn=0.)), (1, "s", dict(roll=0.)))
    p["burn"] = 0 if p["burn"] < 1.01 else p["burn"]; p["flick"] = t * 70; p["bounce"] += 5 * abs(wob(t, .92, 40, 16)); return p
def ker_silly(t):
    """He takes the time of death, his own, folds his arms, and goes down like the lid of something."""
    p = film(t, *hit("frost"), (.26, "s", dict(wrist=((-2, 22, 128), (21, 3, 99)), nod=20., look=10.)), (.40, "s", dict(nod=20.)), (.44, "h", dict(nod=30.)), (.47, "h", dict(nod=18.)), (.56, "s", dict(nod=0., look=0., feet=ATT, lean=0., up=0., wrist=((-6, 14, 134), (-6, 15, 131)))), (.66, "s", dict(tip=0.)), (.84, "f", dict(DOWN, wrist=((-6, 14, 134), (-6, 15, 131)), feet=ATT)), (1, "s", dict(nod=0.)))
    p["bounce"] += 7 * abs(wob(t, .84, 40, 14)); return p
def ker_scary(t):
    """Death, mostly. Some walk on."""
    w = 2 * math.pi * (t - .58) / .16; go = .58 < t < .86; L = dict(DOWN, feet=LAID, wrist=((30, 2, 118), (30, 2, 118)))
    p = film(t, *hit("frost"), (.28, "f", dict(L, jaw=.6)), (.40, "s", dict(jaw=.6)), (.56, "s", dict(fall=0., slide=0., bounce=0., up=-2., lean=-6., nod=30., jaw=0., feet=ATT, wrist=REST2)), (.60, "h", dict(nod=-6., jaw=1.6, tip=14.)), (.86, "s", dict(wrist=((16, 34, 126), (16, 34, 130)), lean=12.)), (.97, "f", dict(FRONT, jaw=.8, nod=0.)), (1, "s", dict(jaw=.6)))
    if go: a = math.sin(w); p["feet"] = ((8, -15 * math.cos(w), max(0, 8 * a), 0), (8, 15 * math.cos(w), max(0, -8 * a), 0)); p["roll"] += 7 * a; p["tip"] += 8 * a
    return p
def ker_gone(t):
    """One moment, please. Then it is over, he says with both hands."""
    p = film(t, *hit("frost", only="body"), (.28, "s", dict(wrist=((21, 3, 99), (15, 20, 164)), feet=ATT)), (.44, "s", dict(wrist=((21, 3, 99), (15, 20, 164)))), (.52, "s", dict(wrist=((6, 22, 122), (6, 22, 122)))), (.60, "s", dict(wrist=((32, 18, 122), (32, 18, 122)))), (.68, "s", dict(wrist=((-6, 14, 134), (-6, 15, 131)))), (.72, "s", dict(lean=0.)), (.88, "f", dict(DOWN, wrist=((-6, 14, 134), (-6, 15, 131)), feet=ATT)), (1, "s", dict(roll=0.)))
    if .28 < t < .44: p["wrist"] = (p["wrist"][0], (15 + 3 * math.sin(t * 110), 20, 164))
    p["bounce"] += 6 * abs(wob(t, .88, 40, 14)); return p
def ara_silly(t):
    """There's a fly. The eye has to go after it, round and round, and the rest of him goes with the eye."""
    k = min(1, max(0, (t - .20) / .48)); a = 2 * math.pi * (2.2 * k + 1.8 * k * k); g = math.sin(math.pi * k) ** .5
    p = film(t, *hit("scalpel", jaw=1.), (.20, "s", dict(jaw=1.)), (.68, "s", dict(jaw=1.)), (.72, "s", dict(tip=20., wrist=((32, 6, 128), (32, 6, 128)))), (.76, "s", dict(tip=-20.)), (.90, "f", dict(BACK, tip=0.)), (1, "s", dict(jaw=.3)))
    if 0 < k < 1: p["look"] = 46 * g * math.sin(a); p["nod"] = -24 * g * math.cos(a); p["side"] = 6 * g * math.sin(a - .5); p["lean"] = 2 - 9 * g * math.cos(a - .5); p["twist"] = 18 * g * math.sin(a - .4)
    p["bounce"] += 5 * abs(wob(t, .90, 40, 16)); return p
def ara_scary(t):
    """He falls, and crumples, and lies still. The eye doesn't: it stays on you the whole time."""
    p = film(t, *hit("scalpel", jaw=1.), (.26, "f", dict(up=-44., feet=KNEEL, lean=14., nod=-14., jaw=1.)), (.38, "s", dict(tip=10.)), (.52, "f", dict(fall=-88., slide=-52., bounce=28., up=-3., lean=0., feet=((8, -2, 0, 50), (8, -2, 0, 50)), wrist=((30, 8, 150), (26, 8, 160)), nod=-62., tip=0.)), (.66, "s", dict(tip=12.)), (.80, "s", dict(tip=-12., nod=-66.)), (.90, "s", dict(tip=0.)), (.93, "h", dict(jaw=0.)), (.97, "h", dict(jaw=1.)), (1, "s", dict(jaw=1.)))
    return p
def ara_gone(t):
    """A hand above where the eye was. He looks out for it, to the left, and to the right."""
    p = film(t, *hit("scalpel", only="body"), (.28, "s", dict(wrist=((21, 3, 99), (5, 14, 166)), lean=6.)), (.38, "s", dict(twist=46., hips=14.)), (.48, "s", dict(twist=46.)), (.58, "s", dict(twist=-46., hips=-14.)), (.66, "s", dict(twist=-46.)), (.72, "s", dict(twist=0., hips=0., wrist=REST2)), (.76, "s", dict(wrist=((30, 16, 118), (30, 16, 118)))), (.90, "f", dict(BACK)), (1, "s", dict(roll=0.)))
    p["bounce"] += 5 * abs(wob(t, .90, 40, 16)); return p
# The two in charge. Nothing swells their heads, so neither has to do without
def chief(arm, **k):
    from charon_staff_moves import looms, presides
    return {**base(arm, (0, 0, 0)), **(presides if arm == "cutter" else looms)(0, arm), **k}
def saw_scary(t):
    """He is dead. The arm isn't, and it was never his."""
    p = film(t, (0, "s", chief("saw", loose=0., free=1)), (.08, "h", dict(lean=-8., jaw=1., wrist=((34, 12, 134), (0, 0, 0)))), (.22, "f", dict(up=-42., feet=KNEEL, lean=24., nod=20., jaw=.3, at=(28, 22, 46), aim=-20., turnto=0., wrist=((25, 10, 98), (0, 0, 0)), roll=0., twist=0., look=0., tip=0.)), (.32, "s", dict(nod=26.)),
             (.40, "h", dict(at=(31, 20, 84), aim=40.)), (.50, "s", dict(look=-34., nod=6., at=(31, 12, 120), aim=78., jaw=.5)), (.58, "s", dict(at=(31, 8, 126), turnto=34., aim=96., lay=-20.)), (.66, "h", dict(at=(25, 22, 98), turnto=62., aim=52., lay=-34., lean=6., nod=-26., tip=-16., jaw=1.)))
    if .66 < t < .84: k = math.sin(t * 260); p["roll"] = 2.5 * k; p["nod"] += 4 * k; p["at"] = (25 - 9 * (t - .66) / .18, 22 + 1.5 * k, 98)
    if t >= .84: p = film(t, (.84, "s", dict(p, at=(16, 22, 98))), (.95, "f", dict(FRONT, loose=1., stay=1., at=(44, 34, 5), aim=0., turnto=24., lay=88., nod=0., jaw=.5, tip=14.)), (1, "s", dict(tip=20.)))
    p["flick"] = 50 * min(t, .95); return p
def saw_silly(t):
    """Two fingers on his own wrist. He counts. He shakes his head, and notes the time."""
    p = film(t, (0, "s", chief("saw", loose=0., free=1)), (.07, "h", dict(lean=-8., jaw=1.)), (.18, "f", dict(at=(44, 26, 5), aim=0., turnto=30., lay=88., loose=1., stay=1., lean=6., jaw=.1, wrist=((7, 27, 122), (1, 26, 117)), nod=-2., tip=0., look=0., roll=0.)), (.30, "s", dict(nod=14.)), (.46, "s", dict(nod=14.)), (.52, "h", dict(look=24., nod=4.)), (.58, "h", dict(look=-24.)), (.64, "h", dict(look=18.)), (.70, "s", dict(look=0., wrist=((21, 3, 101), (21, 3, 101)), lean=0., up=-1., feet=((9, 0, 0, 0), (9, 0, 0, 0)))), (.76, "s", dict(nod=-6.)), (.90, "f", dict(BACK, nod=0.)), (1, "s", dict(tip=8.)))
    p["bounce"] += 7 * abs(wob(t, .90, 36, 13)); p["flick"] = 30 * min(t, .3); return p
def cutter_scary(t):
    """He leans on it, as on a cane. It is not a cane. He stays like that; only his cigar goes on."""
    p = film(t, (0, "s", chief("cutter", loose=0., free=1)), (.08, "h", dict(lean=-10., jaw=.9, wrist=((32, 12, 130), (0, 0, 0)))), (.24, "s", dict(free=0, lay=0., at=(0, 30, 98), aim=-86., turnto=0., lean=14., jaw=.2, nod=10., roll=0., twist=0., look=0., feet=((12, -4, 0, 0), (12, -4, 0, 0)))), (.36, "s", dict(up=-12., lean=22.)), (.42, "h", dict(nod=-20., jaw=1.)),
             (.50, "s", dict(at=(0, 27, 92), aim=-104., loose=1., stay=1., wrist=((8, 22, 118), (8, 24, 112)))), (.64, "f", dict(up=-43., feet=KNEEL, lean=30., at=(0, 24, 20), aim=-226., nod=0., jaw=.7)), (.74, "s", dict(lean=36., wrist=((22, 12, 100), (22, 12, 100)))), (.86, "s", dict(nod=30., jaw=.3)), (1, "s", dict(nod=33., tip=8.)))
    p["up"] += 5 * abs(wob(t, .64, 40, 18)); return p
def cutter_silly(t):
    """Surely we can come to an arrangement. His hand is still out when he lands on it."""
    p = film(t, (0, "s", chief("cutter", loose=0., free=1)), (.07, "h", dict(lean=-10., jaw=.9)), (.18, "f", dict(at=(44, 24, 3), aim=0., turnto=34., lay=88., loose=1., stay=1., lean=4., jaw=.1, wrist=((23, 8, 106), (23, 8, 106)), look=0., roll=0., nod=2.)), (.28, "s", dict(wrist=((23, 8, 106), (8, 15, 128)), nod=10.)), (.36, "s", dict(wrist=((23, 8, 106), (6, 16, 124)))), (.46, "s", dict(wrist=((23, 8, 106), (9, 42, 122)), lean=10., nod=-8., jaw=.5)), (.66, "s", dict(tip=12.)), (.70, "h", dict(jaw=.9, nod=-14.)), (.84, "f", dict(FRONT, wrist=((25, 10, 142), (10, 10, 184)), nod=-20., jaw=.3, tip=0.)), (1, "s", dict(nod=0.)))
    if .46 < t < .68: x, y, z = p["wrist"][1]; p["wrist"] = (p["wrist"][0], (x + 1.5 * math.sin(t * 110), y, z + 2.2 * math.sin(t * 110)))
    p["bounce"] += 6 * abs(wob(t, .84, 36, 14)); return p
MAKERS = ("lethe", "lyssa", "ate", "ker", "ara")
GONE = {"suit": club_gone, "suit2": mail_gone, "suit3": chart_gone, "nurse": matron_gone, "nurse3": long_gone, "nurse2": young_gone, "nurse4": orderly_gone, "doctor": doctor_gone, "doctor2": old_gone, "patient": cast_gone, "patient2": pan_gone, "patient3": stiff_gone, "cook": cook_gone, "cook2": soup_gone, "agent": agent_gone, "agent2": case_gone, "agent3": rain_gone}
DEATHS = {"suit": (club_silly, club_scary), "suit2": (mail_silly, mail_scary), "suit3": (chart_silly, chart_scary), "nurse": (matron_silly, matron_scary), "nurse3": (long_silly, long_scary), "nurse2": (young_silly, young_scary), "nurse4": (orderly_silly, orderly_scary), "doctor": (doctor_silly, doctor_scary), "doctor2": (old_silly, old_scary), "patient": (cast_silly, cast_scary), "patient2": (pan_silly, pan_scary), "patient3": (stiff_silly, stiff_scary), "cook": (cook_silly, cook_scary), "cook2": (soup_silly, soup_scary), "agent": (agent_silly, agent_scary), "agent2": (case_silly, case_scary), "agent3": (rain_silly, rain_scary)}
GONE.update({n: globals()[n + "_gone"] for n in MAKERS}); DEATHS.update({"surgeon": (saw_silly, saw_scary), "director": (cutter_silly, cutter_scary)}); DEATHS.update({n: (globals()[n + "_silly"], globals()[n + "_scary"]) for n in MAKERS})
# And whom Lyssa's man walks: he has learned it
def pet_silly(t):
    """He sits up and begs. Then he plays dead, very well."""
    p = film(t, (0, "s", guard("stiff", loose=1., up=-44., feet=KNEEL, lean=60., wrist=((16, 20, 160), (16, 20, 160)), nod=-40.)), (.10, "h", dict(lean=70., jaw=1.)), (.26, "s", dict(lean=4., nod=-6., jaw=.9, wrist=((9, 15, 128), (9, 15, 128)), twist=0., look=0.)), (.58, "s", dict(tip=14.)), (.64, "s", dict(tip=-14.)), (.70, "s", dict(tip=0., jaw=.2)), (.84, "f", dict(up=-68., lean=-86., nod=8., feet=((13, 22, 40, 10), (13, 24, 38, 10)), wrist=((11, 17, 126), (11, 17, 126)))), (1, "s", dict(jaw=1.3)))
    if .26 < t < .64: p["wrist"] = tuple((x, y, z + 4 * math.sin(t * 120)) for x, y, z in p["wrist"])
    p["bounce"] += 4 * abs(wob(t, .84, 40, 16)); return p
def pet_scary(t): return dict(lyssa_scary(.30 + .70 * t), arm="stiff", at=(0, 0, 0))
def pet_gone(t): return dict(lyssa_gone(.27 + .73 * t), arm="stiff", at=(0, 0, 0))
GONE["pet"] = pet_gone; DEATHS["pet"] = (pet_silly, pet_scary)
import charon_roadfolk_dies as road                                                                    # And the people of the road
GONE.update(road.GONE); DEATHS.update(road.DEATHS)
