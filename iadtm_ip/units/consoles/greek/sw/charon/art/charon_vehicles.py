# Author: Kyle D. Gilsdorf
"""What stands in the street: an ambulance, a van of the government's, an army truck and a taxi, and each of them burnt out. Solid bodies, in the way of charon_staff.
2 cm to a unit; x along it, its front at +x, y to whoever looks, z up. All of it dirty, dented and dull: nobody has washed a car since the outbreak."""
import functools, math, numpy as np, charon_figure as c
from PIL import Image, ImageDraw, ImageFont
from charon_figure import V, F, ball, cone, box, Part, turn, frame, noise3
c.RGB.update({"v_amb": (140, 140, 130), "v_ambdoor": (132, 132, 122), "v_gov": (34, 36, 42), "v_olive": (72, 74, 46), "v_canvas": (92, 88, 60), "v_cab": (158, 116, 38), "v_pane": (22, 32, 40), "v_tyre": (26, 25, 27), "v_rim": (92, 94, 98), "v_under": (20, 19, 21), "v_plastic": (38, 38, 42), "v_bare": (104, 108, 112), "v_lampred": (126, 26, 20), "v_lampblue": (30, 52, 118), "v_lampamb": (176, 92, 22), "v_lampwhite": (182, 180, 160), "v_sign": (250, 196, 84), "v_sheet": (132, 132, 122), "v_wood2": (96, 72, 46), "v_spring": (60, 58, 58)})
c.SHINE.update({**{k: (.05, 10) for k in ("v_amb", "v_ambdoor", "v_gov", "v_cab", "v_lampred", "v_lampblue", "v_lampamb", "v_lampwhite")}, **{k: (.02, 7) for k in ("v_olive", "v_canvas", "v_tyre", "v_under", "v_plastic", "v_sheet", "v_wood2", "v_spring")}, "v_pane": (.22, 26), "v_rim": (.10, 14), "v_bare": (.10, 14), "v_sign": (0, 1)})
BURNT = [False]
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
STAFF = "...#... .#####. ##.#... .###... ...###. ...#.## .#####. ...#... ...#...".split()
@functools.lru_cache(None)
def letters(text, high): f = ImageFont.truetype(FONT, high * 4); b = f.getbbox(text); im = Image.new("L", (b[2] - b[0] + 8, b[3] - b[1] + 8)); ImageDraw.Draw(im).text((4 - b[0], 4 - b[1]), text, font=f, fill=255); return np.asarray(im, F) / 255
def wrote(p, text, x, z, high):
    """Where text is on a side, the right way round on both: x its middle, z its middle, in units."""
    a = letters(text, 16); k = a.shape[0] / high; s = np.sign(p[:, 1]); u = (a.shape[1] / 2 + (p[:, 0] - x) * s * k).astype(int); v = (a.shape[0] / 2 - (p[:, 2] - z) * k).astype(int); ok = (u >= 0) & (v >= 0) & (u < a.shape[1]) & (v < a.shape[0]); o = np.zeros(len(p), F); o[ok] = a[v[ok], u[ok]]; return o
def staff(p, x, z, k):
    u = ((p[:, 0] - x) * np.sign(p[:, 1]) / k + 3.5).astype(int); v = ((z - p[:, 2]) / k + 4.5).astype(int); ok = (u >= 0) & (v >= 0) & (u < 7) & (v < 9); g = np.array([[q == "#" for q in r] for r in STAFF]); o = np.zeros(len(p), bool); o[ok] = g[v[ok], u[ok]]; return o
