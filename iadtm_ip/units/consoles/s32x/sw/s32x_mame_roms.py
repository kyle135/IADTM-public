#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""MAME's three boot ROM files for its 32x driver, from our own boot ROMs: the two SH-2s' from
sw/boot and the 68000's from the table in hdl/s32x_md_map.sv. MAME says that their check sums
are wrong, and runs them.

usage: s32x_mame_roms.py <s32x_md_map.sv> <s32x_boot_m.bin> <s32x_boot_s.bin> <out dir>
"""
import os
import re
import sys

JUMPS, N_VECTORS = 0x880200, 48


def vectors(rtl):
    table = {int(a, 16): int(d, 16) for a, d in
             re.findall(r"'h([0-9A-F]{2}): return 16'h([0-9A-F]{4});", open(rtl, encoding='utf-8').read())}
    if len(table) != 31:
        sys.exit(f'{rtl}: {len(table)} words of the two routines, 31 expected')
    out = b''
    for n in range(N_VECTORS):
        out += (JUMPS + 6 * (n - 1) if n else 0).to_bytes(4, 'big')
    for a in range(4 * N_VECTORS, 256, 2):
        out += table.get(a, 0x4E71).to_bytes(2, 'big')
    return out


def main():
    rtl, master, slave, out = sys.argv[1:5]
    os.makedirs(out, exist_ok=True)
    for name, data, size in (('32x_g_bios.bin', vectors(rtl), 256),
                             ('32x_m_bios.bin', open(master, 'rb').read(), 2048),
                             ('32x_s_bios.bin', open(slave, 'rb').read(), 1024)):
        with open(os.path.join(out, name), 'wb') as f:
            f.write(data.ljust(size, b'\0'))


if __name__ == '__main__':
    main()
