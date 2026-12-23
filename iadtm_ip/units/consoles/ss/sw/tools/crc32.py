#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
# Print a file's CRC-32 (zlib's, as vdp2_ref.py and the board's frame checksum use) in
# eight upper-case hex digits. Used by `make bios_pad` (Saturn Gate 9 step 2).
import sys
import zlib

if len(sys.argv) != 2:
    sys.exit("usage: crc32.py <file>")
with open(sys.argv[1], "rb") as f:
    print("%08X" % zlib.crc32(f.read()))
