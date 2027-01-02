#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What lies about to be picked up: the makers' drugs, the weapons, the apron of lead. Solid and lit as the hospital's furniture is, with its tools.

    charon_finds.py                         writes them into pictures/finds/; the build only reads those
    charon_finds.py <file.png>              all of them on one sheet, beside the first ones
"""
import concurrent.futures, os, sys
import numpy as np
from PIL import Image
import charon_furniture as cf, charon_people as gp
HERE = os.path.dirname(os.path.abspath(__file__)) + "/pictures/finds"
cf.MATTER.update(olive=((84, 92, 50), .10, 9), pill=((214, 156, 30), .24, 16), black=((24, 23, 27), .24, 16), bottle=((170, 84, 20), .34, 22), cap=((172, 170, 160), .14, 12), vial=((44, 132, 122), .42, 26), rubber2=((60, 62, 68), .10, 8), crimson=((136, 34, 28), .18, 12),
                 gun=((66, 70, 78), .26, 16), gun2=((44, 46, 54), .22, 14), apron=((62, 92, 104), .08, 6), hem=((34, 50, 60), .06, 5), fuelred=((128, 36, 26), .22, 14), flame=((240, 150, 44), 0, 1))
Z = 14                                              # Nothing of it is near the floor: it hangs in the air
class Find(cf.Thing):
    """Three quarters of its size: as many rays for each dot of the picture, from fewer dots of the thing."""
    def rays(self):
        cf.SS = 3; on, *rest = super().rays(); cf.SS = 4; return (np.pad(on, [(0, -v % 4) for v in on.shape]), *rest)
def mark(of, w, h, paper=(206, 200, 182)):
    """A label: paper, a band of the maker's colour, and its mark."""
    _, ink, ink2, rows = gp.MAKERS[of]; rows = rows.split(); k = tuple(int(v) for v in gp.PROPS[ink][2]); k2 = tuple(int(v) for v in gp.PROPS["sand" if ink2 == "bone" else ink2][2]); q = Image.new("RGBA", (w, h), (*paper, 255))
    q.paste((*k, 255), (0, h - 2, w, h)); x0, y0 = (w - len(rows[0])) // 2, (h - 2 - len(rows)) // 2
    for y, r in enumerate(rows):
        for x, c in enumerate(r):
            if c != "." and 0 <= x + x0 < w and 0 <= y + y0 < h: q.putpixel((x + x0, y + y0), (*(k2 if c == "+" else k), 255))
    return q
def lethe(): return Find(22, 16, Z + 21, 3).drum(11, 8, Z, Z + 15, 9, "bottle", edge=1.4).drum(11, 8, Z + 14.5, Z + 16, 7, "bottle").drum(11, 8, Z + 15.5, Z + 20, 8, "cap", edge=1.2).sign(2.5, 19.5, Z + 1.5, Z + 13, mark("crate", 15, 11), 8, worn=.2)
def lyssa(): return Find(22, 16, Z + 24, 4).drum(11, 8, Z, Z + 14, 8.6, "vial", edge=1.6).drum(11, 8, Z + 13, Z + 17, 8, "vial", 4, edge=1.2).drum(11, 8, Z + 16.5, Z + 20, 5, "steel", edge=.8).drum(11, 8, Z + 19.5, Z + 21.5, 3.6, "crimson").sign(3.5, 18.5, Z + .8, Z + 13, mark("crate2", 13, 11), 8, worn=.2)
def ker(): return Find(18, 14, Z + 24, 5).rod((9, 7, Z + 6), (9, 7, Z + 14.4), 5.8, "pill").rod((9, 7, Z + 15), (9, 7, Z + 17), 6, "black")
def armour():
    b = Find(28, 14, Z + 30, 6).soft(4, 24, 4, 9, Z, Z + 18, "apron", 2.4, 1.0).soft(7, 21, 4, 9, Z + 14, Z + 23, "apron", 2.2, .8).rod((8, 6, Z + 20), (6.8, 6, Z + 24), 2.2, "apron").rod((20, 6, Z + 20), (21.2, 6, Z + 24), 2.2, "apron").melt(4, 1.2)
    b.box(3.6, 24.4, 3.6, 9.8, Z + 7.5, Z + 10.5, "hem", .8).box(12, 16, 8, 10.8, Z + 7, Z + 11, "brass", .6); q = Image.new("RGBA", (7, 7))
    for y, r in enumerate(("#.....#", "##...##", ".#...#.", "...#...", "...#...", "..###..", "..###..")):        # Radiation, more or less
        for x, c in enumerate(r):
            if c == "#": q.putpixel((x, y), (186, 150, 44, 255))
    return b.sign(10.5, 17.5, Z + 13, Z + 20, q, 7, worn=.2)
