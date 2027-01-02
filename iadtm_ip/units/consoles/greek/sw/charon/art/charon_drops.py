#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What falls in Greek's first game: weapons, and upgrades, which are the makers' own drugs.

    charon_drops.py <out directory>        draws them all on one sheet, drops.png

doc/CHARON.md has the rules.
"""
import os, sys
import numpy as np
from PIL import Image
import charon_people as gp

# Pictures between two shots, shots that a find has (0: no end), harm of one shot, how far it goes in dots
GUNS = {"rifle": (8, 0, 1, 190), "scatter": (22, 20, 1, 130), "repeater": (4, 110, 1, 190), "flamer": (4, 90, .8, 84), "rocket": (42, 8, 10, 190), "pole": (30, 0, 2.5, 26), "pump": (24, 14, 2, 150)}
NAMES = {"pump": "SECOND OPINION"}                              # The others are called what they are
UPGRADES = {"lyssa": 480, "lethe": 360, "armour": 0}         # Pictures that it lasts; 0: until it is used up
# Who leaves what, and how often
DROPS = {"scrapper": ("scatter", .75), "agent": ("scatter", .5), "lethe": ("repeater", .34), "lyssa": ("repeater", .34), "burner": ("flamer", 1), "brute": ("rocket", 1), "doctor": ("pump", .3),
         "crate": ("lethe", 1), "crate2": ("lyssa", 1), "ambulance": ("armour", 1), "government": ("repeater", 1), "army": ("rocket", 1)}
LAB = ("lyssa", "armour", "rocket")                          # And the laboratory leaves all of these

INK = {"k": ("gun", 0), "g": ("gun", 1), "G": ("gun", 2), "l": ("gun", 3), "b": ("dark", 1), "B": ("dark", 2), "o": ("olive", 2), "O": ("olive", 3), "d": ("olive", 1), "r": ("red", 2), "R": ("red", 3), "y": ("yellow", 2),
       "f": ("fire", 2), "s": ("steel", 2), "S": ("steel", 3), "t": ("steel", 1), "u": ("teal", 2), "w": ("white", 2), "W": ("white", 3), "e": ("white", 1)}
ART = {
    "rifle":    ["....llll........", "BbGGGGGGGllllllk", "BBggggggGgggg...", "Bb..gB.yy.......", "....bB.yy......."],
    "scatter":  ["......lllllllllll", "BB.bGGGGGGGGGGGGk", "BBBbggggBBBBBgggk", ".BBb.gk.bbbbb....", "......k.........."],
    "repeater": ["...llll..........", "..GGGGGGSlllllllk", "BBggggggSGGGGGGGk", "BB.gggggSlllllllk", "...yyy..tgggggggk", "...yfy...........", "....yy..........."],
    "flamer":   ["..RRRRRR.........", ".rRRRRRRr......f.", ".rrrrrrrrllllllff", ".GGGGGGGGGGGGGGfy", "..gk..gg.......f.", "..gk............."],
    "rocket":   ["d...........dRR..", "dOOOOOOOOOOOORRR.", "doooooooooooorrrr", "dddddddddddddrrr.", "....gk..bB..drr..", "....gk..bB......."],
    "pump":     ["........R........", ".uuuWuuusSs......", "uuuuWuuuusSSSSSSS", "tttttttttts....SS", ".ttttttt.........", "...gk............"],
    "pole":     ["...........s....", "t..........s.tt.", "tSSSSSSSSSSSSSSt", "t..........s.WW.", "...........s.WW."],
    "armour":   [".tt....tt.", "tSSt..tSSt", "tSSSttSSSt", ".tSSSSSSt.", ".tsSuuSst.", ".tsuuuust.", ".tssuusst.", ".tssssssst"[:9] + ".", "..tttttt.."],
    "duck":     ["....yyy...", "....ykyff.", "y...yyy...", "yyyyyyyy..", ".yyyyyyy..", "..yyyyy..."],
    "boot":     [".rrrr.....", ".kbbk.....", ".kbbk.....", ".kbbbkk...", ".kbbbbbbk.", ".tttttttt."],
    "bedpan":   ["..SSSSSS....", ".SttttttS...", "SttttttttSSS", ".SttttttS...", "..ssssss...."],
    "tail":     ["......WW..", ".....bWW..", "....bb....", "...bB.....", ".bbB......", "bbB......."],
    "missile":  ["t....o...", "tOOOOORR.", "foooooRrr", "tOOOOORR.", "t....o..."]}

def outlined(rgb, on):
    h, w = on.shape; q = np.zeros((h + 2, w + 2, 4), np.uint8); m = np.zeros((h + 2, w + 2), bool); m[1:-1, 1:-1] = on; e = m.copy()
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)): e |= np.roll(m, (dy, dx), (0, 1))
    q[e] = (18, 14, 18, 255); q[1:-1, 1:-1][on] = np.concatenate([rgb[on], np.full((on.sum(), 1), 255, np.uint8)], 1); return Image.fromarray(q, "RGBA")
def icon(kind):
    """A thing to pick up, as charon_finds.py has drawn it; what has no such picture is the old one."""
    at = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pictures", "finds", kind + ".png"); return Image.open(at).convert("RGBA") if os.path.exists(at) else old(kind)
def old(kind):
    """The first ones. A drug is its maker's pack: white, with the mark, and the colour on its side."""
    if kind == "ker":                               # The one pill: black and yellow
        y, x = np.mgrid[:17, :9]; on = np.hypot(x - 4, np.maximum(np.maximum(4 - y, y - 12), 0)) < 4.4; rgb = np.zeros((17, 9, 3), np.uint8); shade = np.array([1, 2, 3, 3, 2, 2, 1, 1, 0])
        for rows, n in ((y < 8, "black"), (y >= 8, "yellow")): rgb[rows] = np.array(gp.PROPS[n])[shade[x[rows]]]
        return outlined(rgb, on)
    if kind in ART:
        rows = ART[kind]; rgb = np.zeros((len(rows), len(rows[0]), 3), np.uint8); on = np.zeros(rgb.shape[:2], bool)
        for y, r in enumerate(rows):
            for x, c in enumerate(r):
                if c != ".": n, k = INK[c]; rgb[y, x] = gp.PROPS[n][k]; on[y, x] = True
        return outlined(rgb, on)
    _, ink, ink2, mark = gp.MAKERS[{"lethe": "crate", "lyssa": "crate2"}[kind]]; mark = mark.split(); w = len(mark[0]) + 4; h = len(mark) + 7
    rgb = np.zeros((h, w, 3), np.uint8); rgb[:] = gp.PROPS["white"][3]; rgb[-4:] = gp.PROPS[ink][2]; rgb[-1] = gp.PROPS[ink][1]
    for y, r in enumerate(mark):
        for x, c in enumerate(r):
            if c != ".": rgb[y + 1 + (len(mark) < 7), x + 2] = gp.PROPS["sand" if c == "+" else ink][2]
    return outlined(rgb, np.ones((h, w), bool))

if __name__ == "__main__":
    im = Image.new("RGBA", (10 * 24, 24), (58, 56, 62, 255))
    for i, k in enumerate((*GUNS, *UPGRADES)): p = icon(k); im.alpha_composite(p, (i * 24 + 12 - p.width // 2, 12 - p.height // 2))
    im.resize((im.width * 6, im.height * 6), 0).convert("RGB").save(sys.argv[1] + "/drops.png")
