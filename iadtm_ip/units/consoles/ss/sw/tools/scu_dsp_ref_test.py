#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Checks of scu_dsp_ref.py and scu_dsp_asm.py (Saturn Gate 4 step 5, make scu_dsp_ref).

1. The manual's three sample programs (the DSP assembler appendix), as printed but for
   the translation's stray blanks, give the results they state: sample 1 copies RAM0 to
   RAM1; 2a and 2b compute 2 x 3 + 4 x 5 = 26 into RAM2; sample 3 adds a translation to
   three rows of a 3 x 4 matrix (checked against the arithmetic done here).
2. Encodings: instruction words built by hand from the bit layouts of manual 4.5 equal
   what the assembler gives, and disassemble back to the same text.
3. Each instruction, directed: the ALU operations with their flags, the X, Y and D1
   buses, the multiplier, MVI with every condition, JMP and its delay slot, BTM, LPS,
   END/ENDI, the CT counters, DMA both ways with its add values and DMAH, the program
   control port and the data RAM ports.
Prints one line per group and the count; exits 1 on the first failure's group end.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scu_dsp_asm import AsmError, assemble  # noqa: E402
from scu_dsp_ref import Dsp, disasm, sx  # noqa: E402

checks = 0
fails = 0


def check(ok, what):
    global checks, fails
    checks += 1
    if not ok:
        fails += 1
        print(f"FAIL {what}")


def run(src, setup=None, limit=10000):
    d = Dsp()
    d.load(assemble(src))
    if setup:
        setup(d)
    d.start(0)
    d.run(limit)
    return d


# ---------------------------------------------------------------------------------------
# 1. The manual's samples
# ---------------------------------------------------------------------------------------
SAMPLE1 = """
COPY_SIZE = 12          ; copy size
RAM0_ADR = $00          ; copy source address
RAM1_ADR = $00          ; copy destination address
        MOV RAM0_ADR,CT0
        MOV RAM1_ADR,CT1
        MOV COPY_SIZE-1,LOP
        LPS
        MOV MC0,MC1
        ENDI
"""

SAMPLE2A = """
RAM0_ADR = $00
RAM1_ADR = $00
RAM2_ADR = $00
        MOV RAM0_ADR,CT0
        MOV RAM1_ADR,CT1
        MVI #2,MC0
        MVI #3,MC1
        MVI #4,MC0
        MVI #5,MC1
        MOV RAM0_ADR,CT0
        MOV RAM1_ADR,CT1
        MOV RAM2_ADR,CT2
        MOV MC0,X
        MOV MC1,Y
        MOV MUL,P
        MOV MC0,X
        MOV MC1,Y
        CLR A
        AD2 MOV ALU,A
        MOV MUL,P
        AD2 MOV ALL,MC2
        ENDI
"""

SAMPLE2B = """
RAM0_ADR = $00
RAM1_ADR = $00
RAM2_ADR = $00
        MOV RAM0_ADR,CT0
        MOV RAM1_ADR,CT1
        MVI #2,MC0
        MVI #3,MC1
        MVI #4,MC0
        MVI #5,MC1
        MOV RAM0_ADR,CT0
        MOV RAM1_ADR,CT1
        MOV MC0,X MOV MC1,Y MOV RAM2_ADR,CT2
        MOV MC0,X MOV MUL,P MOV MC1,Y CLR A
        AD2 MOV MUL,P MOV ALU,A
        AD2 MOV ALL,MC2
        ENDI
"""

