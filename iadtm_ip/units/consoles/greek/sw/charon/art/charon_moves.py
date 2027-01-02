"""His movements: for each picture, how he stands."""
import math
def ease(t): t = min(max(t, 0), 1); return t * t * (3 - 2 * t)
def foot(u):
    """Running: on the ground from before him to behind him, then the heel comes up and the knee brings it forward."""
    u %= 1
    if u < .36: k = u / .36; return 30 - 62 * k, 1.0 * (k > .8) * (k - .8) * 20, -14 * max(0, 1 - k * 5) + 38 * max(0, (k - .6) / .4)
    k = (u - .36) / .64; y = -32 + 62 * ease(k); z = 4 + 46 * math.sin(math.pi * min(1, k * 1.25)) ** 1.2 * (1 - k * .55) if k < .8 else 4 + 20 * math.sin(math.pi * .5 * (1 - k) / .2) * .55; return y - 8 * math.sin(math.pi * k), max(z, 0), 38 + 34 * math.sin(math.pi * min(1, k * 1.6)) - 66 * ease(k * 1.15)
def arm(f):
    """The hand on one arc about the shoulder, so the elbow stays bent and nothing jumps; f: 1 before him, -1 behind him."""
    a = math.radians(24 + 40 * f); r = 30.5 + 1.2 * f; return 22.5 - 2.2 * f, -2 + r * math.sin(a), 141.5 - r * math.cos(a)
def run(t):
    w = 2 * math.pi * t; a, b = foot(t), foot(t + .5); s = math.sin(w + .5)
    return dict(up=-3.5 + 3.4 * math.sin(2 * w - .9), lean=13 + 2 * math.sin(2 * w), twist=15 * s, hips=-11 * s, roll=3 * s, nod=1.5 * math.sin(2 * w + .6), look=-9 * s, belly=2.6 * math.sin(2 * w - 2.3), swing=-3 + 3 * math.sin(2 * w - 2.6), sway=2.5 * math.sin(w - .9), hands=("fist", "fist"),
                feet=((7.5, a[0], a[1], a[2]), (7.5, b[0], b[1], b[2])), wrist=(arm(-math.sin(w + .32)), arm(math.sin(w + .32))))      # The hands a little after the shoulders
def kick(t, at, d=.10): u = (t - at) / d; return 0 if u < 0 else math.exp(-u) * min(1, u * 9)
def guns(t):
    """The title: he breathes, shifts his weight, shoots once with each hand, then with both, and lifts an eyebrow."""
    w = 2 * math.pi * t; R, L = kick(t, .22) + kick(t, .58), kick(t, .36) + kick(t, .58); b = .5 - .5 * math.cos(2 * w); both = R + L
    late = kick(t - .035, .22) + kick(t - .035, .36) + 1.8 * kick(t - .035, .58); side = 2.2 * math.sin(w)
    return dict(up=.5 * b - .9 * late, side=side, roll=1.8 * math.sin(w), twist=7 * (R - L) + 2 * math.sin(w), lean=-1.5 - 3.5 * both * .6, breath=b, belly=1.6 * math.sin(40 * (t - .2)) * late, swing=-2.0 * late, sway=-1.5 * math.cos(w), look=6 * math.sin(w) + 5 * (L - R), nod=-4 * late + 3 * math.exp(-((t - .78) / .06) ** 2), tip=3.5 * math.sin(w) + 5 * math.exp(-((t - .8) / .08) ** 2), brow=1.1 * math.exp(-((t - .8) / .07) ** 2),
                wrist=((27, 13 - 7 * R, 133 + .5 * b + 5 * R), (27, 13 - 7 * L, 133 + .5 * b + 5 * L)), pitch=(34 * R, 34 * L))
def row(t):
    """Standing in the canoe, he paddles on the side of whoever looks: in before him, back through the water, out and forward again."""
    w = 2 * math.pi * t; f = math.cos(w); up_ = max(0., -math.sin(w)); up_ = up_ * up_ * (3 - 2 * up_); lean = 15 + 9 * f
    a = (10, 24 + 15 * f, 112 + 9 * up_ - 4 * f); b = (30, 27 + 15 * f, 84 + 15 * up_ - 5 * f)
    return dict(up=-7 - 2 * f, lean=lean, twist=-10 - 9 * f, hips=-6, nod=3, look=14, belly=1.2 * math.sin(w - .8), swing=-2 - 2 * f, hands=("fist", "fist"), feet=((11, -20, 0, 0), (11, 20, 0, 0)), wrist=(a, b), paddle=(up_, f))
