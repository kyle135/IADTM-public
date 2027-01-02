# Author: Kyle D. Gilsdorf
"""The people of the road: what they wear, what they hold, and how they move. Their bodies are charon_staff.py's, which asks here for everything that isn't a body.
    soldier, soldier2: a rifle; the second one behind a gas mask.   scrapper: a mohawk, somebody's hubcap, and a parking meter."""
import math, numpy as np, charon_figure as c
from charon_figure import V, F, ball, cone, box, Part, turn, frame, inside, joint, cloth, waves, two, both, noise3, HEM
c.RGB.update({"r_camo": (86, 90, 62), "r_vest": (66, 68, 48), "r_pouch": (82, 76, 54), "r_glove": (38, 38, 34), "r_boot": (40, 34, 29), "r_gun": (40, 42, 44), "r_gunlit": (74, 78, 80), "r_wood": (74, 50, 32), "r_face": (132, 92, 68), "r_knit": (34, 36, 34), "r_goggle": (52, 66, 66), "r_mask": (58, 62, 58), "r_lens": (98, 92, 58), "r_can": (74, 80, 64), "r_roll": (92, 80, 56),
              "r_tan": (122, 82, 58), "r_hawk": (34, 84, 82), "r_hide": (34, 29, 28), "r_jean": (62, 60, 62), "r_chrome": (110, 114, 116), "r_spike": (118, 120, 116), "r_soot": (34, 30, 28), "r_eye": (176, 170, 150), "r_iris": (30, 28, 26), "r_lip": (92, 50, 42), "r_meter": (84, 88, 90), "r_dial": (150, 146, 126), "r_red": (126, 34, 28), "r_concrete": (112, 108, 100), "r_gum": (62, 20, 20), "r_teeth": (150, 136, 104), "r_pill": (150, 88, 30)})
c.SHINE.update({k: (.03, 8) for k in c.RGB if k.startswith("r_")}); c.SHINE.update({"r_gun": (.10, 16), "r_gunlit": (.14, 18), "r_goggle": (.18, 24), "r_lens": (.20, 24), "r_chrome": (.20, 20), "r_spike": (.14, 18), "r_meter": (.12, 16), "r_face": (.06, 12), "r_tan": (.06, 12), "r_eye": (.12, 20), "r_pill": (.12, 18)})
OURS = {k for k in c.RGB if k.startswith("r_")}
_colour = c.colour
def colour(m, p, n):
    if m not in OURS: return _colour(m, p, n)
    q = np.tile(V(*c.RGB[m]), (len(p), 1)); x, y, z = p.T; grime = np.clip(noise3(p, 8, 12) - .05, 0, 1)
    if m == "r_camo": a, b = noise3(p, 6.5, 3) + .35 * noise3(p, 2.6, 5), noise3(p, 6.0, 17) + .35 * noise3(p, 2.4, 19); q[a > .24] = V(52, 58, 40); q[b > .30] = V(108, 90, 62); q[(a < -.52) & (b < .2)] = V(34, 36, 30)
    if m in ("r_tan", "r_face"): q *= (1 + .07 * noise3(p, 5, 4))[:, None]; q -= np.clip(noise3(p, 7, 21) - .1, 0, 1)[:, None] * V(4, 22, 20)
    if m == "r_hawk": q *= (1 + .35 * np.sin(y * 3.4 + 2 * noise3(p, 4, 7)) + .12 * noise3(p, 1.3, 3))[:, None]
    if m == "r_jean": q[np.abs((x + 400) % 2.2 - 1.1) < .2] *= .8
    if m == "r_concrete": q *= (1 + .18 * noise3(p, 2, 3) + .12 * noise3(p, .9, 4))[:, None]
    if m in ("r_chrome", "r_meter", "r_spike"): k = np.clip((noise3(p, 4.5, 9) + .4 * noise3(p, 1.7, 10) - .22) * 3, 0, .8)[:, None]; q = q * (1 - k) + k * V(84, 48, 30)
    if m in ("r_gun",): q *= (1 + .12 * noise3(p, 3, 4))[:, None]
    q *= (1 + .05 * noise3(p, 2.4, 8) - .34 * grime)[:, None]; return q
