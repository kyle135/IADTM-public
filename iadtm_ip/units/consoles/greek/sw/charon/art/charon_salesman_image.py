#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What sw/charon/salesman.c needs: charon_salesman_image.py <out directory> writes salesman_data.h, tables, and art.bin for the DDR.

The salesman of charon_salesman.py in all he does, in each of his clothes and from eight sides: large, seen from low, and as the game's camera sees him. And the wall behind him."""
import multiprocessing, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from PIL import Image, ImageDraw, ImageFont
import charon_salesman as cs
BASE, LARGE, SMALL = 0x04040000, 5, 2
even = lambda n: [i / n for i in range(n)]
GUNS = ((0, 5), (.04, 5), (.08, 5), (.13, 14), (.24, 4), (.27, 5), (.31, 8), (.38, 4), (.41, 5), (.45, 18), (.56, 4), (.59, 5), (.63, 8), (.7, 24), (.78, 26), (.9, 5), (.94, 5), (.97, 5))      # When, and for how many pictures
ACTS = {"stand": [(t, 9) for t in even(6)], "walk": [(t, 4) for t in even(12)], "run": [(t, 3) for t in even(12)], "guns": list(GUNS), "bill": [(t, 9) for t in even(6)], "aim": [(t, 14) for t in even(4)]}
STAGE, FLOOR, PANEL, ROWS = 214, 430, 436, (222, 24)            # His middle and his feet on the large picture; the right part, and its list of buttons
KEYS = (("B", "STANDS"), ("A", "WALKS"), ("X", "RUNS"), ("Y", "ASK YOUR DOCTOR"), ("L", "READS HIS BILL"), ("R", "ARMED"), ("SELECT", "HIS CLOTHES"), ("CROSS", "TURNS, CLOSER"), ("START", "THE SHOW"))

def font(size): return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf", size)
def drawn(job):
    """One moment of an act, from eight sides by both cameras: each cut to what is there, and where that is from between his feet."""
    act, t, wear = job; out = []
    for k, slant in ((LARGE, cs.LOW), (SMALL, cs.GAME)):
        for turn in range(8): im = cs.render((k, slant, turn, act, t, wear))[1]; b = im.getbbox(); out.append((np.asarray(im.crop(b)), b[0] - 50 * k, b[1] - 66 * k))
    cs.MET.clear(); return out

