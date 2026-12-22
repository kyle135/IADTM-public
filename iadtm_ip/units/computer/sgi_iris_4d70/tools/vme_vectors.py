#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Vectors for hvl/ip4_vme_tb.sv from the reference model (ip4sim.py).

usage: vme_vectors.py --seed N --count N --out vectors.txt

Random CPU accesses to VME space, with the VME slave enable (CPU config bit 11) going on and
off, run on ip4sim.IP4. The same RAM words are used through all three windows. Lines
(hexadecimal fields):
  C sla            the VME slave enable
  W pa size data   a write (size 3: the three bytes a SWL or SWR writes)
  R pa size data   a read, and the value it must return
  B pa size data   a write to the mailbox, which must raise o_mail once
  X pa size 0      a read that must end in a bus error
  E pa size data   a write that must end normally and raise o_err once, with its address
  F adr data       at the end: a RAM word and its value
"""
import argparse, os, random, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ip4sim                                                     # noqa: E402

RAM = 8 << 20
BG_LO = RAM - 0x1000                    # the bench's own SCSI DMA uses RAM from here up
WINDOWS = (0x1C000000, 0x1E000000, 0x20000000)
EDGES = [  # words at the edges of the windows and of VME space
    0x10000000, 0x1BFFFFFC, 0x1C800000, 0x1CFFFFFC, 0x1D000000, 0x1D003004, 0x1D100000,
    0x1D100FFC, 0x1D101400, 0x1DF00000, 0x1DFFFFFC, 0x1E800000, 0x1EDC1000, 0x1EFFFFFC,
    0x20800000, 0x21000000, 0x28000000, 0x2C000000, 0x2FFFFFFC]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--count', type=int, default=20000)
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    rng = random.Random(a.seed)
    m = ip4sim.IP4(bytes(0x40000), ram_mb=8)
    hot = [0, 4, BG_LO - 4] + [rng.randrange(0, BG_LO, 4) for _ in range(29)]
    used = set()
    out = open(a.out, 'w')

    def put(pa, size, v):
        if size == 3:
            for k in range(3):
                m.io_write(pa + k, 1, v >> (8 * (2 - k)) & 0xFF)
        else:
            m.io_write(pa, size, v)

    for n in range(a.count):
        if n == 0 or rng.random() < 0.02:
            sla = int(n != 0 and rng.random() < 0.8)
            m.cpucfg = (m.CPUCFG_SLA if sla else 0) | m.CPUCFG_MAIL
            out.write('C %x\n' % sla)
        write = rng.random() < 0.5
        size = rng.choice([1, 2, 4, 4, 3] if write else [1, 2, 4, 4])
        off = rng.randrange(0, 2) if size == 3 else rng.randrange(0, 4, size)
        r = rng.random()
        ram = r < 0.80
        if ram:
            w = rng.choice(hot) if rng.random() < 0.8 else rng.randrange(0, BG_LO, 4)
            pa = rng.choice(WINDOWS) + w + off
        elif r < 0.88:
            pa = 0x1D101000 + rng.choice([0, 0x3FC, rng.randrange(0, 0x400, 4)]) + off
        elif r < 0.96:
            pa = rng.choice(EDGES) + off
        else:
            pa = rng.choice([rng.randrange(0x10000000, 0x1C000000, 4),
                             rng.randrange(0x20000000 + RAM, 0x30000000, 4)]) + off
        try:
            if write:
                v = rng.getrandbits(8 * size)
                m.lio_set(6, True)
                m.hw_ip &= ~0x8000
                put(pa, size, v)
                if ram:
                    used.add(w)
                k = 'E' if m.hw_ip & 0x8000 else 'W' if m.lio_isr >> 6 & 1 else 'B'
                assert k != 'E' or m.erradr == pa & ~3
                out.write('%s %x %x %x\n' % (k, pa, size, v))
            else:
                out.write('R %x %x %x\n' % (pa, size, m.io_read(pa, size)))
        except ip4sim.BusError:
            out.write('X %x %x 0\n' % (pa, size))
    for w in sorted(used):
        out.write('F %x %s\n' % (w, m.ram[w:w + 4].hex()))
    out.close()


if __name__ == '__main__':
    main()