# Sample 3 as printed loads x, y, z with "DMA D0,MC0,#$02"; three words are read
# after it, so the count here is 3 (decision I: a count is the number of words).
SAMPLE3 = """
DATA_TOP = $10000>>2    ; external memory address in 4-byte units
MAT_SIZE = $0C
RAM0_ADR = $00
RAM1_ADR = $00
RAM2_ADR = $00
        MVI DATA_TOP,RA0
        MOV RAM0_ADR,CT0
        DMA D0,MC0,#$03
        MOV RAM2_ADR,CT2
        MOV RAM1_ADR,CT1
        MOV MAT_SIZE-1,LOP
        LPS
        MOV MC2,MC1
WAITING:
        JMP T0,WAITING
        MOV RAM0_ADR,CT0
        MOV RAM1_ADR,CT1
        MOV MC0,X MOV MC1,Y
        MOV MC0,X MOV MUL,P MOV MC1,Y CLR A
        AD2 MOV MC0,X MOV MUL,P MOV MC1,Y MOV ALU,A MOV RAM0_ADR,CT0
        AD2 MOV MUL,P MOV MC1,Y MOV ALU,A MOV #1,RX
        AD2 MOV MC0,X MOV MUL,P MOV MC1,Y MOV ALU,A MOV RAM2_ADR+3,CT2
        AD2 MOV MC0,X MOV MUL,P MOV MC1,Y CLR A MOV ALL,MC2
        AD2 MOV MC0,X MOV MUL,P MOV MC1,Y MOV ALU,A MOV RAM0_ADR,CT0
        AD2 MOV MUL,P MOV MC1,Y MOV ALU,A MOV #1,RX
        AD2 MOV MC0,X MOV MUL,P MOV MC1,Y MOV ALU,A MOV RAM2_ADR+7,CT2
        AD2 MOV MC0,X MOV MUL,P MOV MC1,Y CLR A MOV ALL,MC2
        AD2 MOV MC0,X MOV MUL,P MOV MC1,Y MOV ALU,A MOV RAM0_ADR,CT0
        AD2 MOV MUL,P MOV MC1,Y MOV ALU,A MOV #1,RX
        AD2 MOV MUL,P MOV ALU,A MOV RAM2_ADR+11,CT2
        AD2 MOV ALL,MC2
        ENDI
"""


def samples():
    d = run(SAMPLE1, lambda d: d.md[0].__setitem__(slice(0, 64), [0x1000 + i for i in range(64)]))
    check(d.md[1][:12] == [0x1000 + i for i in range(12)] and d.md[1][12] == 0,
          f"sample 1: RAM1 {d.md[1][:13]}")
    check(d.e == 1 and d.ex == 0, "sample 1: ENDI sets E, clears EX")
    for name, src in (("2a", SAMPLE2A), ("2b", SAMPLE2B)):
        d = run(src)
        check(d.md[2][0] == 26, f"sample {name}: RAM2[0] = {d.md[2][0]}, expected 26")
    m = [[3, -5, 7, 100], [11, 13, -17, -200], [19, 23, 29, 300]]
    x, y, z = 4, -6, 9

    def setup(d):
        for i, v in enumerate((x, y, z, 0x7777)):
            d._ext_write(0x10000 + 4 * i, v & 0xFFFF_FFFF, 4)
        for r in range(3):
            for c in range(4):
                d.md[2][4 * r + c] = m[r][c] & 0xFFFF_FFFF
    d = run(SAMPLE3, setup)
    for r in range(3):
        want = m[r][3] + m[r][0] * x + m[r][1] * y + m[r][2] * z
        got = sx(d.md[2][4 * r + 3], 32)
        check(got == want, f"sample 3: row {r} column 3 = {got}, expected {want}")
        check([sx(v, 32) for v in d.md[2][4 * r:4 * r + 3]] == m[r][:3],
              f"sample 3: row {r} columns 0-2 changed")
    check(d.md[0][:3] == [x, y & 0xFFFF_FFFF, z], "sample 3: the DMA's three words")
    print("check dsp_samples: samples 1, 2a, 2b, 3")


