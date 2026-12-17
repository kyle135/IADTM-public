#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""A raw SD card image for a ZedBoard console (hdl/zedboard_sd_loader.sv).

    zedboard_sd_image.py OUT.img TAG FILE@ADDRESS [FILE@ADDRESS ...]

TAG is the console's tag (up to eight characters, e.g. MD, NG, SMS); the loader of every
other console ignores the card. Each FILE goes to ADDRESS (hex or decimal): a PS DDR
address for the consoles that keep their cartridge in the DDR, or a block RAM offset for
the others. ADDRESS must be a multiple of 512, and no file may run into the next one's
blocks once padded to 512 bytes.

Block 0: "IADTMIMG", the tag, the file count, then per file its address, length and
first block (32-bit little-endian each, then 4 zero bytes). The files follow from block 1,
each padded to 512 bytes. Write the image raw to the card, which erases its partition
table and filesystem:

    sudo dd if=OUT.img of=/dev/sdX bs=1M conv=fsync     # check sdX first
"""
import struct
import sys


def main(argv):
    if len(argv) < 4:
        sys.exit(__doc__)
    out, tag, specs = argv[1], argv[2], argv[3:]
    if len(tag) > 8 or not tag.isascii():
        sys.exit("TAG: up to eight ASCII characters")
    if not 1 <= len(specs) <= 30:
        sys.exit("1 to 30 files")
    files = []
    for spec in specs:
        path, _, adr = spec.rpartition("@")
        if not path:
            sys.exit(f"{spec}: expected FILE@ADDRESS")
        address = int(adr, 0)
        if address % 512:
            sys.exit(f"{spec}: the address must be a multiple of 512")
        data = open(path, "rb").read()
        if not data:
            sys.exit(f"{path}: empty")
        files.append((path, address, data))
    spans = sorted((a, a + (len(d) + 511) // 512 * 512, p) for p, a, d in files)
    for (a0, e0, p0), (a1, _, p1) in zip(spans, spans[1:]):
        if e0 > a1:
            sys.exit(f"{p0} (padded) runs into {p1}")
    header = bytearray(512)
    header[0:8] = b"IADTMIMG"
    header[8:16] = tag.ljust(8).encode()
    header[16] = len(files)
    body = bytearray()
    block = 1
    for i, (path, address, data) in enumerate(files):
        struct.pack_into("<IIII", header, 32 + 16 * i, address, len(data), block, 0)
        padded = data + bytes(-len(data) % 512)
        body += padded
        block += len(padded) // 512
    with open(out, "wb") as f:
        f.write(header)
        f.write(body)
    print(f"{out}: {len(files)} files, {(len(header) + len(body)) / 1048576:.1f} MB")


if __name__ == "__main__":
    main(sys.argv)
