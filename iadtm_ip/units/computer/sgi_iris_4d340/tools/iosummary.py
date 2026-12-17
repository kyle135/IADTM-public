#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Summarize an ip7sim --io-log: per 64 KB region, in order of first access."""
import sys, collections
regions = collections.OrderedDict()
for line in open(sys.argv[1]):
    f = line.split()
    if len(f) < 4: continue
    icount, pc, kind, pa = int(f[0]), f[1], f[2], int(f[3], 16)
    key = pa & 0xFFFF0000
    r = regions.setdefault(key, dict(first=icount, pc=pc, n=collections.Counter(), addrs=set(), last=icount))
    r['n'][kind] += 1; r['addrs'].add(pa); r['last'] = icount
for key, r in regions.items():
    a = sorted(r['addrs'])
    print('%08X  first %9d pc %s  last %9d  %-28s %d addrs %08X-%08X' % (
        key, r['first'], r['pc'], r['last'], ' '.join('%s:%d' % kv for kv in sorted(r['n'].items())),
        len(a), a[0], a[-1]))