# ---------------------------------------------------------------------------------------
# 2. Encodings from manual 4.5's layouts
# ---------------------------------------------------------------------------------------
def enc():
    cases = [
        ("NOP", 0x0000_0000),
        ("AND", 0x01 << 26), ("OR", 0x02 << 26), ("XOR", 0x03 << 26), ("ADD", 0x04 << 26),
        ("SUB", 0x05 << 26), ("AD2", 0x06 << 26), ("SR", 0x08 << 26), ("RR", 0x09 << 26),
        ("SL", 0x0A << 26), ("RL", 0x0B << 26), ("RL8", 0x0F << 26),
        ("MOV MC0,X", 0b100100 << 20), ("MOV M3,X", 0b100011 << 20),
        ("MOV MUL,P", 0b010000 << 20), ("MOV MC2,P", 0b011110 << 20),
        ("MOV MC1,Y", 0b100101 << 14), ("CLR A", 0b001000 << 14),
        ("MOV ALU,A", 0b010000 << 14), ("MOV M2,A", 0b011010 << 14),
        ("MOV #-1,LOP", (0b01 << 12) | (0b1010 << 8) | 0xFF),
        ("MOV #5,CT3", (0b01 << 12) | (0b1111 << 8) | 5),
        ("MOV MC3,RX", (0b11 << 12) | (0b0100 << 8) | 0b0111),
        ("MOV ALL,MC2", (0b11 << 12) | (0b0010 << 8) | 0b1001),
        ("MOV ALH,PL", (0b11 << 12) | (0b0101 << 8) | 0b1010),
        ("AD2 MOV MC0,X MOV MUL,P MOV MC1,Y MOV ALU,A MOV #1,RX",
         (6 << 26) | (0b110100 << 20) | (0b110101 << 14) | (1 << 12) | (4 << 8) | 1),
        ("MVI #-1,MC1", (2 << 30) | (1 << 26) | 0x1FF_FFFF),
        ("MVI #$10,PC", (2 << 30) | (12 << 26) | 0x10),
        ("MVI #5,MC1,Z", (2 << 30) | (1 << 26) | (1 << 25) | (0b100001 << 19) | 5),
        ("MVI #5,RA0,NT0", (2 << 30) | (6 << 26) | (1 << 25) | (0b001000 << 19) | 5),
        ("MVI #-2,LOP,NZS", (2 << 30) | (10 << 26) | (1 << 25) | (0b000011 << 19) | 0x7FFFE),
        ("JMP 10", (0xD << 28) | 10),
        ("JMP NZ,10", (0xD << 28) | (1 << 25) | (0b000001 << 19) | 10),
        ("JMP T0,3", (0xD << 28) | (1 << 25) | (0b101000 << 19) | 3),
        ("JMP ZS,3", (0xD << 28) | (1 << 25) | (0b100011 << 19) | 3),
        ("BTM", 0xE000_0000), ("LPS", 0xE800_0000), ("END", 0xF000_0000),
        ("ENDI", 0xF800_0000),
        ("DMA D0,M0,#2", (0xC << 28) | (1 << 15) | 2),
        ("DMA0 D0,M2,#2", (0xC << 28) | (2 << 8) | 2),
        ("DMAH D0,PR,#8", (0xC << 28) | (1 << 15) | (1 << 14) | (4 << 8) | 8),
        ("DMA4 M1,D0,#16", (0xC << 28) | (3 << 15) | (1 << 12) | (1 << 8) | 16),
        ("DMA64 M3,D0,#1", (0xC << 28) | (7 << 15) | (1 << 12) | (3 << 8) | 1),
        ("DMA D0,M1,MC3", (0xC << 28) | (1 << 15) | (1 << 13) | (1 << 8) | 7),
        ("DMAH2 M0,D0,M1", (0xC << 28) | (2 << 15) | (1 << 14) | (1 << 13) | (1 << 12) | 1),
    ]
    for text, want in cases:
        try:
            got = assemble(f"        {text}\n")[0]
        except AsmError as e:
            check(False, f"encoding {text}: {e}")
            continue
        check(got == want, f"encoding {text}: {got:08x}, expected {want:08x}")
        back = assemble(f"        {disasm(got)}\n")[0]
        check(back == got, f"disassembly of {text}: {disasm(got)} -> {back:08x}")
    for bad in ("MOV MC0,MUL", "DMA2 D0,M0,#1", "MVI #1,TOP", "JMP XX,1", "AND OR",
                "MOV MC0,X MOV MC1,P", "MOV #300,RX"):
        try:
            assemble(f"        {bad}\n")
            check(False, f"assembler took {bad}")
        except AsmError:
            check(True, "")
    print(f"check dsp_encoding: {len(cases)} instructions, round trip, 7 refused")


# ---------------------------------------------------------------------------------------
# 3. Directed checks
# ---------------------------------------------------------------------------------------
def alu_case(op, acl, pl, ach=0, ph=0):
    """Run one ALU op with MOV ALU,A; return the DSP."""
    d = Dsp()
    d.load(assemble(f"        {op} MOV ALU,A\n        END\n"))
    d.acl, d.pl, d.ach, d.ph = acl, pl, ach, ph
    d.start(0)
    d.run()
    return d