c.colour = colour
SKIN = {"soldier": "r_glove", "soldier2": "r_glove", "scrapper": "r_tan"}                          # What their hands are
def ring(r0, ry, z, r1, y0=-1., n=14, tilt=0.): return [cone((r0 * math.cos(a), y0 + ry * math.sin(a), z + tilt * math.sin(a)), (r0 * math.cos(a + .47), y0 + ry * math.sin(a + .47), z + tilt * math.sin(a + .47)), r1) for a in np.arange(n) * .47]
def face(add, q, skin, j):
    """Somebody who is alive, for now."""
    add(skin, 2.2, ball((0, -1.2, 168.4), (7.7, 9.2, 9.2)), ball((0, 1.8, 162.4), (6.5, 6.8, 7.6)), cone((-3.2, 4.8, 154.4 - j), (3.2, 4.8, 154.4 - j), 3.1), *two(lambda s: ball((s * 4.6, 5.2, 162.2), (2.4, 2.5, 2.3)))); add(skin, .9, cone((0, 7.6, 166.4), (0, 9.9, 162.6), 1.0, 1.7), *two(lambda s: ball((s * 1.5, 8.8, 162.2), (1.3, 1.5, 1.2))), *two(lambda s: cone((s * 1.6, 8.0, 169.6), (s * 5.6, 6.8, 169.2), 1.35, 1.2))); add(skin, .6, *two(lambda s: ball((s * 7.9, -.8, 165), (1.3, 2.4, 3.2))))
    for s in (-1, 1): e = q["lens"]; add("r_eye", .2, ball((s * 3.2, 7.4 + 1.2 * (e - 1), 166.2), (1.9 * e, 1.4 * e, 1.35 * e))); add("r_iris", .1, ball((s * 3.1, 8.7 + 1.8 * (e - 1), 166.1), (.9 * e, .6 * e, .95 * e)))
    add("r_gum", .2, ball((0, 6.6, 158.0 - .5 * j), (3.3, 2.4, .9 + .55 * j))); add("r_lip", .4, *two(lambda s: cone((0, 8.9, 159.2), (s * 3.4, 7.6, 158.6 - .2 * j), .75, .5)), *two(lambda s: cone((0, 8.5, 156.8 - j), (s * 3.3, 7.4, 157.8 - .7 * j), .8, .5)))
    if j > 2: add("r_teeth", .1, cone((-2.4, 8.3, 158.5), (.8, 8.5, 158.6), .75, .75, .7), cone((-1.8, 7.9, 157.3 - j), (2.4, 7.8, 157.3 - j), .7, .7, .7))
