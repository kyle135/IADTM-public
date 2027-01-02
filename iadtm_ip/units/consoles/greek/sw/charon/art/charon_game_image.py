#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What Charon needs to be played: every pose of everyone, the hospital, the road, texts and sounds.

    charon_game_image.py <out directory>     writes art.bin, for H'4040000 in Greek's DDR, and charon_art.h

The drawings, the map and the sounds are those of the recording (charon_scene.py, charon_hospital.py, charon_sound.py);
sw/charon/charon.c has the rules. art.bin is made of 32-bit words: the images first, 4 words each {address; height - 1, width - 1;
1 if the engine turns it round, 1 if it is stored in blocks, 1 if it has no palette, 5 bits 0, 1 if it is smooth and its edge repeats, 1 if it is smooth, 6 bits for its bank of the palette, the bytes of a row (of blocks); where its corner is from its anchor, y and x}, then what they and the header point to.
The hospital's furniture and signs (pictures/) have no palette but 32,768 colours, in two bytes a texel. What the game turns by an angle is stored in blocks of 8 x 4 texels, or reading it would take the engine too long. The palette has four sets of 256 colours:
of most things, and one for each of BANKS. Others take the place of the second and the fourth on the road, the river, the walkway and in the makers' building.
All positions are in texels, two to a unit of the map. Images of one act follow each other: all of its pictures for direction 0, then 1, to 7.
"""
import concurrent.futures, hashlib, math, os, pickle, struct, zlib, sys
os.environ.update(LEVEL="charon_hospital", HI="2")
import numpy as np
from PIL import Image
os.environ["CHARON_GAME"] = "1"                   # The hospital as it is in the game
import charon_scene as gs, charon_hospital as gh, charon_people as gp, charon_drops as gd, charon_sound, charon_ride, charon_road, charon_lab, charon_goods, charon_backdrop, charon_city, charon_dawn, charon_river2, charon_works, charon_walkway_image, charon_river_image, charon_title, charon_hero, charon_voice, charon_metal, charon_light, charon_cast
from charon_scene_image import fewer

BASE, A = 0x04040000, gs.A
HERO, ARMS = charon_hero.WEAR, ("rifle", "scatter", "repeater", "rocket", "pump")
SMOOTH = tuple(charon_cast.CAST)                # These are drawn in 16 directions and twice as many pictures; they have to come first
FOES = SMOOTH; OLD = [f for f in FOES if f not in SMOOTH]; SWELL = [f for f in OLD if f in gp.STAFF]
# Who waits in a room: n nurse, d doctor, i inmate, c cook, a man in black, b business, l, y, e, k and r the people of Lethe, Lyssa, Ate, Ker and Ara, h hound, v a rat, S surgeon, D director
WAITS = {"ward": "", "lockers": "nn", "stairs": "", "pharmacy": "dly", "corridor": "nn", "lounge": "nnd", "morgue": "iiiivvv", "theatre": "ddnS", "reception": "nnnaa", "kennel": "hh", "trials": "", "stairs0": "", "lab": "lek", "board": "bb",
         "hall": "i", "burner": "iivvv", "showers": "ivvv", "store": "a", "vault": "aa", "icu": "nnndd", "nursery": "", "stairs2": "", "billing": "bbbb", "waiting": "nniii", "hall2": "nnd", "canteen": "ccnn", "kitchen": "cccccvvvv", "gifts": "nnbb",
         "cells": "iiiiihvv", "naps": "nnn", "stairs3": "", "market": "bbbaa", "director": "Dbb", "hall3": "aanr", "theatre2": "dddn", "xray": "ddna", "donors": "aaanbk", "lift": "", "lift2": "", "lift3": "", "lift4": "", "one": "n", "two_": "id", "soup": "c", "throne": "b"}
LIFTS = ("lift", "lift2", "lift3", "lift4")          # By floor. They only go up, and the stairs only down
SHUT = ("lift3", "lift4", "exit")                         # The lift at the top goes nowhere
SAY = {"title": "ASCLEPIUS HOSPITAL", "start": "PRESS START", "styx": "THE RIVER STYX", "fare": "NOBODY CROSSES FOR FREE", "pad": "PLUG IN A CONTROLLER", "paused": "PLEASE HOLD", "bill": "RESURRECTION, BASIC", "owe": "YOUR SCORE", "you": "PATIENT: YOU", "again": "YOU AGAIN", "bullets": "BULLETS REMOVED", "needles": "NEEDLES REMOVED", "wounds": "WOUNDS, VARIOUS", "coat": "SHIRT, REPLACED", "bed": "BED, USED", "music": "WAITING ROOM MUSIC", "heads": "HEADS, POPPED", "effects": "SIDE EFFECTS, YOURS",
       "lethe": "LETHE (YOU ASKED FOR IT)", "total": "TOTAL", "thanks": "THANK YOU FOR DYING WITH US", "loyal": "WE VALUE YOUR LOYALTY", "double": "THE NEXT ONE COSTS DOUBLE", "declined": "YOUR INSURANCE HAS BEEN DECLINED",
       "over": "GET WELL SOMEWHERE ELSE", "clear2": "LEVEL 2 CLEAR", "road": "THE ROAD", "hospital": "THE HOSPITAL", "burning": "THE RIVER AGAIN", "works": "ONE OVERHEAD WAY", "watch": "WATCH", "key": "THE HEAD SURGEON HAS THE KEY", "sign": "THE DIRECTOR HAS TO SIGN FIRST", "lobby": "THE WAY OUT", "backto": "DISCHARGE: WHERE YOU CAME IN", "halt": "STOP THE LINE", "halted": "THE LINE HAS STOPPED", "here": "THE LIFT IS HERE", "clear3": "FLOORS ONE AND TWO CLEAR", "six": "THE OWNERS ARE ON SIX", "help": "THE ARMY IS HERE TO HELP", "witness": "BYSTANDERS, YOURS", "lab": "THE LAB MAKES HOUSE CALLS", "reverse": "THIS VEHICLE IS REVERSING", "save": "SAVE THE SAMPLES", "plan": "THE OUTBREAK IS ON SCHEDULE", "plan2": "AND UNDER BUDGET", "plan3": "PAGE 9: THE OTHER PLANETS", "clear": "LEVEL 1 CLEAR", "out": "THE DOORS TO THE STREET ARE OPEN", "down": "THE BASEMENT", "one": "FLOOR ONE", "two": "FLOOR TWO", "three": "FLOOR THREE", "surgeon": "THE HEAD SURGEON", "director": "THE DIRECTOR", "breath": "HOLD YOUR BREATH", "slow": "MAY CAUSE SLOW LEGS", "shaky": "MAY CAUSE SHAKY HANDS", "demo": "DEMONSTRATION ONLY", "ker1": "ONE PILL A LIFETIME", "ker2": "MAY CAUSE A RIVER", "ker3": "THIS IS YOUR SECOND", "surcharge": "RETURN CUSTOMER FEE", "jacket2": "LIFE JACKET, GLOWS", "lantern2": "LANTERN, PART TIME", "ferry": "THE FERRY", "crossing": "ONE CROSSING", "lantern": "LANTERN, SHARED", "jacket": "LIFE JACKET, SOLD OUT", "refund": "NO REFUNDS. NO RETURNS.", "later": "ADDED TO YOUR NEXT BILL", "next": "WATCH YOUR STEP", "unpaid": "FERRY, UNPAID", "ride": "THIS RIDE IS BROUGHT TO YOU BY"}
CALL = {"ker": "KER", "armour": "ARMOUR", "scatter": "SCATTER", "repeater": "REPEATER", "rocket": "ROCKET", "pump": gd.NAMES["pump"], "pop": "POP", "lethe": "LETHE", "lyssa": "LYSSA", "up": "UP", "down": "DOWN", "huh": "?", "went": "SO THAT IS WHERE IT WENT", "still": "HOLD STILL", "pinch": "SMALL PINCH", "next": "NEXT PATIENT", "salt": "NEEDS SALT",
        "budget": "NO BUDGET", "never": "THIS NEVER HAPPENED", "synergy": "SYNERGY", "patient": "PATIENT", "asif": "AS IF", "again": "AGAIN?", "nope": "OUT OF ORDER", "doctor": "ASK YOUR DOCTOR", "curfew": "CURFEW", "mine": "MINE", "oops": "NOT COVERED", "suit": "MY SUIT", "breathe": "BREATHE IN"}

BANKS = ("ate", "ker", "ara")                   # Of the palette, after the first: once of the makers' people in other colours, now of the staff; of him and the makers' people; and of what has light on it
# What carries letters stays sharp when the camera is near, and so do the rain and the darkness, which are dots. What meets others of its kind repeats its edge; all else gets a soft one
LETTERS = ("plate", "poster", "order", "denied", "words", "glyph", "big", "charon", "solid", "goods", "icon", "works", "gloom", "rain", "dark"); LETTERED = ("tv", "machine", "desk", "barrier", "screen", "tank", "pallet")
MEETS = ("ground", "across", "down", "leaf", "panel", "walkway")
def look(k, clear): k = k if isinstance(k, tuple) else (k,); return 0 if k[0] in LETTERS or k[0] == "thing" and k[1] in LETTERED or k[:2] == ("road", "house") or k[:2] == ("walkway", "rain") else 3 << 22 if k[0] in MEETS or not clear else 1 << 22
TURNS = ("WOOD", "RAG", "FLUNG")                 # Of the effects
CAST = ("soldier", "soldier2", "scrapper", "burner", "ghoul", "bystander", "bystander2")     # Of the road
RUNS = 1792                                    # The road is one more floor of the map, below the others, that no lift or stairs go to
images, header = [], []                         # What the game calls an image: one of A's, by its place here
WORKS = RUNS + 448                             # And so is the makers' building
on_road = set()                                # Those with the road's own colours
on_river = set()                               # And the first crossing's
on_walkway = set()                             # And with the walkway's
on_light = set()                               # And with those of the hospital's floors and walls, which have light on them
on_works = set()                               # And with the building's
of_staff, of_hero = set(), set()               # And with the staff's, and his
spoken = []                                     # What the loudspeakers say, as samples
deep = set()                                   # Those without a palette
bare = set()                                   # Nor these, with 256 steps of opacity
turned = set()                                 # Those of A's that the game turns
ONES = 1 << 24                                  # From here on: a picture of SMOOTH's
smooth = []                                     # (who, movement, direction, number), and 1 if it is turned round
def add(*ids): images.extend(ids); return len(images) - len(ids)
def say(line): header.append(line)
def caught(f):
    """What f draws: (image, x, y, add, fixed)."""
    gs.picture = []; f(); return [q[:5] for q in gs.picture]
def table(kind, name, rows): say(f"static const {kind} {name}[] = {{"); [say("    {" + ", ".join(str(v) for v in r) + "},") for r in rows]; say("};"); say(f"#define {name}_N {len(rows)}")
def render(job):
    n, act, parts, *turns = job; return [((n, d, act, i, parts), gp.frame(n, d, act, i, parts)) for d in turns or range(8 if n.startswith(gp.SELLER) else 5) for i in range(gp.acts(n)[act][0])]
def acts(n, act, parts="both"): return add(*[gs.body(n, t, act, i, parts) for t in range(8) for i in range(gp.acts(n)[act][0])])

def ground(n):
    """In which picture of each death he lies, sits or kneels."""
    o = []; c = charon_cast; n = c.CAST[n]
    if n in c.BEASTS: silly, usual = (round(v * (c.FALLS - 1)) for v in c.beasts.LIES[n]); return usual, silly, usual
    for f in (c.dies.DEATHS[n][1], c.dies.DEATHS[n][0], c.dies.GONE.get(n, c.dies.DEATHS[n][1])):
        q = [f(i / (c.FALLS - 1)) for i in range(c.FALLS)]; o.append(min(c.FALLS - 4, next((i for i, p in enumerate(q) if abs(p.get("fall", 0)) > 84 or p.get("up", 0) < -60 or p.get("lean", 0) < -76), 24)))
    return tuple(o)
def smoothly(n, act):
    """All pictures of a movement, direction after direction. Of those drawn from the one side, the other side is the mirrored one."""
    w, k = charon_cast.WAYS[act], charon_cast.COUNT[act]; first = len(smooth); smooth.extend(((n, act, min(d, w - d), i), d > w // 2) for d in range(w) for i in range(k)); return add(*range(ONES + first, ONES + len(smooth)))

def in_two(t):
    """Where to cut a picture into an upper and a lower part, each as wide as it needs: (row, x and width of the one, of the other), or None where that saves nothing. Each has a row of the other, for what is smooth at the cut."""
    on = t > 0; h, w = t.shape; l = np.where(on.any(1), on.argmax(1), w); r = np.where(on.any(1), w - on[:, ::-1].argmax(1), 0)
    if h < 8: return None
    l1, r1, l2, r2 = np.minimum.accumulate(l), np.maximum.accumulate(r), np.minimum.accumulate(l[::-1])[::-1], np.maximum.accumulate(r[::-1])[::-1]; c = np.arange(2, h - 2)
    size = (c + 1) * ((r1[c] - l1[c] + 7) & ~7) + (h - c + 1) * ((r2[c - 1] - l2[c - 1] + 7) & ~7); k = int(size.argmin())
    if size[k] > .92 * h * ((w + 7) & ~7): return None
    c = k + 2; return c, int(l1[c]), int(r1[c] - l1[c]), int(l2[c - 1]), int(r2[c - 1] - l2[c - 1])
def himself(part, wear, gun, act, ways=range(charon_hero.WAYS)):
    """The same of him: none of his is a mirrored one."""
    k = {**charon_hero.LEGS, **charon_hero.TOPS, "die": charon_hero.FALLS, "asks": charon_hero.ASKS}[act]; first = len(smooth); smooth.extend(((part, wear, gun, act, d, i), False) for d in ways for i in range(k)); return add(*range(ONES + first, ONES + len(smooth)))

cast = {}                                       # Their pictures
def people(out):
    cast.update(charon_cast.pictures(out)); neck = {f: charon_cast.neck(cast, f) for f in SMOOTH if f not in charon_cast.WHOLE}; cast.update(charon_hero.pictures(out))
    jobs = [(f, a, "both") for f in OLD + list(CAST) for a in ("run", "attack", "die")] + [(f + "-", a, "both", 4) for f in SWELL for a in ("attack", "die")] + [("bones", a, "both") for a in ("run", "attack", "die")] + [("mybones", a, "both") for a in ("idle", "run")]
    # Drawn once for as long as nothing changes that they are drawn with. An executor, not a Pool: that waits for ever when a worker is gone
    here = os.path.dirname(os.path.abspath(__file__)); key = hashlib.sha256(repr((jobs, gp.K)).encode() + b"".join(open(f"{here}/charon_{f}.py", "rb").read() for f in ("art", "people", "salesman", "hospital", "scene", "drops"))).hexdigest(); at = f"{out}/figures.pickle"; old = None
    if os.path.exists(at):
        with open(at, "rb") as f: old = {k: Image.frombytes("RGBA", size, zlib.decompress(b)) for k, (size, b) in pickle.load(f).items()} if f.read(64) == key.encode() else None
    if old is None:
        old = {}
        with concurrent.futures.ProcessPoolExecutor(min(16, os.cpu_count())) as pool:
            for q in pool.map(render, jobs): old.update(q)
        with open(at + ".new", "wb") as f: f.write(key.encode()); pickle.dump({k: (q.size, zlib.compress(q.convert("RGBA").tobytes(), 1)) for k, q in old.items()}, f)
        os.replace(at + ".new", at)
    gp._kept.update(old)
    say("/* Of his leisure suit, the torn one and the gown: legs that stand and walk; then for each gun the rest of him, that stands, walks and fires */")
    say("static const u16 HERO_LEGS[3][2] = {" + ", ".join("{%d, %d}" % tuple(himself("legs", h, None, a) for a in ("idle", "run")) for h in HERO) + "};")
    say("static const u16 HERO_TOP[3][%d][3]" % len(ARMS) + " = {" + ", ".join("{" + ", ".join("{%d, %d, %d}" % tuple(himself("top", h, g, a) for a in ("idle", "run", "fire")) for g in ARMS) + "}" for h in HERO) + "};")
    say(f"#define HERO_DIES {himself('all', 'gown', None, 'die', range(0, charon_hero.WAYS, 2))}"); say("/* How many pictures of each there are: of his legs, of the rest of him, of his end in 8 directions, and of his finger guns */"); say(f"enum {{ HIS_WAYS = {charon_hero.WAYS}, HIS_IDLE = {charon_hero.TOPS['idle']}, HIS_RUN = {charon_hero.TOPS['run']}, HIS_FIRE = {charon_hero.TOPS['fire']}, HIS_FALL = {charon_hero.FALLS}, HIS_ASKS = {charon_hero.ASKS} }};"); assert charon_hero.LEGS["idle"] == charon_hero.TOPS["idle"] and charon_hero.LEGS["run"] == charon_hero.TOPS["run"]
    say("/* Finger guns, for whoever is watching: the pictures, how long all of them last, and when he says it */"); say("static const u16 HERO_ASKS[3] = {" + ", ".join(str(himself("all", h, None, "asks", (8,))) for h in HERO) + "};")
    say(f"#define ASK_LASTS {3 * charon_hero.ASKS}"); say(f"#define ASK_SAYS {round(.22 * 3 * charon_hero.ASKS)}")
    say("enum { " + ", ".join("L_" + f.upper() for f in FOES + CAST) + " };")
    say("/* Of each: that walks, strikes and dies; and of those before SMOOTH, another way to die, which is seldom and not serious. These have STEPS pictures of a step in 16 directions and DYING of a death in 8, the others 12 and 14 in 8 */")
    say("static const u16 FOE_ART[][4] = {" + ", ".join("{%d, %d, %d, %d}" % (tuple(smoothly(f, a) for a in ("run", "attack", "die", "silly")) if f in SMOOTH else (*(acts(f, a) for a in ("run", "attack", "die")), 0)) for f in FOES + CAST) + "};"); say(f"enum {{ SMOOTH = {len(SMOOTH)}, STEPS = {charon_cast.STEPS}, DYING = {charon_cast.FALLS} }};")
    say("/* Of those: when his blow lands or his shot goes off, in 1/16 of a picture of 12; how far a step takes him; and the picture of a death in which he comes to the ground: of the usual one, the other, and without his head */")
    say("static const u8 LANDS[SMOOTH] = {" + ", ".join(str(round(charon_cast.LANDS[f] * 192)) for f in SMOOTH) + "}, STRIDE[SMOOTH] = {" + ", ".join(str(charon_cast.STRIDE[f]) for f in SMOOTH) + "}, GROUND[SMOOTH][3] = {" + ", ".join("{%d, %d, %d}" % ground(f) for f in SMOOTH) + "};")
    on_road.update(gs.body(f, t, a, i, "both") for f in CAST for a in ("run", "attack", "die") for t in range(8) for i in range(gp.acts(f)[a][0]))
    say("/* What the Second Opinion does to them, always seen from the front: the head, the rest while it swells, the rest as it falls. And the head's width and height then, 256 is as it was */")
    head = lambda f: gs.A.get(("head", f), lambda: gp.frame(f + "+", 4, "attack", 0), 44, 62 - 20, None, True); assert SWELL == OLD[:len(SWELL)]
    say("static const u16 FOE_POP[][3] = {" + ", ".join("{%d, %d, %d}" % ((add(head(f)), add(*[gs.body(f + "-", 4, "attack", i) for i in range(3)]), add(*[gs.body(f + "-", 4, "die", i) for i in range(14)])) if f in SWELL else (0, 0, 0) if f in charon_cast.WHOLE else (smoothly(f, "head"), smoothly(f, "swell"), smoothly(f, "gone"))) for f in SMOOTH + tuple(SWELL)) + "};"); say("static const u8 NECK[] = {" + ", ".join(str(neck.get(f, 40)) for f in SMOOTH + tuple(SWELL)) + "};      /* And how high above where he stands the head is put on */")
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

def gloom():
    """The dark round him in the basement: nothing is drawn beyond it. As black as the screen is behind all sprites, and its 16 steps are mixed."""
    Y, X = np.mgrid[:480, :480] + .5; d = np.hypot(X - 240, Y - 240) / 239; t = np.clip((d - .22) / .76, 0, 1); a = .22 + .78 * (t * t * (3 - 2 * t)); grain = np.array(((0, 8, 2, 10), (12, 4, 14, 6), (3, 11, 1, 9), (15, 7, 13, 5))) / 16 + 1 / 32
    a = np.minimum(16, np.floor(a * 16 + np.tile(grain, (120, 120)))); q = np.zeros((480, 480, 4), np.uint8); q[..., :3] = (6, 6, 10); q[..., 3] = np.round(a * 255 / 16); return Image.fromarray(q, "RGBA")
def even(name, w, h, v, most, steep):
    """Light and shadows: an ellipse of one grey whose opacity falls evenly to nothing at its edge, in 256 steps and so without a palette. In dots."""
    def make():
        y, x = np.mgrid[:h, :w] + .5; d = np.minimum(1, np.hypot(x / w * 2 - 1, y / h * 2 - 1)); q = np.full((h, w, 4), v, np.uint8); q[..., 3] = np.round(255 * most * (1 - d * d) ** steep); return Image.fromarray(q, "RGBA")
    return A.get(("even", name), make, w / 4, h / 4, None, True)
def mist(w, h):
    """Mist that repeats in both directions: slow noise, in its opacity alone."""
    def make():
        r = np.random.default_rng(7); f = np.hypot(np.fft.fftfreq(h)[:, None] * h * 1.9, np.fft.fftfreq(w)[None] * w * 1.3); v = np.real(np.fft.ifft2(np.fft.fft2(r.normal(size=(h, w))) / np.maximum(f, 1.6) ** 1.9)); v = np.clip(((v - v.min()) / (v.max() - v.min()) - .18) / .72, 0, 1)
        q = np.full((h, w, 4), 255, np.uint8); q[..., 3] = np.maximum(1, np.round(255 * v * v * (3 - 2 * v))); return Image.fromarray(q, "RGBA")
    return A.get(("even", "mist"), make, 0, 0, None, True)
def effects():
    """Short things: E_<name> is the first of its images, one after the other."""
    soft, art = gs.soft, gs.art; tiny = lambda n, cs: [soft((n, i, c), 2, 2, c, ((2, 255),)) for i, c in enumerate(cs)]
    e = {**{f"DUST{s}": [gs.puff(k, s, (112, 104, 98)) for k in range(5)] for s in (12, 16, 26)}, "BOOM": [art(f"boom{k}", 64) for k in range(6)], "BOOM2": [art(f"boom{k}", 48) for k in range(6)],
         "MIST": [mist(256, 128)], "GLOW": [even("glow", 128, 84, 255, .95, 2)], "SPARK": [soft(("spark", k), 3 - k // 2, 3 - k // 2, c, ((2, 255),)) for k, c in enumerate(((255, 240, 160), (252, 183, 58), (238, 106, 30), (160, 42, 18)))],
         "HIT": [art(f"boom{i}", z) for i, z in ((1, 9), (2, 12), (4, 13))], "GOO": tiny("bit", ((178, 226, 92), (110, 160, 50), (60, 96, 30))), "STEEL": tiny("bit", ((255, 226, 150), (238, 130, 40), (120, 60, 30))), "BLOOD": tiny("bit", ((214, 60, 44), (150, 30, 28), (90, 16, 20))),
         "FLASH": [art(f"flash{k}", 14, 22.5 * i) for i in range(16) for k in (0, 1)], "LAMP": [soft(("lamp", o), 84, 52, (255, 170, 80), ((1, o // 3), (.65, o * 2 // 3), (.35, o))) for o in (48, 24)],
         "SPLAT": [gs.splat(k, gs.GOO) for k in range(4)], "OIL": [gs.splat(k, gs.OIL) for k in range(4)], "SCORCH": [soft("scorch", 72, 44, (10, 8, 10), ((1, 60), (.75, 110), (.45, 150)))], "CRATER": [A.get("crater", gs.crater, 24, 15)], "DENIED": [A.get("denied", gs.denied, 30, 12)],
         "RING": [soft(("ring", o), 46, 30, (255, 226, 120), ((1, o), (.7, o // 2))) for o in (90, 60, 30)], **{f"SHADE{w}": [even(f"shade{w}", w * 13 // 5 & ~1, w * 13 // 10, 0, .62, 1.3)] for w in (14, 22, 30, 46)},
         "FIND": [soft(("find", c), 34, 21, c, ((1, 26), (.72, 52), (.42, 88))) for c in ((255, 170, 60), (80, 220, 190))], "WOOD": [soft(("wood", 0), 5, 2, (147, 114, 63), ((2, 255),))], "LEASH": [soft(("leash", 0), 2, 2, (84, 52, 32), ((2, 255),))], "ICE": tiny("bit", ((214, 236, 246), (140, 180, 206), (86, 124, 158))), "RAG": [soft(("rag", 0), 5, 3, (242, 196, 48), ((2, 255),))],
         "BULLET": [art("bullet", 6, (11.25 * i + 90) % 360) for i in range(32)], "THEIRS": [gs.bullet(22.5 * i) for i in range(16)], "NEEDLE": [gs.syringe(22.5 * i) for i in range(16)], "AIR": [gs.air(k) for k in range(4)], "MISSILE": [gs.missile(22.5 * i) for i in range(16)],
         "ICON": [gs.icon(k) for k in (*ARMS, "armour", "lethe", "lyssa", "ker", "suit", "card", "permit")], "GOODS": [A.get(("goods", k), lambda q=q: q, q.width // 2, q.height - 5) for k in ("crate", "crate2", "fuel") for q in (charon_goods.goods(k),)], "GLOOM": [A.get("gloom", gloom, 120, 120, None, True)], "BED": [A.get(("thing", "bed", "empty", "clean"), lambda: gh.thing("bed", "empty", "clean"), 13.5, 57.5, None, True)], "ORDER": [A.get("order", gh.order, 15, 17, None, True)], "CITY": [A.get("city", gh.city, 0, 0, None, True)],
         "FLUNG": [A.get(("flung", f, k), lambda f=f, k=k: gp.flung(f, k), 22, 22, None, True) for f in gp.FLUNG for k in range(gp.TUMBLE)], "CRACK": [gs.crack(0), gs.crack(1)], "NAME": [A.get("charon", title, 0, 0, None, True)],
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
    say("/* What the loudspeakers say: two lines at a time (0: none), and how many pictures after the voice begins each comes */")
    page, news, k = [], [], 0
    for i in range(len(charon_voice.SAID)):
        x, when = charon_voice.read(i); n = len(page)
        for q in charon_voice.pages(i):
            assert len(q) < 3 and all(len(v) <= 37 for v in q); id_ = [add(one(lambda: gh.big(v, 0, 0))) for v in q] + [0]; at = [round(when[k + m] * charon_sound.PIC) if k + m < len(when) else 0 for m in (0, 1)]; page.append((*id_[:2], *at)); k += 2
        k = 0; spoken.append(x); news.append((n, len(page) - n, round(len(x) / charon_voice.RATE * charon_sound.PIC), charon_voice.SAID[i][1] != "c"))
    say("static const struct { u16 text[2], at[2]; } PAGE[] = { " + ", ".join("{ { %d, %d }, { %d, %d } }" % q for q in page) + " };"); say("static const struct { u16 page, pages, lasts, joke; } NEWS[] = { " + ", ".join("{ %d, %d, %d, %d }" % q for q in news) + " };"); say(f"#define NEWS_N {len(news)}")
    say("/* The bill's own digits, a comma and an x: pale, and in gold */")
    say(f"enum {{ B_PALE = {add(*[one(lambda: gh.big(c, 0, 0)) for c in '0123456789,x'])}, B_GOLD = {add(*[one(lambda: gh.big(c, 0, 0, gs.GOLD)) for c in '0123456789,x'])}, B_TOTAL_GOLD = {add(one(lambda: gh.big('TOTAL', 0, 0, gs.GOLD)))} }};")

def road():
    """The street: its layers in pieces, what moves on its own, and what stands in the way: (things, goods, what is solid)."""
    L = charon_road.layers(); K = gs.K; W, H = charon_road.W, charon_road.H; name = lambda n: A.get(("road", n), lambda: L[n][0], 0, 0, None, True); piece = W // 5; new = []
    def one(i): new.append(i); return add(i)
    say(f"enum {{ ROAD_Y = {RUNS}, ROAD_HIGH = {H // K}, ROAD_PIECE = {piece}, RAIL_Y = {charon_road.RAIL}, ROAD_KERB = {charon_road.KERB // K}, ROAD_NEAR = {charon_road.NEAR // K} }};")
    # The houses, the train and the city are in space: charon_backdrop.py
    for n in ("ground",): say(f"#define E_{n.upper()}_ROAD {[one(A.get(('road', n, k), lambda: L[n][0].crop((k * piece, 0, (k + 1) * piece, L[n][0].height)), 0, 0, None, True)) for k in range(5)][0]}"); say(f"#define {n.upper()}_TOP {L[n][2]}")
    say(f"enum {{ E_BRIDGE = {one(name('bridge'))}, BRIDGE_X0 = {charon_road.BRIDGE[0] // K}, BRIDGE_X1 = {charon_road.BRIDGE[1] // K}, BRIDGE_TOP = {L['bridge'][2]} }};")
    rain = Image.new("RGBA", (5, 16)); [rain.putpixel((4 - y // 4, y), (122, 136, 158, 255)) for y in range(16)]; say(f"#define E_RAIN {one(A.get('rain', lambda: rain, 0, 0, None, True))}")
    def flame(k):                              # Added to what is behind it: a tongue that rises, thins and is gone
        w, h = 26, 38; y, x = np.mgrid[0:h, 0:w].astype(float); up = 1 - y / h; q = k / 5; x += 2.6 * np.sin(y * .34 + k * 1.9) * up; wide = (10.5 - 5 * q) * np.sqrt(np.clip(1 - up, 0, 1)) * np.clip((1 - up) * 1.1 + .25, 0, 1); high = up < 1 - .35 * q
        d = np.abs(x - w / 2) / np.maximum(wide, .01) + .22 * np.sin(x * 1.1 + y * .7 + k * 2.3) + (np.clip(.12 - up, 0, 1) * 5); f = np.where(high, 1 - d, 0) * (1 - .45 * q); a = np.zeros((h, w, 4), np.uint8)
        for least, c in ((.02, (92, 26, 10)), (.2, (168, 58, 16)), (.42, (226, 112, 32)), (.68, (250, 184, 92))): a[f > least] = (*c, 255)
        return Image.fromarray(a, "RGBA")
    flames = [A.get(("flame", k), lambda: flame(k), 13, 34, None, True) for k in range(6)]; new.extend(flames); say(f"enum {{ E_FLAME = {add(*flames)}, FLAMES = 6 }};")
    say("static const s16 ROAD_FIRE[][2] = {" + ", ".join("{%d, %d}" % (x // K, y // K) for x, y in charon_road.FIRES) + "};")
    lab = charon_lab.parts(); ids = {k: [A.get(("lab", k, n), lambda p=p: p, ax / 2, ay / 2, None, True) for n, (p, ax, ay) in enumerate(v)] for k, v in lab.items()}
    say("/* The boss: whole, shot at, nearly done, burnt out; what is in its three tanks, and in the second when it is angry, eight each; its three wheels, four each; its gun */")
    say("enum { " + ", ".join(f"E_{k.upper()} = {add(*v)}" for k, v in ids.items()) + ", " + f"LAB_GUN_X = {charon_lab.MUZZLE[0]}, LAB_GUN_Y = {charon_lab.MUZZLE[1]}, LAB_DOOR = {charon_lab.DOOR}" + " };")
    things, solid = [], []
    for n, (kind, _, x, y, on) in enumerate(charon_road.CARS):
        _, x0, y0 = L[f"car{n}"]; things.append((16 * (RUNS + y // K), x0, y0 + K * RUNS, one(name(f"car{n}")), -1, 2)); w = charon_road.gc.LONG[kind] * charon_road.gc.SCALE / 4; solid.append((x / K - w, RUNS + y / K - 22, x / K + w, RUNS + y / K + 11))
    x, y = next((x // K, y // K) for _, _, x, y, on in charon_road.CARS if on); say(f"enum {{ WRECK_X = {x}, WRECK_Y = {RUNS + y} }};"); on_road.update(new); on_road.difference_update(name(f"car{n}") for n in range(len(charon_road.CARS)))
    return things, [(k, x, RUNS + y) for k, x, y in ((2, 690, 212), (2, 706, 220), (0, 375, 304), (1, 560, 206), (0, 930, 310), (2, 868, 300), (1, 300, 304))], solid

def works():
    """The makers' building: its picture in pieces, and what moves in it: (goods,)"""
    w = charon_works; L = w.layers(); K = gs.K; piece = w.W // 5
    def one(k, im, x=0, y=0): i = A.get(("works", k), lambda: im, x, y, None, True); on_works.add(i); return add(i)
    say(f"enum {{ WORKS_Y = {WORKS}, WORKS_PIECE = {piece}, MACHINES = 5, MACHINE_X = {w.FIRST // K}, MACHINE_EACH = {w.EACH // K}, MACHINE_WIDE = {w.WIDE // K}, MACHINE_TOP = {w.TOP}, BELT_SLAT = {w.SLAT}, BELT_LONG = {w.LONG // K}, UPPER_X = {w.UPPER[0] // K}, UPPER_Y = {w.UPPER[1] // K}, UPPER_DEEP = {w.UPPER[2] // K}, LOWER_X = {w.LOWER[0] // K}, LOWER_Y = {w.LOWER[1] // K}, LOWER_DEEP = {w.LOWER[2] // K}, DOORS_X0 = {w.DOORS[0] // K}, DOORS_X1 = {w.DOORS[1] // K}, DOORS_TOP = {w.DOORS[2]} }};")
    for name, n in (("WORKS", 5),): say(f"#define E_{name} {[one(('all', k), L['all'][0].crop((k * piece, 0, (k + 1) * piece, w.H))) for k in range(n)][0]}")
    say("enum { " + ", ".join(f"E_{n.upper()} = {[one((k, i), L[k + i][0]) for i in many][0]}" for n, k, many in (("slats", "slats", ("",)), ("slats2", "slats2", ("",)), ("belt_end", "end", ("",)), ("pulled", "door", ("", "2")), ("stopped", "stopped", "01234"), ("bottle", "bottle", "01234"))) + " };")
    flames = [A.ims[A.ids["flame", k]] for k in range(6)]; say(f"#define E_BURNS {[one(('flame', k), im, 13, 34) for k, im in enumerate(flames)][0]}")
    return [(k, x, WORKS + y) for k, x, y in ((0, 60, 205), (2, 160, 190), (1, 240, 318), (2, 270, 200), (0, 930, 300))] + [(k, w.LOWER[0] // K + 40 + 90 * n, WORKS + w.LOWER[1] // K + 20) for n, k in enumerate((0, 2, 1, 2, 0, 2))]

def walkway():
    """The walkway's pictures, in the order in which they are drawn: glass, then what holds it."""
    P = charon_walkway_image.pictures(); order = sorted((n for n in P if n not in ("cloud", "rain") and not n.startswith("again_")), key=lambda n: (("pane", "roof", "rail", "deck", "post", "left", "right").index(n.rstrip("0123456789")), n))
    def one(n): i = A.get(("walkway", n), lambda: P[n][0], 0, 0, None, True); on_walkway.add(i); return add(i)
    say(f"enum {{ E_WALKWAY = {[one(n) for n in order][0]}, WALKWAY_N = {len(order)}, " + ", ".join(f"E_SPAN_{n.upper()} = {one(n)}" for n in ("cloud", "rain")) + " };"); say("static const s16 WALKWAY_AT[][2] = { " + ", ".join(f"{{ {P[n][1]}, {P[n][2]} }}" for n in order) + " };")
    import json; order = sorted(json.load(open(charon_walkway_image.HERE + "/again.json")), key=lambda n: (("pane", "roof", "rail", "deck", "post", "left", "right").index(n.removeprefix("again_").rstrip("0123456789")), n.removeprefix("again_")))
    say("static const s16 WALKWAY_AGAIN[][3] = { " + ", ".join(f"{{ {one(n)}, {P[n][1]}, {P[n][2]} }}" for n in order) + " };         /* On the way back: most of it as before */")
    say("enum { " + ", ".join(f"{n}_X = {x}" for n, (x, _) in zip(("BRIDGE_DOOR", "CAME", "LOBBY"), gh.WAYS)) + " };")
def crossing():
    """The first crossing of the Styx, in the order of its pictures; the game finds each by its kind and number."""
    first = {}
    for n, p, x, y in charon_river_image.pictures(): i = A.get(("river", n), lambda: p, 0, 0, None, True); on_river.add(i); first.setdefault(n.rstrip("0123456789_"), add(i))
    charon_river_image.tables(say, first)
def the_title(out):
    """He on the title, his canoe and his smoke; see charon_title.py."""
    K = gs.K; man = [A.get(("title3", i), lambda: p, x / K, y / K, None, True) for i, (p, x, y) in enumerate(charon_title.pictures(out))]
    boats = {n: add(A.get(("title3", n), lambda: charon_title.boat(n), -x / K, -y / K, None, True)) for n, (x, y) in charon_title.BOAT.items()}; fume = [A.get(("title3", "fume", i), lambda: charon_title.fume(i), charon_title.FUME / 2 / K, charon_title.FUME / 2 / K, None, True) for i in range(charon_title.FUMES)]
    say(f"enum {{ E_TITLE_MAN = {add(*man)}, TITLE_MEN = {len(man)}, E_TITLE_BOAT = {boats['boat']}, E_TITLE_SIDE = {boats['side']}, E_FUME = {add(*fume)}, FUMES = {len(fume)} }};")
def building(words):
    """The map: rooms, doors, what stands and hangs where, and where one can see and go."""
    w = gh.Hospital(); rooms = list(gh.ROOMS); K = gs.K
    say("enum { " + ", ".join("R_" + r.upper() for r in rooms) + ", R_ROAD, R_WORKS };")
    table("room_t", "ROOM", [(*gh.ROOMS[r][:4], f'"{WAITS[r]}"') for r in rooms] + [(0, RUNS, gh.LW, RUNS + charon_road.H // gs.K, '""'), (0, WORKS, gh.LW, WORKS + charon_works.H // gs.K, '""')]); more, goods, solid = road(); say(f"#define WORKS_GOODS {len(w.solid) + len(goods) + 5}          /* From here on they lie on the lower belt */"); goods = goods + works()
    half = {}
    def panel(n):
        d = w.doors[n]; d.f = 0.0; k = n                    # Its left leaf; the right one comes next
        if k not in half: half[k] = add(*[q[0] for q in caught(d.show)])
        return half[k]
    inside = lambda n: "R_" + n.upper() if n in rooms else -1
    table("door_t", "DOOR", [(d.x0, d.x1, d.y0, panel(n), inside(n), int(n in SHUT)) for n, d in w.doors.items()]); say(f"#define DOOR_EXIT {list(w.doors).index('exit')}"); say(f"static const u8 LIFT_DOOR[4] = {{{', '.join(str(list(w.doors).index(n)) for n in LIFTS)}}};")
    # The floor of each room, without what the wall below it hides; and what is seen of it in the openings of that wall
    tiles = []; lit = charon_light.ground(); shone = {}
    def shine(i, a): on_light.add(i); shone[i] = a; return i
    def tile(x0, y0, x1, y1, room):
        for x in range(x0, x1, 400): b = min(x1, x + 400); a = lit[K * y0:K * y1, K * x:K * b]; tiles.append((K * x, K * y0, add(shine(A.get(("ground", x, y0, b, y1), lambda: Image.new("RGBA", a.shape[1::-1]), 0, 0, None, True), np.dstack([a, np.full(a.shape[:2], 255, np.float32)]))), room))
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
            px, py = round(X * K) + A.off[i][0], round(Y * K) + A.off[i][1]; key = next(k for k, v in A.ids.items() if v == i)
            if wall: shine(i, charon_light.wall(A.ims[i], px, py, y, key[0] == "across"))
            things.append((round(16 * y), px, py, add(i), "R_" + at[0].upper() if at and not wall else -1, int(wall), 0x808080 if wall or key[0] not in ("thing", "poster", "plate") else charon_light.tint(X, Y + (2 if key[0] == "thing" else 8), key[1] in charon_light.GLOWS)))
    for i, im in charon_light.finish(shone).items(): A.ims[i] = im
    say(f"enum {{ LIGHT_CELL = {charon_light.CELL}, LIGHT_W = {gh.LW // charon_light.CELL} }};"); words["SHINES"] = struct.pack(f"<{gh.LW // charon_light.CELL * (gh.LH // charon_light.CELL)}I", *charon_light.table())
    table("thing_t", "THING", sorted(things + [(*q, 0x808080) for q in more])); table("goods_t", "GOODS", [(("crate", "crate2", "fuel").index(b["k"]), b["x"], b["y"]) for b in w.solid] + goods)
    beds = [(t[2] + 24, t[3] - 6) for t in w.things if t[0] == "bed" and t[1] != ("body",) and not w.grid[int(t[3] - 6) // 6, int(t[2] + 24) // 6]]
    say("/* Beside the beds that nobody is dead in: where he wakes up */"); table("bed_t", "BED", beds)
    say(f"static const u16 CITY_Y[] = {{{', '.join(str(y) for y in sorted({y0 for _, _, y0 in gh.ACROSS if any(q[2] == y0 + 12 for q in gh.WINDOWS)}))}}};")
    def bits(m): m = np.pad(m, ((0, 0), (0, -m.shape[1] % 32))); return struct.pack(f"<{m.size // 32}I", *(int(v) for v in (m.reshape(-1, 32).astype(np.uint64) << np.arange(31, -1, -1, dtype=np.uint64)).sum(1)))
    walk = w.map.copy()
    for x0, y0, x1, y1 in w.props: walk[max(0, int(y0) // 2):int(y1) // 2 + 1, max(0, int(x0) // 2):int(x1) // 2 + 1] = True
    for n, d in w.doors.items(): d.lock = False
    w.block(); tall = WORKS + gh.FLOOR; assert gh.LH == RUNS; K = gs.K
    sight, go, grid = (np.ones((n, m.shape[1]), bool) for n, m in ((tall // 2 + 1, w.map), (tall // 2 + 1, walk), ((tall + 5) // 6, w.grid))); sight[:RUNS // 2], go[:RUNS // 2], grid[:w.grid.shape[0]] = w.map[:RUNS // 2], walk[:RUNS // 2], w.grid
    sight[(WORKS + charon_works.WALL // K + 6) // 2:(WORKS + charon_works.H // K - 6) // 2, 2:-3] = False
    sight[(RUNS + charon_road.WALL // K + 6) // 2:(RUNS + charon_road.H // K - 6) // 2, 2:-3] = False; low = sight.copy()
    for x0, y0, x1, y1 in solid: low[int(y0) // 2:int(y1) // 2 + 1, int(x0) // 2:int(x1) // 2 + 1] = True; sight[int(y0 + 5) // 2:int(y1) // 2, int(x0 + 4) // 2:int(x1 - 4) // 2] = True
    go[RUNS // 2:] = low[RUNS // 2:]; n = w.grid.shape[0]; gx, gy = np.meshgrid(np.arange(grid.shape[1]) * 6 + 3, np.arange(n, grid.shape[0]) * 6 + 3); m = np.zeros(gx.shape, bool)
    for dx, dy in ((0, 0), (-9, 0), (9, 0), (0, -6), (0, 6)): m |= low[((gy + dy) // 2).clip(RUNS // 2, low.shape[0] - 1), ((gx + dx) // 2).clip(0, low.shape[1] - 1)]
    grid[n:] = m; say(f"enum {{ MAP_W = {(sight.shape[1] + 31) // 32}, MAP_H = {sight.shape[0]}, GRID_W = {grid.shape[1]}, GRID_H = {grid.shape[0]}, GRID_WORDS = {(grid.shape[1] + 31) // 32} }};")
    words["SIGHT"], words["WALK"], words["GRID"] = bits(sight), bits(go), bits(grid)

def main():
    out = sys.argv[1]; os.makedirs(out, exist_ok=True); extra = {}; people(out); effects(); building(extra); walkway(); crossing(); the_title(out)
    q = [round(65536 * math.sin(2 * math.pi * i / 256)) for i in range(256)]; say("static const s32 SINE[256] = {" + ", ".join(map(str, q)) + "};"); say("static const unsigned char ARC[65] = {" + ", ".join(str(round(math.atan(i / 64) * 128 / math.pi)) for i in range(65)) + "};")
    for k, i in A.ids.items():                     # Lethe's people are on the road as well, where the staff's colours aren't
        n = k if isinstance(k, str) else k[1] if k[0] == "head" else k[0]; n = str(n).split(":")[0].rstrip("+-")
        if n in FOES and n not in charon_cast.MAKERS: of_staff.add(i)
    deep.update(i for k, i in A.ids.items() if k == "order" or k[0] in ("lab", "thing", "goods", "poster", "plate", "leaf", "title3") or k[0] == "road" and str(k[1]).startswith("car") or k[0] == "icon" and k[1] in ("suit", "card", "permit")); deep.intersection_update(images); assert not deep & (on_road | on_works | of_staff | of_hero | turned)
    bare.update(i for k, i in A.ids.items() if k[0] == "even"); bare.intersection_update(images)
    ids = sorted(i for i in set(images) if i < ONES); dots = {}; street = {}; shades_ = {}; plant = {}; air = {}; dawn = {}; staff = {}; his = {}; found = {}
    group = lambda i: street if i in on_road else shades_ if i in on_light else plant if i in on_works else air if i in on_walkway else dawn if i in on_river else staff if i in of_staff else his if i in of_hero else dots
    for i in ids:
        if i in deep | bare: continue
        a = np.asarray(A.ims[i]).astype(np.int64); o = (a[..., 3] * 16 + 127) // 255; key = np.where(o > 0, a[..., 0] << 24 | a[..., 1] << 16 | a[..., 2] << 8 | o, 0); u, inv, n = np.unique(key, return_inverse=True, return_counts=True); found[i] = u.tolist(), inv, key.shape
        for k, m in zip(u.tolist(), n.tolist()):
            if k: d = group(i); d[k] = d.get(k, 0) + m
    def few(dots, free=range(1, 256)):
        now = fewer(dots, len(free)); c = {0: 0}; free = iter(free)
        for k in sorted(dots):
            if now[k] not in c: c[now[k]] = next(free)
        return now, c
    his_own = ("legs", "top", "all")             # His pictures, by the first part of their names
    def seen_in(names):
        many = sum(np.bincount(c.ravel(), minlength=37 ** 3 + 1) for k, (_, _, c) in cast.items() if k[0] in names); many[0] = 0; return many, np.nonzero(many)[0]
    (many, has), (many2, has2) = seen_in([f for f in SMOOTH if f not in charon_cast.SHARED]), seen_in((*charon_cast.SHARED, *his_own))
    for m, h, to, part in ((many, has, staff, 8), (many2, has2, his, 24)):
        for c, n in zip(np.minimum(charon_cast.color(h) // 14 * 14 + 7, 255).tolist(), m[h].tolist()): k = c[0] << 24 | c[1] << 16 | c[2] << 8 | 16; to[k] = to.get(k, 0) + n // part       # For the choice, steps twice as far apart
    (now, colors), (now2, colors2), (now5, colors5), (now6, colors6), (now8, colors8) = few(dots), few(street), few(plant), few(air), few(dawn)
    # The makers' people are on the road and in their own building as well, where other colours are in the place of the staff's: they share his
    (now3, colors3), (now4, colors4), (now7, colors7) = few(staff), few(his), few(shades_)
    lot = lambda i: (now2, colors2, 16) if i in on_road else (now7, colors7, 48) if i in on_light else (now5, colors5, 48) if i in on_works else (now8, colors8, 48) if i in on_river else (now6, colors6, 48) if i in on_walkway else (now3, colors3, 16) if i in of_staff else (now4, colors4, 32) if i in of_hero else (now, colors, 0)
    def nearest(colors, has):                      # Each colour is the nearest one that there is
        own = np.array([(k >> 24, k >> 16 & 255, k >> 8 & 255, v) for k, v in colors.items() if k and k & 255 == 16]); code = np.zeros(37 ** 3 + 1, np.uint8); code[has] = own[(((charon_cast.color(has)[:, None] - own[None, :, :3]) ** 2) * (2, 4, 3)).sum(2).argmin(1), 3]; return code
    code, code2 = nearest(colors3, has), nearest(colors4, has2)
    data = bytearray(16 * len(images)); kept = {}; blocks = {}; where = {}
    def put(b, on=8): data.extend(bytes(-len(data) % on)); a = len(data); data.extend(b); return BASE + a
    def words(w): return struct.pack(f"<{len(w)}I", *[v & 0xFFFFFFFF for v in w])
    grain = np.array(((0, 8, 2, 10), (12, 4, 14, 6), (3, 11, 1, 9), (15, 7, 13, 5))) / 16 - .5       # Or 32 shades of each colour would show as steps
    of = {i: k for k, i in A.ids.items()}
    for i in ids:
        soft = look(of[i], bool((np.asarray(A.ims[i])[..., 3] < 8).any()))
        if i in bare:
            a = np.asarray(A.ims[i]); h, w = a.shape[:2]; t = np.zeros((h, w + w % 2, 4), np.uint8); t[:, :w] = a[..., (2, 1, 0, 3)]; ox, oy = A.off[i]
            where[i] = put(t.tobytes()), h - 1 << 16 | w - 1, 1 << 28 | soft | t.shape[1] * 4, (oy & 0xFFFF) << 16 | ox & 0xFFFF; continue
        if i in deep:
            a = np.asarray(A.ims[i]).astype(float); h, w = a.shape[:2]; c = np.clip(np.round(a[..., :3] * 31 / 255 + np.tile(grain, (h // 4 + 1, w // 4 + 1))[:h, :w, None] * .8), 0, 31).astype(np.uint16); t = np.zeros((h, (w + 3) // 4 * 4), "<u2")
            t[:, :w] = np.where(a[..., 3] > 127, 1 << 15 | c[..., 0] << 10 | c[..., 1] << 5 | c[..., 2], 0); t = t.tobytes(); ox, oy = A.off[i]; where[i] = kept[t] if t in kept else kept.setdefault(t, put(t)), h - 1 << 16 | w - 1, 1 << 29 | soft | (w + 3) // 4 * 8, (oy & 0xFFFF) << 16 | ox & 0xFFFF; continue
        u, inv, (h, w) = found[i]; t = np.zeros((h, (w + 7) // 8 * 8), np.uint8); to, own, bank = lot(i); t[:, :w] = np.array([own[to[k]] if k else 0 for k in u])[inv].reshape(h, w); row = t.shape[1]; assert w <= 1024 and h <= 1024
        if i in turned:
            t = np.pad(t, ((0, -h % 4), (0, 0))).reshape(-1, 4, row // 8, 8).swapaxes(1, 2).tobytes(); at = blocks[t] if t in blocks else blocks.setdefault(t, put(t, 32))
            ox, oy = A.off[i]; where[i] = at, h - 1 << 16 | w - 1, 1 << 30 | soft | bank << 16 | 4 * row, (oy & 0xFFFF) << 16 | ox & 0xFFFF; continue
        if (t == t[0]).all(): t, row = t[:1], 0
        m = np.zeros_like(t); m[:, :w] = t[:, :w][:, ::-1]; t, m = t.tobytes(), m.tobytes(); flip = t not in kept and m in kept
        ox, oy = A.off[i]; where[i] = kept[m] if flip else kept[t] if t in kept else kept.setdefault(t, put(t)), h - 1 << 16 | w - 1, flip << 31 | soft | bank << 16 | row, (oy & 0xFFFF) << 16 | ox & 0xFFFF
    for k, b in extra.items(): say(f"#define {k} ((u32 *)0x{put(b):08X}u)")
    charon_ride.write(put, words, say); charon_backdrop.write(put, words, say, charon_road.layers()); charon_city.write(put, words, say); charon_dawn.write(put, words, say, (charon_dawn.Dawn(), charon_river2.River()))
    pal = [(int(k & 255) << 24) | int(k >> 8) for k in colors]; pal += [0] * (256 - len(pal))
    pal *= 4
    for own, bank in ((colors3, 256), (colors4, 512), (colors7, 768)):
        for k, i in own.items():
            if k: pal[bank + i] = (k & 255) << 24 | k >> 8
    say("/* Banks of the palette, of 16 colours: of the staff, of him and the makers' people, and of floors and walls */"); say("enum { " + ", ".join(f"DYE_{k.upper()} = {16 * (i + 1)}" for i, k in enumerate(BANKS)) + " };")
    q = [(int(k & 255) << 24) | int(k >> 8) for k in colors2]; q += [0] * (256 - len(q)); say(f"/* The road's own colours: they take the place of the staff's, who aren't there */"); say("#define DYE_ROAD DYE_ATE"); say(f"#define ROAD_PALETTE ((const u32 *)0x{put(words(q)):08X}u)")
    q = [(int(k & 255) << 24) | int(k >> 8) for k in colors5]; q += [0] * (256 - len(q)); say("/* And the makers' building's, in place of the hospital's floors */"); say("#define DYE_WORKS DYE_ARA"); say(f"#define WORKS_PALETTE ((const u32 *)0x{put(words(q)):08X}u)")
    q = [(int(k & 255) << 24) | int(k >> 8) for k in colors6]; q += [0] * (256 - len(q)); say("#define DYE_WALKWAY DYE_ARA"); say(f"#define WALKWAY_PALETTE ((const u32 *)0x{put(words(q)):08X}u)")
    q = [(int(k & 255) << 24) | int(k >> 8) for k in colors8]; q += [0] * (256 - len(q)); say("#define DYE_DAWN DYE_ARA"); say(f"#define DAWN_PALETTE ((const u32 *)0x{put(words(q)):08X}u)")
    say(f"#define PALETTE ((const u32 *)0x{put(words(pal)):08X}u)"); say(f"#define COLORS {len(pal)}")
    all_ = {**charon_sound.ROAD, **charon_sound.EFFECTS, **charon_sound.VOICES}; first = sum(len(q) for q in charon_sound.instruments().values())
    say(f"#define SOUND ((const u32 *)0x{charon_sound.image(put, words, [(0, 0, 0, .6)], [], charon_sound.VOICES, charon_sound.ROAD):08X}u)"); say("enum { " + ", ".join(f"S_{k.upper()} = {first + i}" for i, k in enumerate(all_)) + " };")
    left, right = charon_metal.loop(); assert charon_metal.RATE == charon_sound.RATE
    say("/* The title's music, a loop: its left and its right side */"); say(f"static const u32 METAL[2] = {{ 0x{put(charon_sound.samples(left)):08X}u, 0x{put(charon_sound.samples(right)):08X}u }};"); say(f"#define METAL_LONG {len(left)}"); say(f"#define METAL_LOUD {round(.6 * charon_sound.LOUD)}")
    wind = charon_sound.wind(); say(f"static const u32 WIND[2] = {{ 0x{put(charon_sound.samples(wind)):08X}u, {len(wind)} }};"); say(f"#define WIND_LOUD {round(.5 * charon_sound.LOUD)}")
    say("/* And the recorded voice: where, and how many samples, and the engine's step for it */"); say("static const u32 SPOKEN[][2] = { " + ", ".join("{ 0x%08Xu, %d }" % (put(charon_sound.samples(x * .9)), len(x)) for x in spoken) + " };"); say(f"#define SPOKEN_STEP {round(65536 * charon_voice.RATE / charon_sound.FS)}"); say(f"#define SPOKEN_LOUD {round(.62 * charon_sound.LOUD)}")
    say("/* How loud each is; and how much it matters: 0 cuts nothing off, and the more it matters the less cuts it off */")
    say("static const u16 LOUD[] = {" + ", ".join(str(round(v[2] * charon_sound.LOUD)) for v in all_.values()) + "};"); say("static const u8 MATTERS[] = {" + ", ".join(str(0 if k in charon_sound.CHATTER else charon_sound.MATTERS.get(k, 1)) for k in all_) + "};")
    say(f"#define SOUND_STEP {round(65536 * charon_sound.RATE / charon_sound.FS)}"); say(f"#define SOUND_PICTURE {round(charon_sound.RATE / charon_sound.PIC)}"); say(f"#define S_FIRST {first}")
    open(f"{out}/charon_art.h", "w").write("/* Made by sw/charon/art/charon_game_image.py: don't change it */\n" + "\n".join(header) + "\n"); 
    parts = put(bytes(20 * len(cast)))             # Of each picture of cast: the addresses of its two parts, x << 16 | width of each, and the row of the cut; 0 where it is whole
    # Last the pictures of SMOOTH: first in what is left of the 64 MB that the SH-2 and the triangle engine see, of which a part stays free for charon_measure.h, then above them
    low = len(data); print(f"{low} bytes below H'7BFFFE0"); assert BASE + low <= 0x07BFFFE0, "more than the SH-2 sees"; data.extend(bytes(0x08000000 - BASE - low)); at = {}; stored = {}; table_ = []; whole = 0; gap = [low]
    def once(t):                                   # What is the same twice is there once
        h, w = t.shape; q = np.zeros((h, (w + 7) // 8 * 8), np.uint8); q[:, :w] = t; b = q.tobytes(); k = (q.shape[1], b)
        if k not in stored:
            a = gap[0] + -gap[0] % 32
            if BASE + a + len(b) <= 0x07BFFFE0: data[a:a + len(b)] = b; gap[0] = a + len(b); stored[k] = BASE + a
            else: stored[k] = put(b)
        return stored[k]
    for k, (x, y, c) in cast.items():
        if k[1] == "head": y += charon_cast.neck(cast, k[0])
        h, w = c.shape; t = (code2 if k[0] in (*charon_cast.SHARED, *his_own) else code)[c]; cut = in_two(t); whole += h * ((w + 7) // 8 * 8); at[k] = len(table_), h - 1 << 16 | w - 1, 0, x, y, w
        if cut: n, x1, w1, x2, w2 = cut; table_.append((once(t[:n + 1, x1:x1 + w1]), once(t[n - 1:, x2:x2 + w2]), x1 << 16 | w1, x2 << 16 | w2, n))
        else: table_.append((once(t), 0, w, 0, 0))
    data[parts - BASE:parts - BASE + 20 * len(cast)] = b"".join(words(q) for q in table_); print(f"{len(cast)} pictures of people: {whole / 1e6:.1f} MB, in two parts and each once {(len(data) + BASE - 0x08000000 + gap[0] - low) / 1e6:.1f} MB; {(0x14000000 - BASE - len(data)) / 1e6:.1f} MB of Greek's DDR are left")
    for i, (k, flip) in enumerate(smooth): n, size, row, x, y, w = at[k]; where[ONES + i] = parts + 20 * n, size, flip << 31 | 1 << 24 | 1 << 22 | (32 if k[0] in (*charon_cast.SHARED, *his_own) else 16) << 16 | row, (y & 0xFFFF) << 16 | (-x - w if flip else x) & 0xFFFF
    data[:16 * len(images)] = b"".join(words(where[i]) for i in images); open(f"{out}/art.bin", "wb").write(data)
    print(f"{len(deep)} pictures without a palette"); print(f"art.bin: {len(data)} bytes, {len(images)} images of which {len(kept) + len(blocks)} differ, {len(colors)} colours in {len(pal) // 256} sets"); assert len(data) + BASE <= 0x14000000, "more than Greek's DDR"; assert len(images) < 65536

if __name__ == "__main__": main()