def alu():
    t = [  # op, acl, pl, ach, ph, (ach, acl), s z c, v
        ("AND", 0xF0F0_1234, 0x0FF0_FF00, 7, 0, (7, 0x00F0_1200), (0, 0, 0), 0),
        ("OR", 0x8000_0000, 1, 0, 0, (0, 0x8000_0001), (1, 0, 0), 0),
        ("XOR", 0x1234_5678, 0x1234_5678, 0, 0, (0, 0), (0, 1, 0), 0),
        ("ADD", 0xFFFF_FFFF, 1, 0, 0, (0, 0), (0, 1, 1), 0),
        ("ADD", 0x7FFF_FFFF, 1, 0, 0, (0, 0x8000_0000), (1, 0, 0), 1),
        ("SUB", 5, 7, 0, 0, (0, 0xFFFF_FFFE), (1, 0, 1), 0),
        ("SUB", 0x8000_0000, 1, 0, 0, (0, 0x7FFF_FFFF), (0, 0, 0), 1),
        ("AD2", 0xFFFF_FFFF, 1, 0x0001, 0, (0x0002, 0), (0, 0, 0), 0),
        ("AD2", 0xFFFF_FFFF, 1, 0xFFFF, 0, (0, 0), (0, 1, 1), 0),
        ("AD2", 0xFFFF_FFFF, 0, 0x7FFF, 0, (0x7FFF, 0xFFFF_FFFF), (0, 0, 0), 0),
        ("AD2", 0, 0, 0x7FFF, 0x0001, (0x8000, 0), (1, 0, 0), 1),
        ("SR", 0x8000_0003, 0, 0, 0, (0, 0xC000_0001), (1, 0, 1), 0),
        ("RR", 0x0000_0001, 0, 0, 0, (0, 0x8000_0000), (1, 0, 1), 0),
        ("SL", 0x8000_0001, 0, 0, 0, (0, 0x0000_0002), (0, 0, 1), 0),
        ("RL", 0x8000_0000, 0, 0, 0, (0, 0x0000_0001), (0, 0, 1), 0),
        ("RL8", 0x0100_0080, 0, 0, 0, (0, 0x0000_8001), (0, 0, 1), 0),
        ("RL8", 0x00FF_0000, 0, 0, 0, (0, 0xFF00_0000), (1, 0, 0), 0),
    ]
    for op, acl, pl, ach, ph, res, szc, v in t:
        d = alu_case(op, acl, pl, ach, ph)
        check((d.ach, d.acl) == res, f"alu {op} {acl:08x},{pl:08x}: {d.ach:04x}{d.acl:08x}")
        check((d.s, d.z, d.c) == szc and d.v == v,
              f"alu {op} {acl:08x},{pl:08x}: szcv {d.s}{d.z}{d.c}{d.v}, expected {szc} {v}")
    # NOP leaves the flags; V stays set until PPAF is read
    d = Dsp()
    d.load(assemble("        ADD\n        NOP MOV ALU,A\n        ADD\n        END\n"))
    d.acl, d.pl = 0x7FFF_FFFF, 1
    d.start(0)
    d.step()
    check(d.v == 1 and d.s == 1, "alu: ADD overflow sets V")
    d.step()
    check(d.v == 1 and d.s == 1 and (d.ach, d.acl) == (0, 0x7FFF_FFFF),
          "alu: NOP keeps flags, MOV ALU,A of a NOP is A")
    d.pl = 0
    d.step()
    check(d.v == 1 and d.s == 0, "alu: V sticky, S follows")
    check((d.ppaf_read() >> 19) & 1 == 1 and d.v == 0, "ppaf: read shows V, then clears it")
    print(f"check dsp_alu: {len(t)} operations")


