#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Read and drive the bring-up image's virtual JTAG debug register.

    gx75_jtag.py status        two reads 2 s apart, decoded
    gx75_jtag.py leds <hex>    drive LED4..7 from bits 0..3 (LED4 = bit 0)
    gx75_jtag.py leds auto     back to the image's own LED functions

Needs Quartus 18.0 (quartus_stp) and the USB-Blaster. See hdl/gx75_bringup_top.sv
for the register layout.
"""
import os, subprocess, sys

QUARTUS_STP = os.environ.get('QUARTUS_STP', '/NAS/tools/altera/18.0lite/quartus/bin/quartus_stp')
HERE = os.path.dirname(os.path.abspath(__file__))
W = 384
J10_HZ = 100e6          # J10 oscillator (marked 27 MHz, measured 100 MHz)
WINDOW = 2 ** 24        # J10 cycles per measurement window


def scan(n=1, interval_ms=0, write_hex=''):
    cmd = [QUARTUS_STP, '-t', os.path.join(HERE, 'gx75_vjtag.tcl'), str(W), str(n), str(interval_ms)]
    if write_hex:
        cmd.append(write_hex)
    out = subprocess.run(cmd, capture_output=True, text=True).stdout
    rows = [(int(l.split()[1]), int(l.split()[2], 16)) for l in out.splitlines() if l.startswith('DR ')]
    if not rows:
        sys.exit('No virtual JTAG node: is the bring-up image loaded? (K1 reloads the flash image)')
    return rows


def f(v, lo, w=32):
    return (v >> lo) & ((1 << w) - 1)


def gray_to_bin(g):
    b = 0
    while g:
        b ^= g
        g >>= 1
    return b


def mhz(count):
    return count * J10_HZ / WINDOW / 1e6


def show(v):
    print(f"magic {f(v,0):08x}  build {f(v,216,40):010x}  windows {f(v,32)}  cfg {f(v,176,8):02x}")
    for name, lo in (('M21 (25 MHz)', 64), ('AA12 (25 MHz)', 96), ('A9 (USER SEL)', 128), ('PCIe core clk', 256)):
        print(f"  {name:14s} {mhz(f(v,lo)):10.4f} MHz")
    i = f(v, 160, 16)
    print(f"  K2={i&1} K3={i>>1&1} PERST#={i>>2&1}   seen: K2 low={i>>4&1} K3 low={i>>5&1} "
          f"PERST# low={i>>6&1} PERST# high={i>>7&1}")
    t = f(v, 288, 9)
    p = f(v, 297, 7)
    print(f"  PCIe LTSSM 0x{t&0x1f:02x}{' (L0)' if t&0x1f == 0x0f else ''}  lanes 0b{t>>5:04b}  "
          f"core_rst_n={p&1} pll_locked={p>>1&1} reconfig_busy={p>>2&1} reached L0={p>>3&1}")
    print(f"  BAR0 writes {f(v,304)}  reads {f(v,336)}")
    return gray_to_bin(f(v, 184, 24))


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'status'
    if cmd == 'status':
        rows = scan(2, 2000)
        free = [show(v) for _, v in rows]
        dt = (rows[1][0] - rows[0][0]) / 1e3
        d = ((free[1] - free[0]) % (1 << 24)) * 256
        print(f"J10 by host clock: {d / dt / 1e6:.3f} MHz (rough)")
    elif cmd == 'leds':
        cfg = 0 if sys.argv[2] == 'auto' else 0x10 | int(sys.argv[2], 16)
        scan(1, 0, f'{cfg:02x}a6')
        show(scan(1)[0][1])
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main()
