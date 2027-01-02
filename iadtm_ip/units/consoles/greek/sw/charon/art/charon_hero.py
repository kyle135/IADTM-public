# Author: Kyle D. Gilsdorf
"""The salesman in the game: for each outfit, weapon, movement and direction, the pictures that the game shows.

    His legs and what is above them are drawn apart, so that he can run one way and shoot another. 16 directions, clockwise
    from up, and all of them drawn: what he has on one side is never on the other. charon_figure.py has his body."""
import concurrent.futures, hashlib, math, os, pickle, subprocess, sys
import numpy as np
import charon_figure as body, charon_moves as moves
WEAR = ("suit", "torn", "gown"); ARMS = ("rifle", "scatter", "repeater", "rocket", "pump"); WAYS = 16
LEGS = {"idle": 16, "run": 24}; TOPS = {"idle": 16, "run": 24, "fire": 12}; ASKS, FALLS = 48, 40
SCALE, TILT, WIDE = .60, 52, 1.28
def top(act, t, gun):
    if act == "idle": return dict(moves.stand(t, gun), look=10)       # Only breathing: to look about he would need more pictures
    if act == "fire": return dict(moves.fire(t * .5, gun), up=-1.5, side=0, roll=0, hips=-4)
    p = moves.run(t); w = 2 * math.pi * t; h = moves.hold(gun, .9 * math.sin(2 * w - 1.2), 1.5 * math.sin(2 * w - 1.6)); p.update(h, lean=8 + 1.5 * math.sin(2 * w), twist=-12 + 6 * math.sin(w + .5), look=10 - 3 * math.sin(w + .5), hands=("fist", "fist")); return p
def pose(wear, act, t, gun=None, part=None):
    p = top(act, t, gun) if gun else dict(moves.stand(t), gun=None) if act == "idle" else moves.run(t) if act == "run" else moves.guns(t) if act == "asks" else moves.die(t)
    p = dict(p, wear={"suit": 0, "torn": 1, "gown": 2, "shirt": 3, "ragged": 4}[wear] if isinstance(wear, str) else wear, only=part, big=(1.3, 1.45, 1.2), lens=1.5); p["nod"] = p.get("nod", 0) - 9; return p
def frame(wear, act, d, t, gun=None, part=None, ss=2):
    """The picture, and where in it he stands."""
    size = (560, 480, 320) if act == "die" else (340, 330, 260); im = body.draw(SCALE, 180 - d * 360 / WAYS, TILT, ss, pose(wear, act, t, gun, part), True, size, WIDE)
    return im, (im.width / 2, (size[2] - 90 * (1 - math.cos(math.radians(TILT)))) * SCALE)
def jobs(): return [("legs", w, None, a, d, i) for w in WEAR for a in LEGS for d in range(WAYS) for i in range(LEGS[a])] + [("top", w, g, a, d, i) for w in WEAR for g in ARMS for a in TOPS for d in range(WAYS) for i in range(TOPS[a])] + [("all", "gown", None, "die", d, i) for d in range(0, WAYS, 2) for i in range(FALLS)] + [("all", w, None, "asks", 8, i) for w in WEAR for i in range(ASKS)]
def render(chunk):
    """Of each: from where he stands to the upper left corner, and the dots: 0 or 1 + its colour in 37 steps of 7 for red, green and blue, as in charon_cast.py."""
    o = []
    for j in chunk:
        part, w, g, a, d, i = j; n = {**LEGS, **TOPS, "die": FALLS - 1, "asks": ASKS}[a]; im, (ax, ay) = frame(w, a, d, i / n, g, None if part == "all" else part); q = np.asarray(im); on = q[..., 3] > 0; y, x = np.nonzero(on.any(1))[0], np.nonzero(on.any(0))[0]
        c = (q[..., :3].astype(int) + 3) // 7; c = np.where(on, 1 + (c[..., 0] * 37 + c[..., 1]) * 37 + c[..., 2], 0).astype(np.uint16); o.append((j, x[0] - round(ax), y[0] - round(ay), c[y[0]:y[-1] + 1, x[0]:x[-1] + 1].copy()))
    return o
def made_of():
    here = os.path.dirname(os.path.abspath(__file__)); return hashlib.sha256(b"".join(open(f"{here}/{f}", "rb").read() for f in ("charon_hero.py", "charon_figure.py", "charon_figure.c", "charon_moves.py"))).digest()
def pictures(out):
    """{(part, outfit, weapon, movement, direction, number): (x, y, dots)}, drawn once for as long as nothing changes that they are drawn with."""
    key = made_of(); at = f"{out}/hero.pickle"
    for again in (0, 1):
        if os.path.exists(at):
            with open(at, "rb") as f:
                if f.read(32) == key: return pickle.load(f)
        assert not again; subprocess.run([sys.executable, os.path.abspath(__file__), at], check=True)       # By itself: charon_staff.py gives charon_figure's colours other values
if __name__ == "__main__":
    J = jobs(); J = [J[i::600] for i in range(600)]; o = {}
    with concurrent.futures.ProcessPoolExecutor(min(14, os.cpu_count())) as pool:
        for r in pool.map(render, J): o.update({j: (x, y, c) for j, x, y, c in r})
    with open(sys.argv[1] + ".new", "wb") as f: f.write(made_of()); pickle.dump(o, f)
    os.replace(sys.argv[1] + ".new", sys.argv[1]); print(len(o), "pictures of him,", sum((c.shape[1] + 7) // 8 * 8 * c.shape[0] for _, _, c in o.values()), "bytes")
