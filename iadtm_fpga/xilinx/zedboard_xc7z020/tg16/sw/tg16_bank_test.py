#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""A 1 MB test HuCard that reads every one of its 128 banks (tg16_duo_sd_tb).

Usage: tg16_bank_test.py OUT.pce

Bank b holds b EOR $5A at offsets $0100 and $1F00 and noise elsewhere. The program, in
bank 0, maps each bank at $4000 and compares both bytes. It leaves the number of wrong
bytes at $2000 (work RAM byte 0), then $A5 at $2001, and stops in a loop. A plain HuCard
reads 0 wrong; with the System Card's hardware on, banks $40-$43 (Arcade Card) and $68-$7F
(Super RAM) are not the card's and read wrong.
"""
import random
import sys
from pathlib import Path

PROGRAM = bytes([
    0x78, 0xD4, 0xD8,           # SEI, CSH, CLD
    0xA2, 0xFF, 0x9A,           # LDX #$FF, TXS
    0xA9, 0xF8, 0x53, 0x02,     # LDA #$F8, TAM #$02: work RAM at $2000 (zero page)
    0x64, 0x00, 0x64, 0x01,     # STZ $00, STZ $01
    0x82,                       # CLX
    # loop:
    0x8A, 0x53, 0x04,           # TXA, TAM #$04: bank X at $4000
    0x49, 0x5A,                 # EOR #$5A
    0xCD, 0x00, 0x41,           # CMP $4100
    0xF0, 0x02, 0xE6, 0x00,     # BEQ +2, INC $00
    0xCD, 0x00, 0x5F,           # CMP $5F00
    0xF0, 0x02, 0xE6, 0x00,     # BEQ +2, INC $00
    0xE8, 0xE0, 0x80,           # INX, CPX #$80
    0xD0, 0xE8,                 # BNE loop
    0xA9, 0xA5, 0x85, 0x01,     # LDA #$A5, STA $01
    0x80, 0xFE])                # BRA *


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    assert len(PROGRAM) < 0x100
    rom = bytearray(random.Random(93).randbytes(1 << 20))
    for bank in range(128):
        for offset in (0x0100, 0x1F00):
            rom[bank * 8192 + offset] = bank ^ 0x5A
    rom[:len(PROGRAM)] = PROGRAM
    for v in range(0x1FF6, 0x2000, 2):          # every vector: $E000
        rom[v:v + 2] = b"\x00\xE0"
    Path(sys.argv[1]).write_bytes(rom)


if __name__ == "__main__":
    main()
