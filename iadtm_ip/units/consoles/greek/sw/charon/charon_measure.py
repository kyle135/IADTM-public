#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What Charon's measuring version (make measure) wrote down: charon_measure.py <head> <records> [<list file> <place>]
       charon_measure.py <head> <records> walk <file>     the look along the houses as a table

<head> is the DDR's 8 words from H'7BFFFE0 on, <records> 16 words a record from H'7C00000 on, little-endian (make measure_board on the
ZedBoard). Each place was played twice in the same way, with the 3D and without it, and each picture was shown twice, so the
busiest line of the same sprites is known with the memory to themselves, with the SH-2 at work, with the triangle engine,
and with both. Word 14 of a record is how long the SH-2 worked for the picture after it (0: the record has none, as before CHANGELOG 9.79
or where the SH-2 rested), in the engines' clocks, 64 at a time. With a list file of greek_game_host the sprites that were loaded are held against those of the program on the PC."""
import struct, sys
NAMES = ["the road, early", "the road, late", "the road's boss", "the second ride on the Styx", "a lift ride", "along the houses", "the hospital"]
MODES = ["plays", "falls", "bill", "over", "clear", "title", "fare", "the walkway", "a ride on the Styx"]
LINE = 3200
PICTURE = 1680000                              # Clocks until the next one