def head(add, q, who, upf):
    j = max(0, 3.6 * q["jaw"] - .6); hx, hy = q["hair"]
    if who in ("soldier", "soldier2"):
        if who == "soldier": add("r_knit", 2, ball((0, -1.4, 166.5), (8.4, 9.8, 10.0)), ball((0, 2.6, 159.4 - .5 * j), (6.6, 7.0, 7.4)), ball((0, 7.0, 161), (2.4, 3.0, 3.0))); add("r_face", .8, cone((-4.4, 6.3, 166.6), (4.4, 6.3, 166.6), 2.3, 2.3, 1.2)); [(add("r_eye", .2, ball((s * 3.2, 8.5, 166.4), (1.8, 1.1, 1.0))), add("r_iris", .1, ball((s * 3.1, 9.3, 166.3), (.8, .6, .85)))) for s in (-1, 1)]
        else:                                                                                       # A rubber face with round eyes, a can to breathe through
            add("r_mask", 2, ball((0, -1.2, 166.5), (8.6, 9.8, 10.2)), ball((0, 4.0, 162), (7.4, 6.8, 8.4)), cone((0, 7, 159.5), (0, 11.5, 156.5), 4.4, 3.6)); add("r_can", .4, cone((-2.2, 10.0, 155.6), (-7.6, 13.5, 151.8), 4.0, 4.0)); add("r_gunlit", .2, cone((-7.4, 13.4, 151.9), (-8.0, 13.8, 151.5), 3.4)); add("r_gun", .3, cone((0, 12, 158.8), (0, 13.6, 158.0), 2.0))
            for s in (-1, 1): m = V(s * 4.1, 8.9, 166.4); add("r_gun", .2, *[cone(m + V(3.1 * math.cos(a), -.3 * abs(math.cos(a)), 3.1 * math.sin(a)), m + V(3.1 * math.cos(a + .7), 0, 3.1 * math.sin(a + .7)), .85) for a in np.arange(9) * .7]); add("r_lens", .1, ball(m + V(0, .1, 0), (2.7, .8, 2.7)))
        hf = (0, -1.6, 172.6, 0, .10, -1, 2.4, .2); add("r_camo", 2, ball((0, -1.8, 172.5), (11.2, 12.6, 10.6)), ball((0, -2, 169), (11.4, 12.4, 7)), cut=(HEM, hf)); add("r_vest", .5, *ring(11.3, 12.6, 169.8, .8, -1.8, tilt=-1.2)); add("r_gun", 1.5, cone((-5.6, 8.6, 177), (0, 10.2, 177), 2.9, 3.1, .8), cone((0, 10.2, 177), (5.6, 8.6, 177), 3.1, 2.9, .8)); add("r_goggle", .8, cone((-5.0, 10.2, 177), (0, 11.9, 177), 1.9, 2.1, .7), cone((0, 11.9, 177), (5.0, 10.2, 177), 2.1, 1.9, .7)); add("r_gun", .3, *two(lambda s: cone((s * 7.4, 7.6, 175.5), (s * 11.4, -3, 174), .9)), *two(lambda s: cone((s * 8.8, .8, 167), (s * 4.5, 5.2, 154.4 - j), .7)))
    if who == "scrapper":
        face(add, q, "r_tan", j); add("r_soot", .5, cone((-6.6, 5.6, 166.4), (6.6, 5.6, 166.4), 2.05, 2.05, 1.2))      # Soot across the eyes
        for s in (-1, 1): e = q["lens"]; add("r_eye", .1, ball((s * 3.2, 7.9 + 1.2 * (e - 1), 166.3), (1.75 * e, 1.3 * e, 1.15 * e))); add("r_iris", .1, ball((s * 3.1, 9.0 + 1.8 * (e - 1), 166.2), (.75 * e, .5 * e, .8 * e)))
        add("r_hawk", 1.4, *[cone((0, y, z), (.9 * math.sin(i * 2.1) + .5 * hx, y * 1.25 - 1.5 + .5 * hy, z + h), 2.3, .7) for i, (y, z, h) in enumerate(((7.2, 173.5, 8), (4.6, 175.8, 11.5), (1.4, 177, 13.5), (-2.2, 177.2, 14), (-5.6, 175.4, 13.5), (-8.6, 172, 12.5), (-10, 167.5, 10.5)))], push=waves(.25, 2.6, .3, .3, 1.2, 4, 3))
        add("r_chrome", .2, *[cone((8.9 * math.cos(a) * .25 + 8.2, 1.6 * math.cos(a), 160.6 + 1.6 * math.sin(a)), (8.9 * math.cos(a + .9) * .25 + 8.2, 1.6 * math.cos(a + .9), 160.6 + 1.6 * math.sin(a + .9)), .45) for a in np.arange(7) * .9]); add("r_chrome", .1, ball((0, 9.8, 160.4), (1.2, .6, .6)))
