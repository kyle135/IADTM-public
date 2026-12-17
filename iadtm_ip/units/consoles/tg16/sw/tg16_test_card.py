#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Build tg16_test_card.hex: an 8 KB HuCard for tg16_fpga_top_tb and a first board test.

Usage: tg16_test_card.py [OUT.hex]       (default: tg16_test_card.hex beside this script)

The program (at $E000, bank $00):
  - maps bank $FF (I/O) at $0000 and bank $F8 (RAM) at $2000, high speed, interrupts off
  - VCE: dot clock /4; color $100 (overscan) red $038, color 0 blue $007, color 1 $1C0
  - VDC: MWR 32 x 32, HSR $0402 (the 224 dots centered), HDR 27, VDW 239; every BAT entry $0100 (palette 0,
    tile $100); tile $100 rows: plane 0 = $F0, the others 0 (left half color 1, right
    half color 0); CR = $0080 (background on)
  - then forever: SEL = 1, read the pad's direction bits (bit 0 Up, 1 Right, 2 Down,
    3 Left; 0 = pressed) and write them as color 1 ($00x: blue 7 with nothing pressed)
So the picture is a 448-clock window of 4-dot stripes (color 1 / blue) with red borders,
and the stripes' color follows the direction buttons.
"""
import sys
from pathlib import Path

ORG = 0xE000
code = bytearray()
labels = {}
fixups = []                                   # (position, label) of relative branches


def emit(*bs):
    code.extend(bs)


def label(name):
    labels[name] = ORG + len(code)


def branch(op, name):
    emit(op, 0)
    fixups.append((len(code) - 1, name))


def st(reg, value):                           # ST0 #reg; ST1 #lo; ST2 #hi
    emit(0x03, reg, 0x13, value & 0xFF, 0x23, value >> 8)


def vce_color(index, color):
    emit(0xA9, index & 0xFF, 0x8D, 0x02, 0x04)            # LDA #lo; STA $0402
    emit(0xA9, index >> 8, 0x8D, 0x03, 0x04)              # LDA #hi; STA $0403
    emit(0xA9, color & 0xFF, 0x8D, 0x04, 0x04)            # LDA #lo; STA $0404
    emit(0xA9, color >> 8, 0x8D, 0x05, 0x04)              # LDA #hi; STA $0405


label("reset")
emit(0x78, 0xD4)                              # SEI; CSH
emit(0xA9, 0xFF, 0x53, 0x01)                  # LDA #$FF; TAM #$01  (MPR0 = I/O)
emit(0xA9, 0xF8, 0x53, 0x02)                  # LDA #$F8; TAM #$02  (MPR1 = RAM)
emit(0x9C, 0x00, 0x04)                        # STZ $0400           (VCE control: /4)
vce_color(0x100, 0x038)
vce_color(0x000, 0x007)
vce_color(0x001, 0x1C0)
st(0x05, 0x0000)                              # CR: display off
st(0x09, 0x0000)                              # MWR: 32 x 32
st(0x0A, 0x0402)                              # HSR: HSW 2, HDS 4 (two tiles more than at power-on: centered)
st(0x0B, 27)                                  # HDR: 28 tiles
st(0x0D, 239)                                 # VDW
st(0x00, 0x0000)                              # MAWR = 0
emit(0x03, 0x02)                              # ST0 #2
emit(0xA2, 0x00, 0xA0, 0x04)                  # LDX #0; LDY #4  (1,024 entries)
label("bat")
emit(0x13, 0x00, 0x23, 0x01)                  # ST1 #$00; ST2 #$01
emit(0xCA)                                    # DEX
branch(0xD0, "bat")                           # BNE
emit(0x88)                                    # DEY
branch(0xD0, "bat")                           # BNE
st(0x00, 0x1000)                              # MAWR = $1000 (tile $100)
emit(0x03, 0x02)
emit(0xA2, 0x08)                              # LDX #8
label("p01")
emit(0x13, 0xF0, 0x23, 0x00, 0xCA)            # planes 0/1 = $00F0
branch(0xD0, "p01")
emit(0xA2, 0x08)
label("p23")
emit(0x13, 0x00, 0x23, 0x00, 0xCA)            # planes 2/3 = 0
branch(0xD0, "p23")
st(0x05, 0x0080)                              # CR: background on
label("main")
emit(0xA9, 0x01, 0x8D, 0x00, 0x10)            # LDA #1; STA $1000  (SEL = 1, CLR = 0)
emit(0xAD, 0x00, 0x10, 0x29, 0x0F, 0xAA)      # LDA $1000; AND #$0F; TAX
emit(0xA9, 0x01, 0x8D, 0x02, 0x04)            # color address 1
emit(0x9C, 0x03, 0x04)
emit(0x8E, 0x04, 0x04, 0x9C, 0x05, 0x04)      # STX $0404; STZ $0405
branch(0x80, "main")                          # BRA

for pos, name in fixups:
    off = labels[name] - (ORG + pos + 1)
    assert -128 <= off < 128, name
    code[pos] = off & 0xFF

rom = bytearray([0xFF] * 0x2000)
rom[:len(code)] = code
rom[0x1FFE] = labels["reset"] & 0xFF          # Reset vector
rom[0x1FFF] = labels["reset"] >> 8

out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).with_name("tg16_test_card.hex")
with open(out, "w") as f:
    f.write("@0000\n")
    for i in range(0, len(rom), 16):
        f.write(" ".join(f"{b:02X}" for b in rom[i:i + 16]) + "\n")
print(f"{out}: {len(code)} bytes of code, 8 KB image")
