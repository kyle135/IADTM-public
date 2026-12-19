#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Read the ML505 JTAG USER1 debug register (1760 bits): mailbox, mailbox 2, PCIe status, endpoint diagnostics."""
import os, re, subprocess, sys
BOARD = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))  # this checkout's ml505_xc5vlx50t
OPENOCD = "/NAS/tools/oss-cad-suite/bin/openocd"
W = 1760
out = subprocess.run([OPENOCD, "-f", "ml505_openocd.cfg", "-c",
                      f'init; irscan xc5v.tap 0x3C2; puts "DBG [drscan xc5v.tap {W} 0]"; shutdown'],
                     cwd=BOARD, capture_output=True, text=True, timeout=60)
m = re.search(r"DBG ([0-9a-fA-F]+)", out.stdout + out.stderr)
if not m: sys.exit("no scan result:\n" + out.stdout + out.stderr)
v = int(m.group(1), 16)
w = lambda lsb, i: (v >> (lsb + 32 * i)) & 0xFFFFFFFF
print("mailbox  ", " ".join(f"{w(512, i):08X}" for i in range(16)))
print("mailbox 2", " ".join(f"{w(1024, i):08X}" for i in range(16)))
p = v >> 1536; f = lambda lo, n: (p >> lo) & ((1 << n) - 1)
print(f"PCIe: signature 0x{f(120,8):02X}  link up {f(0,1)}  trn out of reset {f(1,1)}  "
      f"link state_n {f(4,3):03b}  bus master {f(7,1)}")
print(f"      bus/dev/fn {f(8,8):02x}:{f(16,5):02x}.{f(21,3)}  command 0x{f(24,16):04X}  "
      f"link status 0x{f(40,16):04X}  (width x{(f(40,16) >> 4) & 0x3F}, speed {f(40,16) & 0xF})")
print(f"      writes {f(56,16)}  reads {f(72,16)}  UR {f(88,16)}  dropped {f(104,16)}")
c = v >> 1664; g = lambda lo, n: (c >> lo) & ((1 << n) - 1)
win = (1 << 20) / 25e6                               # window: 2^20 cycles of the 25 MHz clock
if g(72, 8) == 0xC1:                                 # older bitstreams: clock counters
    print(f"clocks: signature 0xC1  GTP PLL lock {g(80,1)}")
    for name, lo, nominal in (("slot REFCLK (GTP REFCLKOUT)", 0, 100.0), ("core_clk", 24, 250.0), ("trn_clk", 48, 62.5)):
        n = g(lo, 24)
        print(f"  {name:28s} {n / win / 1e6:8.3f} MHz  (expected {nominal} MHz; count {n})")
else:                                                # 0xC2: endpoint diagnostics
    n = g(48, 24)
    print(f"endpoint: signature 0x{g(72,8):02X}  trn_clk {n / win / 1e6:.3f} MHz  TRN resets released {g(40,8)}")
    print(f"  cfg_status 0x{g(16,16):04X}  cfg_dstatus 0x{g(0,16):04X} (CorrErr {g(0,1)} NonFatal {g(1,1)} "
          f"Fatal {g(2,1)} UR {g(3,1)} TransPend {g(5,1)})  cfg_dcommand 0x{g(80,16):04X}")
    print(f"  trn_tbuf_av 0x{g(32,4):X}  tdst_rdy_n {g(36,1)}  tsrc_rdy_n {g(37,1)}  "
          f"cfg_err_cpl_rdy_n {g(38,1)}  cfg_to_turnoff_n {g(39,1)}")