def neck(add, who): add({"scrapper": "r_tan", "soldier": "r_knit", "soldier2": "r_mask"}[who], 2.2, cone((0, -1.5, 141), (0, .4, 156), 5.6, 5.0), *two(lambda s: cone((s * 2.5, -1.5, 148), (s * 12, -2, 143), 3.6, 2.8)))
def torso(add, q, who):
    if who in ("soldier", "soldier2"):
        add("r_camo", 4, cone((-13.6, -2, 139.6), (13.6, -2, 139.6), 5.6), ball((0, 0, 99), (15.0, 10.6, 11)), push=cloth([((8, 8, 103), 8, .6, (.3, 0, 1)), ((-8, 8, 103), 8, .6, (-.3, 0, 1))]))
        add("r_vest", 3, ball((0, -.2, 126), (16.6, 12.0, 15.5)), ball((0, .2, 114), (15.4, 11.6, 10)), cut=(HEM, (0, 0, 126, 0, 0, -1, 17, .2))); add("r_vest", .8, *two(lambda s: cone((s * 8.5, 7.5, 138), (s * 9.5, -6, 141.5), 2.7, 2.7, .6)))
        for x in (-10.4, -3.5, 3.5, 10.4): add("r_pouch", .6, box((x, 12.0 - .035 * x * x, 113.5), (2.9, 2.2, 5.6), .9)); add("r_gun", .2, box((x, 14.3 - .035 * x * x, 115.6), (1.2, .4, .9), .2))
        add("r_gun", .8, *ring(15.2, 11.3, 103, 1.3, 0)); add("r_pouch", .8, *[box((s * 15.2, -2, 99.5), (2.6, 4.6, 5.4), .9) for s in (-1, 1)]); add("r_can", .3, *[cone((x, 12.2, 126), (x, 12.2, 131), 1.9) for x in (-8, 8)]); add("r_gunlit", .2, *[cone((x, 12.2, 131), (x, 12.2, 133.4), .9) for x in (-8, 8)])
        if who == "soldier": add("r_camo", 3, box((0, -18.0, 126), (11.5, 6.0, 13.5), 3)); add("r_pouch", 1, *[box((x, -25, 120), (4.4, 2.2, 6.0), 1.2) for x in (-5.6, 5.6)]); add("r_roll", 1, cone((-12, -17.5, 142.6), (12, -17.5, 142.6), 4.3)); add("r_gun", .3, box((9.5, -13.6, 145), (3, 3.2, 5), .6), cone((9.5, -14, 149), (12.5, -20 + q["hair"][1] * .6, 188), .7, .3))
        else: add("r_can", 1, *two(lambda s: cone((s * 5.6, -15.8, 113), (s * 5.6, -15, 136), 5.0))); add("r_gunlit", .3, *two(lambda s: cone((s * 5.6, -15, 140), (s * 5.6, -14.8, 144), 1.8)), cone((-5.6, -14.8, 144), (5.6, -14.8, 144), 1.1)); add("r_gun", .5, cone((-5.6, -14.8, 144), (-13.5, -7, 147), 1.4), cone((-13.5, -7, 147), (-11.5, 9, 147.5), 1.4), cone((-11.5, 9, 147.5), (-6.5, 16, 150), 1.4)); add("r_pill", .2, *[cone((11.5 - 3.3 * i, 10.0 + .9 * i - .12 * i * i, 139.5 - 4.6 * i), (13.0 - 3.3 * i, 12.6 + .9 * i - .12 * i * i, 141.3 - 4.6 * i), 1.15, .5) for i in range(6)])
    if who == "scrapper":
        add("r_tan", 5, ball((0, -1, 132), (16.0, 9.8, 13)), *two(lambda s: ball((s * 6.4, 5.4, 132.5), (7.2, 4.9, 6.0))), ball((0, 0, 112), (12.4, 8.8, 14)), cone((-12.6, -2, 140.6), (12.6, -2, 140.6), 5.2)); add("r_tan", 1.2, *both(lambda s: [ball((s * 3.0, 8.6 - .2 * i, 119 - 6.2 * i), (2.9, 1.4, 2.7)) for i in range(3)]))
        add("r_hide", 2.4, *both(lambda s: [ball((s * 11.6, 1.2, 130), (6.2, 10.0, 14)), ball((s * 11.0, 1.0, 112), (5.4, 9.4, 12))]), ball((0, -6.4, 124), (14.6, 6.0, 20)), cut=(HEM, (0, 0, 126, 0, 0, -1, 24, .8)))                 # A vest without sleeves, open
        add("r_hide", .7, cone((11, 7.6, 142), (-1, 12.4, 126), 1.9, 1.9, .5), cone((-1, 12.4, 126), (-13.0, 7.0, 108), 1.9, 1.9, .5)); add("r_pill", .3, *[cone((9.8 - 4.1 * i, 9.9 + 1.4 * i - .36 * i * i, 139 - 5.6 * i), (11.2 - 4.1 * i, 12.4 + 1.4 * i - .36 * i * i, 141.4 - 5.6 * i), 1.8) for i in range(5)]); add("r_dial", .2, *[cone((11.2 - 4.1 * i, 12.4 + 1.4 * i - .36 * i * i, 141.4 - 5.6 * i), (11.9 - 4.1 * i, 13.4 + 1.4 * i - .36 * i * i, 142.4 - 5.6 * i), 1.9) for i in range(5)])
        add("r_soot", .8, *ring(13.6, 10.2, 102, 1.9, 0)); add("r_chrome", .2, *ring(14.4, 11.0, 100.4, .75, 0, tilt=-2.4)); add("r_chrome", .3, box((0, 11.2, 102), (3.6, 1.0, 2.6), .6)); add("r_jean", 3, ball((0, 0, 97), (13.6, 9.8, 8)))
