#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The makers' goods that stand about and can be shot: an open carton of Lethe with its bottles, an open case of Lyssa with its vials, a drum of Ate.

    charon_goods.py         writes them into pictures/goods/; the build only reads those
Shut ones are drawn with lethe(1) and lyssa(1); the game doesn't use them.
"""
import os
from PIL import Image
import charon_finds, charon_furniture as cf, charon_people as gp
HERE = os.path.dirname(os.path.abspath(__file__)) + "/pictures/goods"
Thing = cf.Thing
cf.MATTER.update(carton=((128, 98, 64), .0, 2), flap=((146, 116, 80), .0, 2), tape=((150, 138, 106), .05, 5), ate=((98, 30, 24), .12, 10), rim=((62, 26, 22), .16, 12), straw=((132, 112, 66), 0, 1))
def label(of, w, h, c, c2, paper=None, t=None):
    name, _, _, rows = gp.MAKERS[of]; rows = rows.split(); q = Image.new("RGBA", (w, h), (*(paper or (0, 0, 0)), 255 if paper else 0)); o = (w - len(rows[0])) // 2; y0 = max(0, (h - 6 - len(rows)) // 2)
    for y, r in enumerate(rows):
        for x, v in enumerate(r):
            if v in "#+": q.putpixel((o + x, y0 + y), (*(c2 if v == "+" else c), 255))
    t = cf.letters(name, t or c, gp.FONT, 1); q.alpha_composite(t, ((w + 1 - t.width) // 2, h - 6)); return q
def lethe(shut=0):
    b = Thing(32, 22, 32, 201); b.box(2, 30, 2, 20, 0, 19, "carton", .7)
    if shut: b.box(2, 30, 2, 11, 18.6, 19.6, "flap", .3).box(2, 30, 11.3, 20, 18.6, 19.8, "flap", .3).box(2, 30, 9.4, 13, 19.2, 20.1, "tape", .2).box(14, 18, 19.6, 20.3, 12, 19, "tape", .2)
    else:
        [b.drum(x, y, 12, 23, 3.3, "bottle", edge=.8).drum(x, y, 22.5, 26, 2.9, "cap", edge=.6) for x, y in ((7.5, 7), (15.5, 6.5), (24, 7.5), (11.5, 14), (20, 14.5))]
        b.box(-.6, 2.4, 2, 20, 16, 19.6, "flap", .4).box(29.6, 32.4, 2, 20, 16, 19.6, "flap", .4).box(3, 29, 19.4, 21.8, 15.6, 19.4, "flap", .4)
    return b.sign(4.5, 27.5, .8, 15.2, label("crate", 23, 14, (138, 34, 28), (150, 128, 84), (196, 186, 158)), 18, False, .3)
def lyssa(shut=0):
    b = Thing(32, 22, 36, 205); b.box(2, 30, 2, 20, 0, 19, "teal", .9); [b.box(x, x + 2.6, y, y + 2.6, .2, 19.3, "steel", .5) for x in (1.3, 28.1) for y in (1.3, 18.1)]; b.box(1.4, 30.6, 1.4, 20.6, 16.4, 17.6, "steel", .3)
    if shut: b.box(1.6, 30.4, 1.6, 20.4, 18, 21.5, "teal", 1).rod((11, 11, 23), (21, 11, 23), .9, "dark").rod((11, 11, 21), (11, 11, 23), .9, "dark").rod((21, 11, 21), (21, 11, 23), .9, "dark"); [b.box(x, x + 3, 19.8, 21.4, 14.6, 19, "brass", .4) for x in (6, 23)]
    else:
        b.box(3.6, 28.4, 3.6, 18.4, 18.6, 19.4, "rubber", .3); [b.drum(x, y, 18, 24, 2.5, "vial", edge=.6).drum(x, y, 23.6, 26, 1.8, "steel", edge=.4).drum(x, y, 25.8, 27, 1.6, "crimson", edge=.3) for x in (7, 13, 19, 25) for y in (7.5, 14) if (x, y) != (19, 14)]; b.box(2, 30, 0, 2, 18, 30, "teal", .7)
    return b.sign(4.8, 27.2, 1, 15.4, label("crate2", 22, 14, (208, 200, 176), (206, 134, 40)), 18, False, .3)
def ate():
    b = Thing(28, 24, 28, 207); b.drum(14, 12, 0, 21.5, 10, "ate", edge=.8); [b.tube(14, 12, z, z + 1.3, 10.5, "ate", 1.1, edge=.5) for z in (1.6, 18)]; b.tube(14, 12, 20.6, 22.6, 10.6, "rim", 1.4, edge=.5).tube(14, 12, 0, 1.5, 10.5, "rim", 1.2, edge=.5)
    return b.drum(9, 9, 21.2, 22.4, 1.8, "steel", edge=.4).drum(18.5, 15, 21.2, 22.2, 1.1, "brass", edge=.3).sign(5, 23, 2.6, 18.4, label("fuel", 17, 15, (214, 204, 176), (232, 150, 52)), 12, False, .2)
def go(b): cf.WEAR[0] = .7; q = b.draw(); return q.crop(q.getbbox())
ALL = {"crate": lethe, "crate2": lyssa, "fuel": ate}
def goods(kind): return Image.open(f"{HERE}/{kind}.png").convert("RGBA")
if __name__ == "__main__": os.makedirs(HERE, exist_ok=True); [go(f()).save(f"{HERE}/{k}.png", optimize=True) for k, f in ALL.items()]
