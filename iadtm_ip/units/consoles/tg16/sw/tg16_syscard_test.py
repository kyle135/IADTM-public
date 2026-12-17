#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Build tg16_syscard_test.hex: an 8 KB HuCard for tg16_syscard_tb (FEAT-049 phase 1).

Usage: tg16_syscard_test.py [OUT.hex]   (default: tg16_syscard_test.hex beside this script)

Run on tg16 with CD_ENA (the TurboDuo's memory map). The program maps bank $FF (I/O) at
$0000 and work RAM ($F8) at $2000, then maps the bank under test at $4000 and writes each
result byte to work RAM from $2000 on, in the order of EXPECT below; at the end it writes
$A5 to $2100. tg16_syscard_tb reads the bytes back and compares them with EXPECT, which
this script also writes, one hex byte a line, to tg16_syscard_test.exp.
"""
import sys
from pathlib import Path

ORG = 0xE000
code = bytearray()
labels = {}
fixups = []
results = []                                    # (name, expected byte)


def emit(*bs):
    code.extend(bs)


def label(name):
    labels[name] = ORG + len(code)


def lda_i(v): emit(0xA9, v & 0xFF)
def lda_a(a): emit(0xAD, a & 0xFF, a >> 8)
def sta_a(a): emit(0x8D, a & 0xFF, a >> 8)
def tam(mask): emit(0x53, mask)                 # TAM #mask: MPRs in mask = A


def map4000(bank):                              # MPR2
    lda_i(bank)
    tam(0x04)


def result(name, expect):
    """Store A as the next result."""
    sta_a(0x2000 + len(results))
    results.append((name, expect))


label("reset")
emit(0x78)                                      # SEI
emit(0xD4)                                      # CSH
emit(0xA2, 0xFF, 0x9A)                          # LDX #$FF; TXS
lda_i(0xFF); tam(0x01)                          # $0000: I/O
lda_i(0xF8); tam(0x02)                          # $2000: work RAM

# 1. Super RAM ($68-$7F) and CD RAM ($80-$87): four banks, each its own memory
for bank, v in ((0x68, 0x11), (0x7F, 0x22), (0x80, 0x33), (0x87, 0x44)):
    map4000(bank); lda_i(v); sta_a(0x4000); lda_i(v + 1); sta_a(0x5FFF)
for bank, v in ((0x68, 0x11), (0x7F, 0x22), (0x80, 0x33), (0x87, 0x44)):
    map4000(bank)
    lda_a(0x4000); result(f"bank {bank:02X} $0000", v)
    lda_a(0x5FFF); result(f"bank {bank:02X} $1FFF", v + 1)

# 2. Bank $67 is still the HuCard (mirrored 8 KB: its first byte is SEI); a write is lost
map4000(0x67); lda_i(0x5A); sta_a(0x4000); lda_a(0x4000); result("bank 67 is the HuCard", 0x78)
# Bank $88 is not RAM: open bus
map4000(0x88); lda_i(0x5A); sta_a(0x4000); lda_a(0x4000); result("bank 88 open bus", 0xFF)

# 3. Backup RAM, bank $F7: locked at reset
map4000(0xF7)
lda_i(0x55); sta_a(0x4000); lda_a(0x4000); result("BRAM locked reads $FF", 0xFF)
lda_i(0x80); sta_a(0x1807)                      # Unlock
lda_i(0x66); sta_a(0x4000); lda_i(0x67); sta_a(0x47FF)
lda_a(0x4000); result("BRAM unlocked $000", 0x66)
lda_a(0x47FF); result("BRAM unlocked $7FF", 0x67)
lda_a(0x4800); result("BRAM past 2 KB reads $FF", 0xFF)
lda_a(0x1803)                                   # Locks it
lda_a(0x4000); result("BRAM locked by a $1803 read", 0xFF)
lda_i(0x00); sta_a(0x4000)                      # (lost)
lda_i(0x80); sta_a(0x1807)
lda_a(0x4000); result("BRAM kept while locked", 0x66)
lda_i(0x00); sta_a(0x1807)                      # Bit 7 clear: no change
lda_a(0x4000); result("BRAM: $1807 bit 7 clear leaves it open", 0x66)

# 4. The Super System Card signature
for a, v in ((0x18C0, 0x00), (0x18C1, 0xAA), (0x18C2, 0x55), (0x18C3, 0x03), (0x18C4, 0xFF),
             (0x18F1, 0xAA), (0x19C2, 0x55)):
    lda_a(a); result(f"signature ${a:04X}", v)

# 5. CD interface registers with no drive
lda_a(0x1800); result("$1800 bus free", 0x00)
lda_i(0x7C); sta_a(0x1802); lda_a(0x1802); result("$1802 reads back", 0x7C)
lda_i(0x00); sta_a(0x1802)
lda_a(0x1803); result("$1803 first read", 0x02)     # Bit 1 toggled by the $1803 reads above
lda_a(0x1803); result("$1803 second read", 0x00)
lda_i(0x22); sta_a(0x180D); lda_a(0x180D); result("$180D reads back", 0x22)
lda_i(0x80); sta_a(0x180D); lda_a(0x180D); result("$180D reset", 0x00)
lda_a(0x180C); result("$180C ADPCM idle", 0x00)

# 6. The I/O port: bit 7 = 0, a CD unit; bit 6 = 0, a TurboGrafx
lda_i(0x01); sta_a(0x1000); lda_a(0x1000); emit(0x29, 0xC0); result("$1000 bits 7:6", 0x00)

lda_i(0xA5); sta_a(0x2100)
label("done")
emit(0x4C, labels["done"] & 0xFF, labels["done"] >> 8)

rom = bytearray([0xFF] * 0x2000)
rom[:len(code)] = code
rom[0x1FFE] = labels["reset"] & 0xFF
rom[0x1FFF] = labels["reset"] >> 8
assert len(code) < 0x1FF0 and len(results) <= 0x100

out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).with_name("tg16_syscard_test.hex")
with open(out, "w") as f:
    f.write("@0000\n")
    for i in range(0, len(rom), 16):
        f.write(" ".join(f"{b:02X}" for b in rom[i:i + 16]) + "\n")
with open(out.with_suffix(".exp"), "w") as f:
    for name, v in results:
        f.write(f"{v:02X} // {name}\n")
print(f"{out}: {len(code)} bytes of code, {len(results)} results")
