#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Vectors for hvl/ip4_scsi_tb.sv from the reference model (ip4sim.py, scsi.py).

usage: scsi_vectors.py --seed N --count N --dir DIR

Writes to DIR: vectors.txt, ip4_scsi_params.svh (targets present, CD-ROMs, sizes) and the
disk images before (disk_N.hex) and after (disk_N_final.hex), one byte a line. A driver's
use of the WD33C93 and the board's SCSI DMA registers, applied to ip4sim.IP4 with
ScsiDisk targets: register reads and writes, commands (Select-and-Transfer with random
CDBs, counts, LUNs, CDB sizes and DMA or polled data; the others), polled transfers
carried through, and master resets. Lines (hexadecimal fields):
  P adr word        RAM preload (before the first step)
  W pa size v irq   a write, and the interrupt line after it
  R pa size v irq   a read, its value and the interrupt line after it
  X irq             a SCSI master reset (a read of 0x1FA8_0004)
  M adr word        at the end: a RAM word
Not covered, as drivers do not do it: commands or Data writes while a polled transfer is
in progress (the model keeps state across them that the RTL does not).
"""
import argparse, os, random, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ip4sim, scsi                                               # noqa: E402

WD_A, WD_D = 0x1FB00001, 0x1FB00101
DMA_LO, DMA_HI = 0x1F900002, 0x1F920002
RAM = 8 << 20


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--count', type=int, default=1500)
    ap.add_argument('--dir', required=True)
    a = ap.parse_args()
    rng = random.Random(a.seed)
    os.makedirs(a.dir, exist_ok=True)
    m = ip4sim.IP4(bytes(0x40000), ram_mb=8)
    out = open(os.path.join(a.dir, 'vectors.txt'), 'w')

    # Targets
    ids = sorted(rng.sample(range(8), rng.randrange(1, 4)))
    cd = rng.choice(ids + [None])
    blocks = {}
    for i in ids:
        n = rng.randrange(48, 160)
        blocks[i] = n
        img = bytes(rng.getrandbits(8) for _ in range(n * 512))
        path = os.path.join(a.dir, 'disk_%d.img' % i)
        open(path, 'wb').write(img)
        with open(os.path.join(a.dir, 'disk_%d.hex' % i), 'w') as f:
            f.write('\n'.join('%02x' % b for b in img) + '\n')
        if i == cd:
            m.scsi.targets[i] = scsi.ScsiDisk(path, product='IP4 CDROM IMAGE', writable=False, cdrom=True)
        else:
            m.scsi.targets[i] = scsi.ScsiDisk(path)
    with open(os.path.join(a.dir, 'ip4_scsi_params.svh'), 'w') as f:
        f.write("localparam logic [7:0] TB_PRESENT = 8'h%02x;\n" % sum(1 << i for i in ids))
        f.write("localparam logic [7:0] TB_CDROM = 8'h%02x;\n" % (0 if cd is None else 1 << cd))
        f.write("localparam int TB_BLOCKS [8] = '{%s};\n" % ', '.join(str(blocks.get(i, 0)) for i in range(8)))

    # RAM: a pool of pages with data for DMA out
    pool = rng.sample(range(0, RAM >> 12), 24)
    touched = set(pool)
    for p in pool:
        for w in range(1024):
            v = rng.getrandbits(32)
            m.ram[(p << 12) + 4 * w:(p << 12) + 4 * w + 4] = v.to_bytes(4, 'big')
            out.write('P %x %x\n' % ((p << 12) + 4 * w, v))

    def irq():
        return 0 if (m.lio_isr >> 4) & 1 else 1

    def rd(pa, size=1):
        v = m.io_read(pa, size)
        out.write('R %x %x %x %x\n' % (pa, size, v, irq()))
        return v

    def wr(pa, size, v):
        m.io_write(pa, size, v)
        out.write('W %x %x %x %x\n' % (pa, size, v, irq()))

    def wd_addr(r):
        k = rng.random()
        if k < 0.8:
            wr(WD_A, 1, r)
        elif k < 0.9:
            wr(WD_A - 1, 4, (rng.getrandbits(8) << 24) | (r << 16) | rng.getrandbits(16))
        else:
            wr(WD_A - 1, 2, (rng.getrandbits(8) << 8) | r)

    def wd_data_wr(v):
        if rng.random() < 0.9:
            wr(WD_D, 1, v)
        else:
            wr(WD_D - 1, 4, (rng.getrandbits(8) << 24) | (v << 16) | rng.getrandbits(16))

    def wd_data_rd():
        k = rng.random()
        if k < 0.85:
            return rd(WD_D, 1)
        if k < 0.95:
            return (rd(WD_D - 1, 4) >> 16) & 0xFF
        return rd(WD_D - 1, 2) & 0xFF

    def setreg(r, v):
        if r == 0x00 and m.scsi.regs[0x00] & 0x08 and 0 < (v & 0x0F) < 9:
            v &= 0xF0                   # with EAF on, a CDB size under 9 would cut the model's CDB
        if r == 0x00 and (v & 0x0F) == 8:
            v |= 1                      # EAF with an 8-byte CDB, once a Reset copies it in
        wd_addr(r)
        wd_data_wr(v)

    def getreg(r):
        wd_addr(r)
        return wd_data_rd()

    def aux():
        return rd(WD_A, 1) if rng.random() < 0.9 else (rd(WD_A - 1, 4) >> 16) & 0xFF

    def dma_setup(to_mem):
        lo = (0x8000 if to_mem else 0) | rng.choice([0, rng.randrange(0x1000), 0xFF0 + rng.randrange(16)])
        if rng.random() < 0.8:
            wr(DMA_LO, 2, lo)
        else:
            wr(DMA_LO - 2, 4, lo)
        for i in range(rng.randrange(2, 5)):
            r = rng.random()
            if r < 0.6:
                pg = rng.choice(pool)
            elif r < 0.95:
                pg = rng.randrange(0, RAM >> 12)
            else:
                pg = rng.randrange(RAM >> 12, 0x10000)          # past RAM
            if to_mem and pg < RAM >> 12:
                touched.add(pg)
            wr(DMA_HI + 4 * i, 2, pg)
        if rng.random() < 0.3:
            rd(DMA_LO, 2)

    def cdb_for(t_id, dma):
        n_blk = blocks.get(t_id, 64)
        big = 6 if dma else 1
        k = rng.random()
        if k < 0.08:
            return [0x00, 0, 0, 0, 0, 0]
        if k < 0.16:
            return [0x03, 0, 0, 0, rng.choice([0, 4, 18, rng.randrange(0, 30)]), 0]
        if k < 0.26:
            return [0x12, 0, 0, 0, rng.choice([5, 36, rng.randrange(0, 50)]), 0]
        if k < 0.32:
            return [0x1A, 0, 0, 0, rng.choice([12, rng.randrange(0, 20)]), 0]
        if k < 0.38:
            return [0x25] + [0] * 9
        if k < 0.58:                                            # READ
            n = rng.randrange(1, big + 1)
            lba = rng.randrange(0, n_blk + 2)
            if rng.random() < 0.85:
                lba = rng.randrange(0, max(1, n_blk - n))
            if rng.random() < 0.5:
                return [0x08, ((lba >> 16) & 0x1F) | (rng.getrandbits(3) << 5), (lba >> 8) & 0xFF, lba & 0xFF, n & 0xFF, 0]
            if rng.random() < 0.1:
                n = 0
            return [0x28, 0, (lba >> 24) & 0xFF, (lba >> 16) & 0xFF, (lba >> 8) & 0xFF, lba & 0xFF, 0, n >> 8, n & 0xFF, 0]
        if k < 0.76:                                            # WRITE, inside the disk
            n = rng.randrange(1, big + 1)
            lba = rng.randrange(0, n_blk - n)
            if rng.random() < 0.5:
                return [0x0A, (lba >> 16) & 0x1F, (lba >> 8) & 0xFF, lba & 0xFF, n, 0]
            return [0x2A, 0, (lba >> 24) & 0xFF, (lba >> 16) & 0xFF, (lba >> 8) & 0xFF, lba & 0xFF, 0, 0, n, 0]
        if k < 0.82:
            if rng.random() < 0.5:
                return [0x15, 0, 0, 0, rng.randrange(0, 24), 0]
            return [0x55, 0, 0, 0, 0, 0, 0, 0, rng.randrange(0, 24), 0]
        if k < 0.9:
            return [rng.choice([0x1B, 0x1D, 0x16, 0x17, 0x1E, 0x2B, 0x35, 0x04])] + [0] * 9
        op = rng.choice([0x01, 0x07, 0x0B, 0x5A, 0x7F, 0xA8, 0xC0, 0x3C])
        return [op] + [rng.getrandbits(8) for _ in range(11)]

    def data_len(cdb):
        """Bytes the target would move, for choosing the count."""
        op = cdb[0]
        if op in (0x08, 0x0A):
            return (cdb[4] or 256) * 512
        if op in (0x28, 0x2A):
            return ((cdb[7] << 8) | cdb[8]) * 512
        return {0x03: 18, 0x12: 36, 0x1A: 12, 0x25: 8, 0x15: cdb[4]}.get(op, 0)

    def select_transfer():
        t_id = rng.choice(ids) if rng.random() < 0.9 else rng.randrange(8)
        dma = rng.random() < 0.55
        cdb = cdb_for(t_id, dma)
        setreg(0x15, (t_id | (rng.getrandbits(5) << 3)) if rng.random() < 0.2 else t_id)
        k = rng.random()
        if k < 0.6:
            tl = 0x80
        elif k < 0.8:
            tl = 0x00
        elif k < 0.9:
            tl = 0x80 | rng.randrange(1, 8)
        else:
            tl = rng.getrandbits(7)
        setreg(0x0F, tl)
        wd_addr(0x03)                                           # the CDB, auto-increment
        for b in cdb[:12] + [rng.getrandbits(8) for _ in range(12 - len(cdb[:12]))]:
            wd_data_wr(b)
        n = data_len(cdb)
        k = rng.random()
        if k < 0.25:
            cnt = 0
        elif k < 0.65:
            cnt = n
        elif k < 0.85:
            cnt = rng.randrange(0, n + 1)
        else:
            cnt = n + rng.randrange(1, 600)
        if not dma and cnt == 0 and n > 1024:
            cnt = rng.randrange(1, 700)                         # keep polled transfers short
        if not dma and cnt > 1100:
            cnt = rng.randrange(1, 1100)
        wd_addr(0x12)
        for b in ((cnt >> 16) & 0xFF, (cnt >> 8) & 0xFF, cnt & 0xFF):
            wd_data_wr(b)
        setreg(0x01, (rng.choice([0x80, 0x40, 0x20]) if dma else 0) | rng.getrandbits(3))
        if dma:
            dma_setup(cdb[0] not in (0x0A, 0x2A, 0x15, 0x55))
        cmd = rng.choice([0x08, 0x09]) | (0x80 if rng.random() < 0.05 else 0)
        setreg(0x18, cmd)
        # A polled transfer, carried through
        steps = 0
        while m.scsi.pending is not None:
            steps += 1
            if rng.random() < 0.05:
                aux()
            if rng.random() < 0.02:
                getreg(rng.choice([0x0F, 0x10, 0x12, 0x14, 0x16]))
            if m.scsi.addr != 0x19:
                wd_addr(0x19)
            if m.scsi.pending[0] == 'in':
                wd_data_rd()
            elif rng.random() < (0.5 if m.scsi.pending[1] == 0 else 0.03):
                wd_data_rd()                                    # a read ends a transfer of 0 bytes
            else:
                wd_data_wr(rng.getrandbits(8))
            assert steps < 5000
        aux()
        if rng.random() < 0.8:
            getreg(0x17)
        if rng.random() < 0.6:
            wd_addr(0x0F)
            for _ in range(rng.randrange(1, 9)):
                wd_data_rd()

    for _ in range(a.count):
        k = rng.random()
        q = len(m.scsi.irq_queue)
        if k < 0.45 and q < 3:
            select_transfer()
        elif k < 0.55 and q < 3:
            cc = rng.choice([0x00, 0x00, 0x01, 0x02, 0x03, 0x04, 0x06, 0x07, 0x0F, 0x20, 0x05, 0x11, 0x7E])
            if cc == 0x00 and rng.random() < 0.5:
                setreg(0x00, rng.choice([rng.getrandbits(8) & 0xF7, 0x08 | rng.randrange(9, 16), rng.randrange(0, 8)]))
            if cc in (0x06, 0x07):
                setreg(0x15, rng.randrange(8))
            setreg(0x18, cc | (0x80 if rng.random() < 0.1 else 0))
        elif k < 0.75:                                          # register writes and reads
            for _ in range(rng.randrange(1, 4)):
                r = rng.choice([x for x in range(0x20) if x not in (0x18, 0x19)])
                if rng.random() < 0.5:
                    setreg(r, rng.getrandbits(8))
                else:
                    getreg(r if rng.random() < 0.85 else 0x18)
            if rng.random() < 0.3:
                wd_addr(rng.randrange(0x20) if rng.random() < 0.7 else rng.choice([0x10, 0x16, 0x17]))
                for _ in range(rng.randrange(1, 6)):
                    if m.scsi.addr == 0x19:
                        break
                    wd_data_rd()                                # stays on Command: no increment
        elif k < 0.85:
            aux()
            getreg(0x17)
        elif k < 0.95:                                          # DMA registers
            i = rng.randrange(16)
            if rng.random() < 0.5:
                if rng.random() < 0.7:
                    wr(DMA_HI + 4 * i, 2, rng.getrandbits(16))
                else:
                    wr(DMA_HI + 4 * i - 2, 4, rng.getrandbits(32))
            else:
                if rng.random() < 0.5:
                    rd(DMA_HI + 4 * i - 2, 4)
                else:
                    rd(DMA_HI + 4 * i - 2 + rng.randrange(4), 1)
            if rng.random() < 0.3:
                rd(DMA_LO + rng.choice([0, 1]), 1)
        elif k < 0.97:
            m.io_read(0x1FA80004, 4)
            out.write('X %x\n' % irq())
        else:
            if rng.random() < 0.5:
                rd(WD_A - 1 + rng.choice([0, 2, 3]), 1)        # other lanes: 0, no effect
            else:
                wr(WD_D - 1 + rng.choice([0, 2, 3]), 1, rng.getrandbits(8))

    for p in sorted(touched):
        for w in range(1024):
            o = (p << 12) + 4 * w
            out.write('M %x %x\n' % (o, int.from_bytes(m.ram[o:o + 4], 'big')))
    out.close()
    for i in ids:
        m.scsi.targets[i].f.close()
        img = open(os.path.join(a.dir, 'disk_%d.img' % i), 'rb').read()
        with open(os.path.join(a.dir, 'disk_%d_final.hex' % i), 'w') as f:
            f.write('\n'.join('%02x' % b for b in img) + '\n')


if __name__ == '__main__':
    main()
