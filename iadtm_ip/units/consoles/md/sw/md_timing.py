#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Print sw/md_timing.s's counts from battery RAM images: md's (64 KiB, md_cart's layout)
and MAME's nvram file. usage: md_timing.py <md save> <mame nvram>"""
import sys

LOADS = ['nothing but the loop', '64 bytes of ROM read', '64 bytes of work RAM copied', 'MULU, DIVU, LSL',
         '16 reads of the VDP status', '64 bytes to VRAM by the port', '512-byte DMA from work RAM',
         '512-byte DMA from ROM', '7 KiB DMA each V-interrupt', '256-byte VRAM fill',
         'ROM read, Z80 idle', 'ROM read, Z80 reading ROM', 'loop, Z80 reading ROM', 'Z80 bus request']


def counts(path):
    d = open(path, 'rb').read()
    n = 4 * len(LOADS)
    for b in (d[1::2], d[0::2], d):             # The odd bytes, whichever way round
        if b[n:n + 4] == b'DONE':
            return [int.from_bytes(b[i:i + 4], 'big') for i in range(0, n, 4)]
    sys.exit('%s: the run did not finish' % path)


md, mame = counts(sys.argv[1]), counts(sys.argv[2])
print('%-32s %9s %9s %8s' % ('passes in 4 frames', 'md', 'MAME', 'md/MAME'))
for name, a, b in zip(LOADS, md, mame):
    print('%-32s %9d %9d %8.3f' % (name, a, b, a / b))
