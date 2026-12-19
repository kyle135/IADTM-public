#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The NES ZedBoard image's SD card files from an iNES ROM (hdl/nes_zedboard_top.sv).

    nes_sd_files.py GAME.nes OUTDIR

Writes OUTDIR/prg.bin, OUTDIR/chr.bin (none for a CHR RAM game) and OUTDIR/header.bin
(the 16-byte iNES header), and prints the zedboard_sd_image.py file list for them:

    prg.bin@0x00000  chr.bin@0x40000  header.bin@0x60000

The board takes mappers 0, 1, 2, 3, 4, 5 (MMC5), 7 and 9 (MMC2), a PRG ROM of up to 256 KB and a
CHR ROM of up to 128 KB, each a power of two (the board mirrors a smaller one). A 512-byte
trainer is dropped. Four-screen games are refused (the board has two nametables).

An NES 2.0 header is read when it says nothing iNES 1.0 cannot: no mapper above 255, no
submapper and no size above iNES 1.0's byte counts. header.bin is then written as iNES
1.0 (byte 7's format bits and bytes 8-15 cleared), which is all the board reads.
"""
import sys
from pathlib import Path

MAPPERS = {0, 1, 2, 3, 4, 5, 7, 9}


def main(argv):
    if len(argv) != 3:
        sys.exit(__doc__)
    data = Path(argv[1]).read_bytes()
    out = Path(argv[2])
    if data[:4] != b"NES\x1a":
        sys.exit(f"{argv[1]}: not an iNES file")
    header = bytearray(data[:16])
    prg_banks, chr_banks, f6, f7 = header[4], header[5], header[6], header[7]
    mapper = (f7 & 0xF0) | (f6 >> 4)
    if (f7 & 0x0C) == 0x08:                          # NES 2.0
        if header[8] or header[9]:
            sys.exit("NES 2.0 header with a mapper above 255, a submapper or a size MSB: "
                     "not read")
        header[7] &= 0xF0
        header[8:16] = bytes(8)
    if mapper not in MAPPERS:
        sys.exit(f"mapper {mapper}: the board takes {sorted(MAPPERS)}")
    if f6 & 0x08:
        sys.exit("four-screen nametables: the board has two")
    prg_bytes, chr_bytes = prg_banks * 16384, chr_banks * 8192
    if not 0 < prg_bytes <= 262144 or prg_bytes & (prg_bytes - 1):
        sys.exit(f"PRG ROM of {prg_bytes} bytes: a power of two up to 256 KB")
    if chr_bytes > 131072 or chr_bytes & (chr_bytes - 1):
        sys.exit(f"CHR ROM of {chr_bytes} bytes: a power of two up to 128 KB")
    start = 16 + (512 if f6 & 0x04 else 0)
    prg = data[start:start + prg_bytes]
    chr_rom = data[start + prg_bytes:start + prg_bytes + chr_bytes]
    if len(prg) != prg_bytes or len(chr_rom) != chr_bytes:
        sys.exit(f"{argv[1]}: truncated")
    header[6] &= ~0x04                               # The trainer is not on the card
    out.mkdir(parents=True, exist_ok=True)
    (out / "prg.bin").write_bytes(prg)
    (out / "header.bin").write_bytes(bytes(header))
    files = [f"{out / 'prg.bin'}@0x00000"]
    if chr_bytes:
        (out / "chr.bin").write_bytes(chr_rom)
        files.append(f"{out / 'chr.bin'}@0x40000")
    elif (out / "chr.bin").exists():
        (out / "chr.bin").unlink()
    files.append(f"{out / 'header.bin'}@0x60000")
    print(" ".join(files))
    print(f"mapper {mapper}, PRG {prg_bytes // 1024} KB, "
          f"{'CHR ' + str(chr_bytes // 1024) + ' KB' if chr_bytes else 'CHR RAM'}, "
          f"{'vertical' if f6 & 1 else 'horizontal'} mirroring", file=sys.stderr)


if __name__ == "__main__":
    main(sys.argv)
