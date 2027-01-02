# Author: Kyle D. Gilsdorf
"""The laboratory on wheels, the boss of the road: a solid body like the other vehicles (charon_vehicles.py), in the way of charon_staff.
A tractor with a plough, and behind it three tanks of glass in a cage with what the makers are working on, pipes and drums, and a container with a door for their people.
It only ever drives to the left. What moves has pictures of its own, which fit in exactly: the wheels, what floats in the tanks, the gun on the roof."""
import math, numpy as np, charon_figure as c, charon_vehicles as v
from PIL import Image
from charon_figure import V, F, ball, cone, box, Part, turn, frame, noise3
SCALE, TILT, SIZE = .86, 52, (480, 380, 250)
c.RGB.update({"w_hull": (70, 72, 66), "w_cab": (62, 26, 21), "w_board": (92, 30, 22), "w_frame": (54, 56, 58), "w_liquid": (255, 0, 255), "w_empty": (10, 12, 12), "w_blade": (120, 98, 44), "w_pipe": (96, 62, 38), "w_drum": (98, 84, 36), "w_door": (78, 82, 80), "w_dark": (9, 11, 12), "w_glass": (96, 104, 100), "w_gun": (66, 70, 72), "w_shot": (70, 128, 66), "w_flesh": (150, 148, 116), "w_pale": (156, 164, 142), "w_cloth": (30, 36, 44), "w_eye": (196, 255, 120), "w_tie": (110, 26, 22)})
c.SHINE.update({**{k: (.04, 9) for k in ("w_board", "w_hull", "w_cab", "w_frame", "w_blade", "w_pipe", "w_drum", "w_door", "w_gun")}, **{k: (.02, 7) for k in ("w_dark", "w_empty", "w_cloth", "w_tie")}, "w_liquid": (0, 1), "w_glass": (.2, 24), "w_shot": (.2, 20), "w_flesh": (.10, 12), "w_pale": (.10, 12), "w_eye": (0, 1)})
OURS = {k for k in c.RGB if k.startswith("w_")}
HURT = [0]
TANKS = (43, -2, -47); RADIUS, TALL = 19.5, 96       # x of their middles. They lean back, so that one looks into them
AXLES = (122, -84, -124); LONG = 352
GUN = (-122, 0, 141)
def tank(x): return frame(turn('x', -TILT) @ turn('z', 180), (0, 0, 0), (x, -41, 47))       # In a tank: z along it, y to whoever looks
_colour = c.colour
mix = v.mix
def colour(m, p, n):
    if m not in OURS: return _colour(m, p, n)
    q = np.tile(np.array(c.RGB[m], F), (len(p), 1)); x, y, z = p.T; side = np.abs(y) > 42
    if m in ("w_dark", "w_empty", "w_eye", "w_tie", "w_shot", "w_liquid"): return q
    if m in ("w_flesh", "w_pale"): return q * (1 + .18 * noise3(p, 5, 3) + .12 * noise3(p, 2, 4))[:, None]
    if HURT[0] == 3:
        f = noise3(p, 30, 3) + .5 * noise3(p, 8, 9) + .25 * noise3(p, 2.5, 10); q = np.tile(np.array((34, 31, 30), F), (len(p), 1)) * (1 + .25 * noise3(p, 3, 1))[:, None]
        q = mix(q, np.clip(f * 1.1 - .28, 0, .62), (70, 43, 30)); q = mix(q, np.clip((noise3(p, 20, 21) + .4 * noise3(p, 4, 22)) * 1.3 - .5, 0, .5), (88, 85, 81)); return mix(q, np.clip(-f * 2 - .6, 0, .9), (12, 11, 12)) * (.8 + .2 * np.clip(z / 90, 0, 1))[:, None]
    if m == "w_hull":
        r = np.abs((x + 200) % 19 - 9.5); q *= (1 - .30 * np.exp(-((r - 9.5) / .9) ** 2))[:, None]; rv = (np.abs(r - 6.5) < .9) & (np.abs(z % 7 - 3.5) < .9); q *= (1 - .35 * rv)[:, None]
        q = mix(q, ((np.abs(z - 41) < 6) & side) * .8, (92, 30, 22)); q = mix(q, v.wrote(p, "ONE OVERHEAD WAY", -124, 117, 7.5) * side * .95, (236, 226, 196))
    if m == "w_cab": q = mix(q, v.wrote(p, "LAB", 94, 61, 13) * side * .95, (226, 214, 184))
    if m == "w_board": q = mix(q, v.wrote(p, "FREE SAMPLES", -2, 36.5, 12.5) * side * .95, (236, 222, 188))
    if m == "w_blade": q = mix(q, ((y + z * .8) // 13 % 2 == 0) * .9, (38, 35, 33)); b = noise3(p, 11, 71) + .4 * noise3(p, 4, 72); q = mix(q, np.clip(b * 4 - .9, 0, .9), (74, 15, 12))
    if m == "w_drum": q *= (1 - .35 * (np.abs(z % 11 - 5.5) < .9))[:, None]
    low = np.clip(1.05 - z / 50, 0, 1); q = mix(q, np.clip(low * (.62 + .55 * noise3(p, 9, 2)), 0, .82), (56, 47, 38)); q = mix(q, np.clip(noise3(p * np.array((1, 1, .12), F), 4.5, 7) * 1.6 - .2, 0, .6) * side, (66, 42, 28)); q *= (1 + .12 * noise3(p, 18, 6) + .06 * noise3(p, 3, 8))[:, None]
    f = .62 * noise3(p, 24, 31) + .5 * noise3(p, 7, 32) + .3 * noise3(p, 2.6, 33) + .35 * low; q = mix(q, np.clip(f * 3.2 - 1.6 + .5 * low, 0, .8), (78, 50, 34)); q = mix(q, np.clip(f * 5 - 3.8, 0, .85), (42, 30, 25)); sc = np.abs(noise3(p * np.array((.25, 1, 2.4), F), 7, 51)); q = mix(q, np.clip(1 - sc / .035, 0, 1) * (noise3(p, 26, 52) > .1) * .6, (122, 122, 114))
    if HURT[0]:                                    # What he has done to it: holes with bare metal round them, and soot
        r = np.random.default_rng(5); k = (0, 34, 80)[HURT[0]]; at = np.stack([r.uniform(-165, 120, k), r.choice((-1, 1), k) * 47, r.uniform(30, 120, k)], 1); top = np.stack([r.uniform(-165, 120, k // 2), r.uniform(-44, 44, k // 2), np.full(k // 2, 124)], 1); d = np.full(len(p), 99., F)
        for a in np.concatenate([at, top]): w = V(*a); d = np.minimum(d, np.sqrt((((p - w) * V(1, .25, 1) if abs(a[1]) == 47 else (p - w) * V(1, 1, .25)) ** 2).sum(1)) / r.uniform(.8, 1.5))
        q = mix(q, (d < 3.5) * .45, (112, 110, 102)); q = mix(q, (d < 2.5) * 1., (9, 9, 10)); s = noise3(p, 26, 61) + .35 * noise3(p, 8, 62); q = mix(q, np.clip(s * 3 - (1.9 if HURT[0] == 1 else .7), 0, .88), (19, 18, 18))
    return q
c.colour = colour

def wheels(roll=0.0, only=None):
    P = []
    for i, x in enumerate(AXLES):
        for s in (1, -1):
            if only is not None and (i != only or s < 0): continue
            y = s * 43; r = 21; P += [Part("v_tyre", 1, ball((x, y + s, r), (r, 8, r)), cut=None), Part("v_rim", 1, ball((x, y + 5 * s, r), (r * .58, 5, r * .58)))]
            P += [Part("v_under", .4, *[ball((x + r * .36 * math.cos(a), y + 9.6 * s, r + r * .36 * math.sin(a)), (2.3, 1.3, 2.3)) for a in roll + np.arange(5) * 2 * math.pi / 5]), Part("v_bare", .5, ball((x, y + 9.4 * s, r), (3, 2, 3))), Part("v_plastic", .4, *[cone((x + 15 * math.cos(a), y + 7 * s, r + 15 * math.sin(a)), (x + 18.6 * math.cos(a), y + 5.2 * s, r + 18.6 * math.sin(a)), 1.2) for a in roll + np.arange(15) * 2 * math.pi / 15])]
    return P

def truck(hurt=0):
    """It stands along x, its front at +x."""
    P = []; H = 46; gone = hurt == 3
    P += [Part("w_frame", 1, box((-62, 0, 30), (112, H - 2, 5), 1.5)), Part("v_under", 2, box((0, 0, 22), (150, 32, 7), 2), *[box((x, 0, 30), (25, 44, 10), 8) for x in (122,)], box((-104, 0, 26), (48, 44, 12), 8))]
    # The cab, an old lorry's
    P += [Part("w_cab", 4, box((92, 0, 66), (22, H - 3, 38), 6)), Part("w_cab", 5, box((132, 0, 56), (26, 32, 20), 7)), Part("w_cab", 3, *[box((126, s * 40, 46), (27, 9, 5), 4) for s in (-1, 1)]), Part("w_cab", 2, box((88, 0, 106), (17, 34, 4), 3))]
    P += [Part("v_pane" if not gone else "w_dark", 1, box((0, 0, 0), (2, H - 9, 15), 2), fr=v.lean(-14, (113, 0, 86))), *[Part("v_pane" if not gone else "w_dark", 1, box((94, s * (H - 3), 86), (13, 1.6, 11), 2)) for s in (-1, 1)], Part("w_frame", .6, *[cone((118, y, 70), (112, y, 102), 1.3) for y in (-27, -9, 9, 27)], cone((116, -36, 86), (116, 36, 86), 1.3))]
    P += [Part("v_under", .3, *[box((x, s * (H - 2.6), 62), (.7, 1, 30), .3) for s in (-1, 1) for x in (76, 110)]), Part("v_bare", .5, *[box((80, s * (H - 1.8), 50), (4, 1.3, 1.3), .6) for s in (-1, 1)])]
    P += [Part("v_bare", 1, *[cone((66, s * 37, 40), (66, s * 37, 128 if not gone or s > 0 else 96), 4) for s in (-1, 1)]), Part("v_plastic", 1, *[cone((66, s * 37, 128), (61, s * 37, 138), 4, 3.4) for s in ((-1, 1) if not gone else (1,))]), *[Part("v_lampwhite" if not gone else "w_dark", 1, ball((x, s * y, z), (3, 4.5, 4.5))) for s in (-1, 1) for x, y, z in ((153, 36, 50), (103, 24, 109), (103, 9, 109))]]
    if not gone: P += [Part("v_lampamb", 1, ball((84, s * 24, 112), (4, 4, 4))) for s in (-1, 1)]
    # The plough, with teeth, for whoever is in the way
    P += [Part("w_blade", 1, *[box((0, 0, 0), (2.4, 29, 21), 1.2)], fr=frame(turn("z", s * 24) @ turn("y", -14), (0, 0, 0), (168, s * 25, 23))) for s in (-1, 1)]
    P += [Part("v_bare", .6, *[cone((178 - abs(y) * .42, y, 9), (187 - abs(y) * .42, y, 3), 3, .7) for y in range(-48, 49, 12)]), Part("w_frame", 1, *[cone((146, s * 20, 28), (166, s * 20, 24), 3.5) for s in (-1, 1)], cone((161, -22, 46), (161, 22, 46), 2.4))]
    # The bed with the tanks: they lean in a rack, in rings of steel; what is broken has an edge of glass
    P += [Part("w_board", .8, *[box((-2, q * 45, 36.5), (70, 1.6, 10), .8) for q in (-1, 1)]), Part("w_dark", 1, box((-2, 6, 36), (68, 36, 3), 1)), Part("w_frame", 1, box((-2, 41, 72), (70, 3, 32 if not gone else 14), 1))]
    for k, x in enumerate(TANKS):
        T = tank(x); foot = box((0, -2, -3), (RADIUS + 2.6, RADIUS - 1, 4.5), 2)
        if not gone:
            P += [Part("w_liquid", .5, cone((0, 0, RADIUS - 3), (0, 0, TALL - RADIUS + 3), RADIUS), fr=T), Part("w_frame", 1, foot, box((0, -2, TALL + 1), (RADIUS + 2.6, RADIUS - 1, 5), 2), fr=T), Part("w_hull", 1.5, ball((0, -4, TALL + 5), (RADIUS - 4, RADIUS - 5, 5)), fr=T)]
            P += [Part("v_bare", .6, *[ball((q * 9.3, RADIUS - 2.6, z), (1.8, 1.6, 1.8)) for q in (-2, -1, 0, 1, 2) for z in (-3, TALL + 1)], fr=T), Part("w_frame", .5, *[cone((q * (RADIUS + 1.5), 7, 2), (q * (RADIUS + 1.5), 7, TALL - 3), 1.5) for q in (-1, 1)], fr=T)]
        else:
            P += [Part("w_frame", 1, foot, fr=T), Part("w_dark", 1, cone((0, -5, 14), (0, -5, 20 + 7 * k), RADIUS - 3), fr=T), Part("w_glass", .4, *[cone((RADIUS * math.cos(a), RADIUS * math.sin(a), 3), (RADIUS * math.cos(a), RADIUS * math.sin(a), 12 + 22 * abs(math.sin(a * 2.7 + k * 1.3))), 2.6, .3) for a in np.arange(13) * .4833], fr=T)]
            if k != 1: P += [Part("w_frame", 1, box((0, 0, 0), (RADIUS + 2.6, RADIUS - 1, 5), 2), fr=frame(turn("x", -70 + 30 * k) @ turn("y", 24 - 20 * k), (0, 0, 0), (x + 4, 12, 50)))]
    if not gone: P += [Part("w_pipe", 1.5, cone((-70, 41, 110), (64, 41, 110), 3.4)), Part("w_pipe", 1.5, *[cone((x, 40, 110), (x, 33, 106), 3) for x in TANKS])]
    P += [Part("w_frame", .8, *[cone((x, y, 34), (x + (0 if not gone else 5 * math.sin(x)), y, (52 if y < 0 else 114) if not gone else 46 + 16 * abs(math.sin(x * 2.1))), 2.3) for x in (66, 20.5, -24.5, -70) for y in (43, -43)])]
    # The container at its back: dented steel, a door to the side, a fan, and the mount of the gun
    P += [Part("w_hull", 1.2, box((-124, 0, 78), (50, H, 46), 2.5), *([] if not gone else []), cut=None)] + ([Part("w_dark", 1, box((-112, 6, 122), (26, 24, 4), 3))] if gone else [])
    P += [Part("w_frame", .8, *[box((x, s * (H - .5), 78), (2, 2, 47), 1) for s in (-1, 1) for x in (-74, -174)], *[box((-124, s * (H - .5), z), (50, 2, 2), 1) for s in (-1, 1) for z in (124, 33)])]
    for s in (-1, 1): P += [Part("w_dark" if hurt >= 2 else "w_door", .8, box((-124, s * (H + .6), 84), (17, 1.3, 27), 1)), Part("w_frame", .6, *[box((-124 + q * 18.5, s * (H + .8), 84), (1.6, 1.8, 29), .6) for q in (-1, 1)], box((-124, s * (H + .8), 113), (20, 1.8, 1.6), .6))]
    if hurt < 2: P += [Part("v_pane", .6, *[box((-124, s * (H + 1.8), 96), (8, .9, 6), .8) for s in (-1, 1)]), Part("v_bare", .6, *[ball((-124 + 11, s * (H + 3), 80), (2, 1.4, 4)) for s in (-1, 1)])]
    elif not gone: P += [Part("w_door", .8, box((0, 0, 0), (17, 1.3, 27), 1), fr=frame(turn("z", -70), (-17, 0, 0), (-141, H + 2, 84)))]
    P += [Part("w_hull", 1.5, cone((-92, -24, 124), (-92, -24, 131), 14)), Part("w_dark", 1, cone((-92, -24, 131), (-92, -24, 132.2), 11)), Part("v_bare", .5, *[box((0, 0, 0), (10.5, 1.6, .8), .4) for _ in (0,)], fr=frame(turn("z", 30), (0, 0, 0), (-92, -24, 133))), Part("w_hull", 1, box((-92, 20, 128), (11, 15, 5), 2)), Part("w_frame", .5, *[box((-98 + 4 * k, 20, 133.5), (.9, 13, 1), .4) for k in range(4)])]
    if not gone: P += [Part("w_gun", 1.5, cone((GUN[0], GUN[1], 124), (GUN[0], GUN[1], 132), 17)), Part("v_bare", .6, *[ball((GUN[0] + 14 * math.cos(a), GUN[1] + 14 * math.sin(a), 132), (1.6, 1.6, 1.6)) for a in np.arange(8) * math.pi / 4])]
    else: P += [Part("w_gun", 1.5, cone((GUN[0], GUN[1], 122), (GUN[0] + 8, GUN[1] + 4, 128), 17))]
    for s in (-1, 1): P += [Part("v_plastic", 2, cone((-2, s * 38, 20), (44, s * 38, 20), 10)), Part("w_frame", .6, *[box((x, s * 38, 20), (1.5, 11, 11), 1) for x in (8, 32)]), *[Part("v_lampred" if not gone else "w_dark", 1, box((-176, s * 38, 50), (2, 4, 6), 1))]]
    return P

def battery(a):
    """Its gun: a battery of syringes, pointing to +x turned by a degrees."""
    R = frame(turn("z", a), (0, 0, 0), GUN); P = [Part("w_gun", 2, box((-4, 0, 2), (13, 11, 7), 2.5), fr=R), Part("w_cab", 1.5, box((-17, 0, 3), (6, 8, 5), 2), fr=R), Part("w_frame", .8, box((5, 0, 2), (2, 12.5, 8.5), 1), box((14, 0, 2), (1.5, 12.5, 8.5), 1), fr=R), Part("v_lampred", 1, ball((-5, 0, 9), (2.6, 2.6, 2)), fr=R)]
    for y in (-8, -2.7, 2.7, 8):
        for z in (-1.8, 5): P += [Part("w_shot", .5, cone((3, y, z), (23, y, z), 2.3), fr=R), Part("v_bare", .5, cone((23, y, z), (25, y, z), 1.6, .8), cone((25, y, z), (36, y, z), .7, .5), fr=R)]
    return P

def who(n, t, mad=False):
    """What floats in tank n: a customer with no face, hung by tubes; something with a long head and too many arms; a suit whose owner has dissolved."""
    b = 1.5 * math.sin(t + 2 * n); s = lambda f, k=3: k * math.sin(t + f); P = []; T = tank(TANKS[n]); k_ = 1.0
    def part(m, k, *shapes): P.append(Part(m, k, *shapes, fr=T))
    if n == 0:
        part("w_flesh", 3, ball((0, 0, 73 + b), (7, 7, 9))); part("w_flesh", 3, cone((0, 0, 66 + b), (0, 0, 61 + b), 3), cone((0, 0, 56 + b), (s(1, 1), 0, 40 + b), 8.6, 6.4, .8), *[ball((q * 8, 0, 59 + b), (3.4, 3.4, 3.4)) for q in (-1, 1)])
        for q in (-1, 1):
            e, h = (q * (12.5 + s(q, 1.5)), 2, 47 + b), (q * (9 + s(q + 1, 2)), 8, 35 + b + s(q + 1)); part("w_flesh", 1.5, cone((q * 9, 0, 59 + b), e, 2.8, 2.3), cone(e, h, 2.2, 1.6), ball(h, (2.2, 2, 3)))
            e, h = (q * (5.5 + s(q + 3, 1.2)), 4, 26 + b), (q * 4.5, -2, 12 + b * .6); part("w_flesh", 1.5, cone((q * 4, 0, 40 + b), e, 4.2, 3.2), cone(e, h, 3, 2), ball((h[0], 1, h[2] - 2), (2.3, 4, 2)))
        part("w_cloth", 1, cone((0, 8, 69 + b), (5 + s(4, 1), 12, 60 + b), 1.5), cone((5 + s(4, 1), 12, 60 + b), (12 + s(5, 2), 10, 78), 1.5), cone((12 + s(5, 2), 10, 78), (11, 8, 98), 1.5)); part("w_dark", 1, ball((0, 6.2, 70.5 + b), (4, 2, 2.6))); part("w_dark", .5, *[ball((q * 2.9, 6.1, 75.5 + b), (1.7, 1.2, 1.2)) for q in (-1, 1)])
    elif n == 1:
        part("w_pale", 4, ball((0, 0, 74 + b), (9.5, 8.5, 12.5)), ball((0, 1, 62 + b), (5, 5, 6))); part("w_pale", 3, cone((0, 0, 58 + b), (s(0, 1), 0, 30 + b), 5, 3.4), cone((s(0, 1), 0, 30 + b), (s(2, 4), 0, 11), 3.2, 1))
        for q in (-1, 1):
            for k in range(3): e, h = (q * (13.5 + s(k + q, 1.5)), 3, 47 - 9 * k + b), (q * (10 + s(k * 2 + q, 3)), 10, 56 - 11 * k + b); part("w_pale", 1.2, cone((q * 4, 0, 55 - 7 * k + b), e, 2, 1.5), cone(e, h, 1.4, .8), *[cone(h, (h[0] + j * 1.6, h[1] + 1, h[2] + 4), .7, .3) for j in (-1, 0, 1)])
        part("w_eye" if mad or math.sin(t + .5) > -.3 else "w_dark", .5, *[ball((q * 4.4, 7, 70 + b), (2.8 + .7 * mad, 1.8, 3.8 + .8 * mad)) for q in (-1, 1)])
    else:
        part("w_cloth", 3, cone((0, 0, 62 + b), (s(1, 1), 0, 36 + b), 10.5, 8.5, .65), *[ball((q * 9.5, 0, 64 + b), (4, 4, 3.6)) for q in (-1, 1)])
        for q in (-1, 1):
            e, h = (q * (14 + s(q, 1.5)), 2, 49 + b), (q * (12 + s(q + 1, 2)), 9, 58 + b + s(q + 2)) if q > 0 else (q * (11 + s(q + 1, 2)), 6, 34 + b); part("w_cloth", 1.5, cone((q * 10, 0, 62 + b), e, 3.6, 3.2), cone(e, h, 3.1, 3)); part("w_dark", .4, ball((h[0], h[1] + .6, h[2] + (2.4 if q > 0 else -2.4)), (2.1, 2.1, 1.5)))
            part("w_cloth", 1.5, cone((q * 4.5, 0, 37 + b), (q * (5 + s(q + 2, 2)), 2, 12 + b * .5), 4.4, 3.6))
        part("v_lampwhite", .8, *[cone((q * 4, 6.2, 66 + b), (0, 7.4, 53 + b), 2.2, .6) for q in (-1, 1)]); part("w_dark", .5, ball((0, 1, 67.5 + b), (4, 3.4, 1.8))); part("w_tie", .5, cone((0, 8, 62 + b), (s(0, 3), 10.5, 42 + b), 1.3, 2.2))
    return P

def shot(parts, ss=2, game=True): return c.draw(SCALE, 180, TILT, ss, {}, game, SIZE, 1.0, parts=parts, light=V(-.38, .80, .50))
def find(x, y, z):
    """Where a place of it is in the picture."""
    t = math.radians(TILT); return SIZE[0] / 2 * SCALE - x * SCALE, (SIZE[2] - 90) * SCALE + (-(z - 90) * math.cos(t) - 90 + 90 + (y * math.sin(t))) * SCALE

def pink(a): return (a[..., 0] > a[..., 1] * 1.5 + 9) & (a[..., 2] > a[..., 1] * 1.35 + 9)
def liquid(im, n, parts, k):
    """The k-th of eight pictures of what is behind the glass of tank n: im is the whole lorry, where the liquid is w_liquid's pink."""
    a = np.asarray(im).astype(float); m = pink(a); x0 = find(TANKS[n], 0, 0)[0]; r = 45 * SCALE / 2 + 1; X = np.arange(a.shape[1]); m &= (np.abs(X - x0) < r)[None]
    ys, xs = np.nonzero(m); top, bot, lo, hi = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1; m = m[top:bot, lo:hi]; h, w = m.shape; y, x = np.mgrid[0:h, 0:w].astype(float); t = 2 * math.pi * k / 8
    u = (x + lo - x0) / (RADIUS * SCALE); q = y / h; g = np.stack([np.zeros((h, w)) + 12, 44 + 34 * np.exp(-((q - .12) / .3) ** 2) + 20 * np.exp(-((q - 1) / .2) ** 2), np.zeros((h, w)) + 28], -1) * (1.12 - .78 * u[..., None] ** 2)
    g += ((np.sin(x * .32 + 2 * np.sin(y * .1 + t) + n) + np.sin(y * .17 - x * .2 + 1.3 * np.sin(x * .2 - t))) > 1.35)[..., None] * np.array((8, 22, 10))
    b = np.asarray(shot(parts, game=False)).astype(float)[top:bot, lo:hi]; on = b[..., 3] > 127; c_ = b[..., :3] * .98; deep = .34 + .16 * q; col = c_ * (1 - deep[..., None]) * np.array((.80, 1.06, .78)) + g * deep[..., None] * 1.3; g[on] = col[on]
    e = np.zeros_like(on)
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)): e |= np.roll(on, (dy, dx), (0, 1))
    g[e & ~on] *= .5
    for i in range(6): d = np.hypot(x - (5 + i * 23 % (w - 9)) - 1.5 * math.sin(t + i), y - (h - (k * h / 8 * (1 + i % 2) + i * 17) % h)); R = 1.8 - i % 3 * .45; g[np.abs(d - R) < .55] = (84, 138, 84); g[np.hypot(d, 0) < .5] += 20
    g += (np.exp(-((u + .62) / .10) ** 2) * (.6 + .4 * np.sin(q * 9) ** 2))[..., None] * np.array((38, 56, 46)) + (np.exp(-((u - .72) / .05) ** 2))[..., None] * np.array((20, 34, 26))
    return Image.fromarray(np.dstack([g.clip(0, 255), m * 255]).astype(np.uint8), "RGBA"), lo, top

MID = round(SIZE[0] / 2 * SCALE); GROUND = round(find(0, 44, 0)[1])
MUZZLE = [round((a - b) / 2) for a, b in zip(find(GUN[0], GUN[1], GUN[2] + 2), (MID, 0))]; MUZZLE[1] -= GROUND // 2          # Where the gun turns, from the middle of it on the ground, in units of the map
DOOR = round((find(-124, 0, 0)[0] - MID) / 2)
def still(hurt):
    """Without what moves: the liquid is only dark here."""
    HURT[0] = hurt; im = shot(truck(hurt) + wheels()); HURT[0] = 0; return im
def parts():
    """For the game: {name: [(picture, where in it the middle of the lorry on the ground is)]}. Whole, shot at, nearly done, burnt out; what is in the three tanks, and in the second when it
    is angry, eight each; the three wheels, four each, which fit in where the body doesn't hide them; the gun in 16 directions, from right on clockwise."""
    bodies = [still(h) for h in range(4)]; out = {"tank": [(q, MID - x, GROUND - y) for n, m in ((0, 0), (1, 0), (2, 0), (1, 1)) for k in range(8) for q, x, y in (liquid(bodies[0], n, who(n, 2 * math.pi * k / 8, m), k),)]}
    bare = np.asarray(shot(truck())).astype(int); roll = [np.asarray(shot(truck() + wheels(k * math.pi / 10))) for k in range(4)]; on = np.any([np.abs(a.astype(int) - bare).max(-1) > 0 for a in roll], 0); out["wheel"] = []
    for x in AXLES:
        at = MID - x * SCALE; m = on & (np.abs(np.arange(on.shape[1]) - at) < (18.5 if x < 0 else 24))[None]; ys, xs = np.nonzero(m); cut = np.s_[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
        for a in roll: q = a[cut].copy(); q[..., 3] = np.minimum(q[..., 3], m[cut] * 255); out["wheel"].append((Image.fromarray(q, "RGBA"), MID - xs.min(), GROUND - ys.min()))
    def tight(im): b = im.getbbox(); return im.crop(b), MID - b[0], GROUND - b[1]
    def dark(im): a = np.asarray(im).copy(); a[pink(a.astype(float)), :3] = (8, 30, 16); return Image.fromarray(a, "RGBA")
    out["lab"] = [tight(dark(b)) for b in bodies]; out["labgun"] = [tight(shot(battery(180 + 22.5 * k))) for k in range(16)]; return out
def whole(p, hurt=0, k=0, aim=8, roll=0):
    """All of it together, as the game puts it together."""
    im = Image.new("RGBA", (MID * 2, GROUND + 30)); put = lambda q: im.alpha_composite(q[0], (MID - q[1], GROUND - q[2])); put(p["lab"][hurt])
    if hurt < 3: [put(p["tank"][8 * (3 if n == 1 and hurt == 2 else n) + (k + 3 * n) % 8]) for n in range(3)]; [put(p["wheel"][4 * n + roll]) for n in range(3)]; put(p["labgun"][aim])
    return im
