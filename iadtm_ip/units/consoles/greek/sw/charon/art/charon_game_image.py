#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What level 1 needs to be played: every pose of everyone, the building, texts and sounds.

    charon_game_image.py <out directory>     writes art.bin, for H'4040000 in Greek's DDR, and charon_art.h

The drawings, the map and the sounds are those of the recording (charon_scene.py, charon_hospital.py, charon_sound.py);
sw/charon/charon.c has the rules. art.bin is made of 32-bit words: the images first, 4 words each {address; height - 1, width - 1;
1 if the engine turns it round, 1 if it is stored in blocks, the bytes of a row (of blocks); where its corner is from its anchor, y and x}, then what they and the header point to.
What the game turns by an angle is stored in blocks of 8 x 4 texels, or reading it would take the engine too long. The palette has a set of 256 colours
for each of DYES and one before them: the same colours, but for the maker's own on an employee, and the white of the suit, so one drawing serves all makers.
All positions are in texels, two to a unit of the map. Images of one act follow each other: all of its pictures for direction 0, then 1, to 7.
"""
import math, multiprocessing, os, struct, sys
os.environ.update(LEVEL="charon_hospital", HI="2")
import numpy as np
from PIL import Image
os.environ["CHARON_GAME"] = "1"                   # The hospital as it is in the game
import charon_scene as gs, charon_hospital as gh, charon_people as gp, charon_drops as gd, charon_sound, charon_ride
from charon_salesman import GUNS
from charon_scene_image import fewer

BASE, A = 0x04040000, gs.A
HERO, ARMS = gp.SELLER, ("rifle", "scatter", "repeater", "rocket", "pump")
FOES = ("nurse", "nurse2", "nurse3", "nurse4", "doctor", "doctor2", "inmate", "cook", "cook2", "agent", "suit", "suit2", "lethe", "lyssa", "hound", "surgeon", "director")
# Who waits in a room: n nurse, d doctor, i inmate, c cook, a man in black, b business, l, y, e, k and r the people of Lethe, Lyssa, Ate, Ker and Ara, h hound, S surgeon, D director
WAITS = {"ward": "", "lockers": "nn", "stairs": "", "pharmacy": "dly", "corridor": "nn", "lounge": "nnd", "morgue": "iiii", "theatre": "ddnS", "reception": "nnnaa", "kennel": "hhhh", "trials": "iiid", "stairs0": "", "lab": "lekrd", "board": "bbbba",
         "hall": "iih", "burner": "iih", "showers": "iiii", "store": "aah", "vault": "aaaa", "icu": "nnndd", "nursery": "", "stairs2": "", "billing": "bbbb", "waiting": "nniii", "hall2": "nnd", "canteen": "ccnn", "kitchen": "ccccc", "gifts": "nnbb",
         "cells": "iiiii", "naps": "nnn", "stairs3": "", "market": "bbbaa", "director": "Dbb", "hall3": "aan", "theatre2": "dddn", "xray": "ddna", "donors": "aaanbk", "lift": "", "lift2": "", "lift3": "", "lift4": "", "one": "n", "two_": "id", "soup": "c", "throne": "b"}
LIFTS = ("lift", "lift2", "lift3", "lift4")          # By floor. They only go up, and the stairs only down
SHUT = ("lift4", "exit")                         # The lift at the top goes nowhere
SAY = {"title": "ASCLEPIUS HOSPITAL", "start": "PRESS START", "styx": "THE RIVER STYX", "fare": "NOBODY CROSSES FOR FREE", "pad": "PLUG IN A CONTROLLER", "paused": "PLEASE HOLD", "bill": "RESURRECTION, BASIC", "owe": "YOUR SCORE", "you": "PATIENT: YOU", "again": "YOU AGAIN", "bullets": "BULLETS REMOVED", "needles": "NEEDLES REMOVED", "wounds": "WOUNDS, VARIOUS", "coat": "SHIRT, REPLACED", "bed": "BED, USED", "music": "WAITING ROOM MUSIC", "heads": "HEADS, POPPED", "effects": "SIDE EFFECTS, YOURS",
       "lethe": "LETHE (YOU ASKED FOR IT)", "total": "TOTAL", "thanks": "THANK YOU FOR DYING WITH US", "loyal": "WE VALUE YOUR LOYALTY", "double": "THE NEXT ONE COSTS DOUBLE", "declined": "YOUR INSURANCE HAS BEEN DECLINED",
       "over": "GET WELL SOMEWHERE ELSE", "clear": "LEVEL 1 CLEAR", "out": "THE DOORS TO THE STREET ARE OPEN", "down": "THE BASEMENT", "one": "FLOOR ONE", "two": "FLOOR TWO", "three": "FLOOR THREE", "surgeon": "THE HEAD SURGEON", "director": "THE DIRECTOR", "breath": "HOLD YOUR BREATH", "slow": "MAY CAUSE SLOW LEGS", "shaky": "MAY CAUSE SHAKY HANDS", "demo": "DEMONSTRATION ONLY", "ker1": "ONE PILL A LIFETIME", "ker2": "MAY CAUSE A RIVER", "ferry": "THE FERRY", "crossing": "ONE CROSSING", "lantern": "LANTERN, SHARED", "jacket": "LIFE JACKET, SOLD OUT", "refund": "NO REFUNDS. NO RETURNS.", "later": "ADDED TO YOUR NEXT BILL", "next": "WATCH YOUR STEP", "unpaid": "FERRY, UNPAID", "ride": "THIS RIDE IS BROUGHT TO YOU BY"}
CALL = {"ker": "KER", "armour": "ARMOUR", "scatter": "SCATTER", "repeater": "REPEATER", "rocket": "ROCKET", "pump": gd.NAMES["pump"], "pop": "POP", "lethe": "LETHE", "lyssa": "LYSSA", "up": "UP", "down": "DOWN", "huh": "?", "went": "SO THAT IS WHERE IT WENT", "still": "HOLD STILL", "pinch": "SMALL PINCH", "next": "NEXT PATIENT", "salt": "NEEDS SALT",
        "budget": "NO BUDGET", "never": "THIS NEVER HAPPENED", "synergy": "SYNERGY", "patient": "PATIENT", "asif": "AS IF", "again": "AGAIN?", "nope": "OUT OF ORDER", "doctor": "ASK YOUR DOCTOR"}

# Lyssa's people become those of the other makers: what is teal has another material, and the white suit is seen through a colour,
# since at a distance gloves and air tank alone don't tell them apart
DYES = {"ate": ("fire", (250, 140, 84)), "ker": ("yellow", (250, 218, 84)), "ara": ("rust", (150, 116, 88))}
TURNS = ("WOOD", "RAG", "FLUNG")                 # Of the effects
images, header = [], []                         # What the game calls an image: one of A's, by its place here
turned = set()                                 # Those of A's that the game turns
def add(*ids): images.extend(ids); return len(images) - len(ids)
def say(line): header.append(line)
def caught(f):
    """What f draws: (image, x, y, add, fixed)."""
    gs.picture = []; f(); return [q[:5] for q in gs.picture]
def table(kind, name, rows): say(f"static const {kind} {name}[] = {{"); [say("    {" + ", ".join(str(v) for v in r) + "},") for r in rows]; say("};"); say(f"#define {name}_N {len(rows)}")
def render(job):
    n, act, parts, *turns = job; return [((n, d, act, i, parts), gp.frame(n, d, act, i, parts)) for d in turns or range(8 if n.startswith(gp.SELLER) else 5) for i in range(gp.acts(n)[act][0])]
def acts(n, act, parts="both"): return add(*[gs.body(n, t, act, i, parts) for t in range(8) for i in range(gp.acts(n)[act][0])])

def people():
    jobs = [(h, a, "legs") for h in HERO for a in ("idle", "run")] + [(h + ("" if g == "rifle" else ":" + g), a, "top") for h in HERO for g in ARMS for a in ("idle", "run", "fire")] + [("seller2", "die", "both")] + [(h, "guns", "both", 4) for h in HERO] + [(f, a, "both") for f in FOES for a in ("run", "attack", "die")] + [(f + "-", a, "both", 4) for f in gp.STAFF for a in ("attack", "die")] + [("bones", a, "both") for a in ("run", "attack", "die")] + [("mybones", a, "both") for a in ("idle", "run")]
    with multiprocessing.Pool(min(16, os.cpu_count())) as pool:
        for q in pool.imap_unordered(render, jobs): gp._kept.update(q)
    say("/* Of his shirt, the torn one and the gown: legs that stand and walk; then for each gun the rest of him, that stands, walks and fires */")
    say("static const u16 HERO_LEGS[3][2] = {" + ", ".join("{%d, %d}" % (acts(h, "idle", "legs"), acts(h, "run", "legs")) for h in HERO) + "};")
    say("static const u16 HERO_TOP[3][%d][3]" % len(ARMS) + " = {" + ", ".join("{" + ", ".join("{%d, %d, %d}" % tuple(acts(h + ("" if g == "rifle" else ":" + g), a, "top") for a in ("idle", "run", "fire")) for g in ARMS) + "}" for h in HERO) + "};")
    say(f"#define HERO_DIES {acts('seller2', 'die')}")
    say("/* Finger guns, for whoever is watching: the pictures, how long each lasts, and when he says it */"); say("static const u16 HERO_ASKS[3] = {" + ", ".join(str(add(*[gs.body(h, 4, "guns", i) for i in range(len(GUNS))])) for h in HERO) + "};")
    say("static const u8 ASK_TICKS[] = {" + ", ".join(str(n) for _, n in GUNS) + "};"); say(f"#define ASK_LASTS {sum(n for _, n in GUNS)}"); say(f"#define ASK_SAYS {sum(n for _, n in GUNS[:4])}")
    say("enum { " + ", ".join("L_" + f.upper() for f in FOES) + " };")
    say("static const u16 FOE_ART[][3] = {" + ", ".join("{%d, %d, %d}" % tuple(acts(f, a) for a in ("run", "attack", "die")) for f in FOES) + "};")
    say("/* What the Second Opinion does to them, always seen from the front: the head, the rest while it swells, the rest as it falls. And the head's width and height then, 256 is as it was */")
    head = lambda f: gs.A.get(("head", f), lambda: gp.frame(f + "+", 4, "attack", 0), 44, 62 - 20, None, True); assert FOES[:len(gp.STAFF)] == tuple(sorted(gp.STAFF, key=FOES.index))
    say("static const u16 FOE_POP[][3] = {" + ", ".join("{%d, %d, %d}" % (add(head(f)), add(*[gs.body(f + "-", 4, "attack", i) for i in range(3)]), add(*[gs.body(f + "-", 4, "die", i) for i in range(14)])) for f in FOES[:len(gp.STAFF)]) + "};")
    say("/* What the X-ray leaves of them: that walks, strikes and falls; and of him: that stands and walks */")
    say("static const u16 BONES[3] = {" + ", ".join(str(acts("bones", a)) for a in ("run", "attack", "die")) + "}, MY_BONES[2] = {" + ", ".join(str(acts("mybones", a)) for a in ("idle", "run")) + "};")
    S = gh.Staff.SWELL; size = lambda p: (1 + 2.5 * (p / S) ** 1.4, .13 * math.sin(p * .62) * min(1, 3 * p / S)); say(f"#define SWELLS {S}"); say("static const u16 SWELL[][2] = {" + ", ".join("{%d, %d}" % (round(256 * s * (1 + q)), round(256 * s * (1 - q))) for s, q in map(size, range(S + 1))) + "};")

def title():
    """CHARON in letters of stone and gold; the O is the coin that he takes."""
    H = "##..##"; font = {"C": (".#####", "######", *("##....",) * 3, "######", ".#####"), "H": (H, H, H, "######", H, H, H), "A": (".####.", "######", H, H, "######", H, H), "R": ("#####.", "######", H, "#####.", "####..", "##.##.", H), "N": (H, "###.##", "######", "######", "##.###", H, H)}
    k = 10; w = 7 * k + 2; a = np.zeros((7 * k + 12, 6 * w, 4), np.uint8); cx, cy = 4 * w + 3 * k, 4 + 3.5 * k; coin = ((X := np.arange(6 * w)[None]) - cx) ** 2 / (3.2 * k) ** 2 + (np.arange(7 * k + 12)[:, None] - cy) ** 2 / (3.6 * k) ** 2; Y, X = np.mgrid[:a.shape[0], :a.shape[1]]; m = np.zeros(a.shape[:2], bool)
    for i, c in enumerate("CHARON"):
        if c == "O": m |= coin < 1; continue
        for y, r in enumerate(font[c]):
            for x, v in enumerate(r):
                if v == "#": m[4 + y * k:4 + y * k + k, i * w + x * k:i * w + x * k + k] = True
    edge = lambda dy, dx: m & ~np.roll(m, (dy, dx), (0, 1)); far = np.zeros_like(m)
    for d in range(1, 7): far |= np.roll(m, (d, d // 2), (0, 1))
    a[far] = (70, 30, 14, 255); t = np.floor(np.clip((Y - 4) / (7 * k), 0, .99) * 5)[..., None] / 4; a[m, :3] = (np.array((255, 226, 120)) * (1 - t) + np.array((214, 96, 34)) * t)[m] // 10 * 10; a[m, 3] = 255
    for d in (1, 2): a[edge(d, 0) | edge(0, d)] = (255, 244, 190, 255); a[edge(-d, 0) | edge(0, -d)] = (150, 66, 24, 255)
    a[(coin > .64) & (coin < .72)] = (150, 66, 24, 255)
    for y, row in enumerate(gp.MAKERS["toxic"][3].split()):                                     # On it a skull
        for x, v in enumerate(row):
            if v == "#": a[round(cy) - 16 + 4 * y:round(cy) - 12 + 4 * y, round(cx) - 18 + 4 * x:round(cx) - 14 + 4 * x] = (110, 44, 20, 255)
    return Image.fromarray(a, "RGBA")

def ferry():
    """The boat he stands in, from its side: planks, a high bow and stern, and a lamp on a hook at the bow."""
    w, h = 196, 84; a = np.zeros((h, w, 4), np.uint8); X = np.arange(w); u = (X - 92) / 88; top = 46 - 20 * np.abs(np.clip(u, -1, 1)) ** 4; low = 74 - 22 * np.abs(np.clip(u, -1, 1)) ** 3; wood = ((44, 26, 20), (74, 44, 28), (110, 68, 38), (150, 98, 52))
    for x in X[np.abs(u) < 1]:
        for y in range(round(top[x]), round(low[x])):
            f = (y - top[x]) / (low[x] - top[x]); a[y, x] = (*wood[3 if y - top[x] < 3 else 0 if int(f * 4) != int((y - 1 - top[x]) / (low[x] - top[x]) * 4) or (x + 31 * int(f * 4)) % 47 == 0 else 2 if f < .3 else 1], 255)
    for y in range(6, 32): a[y, 176:179] = (*wood[1], 255)
    a[4:7, 176:190] = (*wood[2], 255); a[7:10, 188:190] = (*wood[0], 255); a[10:22, 184:194] = (*wood[0], 255); a[12:20, 186:192] = (255, 226, 120, 255); a[14:18, 188:190] = (255, 244, 190, 255)
    m = a[..., 3] > 0; e = m.copy()
    for d in ((1, 0), (-1, 0), (0, 1), (0, -1)): e |= np.roll(m, d, (0, 1))
    a[e & ~m] = (14, 11, 16, 255); return Image.fromarray(a, "RGBA")

def effects():
    """Short things: E_<name> is the first of its images, one after the other."""
    soft, art = gs.soft, gs.art; tiny = lambda n, cs: [soft((n, i, c), 2, 2, c, ((2, 255),)) for i, c in enumerate(cs)]
    e = {**{f"DUST{s}": [gs.puff(k, s, (112, 104, 98)) for k in range(5)] for s in (12, 16, 26)}, "BOOM": [art(f"boom{k}", 64) for k in range(6)], "BOOM2": [art(f"boom{k}", 48) for k in range(6)],
         "BLAST": [soft(("blast", o), 190, 130, (255, 150, 50), ((1, o // 3), (.7, o * 2 // 3), (.4, o))) for o in (90, 72, 48, 27)], "SPARK": [soft(("spark", k), 3 - k // 2, 3 - k // 2, c, ((2, 255),)) for k, c in enumerate(((255, 240, 160), (252, 183, 58), (238, 106, 30), (160, 42, 18)))],
         "HIT": [art(f"boom{i}", z) for i, z in ((1, 9), (2, 12), (4, 13))], "GOO": tiny("bit", ((178, 226, 92), (110, 160, 50), (60, 96, 30))), "STEEL": tiny("bit", ((255, 226, 150), (238, 130, 40), (120, 60, 30))), "BLOOD": tiny("bit", ((214, 60, 44), (150, 30, 28), (90, 16, 20))),
         "FLASH": [art(f"flash{k}", 14, 22.5 * i) for i in range(16) for k in (0, 1)], "LAMP": [soft(("lamp", o), 84, 52, (255, 170, 80), ((1, o // 3), (.65, o * 2 // 3), (.35, o))) for o in (48, 24)],
         "SPLAT": [gs.splat(k, gs.GOO) for k in range(4)], "OIL": [gs.splat(k, gs.OIL) for k in range(4)], "SCORCH": [soft("scorch", 72, 44, (10, 8, 10), ((1, 60), (.75, 110), (.45, 150)))], "CRATER": [A.get("crater", gs.crater, 24, 15)], "DENIED": [A.get("denied", gs.denied, 30, 12)],
         "RING": [soft(("ring", o), 46, 30, (255, 226, 120), ((1, o), (.7, o // 2))) for o in (90, 60, 30)], **{f"SHADE{w}": [soft(("shade", w), w, w // 2, (0, 0, 0), ((1, 70), (.8, 120)))] for w in (22, 30, 46)},
         "FIND": [soft(("find", c), 34, 21, c, ((1, 26), (.72, 52), (.42, 88))) for c in ((255, 170, 60), (80, 220, 190))], "WOOD": [soft(("wood", 0), 5, 2, (147, 114, 63), ((2, 255),))], "RAG": [soft(("rag", 0), 5, 3, (242, 196, 48), ((2, 255),))],
         "BULLET": [art("bullet", 6, (11.25 * i + 90) % 360) for i in range(32)], "THEIRS": [gs.bullet(22.5 * i) for i in range(16)], "NEEDLE": [gs.syringe(22.5 * i) for i in range(16)], "AIR": [gs.air(k) for k in range(4)], "MISSILE": [gs.missile(22.5 * i) for i in range(16)],
         "ICON": [gs.icon(k) for k in (*ARMS, "armour", "lethe", "lyssa", "ker")], "GOODS": [A.get(("solid", k), lambda k=k: gs.SOLID[k], 16, 33) for k in ("crate", "crate2", "fuel")], "ORDER": [A.get("order", gh.order, 15, 17, None, True)], "CITY": [A.get("city", gh.city, 0, 0, None, True)],
         "FLUNG": [A.get(("flung", f, k), lambda f=f, k=k: gp.flung(f, k), 22, 22, None, True) for f in gp.FLUNG for k in range(gp.TUMBLE)], "CRACK": [gs.crack(0), gs.crack(1)], "NAME": [A.get("charon", title, 0, 0, None, True)], "FERRY": [A.get("ferry", ferry, 0, 0, None, True)],
         "DIGIT": [gs.glyph(c, True, *gs.PALE) for c in "0123456789"], "TIMES": [gs.glyph(c, True, *gs.HOT) for c in "x12345"]}
    say("enum { " + ", ".join(f"E_{k} = {add(*v)}" for k, v in e.items()) + " };"); turned.update(i for k in TURNS for i in e[k])
    water = np.random.default_rng(9).uniform(-1, 1, 54); stops = (0, (8, 6, 16)), (150, (40, 14, 34)), (185, (96, 30, 36)), (186, (74, 40, 40)), (200, (22, 48, 46)), (240, (6, 20, 24)); say("/* Behind the title: the sky, and the river Styx */")
    say("static const u32 TITLE_BACK[240] = {" + ", ".join("0x%02X%02X%02X" % tuple(round(max(0, float(np.interp(l, [q for q, _ in stops], [c[i] for _, c in stops])) * (1 + (.28 * water[l - 186] if l > 185 else 0)))) for i in range(3)) for l in range(240)) + "};")
    C = gs.Flung.COMES; say(f"#define FLUNG_KINDS {len(gp.FLUNG)}"); say(f"#define FLUNG_COMES {C}"); say(f"#define FLUNG_STICKS {gs.Flung.STICKS}")
    def flight(big, t): f = t / C; near = 1 / (1 / .55 + (1 / big - 1 / .55) * f); q = (near - .55) / (big - .55); return "{%d, %d, %d}" % (round(256 * near), round(256 * q), round(256 * 44 * math.sin(math.pi * f) * (1 - q)))
    say("/* What flies at the screen, by how large it gets, the last one past it: its size, how far it is, both of 256, and how high it is thrown, in 256ths of a unit */")
    say(f"static const s16 FLIGHT[4][{C + 1}][3] = {{" + ", ".join("{" + ", ".join(flight(b, t) for t in range(C + 1)) + "}" for b in (2.7, 3.2, 3.7, 6.0)) + "};")
    points = sorted({n * k for n in (25, 50, 100, 150, 200, 250, 500, 2000) for k in range(1, 6)}); say(f"static const u16 POINTS[] = {{{', '.join(map(str, points))}}};"); say(f"#define POINTS_N {len(points)}")
    one = lambda f: caught(f)[0][0]
    say(f"#define W_POINTS {add(*[one(lambda: gs.words(str(n), 0, 0, gs.GOLD)) for n in points])}")
    say("enum { " + ", ".join(f"W_{k.upper()} = {add(one(lambda: gs.words(v, 0, 0, gs.HOT if k == "pop" else gs.GOLD if k in gd.GUNS or k in gd.UPGRADES else gs.PALE)))}" for k, v in CALL.items()) + " };")
    say("enum { " + ", ".join(f"B_{k.upper()} = {add(one(lambda: gh.big(v, 0, 0)))}" for k, v in SAY.items()) + " };")
    say("/* What the loudspeakers say: two lines each */"); say("static const u16 NEWS[][2] = {" + ", ".join("{%d, %d}" % tuple(add(one(lambda: gh.big(q, 0, 0))) for q in v) for v in gh.NEWS) + "};"); say(f"#define NEWS_N {len(gh.NEWS)}")
    say("/* The bill's own digits, a comma and an x: pale, and in gold */")
    say(f"enum {{ B_PALE = {add(*[one(lambda: gh.big(c, 0, 0)) for c in '0123456789,x'])}, B_GOLD = {add(*[one(lambda: gh.big(c, 0, 0, gs.GOLD)) for c in '0123456789,x'])}, B_TOTAL_GOLD = {add(one(lambda: gh.big('TOTAL', 0, 0, gs.GOLD)))} }};")

def building(words):
    """The map: rooms, doors, what stands and hangs where, and where one can see and go."""
    w = gh.Hospital(); rooms = list(gh.ROOMS); K = gs.K
    say("enum { " + ", ".join("R_" + r.upper() for r in rooms) + " };")
    table("room_t", "ROOM", [(*gh.ROOMS[r][:4], f'"{WAITS[r]}"') for r in rooms])
    half = {}
    def panel(n):
        d = w.doors[n]; d.f = 0.0; k = d.look, d.x1 - d.x0
        if k not in half: half[k] = add(caught(d.show)[0][0])
        return half[k]
    inside = lambda n: "R_" + n.upper() if n in rooms else -1
    table("door_t", "DOOR", [(d.x0, d.x1, d.y0, panel(n), inside(n), int(n in SHUT)) for n, d in w.doors.items()]); say(f"#define DOOR_EXIT {list(w.doors).index('exit')}"); say(f"static const u8 LIFT_DOOR[4] = {{{', '.join(str(list(w.doors).index(n)) for n in LIFTS)}}};")
    # The floor of each room, without what the wall below it hides; and what is seen of it in the openings of that wall
    tiles = []
    def tile(x0, y0, x1, y1, room):
        for x in range(x0, x1, 400): b = min(x1, x + 400); tiles.append((K * x, K * y0, add(A.get(("ground", x, y0, b, y1), lambda: gh.GROUND.crop((K * x, K * y0, K * b, K * y1)).convert("RGBA"), 0, 0, None, True)), room))
    for r in rooms: x0, y0, x1, y1, _ = gh.ROOMS[r]; tile(x0, y0, x1, y1 - gh.WALL, "R_" + r.upper())
    for n, d in w.doors.items(): tile(d.x0, d.y0 - gh.WALL, d.x1, d.y0 + 12, -1)
    for b in range(0, gh.LH, gh.FLOOR): tile(460, b + 182 - gh.WALL, 512, b + 194, -1)
    tile(708, 0, 1040, 58 - gh.WALL, -1); tile(696, 210, 708, 270, "R_RECEPTION"); table("tile_t", "TILE", tiles)
    # What stands: all that front() draws, but for doors, which move, and the city behind the windows
    things = []; w.hero.mode = "act"; w.hero.arm = "rifle"; w.hud_on = True; w.stuck_lifts = set()
    for y, f in w.front():
        if isinstance(getattr(f, "__self__", None), gh.Door): continue
        q = caught(f)
        if any(A.ids.get("city") == s[0] for s in q): continue
        for i, X, Y, light, _ in q:
            wall = next((k for k, v in A.ids.items() if v == i))[0] in ("across", "down"); at = [r for r, (x0, y0, x1, y1, _) in gh.ROOMS.items() if x0 <= X <= x1 and y0 <= Y - 1 <= y1]
            things.append((round(16 * y), round(X * K) + A.off[i][0], round(Y * K) + A.off[i][1], add(i), "R_" + at[0].upper() if at and not wall else -1, int(wall)))
    table("thing_t", "THING", sorted(things)); table("goods_t", "GOODS", [(("crate", "crate2", "fuel").index(b["k"]), b["x"], b["y"]) for b in w.solid])
    beds = [(t[2] + 24, t[3] - 6) for t in w.things if t[0] == "bed" and t[1] != ("body",) and not w.grid[int(t[3] - 6) // 6, int(t[2] + 24) // 6]]
    say("/* Beside the beds that nobody is dead in: where he wakes up */"); table("bed_t", "BED", beds)
    say(f"static const u16 CITY_Y[] = {{{', '.join(str(y) for y in sorted({y0 for _, _, y0 in gh.ACROSS if any(q[2] == y0 + 12 for q in gh.WINDOWS)}))}}};")
    def bits(m): m = np.pad(m, ((0, 0), (0, -m.shape[1] % 32))); return struct.pack(f"<{m.size // 32}I", *(int(v) for v in (m.reshape(-1, 32).astype(np.uint64) << np.arange(31, -1, -1, dtype=np.uint64)).sum(1)))
    walk = w.map.copy()
    for x0, y0, x1, y1 in w.props: walk[max(0, int(y0) // 2):int(y1) // 2 + 1, max(0, int(x0) // 2):int(x1) // 2 + 1] = True
    for n, d in w.doors.items(): d.lock = False
    w.block(); say(f"enum {{ MAP_W = {(w.map.shape[1] + 31) // 32}, MAP_H = {w.map.shape[0]}, GRID_W = {w.grid.shape[1]}, GRID_H = {w.grid.shape[0]}, GRID_WORDS = {(w.grid.shape[1] + 31) // 32} }};")
    words["SIGHT"], words["WALK"], words["GRID"] = bits(w.map), bits(walk), bits(w.grid)

def main():
    out = sys.argv[1]; os.makedirs(out, exist_ok=True); extra = {}; people(); effects(); building(extra)
    q = [round(65536 * math.sin(2 * math.pi * i / 256)) for i in range(256)]; say("static const s32 SINE[256] = {" + ", ".join(map(str, q)) + "};"); say("static const unsigned char ARC[65] = {" + ", ".join(str(round(math.atan(i / 64) * 128 / math.pi)) for i in range(65)) + "};")
    ids = sorted(set(images)); dots = {}; found = {}
    for i in ids:
        a = np.asarray(A.ims[i]).astype(np.int64); o = (a[..., 3] * 16 + 127) // 255; key = np.where(o > 0, a[..., 0] << 24 | a[..., 1] << 16 | a[..., 2] << 8 | o, 0); u, inv, n = np.unique(key, return_inverse=True, return_counts=True); found[i] = u.tolist(), inv, key.shape
        for k, m in zip(u.tolist(), n.tolist()):
            if k: dots[k] = dots.get(k, 0) + m
    now = fewer(dots); colors = {0: 0}; [colors.setdefault(now[k], len(colors)) for k in sorted(dots)]
    data = bytearray(16 * len(images)); kept = {}; blocks = {}; where = {}
    def put(b, on=8): data.extend(bytes(-len(data) % on)); a = len(data); data.extend(b); return BASE + a
    def words(w): return struct.pack(f"<{len(w)}I", *[v & 0xFFFFFFFF for v in w])
    for i in ids:
        u, inv, (h, w) = found[i]; t = np.zeros((h, (w + 7) // 8 * 8), np.uint8); t[:, :w] = np.array([colors[now[k]] if k else 0 for k in u])[inv].reshape(h, w); row = t.shape[1]; assert w <= 1024 and h <= 1024
        if i in turned:
            t = np.pad(t, ((0, -h % 4), (0, 0))).reshape(-1, 4, row // 8, 8).swapaxes(1, 2).tobytes(); at = blocks[t] if t in blocks else blocks.setdefault(t, put(t, 32))
            ox, oy = A.off[i]; where[i] = at, h - 1 << 16 | w - 1, 1 << 30 | 4 * row, (oy & 0xFFFF) << 16 | ox & 0xFFFF; continue
        if (t == t[0]).all(): t, row = t[:1], 0
        m = np.zeros_like(t); m[:, :w] = t[:, :w][:, ::-1]; t, m = t.tobytes(), m.tobytes(); flip = t not in kept and m in kept
        ox, oy = A.off[i]; where[i] = kept[m] if flip else kept[t] if t in kept else kept.setdefault(t, put(t)), h - 1 << 16 | w - 1, flip << 31 | row, (oy & 0xFFFF) << 16 | ox & 0xFFFF
    data[:16 * len(images)] = b"".join(words(where[i]) for i in images)
    for k, b in extra.items(): say(f"#define {k} ((u32 *)0x{put(b):08X}u)")
    charon_ride.write(put, words, say)
    pal = [(int(k & 255) << 24) | int(k >> 8) for k in colors]; pal += [0] * (256 - len(pal)); ramp = {r << 16 | g << 8 | b: i for i, (r, g, b) in enumerate(gp.RAMPS["teal"])}; teal = len(ramp)
    white = {r << 16 | g << 8 | b for r, g, b in gp.RAMPS["white"]}
    def dye(c, to, seen):
        q = gp.RAMPS[to]; k = c & 0xFFFFFF
        if k in ramp: k = int.from_bytes(bytes(q[ramp[k] + (len(q) > teal)]), "big")
        elif k in white: k = sum((k >> n & 255) * v // 255 << n for n, v in zip((16, 8, 0), seen))
        return c & 0xFF000000 | k
    assert sum(c & 0xFFFFFF in ramp for c in pal) == teal, "Lyssa's colours aren't all there"; pal += [dye(c, *to) for to in DYES.values() for c in pal[:256]]; assert len(pal) <= 1024
    say("/* Banks of the palette, of 16 colours, for employees in the colours of */"); say("enum { " + ", ".join(f"DYE_{k.upper()} = {16 * (i + 1)}" for i, k in enumerate(DYES)) + " };")
    say(f"#define PALETTE ((const u32 *)0x{put(words(pal)):08X}u)"); say(f"#define COLORS {len(pal)}")
    all_ = {**charon_sound.EFFECTS, **charon_sound.VOICES}; first = sum(len(q) for q in charon_sound.instruments().values())
    say(f"#define SOUND ((const u32 *)0x{charon_sound.image(put, words, [(0, 0, 0, .6)], [], charon_sound.VOICES):08X}u)"); say("enum { " + ", ".join(f"S_{k.upper()} = {first + i}" for i, k in enumerate(all_)) + " };")
    say("/* How loud each is; and how much it matters: 0 cuts nothing off, and the more it matters the less cuts it off */")
    say("static const u16 LOUD[] = {" + ", ".join(str(round(v[2] * charon_sound.LOUD)) for v in all_.values()) + "};"); say("static const u8 MATTERS[] = {" + ", ".join(str(0 if k in charon_sound.CHATTER else charon_sound.MATTERS.get(k, 1)) for k in all_) + "};")
    say(f"#define SOUND_STEP {round(65536 * charon_sound.RATE / charon_sound.FS)}"); say(f"#define SOUND_PICTURE {round(charon_sound.RATE / charon_sound.PIC)}"); say(f"#define S_FIRST {first}")
    open(f"{out}/charon_art.h", "w").write("/* Made by sw/charon/art/charon_game_image.py: don't change it */\n" + "\n".join(header) + "\n"); open(f"{out}/art.bin", "wb").write(data)
    print(f"art.bin: {len(data)} bytes, {len(images)} images of which {len(kept) + len(blocks)} differ, {len(colors)} colours in {len(pal) // 256} sets"); assert len(data) + BASE <= 0x08000000, "more than Greek's DDR"

if __name__ == "__main__": main()