mix = lambda q, k, rgb: q * (1 - k[:, None]) + k[:, None] * np.array(rgb, F)
PAINT = ("v_amb", "v_ambdoor", "v_gov", "v_olive", "v_canvas", "v_cab", "v_sheet")
_colour = c.colour
def colour(m, p, n):
    if m not in c.RGB or m not in ("v_amb", "v_ambdoor", "v_gov", "v_olive", "v_canvas", "v_cab", "v_pane", "v_tyre", "v_rim", "v_under", "v_plastic", "v_bare", "v_lampred", "v_lampblue", "v_lampamb", "v_lampwhite", "v_sign", "v_sheet", "v_wood2", "v_spring"): return _colour(m, p, n)
    q = np.tile(np.array(c.RGB[m], F), (len(p), 1)); x, y, z = p.T; side = np.abs(y) > 36
    if BURNT[0]:
        if m == "v_pane": return np.full_like(q, 9)
        f = noise3(p, 30, 3) + .5 * noise3(p, 8, 9) + .25 * noise3(p, 2.5, 10); q = np.tile(np.array((34, 31, 30), F), (len(p), 1)) * (1 + .25 * noise3(p, 3, 1))[:, None]
        q = mix(q, np.clip(f * 1.1 - .28, 0, .62), (70, 43, 30)); q = mix(q, np.clip((noise3(p, 20, 21) + .4 * noise3(p, 4, 22)) * 1.3 - .5, 0, .5), (88, 85, 81)); q = mix(q, np.clip(-f * 2 - .6, 0, .9), (12, 11, 12)); return q * (.8 + .2 * np.clip(z / 90, 0, 1))[:, None]
    if m == "v_amb":
        q = mix(q, ((np.abs(z - 47) < 5.5) & side) * .92, (168, 76, 26)); q = mix(q, ((np.abs(z - 39.5) < 1) & side) * .8, (40, 62, 110))
        q = mix(q, wrote(p, "AMBULANCE", -50, 68, 13) * side * .92, (136, 30, 24)); q = mix(q, staff(p, -126, 96, 3.2) * side * .9, (38, 62, 120)); q = mix(q, wrote(p, "ASCLEPIUS HOSPITAL", -56, 107, 6) * side * .85, (52, 60, 70)); q = mix(q, wrote(p, "WE COME TO YOU", -66, 30, 6) * side * .8, (60, 60, 62))
    if m == "v_gov": q = mix(q, wrote(p, "GOV", -72, 47, 17) * side * .9, (178, 178, 168)); q = mix(q, wrote(p, "NOTHING TO SEE", -72, 32, 5.5) * side * .8, (128, 128, 122))
    if m == "v_olive": q = mix(q, wrote(p, "GOV 4471", 96, 52, 8) * side * .75, (20, 20, 16))
    if m == "v_canvas":
        r = np.abs((x + 150) % 41 - 20.5); q *= (1 - .22 * np.exp(-((r - 20.5) / 2.2) ** 2) + .07 * np.sin(z * .32 + 2 * noise3(p, 16, 5)))[:, None]; u, v = (x + 62), (z - 104); q = mix(q, ((np.abs(u) + np.abs(v) < 13) & (np.abs(u) + np.abs(v) > 6) & side) * .8, (120, 34, 26))
        q = mix(q, ((z < 78) & (np.abs((x * 1.0) % 12 - 6) < 1)) * .5, (40, 38, 26))
    if m == "v_cab":
        ch = ((x // 5 + z // 5) % 2 == 0) & (np.abs(z - 46) < 5) & side; q = mix(q, ch * .9, (24, 23, 22)); q = mix(q, ((np.abs(z - 46) < 5) & side & ~ch) * .6, (190, 184, 166)); q = mix(q, wrote(p, "TAXI", -14, 33, 11) * side * .9, (26, 24, 22))
    if m == "v_sign": q = mix(q, wrote(p, "OFF DUTY", 0, 0, 7.5) * (np.abs(y) > 3), (40, 18, 6)); return q
    if m == "v_pane":
        q *= (1 + .35 * np.clip(z / 110, 0, 1) + .5 * np.clip(noise3(p, 22, 4), 0, 1))[:, None]; w = np.abs(np.sin(x * .05 + z * .09) * 3 % 1 - .5); q = mix(q, np.clip(noise3(p, 7, 12) * 1.4 - .25, 0, .5), (78, 76, 66)); return q
    if m == "v_tyre": q *= (1 + .3 * np.sin(np.arctan2(z - 18, x % 60 - 30) * 26) * (np.abs(y) > 999))[:, None]; return mix(q, np.clip(.25 + noise3(p, 6, 2), 0, .6), (62, 54, 44))
    # Dirt thrown up from the street, what the rain has run down, scratches to the metal and rust round them
    low = np.clip(1.05 - z / 46, 0, 1); q = mix(q, np.clip(low * (.62 + .55 * noise3(p, 9, 2)), 0, .82), (58, 49, 40)); run = np.clip(noise3(p * np.array((1, 1, .12), F), 4.5, 7) * 1.5 - .30, 0, .5) * side; q = mix(q, run, (44, 40, 36))
    q *= (1 + .10 * noise3(p, 18, 6) + .05 * noise3(p, 3, 8))[:, None]
    if m in PAINT and m not in ("v_canvas", "v_sheet"):
        f = .62 * noise3(p, 24, 31) + .5 * noise3(p, 7, 32) + .3 * noise3(p, 2.6, 33) + .35 * low; q = mix(q, np.clip(f * 3.2 - 1.95 + .5 * low, 0, .75), (74, 50, 36)); q = mix(q, np.clip(f * 5 - 4.1, 0, .85), (42, 30, 25)); sc = np.abs(noise3(p * np.array((.25, 1, 2.4), F), 7, 51)); q = mix(q, np.clip(1 - sc / .035, 0, 1) * (noise3(p, 26, 52) > .12) * .6, (118, 118, 112))
    if m in ("v_amb", "v_ambdoor", "v_cab"): b = noise3(p * np.array((1, 1, .45), F), 8, 71) + .3 * noise3(p, 3, 72); q = mix(q, np.clip(b * 5 - 3.0, 0, .85) * np.clip((x - 20) / 50, 0, 1), (78, 17, 13))
    return q
c.colour = colour
def wheel(P, x, y, r=18, flat=0):
    s = 1 if y > 0 else -1; z = r - flat; P += [Part("v_under", 1, ball((x, y - 1.5 * s, z + 3), (r + 5, 6, r + 5))), Part("v_tyre", 1, ball((x, y + 1 * s, z), (r + flat * .4, 7.5, r - flat * .5))), Part("v_rim", 1, ball((x, y + 5.0 * s, z), (r * .56, 4.4, r * .56))), Part("v_under", .5, *[ball((x + r * .32 * math.cos(a), y + 8.6 * s, z + r * .32 * math.sin(a)), (1.5, 1.2, 1.5)) for a in np.arange(5) * 1.2566])]
def lean(a, at): return frame(turn("y", a), (0, 0, 0), at)
def bar(P, x, z, w, a, b):
    P += [Part("v_plastic", .6, box((x, 0, z), (5.5, w, 2), 1)), Part(a, 1, box((x, w * .52, z + 5), (5, w * .42, 4), 2)), Part(b, 1, box((x, -w * .52, z + 5), (5, w * .42, 4), 2)), Part("v_bare", .5, box((x, 0, z + 5), (5.6, w * .08, 4.6), 1))]
def ambulance():
    P = []; H = 46
    P += [Part("v_under", 2, box((0, 0, 18), (142, 40, 7), 2)), Part("v_amb", 1.5, box((-52, 0, 72), (96, H, 50), 5)), Part("v_amb", 7, box((84, 0, 44), (60, H - 2, 22), 8), box((70, 0, 74), (34, H - 4, 24), 9))]                  # What is behind, the cab, its bonnet
    P += [Part("v_pane", 1, box((0, 0, 0), (2.5, H - 9, 20), 2), fr=lean(-24, (104, 0, 80))), *[Part("v_pane", 1, box((74, s * (H - 4), 80), (17, 1.6, 12), 2)) for s in (-1, 1)], *[Part("v_pane", 1, box((-4, s * (H + .2), 92), (22, 1.2, 12), 2)) for s in (-1, 1)]]
    P += [Part("v_plastic", 1, box((143, 0, 27), (5, H, 6), 3), box((-149, 0, 24), (4, H, 5), 2)), Part("v_plastic", .5, *[box((145.5, 0, 38 + 4 * k), (1.2, 24, .9), .4) for k in range(4)]), *[Part("v_lampwhite", 1, ball((142, s * 34, 46), (4, 8, 6))) for s in (-1, 1)]]
    for s in (-1, 1):
        P += [Part("v_under", .3, box((50, s * (H - 1.2), 58), (.7, 1.4, 34), .3), box((92, s * (H - 1.2), 50), (.7, 1.4, 20), .3), box((-30, s * (H + .2), 66), (.7, .8, 42), .3), box((22, s * (H + .2), 66), (.7, .8, 42), .3)), Part("v_bare", .5, box((58, s * (H - .5), 56), (5, 1.6, 1.4), .6), box((-22, s * (H + .8), 62), (5, 1.4, 1.4), .6)), Part("v_plastic", 1, box((98, s * (H + 6), 72), (3, 5, 8), 2)), Part("v_bare", 1, box((-52, s * (H + .6), 24), (80, 1.6, 2), 1))]
        P += [Part("v_lampred", 1, box((-142, s * (H - 1), 112), (4, 2, 4), 1.5)), Part("v_lampamb", 1, box((36, s * (H - 1), 112), (4, 2, 4), 1.5))]
    bar(P, 46, 124, 34, "v_lampred", "v_lampblue"); P += [Part("v_bare", 1, box((-60, 0, 124), (22, 20, 3), 2)), Part("v_plastic", 1, box((-110, 0, 124), (12, 12, 3), 1.5)), Part("v_plastic", .5, *[box((-60 + 8 * k, 0, 127.5), (1.2, 17, 1), .5) for k in (-2, -1, 0, 1, 2)])]
    # Its back stands open, and who was in it is not any more
    P += [Part("v_ambdoor", 1, box((0, 0, 0), (2.5, 21, 44), 2), fr=frame(turn("z", -62), (0, -21, 0), (-148, 46, 72))), Part("v_under", 1, box((-149, 0, 72), (1.2, 40, 44), 1)), Part("v_bare", .8, cone((-206, 20, 31), (-150, 20, 31), 1.5), cone((-206, -10, 31), (-150, -10, 31), 1.5), *[cone((-200, y, 30), (-194, y, 4), 1.3) for y in (20, -10)]), Part("v_sheet", 2, box((-178, 5, 35), (27, 15, 3), 2.5), ball((-199, 5, 39), (7, 11, 4)), cone((-170, 21, 34), (-176, 25, 8), 5, 2.4))]
    for x in (88, -96):
        for s in (-1, 1): wheel(P, x, s * 42, 18, 5 if (x, s) == (88, 1) else 0)
    return P
def government():
    P = []; H = 42
    P += [Part("v_under", 2, box((0, 0, 17), (120, 36, 7), 2)), Part("v_gov", 8, box((-26, 0, 60), (96, H, 40), 9), box((76, 0, 44), (46, H - 2, 23), 9)), Part("v_gov", 2, box((-26, 0, 98), (88, H - 8, 4), 3))]
    P += [Part("v_pane", 1, box((0, 0, 0), (2.5, H - 8, 21), 2), fr=lean(-33, (76, 0, 79))), *[Part("v_pane", 1, box((x, s * (H - .2), 77), (w, 1.4, 11), 2)) for s in (-1, 1) for x, w in ((40, 18), (-8, 22), (-64, 26))]]
    P += [Part("v_plastic", 1, box((122, 0, 25), (5, H, 7), 3), box((-123, 0, 25), (4, H, 6), 2)), Part("v_bare", .8, *[cone((127, s * 20, 22), (127, s * 20, 50), 2) for s in (-1, 1)], cone((127, -34, 46), (127, 34, 46), 2), cone((127, -34, 32), (127, 34, 32), 2)), *[Part("v_lampwhite", 1, ball((121, s * 32, 46), (4, 8, 5))) for s in (-1, 1)]]
    for s in (-1, 1):
        P += [Part("v_under", .3, *[box((x, s * (H + .1), 57), (.7, 1, 34), .3) for x in (62, 18, -34)]), Part("v_bare", .5, *[box((x, s * (H + .8), 58), (5, 1.3, 1.3), .6) for x in (28, -28)]), Part("v_plastic", 1, box((66, s * (H + 6), 66), (3, 5, 7), 2)), Part("v_plastic", 1, cone((-100, s * (H + 3), 18), (90, s * (H + 3), 18), 2.6)), Part("v_lampred", 1, box((-121, s * 34, 62), (3, 4, 9), 1))]
    bar(P, 30, 102, 28, "v_lampblue", "v_lampblue"); P += [Part("v_plastic", .5, *[cone((-90 + 14 * k, 12 * (-1) ** k, 101), (-92 + 14 * k, 12 * (-1) ** k, 138 - 5 * k), .9, .4) for k in range(4)]), Part("v_bare", 2, ball((-26, 0, 108), (17, 17, 7))), Part("v_plastic", 1, cone((-26, 0, 100), (-26, 0, 108), 5)), Part("v_lampwhite", 1, ball((56, 34, 100), (5, 5, 5))), Part("v_plastic", 1, ball((53, 34, 100), (5, 6, 6)))]
    for x in (78, -78):
        for s in (-1, 1): wheel(P, x, s * 38, 18)
    return P
def army():
    P = []; H = 48
    P += [Part("v_under", 2, box((-6, 0, 28), (152, 34, 6), 2)), Part("v_olive", 1.5, box((-62, 0, 48), (98, H, 12), 2)), Part("v_canvas", 10, box((-62, 0, 88), (96, H - 1, 26), 7), *[cone((-62 - 92, y, 112), (-62 + 92, y, 112), 15) for y in (-26, 0, 26)])]
    P += [Part("v_under", .6, *[cone((-158.5, y, 62), (-158.5, y, 106), 3) for y in (-24, -8, 8, 24)]), Part("v_olive", 1, *[box((-62, s * (H + 1), 38 + 10 * k), (97, 1.4, 1.5), .6) for s in (-1, 1) for k in (0, 1, 2)])]
    P += [Part("v_olive", 3, box((70, 0, 70), (29, H - 6, 32), 5), box((118, 0, 56), (36, 30, 18), 5)), Part("v_olive", 3, *[box((122, s * 38, 44), (32, 10, 5), 4) for s in (-1, 1)]), Part("v_pane", 1, box((99, 0, 84), (1.8, 35, 11), 1.5), *[box((72, s * (H - 5.4), 84), (16, 1.4, 11), 1.5) for s in (-1, 1)])]
    P += [Part("v_bare", .5, box((99.8, 0, 84), (1.6, 1.4, 12), .5)), Part("v_plastic", .6, *[box((154.5, y, 54), (1.2, 1.6, 13), .5) for y in np.arange(-22, 23, 7.3)]), Part("v_olive", 1, box((157, 0, 28), (5, 46, 6), 2)), *[Part("v_lampwhite", 1, ball((154, s * 38, 50), (4, 7, 7))) for s in (-1, 1)], Part("v_plastic", .6, *[cone((158, s * 26, 30), (158, s * 26, 52), 1.6) for s in (-1, 1)], cone((158, -26, 50), (158, 26, 50), 1.6))]
    for s in (-1, 1):
        P += [Part("v_under", .3, box((52, s * (H - 5.6), 64), (.7, 1.2, 26), .3), box((92, s * (H - 5.6), 64), (.7, 1.2, 26), .3)), Part("v_plastic", 1, box((100, s * (H + 5), 82), (2.5, 5, 9), 1.5)), Part("v_plastic", 2, cone((28, s * (H - 6), 30), (44, s * (H - 6), 30), 10)), Part("v_olive", 1, box((8, s * (H - 4), 27), (8, 7, 10), 2), box((-10, s * (H - 4), 27), (8, 7, 10), 2))]
    P += [Part("v_plastic", 1, cone((44, -38, 60), (44, -38, 128), 3.2)), Part("v_lampamb", 1, ball((60, 0, 106), (6, 6, 6))), Part("v_plastic", 1, box((60, 0, 102), (8, 8, 2), 1)), Part("v_tyre", 1, ball((42, 30, 92), (5, 18, 18))), Part("v_rim", 1, ball((39, 30, 92), (4, 9, 9)))]
    for x, r in ((122, 21), (-60, 21), (-110, 21)):
        for s in (-1, 1): wheel(P, x, s * 42, r)
    return P
def taxi():
    P = []; H = 40
    P += [Part("v_under", 2, box((0, 0, 15), (112, 34, 6), 2)), Part("v_cab", 6, box((0, 0, 36), (118, H, 15), 9), ball((100, 0, 38), (24, 38, 13)), ball((-102, 0, 40), (22, 38, 14))), Part("v_cab", 5, box((-14, 0, 68), (42, H - 9, 7), 6)), Part("v_cab", 2, *[cone((a, s * 32, 50), (b, s * 29, 70), 2.6) for s in (-1, 1) for a, b in ((56, 26), (-2, -4), (-74, -54))])]
    P += [Part("v_pane", 2, box((-12, 0, 59), (46, H - 9.5, 9), 3)), Part("v_pane", 1, box((0, 0, 0), (2, 30, 15), 1.5), fr=lean(-52, (43, 0, 60))), Part("v_pane", 1, box((0, 0, 0), (2, 30, 14), 1.5), fr=lean(48, (-66, 0, 61)))]
    P += [Part("v_plastic", 1, box((120, 0, 24), (5, H, 6), 3), box((-121, 0, 25), (5, H, 6), 3)), Part("v_plastic", .5, *[box((122, 0, 33 + 3.4 * k), (1.2, 22, .8), .4) for k in range(4)]), *[Part("v_lampwhite", 1, ball((118, s * 30, 38), (5, 7, 5))) for s in (-1, 1)], *[Part("v_lampred", 1, box((-121, s * 30, 40), (3, 8, 4), 1.5)) for s in (-1, 1)]]
    for s in (-1, 1): P += [Part("v_under", .3, *[box((x, s * (H + .2), 36), (.6, 1, 14), .3) for x in (44, -6, -56)]), Part("v_bare", .5, *[box((x, s * (H + .9), 43), (4.5, 1.2, 1.2), .5) for x in (4, -46)]), Part("v_plastic", 1, box((48, s * (H + 4), 54), (3, 4.5, 4), 1.5))]
    P += [Part("v_plastic", .6, box((-14, 0, 76), (27, 7, 2), 1)), Part("v_sign", 1, box((0, 0, 0), (28, 5, 8), 2), fr=frame(np.eye(3), (0, 0, 0), (-14, 0, 86)))]
    for x in (72, -72):
        for s in (-1, 1): wheel(P, x, s * 36, 17, 7 if (x, s) == (-72, 1) else 0)
    return P
KINDS = {"ambulance": ambulance, "government": government, "army": army, "taxi": taxi}; LONG = {"ambulance": 300, "government": 250, "army": 320, "taxi": 244}
SCALE = .86                                     # Dots to a unit: as large as they are beside people
def draw(kind, turned=0, burnt=False, scale=SCALE, ss=2):
    """Where its middle stands is in the middle of the picture; and how far down."""
    BURNT[0] = burnt; P = KINDS[kind]()
    if burnt: P = [q for q in P if q.m not in ("v_sign", "v_sheet")]
    a = math.radians(-turned); k = V(-.38, .80, .50); im = c.draw(scale, turned, 52, ss, {}, True, (460, 330, 232), 1.0, parts=P, light=k); BURNT[0] = False; return im, (232 - 90 * (1 - math.cos(math.radians(52)))) * scale
