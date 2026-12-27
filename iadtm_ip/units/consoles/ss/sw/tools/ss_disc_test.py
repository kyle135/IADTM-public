#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Checks of ss_disc_image.py and ss_test_disc.py (Saturn Gate 10 step 1; make disc_test).

    ss_disc_test.py WORKDIR [IMAGE ...]

The error codes are checked by their own mathematics, not by the code that made them: a
sector's first 2068 bytes leave no remainder under the EDC's polynomial, and each P and Q
word is zero at both roots of the code (ECMA-130 annex A). The volume is read back through
another reader here, and isoinfo when the host has it. IMAGE: images made from real discs, whose Mode 1
sectors must come out of mode1() as they are on the disc (read in place, never stored).
"""
import random
import shutil
import struct
import subprocess
import sys
from pathlib import Path

import ss_disc_image as di
import ss_test_disc as td

checks = failures = 0


def check(what, got, want=True):
    global checks, failures
    checks += 1
    if got != want:
        failures += 1
        print(f"FAIL {what}: {str(got)[:80]}, not {str(want)[:80]}")


def gmul(a, b):
    r = 0
    while b:
        if b & 1:
            r ^= a
        a = a << 1 ^ (0x11D if a & 0x80 else 0)
        b >>= 1
    return r


def codes_ok(s):
    """EDC: polynomial division, bit by bit. ECC: both syndromes of every word."""
    n = 0
    for b in s[:2068]:                          # each byte's low bit goes first
        for i in range(8):
            n = n << 1 | (b >> i & 1)
            if n >> 32:
                n ^= 0x18001801B
    if n:
        return "EDC"
    for half in (0, 1):
        w = [s[12 + 2 * i + half] for i in range(1170)]
        for name, words in (("P", [[43 * m + c for m in range(26)] for c in range(43)]),
                            ("Q", [[(44 * m + 43 * d) % 1118 for m in range(43)] + [1118 + d, 1144 + d] for d in range(26)])):
            for word in words:
                s0 = s1 = 0
                for i in word:                  # Horner's rule at 2
                    s0 ^= w[i]
                    s1 = gmul(s1, 2) ^ w[i]
                if s0 or s1:
                    return name
    return "ok"


def read_volume(sector):
    """{path: bytes} of an ISO 9660 volume, by its directories; sector(n) gives 2048 bytes."""
    def extent(at, size):
        return b"".join(sector(at + i) for i in range((size + 2047) // 2048))[:size]
    v = sector(16)
    check("volume descriptor", v[:7], b"\x01CD001\x01")
    files, todo, dirs = {}, [("", *struct.unpack_from("<I4xI", v, 158))], []
    while todo:
        path, at, size = todo.pop(0)
        dirs.append((path, at))
        d, i, names = extent(at, size), 0, []
        while i < size:
            n = d[i]
            if n == 0:
                i = (i // 2048 + 1) * 2048
                continue
            r = d[i:i + n]
            i += n
            a, ab, s, sb = struct.unpack("<I", r[2:6])[0], struct.unpack(">I", r[6:10])[0], struct.unpack("<I", r[10:14])[0], struct.unpack(">I", r[14:18])[0]
            check(f"{path}: a record's two byte orders", (a, s), (ab, sb))
            name = r[33:33 + r[32]]
            if name in (b"\0", b"\1"):
                continue
            names.append(name)
            p = path + name.decode().split(";")[0]
            if r[25] & 2:
                todo.append((p + "/", a, s))
            else:
                files[p] = extent(a, s)
        check(f"{path or '/'}: names in order", names, sorted(names))
    for at, e in ((18, "<"), (19, ">")):
        t, i, got = sector(at)[:struct.unpack_from("<I", v, 132)[0]], 0, []
        while i < len(t):
            n = t[i]
            a, up = struct.unpack_from(e + "IH", t, i + 2)
            name = t[i + 8:i + 8 + n]
            got.append(("" if name == b"\0" else got[up - 1][0] + name.decode() + "/", a))
            i += 8 + n + (n & 1)
        check("the path table", sorted(got), sorted(dirs))
    return files


def images(work):
    td.main(work)
    img = work / "test.img"
    tracks, indexes, n = di.build(work / "test.cue", img)
    d = img.read_bytes()
    vol = len((work / "test.iso").read_bytes()) // 2048
    want = [(1, 0x41, 0), (2, 0x01, vol + 150), (3, 0x01, vol + 450)]
    check("tracks", tracks, want)
    check("indexes", indexes, [(1, 0), (0, vol), (1, vol + 150), (1, vol + 450), (2, vol + 525)])
    check("lead-out", n, vol + 600)
    check("the header", d[:19], b"IADTMSAT\x01\x01\x03\x00" + struct.pack("<IBH", n, 5, 5))
    check("the header's tracks", struct.unpack_from("<99I", d, 32), tuple(c << 24 | s for _, c, s in want) + (0,) * 96)
    check("the index table", struct.unpack_from("<6I", d, 512 + 2560 * n), tuple(i << 24 | s for i, s in indexes) + (0,))
    check("the image's size", len(d), 512 + 2560 * n + 512)

    def raw(s):
        return d[512 + 2560 * s:512 + 2560 * s + 2352]
    src = (work / "test.iso").read_bytes()
    for s in range(vol):
        r = raw(s)
        if s % 7 == 0:
            check(f"sector {s}'s codes", codes_ok(r), "ok")
        f = s + 150
        check(f"sector {s}", r[:16] == di.SYNC + bytes((int(str(f // 4500), 16), int(str(f // 75 % 60), 16), int(str(f % 75), 16), 1))
              and r[16:2064] == src[2048 * s:2048 * s + 2048])
    audio = b"".join(raw(s) for s in range(vol, n))
    check("the audio", audio == (work / "test.bin").read_bytes())
    files = read_volume(lambda s: raw(s)[16:2064])
    check("the files", files == td.content())
    if shutil.which("isoinfo"):
        for p, b in td.content().items():
            got = subprocess.run(["isoinfo", "-i", work / "test.iso", "-x", f"/{p};1"], capture_output=True).stdout
            check(f"isoinfo: {p}", got == b)
    else:
        print("no isoinfo here: that check is left out")
    r = bytearray(raw(17))                      # codes_ok must see one wrong bit anywhere
    for at in (0, 13, 500, 2065, 2080, 2247, 2300, 2351):
        r[at] ^= 4
        check(f"a wrong bit at {at} is seen", codes_ok(bytes(r)) != "ok")
        r[at] ^= 4


def cues(work):
    """CUE sheets by hand: what they give, or the message they must stop with."""
    (work / "a.bin").write_bytes(bytes(2352 * 1000))
    (work / "b.bin").write_bytes(bytes(2352 * 400))
    (work / "odd.bin").write_bytes(bytes(2352 * 10 + 1))
    A, T = 'FILE "a.bin" BINARY\n', "TRACK 01 MODE1/2352\nINDEX 01 00:00:00\n"
    good = {
        "one file, a pause in it": (A + T + "TRACK 02 AUDIO\nINDEX 00 00:04:00\nINDEX 01 00:06:00\n",
                                    [(1, 0x41, 0), (2, 1, 450)], [(1, 0), (0, 300), (1, 450)], 1000),
        "PREGAP adds sectors": (A + T + "TRACK 02 AUDIO\nPREGAP 00:02:00\nINDEX 01 00:04:00\n",
                                [(1, 0x41, 0), (2, 1, 450)], [(1, 0), (0, 300), (1, 450)], 1150),
        "a file a track": (A + T + "FILE b.bin BINARY\nTRACK 02 AUDIO\nINDEX 00 00:00:00\nINDEX 01 00:02:00\n",
                           [(1, 0x41, 0), (2, 1, 1150)], [(1, 0), (0, 1000), (1, 1150)], 1400),
        "the first track's PREGAP is not in the image": (A + "TRACK 01 AUDIO\nPREGAP 00:02:00\nINDEX 01 00:00:00\n",
                                                         [(1, 1, 0)], [(1, 0)], 1000),
        "data after audio, as an XA track": (A + "TRACK 01 AUDIO\nINDEX 01 00:00:00\nTRACK 02 MODE2/2352\nINDEX 01 00:10:05\n",
                                             [(1, 1, 0), (2, 0x41, 755)], [(1, 0), (1, 755)], 1000),
    }
    for what, (text, tracks, indexes, n) in good.items():
        (work / "c.cue").write_text(text)
        t, i, parts, got = di.layout(work / "c.cue")
        check(what, (t, i, got), (tracks, indexes, n))
        check(what + ": the parts' sectors", sum(p[2] for p in parts), n)
    bad = {"TRACK": T, "no INDEX 01": A + "TRACK 01 AUDIO\nINDEX 00 00:00:00\n", "mode": A + "TRACK 01 CDG\nINDEX 01 00:00:00\n",
           "after track": A + T + "TRACK 03 AUDIO\nINDEX 01 00:02:00\n", "don't end": 'FILE "odd.bin" BINARY\n' + T,
           "sectors before": A + "TRACK 01 AUDIO\nINDEX 01 00:02:00\n", "only BINARY": 'FILE "a.wav" WAVE\n' + T,
           "no tracks": "", "no sectors": A + T + "TRACK 02 AUDIO\nINDEX 01 00:00:00\n",
           "after its last index": A + T + "TRACK 02 AUDIO\nINDEX 01 00:20:00\n"}
    for word, text in bad.items():
        (work / "c.cue").write_text(text)
        try:
            di.layout(work / "c.cue")
            check(f"refused: {word}", "accepted", "refused")
        except SystemExit as e:
            check(f"refused: {word}", word in str(e.code))


def real(path):
    rnd = random.Random(7)
    with open(path, "rb") as f:
        h = f.read(512)
        n, last = struct.unpack_from("<I", h, 12)[0], h[10]
        starts = [struct.unpack_from("<I", h, 32 + 4 * i)[0] for i in range(last)] + [n]
        got = 0
        for a, b in zip(starts, starts[1:]):
            if not a >> 24 & 0x44:
                continue
            for _ in range(100):
                s = rnd.randrange(a & 0xFFFFFF, max((a & 0xFFFFFF) + 1, (b & 0xFFFFFF) - 150))
                f.seek(512 + 2560 * s)
                r = f.read(2352)
                if r[:12] == di.SYNC and r[15] == 1:
                    m, sec, fr = (int(f"{v:x}") for v in r[12:15])
                    check(f"{path.name}: sector {s}", di.mode1((m * 60 + sec) * 75 + fr, r[16:2064]) == r)
                    got += 1
    print(f"{path.name}: {got} real Mode 1 sectors")


def main():
    work = Path(sys.argv[1])
    work.mkdir(parents=True, exist_ok=True)
    images(work)
    cues(work)
    for p in sys.argv[2:]:
        real(Path(p))
    print(f"ss_disc_test: {checks} checks, {failures} failures")
    sys.exit(failures != 0)


if __name__ == "__main__":
    main()