def buses():
    src = """
        MVI #-3,MC0
        MVI #7,MC1
        MVI #$123456,MC2
        MOV #0,CT0
        MOV #0,CT1
        MOV #0,CT2
        MOV MC0,X MOV M1,Y            ; RX = -3, RY = 7; CT0 + 1, CT1 kept
        MOV MUL,P MOV M2,A            ; P = -21 (48 bits), A = H'123456
        MOV M1,P CLR A MOV ALH,MC3    ; P = 7 (sign-extended), A = 0
        END
"""
    d = run(src)
    check(d.rx == 0xFFFF_FFFD and d.ry == 7, f"buses: RX {d.rx:08x} RY {d.ry:08x}")
    check(d.ct[:3] == [1, 0, 0], f"buses: CT {d.ct}")
    check((d.ph, d.pl) == (0, 7) and (d.ach, d.acl) == (0, 0), "buses: MOV M1,P and CLR A")
    check(d.md[3][0] == 0x0000_0012, f"buses: ALH of A=H'123456 is {d.md[3][0]:08x}")
    d = run("""
        MVI #-21,MC0
        MOV #0,CT0
        MOV M0,P MOV M0,A
        END
""")
    check((d.ph, d.pl, d.ach, d.acl) == (0xFFFF, 0xFFFF_FFEB, 0xFFFF, 0xFFFF_FFEB),
          "buses: MOV [s],P and MOV [s],A sign-extend into PH and ACH")
    # the multiplier: signed, the low 48 bits of 64
    for a, b in ((3, 7), (-3, 7), (0x7FFF_FFFF, 0x7FFF_FFFF), (-0x8000_0000, -0x8000_0000),
                 (0x12345, -0x6789A)):
        d = Dsp()
        d.load(assemble("        MOV MUL,P\n        END\n"))
        d.rx, d.ry = a & 0xFFFF_FFFF, b & 0xFFFF_FFFF
        d.start(0)
        d.run()
        p = (a * b) & 0xFFFF_FFFF_FFFF
        check((d.ph, d.pl) == (p >> 32, p & 0xFFFF_FFFF), f"mul {a} x {b}")
    # D1: every destination; a CT written in the same instruction as its MC wins
    d = run("""
        MOV #-2,RX
        MOV #3,PL
        MOV #4,RA0
        MOV #5,WA0
        MOV #6,LOP
        MOV #7,TOP
        MOV #63,CT1
        MVI #11,MC1
        MVI #12,MC1                   ; CT1 63 -> 0 -> 1: wraps
        MOV #10,CT0
        MOV MC0,Y MOV #20,CT0         ; CT0 = 20, not 11
        END
""")
    check(d.rx == 0xFFFF_FFFE and d.pl == 3 and d.ra0 == 4 and d.wa0 == 5 and d.lop == 6 and
          d.top == 7, "d1: register destinations")
    check(d.md[1][63] == 11 and d.md[1][0] == 12 and d.ct[1] == 1, "d1: CT wraps at 64")
    check(d.ct[0] == 20, f"d1: CT0 {d.ct[0]}, the write over the increment")
    # one RAM read on two buses at once: both see the same word, CT + 1 once
    d = run("""
        MVI #9,MC2
        MVI #8,MC2
        MOV #0,CT2
        MOV MC2,X MOV MC2,Y MOV MC2,MC3
        END
""")
    check(d.rx == 9 and d.ry == 9 and d.md[3][0] == 9 and d.ct[2] == 1,
          "buses: X, Y and D1 read one word, CT + 1 once")
    print("check dsp_buses: X, Y, D1, multiplier, CT")


