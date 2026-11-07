#!/usr/bin/env python3
"""Original demo cartridge for the board, or any LoROM image, as Quartus and simulation memory files.

Usage: snes_demo_rom.py OUT_MIF OUT_HEX [ROM.sfc]   (without a ROM: the demo)

The demo shows eight color bars and a sprite that moves across them, and plays a tone through the
APU: enough to see the picture, the sprites, the CPU and the sound working. The sprite creeps right
by itself. On pad 1, Right and Left speed it up and reverse it, Up and Down move it; on pad 2, Right
speeds it up more. At startup it also reads pad 1 by hand through $4016, into WRAM $10/$11.
"""
import sys

ROM_BYTES = 1 << 18
BASE = 0x8000
BAR_COLORS = [0x7FFF, 0x03FF, 0x7FE0, 0x03E0, 0x7C1F, 0x001F, 0x7C00, 0x1084]   # {B,G,R}
SPRITE_COLOR = 0x4210
SPRITE_Y = 104
PITCH = 0x0800                  # 32 kHz x $0800 / $1000 / 16 samples: 1 kHz


class Asm:
    def __init__(self):
        self.code = bytearray()
        self.labels = {}
        self.fixups = []

    def here(self):
        return BASE + len(self.code)

    def label(self, name):
        self.labels[name] = self.here()

    def b(self, *values):
        self.code += bytes(values)

    def lda(self, v):
        self.b(0xA9, v)

    def sta(self, adr):
        self.b(0x8D, adr & 0xFF, adr >> 8)

    def stz(self, adr):
        self.b(0x9C, adr & 0xFF, adr >> 8)

    def poke(self, adr, v):
        self.lda(v)
        self.sta(adr)

    def branch(self, opcode, name):
        self.b(opcode, 0)
        self.fixups.append((len(self.code) - 1, name, 1))

    def word_of(self, opcode, name):
        self.b(opcode, 0, 0)
        self.fixups.append((len(self.code) - 2, name, 2))

    def finish(self):
        for pos, name, size in self.fixups:
            target = self.labels[name]
            if size == 1:
                d = target - (BASE + pos + 1)
                assert -128 <= d <= 127, name
                self.code[pos] = d & 0xFF
            else:
                self.code[pos] = target & 0xFF
                self.code[pos + 1] = target >> 8


# The S-SMP program: sets the DSP and plays one looping sine block on voice 0. $0200 is its home.
SPC_BASE = 0x0200
SPC_DIR = 0x0300
SPC_BRR = 0x0310
BRR_SINE = [0xC3, 0x13, 0x45, 0x54, 0x31, 0xFD, 0xCB, 0xBC, 0xDF]   # Shift 12, loop and end


def spc_program():
    """mov $f2,#reg ; mov $f3,#value ... then stop."""
    regs = [(0x6C, 0x20), (0x5D, SPC_DIR >> 8), (0x00, 0x40), (0x01, 0x40), (0x02, PITCH & 0xFF),
            (0x03, PITCH >> 8), (0x04, 0x00), (0x05, 0x00), (0x07, 0x7F), (0x0C, 0x7F), (0x1C, 0x7F),
            (0x2C, 0x00), (0x3C, 0x00), (0x4D, 0x00), (0x3D, 0x00), (0x2D, 0x00), (0x5C, 0x00), (0x4C, 0x01)]
    prog = bytearray()
    for r, v in regs:
        prog += bytes((0x8F, r, 0xF2, 0x8F, v, 0xF3))
    prog += bytes((0x2F, 0xFE))     # Stay here
    return prog