def arm(add, who, i, s, sh, el, wr, u):
    """Over the arm, in the chest's frame."""
    if who in ("soldier", "soldier2"): add("r_camo", 3, ball(sh, (6.8, 7.0, 6.6)), cone(sh, el, 5.9, 5.0), cone(el, wr - u * 1.5, 5.0, 3.9), push=cloth([(el, 7, .8, (.35 * s, .2, .9)), ((sh + el) / 2, 8, .5, (.6 * s, .2, .8))])); add("r_vest", 1, ball(el, (5.4, 5.6, 5.4))); add("r_glove", .6, cone(wr - u * 4, wr + u * .5, 3.7, 3.3))
    if who == "scrapper":
        add("r_tan", 2, ball(sh, (6.6, 6.8, 6.4)), cone(sh, sh + (el - sh) * .55, 5.0, 5.3), cone(sh + (el - sh) * .55, el, 5.3, 3.7), cone(el, el + u * 8, 4.0, 4.5), cone(el + u * 8, wr, 4.5, 2.8)); add("r_hide", .6, cone(wr - u * 8, wr - u * .5, 4.6, 3.9)); x = np.cross(u, V(0, 0, 1)); x /= np.linalg.norm(x); z = np.cross(x, u); add("r_spike", .2, *[cone(wr - u * 4.5 + (x * math.cos(a) + z * math.sin(a)) * 3.8, wr - u * 4.5 + (x * math.cos(a) + z * math.sin(a)) * 7.0, 1.0, .1) for a in np.arange(6) * 1.05])
        if i == 0:                                                                                  # The hubcap, and what he has nailed through it
            o = V(s * .75, .1, .66); o = o / np.linalg.norm(o); a_ = np.cross(o, V(0, 1, 0)); a_ /= np.linalg.norm(a_); b_ = np.cross(o, a_); m = sh + o * 5.0; add("r_chrome", 1.2, *[cone(m + (a_ * math.cos(t) + b_ * math.sin(t)) * 9.4, m + (a_ * math.cos(t + .5) + b_ * math.sin(t + .5)) * 9.4, 1.3) for t in np.arange(13) * .5], *[cone(m + o * 2.4, m + (a_ * math.cos(t) + b_ * math.sin(t)) * 8.6, 1.9, 1.3) for t in np.arange(8) * .785], cone(m, m + o * 3.4, 4.4, 3.2)); add("r_spike", .2, *[cone(m + (a_ * math.cos(t) + b_ * math.sin(t)) * 6.4 + o * 1.5, m + (a_ * math.cos(t) + b_ * math.sin(t)) * 8.4 + o * 10.5, 1.3, .15) for t in np.arange(5) * 1.257])
