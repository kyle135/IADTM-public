"""The title: the salesman as charon_figure.py draws him, large, in his canoe. He smokes and shoots with his fingers, over and over.

pictures/title/ has the canoe, as it is behind him and its near side, which comes over his shins. All of them keep their
own colours, 32,768 of them, so they take none of the palette's."""
import concurrent.futures, hashlib, math, os, pickle, subprocess, sys
import numpy as np
from PIL import Image
import charon_moves
HERE = os.path.dirname(os.path.abspath(__file__)); N = 72; SCALE = 1.5; TILT = 7; TURN = -9; SIZE = (150, 184, 178)
BOAT = {"boat": (-285, -78), "side": (-300, -121)}       # Where each begins, from the middle of its keel
def one(i): import charon_figure; return charon_figure.draw(SCALE, TURN, TILT, 3, charon_moves.guns(i / N), size=SIZE)
def pictures(out):
    """[(picture, x, y of what he stands on in it)], drawn again only if something has changed."""
    key = hashlib.sha256(b"".join(open(f"{HERE}/{f}", "rb").read() for f in ("charon_title.py", "charon_figure.py", "charon_figure.c", "charon_moves.py"))).digest(); at = f"{out}/title.pickle"
    if os.path.exists(at):
        with open(at, "rb") as f:
            if f.read(32) == key: return pickle.load(f)
    subprocess.run([sys.executable, os.path.abspath(__file__), at, key.hex()], check=True)          # By itself: charon_staff.py gives charon_figure's colours other values
    with open(at, "rb") as f: f.read(32); return pickle.load(f)
FUME = 44; FUMES = 6
def fume(i):
    """A puff of his smoke: larger, and with more holes, the older it is."""
    y, x = np.mgrid[:FUME, :FUME] - (FUME - 1) / 2; a = np.arctan2(y, x); q = 4 + 2.7 * i; edge = q * (1 + .16 * np.sin(3 * a + i * 1.7) + .10 * np.sin(5 * a - i * 2.3)); d = np.hypot(x, y * 1.15) / edge
    grain = np.array(((0, 8, 2, 10), (12, 4, 14, 6), (3, 11, 1, 9), (15, 7, 13, 5))) / 16; on = (d < 1) & (d < .55 + .5 * np.tile(grain, (FUME // 4,) * 2)); o = np.zeros((FUME, FUME, 4), np.uint8); o[on] = (176, 170, 168, 255); return Image.fromarray(o, "RGBA")
def boat(n): return Image.open(f"{HERE}/pictures/title/{n}.png").convert("RGBA")
if __name__ == "__main__":
    with concurrent.futures.ProcessPoolExecutor(8) as p: ims = list(p.map(one, range(N)))
    q = [(im, SIZE[0] * SCALE / 2, (SIZE[2] - 90 + 90 * math.cos(math.radians(TILT))) * SCALE) for im in ims]
    with open(sys.argv[1], "wb") as f: f.write(bytes.fromhex(sys.argv[2])); pickle.dump(q, f)
