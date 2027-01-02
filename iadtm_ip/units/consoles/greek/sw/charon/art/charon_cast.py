# Author: Kyle D. Gilsdorf
"""Those who are drawn from continuous bodies: for each movement and direction, the pictures that the game shows.

    charon_staff.py has the bodies, charon_staff_moves.py how they stand, walk and strike, charon_staff_dies.py how they die.
    16 directions, clockwise from up, of which 9 are drawn and the others mirrored; 8 of them for the deaths."""
import concurrent.futures, hashlib, inspect, math, os, pickle
import numpy as np
import charon_staff as body, charon_staff_moves as moves, charon_staff_dies as dies, charon_beasts as beasts
CAST = {"nurse": "nurse", "nurse2": "nurse2", "nurse3": "nurse3", "nurse4": "nurse4", "doctor": "doctor", "doctor2": "doctor2", "inmate": "patient", "inmate2": "patient2", "inmate3": "patient3", "cook": "cook", "cook2": "cook2", "agent": "agent", "agent2": "agent2", "agent3": "agent3",
        "lethe": "lethe", "lyssa": "lyssa", "ate": "ate", "ker": "ker", "ara": "ara", "pet": "pet", "hound": "hound", "rat": "rat",
        "suit": "suit", "suit2": "suit2", "suit3": "suit3", "surgeon": "surgeon", "director": "director"}
MAKERS = ("lethe", "lyssa", "ate", "ker", "ara", "pet")      # The makers' people, and whom one of them has on a leash
BEASTS = ("hound", "rat")                      # They have no head that swells, and nobody is without it
BOSSES = ("surgeon", "director")               # They neither: the Second Opinion only hurts them
WHOLE = (*BEASTS, *BOSSES)
SHARED = (*MAKERS, *BEASTS)                    # These are in the salesman's colours, which are there on every level
STEPS, FALLS = 24, 40                          # Pictures: of a step and a blow, and of a death
WAYS = {"run": 16, "attack": 16, "die": 8, "silly": 8, "gone": 1, "swell": 1, "head": 1}
COUNT = {"run": STEPS, "attack": STEPS, "die": FALLS, "silly": FALLS, "gone": FALLS, "swell": 3, "head": 1}
# When a blow lands or a shot goes off, as a part of the movement; and how far one goes in a cycle of his steps, in units of the map
LANDS = {"nurse": .40, "nurse2": .49, "nurse3": .50, "nurse4": .38, "doctor": .36, "doctor2": .49, "inmate": .46, "inmate2": .38, "inmate3": .42, "cook": .40, "cook2": .42, "agent": .34, "agent2": .42, "agent3": .34, "lethe": .42, "lyssa": .34, "ate": .42, "ker": .34, "ara": .45, "pet": .50, "hound": .60, "rat": .62, "suit": .46, "suit2": .45, "suit3": .46, "surgeon": .617, "director": .617}
STRIDE = {**{n: 28 for n in CAST}, "nurse2": 26, "doctor2": 22, "inmate3": 14, "agent": 27, "agent2": 27, "agent3": 27, "lethe": 24, "lyssa": 26, "ate": 22, "ker": 24, "ara": 30, "pet": 44, "hound": 46, "rat": 18, "suit": 27, "suit2": 24, "suit3": 27, "surgeon": 42, "director": 38}
SCALE, TILT, WIDE = .60, 52, 1.28
def pose(n, act, i):
    who = CAST[n]; t = i / COUNT[act] if act in ("run", "attack") else i / (COUNT[act] - 1) if COUNT[act] > 1 else 0
    if n in BEASTS: return beasts.MOVES[who][{"run": "walk", "attack": "stab"}[act]](t) if act in ("run", "attack") else beasts.DEATHS[who][act == "die"](t)
    if act in ("run", "attack"): p = moves.moves(who)[{"run": "walk", "attack": "stab"}[act]][0](t)
    elif act in ("die", "silly"): p = dies.DEATHS[who][0 if act == "silly" else 1](t)
    elif act == "gone": p = dies.GONE[who](t)
    else: p = dict(dies.GONE[who](0), stoop=.3); j = (0, 1, -1)[i]; p["only"] = "head" if act == "head" else "body"; p["roll"] = p.get("roll", 0) + 3 * j; p["side"] = p.get("side", 0) + 2 * j
    p = dict(p, big=(1.3, 1.45, 1.2), lens=1.5) if n not in BOSSES else dict(p, big=(1.2, 1.4, 1.15), lens=1.3); p["nod"] = p.get("nod", 0) - (17 if act in ("run", "attack") else 14); return p