def leg(add, who, i, s, top, kn, an):
    d = (an - kn) / np.linalg.norm(an - kn)
    if who in ("soldier", "soldier2"): add("r_boot", 1.5, cone(kn + d * 21, an, 5.2, 4.6), ball(kn + d * 20.5, (5.6, 5.6, 1.5))); add("r_vest", 1.4, ball(kn + V(0, 3.4, 0), (5.6, 4.2, 6.2)))
    if who == "scrapper": add("r_boot", 1.5, cone(kn + d * 15, an, 5.6, 4.7), ball(kn + d * 14.5, (6.0, 6.0, 1.7))); add("r_chrome", .3, *[box(kn + d * (18 + 5.5 * k) + V(s * 5.2, 0, 0), (1.1, 1.6, 1.1), .3) for k in range(3)]); add("r_hide", 1.2, ball(kn + V(0, 3.0, 0), (5.8, 4.4, 6.4))) if i == 0 else add("r_tan", .6, ball(kn + V(0, 4.0, 1), (3.0, 2.3, 3.2)))
HOLD = {"rifle": (-6, 13), "meter": (-27, -11)}                                                     # Where his right and left hand are on it
def weapon(arm, rod, add, wf, q):
    bx = lambda m, at, e, r=.5: add(m, .3, box(at, e, r), fr=wf)
    if arm == "rifle":                                                                              # Ahead is y, up is z
        bx("r_gun", (0, 2, 0), (1.9, 12, 2.9)); bx("r_gun", (0, 20, .5), (2.2, 8, 2.4)); rod("r_gunlit", (0, 27, .8), (0, 42, .8), 1.0); rod("r_gun", (0, 41, .8), (0, 47, .8), 1.6); rod("r_gun", (0, 36, .8), (0, 36.2, 4.6), .7); bx("r_gun", (0, 8, -7), (1.4, 2.4, 6.2)); rod("r_gun", (0, -5.5, -2), (0, -8.5, -8.5), 1.6, 1.8); rod("r_gun", (0, -10, .2), (0, -20, -.4), 1.6); bx("r_gun", (0, -22, -1.8), (1.6, 3.2, 4.4), .9); rod("r_gun", (0, -2, 5.4), (0, 9, 5.4), 1.9); rod("r_goggle", (0, 9, 5.4), (0, 9.5, 5.4), 1.5); bx("r_gun", (0, 3, 3.4), (.9, 3, 1.0), .2); rod("r_gunlit", (1.9, 3, 1), (2.5, 3, 1), .9)
        if q["flash"] > .05: k = q["flash"]; add("hot", 1, cone((0, 47, .8), (0, 47 + 12 * k, .8), 2.8 * k, .3), *[cone((0, 48, .8), (6.5 * k * math.cos(a), 50 + 3 * k, .8 + 6.5 * k * math.sin(a)), 1.5 * k, .2) for a in np.arange(5) * 1.257 + .5], fr=wf)
    if arm == "meter":                                                                              # There are eleven minutes left on it
        rod("r_meter", (0, -42, 0), (0, 34, 0), 1.9); add("r_concrete", 1.6, ball((0, -44, 0), (5.2, 5.6, 4.8)), ball((2, -48, 1), (3.6, 4.0, 3.6)), ball((-2.4, -40.5, -1.5), (3.0, 3.6, 3.0)), fr=wf); rod("r_meter", (0, 32, 0), (0, 37, 0), 3.0, 5.2); add("r_meter", 1.6, box((0, 46, 0), (8.0, 8.5, 4.6), 2.2), fr=wf); add("r_dial", .8, ball((0, 56, 0), (8.0, 8.4, 3.9)), fr=wf); add("r_meter", .8, *[cone((8.3 * math.cos(a), 55.5 + 8.6 * math.sin(a), 0), (8.3 * math.cos(a + .45), 55.5 + 8.6 * math.sin(a + .45), 0), 1.7) for a in np.arange(7) * .45], cone((-8.4, 54, 0), (8.4, 54, 0), 1.9), fr=wf)
        for z in (-1, 1): add("r_red", .3, box((1.2, 59.0, z * 3.6), (3.6, 2.2, .7), .3), fr=wf); rod("r_soot", (-2.2, 56.5, z * 4.1), (.5, 60.5, z * 4.0), .55); rod("r_soot", (-3.2, 47, z * 4.8), (3.2, 47, z * 4.8), .9); rod("r_chrome", (0, 42, z * 4.6), (0, 42, z * 5.6), 2.0)
        add("r_hide", .5, *ring_(-27, 2.5), *ring_(-22, 2.5), *ring_(-11, 2.5), fr=wf); add("r_spike", .3, *[cone((x * 7.5, y, 0), (x * 13.5, y + 1.5, 0), 1.4, .15) for x in (-1, 1) for y in (42, 50)], fr=wf); add("flesh", .3, ball((6.8, 49, 1.6), (2.4, 4.0, 3.9)), fr=wf)
