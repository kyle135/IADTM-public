#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Vectors for hvl/ip4_mem_tb.sv from the reference model (ip4sim.py).

usage: mem_vectors.py --seed N --count N --out vectors.txt

Random CPU loads and stores (uncached, kseg1), CPU config changes (write bad parity,
check parity) and SCSI DMA bytes, applied to ip4sim.IP4 with 8 MB of RAM. Lines
(hexadecimal fields; addresses physical):
  W adr size data          a CPU store
  R adr size data          a CPU load and the value it must return
  E adr size bits erradr   a CPU load that takes a parity bus error; the parity register
                           bits it sets and the error address
  C bad rpar               CPU config bits 13 and 10
  DW adr data              a DMA byte to memory
  DR adr data              a DMA byte from memory and its value
Addresses avoid 0x7F_0000-0x7F_FFFF, which the bench's background DMA uses.
"""
import argparse, os, random, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ip4sim                                                     # noqa: E402

RAM = 8 << 20
BG_LO = 0x7F0000


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--count', type=int, default=20000)
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    rng = random.Random(a.seed)
    m = ip4sim.IP4(bytes(0x40000), ram_mb=8)
    hot = [0, 4, BG_LO - 4, BG_LO - 8] + [rng.randrange(0, BG_LO, 4) for _ in range(44)]
    out = open(a.out, 'w')

    def addr(size):
        r = rng.random()
        if r < 0.75:
            w = rng.choice(hot)
        elif r < 0.93:
            w = rng.randrange(0, BG_LO, 4)
        else:
            w = rng.choice([RAM, RAM + 4, rng.randrange(RAM, 0x10000000, 4)])  # past RAM
        return w + rng.randrange(0, 4, size)

    def cfg(bad, rpar):
        m.cpucfg = (m.cpucfg & ~(m.CPUCFG_BAD | m.CPUCFG_RPAR)) | \
            (m.CPUCFG_BAD if bad else 0) | (m.CPUCFG_RPAR if rpar else 0)
        out.write('C %x %x\n' % (bad, rpar))

    cfg(0, 0)
    for _ in range(a.count):
        r = rng.random()
        size = rng.choice([1, 2, 4, 4])
        if r < 0.40:
            pa = addr(size)
            v = rng.getrandbits(8 * size)
            m.store(0xA0000000 | pa, size, v)
            out.write('W %x %x %x\n' % (pa, size, v))
        elif r < 0.82:
            pa = addr(size)
            m.parerr = 0
            try:
                v = m.load(0xA0000000 | pa, size)
                out.write('R %x %x %x\n' % (pa, size, v))
            except ip4sim.BusError:
                out.write('E %x %x %x %x\n' % (pa, size, m.parerr, m.erradr))
        elif r < 0.88:
            cfg(int(rng.random() < 0.35), int(rng.random() < 0.65))
        else:
            pa = addr(1)
            m.dma_hi[0] = pa >> 12
            m.dma_page = 0
            if rng.random() < 0.5:
                d = rng.getrandbits(8)
                m.dma_lo = 0x8000 | (pa & 0xFFF)
                m.scsi_dma(True, bytes([d]))
                out.write('DW %x %x\n' % (pa, d))
            else:
                m.dma_lo = pa & 0xFFF
                d = m.scsi_dma(False, count=1)[0]
                out.write('DR %x %x\n' % (pa, d))
    out.close()


if __name__ == '__main__':
    main()