def rifle(): return Find(36, 10, Z + 16, 7).box(1, 9, 3.5, 6.5, Z + 4, Z + 9, "oak", 1.2).box(8, 21, 3, 7, Z + 5.5, Z + 10, "gun", .9).box(20, 27, 3.2, 6.8, Z + 6, Z + 9.4, "oak", 1).rod((26, 5, Z + 8), (35, 5, Z + 8), 1.0, "gun2").rod((10, 5, Z + 12.6), (19, 5, Z + 12.6), 1.3, "gun2").rod((12, 5, Z + 10), (12, 5, Z + 12), .8, "gun2").rod((17, 5, Z + 10), (17, 5, Z + 12), .8, "gun2").rod((11, 5, Z + 5.5), (9.5, 5, Z + 1), 1.4, "gun2").rod((17, 5, Z + 6), (18.5, 5, Z), 1.9, "brass", 1.7).rod((33, 5, Z + 8), (33, 5, Z + 11), .7, "gun2")
def scatter(): return Find(36, 10, Z + 14, 8).rod((2, 5, Z + 3.5), (11, 5, Z + 7.5), 2.5, "wood", 2).box(10, 17, 3, 7, Z + 5.5, Z + 10.5, "brass", 1).rod((16, 3.8, Z + 9.3), (35, 3.8, Z + 9.3), 1.5, "gun").rod((16, 6.2, Z + 7.9), (35, 6.2, Z + 7.9), 1.5, "gun").box(18, 26, 3, 7.6, Z + 4.6, Z + 7.4, "wood", 1.1).rod((13, 5, Z + 5.5), (12.4, 5, Z + 2.8), .7, "gun2")
def repeater(): return Find(36, 12, Z + 16, 9).box(1, 7, 4, 7, Z + 5, Z + 10, "gun2", 1).box(6, 22, 3, 8, Z + 5.5, Z + 11.5, "gun", 1).rod((21, 5.5, Z + 10), (35, 5.5, Z + 10), 1.1, "gun2").rod((21, 4, Z + 7.6), (34, 4, Z + 7.6), 1.0, "gun2").rod((21, 7, Z + 7.6), (34, 7, Z + 7.6), 1.0, "gun2").box(30, 32, 2.6, 8.4, Z + 6, Z + 11.4, "gun", .6).ball(15, 7, Z + 3, 4.8, 2.6, 4.8, "brass").rod((9, 5.5, Z + 5.5), (8, 5.5, Z + 1), 1.4, "gun2").rod((10, 5.5, Z + 13.4), (18, 5.5, Z + 13.4), 1, "gun2")
def flamer(): return Find(36, 14, Z + 18, 10).rod((5, 6, Z + 11), (15, 6, Z + 11), 4.3, "fuelred").box(8.6, 10.2, 1.4, 10.8, Z + 6.6, Z + 15.5, "gun2", .5).rod((4, 7, Z + 5), (24, 7, Z + 5), 1.7, "gun").rod((15, 6, Z + 11), (20, 6.5, Z + 6), 1, "brass").rod((24, 7, Z + 5), (30, 7, Z + 5), 2.5, "gun2", 2.9).rod((11, 7, Z + 5), (10, 7, Z + .5), 1.4, "gun2").ball(32.6, 7, Z + 5.5, 2.2, 1.6, 1.8, "flame")
def rocket(): return Find(38, 14, Z + 16, 11).rod((3, 6, Z + 8), (27, 6, Z + 8), 3.3, "olive").rod((1, 6, Z + 8), (4, 6, Z + 8), 4.4, "gun2", 3.4).rod((26, 6, Z + 8), (28, 6, Z + 8), 3.9, "gun2").rod((29, 6, Z + 8), (33, 6, Z + 8), 4, "crimson", 3.6).rod((33, 6, Z + 8), (36.3, 6, Z + 8), 3.4, "crimson", .9).rod((14, 7, Z + 5), (13, 7, Z), 1.4, "gun2").rod((20, 7, Z + 5), (20.6, 7, Z + .6), 1.2, "oak").box(13, 18, 5, 7.6, Z + 11, Z + 14, "gun", .7)
def pump(): return Find(36, 14, Z + 18, 12).rod((7, 6, Z + 8), (21, 6, Z + 8), 3.9, "teal").rod((3, 6, Z + 8), (7, 6, Z + 8), 1, "steel").rod((2.5, 6, Z + 4.5), (2.5, 6, Z + 11.5), 1.3, "gun2").rod((21, 6, Z + 8), (24, 6, Z + 8), 3.2, "brass", 2).rod((24, 6, Z + 8), (34, 6, Z + 8), 1.2, "steel", .7).drum(14, 7, Z + 11, Z + 12.6, 1.4, "brass").ball(14, 7, Z + 14.6, 3, 1.8, 3, "cap").rod((14, 8.9, Z + 14.4), (15.2, 8.9, Z + 16), .4, "crimson").rod((12, 7, Z + 5), (11, 7, Z), 1.4, "gun2")
def pole(): return Find(38, 12, Z + 16, 13).rod((4, 6, Z + 5), (33, 6, Z + 9), 1.1, "steel").rod((2.5, 6, Z + 1), (4.5, 6, Z + 9.5), 1.1, "steel").rod((33, 6, Z + 6), (32, 6, Z + 13), .9, "steel").soft(29.5, 36, 5, 8, Z - 1, Z + 7, "bag", 1.4, .8).ball(2.5, 6.5, Z + .8, 1.6, 1.6, 1.6, "rubber").ball(4.4, 6.5, Z + 10, 1.6, 1.6, 1.6, "rubber")
def printed(rows, ink):
    q = Image.new("RGBA", (len(rows[0]), len(rows)))
    for y, r in enumerate(rows):
        for x, c in enumerate(r):
            if c in ink: q.putpixel((x, y), (*ink[c], 255))
    return q