def ring_(y, r): return [cone((r * math.cos(a) * .6, y, r * math.sin(a) * .6), (r * math.cos(a + .8) * .6, y + .4, r * math.sin(a + .8) * .6), 1.3) for a in np.arange(8) * .8]
# ---- How they move: they are alive, they are trained or they are mad, and nobody drags a foot
def _k():
    from charon_staff_moves import keys, STILL
    from charon_moves import kick
    return keys, STILL, kick
def patrol(t, run=1.):
    """Low, the rifle steady, a step that could become a run at any time."""
    keys, STILL, _ = _k(); w = 2 * math.pi * t; a, s = math.cos(w), math.sin(w)
    return dict(STILL, arm="rifle", up=-8 + 2.0 * math.cos(2 * w - .3), side=1.5 * s, roll=3.5 * s, lean=15 + 2 * math.cos(2 * w - .8), twist=16 + 6 * a, hips=-10 * a + 4, look=-15 - 5 * a, nod=3 + 2 * math.cos(2 * w - 1), tip=2 * s, jaw=.1, hair=(math.sin(w - 1), 4 * math.cos(2 * w - 1)), at=(9.5 + 1.2 * s, 21 + 1.5 * a, 119 + 1.6 * math.cos(2 * w - 1)), aim=-16 + 3 * math.cos(2 * w - 1.2), turnto=11 + 3 * a, feet=((8.5, -24 * a, max(0, 12 * s), 26 * max(0, s) * -a), (8.5, 24 * a, max(0, -12 * s), 26 * max(0, -s) * a)))
def burst(t):
    """Down on the knee a little, to the eye, three rounds. He has done this before."""
    keys, STILL, kick = _k(); u = keys(t, (0, 0), (.18, 1), (.74, 1), (1, 0)); k = sum(kick(t, a, .045) for a in (.30, .42, .54)); fl = sum(max(0, 1 - abs(t - a) / .035) for a in (.30, .42, .54)); p = patrol(.25)
    return dict(p, up=-8 - 5 * u, lean=15 + 3 * u - 4 * k, twist=16 + 12 * u - 4 * k, hips=4 + 8 * u, roll=0, side=0, look=-15 - 12 * u, tip=9 * u, nod=3 + 2 * u - 3 * k, at=(9.5 - 2.5 * u, 21 + 5 * u - 4.5 * k, 119 + 17 * u + 1.2 * k), aim=-16 + 16 * u + 4 * k, turnto=11 - 11 * u, flash=min(1, fl), jaw=.1, hair=(0, 4 * k), feet=((9, -6 - 14 * u, 0, 22 * u), (9, 6 + 14 * u, 0, 0)))
