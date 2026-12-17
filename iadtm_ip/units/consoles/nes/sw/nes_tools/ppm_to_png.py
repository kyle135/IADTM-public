#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Convert a binary PPM (P6) file to PNG using stdlib only (no Pillow).

Usage:
    python3 ppm_to_png.py input.ppm output.png
"""

from __future__ import annotations

import struct
import sys
import zlib
from pathlib import Path


def read_ppm(path: Path) -> tuple[int, int, bytes]:
    """Read a P6 binary PPM file.  Returns (width, height, raw_rgb_bytes)."""
    data = path.read_bytes()
    idx = 0

    def skip_whitespace_and_comments():
        nonlocal idx
        while idx < len(data):
            if data[idx:idx+1] == b'#':
                while idx < len(data) and data[idx:idx+1] != b'\n':
                    idx += 1
            elif data[idx:idx+1] in (b' ', b'\t', b'\n', b'\r'):
                idx += 1
            else:
                break

    def read_token() -> str:
        nonlocal idx
        skip_whitespace_and_comments()
        start = idx
        while idx < len(data) and data[idx:idx+1] not in (b' ', b'\t', b'\n', b'\r'):
            idx += 1
        return data[start:idx].decode("ascii")

    magic = read_token()
    if magic != "P6":
        raise ValueError(f"Expected P6 PPM, got {magic!r}")
    width  = int(read_token())
    height = int(read_token())
    maxval = int(read_token())
    if maxval != 255:
        raise ValueError(f"Only maxval=255 supported, got {maxval}")

    # Skip exactly one whitespace character after maxval
    idx += 1
    rgb = data[idx:]
    expected = width * height * 3
    if len(rgb) < expected:
        raise ValueError(f"Short PPM: expected {expected} bytes, got {len(rgb)}")
    return width, height, rgb[:expected]


def write_png(path: Path, width: int, height: int, rgb: bytes) -> None:
    """Write a minimal valid PNG file from raw 24-bit RGB data."""

    def chunk(tag: bytes, data: bytes) -> bytes:
        length = struct.pack(">I", len(data))
        crc    = struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        return length + tag + data + crc

    # IHDR
    ihdr_data = struct.pack(">IIBBBBB", width, height,
                             8,   # bit depth
                             2,   # colour type: RGB
                             0,   # compression
                             0,   # filter method
                             0)   # interlace
    ihdr = chunk(b"IHDR", ihdr_data)

    # IDAT — filter byte 0 (None) prepended to each row
    raw_rows = bytearray()
    row_stride = width * 3
    for row in range(height):
        raw_rows.append(0)                                  # filter=None
        raw_rows.extend(rgb[row * row_stride:(row + 1) * row_stride])
    idat = chunk(b"IDAT", zlib.compress(bytes(raw_rows), 9))

    # IEND
    iend = chunk(b"IEND", b"")

    png_sig = b"\x89PNG\r\n\x1a\n"
    path.write_bytes(png_sig + ihdr + idat + iend)
    print(f"Saved {width}×{height} PNG: {path}")


def main() -> int:
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} input.ppm output.png")
        return 1
    src = Path(sys.argv[1])
    dst = Path(sys.argv[2])
    w, h, rgb = read_ppm(src)
    write_png(dst, w, h, rgb)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