def wall():
    """The hospital's wall of fame: lit from above, a plate with his title, a window onto the game, and what the buttons do."""
    y, x = np.mgrid[0:480, 0:640].astype(float); light = np.clip(1.15 - np.abs(x - STAGE) / (70 + y * .42), 0, 1) ** .8 * np.clip(1.1 - y / 900, 0, 1); a = np.zeros((480, 640, 3)); a[:] = (30, 46, 50); a[250:] = (22, 58, 60); a[246:252] = (92, 104, 96)
    a[FLOOR - 50:] = (40, 44, 50); tile = ((np.floor((x - STAGE) / (1 + np.maximum(y - 340, 0) / 90) / 26) + np.floor(np.log(np.maximum(y - 330, 1)) * 9)) % 2 > 0) & (y >= FLOOR - 50); a[tile] = (58, 64, 70); a[FLOOR - 53:FLOOR - 50] = (16, 22, 26)
    a = a * (.55 + 1.5 * light[..., None]) + np.array((26, 20, 6)) * light[..., None]; d = ((x - STAGE) / 74) ** 2 + ((y - FLOOR) / 15) ** 2; a *= np.where(d < 1, .45 + .4 * np.clip(d, 0, 1), 1)[..., None]
    im = Image.fromarray(np.clip(np.round(a / 6) * 6, 0, 255).astype(np.uint8)); g = ImageDraw.Draw(im); text = lambda x, y, s, size, c, anchor="la": g.text((x, y), s, c, font(size), anchor=anchor)
    g.fontmode = "1"; g.rectangle((PANEL - 8, 0, 639, 479), (18, 18, 24)); g.line((PANEL - 8, 0, PANEL - 8, 479), (96, 74, 34), 2)
    g.rectangle((60, 12, 368, 60), (96, 62, 24), (40, 24, 10)); g.rectangle((66, 18, 362, 54), (196, 150, 60), (120, 84, 30)); text(STAGE, 36, "EMPLOYEE OF THE MONTH", 20, (54, 32, 12), "mm")
    text(PANEL + 98, 10, "IN THE GAME", 14, (240, 170, 60), "ma"); w = (PANEL + 4, 30, PANEL + 192, 206); g.rectangle(w, (74, 88, 94), (96, 74, 34), 2)
    for i in range(w[0] + 2, w[2] - 1, 23):
        for j in range(w[1] + 2, w[3] - 1, 18):
            if (i - w[0]) // 23 + (j - w[1]) // 18 & 1: g.rectangle((i, j, min(i + 22, w[2] - 2), min(j + 17, w[3] - 2)), (96, 112, 116))
    g.ellipse((PANEL + 98 - 20, 146, PANEL + 98 + 20, 160), (48, 58, 64))
    for i, (key, what) in enumerate(KEYS): y = ROWS[0] + ROWS[1] * i; big = 58 if len(key) > 1 else 22; g.rounded_rectangle((PANEL + 4, y + 2, PANEL + 4 + big, y + 20), 5, (62, 64, 76), (120, 122, 136)); text(PANEL + 5 + big // 2, y + 11, key, 12, (236, 232, 214), "mm"); text(PANEL + 68 if big > 22 else PANEL + 34, y + 11, what, 13, (208, 204, 186), "lm")
    text(PANEL + 98, 452, "LEAVE HIM ALONE AND", 11, (130, 126, 112), "ma"); text(PANEL + 98, 464, "HE SHOWS HIMSELF", 11, (130, 126, 112), "ma"); return im

def plates():
    """What he wears, and his line in a bubble."""
    out = []
    for s in ("HIS SHIRT", "A TORN SHIRT", "THE HOSPITAL'S GOWN"): im = Image.new("RGBA", (190, 20)); g = ImageDraw.Draw(im); g.fontmode = "1"; g.text((95, 10), s, (240, 170, 60), font(14), anchor="mm"); out.append(im)
    im = Image.new("RGBA", (216, 46)); g = ImageDraw.Draw(im); g.fontmode = "1"; g.rounded_rectangle((0, 0, 215, 33), 9, (240, 236, 220), (20, 18, 24), 2); g.polygon([(99, 32), (117, 32), (108, 45)], (240, 236, 220)); g.text((108, 17), "ASK YOUR DOCTOR", (150, 24, 30), font(20), anchor="mm"); return out + [im]

def main():
    out = sys.argv[1]; os.makedirs(out, exist_ok=True); art, pal, seen, frames = bytearray(), {}, {}, []
    def image(a, x, y):                             # Colour 0 is where nothing is
        h, w = a.shape[:2]; c = a[..., 0].astype(np.uint32) << 16 | a[..., 1].astype(np.uint32) << 8 | a[..., 2]; u, inv = np.unique(c, return_inverse=True); ix = np.zeros((h, (w + 7) & ~7), np.uint8); there = set(np.unique(c[a[..., 3] > 0]).tolist())
        ix[:, :w] = np.where(a[..., 3] > 0, np.array([pal.setdefault(v, len(pal) + 1) if v in there else 0 for v in u.tolist()])[inv].reshape(h, w), 0); b = ix.tobytes(); key = (b, w)
        if key not in seen: art.extend(bytes(-len(art) % 8)); seen[key] = BASE + len(art); art.extend(b)
        return seen[key], w, h, x, y
    jobs = [(a, t, wear) for wear in range(3) for a in ACTS for t, _ in ACTS[a]]
    with multiprocessing.Pool(min(12, os.cpu_count())) as pool:
        for q in pool.imap(drawn, jobs): frames += [image(*p) for p in q]
    signs = [image(np.asarray(p), 0, 0) for p in plates()]; assert len(pal) < 256, len(pal)
    im = wall().quantize(255, dither=Image.Dither.NONE); back = np.asarray(im.convert("RGB")); figure, pal = pal, {}; back = image(np.dstack([back, np.full((480, 640), 255, np.uint8)]), 0, 0)
    f = open(f"{out}/salesman_data.h", "w"); f.write("/* Written by sw/charon/art/charon_salesman_image.py */\n"); table = lambda kind, name, v: f.write(f"static const {kind} {name}[] = {{" + ", ".join(map(str, v)) + "};\n")
    row = lambda v: f"{{0x{v[0]:X}, {v[1]}, {v[2]}, {v[3]}, {v[4]}}}"; f.write("typedef struct { u32 adr; s16 w, h, x, y; } image_t;\n"); table("image_t", "FRAME", map(row, frames)); table("image_t", "SIGN", map(row, signs)); table("image_t", "BACK", [row(back)])
    table("u8", "TICKS", [n for a in ACTS.values() for _, n in a]); first = np.cumsum([0] + [len(a) for a in ACTS.values()]); table("u8", "FIRST", first); table("s16", "LASTS", [sum(n for _, n in a) for a in ACTS.values()]); f.write(f"#define MOMENTS {first[-1]}\n#define STAGE {STAGE}\n#define FLOOR {FLOOR}\n#define PANEL {PANEL}\n#define ROWS {ROWS[0]}\n#define ROW_HIGH {ROWS[1]}\n")
    both = [0] * 512; [both.__setitem__(i, 16 << 24 | c) for c, i in figure.items()]; [both.__setitem__(256 + i, 16 << 24 | c) for c, i in pal.items()]; f.write("#define SPRITE_COLORS 512\n"); table("u32", "SPRITE_PALETTE", [f"0x{v:X}" for v in both])
    open(f"{out}/art.bin", "wb").write(art + bytes(-len(art) % 4)); print(f"{len(figure)} colours of him, {len(frames)} pictures, {len(art)} bytes of art"); assert len(art) < 0x3C00000

if __name__ == "__main__": main()