def demo():
    a = Asm()
    a.b(0x78, 0x18, 0xFB)                       # sei; clc; xce: native mode
    a.b(0xC2, 0x10)                             # rep #$10: X and Y 16 bits
    a.b(0xE2, 0x20)                             # sep #$20: A 8 bits
    a.b(0xA2, 0xFF, 0x1F, 0x9A)                 # ldx #$1FFF; txs
    a.poke(0x2100, 0x8F)                        # Forced blank
    a.poke(0x4200, 0x00)
    a.poke(0x420C, 0x00)
    # Pad 1 by hand: latch, then sixteen reads of $4016, first bit ending at the top.
    a.poke(0x4016, 0x01)
    a.stz(0x4016)
    a.b(0xA2, 0x10, 0x00)                       # ldx #16
    a.label('manual')
    a.b(0xAD, 0x16, 0x40)                       # lda $4016
    a.b(0x4A)                                   # lsr a
    a.b(0x26, 0x10, 0x26, 0x11)                 # rol $10; rol $11
    a.b(0xCA); a.branch(0xD0, 'manual')
    # Mode 0, BG1 tilemap at word $0400 and tiles at $0000
    a.poke(0x2105, 0x00)
    a.poke(0x2107, 0x04)
    a.poke(0x210B, 0x00)
    a.stz(0x210D); a.stz(0x210D)
    a.stz(0x210E); a.stz(0x210E)
    a.poke(0x2115, 0x80)
    # Tile 0 is blank and tile 1 solid in color 1; the second word of tile data stays zero.
    a.stz(0x2116); a.stz(0x2117)
    a.b(0xA2, 0x08, 0x00)                       # ldx #8
    a.label('tile0')
    a.stz(0x2118); a.stz(0x2119)
    a.b(0xCA); a.branch(0xD0, 'tile0')
    a.b(0xA2, 0x08, 0x00)
    a.label('tile1')
    a.poke(0x2118, 0xFF); a.stz(0x2119)
    a.b(0xCA); a.branch(0xD0, 'tile1')
    # The tilemap: 32 x 32, each column of four in one palette, so eight bars.
    a.stz(0x2116); a.poke(0x2117, 0x04)
    a.b(0xA0, 0x20, 0x00)                       # ldy #32 rows
    a.label('rows')
    a.b(0xA2, 0x00, 0x00)                       # ldx #0
    a.label('cols')
    a.poke(0x2118, 0x01)                        # Tile 1
    a.b(0x8A)                                   # txa
    a.b(0x29, 0x1C)                             # and #$1C: palette is bits 12:10 of the entry
    a.sta(0x2119)
    a.b(0xE8, 0xE0, 0x20, 0x00)                 # inx; cpx #32
    a.branch(0xD0, 'cols')
    a.b(0x88); a.branch(0xD0, 'rows')
    # Colors: each palette's color 1, and the sprite's
    a.stz(0x2121)
    for i, c in enumerate(BAR_COLORS):
        a.poke(0x2121, i * 4 + 1)
        a.poke(0x2122, c & 0xFF)
        a.poke(0x2122, c >> 8)
    a.poke(0x2121, 0x81)
    a.poke(0x2122, SPRITE_COLOR & 0xFF)
    a.poke(0x2122, SPRITE_COLOR >> 8)
    # Sprite tile 2 at word $1000 (OBJ base 1), 8 x 8, solid in color 1
    a.poke(0x2101, 0x01)
    a.stz(0x2116); a.poke(0x2117, 0x20)
    a.b(0xA2, 0x08, 0x00)
    a.label('objtile')
    a.poke(0x2118, 0xFF); a.stz(0x2119)
    a.b(0xCA); a.branch(0xD0, 'objtile')
    # Every sprite off the picture except sprite 0
    a.stz(0x2102); a.stz(0x2103)
    a.b(0xA2, 0x00, 0x00)
    a.label('hide')
    a.stz(0x2104)
    a.poke(0x2104, 0xE0)
    a.stz(0x2104); a.stz(0x2104)
    a.b(0xE8, 0xE0, 0x80, 0x00)
    a.branch(0xD0, 'hide')
    a.b(0xA2, 0x20, 0x00)
    a.label('hitable')
    a.stz(0x2104)
    a.b(0xCA); a.branch(0xD0, 'hitable')
    a.poke(0x212C, 0x11)                        # BG1 and OBJ on the main screen
    # Upload the sound over the boot ROM's protocol
    a.label('wait_aa')
    a.b(0xAD, 0x40, 0x21, 0xC9, 0xAA)           # lda $2140; cmp #$AA
    a.branch(0xD0, 'wait_aa')
    prog = spc_program()
    image = {SPC_BASE + i: v for i, v in enumerate(prog)}
    for i, v in enumerate((SPC_BRR & 0xFF, SPC_BRR >> 8, SPC_BRR & 0xFF, SPC_BRR >> 8)):
        image[SPC_DIR + i] = v
    for i, v in enumerate(BRR_SINE):
        image[SPC_BRR + i] = v
    # One block: start at the lowest address, covering all three pieces.
    end = max(image) + 1
    block = [image.get(SPC_BASE + i, 0) for i in range(end - SPC_BASE)]
    a.poke(0x2142, SPC_BASE & 0xFF)
    a.poke(0x2143, SPC_BASE >> 8)
    a.poke(0x2141, 0x01)
    a.poke(0x2140, 0xCC)
    a.label('kick')
    a.b(0xAD, 0x40, 0x21, 0xC9, 0xCC)
    a.branch(0xD0, 'kick')
    a.b(0xA2, 0x00, 0x00)                       # ldx #0
    a.label('send')
    a.word_of(0xBD, 'block')                    # lda block,x
    a.sta(0x2141)
    a.b(0x8A)                                   # txa
    a.sta(0x2140)
    a.label('echo')
    a.b(0xCD, 0x40, 0x21)                       # cmp $2140
    a.branch(0xD0, 'echo')
    a.b(0xE8, 0xE0, len(block) & 0xFF, len(block) >> 8)
    a.branch(0xD0, 'send')
    a.poke(0x2142, SPC_BASE & 0xFF)
    a.poke(0x2143, SPC_BASE >> 8)
    a.stz(0x2141)
    a.lda((len(block) + 1) & 0xFF)
    a.sta(0x2140)
    a.poke(0x2100, 0x0F)                        # Picture on
    # Main loop: move the sprite once a frame. $00 is its X, $01 its Y, $02/$03 the pads.
    a.b(0xA9, 0x00)                             # lda #0
    a.b(0x85, 0x00)                             # sta $00
    a.b(0xA9, SPRITE_Y, 0x85, 0x01)             # lda #Y; sta $01
    a.poke(0x4200, 0x01)                        # Auto-read the pads
    a.label('frame')
    a.label('in_vb')
    a.b(0xAD, 0x12, 0x42, 0x30); a.code += b'\xFB'   # lda $4212; bmi: wait for the end of V-blank
    a.label('wait_vb')
    a.b(0xAD, 0x12, 0x42, 0x10); a.code += b'\xFB'   # lda $4212; bpl: wait for V-blank
    a.label('joy_start')                        # Auto-read starts just after V-blank does
    a.b(0xAD, 0x12, 0x42, 0x4A); a.branch(0x90, 'joy_start')    # lda $4212; lsr a; bcc
    a.label('joy_busy')
    a.b(0xAD, 0x12, 0x42, 0x4A); a.branch(0xB0, 'joy_busy')     # lda $4212; lsr a; bcs
    a.b(0xAD, 0x19, 0x42, 0x85, 0x02)           # lda $4219; sta $02: pad 1, B Y Sel St U D L R
    a.b(0xAD, 0x1B, 0x42, 0x85, 0x03)           # lda $421B; sta $03: pad 2
    a.b(0xE6, 0x00)                             # inc $00
    a.b(0xA5, 0x02, 0x29, 0x01); a.branch(0xF0, 'no_r')
    a.b(0xE6, 0x00, 0xE6, 0x00)
    a.label('no_r')
    a.b(0xA5, 0x02, 0x29, 0x02); a.branch(0xF0, 'no_l')
    a.b(0xC6, 0x00, 0xC6, 0x00)
    a.label('no_l')
    a.b(0xA5, 0x02, 0x29, 0x08); a.branch(0xF0, 'no_u')
    a.b(0xC6, 0x01)
    a.label('no_u')
    a.b(0xA5, 0x02, 0x29, 0x04); a.branch(0xF0, 'no_d')
    a.b(0xE6, 0x01)
    a.label('no_d')
    a.b(0xA5, 0x03, 0x29, 0x01); a.branch(0xF0, 'no_p2')
    a.b(0xE6, 0x00, 0xE6, 0x00, 0xE6, 0x00, 0xE6, 0x00)
    a.label('no_p2')
    a.stz(0x2102); a.stz(0x2103)
    a.b(0xA5, 0x00)                             # lda $00
    a.sta(0x2104)
    a.b(0xA5, 0x01)                             # lda $01
    a.sta(0x2104)
    a.stz(0x2104)                               # Tile 0 of the sprite pages
    a.poke(0x2104, 0x30)                        # Priority 3: in front of BG1
    a.branch(0x80, 'frame')
    a.label('block')
    a.code += bytes(block)
    a.finish()
    rom = bytearray(ROM_BYTES)
    rom[0:len(a.code)] = a.code
    # Bank 0's vectors: reset to the start, every other one to a return
    rom[0x7FFC] = BASE & 0xFF
    rom[0x7FFD] = BASE >> 8
    return rom


def main():
    if len(sys.argv) > 3:
        data = open(sys.argv[3], 'rb').read()
        assert len(data) <= ROM_BYTES, f"{len(data)} bytes do not fit {ROM_BYTES}"
        # Mirror to the memory's size, as a real cartridge's address lines do
        size = 1
        while size < len(data):
            size *= 2
        data = data + bytes(size - len(data))
        rom = bytearray((data * (ROM_BYTES // size))[:ROM_BYTES])
    else:
        rom = demo()
    with open(sys.argv[1], 'w') as m:
        m.write(f"DEPTH = {ROM_BYTES};\nWIDTH = 8;\nADDRESS_RADIX = HEX;\nDATA_RADIX = HEX;\nCONTENT BEGIN\n")
        for i, v in enumerate(rom):
            m.write(f"{i:05X} : {v:02X};\n")
        m.write("END;\n")
    with open(sys.argv[2], 'w') as h:
        h.write("\n".join(f"{v:02x}" for v in rom) + "\n")


if __name__ == "__main__":
    main()
