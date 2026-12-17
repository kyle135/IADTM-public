#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Convert a 68000 program into a $readmemh image of 16-bit words for
hvl/mot_68000_program_tb.sv: a flat big-endian binary starting at address 0 (vasm
-Fbin), or, with --srec, a Motorola S-record (S1/S2/S3 data records), written as
@address runs. A byte the S-record leaves undefined in a defined word reads 0."""

from __future__ import annotations

import argparse
from pathlib import Path


def bin_to_hex(data: bytes) -> str:
    if len(data) % 2:
        data += b"\x00"
    words = [f"{(data[i] << 8) | data[i + 1]:04X}" for i in range(0, len(data), 2)]
    return "@0\n" + "\n".join(words) + "\n"


def srec_words(text: str) -> dict[int, int]:
    """The 16-bit words an S-record defines, keyed by word address (byte address / 2)."""
    memory: dict[int, int] = {}
    for line in text.splitlines():
        line = line.strip()
        if line[:2] not in ("S1", "S2", "S3"):
            continue
        address_bytes = {"S1": 2, "S2": 3, "S3": 4}[line[:2]]
        record = bytes.fromhex(line[2:])
        if sum(record) & 0xFF != 0xFF:
            raise ValueError(f"S-record checksum error: {line}")
        address = int.from_bytes(record[1:1 + address_bytes], "big")
        for offset, byte in enumerate(record[1 + address_bytes:-1]):
            memory[address + offset] = byte
    return {word: (memory.get(2 * word, 0) << 8) | memory.get(2 * word + 1, 0)
            for word in sorted({address >> 1 for address in memory})}


def words_to_hex(words: dict[int, int]) -> str:
    """A sparse $readmemh image: @address before every run of consecutive words."""
    lines: list[str] = []
    previous = None
    for word in sorted(words):
        if previous is None or word != previous + 1:
            lines.append(f"@{word:X}")
        lines.append(f"{words[word]:04X}")
        previous = word
    return "\n".join(lines) + "\n"


def srec_to_hex(text: str) -> str:
    return words_to_hex(srec_words(text))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bin", type=Path, help="flat binary from address 0 (or an S-record with --srec)")
    parser.add_argument("hex", type=Path, help="output $readmemh file (16-bit words)")
    parser.add_argument("--srec", action="store_true", help="the input is a Motorola S-record")
    args = parser.parse_args()
    args.hex.parent.mkdir(parents=True, exist_ok=True)
    if args.srec:
        image = srec_to_hex(args.bin.read_text(encoding="ascii"))
    else:
        image = bin_to_hex(args.bin.read_bytes())
    args.hex.write_text(image, encoding="ascii")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
