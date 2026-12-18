#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Build tg16_sgx_test.hex: an 8 KB HuCard for tg16_sgx_sys_tb (FEAT-050).

Usage: tg16_sgx_test.py [OUT.hex]   (default: tg16_sgx_test.hex beside this script)

Run on tg16 with SGX_ENA, once with the switch at SuperGrafx (i_sgx = 1) and once at PC
Engine (i_sgx = 0). The program maps bank $FF (I/O) at $0000 and work RAM ($F8) at $2000,
tests the 32 KB of work RAM, writes and reads both VDCs' VRAM through $0000-$0003 and
$0010-$0013, the HuC6202's registers at $0008-$000F, ST0/ST1/ST2 sent to VDC 2 by $000E,
and the video page's 32-byte repeat. Each result goes to work RAM from $2000 on; at the
end it writes $A5 to $2100. This script writes tg16_sgx_test.exp (SuperGrafx mode) and
tg16_sgx_test_pce.exp (PC Engine mode), one hex value a line; "100" means not compared.
"""
import sys
from pathlib import Path

ORG = 0xE000
code = bytearray()
labels = {}
results = []                                    # (name, SuperGrafx byte, PC Engine byte)


def emit(*bs):
    code.extend(bs)


def label(name):
    labels[name] = ORG + len(code)


def lda_i(v): emit(0xA9, v & 0xFF)
def lda_a(a): emit(0xAD, a & 0xFF, a >> 8)
def sta_a(a): emit(0x8D, a & 0xFF, a >> 8)
def tam(mask): emit(0x53, mask)                 # TAM #mask: MPRs in mask = A
def nops(n=4): emit(*([0xEA] * n))
def st0(v): emit(0x03, v & 0xFF)
def st1(v): emit(0x13, v & 0xFF)
def st2(v): emit(0x23, v & 0xFF)


def poke(a, v):
    lda_i(v); sta_a(a)


def map4000(bank):                              # MPR2
    lda_i(bank); tam(0x04)


def vdc_reg(base, reg, value):
    """Set a VDC register through base+0 (select), +2 (low), +3 (high)."""
    poke(base, reg); poke(base + 2, value & 0xFF); poke(base + 3, value >> 8)


def vram_write(base, adr, value):
    vdc_reg(base, 0x00, adr)                    # MAWR
    vdc_reg(base, 0x02, value)                  # VWR
    nops()


def vram_read(base, adr, name, sgx, pce):
    vdc_reg(base, 0x01, adr)                    # MARR: reads ahead
    nops(8)
    poke(base, 0x02)
    lda_a(base + 2); result(f"{name} low", sgx & 0xFF, pce & 0xFF)
    lda_a(base + 3); result(f"{name} high", sgx >> 8, pce >> 8)
    nops(8)


def result(name, sgx, pce):
    """Store A as the next result (None: not compared in that mode)."""
    sta_a(0x2000 + len(results))
    results.append((name, sgx, pce))


label("reset")
emit(0x78)                                      # SEI
emit(0xD4)                                      # CSH
emit(0xA2, 0xFF, 0x9A)                          # LDX #$FF; TXS
lda_i(0xFF); tam(0x01)                          # $0000: I/O
lda_i(0xF8); tam(0x02)                          # $2000: work RAM

# 1. Work RAM: 32 KB, four banks of their own (in both modes)
poke(0x3FFF, 0x11)                              # $F8:$1FFF
map4000(0xF9); poke(0x4000, 0x5A)
map4000(0xFB); poke(0x5FFF, 0xA5)
map4000(0xF9); lda_a(0x4000); result("WRAM $F9:$0000", 0x5A, 0x5A)
map4000(0xFB); lda_a(0x5FFF); result("WRAM $FB:$1FFF", 0xA5, 0xA5)
lda_a(0x3FFF); result("WRAM $F8:$1FFF kept", 0x11, 0x11)

# 2. Each VDC's VRAM (in PC Engine mode $0010 is VDC 1 too)
vram_write(0x0000, 0x0000, 0x1234)
vram_write(0x0010, 0x0000, 0x5678)
vram_read(0x0000, 0x0000, "VDC 1 VRAM[0]", 0x1234, 0x5678)
vram_read(0x0010, 0x0000, "VDC 2 VRAM[0]", 0x5678, 0x5678)

# 3. The HuC6202's registers
poke(0x0008, 0xA5); lda_a(0x0008); result("$0008 reads back", 0xA5, None)
poke(0x000B, 0xFF); lda_a(0x000B); result("$000B keeps bits 1:0", 0x03, None)
lda_a(0x000F); result("$000F reads 0", 0x00, None)
lda_a(0x0018); result("$0018 reads $FF", 0xFF, None)
poke(0x0008, 0x11); poke(0x000B, 0x00)          # back to the reset values

# 4. ST0/ST1/ST2 to VDC 2 with $000E bit 0
vram_write(0x0000, 0x0010, 0x1111)
poke(0x000E, 0x01)
st0(0x00); st1(0x10); st2(0x00)                 # MAWR = $0010
st0(0x02); st1(0xCD); st2(0xAB)                 # VWR = $ABCD
nops()
poke(0x000E, 0x00)
lda_a(0x000E); result("$000E reads 0", 0x00, None)
vram_read(0x0010, 0x0010, "VDC 2 VRAM[$10] by ST", 0xABCD, 0xABCD)
vram_read(0x0000, 0x0010, "VDC 1 VRAM[$10] untouched", 0x1111, 0xABCD)

# 5. The page repeats every 32 bytes: $0030 is VDC 2 (PC Engine mode: VDC 1)
vram_read(0x0030, 0x0000, "VDC 2 VRAM[0] at $0030", 0x5678, 0x5678)

# 6. A picture through both VDCs (not a result: tg16_sgx_sys_tb samples the pixels after
#    $2100): each VDC's 32 x 32 BAT points at tile $100, filled with colour 1; VDC 1's in
#    palette 1, VDC 2's in palette 2; the background on. Then the HuC6202: window 1 $100
#    dots wide shows VDC 1, the rest VDC 2. (PC Engine mode: all of it went to VDC 1,
#    which shows palette 2 alone.)
def fill(base, adr, value, count):
    """Write count words of value from VRAM adr (count a multiple of 256)."""
    vdc_reg(base, 0x00, adr)
    poke(base, 0x02)
    emit(0xA0, (count // 256) & 0xFF)           # LDY #pages
    lbl = f"fill{len(code)}"
    label(lbl + "_y")
    emit(0xA2, 0x00)                            # LDX #0
    label(lbl + "_x")
    lda_i(value & 0xFF); sta_a(base + 2)
    lda_i(value >> 8); sta_a(base + 3)
    emit(0xCA)                                  # DEX
    off = labels[lbl + "_x"] - (ORG + len(code) + 2)
    emit(0xD0, off & 0xFF)                      # BNE x
    emit(0x88)                                  # DEY
    off = labels[lbl + "_y"] - (ORG + len(code) + 2)
    emit(0xD0, off & 0xFF)                      # BNE y


for base, pal in ((0x0000, 1), (0x0010, 2)):
    fill(base, 0x0000, (pal << 12) | 0x100, 1024)   # the BAT
    fill(base, 0x1000, 0x00FF, 256)                 # tile $100: plane 0 set (and past it)
    vdc_reg(base, 0x08, 0x0000)                     # BYR
    vdc_reg(base, 0x05, 0x0080)                     # CR: background on
fill(0x0000, 0x1008, 0x0000, 256)               # planes 2-3 of tile $100 clear (colour 1)
fill(0x0010, 0x1008, 0x0000, 256)
for index, grb in ((0x011, 0x038), (0x021, 0x1C0)):  # VCE: palette 1 colour 1 red, 2 green
    poke(0x0402, index & 0xFF); poke(0x0403, index >> 8)
    poke(0x0404, grb & 0xFF); poke(0x0405, grb >> 8)
poke(0x000A, 0x00); poke(0x000B, 0x01)          # window 1: $100 dots
poke(0x0009, 0x21)                              # outside: VDC 2; window 1 only: VDC 1

poke(0x2100, 0xA5)
label("done")
emit(0x4C, labels["done"] & 0xFF, labels["done"] >> 8)

rom = bytearray([0xFF] * 0x2000)
rom[:len(code)] = code
rom[0x1FFE] = labels["reset"] & 0xFF
rom[0x1FFF] = labels["reset"] >> 8
assert len(code) < 0x1FF0 and len(results) <= 0x100

out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).with_name("tg16_sgx_test.hex")
with open(out, "w") as f:
    f.write("@0000\n")
    for i in range(0, len(rom), 16):
        f.write(" ".join(f"{b:02X}" for b in rom[i:i + 16]) + "\n")
for suffix, col in ((".exp", 1), ("_pce.exp", 2)):
    with open(out.with_name(out.stem + suffix), "w") as f:
        for r in results:
            v = r[col]
            f.write(("100" if v is None else f"{v:03X}") + f" // {r[0]}\n")
print(f"{out}: {len(code)} bytes of code, {len(results)} results")
