#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Build a SCSI disk image with an SGI volume header, for ip4sim.py --disk.

The IP4 PROM (3.0) boots files by name from the volume header's directory:
boot -f dksc(0,ID,8)NAME reads partition 8 (the volume header) and looks NAME up
in it. Layout, as the PROM checks it: block 0 holds the 512-byte header, magic
0x0BE5A941 at offset 0, the volume directory (15 x {name[8], lbn, nbytes}) at
0x48, the partition table (16 x {nblks, firstlbn, type}) at 0x138 and a checksum
at 0x1F8 that makes the first 127 words sum to zero.

Files are added as given, or wrapped as a MIPS COFF executable (big-endian,
f_magic 0x160, OMAGIC 0407, no sections, text at file offset 80) with
--coff, which is what the PROM's loader accepts:

    mips-elf-gcc -c dkboot.S -o dkboot.o
    mips-elf-ld -Ttext=0x80100000 -e _start -N dkboot.o -o dkboot.elf
    mips-elf-objcopy -O binary dkboot.elf dkboot.bin
    python3 mkvh.py disk.img --size 64 --coff dkboot=dkboot.bin@0x80100000
"""
import argparse, struct

BLOCK = 512
VH_MAGIC = 0x0BE5A941
VH_START = 2                # first block for volume-directory files
PT_VOLHDR, PT_RAW, PT_EFS, PT_VOLUME = 0, 3, 7, 6


def coff(data, addr, entry=None):
    """Wrap a raw image (text and data as one block) as an OMAGIC MIPS COFF executable."""
    entry = addr if entry is None else entry
    data = data + bytes(-len(data) % 16)
    filehdr = struct.pack('>HHiiiHH', 0x160, 0, 0, 0, 0, 56, 0x0207)
    aouthdr = struct.pack('>hhIIIIIIII4II', 0o407, 23, len(data), 0, 0, entry, addr, addr + len(data),
                          addr + len(data), 0, 0, 0, 0, 0, 0)
    head = filehdr + aouthdr
    return head + bytes(80 - len(head)) + data


def build(blocks, files):
    img = bytearray(blocks * BLOCK)
    vh = bytearray(BLOCK)
    struct.pack_into('>i', vh, 0, VH_MAGIC)
    struct.pack_into('>hh', vh, 4, 0, 1)                     # root partition 0, swap 1
    vh[8:24] = b'/unix'.ljust(16, b'\0')
    lbn = VH_START
    for n, (name, data) in enumerate(files):
        if n >= 15:
            raise SystemExit('a volume header holds at most 15 files')
        struct.pack_into('>8sii', vh, 0x48 + 16 * n, name.encode()[:8], lbn, len(data))
        img[lbn * BLOCK:lbn * BLOCK + len(data)] = data
        lbn += -(-len(data) // BLOCK)
    vh_blocks = max(lbn, 2048)                                # 1 MB volume header
    if vh_blocks >= blocks:
        raise SystemExit('the image is too small for its files')
    parts = {8: (vh_blocks, 0, PT_VOLHDR), 10: (blocks, 0, PT_VOLUME),
             0: (blocks - vh_blocks, vh_blocks, PT_EFS)}
    for p, (nblks, first, typ) in parts.items():
        struct.pack_into('>iii', vh, 0x138 + 12 * p, nblks, first, typ)
    s = sum(struct.unpack('>127i', vh[:508])) & 0xFFFFFFFF
    struct.pack_into('>I', vh, 0x1F8, (-s) & 0xFFFFFFFF)
    img[:BLOCK] = vh
    return img


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('image')
    ap.add_argument('--size', type=int, default=64, help='image size in MB')
    ap.add_argument('--file', action='append', default=[], metavar='NAME=PATH', help='add a file as is')
    ap.add_argument('--coff', action='append', default=[], metavar='NAME=PATH@ADDR',
                    help='add a raw binary wrapped as a COFF executable loaded and entered at ADDR')
    a = ap.parse_args()
    files = []
    for spec in a.file:
        name, path = spec.split('=', 1)
        files.append((name, open(path, 'rb').read()))
    for spec in a.coff:
        name, rest = spec.split('=', 1)
        path, addr = rest.rsplit('@', 1)
        files.append((name, coff(open(path, 'rb').read(), int(addr, 0))))
    with open(a.image, 'wb') as f:
        f.write(build(a.size << 11, files))


if __name__ == '__main__':
    main()