def control():
    # MVI conditions against every flag setting
    conds = {"Z": lambda s, z, c, t: z, "NZ": lambda s, z, c, t: not z,
             "S": lambda s, z, c, t: s, "NS": lambda s, z, c, t: not s,
             "C": lambda s, z, c, t: c, "NC": lambda s, z, c, t: not c,
             "T0": lambda s, z, c, t: t, "NT0": lambda s, z, c, t: not t,
             "ZS": lambda s, z, c, t: z or s, "NZS": lambda s, z, c, t: not (z or s)}
    n = 0
    for name, f in conds.items():
        for bits in range(16):
            s, z, c, t = bits & 1, (bits >> 1) & 1, (bits >> 2) & 1, (bits >> 3) & 1
            for kind in ("MVI", "JMP"):
                d = Dsp()
                if kind == "MVI":
                    d.load(assemble(f"        MVI #77,RX,{name}\n        END\n"))
                else:
                    d.load(assemble(f"        JMP {name},3\n        MOV #1,PL\n"
                                    "        MOV #2,RX\n        END\n"))
                d.s, d.z, d.c, d.t0 = s, z, c, t
                d.start(0)
                d.run()
                if kind == "MVI":
                    check((d.rx == 77) == bool(f(s, z, c, t)), f"MVI {name} szct {s}{z}{c}{t}")
                else:
                    check(d.pl == 1 and (d.rx == 2) != bool(f(s, z, c, t)),
                          f"JMP {name} szct {s}{z}{c}{t}")
                n += 1
    # JMP: the delay slot runs; END stops with PC after it
    d = run("""
        JMP SKIP
        MOV #1,RX                     ; the delay slot
        MOV #2,RX
SKIP:   MOV #3,PL
        END
        MOV #4,PL
""")
    check(d.rx == 1 and d.pl == 3 and d.pc == 5 and d.ex == 0, "jmp: delay slot; END's PC")
    # BTM: a loop of LOP + 1 passes, the instruction after BTM in each
    d = run("""
        MOV #BODY,TOP
        MOV #3,LOP
BODY:   MVI #1,MC0
        BTM
        MOV #1,MC1                    ; the slot after BTM, and the way out
        END
""")
    check(d.md[0][:5] == [1, 1, 1, 1, 0] and d.ct[1] == 4 and d.lop == 0,
          f"btm: {d.md[0][:5]} CT1 {d.ct[1]}, expected four passes and four slots")
    d = run("""
        MOV #2,LOP
        MVI #SUB,PC                   ; TOP = 2
        MOV #0,CT0
        MOV #1,PL                     ; after the return
        END
SUB:    MVI #7,MC0
        BTM                           ; back to TOP: LOP 2 -> 1
        MVI #8,MC0                    ; the slot
""")
    check(d.md[0][:3] == [7, 8, 0] and d.ct[0] == 0 and d.pl == 1 and d.lop == 1,
          f"subroutine: RAM0 {d.md[0][:3]} CT0 {d.ct[0]} LOP {d.lop}")
    # LPS: the next instruction LOP + 1 times; LOP 0 once
    for lop in (0, 1, 5, 63):
        d = run(f"""
        MOV #0,CT0
        MVI #{lop},LOP
        LPS
        MVI #1,MC0
        MOV #9,RX
        END
""")
        check(d.ct[0] == (lop + 1) & 63 and d.rx == 9 and d.lop == 0,
              f"lps {lop}: CT0 {d.ct[0]}, LOP {d.lop}")
    # END and ENDI, PPAF and the end interrupt
    d = run("        END\n")
    check(d.e == 0 and d.ex == 0 and d.pc == 1, "end: no E")
    d = Dsp()
    d.load(assemble("        NOP\n        ENDI\n"))
    d.start(0)
    d.step()
    check(d.end_irq == 0, "endi: no interrupt yet")
    d.step()
    check(d.end_irq == 1 and d.e == 1 and d.ex == 0, "endi: interrupt, E, EX 0")
    v = d.ppaf_read()
    check((v >> 18) & 1 == 1 and (v >> 16) & 1 == 0 and v & 0xFF == 2 and d.e == 0,
          f"ppaf: {v:08x} shows E and the PC, then E clears")
    print(f"check dsp_control: {n} conditions, JMP, BTM, subroutine, LPS, END, ENDI")


