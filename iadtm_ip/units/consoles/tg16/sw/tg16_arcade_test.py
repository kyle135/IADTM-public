#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Build tg16_arcade_test.hex: an 8 KB HuCard for tg16_arcade_sys_tb (FEAT-050).

Usage: tg16_arcade_test.py [OUT.hex]   (default: tg16_arcade_test.hex beside this script)

Run on tg16 with CD_ENA and AC_ENA (a TurboDuo with an Arcade Card). The program maps bank
$FF (I/O) at $0000 and work RAM ($F8) at $2000, drives the Arcade Card through its
registers at $1A00-$1AFF and its banks $40-$43 (mapped at $4000), and writes each result
byte to work RAM from $2000 on, in the order of EXPECT below; at the end it writes $A5 to
$2100. tg16_arcade_sys_tb compares the bytes with tg16_arcade_test.exp, which this script
also writes, one hex byte a line.
"""
import sys
from pathlib import Path

ORG = 0xE000
code = bytearray()
labels = {}
results = []                                    # (name, expected byte)


def emit(*bs):
    code.extend(bs)


def label(name):
    labels[name] = ORG + len(code)


def lda_i(v): emit(0xA9, v & 0xFF)
def lda_a(a): emit(0xAD, a & 0xFF, a >> 8)
def sta_a(a): emit(0x8D, a & 0xFF, a >> 8)
def tam(mask): emit(0x53, mask)                 # TAM #mask: MPRs in mask = A


def poke(a, v):
    lda_i(v); sta_a(a)


def map4000(bank):                              # MPR2
    lda_i(bank); tam(0x04)


def port(p, base, ofs=0, inc=0, ctl=0):
    """Set port p's base, offset, increment and control."""
    r = 0x1A00 + 0x10 * p
    poke(r + 2, base & 0xFF); poke(r + 3, (base >> 8) & 0xFF); poke(r + 4, base >> 16)
    poke(r + 5, ofs & 0xFF); poke(r + 6, ofs >> 8)
    poke(r + 7, inc & 0xFF); poke(r + 8, inc >> 8)
    poke(r + 9, ctl)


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

# 1. The card answers
lda_a(0x1AFF); result("$1AFF ID", 0x51)
lda_a(0x1AFE); result("$1AFE version", 0x10)
lda_a(0x1A4F); result("$1A4F unused", 0xFF)

# 2. Port 0 writes $10-$17 to RAM 0-7, stepping its base; port 1 reads them back through
#    bank $41, stepping its own base
port(0, 0x000000, inc=1, ctl=0x11)
for v in range(0x10, 0x18):
    poke(0x1A00 if v & 1 == 0 else 0x1A01, v)   # $1A00 and $1A01 are the same data port
lda_a(0x1A02); result("port 0 base after 8 writes", 0x08)
port(1, 0x000000, inc=1, ctl=0x11)
map4000(0x41)
for i in range(8):
    lda_a(0x4000 + 0x0123 * i)                  # any address in the bank
    if i in (0, 3, 7):
        result(f"bank $41 read {i}", 0x10 + i)

# 3. The top of the 2 MB, and the base wrapping at 21 bits
port(2, 0x1FFFFF)
poke(0x1A20, 0xC3)
port(3, 0x1FFFFF)
lda_a(0x1A31); result("RAM $1FFFFF through port 3", 0xC3)
port(3, 0xE00000)                               # bits 23:21 ignored: RAM 0
lda_a(0x1A30); result("base $E00000 is RAM 0", 0x10)

# 4. Base + offset, no stepping; then the offset added to the base by $1AxA
port(2, 0x000000, ofs=0x0004, ctl=0x02)
lda_a(0x1A20); result("base 0 + offset 4", 0x14)
lda_a(0x1A20); result("no auto-increment", 0x14)
poke(0x1A2A, 0x00)
lda_a(0x1A22); result("base after $1A2A", 0x04)
port(2, 0x000006, ofs=0xFFFE, ctl=0x0A)        # signed offset -2
lda_a(0x1A20); result("base 6 + offset -2", 0x14)

# 5. Banks $40-$43 write too: port 3 at RAM $100000, written through bank $43
port(3, 0x100000, inc=1, ctl=0x11)
map4000(0x43)
poke(0x4000, 0x5A); poke(0x5FFF, 0xA5)
port(0, 0x100000, inc=1, ctl=0x11)
lda_a(0x1A00); result("RAM $100000 through bank $43", 0x5A)
lda_a(0x1A00); result("RAM $100001 through bank $43", 0xA5)

# 6. The 32-bit register: $00000081 << 7, then rotated right 8
for i, v in enumerate((0x81, 0x00, 0x00, 0x00)):
    poke(0x1AE0 + i, v)
poke(0x1AE4, 0x07)
lda_a(0x1AE0); result("shift left 7, byte 0", 0x80)
lda_a(0x1AE1); result("shift left 7, byte 1", 0x40)
poke(0x1AE5, 0x08)                              # -8: rotate right 8
lda_a(0x1AE3); result("rotate right 8, byte 3", 0x80)
lda_a(0x1AE0); result("rotate right 8, byte 0", 0x40)

# 7. The rest of the map is unchanged: the HuCard below bank $40 and above $43, the CD
#    interface's signature
map4000(0x3F); lda_a(0x4000); result("bank $3F is the HuCard", 0x78)
map4000(0x44); lda_a(0x4000); result("bank $44 is the HuCard", 0x78)
lda_a(0x18C1); result("CD signature $18C1", 0xAA)

lda_i(0xA5); sta_a(0x2100)
label("done")
emit(0x4C, labels["done"] & 0xFF, labels["done"] >> 8)

rom = bytearray([0xFF] * 0x2000)
rom[:len(code)] = code
rom[0x1FFE] = labels["reset"] & 0xFF
rom[0x1FFF] = labels["reset"] >> 8
assert len(code) < 0x1FF0 and len(results) <= 0x100

out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).with_name("tg16_arcade_test.hex")
with open(out, "w") as f:
    f.write("@0000\n")
    for i in range(0, len(rom), 16):
        f.write(" ".join(f"{b:02X}" for b in rom[i:i + 16]) + "\n")
with open(out.with_suffix(".exp"), "w") as f:
    for name, v in results:
        f.write(f"{v:02X} // {name}\n")
print(f"{out}: {len(code)} bytes of code, {len(results)} results")
