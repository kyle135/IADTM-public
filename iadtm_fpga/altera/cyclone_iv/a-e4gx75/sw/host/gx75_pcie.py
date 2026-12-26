#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Host-side tests of the bring-up image's PCIe BAR0 (gx75_bar0_regs).

    gx75_pcie.py info          link state, ID and status registers
    gx75_pcie.py test          scratch-RAM pattern test (4 KiB) plus register checks
    gx75_pcie.py rd <off>      read one 64-bit word
    gx75_pcie.py wr <off> <v>  write one 64-bit word

Uses /sys/bus/pci/devices/<BDF>/resource0 (the udev rule makes it user-owned)
and `sudo setpci` to enable memory decoding. Bus mastering stays off.
"""
import mmap, os, random, struct, subprocess, sys

BDF = os.environ.get('PCIE_BDF', '0000:04:00.0')
DEV = f'/sys/bus/pci/devices/{BDF}'
ID = 0x0002_0000_4758_3735
SCRATCH = 4096


def sysfs(name):
    try:
        return open(f'{DEV}/{name}').read().strip()
    except OSError:
        return '?'


def open_bar0():
    if not os.path.exists(DEV):
        sys.exit(f'{BDF} not present: run `make pcie-rescan` after loading an image with PCIe')
    ids = (sysfs('vendor'), sysfs('device'))
    if ids != ('0x1172', '0xe075'):
        sys.exit(f'{BDF} is {ids[0]}:{ids[1]}, not this design (0x1172:0xe075); after a host '
                 f'power cycle the card runs the image in its flash: `make program pcie-rescan`')
    subprocess.run(['sudo', '-n', 'setpci', '-s', BDF[5:], 'COMMAND=0002:0007'], check=True)
    fd = os.open(f'{DEV}/resource0', os.O_RDWR | os.O_SYNC)
    return mmap.mmap(fd, os.fstat(fd).st_size, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE)


def rd(m, off):
    return struct.unpack_from('<Q', m, off)[0]


def wr(m, off, v):
    # One 8-byte store. struct.pack_into is a memcpy, which this host's glibc does as
    # three stores: the card counted 3 BAR0 writes per call (2026-12-26), so a write
    # that acts (the mailbox doorbell, toggles) acted up to three times. off must be a
    # multiple of 8.
    memoryview(m).cast('Q')[off // 8] = v


def info(m):
    print(f"{BDF}: {sysfs('vendor')}:{sysfs('device')}  link {sysfs('current_link_speed')} "
          f"x{sysfs('current_link_width')}  BAR0 {len(m)} bytes")
    v = rd(m, 0x1000)
    print(f"  ID       {v:016x} {'OK' if v == ID else 'MISMATCH'}")
    c0 = rd(m, 0x1008); c1 = rd(m, 0x1008)
    print(f"  cycles   {c0} -> {c1}")
    t = rd(m, 0x1010)
    print(f"  test_out LTSSM 0x{t & 0x1f:02x} lanes 0b{(t >> 5) & 0xf:04b}")
    rw = rd(m, 0x1018)
    print(f"  writes {rw & 0xffffffff}  reads {rw >> 32}")
    print(f"  gp       {rd(m, 0x1020):016x}")


def test(m):
    errors = 0
    if rd(m, 0x1000) != ID:
        print('ID register wrong'); errors += 1
    rng = random.Random(0x6775)
    for name, gen in (('zeros', lambda i: 0), ('ones', lambda i: (1 << 64) - 1),
                      ('address', lambda i: ((i * 0x0101010101010101) ^ (i << 32)) & ((1 << 64) - 1)),
                      ('random', lambda i: rng.getrandbits(64))):
        data = [gen(i) for i in range(SCRATCH // 8)]
        for i, d in enumerate(data):
            wr(m, i * 8, d)
        bad = [(i, d, rd(m, i * 8)) for i, d in enumerate(data) if rd(m, i * 8) != d]
        print(f"  {name:8s} {'OK' if not bad else f'{len(bad)} bad words, first {bad[0]}'}")
        errors += len(bad)
    # byte enables: 32-bit and 8-bit writes into one word
    wr(m, 0, 0)
    struct.pack_into('<I', m, 4, 0xA5A5A5A5)
    m[1] = 0x3C
    v = rd(m, 0)
    ok = v == 0xA5A5A5A5_00003C00
    print(f"  byte enables {'OK' if ok else f'got {v:016x}'}")
    errors += not ok
    wr(m, 0x1020, 0x0123456789ABCDEF)
    ok = rd(m, 0x1020) == 0x0123456789ABCDEF
    print(f"  gp register {'OK' if ok else 'BAD'}")
    errors += not ok
    print('PASS' if errors == 0 else f'FAIL ({errors} errors)')
    return errors


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'info'
    m = open_bar0()
    if cmd == 'info':
        info(m)
    elif cmd == 'test':
        sys.exit(1 if test(m) else 0)
    elif cmd == 'rd':
        print(f'{rd(m, int(sys.argv[2], 0)):016x}')
    elif cmd == 'wr':
        wr(m, int(sys.argv[2], 0), int(sys.argv[3], 0))
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main()
