#!/usr/bin/env python3
"""Write the NES core's CHR ROM image as a $readmemh file for ISE builds.

The core's ROM tool emits nes_chr_rom_init.svh, a block of assignments
(r_chr['hADDR] = 8'hDATA;) that nes_vga_bg_test includes in an initial block.
XST 14.7 keeps none of those contents, so under XILINX_ISE the core reads the
same bytes from a hex file instead; this script makes it. Unassigned bytes are 0,
as the core's own initial block leaves them.

Usage: chr_init_to_hex.py INIT_SVH CART_DATA_SVH OUT_HEX
"""
import re
import sys


def main():
    init_svh, cart_svh, out_hex = sys.argv[1:4]
    banks_match = re.search(r"`define\s+NES_CART_CHR_BANKS\s+(\d+)", open(cart_svh).read())
    banks = max(1, int(banks_match.group(1))) if banks_match else 1
    data = bytearray(banks * 8192)
    pattern = re.compile(r"r_chr\['h([0-9A-Fa-f]+)\]\s*=\s*8'h([0-9A-Fa-f]{1,2})\s*;")
    count = 0
    for adr, val in pattern.findall(open(init_svh).read()):
        a = int(adr, 16)
        if a >= len(data):
            sys.exit(f"chr_init_to_hex: address 0x{a:X} is beyond {banks} CHR bank(s)")
        data[a] = int(val, 16)
        count += 1
    with open(out_hex, "w") as f:
        f.writelines(f"{b:02X}\n" for b in data)
    print(f"chr_init_to_hex: {count} assignments, {banks} bank(s), {len(data)} bytes -> {out_hex}")


if __name__ == "__main__":
    main()
