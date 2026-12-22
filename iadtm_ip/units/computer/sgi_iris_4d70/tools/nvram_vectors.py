#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Vectors for hvl/ip4_nvram_tb.sv from the reference model (ip4sim.py).

usage: nvram_vectors.py --seed N --count N --out vectors.txt --params params.svh --image nvram.hex

NVRAM byte reads and writes, and DS1215 sessions: the recognition pattern (sometimes
broken), then 64 reads, 64 writes of a time, or a mix; and time moving on in whole
seconds. Applied to ip4sim.IP4 with its clock's host time held, so the model's time moves
only when the vectors say. Lines (hexadecimal fields):
  W n data        write NVRAM byte n (lane 0)
  R n data        read NVRAM byte n; the byte it must return
  K s             s seconds pass
The model's clock reads hundredths as 0, so time moves in whole seconds and a written time
starts on a whole second. Written times are valid dates 1970-2069 (the model does not
take an invalid one; the RTL would).
"""
import argparse, calendar, os, random, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ip4sim                                                     # noqa: E402

BASE = 0x1FBC0000
PATTERN = [(b >> i) & 1 for b in (0xC5, 0x3A, 0xA3, 0x5C) * 2 for i in range(8)]


def bcd(v):
    return ((v // 10) << 4) | (v % 10)


def random_time(rng):
    """A valid time, often just before the end of a minute, day, month or year."""
    y = rng.choice([1999, 2069, 1996, rng.randrange(1970, 2070), rng.randrange(1970, 2070)])
    mo = rng.choice([2, 2, 4, 6, 9, 11, 12, 12, rng.randrange(1, 13)])
    last = calendar.monthrange(y, mo)[1]
    d = rng.choice([last, last, 1, rng.randrange(1, last + 1)])
    near = rng.random() < 0.6
    h = 23 if near else rng.randrange(24)
    mi = 59 if near else rng.randrange(60)
    s = rng.randrange(50, 60) if near else rng.randrange(60)
    return calendar.timegm((y, mo, d, h, mi, s, 0, 0, 0))


def regs_of(when, rng):
    import time
    t = time.gmtime(when)
    return [rng.getrandbits(8), bcd(t.tm_sec), bcd(t.tm_min), bcd(t.tm_hour), rng.randrange(1, 8),
            bcd(t.tm_mday), bcd(t.tm_mon), bcd(t.tm_year % 100)]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--count', type=int, default=4000)
    ap.add_argument('--out', required=True)
    ap.add_argument('--params', required=True)
    ap.add_argument('--image', required=True)
    a = ap.parse_args()
    rng = random.Random(a.seed)
    image = bytes(rng.getrandbits(8) for _ in range(0x800))
    m = ip4sim.IP4(bytes(0x40000), nvram=image)
    m.rtc.now = 1_000_000_000.0                               # host time, held still
    start = random_time(rng)
    m.rtc.set_time(start)
    import time
    t = time.gmtime(start)
    init = (bcd(t.tm_year % 100), bcd(t.tm_mon), bcd(t.tm_mday), bcd(t.tm_hour), bcd(t.tm_min),
            bcd(t.tm_sec), (t.tm_wday + 1) % 7 + 1)
    with open(a.params, 'w') as f:
        f.write("localparam logic [55:0] TB_INIT_TIME = 56'h%s;\n" % ''.join('%02x' % v for v in init))
    with open(a.image, 'w') as f:
        f.write('\n'.join('%02x' % b for b in image) + '\n')
    out = open(a.out, 'w')

    def wr(n, v):
        m.io_write(BASE + 4 * n, 1, v)
        out.write('W %x %x\n' % (n, v))

    def rd(n):
        out.write('R %x %x\n' % (n, m.io_read(BASE + 4 * n, 1)))

    for _ in range(a.count):
        roll = rng.random()
        if roll < 0.45:                                       # NVRAM traffic
            n = rng.choice([0x7FF, 0x7FE, 0, rng.randrange(0x800)])
            if rng.random() < 0.5:
                wr(n, rng.getrandbits(8))
            else:
                rd(n)
        elif roll < 0.55:                                     # time passes
            s = rng.choice([1, 1, 2, 5, 10, 59, 61, rng.randrange(1, 4000)])
            m.rtc.now += s
            out.write('K %x\n' % s)
        else:                                                 # a clock session
            broken = rng.random() < 0.15
            k = rng.randrange(64) if broken else -1
            for i in range(64):
                b = PATTERN[i] ^ (1 if i == k else 0)
                wr(0x7FF, b | (rng.getrandbits(7) << 1))
                if i == k and rng.random() < 0.5:
                    rd(0x7FF)                                 # a read starts the match again
            kind = rng.choice(['read', 'write', 'write', 'mix'])
            regs = regs_of(random_time(rng), rng)
            bits = [(regs[i >> 3] >> (i & 7)) & 1 for i in range(64)]
            for i in range(64):
                if kind == 'read' or (kind == 'mix' and rng.random() < 0.5):
                    rd(0x7FF)
                else:
                    wr(0x7FF, bits[i] | (rng.getrandbits(7) << 1))
            if rng.random() < 0.7:                            # read it back at once
                for i in range(64):
                    wr(0x7FF, PATTERN[i])
                for i in range(64):
                    rd(0x7FF)
    out.close()


if __name__ == '__main__':
    main()
