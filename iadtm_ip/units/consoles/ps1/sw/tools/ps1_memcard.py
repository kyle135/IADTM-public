#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""PS1 memory card images: 131072 raw bytes, as ps1_memory_card holds them and as emulators'
.mcr and .mcd files are.

    ps1_memcard.py format OUT        a formatted, empty card (it never overwrites a file)
    ps1_memcard.py list CARD         the saves on a card

The format is psx-spx's "Memory Card Data Format": 1024 frames of 128 bytes; block 0 has the
header, 15 directory entries, the list of broken sectors and the write test frame.
"""
import sys

SIZE, FRAME, BLOCK = 0x20000, 0x80, 0x2000


def frame(data):
    """The bytes, zeros up to 127, and their XOR."""
    data = bytes(data) + bytes(FRAME - 1 - len(data))
    x = 0
    for b in data:
        x ^= b
    return data + bytes([x])


def formatted():
    header = frame(b"MC")
    free = frame(b"\xA0\0\0\0" + bytes(4) + b"\xFF\xFF")
    unbroken = frame(b"\xFF\xFF\xFF\xFF" + bytes(4) + b"\xFF\xFF")
    card = header + 15 * free + 20 * unbroken
    card += bytes(FRAME * 63 - len(card)) + header      # Frame 63: the write test
    return card + bytes(SIZE - len(card))


def saves(card):
    """(first block, name, blocks) for each file."""
    if len(card) != SIZE:
        raise ValueError(f"{len(card)} bytes, not {SIZE}")
    if card[:2] != b"MC":
        raise ValueError("not a formatted card")
    out = []
    for n in range(1, 16):
        entry = card[n * FRAME:(n + 1) * FRAME]
        if entry[0] == 0x51:
            name = entry[0x0A:0x1F].split(b"\0")[0].decode("ascii", "replace")
            out.append((n, name, int.from_bytes(entry[4:8], "little") // BLOCK))
    return out


def main(argv):
    if len(argv) != 3 or argv[1] not in ("format", "list"):
        sys.exit(__doc__)
    if argv[1] == "format":
        with open(argv[2], "xb") as f:
            f.write(formatted())
        return
    try:
        found = saves(open(argv[2], "rb").read())
    except ValueError as e:
        sys.exit(f"{argv[2]}: {e}")
    for n, name, blocks in found:
        print(f"block {n:2}  {name}  {blocks} block{'s' if blocks != 1 else ''}")
    print(f"{len(found)} saves, {15 - sum(b for _, _, b in found)} of 15 blocks free")


if __name__ == "__main__":
    main(sys.argv)