def card():                                         # The Head Surgeon's: it opens the bridge. His picture, and a strip that is worn
    b = Find(30, 10, Z + 22, 14).box(1, 29, 3.6, 6, Z, Z + 19, "cap", 1).box(12.5, 17.5, 3.8, 5.8, Z + 18.4, Z + 21, "steel", .5)
    return b.sign(2, 28, Z + 1, Z + 18, printed(("TTTTTTTTTTTTTTTTTTTTTTTTTT",) * 4 + ("..........................", "..gggggg......rr..........", "..ggssgg......rr...kkkkk..", "..gsssg.....rrrrrr........", "..gkskg.....rrrrrr.kkkk...", "..gsssg.......rr..........", "..tttttt......rr...kkkkk..", "..tttttt..................", "..........................", "DDDDDDDDDDDDDDDDDDDDDDDDDD", "DDDDDDDDDDDDDDDDDDDDDDDDDD", "DDDDDDDDDDDDDDDDDDDDDDDDDD", ".........................."), dict(T=(40, 92, 90), g=(92, 104, 100), s=(138, 142, 100), k=(40, 40, 46), t=(44, 100, 98), r=(146, 34, 30), D=(34, 32, 36))), 5, worn=.3)
def permit():                                       # The Director's: the way out. Parking validated
    b = Find(26, 10, Z + 28, 15).box(1, 25, 3.8, 5.8, Z, Z + 25, "yellow", 1.2)
    return b.sign(2, 24, Z + 1, Z + 24, printed(("......................",) * 2 + ("....kkkkkkkkkk........", "....kkkkkkkkkkkk......", "....kkkk....kkkkk.....", "....kkkk.....kkkk.....", "....kkkk.....kkkk.....", "....kkkk....kkkkk.....", "....kkkkkkkkkkkk......", "....kkkkkkkkkk........", "....kkkk..............", "....kkkk..............", "....kkkk..............", "....kkkk..............") + ("......................",) * 2 + ("..rrrrrrrrrrrrrrrrrr..", "..r................r..", "..r.rr.rr.r.rr.rrr.r..", "..r.r.rr.rr.rr.r.r.r..", "..r................r..", "..rrrrrrrrrrrrrrrrrr..", "......................"), dict(k=(36, 34, 38), r=(132, 28, 26))), 5, worn=.25)
ALL = dict(card=card, permit=permit, lethe=lethe, lyssa=lyssa, ker=ker, armour=armour, rifle=rifle, scatter=scatter, repeater=repeater, flamer=flamer, rocket=rocket, pump=pump, pole=pole)
def draw(k): cf.WEAR[0] = .35; q = ALL[k]().draw(); return k, q.crop(q.getbbox())
def main():
    with concurrent.futures.ProcessPoolExecutor(6) as pool: P = dict(pool.map(draw, ALL))
    if len(sys.argv) < 2: os.makedirs(HERE, exist_ok=True); [q.save(f"{HERE}/{k}.png") for k, q in P.items()]; return
    import charon_drops as gd
    im = Image.new("RGBA", (4 * 90, 3 * 46), (62, 60, 66, 255))
    for i, k in enumerate(ALL):
        x, y = i % 4 * 90, i // 4 * 46
        for q, cx in ((gd.old(k) if hasattr(gd, "old") else gd.icon(k), 20), (P[k], 62)): im.alpha_composite(q, (x + cx - q.width // 2, y + 23 - q.height // 2))
    im.resize((im.width * 4, im.height * 4), 0).convert("RGB").save(sys.argv[1]); print({k: q.size for k, q in P.items()})
if __name__ == "__main__": main()
