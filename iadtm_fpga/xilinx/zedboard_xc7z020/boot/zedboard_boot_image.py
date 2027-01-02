#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Make a Zynq BOOT.BIN: the FSBL, a bitstream and files for the PS DDR (FEAT-084).

    zedboard_boot_image.py [--bootgen <path>] [--app <elf>] <fsbl.elf> <bitstream> <BOOT.BIN> [<file>@<hexaddr> ...]

The <file>@<hexaddr> arguments are those of tcl/ps7_program.tcl. The bitstream comes first:
the FSBL refuses one that follows a DDR file ("Partition order invalid"). The consoles stay
in reset until ps7_post_config, which the FSBL calls after the last file, so none of them
sees an unloaded DDR. --app is a program for the A9, which the FSBL starts at the end: it goes before the files, since
the FSBL starts the first thing after the bitstream, and must lie in the DDR. BOOT.BIN is written only if bootgen succeeds.
"""
import argparse
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile

DDR_LOW, DDR_HIGH = 0x0010_0000, 0x1FFF_FFFF    # What the FSBL accepts as a load address
MAX_FILES = 12                                  # The FSBL holds 14 partition headers


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--bootgen", default="bootgen")
    ap.add_argument("--app")
    ap.add_argument("fsbl")
    ap.add_argument("bitstream")
    ap.add_argument("out")
    ap.add_argument("files", nargs="*", metavar="file@hexaddr")
    a = ap.parse_args()

    files = []
    for arg in a.files:
        m = re.fullmatch(r"(.+)@(0[xX][0-9a-fA-F]+)", arg)
        if not m:
            sys.exit(f"expected <file>@<hexaddr>, got {arg}")
        files.append((m[1], int(m[2], 16)))
    for path in [a.fsbl, a.bitstream] + ([a.app] if a.app else []) + [f for f, _ in files]:
        if not os.path.isfile(path):
            sys.exit(f"missing {path}")
        if os.path.getsize(path) == 0:
            sys.exit(f"empty: {path}")
    if len(files) > MAX_FILES:
        sys.exit(f"{len(files)} DDR files: the FSBL takes {MAX_FILES}")
    used = list(files)
    if a.app:                                       # Its one place in the DDR, from the ELF's program headers
        elf = open(a.app, "rb").read()
        if elf[:6] != b"\x7fELF\x01\x01":
            sys.exit(f"{a.app} isn't a 32-bit little-endian ELF")
        table, = struct.unpack_from("<I", elf, 28)
        step, count = struct.unpack_from("<2H", elf, 42)
        for i in range(count):
            kind, _, _, addr, _, size = struct.unpack_from("<6I", elf, table + i * step)
            if kind == 1 and size:
                if addr < DDR_LOW or addr + size - 1 > DDR_HIGH:
                    sys.exit(f"{a.app}: 0x{addr:08x} is outside the DDR")
                used.append((a.app, addr))
    end = 0
    for path, addr in sorted(used, key=lambda f: f[1]):
        size = (os.path.getsize(path) + 3) & ~3     # bootgen pads to a word
        if addr % 4 or addr < DDR_LOW or addr + size - 1 > DDR_HIGH:
            sys.exit(f"{path}: 0x{addr:08x} + {size} bytes is outside the DDR")
        if addr < end:
            sys.exit(f"{path}: overlaps the file before it")
        end = addr + size

    out = os.path.abspath(a.out)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    # bootgen takes the kind of file from its ending, and splits names at spaces: use links
    with tempfile.TemporaryDirectory(dir=os.path.dirname(out)) as tmp:
        def link(path, name):
            os.symlink(os.path.abspath(path), os.path.join(tmp, name))
            return name
        bif = ["the_ROM_image:", "{", f"  [bootloader] {link(a.fsbl, 'fsbl.elf')}",
               f"  {link(a.bitstream, 'pl.bit')}"]
        if a.app:
            bif.append(f"  {link(a.app, 'app.elf')}")
        for i, (path, addr) in enumerate(files):
            bif.append(f"  [load=0x{addr:08x}] {link(path, f'ddr{i}.bin')}")
        with open(os.path.join(tmp, "boot.bif"), "w") as f:
            f.write("\n".join(bif + ["}", ""]))
        r = subprocess.run([a.bootgen, "-arch", "zynq", "-image", "boot.bif", "-o", "BOOT.BIN", "-w", "on"],
                           cwd=tmp, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if r.returncode or not os.path.isfile(os.path.join(tmp, "BOOT.BIN")):
            sys.exit(f"bootgen failed:\n{r.stdout}")
        shutil.move(os.path.join(tmp, "BOOT.BIN"), out)
    print(f"{out}: {os.path.getsize(out)} bytes, {os.path.basename(a.bitstream)}"
          + (f", {os.path.basename(a.app)}" if a.app else "")
          + "".join(f", {os.path.basename(p)} at 0x{x:08x}" for p, x in files))


if __name__ == "__main__":
    main()
