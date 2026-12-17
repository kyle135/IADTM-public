#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Host side of the ML505 PCIe endpoint (10ee:0007, subsystem 10ee:0505).

  ml505_host.py find                 lspci view of the board
  ml505_host.py rd BAR OFF [N]       read N words (default 1) at byte offset OFF
  ml505_host.py wr BAR OFF VALUE     write one word
  ml505_host.py mbox                 the CPU's mailbox (BAR0 0xC0) and mailbox 2 (0x180)
  ml505_host.py sram [WORDS]         write/read test in SRAM 0x0004_0000.. (BAR1)
  ml505_host.py ddr2peek OFF [N]     read DDR2 words (BAR2); the CPU's soak test owns it

BARs are mapped through /sys/bus/pci/devices/<bdf>/resourceN (needs access to those
files, e.g. root). BAR0 = peripherals (physical 0x1000_0000), BAR1 = SRAM
(0x0000_0000; its top 64 KB is the CPU's data and stack, so the test stays below it),
BAR2 = DDR2 (0x2000_0000). Memory decode must be enabled (COMMAND bit 1).
"""
import glob, mmap, os, random, struct, subprocess, sys

VID, DID, SUBSYS = 0x10EE, 0x0007, 0x0505

def find_dev():
    for d in glob.glob("/sys/bus/pci/devices/*"):
        try:
            v = int(open(d + "/vendor").read(), 16); p = int(open(d + "/device").read(), 16)
            sd = int(open(d + "/subsystem_device").read(), 16)
        except OSError:
            continue
        if v == VID and p == DID and sd == SUBSYS:
            return d
    sys.exit("ML505 endpoint (10ee:0007, subsystem 0505) not found")

class Bar:
    def __init__(self, dev, n):
        path = f"{dev}/resource{n}"
        self.size = os.path.getsize(path)
        self.fd = os.open(path, os.O_RDWR | os.O_SYNC)
        self.m = mmap.mmap(self.fd, self.size, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE)
    def rd(self, off):
        return struct.unpack_from("<I", self.m, off)[0]
    def wr(self, off, v):
        struct.pack_into("<I", self.m, off, v & 0xFFFFFFFF)

def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    cmd = sys.argv[1]
    if cmd == "find":
        out = subprocess.run(["lspci", "-vv", "-d", f"{VID:04x}:{DID:04x}"], capture_output=True, text=True)
        print(out.stdout or "not found\n" + out.stderr); return
    dev = find_dev(); print("device", os.path.basename(dev))
    if cmd == "rd":
        b = Bar(dev, int(sys.argv[2])); off = int(sys.argv[3], 0)
        for i in range(int(sys.argv[4], 0) if len(sys.argv) > 4 else 1):
            print(f"  0x{off + 4 * i:08X}: 0x{b.rd(off + 4 * i):08X}")
    elif cmd == "wr":
        b = Bar(dev, int(sys.argv[2])); off = int(sys.argv[3], 0); val = int(sys.argv[4], 0)
        b.wr(off, val); print(f"  0x{off:08X} <- 0x{val:08X}")
    elif cmd == "mbox":
        b = Bar(dev, 0)
        print("mailbox  ", " ".join(f"{b.rd(0xC0 + 4 * i):08X}" for i in range(16)))
        print("mailbox 2", " ".join(f"{b.rd(0x180 + 4 * i):08X}" for i in range(16)))
    elif cmd == "sram":
        n = int(sys.argv[2], 0) if len(sys.argv) > 2 else 4096
        b = Bar(dev, 1); base = 0x0004_0000
        rnd = random.Random(1); vals = [rnd.getrandbits(32) for _ in range(n)]
        for i, v in enumerate(vals): b.wr(base + 4 * i, v)
        bad = [(i, b.rd(base + 4 * i), v) for i, v in enumerate(vals) if b.rd(base + 4 * i) != v]
        print(f"SRAM test: {n} words at 0x{base:08X}, {len(bad)} errors")
        for i, got, want in bad[:8]: print(f"  word {i}: got 0x{got:08X} want 0x{want:08X}")
    elif cmd == "ddr2peek":
        b = Bar(dev, 2); off = int(sys.argv[2], 0)
        for i in range(int(sys.argv[3], 0) if len(sys.argv) > 3 else 4):
            print(f"  0x{off + 4 * i:08X}: 0x{b.rd(off + 4 * i):08X}")
    else:
        sys.exit(__doc__)

if __name__ == "__main__":
    main()