def dma():
    def ext(d, base, words):
        for i, v in enumerate(words):
            d._ext_write(base + 4 * i, v, 4)
    # D0 -> RAM, add 1 and 0; RA0 and the CT end where the transfer did
    d = Dsp()
    ext(d, 0x0600_0100, [0x11, 0x22, 0x33, 0x44])
    d.load(assemble("""
        MVI #$6000100>>2,RA0
        MOV #5,CT1
        DMA D0,M1,#3
        MOV #0,CT2
        DMA0 D0,M2,#2
        END
"""))
    d.start(0)
    d.run()
    check(d.md[1][5:8] == [0x11, 0x22, 0x33] and d.ct[1] == 8, "dma: D0 -> RAM1, CT1 + 3")
    check(d.md[2][:2] == [0x44, 0x44] and (d.ra0 << 2) & 0x07FF_FFFF == 0x0600_010C,
          f"dma: add 0 reads one address twice; RA0 {d.ra0:x}")
    # RAM -> D0 to WRAM-H with add 2 (longwords); DMAH keeps WA0
    d = Dsp()
    d.md[0][:4] = [0xA0A0_A0A0, 0xB1B1_B1B1, 0xC2C2_C2C2, 0xD3D3_D3D3]
    d.load(assemble("""
        MVI #$6000200>>2,WA0
        MOV #0,CT0
        DMA2 M0,D0,#3
        MOV #3,CT0
        DMAH1 M0,D0,#1
        END
"""))
    d.start(0)
    d.run()
    got = [d._ext_read(0x0600_0200 + 8 * i) for i in range(3)]
    check(got == [0xA0A0_A0A0, 0xB1B1_B1B1, 0xC2C2_C2C2], f"dma: add 2 to WRAM-H {got}")
    check(d._ext_read(0x0600_0218) == 0xD3D3_D3D3 and (d.wa0 << 2) & 0x07FF_FFFF == 0x0600_0218 and
          d.tn0 == 1, "dma: DMAH keeps WA0 and TN0")
    # RAM -> D0 on the B-bus: two 16-bit halves, add 4 -> halves 8 bytes apart
    d = Dsp()
    d.md[3][:2] = [0x1111_2222, 0x3333_4444]
    d.load(assemble("""
        MVI #$5C00000>>2,WA0
        DMA4 M3,D0,#2
        END
"""))
    d.start(0)
    d.run()
    halves = {a: (d.ext.get(a, 0) << 8) | d.ext.get(a + 1, 0) for a in range(0x05C0_0000, 0x05C0_0020, 2)}
    want = {0x05C0_0000: 0x1111, 0x05C0_0008: 0x2222, 0x05C0_0010: 0x3333, 0x05C0_0018: 0x4444}
    check(all(halves[a] == want.get(a, 0) for a in halves), f"dma: B-bus halves {halves}")
    # the count from RAM; the program RAM as destination
    d = Dsp()
    ext(d, 0x0600_0300, [0xF800_0000, 0x1234])
    d.load(assemble("""
        MVI #2,MC0
        MOV #0,CT0
        MVI #$6000300>>2,RA0
        DMA D0,M1,MC0                 ; count 2 from RAM0[0], CT0 + 1
        END
"""))
    d.start(0)
    d.run()
    check(d.md[1][:2] == [0xF800_0000, 0x1234] and d.ct[0] == 1, "dma: count from MC0")
    d = Dsp()
    ext(d, 0x0600_0400, [0x0000_1000 | (1 << 12) | (4 << 8) | 0x5A, 0xF800_0000])  # MOV #$5A,RX; ENDI
    d.load(assemble("""
        MVI #$6000400>>2,RA0
        DMA D0,PR,#2
        MVI #0,PC
        NOP
"""))
    d.start(0)
    d.run()
    check(d.rx == 0x5A and d.e == 1, "dma: a program loaded into program RAM and run")
    print("check dsp_dma: both ways, add values, DMAH, B-bus halves, count from RAM, program RAM")


def ports():
    d = Dsp()
    d.ppaf_write(1 << 15 | 0x10)                    # LE: PC = H'10
    for k in range(3):
        d.ppd_write(0x1000 | (4 << 8) | k)          # MOV #k,RX
    check(d.pc == 0x13 and d.prg[0x10:0x13] == [0x1400, 0x1401, 0x1402], "ppd: loads from LE's PC")
    d.pda_write(0xC5)                               # RAM3, address 5
    d.pdd_write(0xAAAA)
    d.pdd_write(0xBBBB)
    d.pda_write(0xC5)
    check(d.pdd_read() == 0xAAAA and d.pdd_read() == 0xBBBB and d.md[3][5:7] == [0xAAAA, 0xBBBB],
          "pda/pdd: write and read back, the address + 1")
    d.prg[0x13] = 0xF800_0000
    d.ppaf_write(1 << 15 | 0x10)
    d.ppaf_write(1 << 16)                           # EX: start
    d.run()
    check(d.rx == 2 and d.e == 1, "ppaf: EX starts at the loaded PC")
    d.ppaf_write(1 << 15 | 0x20)
    d.ppaf_write(1 << 16 | 1 << 15 | 0x30)          # LE ignored while running? (not running)
    check(d.pc == 0x30, "ppaf: LE while stopped")
    d.ppaf_write(1 << 16)
    d.ppaf_write(1 << 15 | 0x40)                    # running: LE ignored, EX 0 stops
    check(d.pc == 0x30 and d.ex == 0, "ppaf: EX 0 stops; LE ignored while running")
    print("check dsp_ports: PPAF, PPD, PDA, PDD")


def main():
    samples()
    enc()
    alu()
    buses()
    control()
    dma()
    ports()
    if fails:
        print(f"scu_dsp_ref: {fails} of {checks} checks failed")
        return 1
    print(f"scu_dsp_ref: {checks} checks, PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