def words(path): d = open(path, "rb").read(); return struct.unpack(f"<{len(d) // 4}I", d[:len(d) // 4 * 4])


head, w = words(sys.argv[1]), words(sys.argv[2])
if head[0] != 0x43484D32: sys.exit("the program hasn't written anything")
count, tour = head[1], head[2]
rec = [w[16 * i:16 * i + 16] for i in range(min(count, len(w) // 16, 0x10000))]
if not tour: print("the tour isn't over yet"); tour = count
if count > 0x10000: sys.exit("the ring has gone round: the tour is overwritten")
clocks, lost, sprites = (lambda r: r[0] & 0xFFFF), (lambda r: r[1]), (lambda r: r[2] & 0xFFFF)
bad = 0


def say(what, r, base=None):
    c = sorted(map(clocks, r)); t = f"  {what:34s} {sum(c) // len(c):5d} on average, {c[-1]:5d} at most"
    if base:
        d = sorted(clocks(a) - clocks(b) for a, b in zip(r, base)); full = [(clocks(a), clocks(b)) for a, b in zip(r, base) if clocks(b) >= 2400]
        t += f"; {sum(d) / len(d):+6.1f}, at most {d[-1]:+4d}"
        if full: t += f"; where a line has 2,400 and more {100 * sum(a - b for a, b in full) / sum(b for _, b in full):+.1f}%"
    late = sum(1 for x in r if lost(x))
    return t + (f";  {late} PICTURES WITH A LINE LOST" if late else "")


def works(what, r):
    c = [x[14] for x in r if x[14]]
    if c: print(f"  {what:34s} {sum(c) // len(c):7d} clocks a picture on average, {max(c):7d} at most of {PICTURE}" + (f";  {sum(x > PICTURE for x in c)} PICTURES TOO LONG" if max(c) > PICTURE else ""))


def signed(v): return v - (v >> 31 << 32)


def walk(leg):
    """The triangle engine's own lines. What it draws is the picture that the record's camera belongs to."""
    leg = [r for r in leg if r[7] >> 20 & 7 and r[10]]        # The first one has no camera yet
    print(f"along the houses, as high as the camera gets: {len(leg)} pictures")
    for z in sorted({r[10] for r in leg}):
        r = [x for x in leg if x[10] == z]; m = max(r, key=lambda x: x[3] & 0xFFFF)
        print(f"  {z / 65536:.2f} times: the triangle engine's busiest line {sum(x[3] & 0xFFFF for x in r) // len(r)} clocks on average, {m[3] & 0xFFFF} at most of 3200 "
              f"(line {m[3] >> 16}, camera {signed(m[8]) / 65536:.1f}, {signed(m[9]) / 65536:.1f}); {max(x[5] for x in r)} reads at most, {sum(1 for x in r if x[4])} pictures with a line late")
    if len(sys.argv) == 5 and sys.argv[3] == "walk":
        with open(sys.argv[4], "w") as f:
            print("camera_x camera_y zoom now shake t sh2_rests line clocks late reads", file=f)
            for x in leg: print(f"{signed(x[8]) / 65536:.4f} {signed(x[9]) / 65536:.4f} {x[10] / 65536:.4f} {x[11]} {signed(x[12])} {x[13]} {x[7] >> 23 & 1} {x[3] >> 16} {x[3] & 0xFFFF} {x[4]} {x[5]}", file=f)


print("Clocks of the busiest sprite line of each picture, of 3,200; differences are of the same picture against the first row")
for p, name in enumerate(NAMES):
    legs = [[r for r in rec[:tour] if r[7] >> 24 == 2 * p + off] for off in (1, 0)]
    if not any(legs): continue
    busy, idle = zip(*[([r for r in l if not r[7] >> 23 & 1], [r for r in l if r[7] >> 23 & 1]) for l in legs])
    if p == 5:
        walk(legs[1]); works("the SH-2 itself", legs[1]); bad += sum(1 for r in legs[1] if r[4]); continue
    if p < 5: no3d, with3d = 0, 1
    else: no3d, with3d = 1, None
    if not idle[no3d]: print(f"{name}: not both times yet"); continue
    n = len(idle[no3d]); print(f"{name}: {n} pictures, {max(sprites(r) for r in idle[no3d])} sprites at most")
    base = idle[no3d]
    print(say("the sprites alone", base)); print(say("and the SH-2 at work", busy[no3d], base))
    if with3d is not None:
        same = len(idle[1]) == n and all(a[6] == b[6] and sprites(a) == sprites(b) for a, b in zip(idle[1], base))
        on = [i for i in range(min(n, len(idle[1]))) if idle[1][i][7] >> 20 & 7]
        if not same: bad += 1; print("  WRONG: it was not played in the same way both times")
        print(f"  the 3D is on in {len(on)} of them")
        if on:
            b = [base[i] for i in on]; i3, b3 = [idle[1][i] for i in on], [busy[1][i] for i in on]
            print(say("and the triangle engine", i3, b)); print(say("and both", b3, b))
            print(f"  the triangle engine's own busiest line: {max(r[3] & 0xFFFF for r in i3 + b3)} clocks of {LINE if i3[0][7] >> 20 & 7 == 1 else 2 * LINE}, {sum(1 for r in i3 + b3 if r[4])} pictures with a line late")
    works("the SH-2 itself, without the 3D" if with3d is not None else "the SH-2 itself", busy[no3d])
    if with3d is not None: works("the SH-2 itself", busy[1])
    bad += sum(1 for l in legs for r in l if lost(r))
play = rec[tour:]
if play:
    print(f"Played after the tour, at full speed: {len(play)} pictures")
    for m in sorted({r[7] >> 16 & 15 for r in play}):
        for three in (0, 1):
            r = [x for x in play if x[7] >> 16 & 15 == m and bool(x[7] >> 20 & 7) == bool(three)]
            if r: print(say(f"{MODES[m]}{', 3D' if three else ''} ({len(r)})", r))
    works("the SH-2 itself", play)
    again = sum(((b[7] - a[7]) & 0xFFFF) - 1 for a, b in zip(play[1:], play[2:])); bad += sum(1 for r in play if lost(r))
    print(f"  {again} times a picture was shown again because the SH-2 wasn't ready")
if len(sys.argv) > 4 and sys.argv[3] != "walk":
    d, o, k = open(sys.argv[3], "rb").read(), 0, []
    while o < len(d): n = struct.unpack_from("<I", d, o)[0]; k.append(n); o += 4 + 64 * n
    r = [sprites(x) for x in rec if x[7] >> 24 == int(sys.argv[4]) and x[7] >> 23 & 1]
    off = sum(a != b for a, b in zip(r, k)); bad += off > 0; print(f"place {sys.argv[4]}: {len(r)} pictures, {off} with another number of sprites than on the PC")
print(f"{count} records, {bad} wrong")
sys.exit(bad != 0)