def rampage(t):
    """The meter over his shoulder, and his knees as high as they go."""
    keys, STILL, _ = _k(); w = 2 * math.pi * t; a, s = math.cos(w), math.sin(w)
    return dict(STILL, arm="meter", free=1, up=-4 + 4.2 * math.cos(2 * w - .6), side=2 * s, roll=5 * s, lean=17 + 3 * math.cos(2 * w - 1), twist=15 * a, hips=-12 * a, look=-13 * a, nod=-3 + 4 * math.cos(2 * w - 1.4), tip=7 * math.sin(w - .7), jaw=.55 + .35 * math.sin(w), hair=(1.5 * math.sin(w - 1), 3.5 * math.cos(2 * w - 1.2) - 2), at=(15 + 1.5 * s, -4 + 3 * a, 153 + 2.4 * math.cos(2 * w - 1.2)), aim=150 + 6 * math.cos(2 * w - 1.5), turnto=-10 + 3 * a, wrist=((23 + 3 * s, 12 + 19 * a, 112 + 9 * a), (0, 0, 0)), feet=((8.5, -29 * a, max(0, 19 * s), 34 * max(0, s) * -a), (8.5, 29 * a, max(0, -19 * s), 34 * max(0, -s) * a)))
def expired(t):
    """All the way back, a step, and down with all of it. Your time is up."""
    keys, STILL, kick = _k(); b = keys(t, (0, 0), (.26, 1), (.34, 1.06), (.43, 0), (1, 0)); d = keys(t, (0, 0), (.34, 0), (.43, 1), (.66, 1), (1, 0)); j = kick(t, .43, .06); sh = math.sin(t * 150) * (.43 < t < .6) * (1 - (t - .43) / .17); p = rampage(.25); r = 1 - max(b if t < .34 else 0, d, 0) if t < .26 or t > .66 else 0
    at = np.array(p["at"]) * r + (1 - r) * (np.array((7, 1, 167)) * (1 - d) + np.array((3, 42, 64 + 4 * j)) * d); return dict(p, free=1 if r > .5 else 0, up=-4 + 5 * b - 13 * d, lean=17 * r - 20 * b * (1 - d) + 30 * d, twist=-8 * b * (1 - d) + 5 * d, hips=6 * d, roll=0, side=0, look=0, nod=-6 * b - 12 * d + 3 * sh, tip=5 * sh, jaw=.5 + .5 * b + .5 * d, at=tuple(at), aim=150 * r + (1 - r) * (128 * (1 - d) + (-14 + 9 * j) * d), turnto=-10 * r, hair=(0, 6 * b - 6 * d), feet=((9.5, -10 - 12 * d, 0, 24 * d), (9.5, 8 + 25 * d, 9 * math.sin(math.pi * min(1, max(0, (t - .30) / .13))), 0)))
MOVES = {"soldier": (patrol, burst), "soldier2": (patrol, burst), "scrapper": (rampage, expired)}
WHO = {"soldier": dict(hair="raven", cloth="r_camo", hairdo="none", dress=False, cap=False, arm="rifle", wide=1.10, tall=1.04, stout=.1, male=True, road="soldier", legs="r_camo"), "soldier2": dict(hair="raven", cloth="r_camo", hairdo="none", dress=False, cap=False, arm="rifle", wide=1.16, tall=1.00, stout=.2, male=True, road="soldier2", legs="r_camo"),
       "scrapper": dict(hair="raven", cloth="r_tan", hairdo="none", dress=False, cap=False, arm="meter", wide=1.20, tall=1.10, stout=.1, male=True, road="scrapper", legs="r_jean")}
