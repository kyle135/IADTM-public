#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Build or read a 2 KB NVRAM image for the IP4 PROM (Version 4D1-3.0), for ip4sim.py --nvram.

The layout, from the PROM (doc/prom_analysis.md, "NVRAM"). The NVRAM holds one byte per
word at 0x1FBC_0000; the offsets here are byte indices (the PROM's table holds them as
address offsets, four times these).

    byte   size  what
    0      16    netaddr      default 192.0.2.1
    16     5     dbaud        9600
    21     5     rbaud        1200
    26     20    bootfile     dkip(0,0,8)sash
    46     1     bootmode     m; bit 7 is the PROM's one-time-SYSRESET flag
    47     1     console      g
    48     1     flags        bit 1: the contents are valid
    50     20    root         ips0d0s0
    70     10    keybd        df
    0x7FE  1     checksum     over bytes 0-0x7FD
    0x7FF        DS1215 clock (shared, not part of the NVRAM proper)

A string that fills its field has no terminating NUL.

    python3 mknvram.py nvram.bin --set bootmode=c --set 'bootfile=dksc(0,1,8)sash'
    python3 mknvram.py --show nvram.bin
"""
import argparse

FIELDS = [('netaddr', 0, 16, '192.0.2.1'), ('dbaud', 16, 5, '9600'), ('rbaud', 21, 5, '1200'),
          ('bootfile', 26, 20, 'dkip(0,0,8)sash'), ('bootmode', 46, 1, 'm'), ('console', 47, 1, 'g'),
          ('root', 50, 20, 'ips0d0s0'), ('keybd', 70, 10, 'df')]
FLAGS, FLAG_VALID = 48, 0x02
CHECKSUM, SIZE = 0x7FE, 0x800


def checksum(nv):
    """The PROM's (0xBFC1_0C9C): start at 0xA5; XOR each byte, then rotate left one bit."""
    c = 0xA5
    for b in nv[:CHECKSUM]:
        c ^= b
        c = ((c << 1) | (c >> 7)) & 0xFF
    return c


def build(values):
    nv = bytearray(SIZE)
    for name, off, size, default in FIELDS:
        v = values.get(name, default).encode()
        if len(v) > size:
            raise SystemExit('%s is at most %d characters' % (name, size))
        nv[off:off + size] = v.ljust(size, b'\0')
    nv[FLAGS] = FLAG_VALID
    nv[CHECKSUM] = checksum(nv)
    return nv


def show(nv):
    for name, off, size, _ in FIELDS:
        v = nv[off:off + size].split(b'\0')[0]
        print('%-8s = %s' % (name, v.decode('latin-1')))
    ok = nv[CHECKSUM] == checksum(nv)
    print('flags    = 0x%02X (%s)' % (nv[FLAGS], 'valid' if nv[FLAGS] & FLAG_VALID else 'not valid'))
    print('checksum = 0x%02X (%s)' % (nv[CHECKSUM], 'good' if ok else 'bad, expected 0x%02X' % checksum(nv)))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('image')
    ap.add_argument('--set', action='append', default=[], metavar='NAME=VALUE')
    ap.add_argument('--show', action='store_true', help='decode an existing image instead')
    a = ap.parse_args()
    if a.show:
        show(open(a.image, 'rb').read())
        return
    values = {}
    names = [f[0] for f in FIELDS]
    for s in a.set:
        k, v = s.split('=', 1)
        if k not in names:
            raise SystemExit('unknown variable %s (one of %s)' % (k, ', '.join(names)))
        values[k] = v
    with open(a.image, 'wb') as f:
        f.write(build(values))


if __name__ == '__main__':
    main()
