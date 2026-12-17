#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Build T58 of mips32_1_exception_tb: prog.c for MIPS16e with mips-elf-gcc and for the host
with gcc, then print the bench's rom[] lines and its expected OUT[] values.

    python3 mk_t58.py [--cross /NAS/tools/mips-elf/bin/mips-elf-] [--out DIR]
"""
import argparse, os, struct, subprocess, tempfile

here = os.path.dirname(os.path.abspath(__file__))
ap = argparse.ArgumentParser()
ap.add_argument('--cross', default='mips-elf-')
ap.add_argument('--out', default=None)
a = ap.parse_args()
out = a.out or tempfile.mkdtemp(prefix='mk_t58_')
elf, binf, host = (os.path.join(out, n) for n in ('prog.elf', 'prog.bin', 'host'))
subprocess.run([a.cross + 'gcc', '-EL', '-march=mips32r2', '-mips16', '-O2', '-G0', '-mno-abicalls',
                '-fno-pic', '-ffreestanding', '-fno-builtin', '-nostdlib', '-Wl,-Ttext=0xbfc00000',
                '-Wl,-e,_start', '-Wl,--section-start=.text.start=0xbfc00000', '-o', elf,
                os.path.join(here, 'start.S'), os.path.join(here, 'prog.c'), '-lgcc'], check=True)
subprocess.run([a.cross + 'objcopy', '-O', 'binary', '-j', '.text', '-j', '.rodata', elf, binf], check=True)
subprocess.run(['gcc', '-DHOST', '-O2', '-w', '-o', host, os.path.join(here, 'prog.c')], check=True)
b = open(binf, 'rb').read()
b += b'\0' * (-len(b) % 4)
for i in range(0, len(b), 4):
    w = struct.unpack('<I', b[i:i + 4])[0]
    if w:
        print(f"                    rom[{i // 4}] = 32'h{w >> 16:04x}_{w & 0xffff:04x};")
want = subprocess.run([host], capture_output=True, text=True, check=True).stdout.split()
print("                want = '{" + ", ".join(f"32'h{h[:4]}_{h[4:]}" for h in want) + "};")
