#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The first crossing's pictures as the game takes them: what is in pictures/river, and where it stands. The sky, the columns and the shore are the triangle engine's."""
import json, os
from PIL import Image
HERE = os.path.dirname(os.path.abspath(__file__)) + "/pictures/river"
ORDER = ("cloud", "under", "mist", "water", "glitter", "lily", "mirror", "boat", "man", "side", "oar", "bank", "flower", "fly", "ring")
def pictures():
    """[(name, picture, x, y)], those of a kind one after another."""
    at = json.load(open(f"{HERE}/where.json")); kind = lambda n: n.rstrip("0123456789_"); num = lambda n: [int(v) for v in n[len(kind(n)):].split("_") if v]
    return [(n, Image.open(f"{HERE}/{n}.png").convert("RGBA"), *at[n]) for n in sorted(at, key=lambda n: (ORDER.index(kind(n)), num(n)))]
def places(): return json.load(open(f"{HERE}/places.json"))
def tables(say, first):
    """first: {kind: the number of its first picture}"""
    p = places(); row = lambda q: "{ " + ", ".join("{ " + ", ".join(map(str, v)) + " }" for v in q) + " }"
    say("/* The first crossing: its pictures; of a cloud where it is at the start, and how much the camera's way and the time move it, of 65536 */")
    say("enum { " + ", ".join(f"E_DAWN_{k.upper()} = {v}" for k, v in first.items()) + f", DAWN_VIEWS = {p['views']} }};")
    say(f"static const s32 DAWN_CLOUD[][3] = {row(p['clouds'])};"); say("/* Lilies: 1/512 m along, its step, the row and which; flowers: along, which, how far up; the water's bands: their steps */")
    say(f"static const s32 DAWN_LILY[][4] = {row(p['lilies'])};"); say(f"static const s16 DAWN_FLOWER[][3] = {row(p['flowers'])};"); say("static const s32 DAWN_PACE[] = { " + ", ".join(map(str, p["pace"])) + " };")
    say("static const s16 DAWN_AT[][2] = { " + ", ".join(f"{{ {x}, {y} }}" for _, _, x, y in pictures()) + " };")
    say("static const u32 DAWN_BACK[240] = { " + ", ".join("0x%02X%02X%02X" % tuple(c) for c in p["back"]) + " };")
