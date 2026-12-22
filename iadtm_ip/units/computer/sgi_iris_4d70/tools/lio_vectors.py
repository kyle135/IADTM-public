#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Vectors for hvl/ip4_lio_tb.sv from the reference model (ip4sim.py).

usage: lio_vectors.py --seed N --count N --out vectors.txt --params params.svh

Random accesses to the local I/O registers and random interrupt-source events, applied to
ip4sim.IP4; every read's value, the CPU config and the CPU interrupt lines are written out
for the bench to check on ip4_lio. Lines (hexadecimal fields):
  W off size data            a write at window offset off (from 0x1F80_0000)
  R off size data            a read, and the value it must return
  D duart_n scsi acfail_n    interrupt source levels
  T timer                    a rising edge of 8254 OUT0 (0) or OUT1 (1)
  M                          a VME mailbox write
  P bits adr                 a parity error found by a read
  S                          the board reset that SIN starts (after a W that sets it)
  C hw cpucfg                after the step above: o_hw_irq and o_cpucfg
CPU interrupt 5 from i_err is not in these vectors: the model raises it for a VME write
that nothing answers, outside this block. The bench drives it separately.
"""
import argparse, os, random, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ip4sim                                                     # noqa: E402

BASE = 0x1F800000
REGS = [  # offset, sizes allowed (as offset within the word -> size)
    (0x000000, [(1, 1), (0, 2), (0, 4)]),       # SYSTEM ID
    (0x040000, [(3, 1), (2, 2), (0, 4)]),       # VME ISR
    (0x040008, [(3, 1), (2, 2), (0, 4)]),       # VME IMR
    (0x080000, [(2, 2), (0, 4), (2, 1), (3, 1)]),  # CPU config
    (0x180000, [(3, 1), (0, 4)]),               # local I/O status
    (0x1A0000, [(2, 2), (0, 4)]),               # switches
    (0x200000, [(0, 4), (0, 1)]),               # ack timer 1
    (0x220000, [(0, 4), (0, 1)]),               # ack timer 0
    (0x240000, [(0, 4), (0, 2)]),               # error address
    (0x280000, [(0, 4)]),                       # SCSI reset release
    (0x280004, [(0, 4), (0, 1)]),               # SCSI master reset
    (0x2A0000, [(0, 4), (0, 1), (1, 1), (2, 1), (3, 1)]),  # clear parity
    (0x2A0004, [(1, 1), (0, 4)]),               # parity register
    (0x0C0000, [(0, 4), (1, 1)]),               # unmapped
] + [(0x2E0000 + 4 * k, [(0, 4), (1, 1), (2, 2), (3, 1)]) for k in range(8)]  # ID PROM
READ_ONLY = {0x180000, 0x1A0000, 0x200000, 0x220000, 0x240000, 0x280000, 0x280004, 0x2A0004} | \
            {0x2E0000 + 4 * k for k in range(8)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--count', type=int, default=20000)
    ap.add_argument('--out', required=True)
    ap.add_argument('--params', required=True)
    a = ap.parse_args()
    rng = random.Random(a.seed)
    m = ip4sim.IP4(bytes(0x40000))
    m.idprom = bytes(rng.getrandbits(8) for _ in range(32))
    m.sysid_prom = bytes(rng.getrandbits(8) for _ in range(32))
    m.sysid = rng.choice([0, 2])
    m.switches = rng.getrandbits(16)
    sysid_bits = int.from_bytes(m.sysid_prom, 'little')
    with open(a.params, 'w') as f:
        f.write("localparam logic [255:0] TB_SYSID_PROM = 256'h%064x;\n" % sysid_bits)
        f.write("localparam logic [255:0] TB_ID_PROM = 256'h%s;\n" % m.idprom.hex())
        f.write("localparam logic TB_NO_FPU = 1'b%d;\n" % (m.sysid >> 1))
        f.write("localparam logic [15:0] TB_SWITCHES = 16'h%04x;\n" % m.switches)
    duart, scsi, acfail = 7, 1, 1                 # the model starts with the SCSI reset interrupt
    out = open(a.out, 'w')

    def check():
        hw = (m.hw_ip >> 10) & 0x3F & 0b110100
        hw |= 0b10 if m.lio_isr != 0xFF else 0
        out.write('C %x %x\n' % (hw, m.cpucfg))

    for _ in range(a.count):
        roll = rng.random()
        if roll < 0.70:
            off, sizes = rng.choice(REGS)
            o, size = rng.choice(sizes)
            pa = BASE + off + o
            if rng.random() < 0.4 and off not in READ_ONLY:
                v = rng.getrandbits(8 * size)
                if off == 0x080000 and rng.random() < 0.95:          # SIN (bit 9) rarely
                    v &= ~0x02 if (size, o) == (1, 2) else ~0x0200
                m.io_write(pa, size, v)
                out.write('W %x %x %x\n' % (off + o, size, v))
                if m.reset_pending:
                    m.soft_reset()
                    out.write('S\n')
            else:
                v = m.io_read(pa, size)
                out.write('R %x %x %x\n' % (off + o, size, v))
                if off == 0x280004:                     # the reset interrupts: the chip's line
                    scsi = int(not m.lio_isr >> 4 & 1)
                    out.write('D %x %x %x\n' % (duart, scsi, acfail))
        elif roll < 0.80:
            duart = rng.getrandbits(3) | (7 if rng.random() < 0.5 else 0)
            scsi = int(rng.random() < 0.3)
            acfail = int(rng.random() > 0.1)
            for b in range(3):
                m.lio_set(b, bool(duart >> b & 1))
            m.scsi_irq(bool(scsi))
            m.lio_set(7, bool(acfail))
            out.write('D %x %x %x\n' % (duart, scsi, acfail))
        elif roll < 0.88:
            t = rng.randrange(2)
            m.hw_ip |= (0x1000, 0x4000)[t]
            out.write('T %x\n' % t)
        elif roll < 0.94:
            try:
                m.io_write(0x1D101000, 4, 0)
            except ip4sim.BusError:
                pass                                    # no slave access: a bus error, outside ip4_lio
            out.write('M\n')
        else:
            bits = rng.getrandbits(8)
            adr = rng.getrandbits(30) << 2
            m.parerr |= bits
            m.erradr = adr
            out.write('P %x %x\n' % (bits, adr))
        check()
    out.close()


if __name__ == '__main__':
    main()