def frame(n, act, d, i, ss=2):
    """The picture, and where in it he stands. d: a direction of WAYS[act], not beyond down."""
    who = CAST[n]; k = 1 if n in BEASTS else body.WHO[who]["tall"]; turned = 0 if WAYS[act] == 1 else 180 - d * 360 / WAYS[act]; size = (440, 380, 266) if act in ("run", "attack") else (250, 300, 240) if act in ("swell", "head") else (680, 500, 330)
    if n in BEASTS: k = beasts.WHO[who]["scale"]; im = beasts.draw(who, SCALE, turned, TILT, ss, pose(n, act, i)); return im, (im.width / 2, (beasts.WHO[who]["size"][2] - 90 * (1 - math.cos(math.radians(TILT)))) * SCALE * k)
    if n in BOSSES: size = (700, 620, 420)
    im = body.draw(who, SCALE, turned, TILT, ss, pose(n, act, i), True, size, WIDE); return im, (im.width / 2, (size[2] / k - 90 * (1 - math.cos(math.radians(TILT)))) * SCALE * k)
def jobs(names=CAST): return [(n, act, d, i) for n in names for act in (WAYS if n not in WHOLE else ("run", "attack", "die", "silly")) for d in range(WAYS[act] // 2 + 1 if WAYS[act] > 1 else 1) for i in range(COUNT[act])]
def render(chunk):
    """[(name, movement, direction, number)] -> of each: from where he stands to the upper left corner, and the dots: 0 or 1 + its colour in 37 steps of 7 for red, green and blue."""
    o = []
    for j in chunk:
        im, (ax, ay) = frame(*j); a = np.asarray(im); on = a[..., 3] > 0; y, x = np.nonzero(on.any(1))[0], np.nonzero(on.any(0))[0]
        c = (a[..., :3].astype(int) + 3) // 7; c = np.where(on, 1 + (c[..., 0] * 37 + c[..., 1]) * 37 + c[..., 2], 0).astype(np.uint16); o.append((j, x[0] - round(ax), y[0] - round(ay), c[y[0]:y[-1] + 1, x[0]:x[-1] + 1].copy()))
    return o
def made_of():
    here = os.path.dirname(os.path.abspath(__file__)); return hashlib.sha256(b"".join(open(f"{here}/{f}", "rb").read() for f in ("charon_figure.py", "charon_figure.c", "charon_staff.py", "charon_staff_moves.py", "charon_staff_dies.py", "charon_moves.py", "charon_beasts.py")) + repr((CAST, WAYS, COUNT, SCALE, TILT, WIDE, [inspect.getsource(f) for f in (pose, frame, render)])).encode()).digest()
def pictures(out):
    """{(name, movement, direction, number): (x, y, dots)}, drawn once for as long as nothing changes that they are drawn with."""
    key = made_of(); at = f"{out}/cast.pickle"
    if os.path.exists(at):
        with open(at, "rb") as f:
            if f.read(32) == key: return pickle.load(f)
    j = jobs(); j = [j[i::500] for i in range(500)]; o = {}
    with concurrent.futures.ProcessPoolExecutor(min(16, os.cpu_count())) as pool:
        for q in pool.map(render, j): o.update({k: (x, y, c) for k, x, y, c in q})
    with open(at + ".new", "wb") as f: f.write(key); pickle.dump(o, f)
    os.replace(at + ".new", at); return o
def neck(cast, n):
    """How far above where he stands his head is put on, in dots: in the lowest third of it."""
    _, y, c = cast[n, "head", 0, 0]; return round(-y - .7 * c.shape[0])
def color(code): code = code - 1; return np.stack([code // 1369, code // 37 % 37, code % 37], -1) * 7
if __name__ == "__main__":
    import sys, time; t = time.time(); o = pictures(sys.argv[1]); print(f"{len(o)} pictures, {sum((c.shape[1] + 7) // 8 * 8 * c.shape[0] for *_, c in o.values()) / 1e6:.1f} MB, {time.time() - t:.0f} s")
