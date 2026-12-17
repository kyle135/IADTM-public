#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Write the NES core's CHR ROM image as a $readmemh file for ISE builds.

The core's ROM tool emits nes_chr_rom_init.svh, a block of assignments
(r_chr['hADDR] = 8'hDATA;) that nes_vga_bg_test includes in an initial block.
XST 14.7 keeps none of those contents, so under XILINX_ISE the core reads the
same bytes from a hex file instead; this script makes it. Unassigned bytes are 0,
as the core's own initial block leaves them.

With OUT_LO and OUT_HI it also writes the two pattern planes for the core's
NES_SYNC_CHR build (block RAM): the bytes with address bit 3 clear and set, each at
{adr[17:4], adr[2:0]}.

Usage: chr_init_to_hex.py INIT_SVH CART_DATA_SVH OUT_HEX [OUT_LO OUT_HI]
"""
import re
import sys


def main():
    init_svh, cart_svh, out_hex = sys.argv[1:4]
    planes = sys.argv[4:6]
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
    if planes:
        for name, bit in zip(planes, (0, 8)):
            plane = bytes(data[(a >> 3 << 4) | bit | (a & 7)] for a in range(len(data) // 2))
            with open(name, "w") as f:
                f.writelines(f"{b:02X}\n" for b in plane)
    print(f"chr_init_to_hex: {count} assignments, {banks} bank(s), {len(data)} bytes -> {out_hex}")


if __name__ == "__main__":
    main()
