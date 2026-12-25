#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Write hvl/mips32_1x2_sysbus_boot.hex from the assembled object: one word per line with
its disassembly, word n at kseg1 0xBFC0_0000 + 4n. Usage: sysbus_boot_hex.py OBJ BIN OBJDUMP OUT"""
import re, struct, subprocess, sys

obj, binf, objdump, out = sys.argv[1:5]
data = open(binf, 'rb').read()
dis = {}
for line in subprocess.run([objdump, '-d', obj], capture_output=True, text=True, check=True).stdout.splitlines():
    m = re.match(r'\s*([0-9a-f]+):\s+[0-9a-f]{8}\s+(.*)', line)
    if m:
        dis[int(m.group(1), 16)] = ' '.join(m.group(2).split())
lines = ["// mips32_1x2_sysbus_tb boot image, one 32-bit word per line, from hvl/mips32_1x2_sysbus_boot.S",
         "// (make sysbus_boot). Word n is at kseg1 0xBFC0_0000 + 4n."]
for i in range(0, len(data), 4):
    word = struct.unpack('<I', data[i:i + 4])[0]
    lines.append(f"{word:08x}  // 0x{i:03x}  {dis.get(i, '')}".rstrip())
open(out, 'w').write('\n'.join(lines) + '\n')
print(f"{out}: {len(data) // 4} words")