def hold(gun, kick=0., rise=0.):
    """Both hands on a gun in front of his belly; kick: how far it comes back (cm), rise: how far its muzzle goes up (degrees)."""
    y = 17 - kick; z = (124 if gun == "rocket" else 117) + .12 * kick; return dict(gun=gun, hold=(-4, y, z), rise=rise, hands=("fist", "fist"), wrist=((7, y - 4, z - 4), (1, y + 13 - .2 * kick, z - 3)))
def aim(t, gun="rifle"):
    w = 2 * math.pi * t; b = .5 - .5 * math.cos(w); return dict(up=-4 + .6 * b, lean=7, twist=-14, hips=-6, breath=b, nod=2, look=12, feet=((11, -9, 0, 0), (11, 12, 0, 0)), **hold(gun, .8 * b))
def fire(t, gun="rifle"):
    """One shot: the kick goes from the gun through shoulder, belly and head, each a little later."""
    k = kick(t, .02, .16); j = kick(t, .09, .2); n = {"rifle": 1, "scatter": 2, "repeater": .6, "rocket": 2.4, "pump": .8}[gun]; p = aim(0, gun); p.update(hold(gun, 7 * n * k, 7 * n * k)); p.update(lean=7 - 5 * n * k, twist=-14 - 4 * n * k, nod=2 - 4 * n * j, belly=1.5 * n * math.sin(26 * t) * math.exp(-4 * t), swing=-2 * n * j, up=-4 - 1.6 * n * j); return p

def stand(t, gun="rifle"):
    """Waiting, the gun low: he breathes, his weight goes from one leg to the other, and he looks about once."""
    w = 2 * math.pi * t; b = .5 - .5 * math.cos(2 * w); g = aim(0, gun); g.update(hold(gun, 1.5 + .8 * b, -9)); look = 26 * ease((t - .30) / .08) - 48 * ease((t - .50) / .12) + 22 * ease((t - .76) / .1)
    g.update(up=-1.5 + .7 * b, side=2.4 * math.sin(w), roll=2.0 * math.sin(w), lean=2, twist=-10, hips=-4, breath=b, belly=.5 * math.sin(2 * w - .6), nod=1, look=10 + look, sway=-1.2 * math.cos(w), feet=((11, -4, 0, 0), (11, 7, 0, 0))); return g
def hit(t, gun="rifle"):
    """Struck: chest and head go back at once, the belly after them, one foot catches him."""
    k = kick(t, 0, .22); j = kick(t, .10, .24); g = aim(0, gun); g.update(hold(gun, 7 * k, 20 * k)); g.update(lean=7 - 24 * k, twist=-14 + 22 * k, nod=2 - 16 * j, look=12 - 20 * k, belly=4 * j, swing=5 * j, up=-4 - 3 * j, feet=((11, -9 - 9 * k, 0, 0), (11, 12, 0, -16 * k))); return g
def die(t):
    """Over backwards onto his case: it rocks once, his feet stay in the air a while, and then they drop."""
    a = ease(t / .14); f = min(1, max(0, (t - .10) / .34)) ** 2.0; land = max(0, t - .44); rock = math.exp(-land * 7) * math.sin(land * 34) if land else 0; up_ = ease((t - .16) / .22) * (1 - ease((t - .70) / .16)); fling = ease(t / .2); w = ease((t - .46) / .3)
    arms = lambda s: (22 + 24 * fling - 2 * w, 8 - 14 * w * (s > 0) + 4 * rock, 128 + 26 * fling - 10 * w * (s > 0) + 3 * rock)
    legs = lambda s: (9 + 7 * w, 4 + (30 + 5 * s) * up_ + 5 * rock * s, 3 + (34 - 7 * s) * up_ + 4 * (1 - up_) * w, -26 * up_ - 10 * w)
    return dict(fall=84 * f + 9 * rock, slide=62 * f, bounce=4 * abs(rock), lean=-16 * a + 12 * f, nod=-14 * a + 24 * f - 6 * rock, look=-16 * w, twist=10 * a - 6 * w, up=-5 * a, belly=3.5 * rock, swing=-3 * f, sway=3 * a, hands=("fist", "fist"), wrist=(arms(-1), arms(1)), feet=(legs(-1), legs(1)), cigar=t < .1)
