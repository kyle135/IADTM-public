#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""MC68000 instruction execution times (the datasheet, Gate 13) and the measurement
programs that check the core against them.

The times are the M68000 User's Manual section 8 tables, in CPU clocks, for one
execution of one instruction including the fetch of the next instruction's first word.
A `Case` is a body of assembly (one execution of the instruction under test, plus any
helper whose own time is known) and its expected clocks. timing_regression.py wraps each
case as

        <setup>                 (not timed)
        body                    (context)
        MARK
        body
        MARK
        body
        body
        MARK

and takes T = (M2 - M1) - (M1 - M0): whatever the marks cost cancels, and so does the
neighbour effect, leaving the time of one execution.
"""

from __future__ import annotations

from dataclasses import dataclass, field

# Effective address calculation: clocks to fetch the extension words, compute the address
# and read a byte/word (bw) or long (l) operand (the table's "(n/m)" read counts aside).
EA_BW = {"Dn": 0, "An": 0, "(An)": 4, "(An)+": 4, "-(An)": 6, "d16(An)": 8, "d8(An,Xn)": 10,
         "abs.W": 8, "abs.L": 12, "d16(PC)": 8, "d8(PC,Xn)": 10, "#": 4}
EA_L = {"Dn": 0, "An": 0, "(An)": 8, "(An)+": 8, "-(An)": 10, "d16(An)": 12, "d8(An,Xn)": 14,
        "abs.W": 12, "abs.L": 16, "d16(PC)": 12, "d8(PC,Xn)": 14, "#": 8}
ALL_KINDS = ["Dn", "An", "(An)", "(An)+", "-(An)", "d16(An)", "d8(An,Xn)", "abs.W", "abs.L",
             "d16(PC)", "d8(PC,Xn)", "#"]
MEM_KINDS = ["(An)", "(An)+", "-(An)", "d16(An)", "d8(An,Xn)", "abs.W", "abs.L"]   # alterable memory
CTL_KINDS = ["(An)", "d16(An)", "d8(An,Xn)", "abs.W", "abs.L", "d16(PC)", "d8(PC,Xn)"]  # control
DATA_ALT = ["Dn"] + MEM_KINDS
SIZES = ["b", "w", "l"]

# MOVE: the source's base time plus what the destination adds.
MOVE_SRC_BW = {"Dn": 4, "An": 4, "(An)": 8, "(An)+": 8, "-(An)": 10, "d16(An)": 12, "d8(An,Xn)": 14,
               "abs.W": 12, "abs.L": 16, "d16(PC)": 12, "d8(PC,Xn)": 14, "#": 8}
MOVE_SRC_L = {"Dn": 4, "An": 4, "(An)": 12, "(An)+": 12, "-(An)": 14, "d16(An)": 16, "d8(An,Xn)": 18,
              "abs.W": 16, "abs.L": 20, "d16(PC)": 16, "d8(PC,Xn)": 18, "#": 12}
MOVE_DST_BW = {"Dn": 0, "An": 0, "(An)": 4, "(An)+": 4, "-(An)": 4, "d16(An)": 8, "d8(An,Xn)": 10,
               "abs.W": 8, "abs.L": 12}
MOVE_DST_L = {"Dn": 0, "An": 0, "(An)": 8, "(An)+": 8, "-(An)": 8, "d16(An)": 12, "d8(An,Xn)": 14,
              "abs.W": 12, "abs.L": 16}


def ea(kind: str, size: str) -> int:
    return (EA_L if size == "l" else EA_BW)[kind]


def move_clocks(src: str, dst: str, size: str) -> int:
    if size == "l":
        return MOVE_SRC_L[src] + MOVE_DST_L[dst]
    return MOVE_SRC_BW[src] + MOVE_DST_BW[dst]


@dataclass
class Case:
    name: str
    body: list[str]
    clocks: int
    setup: list[str] = field(default_factory=list)
    exact: bool = True            # False: the datasheet gives a maximum, so only <= is checked
    pcd: str = "$01020304"        # the long the PC-relative operands (.pcd) read


def sr_source(kind: str, value: str = "$2700") -> tuple[list[str], str, str]:
    """Setup, operand and PC-relative data that make a source read as `value` (a MOVE
    <ea>,SR needs $2700 to stay supervisor; CHK needs a bound above the register)."""
    fill: list[str] = []
    pcd = value + value[1:]
    if kind == "Dn":
        fill = [f"move.w #{value},d1"]
    elif kind in ("(An)", "(An)+"):
        fill = [f"move.w #{value},{2 * i}(a0)" for i in range(6)]
    elif kind == "-(An)":
        fill = [f"move.w #{value},-{2 * i + 2}(a2)" for i in range(6)]
    elif kind in ("d16(An)", "d8(An,Xn)"):
        fill = [f"move.w #{value},$10(a4)"]
    elif kind == "abs.W":
        fill = [f"move.w #{value},($7800).w"]
    elif kind == "abs.L":
        fill = [f"move.w #{value},(SCRATCH+$900).l"]
    operand = f"#{value}" if kind == "#" else opnd(kind, "s", "w")
    return fill, operand, pcd


MARK_ADR = "$F00010"
SETUP_COMMON = [
    "move.w #0,(IRQ0_LEVEL).l",          # cancel any request a masked-interrupt case left armed
    "lea (SCRATCH+$200).l,a0", "lea (SCRATCH+$400).l,a1", "lea (SCRATCH+$600).l,a2",
    "lea (SCRATCH+$800).l,a3", "lea (SCRATCH+$A00).l,a4",
    "moveq #0,d4", "moveq #5,d1", "moveq #7,d2", "moveq #3,d3",
]


def opnd(kind: str, role: str, size: str = "w") -> str:
    src = role == "s"
    imm = {"b": "#$12", "w": "#$1234", "l": "#$12345678"}[size]
    return {"Dn": "d1" if src else "d2", "An": "a5", "(An)": "(a0)" if src else "(a1)",
            "(An)+": "(a0)+" if src else "(a1)+", "-(An)": "-(a2)" if src else "-(a3)",
            "d16(An)": "$10(a4)", "d8(An,Xn)": "$10(a4,d4.w)", "abs.W": "($7800).w",
            "abs.L": "(SCRATCH+$900).l", "d16(PC)": ".pcd(pc)", "d8(PC,Xn)": ".pcd(pc,d4.w)",
            "#": imm}[kind]


def sx(size: str) -> str:
    return "." + size


def cases_move() -> list[Case]:
    out = []
    for size in SIZES:
        for src in ALL_KINDS:
            if src == "An" and size == "b":
                continue
            for dst in ["Dn", "An"] + MEM_KINDS:
                if dst == "An" and size == "b":
                    continue
                op = "movea" if dst == "An" else "move"
                out.append(Case(f"{op}{sx(size)} {src},{dst}",
                                [f"{op}{sx(size)} {opnd(src, 's', size)},{opnd(dst, 'd', size)}"],
                                move_clocks(src, dst, size)))
    return out


def alu_to_dn(op: str, size: str, kind: str) -> int:
    if op == "cmp":
        return (4 + ea(kind, size)) if size != "l" else 6 + ea(kind, "l")
    if size == "l":
        return (8 if kind in ("Dn", "An", "#") else 6) + ea(kind, "l")
    return 4 + ea(kind, size)


def cases_alu() -> list[Case]:
    out = []
    for op in ["add", "sub", "and", "or", "cmp"]:
        for size in SIZES:
            for kind in ALL_KINDS:
                if kind == "An" and (size == "b" or op in ("and", "or")):
                    continue
                out.append(Case(f"{op}{sx(size)} {kind},Dn",
                                [f"{op}{sx(size)} {opnd(kind, 's', size)},d2"], alu_to_dn(op, size, kind)))
            if op == "cmp":
                continue
            for kind in MEM_KINDS:
                base = 12 if size == "l" else 8
                out.append(Case(f"{op}{sx(size)} Dn,{kind}", [f"{op}{sx(size)} d1,{opnd(kind, 'd', size)}"],
                                base + ea(kind, size)))
    for size in SIZES:                              # EOR Dn,<ea>
        out.append(Case(f"eor{sx(size)} Dn,Dn", [f"eor{sx(size)} d1,d2"], 8 if size == "l" else 4))
        for kind in MEM_KINDS:
            out.append(Case(f"eor{sx(size)} Dn,{kind}", [f"eor{sx(size)} d1,{opnd(kind, 'd', size)}"],
                            (12 if size == "l" else 8) + ea(kind, size)))
    for op in ["adda", "suba", "cmpa"]:             # <ea>,An
        for size in ["w", "l"]:
            for kind in ALL_KINDS:
                if op == "cmpa":
                    base = 6
                elif size == "w":
                    base = 8
                else:
                    base = 8 if kind in ("Dn", "An", "#") else 6
                out.append(Case(f"{op}{sx(size)} {kind},An", [f"{op}{sx(size)} {opnd(kind, 's', size)},a5"],
                                base + ea(kind, size)))
    return out


def cases_immediate() -> list[Case]:
    out = []
    for op in ["addi", "subi", "andi", "ori", "eori", "cmpi"]:
        for size in SIZES:
            imm = {"b": "#$12", "w": "#$1234", "l": "#$12345678"}[size]
            if op == "cmpi":
                reg = 14 if size == "l" else 8
                mem = 12 if size == "l" else 8
            else:
                reg = 16 if size == "l" else 8
                mem = 20 if size == "l" else 12
            out.append(Case(f"{op}{sx(size)} #,Dn", [f"{op}{sx(size)} {imm},d2"], reg))
            for kind in MEM_KINDS:
                out.append(Case(f"{op}{sx(size)} #,{kind}", [f"{op}{sx(size)} {imm},{opnd(kind, 'd', size)}"],
                                mem + ea(kind, size)))
    for op in ["addq", "subq"]:
        for size in SIZES:
            out.append(Case(f"{op}{sx(size)} #,Dn", [f"{op}{sx(size)} #3,d2"], 8 if size == "l" else 4))
            if size != "b":
                out.append(Case(f"{op}{sx(size)} #,An", [f"{op}{sx(size)} #3,a5"], 8))
            for kind in MEM_KINDS:
                out.append(Case(f"{op}{sx(size)} #,{kind}", [f"{op}{sx(size)} #3,{opnd(kind, 'd', size)}"],
                                (12 if size == "l" else 8) + ea(kind, size)))
    out.append(Case("moveq", ["moveq #9,d2"], 4))
    return out


def cases_single() -> list[Case]:
    out = []
    for op in ["clr", "neg", "negx", "not"]:
        for size in SIZES:
            out.append(Case(f"{op}{sx(size)} Dn", [f"{op}{sx(size)} d2"], 6 if size == "l" else 4))
            for kind in MEM_KINDS:
                out.append(Case(f"{op}{sx(size)} {kind}", [f"{op}{sx(size)} {opnd(kind, 'd', size)}"],
                                (12 if size == "l" else 8) + ea(kind, size)))
    for size in SIZES:
        out.append(Case(f"tst{sx(size)} Dn", [f"tst{sx(size)} d2"], 4))
        for kind in MEM_KINDS:
            out.append(Case(f"tst{sx(size)} {kind}", [f"tst{sx(size)} {opnd(kind, 'd', size)}"], 4 + ea(kind, size)))
    out.append(Case("nbcd Dn", ["nbcd d2"], 6))
    for kind in MEM_KINDS:
        out.append(Case(f"nbcd {kind}", [f"nbcd {opnd(kind, 'd', 'b')}"], 8 + ea(kind, "b")))
    out.append(Case("tas Dn", ["tas d2"], 4))
    for kind in MEM_KINDS:
        out.append(Case(f"tas {kind}", [f"tas {opnd(kind, 'd', 'b')}"], 10 + ea(kind, "b")))
    out.append(Case("scc Dn false", ["sf d2"], 4))
    out.append(Case("scc Dn true", ["st d2"], 6))
    for kind in MEM_KINDS:
        out.append(Case(f"scc {kind}", [f"st {opnd(kind, 'd', 'b')}"], 8 + ea(kind, "b")))
    out.append(Case("swap", ["swap d2"], 4))
    out.append(Case("ext.w", ["ext.w d2"], 4))
    out.append(Case("ext.l", ["ext.l d2"], 4))
    out.append(Case("exg Dn,Dn", ["exg d1,d2"], 6))
    out.append(Case("exg An,An", ["exg a4,a5"], 6))
    out.append(Case("exg Dn,An", ["exg d1,a5"], 6))
    out.append(Case("nop", ["nop"], 4))
    return out


def cases_shift() -> list[Case]:
    out = []
    for op in ["asl", "asr", "lsl", "lsr", "rol", "ror", "roxl", "roxr"]:
        for size in SIZES:
            base = 8 if size == "l" else 6
            for n in (1, 2, 8):
                out.append(Case(f"{op}{sx(size)} #{n},Dn", [f"{op}{sx(size)} #{n},d2"], base + 2 * n))
            for n in (0, 1, 5, 8, 37):             # count in a register, modulo 64
                out.append(Case(f"{op}{sx(size)} Dn({n}),Dn", [f"moveq #{n},d3", f"{op}{sx(size)} d3,d2"],
                                4 + base + 2 * (n % 64)))
        for kind in MEM_KINDS:
            out.append(Case(f"{op}.w {kind}", [f"{op}.w {opnd(kind, 'd', 'w')}"], 8 + ea(kind, "w")))
    return out


def cases_bit() -> list[Case]:
    out = []
    for op in ["btst", "bchg", "bclr", "bset"]:
        dyn_reg = {"btst": (6, 6), "bchg": (6, 8), "bclr": (8, 10), "bset": (6, 8)}[op]
        sta_reg = {"btst": (10, 10), "bchg": (10, 12), "bclr": (12, 14), "bset": (10, 12)}[op]
        for lo_hi, bit in ((0, 5), (1, 20)):
            out.append(Case(f"{op} Dn,Dn bit{bit}", [f"moveq #{bit},d3", f"{op} d3,d2"], 4 + dyn_reg[lo_hi]))
            out.append(Case(f"{op} #{bit},Dn", [f"{op} #{bit},d2"], sta_reg[lo_hi]))
        for kind in MEM_KINDS:
            out.append(Case(f"{op} Dn,{kind}", [f"{op} d3,{opnd(kind, 'd', 'b')}"],
                            (4 if op == "btst" else 8) + ea(kind, "b")))
            out.append(Case(f"{op} #n,{kind}", [f"{op} #3,{opnd(kind, 'd', 'b')}"],
                            (8 if op == "btst" else 12) + ea(kind, "b")))
        if op == "btst":
            for kind in ["d16(PC)", "d8(PC,Xn)"]:
                out.append(Case(f"btst #n,{kind}", [f"btst #3,{opnd(kind, 's', 'b')}"], 8 + ea(kind, "b")))
            for kind in ["d16(PC)", "d8(PC,Xn)", "#"]:
                out.append(Case(f"btst Dn,{kind}", [f"btst d3,{opnd(kind, 's', 'b')}"], 4 + ea(kind, "b")))
    return out


def cases_control() -> list[Case]:
    out = []
    # A branch lands past a run of NOPs, so the words read ahead are not the target's: the
    # destination really has to be fetched.
    skip = "dcb.w 6,$4E71"
    out.append(Case("bra.s", ["bra.s .t@@", skip, ".t@@:"], 10))
    out.append(Case("bra.w", ["bra.w .t@@", skip, ".t@@:"], 10))
    out.append(Case("bcc.s taken", ["beq.s .t@@", skip, ".t@@:"], 10, setup=["moveq #0,d3"]))
    out.append(Case("bcc.s not taken", ["beq.s .t@@", "nop", ".t@@:"], 8 + 4, setup=["moveq #1,d3"]))
    out.append(Case("bcc.w taken", ["beq.w .t@@", skip, ".t@@:"], 10, setup=["moveq #0,d3"]))
    out.append(Case("bcc.w not taken", ["beq.w .t@@", "nop", ".t@@:"], 12 + 4, setup=["moveq #1,d3"]))
    out.append(Case("dbcc cc true", ["dbt d3,.t@@", "nop", ".t@@:"], 12 + 4))
    out.append(Case("dbcc loop", ["dbf d3,.t@@", skip, ".t@@:"], 10, setup=["moveq #20,d3"]))
    out.append(Case("dbcc expired", ["moveq #0,d3", "dbf d3,.t@@", "nop", ".t@@:"], 4 + 14 + 4))
    jmp = {"(An)": 8, "d16(An)": 10, "d8(An,Xn)": 14, "abs.W": 10, "abs.L": 12, "d16(PC)": 10, "d8(PC,Xn)": 14}
    jsr = {"(An)": 16, "d16(An)": 18, "d8(An,Xn)": 22, "abs.W": 18, "abs.L": 20, "d16(PC)": 18, "d8(PC,Xn)": 22}
    lea = {"(An)": 4, "d16(An)": 8, "d8(An,Xn)": 12, "abs.W": 8, "abs.L": 12, "d16(PC)": 8, "d8(PC,Xn)": 12}
    pea = {"(An)": 12, "d16(An)": 16, "d8(An,Xn)": 20, "abs.W": 16, "abs.L": 20, "d16(PC)": 16, "d8(PC,Xn)": 20}
    target = {"(An)": ("(a5)", True), "d16(An)": ("0(a5)", True), "d8(An,Xn)": ("0(a5,d4.w)", True),
              "abs.W": ("(.t@@).w", False), "abs.L": ("(.t@@).l", False),
              "d16(PC)": (".t@@(pc)", False), "d8(PC,Xn)": (".t@@(pc,d4.w)", False)}
    for kind in CTL_KINDS:
        out.append(Case(f"lea {kind}", [f"lea {opnd(kind, 's')},a5"], lea[kind]))
        out.append(Case(f"pea {kind}", [f"pea {opnd(kind, 's')}"], pea[kind]))
        ea_text, needs_base = target[kind]
        helper = ["lea .t@@(pc),a5"] if needs_base else []
        out.append(Case(f"jmp {kind}", helper + [f"jmp {ea_text}", skip, ".t@@:"], jmp[kind] + (8 if needs_base else 0)))
        out.append(Case(f"jsr {kind}", helper + [f"jsr {ea_text}", skip, ".t@@:"], jsr[kind] + (8 if needs_base else 0)))
    out.append(Case("bsr.s + rts", ["bsr.s .l@@", "bra.s .e@@", ".l@@:", "rts", ".e@@:"], 18 + 16 + 10))
    out.append(Case("bsr.w + rts", ["bsr.w .l@@", "bra.s .e@@", ".l@@:", "rts", ".e@@:"], 18 + 16 + 10))
    out.append(Case("rtr", ["pea .t@@(pc)", "move.w d3,-(a7)", "rtr", skip, ".t@@:"], 16 + 8 + 20))
    out.append(Case("rte", ["pea .t@@(pc)", "move.w #$2700,-(a7)", "rte", skip, ".t@@:"], 16 + 12 + 20))
    out += cases_flow_prefix(skip)
    return out


# A change of flow onto an instruction of two words or more. The 68000 starts it with two
# words and reads the rest inside its own time; the core starts it with the whole prefix, so
# it has to win the difference back (until 2026-12-19 it did not: each took 4 clocks or more
# too many, which the NOP destinations above do not show).
def cases_flow_prefix(skip: str) -> list[Case]:
    out = []
    dest = {"2-word": ("move.b $10(a0),d0", 12), "3-word": ("move.b (SCRATCH).l,d0", 16),
            "3-word imm": ("move.l #$12345678,d0", 12), "4-word": ("move.w #$1234,(SCRATCH).l", 20),
            "5-word": ("move.l #$12345678,(SCRATCH).l", 28)}
    for name, (ins, t) in dest.items():
        out.append(Case(f"bra.s to {name}", ["bra.s .t@@", skip, ".t@@:", ins], 10 + t))
        out.append(Case(f"bcc.s taken to {name}", ["moveq #0,d3", "beq.s .t@@", skip, ".t@@:", ins], 4 + 10 + t))
        out.append(Case(f"jmp abs.L to {name}", ["jmp (.t@@).l", skip, ".t@@:", ins], 12 + t))
        out.append(Case(f"jsr (An) to {name}", ["lea .t@@(pc),a5", "jsr (a5)", skip, ".t@@:", ins], 8 + 16 + t))
        out.append(Case(f"rts to {name}", ["bsr.s .l@@", ins, "bra.s .e@@", ".l@@:", "rts", ".e@@:"],
                        18 + 16 + t + 10))
    # An exception's time also ends with two words of its handler read.
    for name, (ins, t) in {"1-word": ("nop", 4), **dest}.items():
        out.append(Case(f"trap + rte, handler {name}",
                        ["move.l #.h@@,($94).l", "trap #5", "bra.s .e@@", ".h@@:", ins, "rte", ".e@@:"],
                        28 + 34 + t + 20 + 10))
    # The traps an operand raises: CHK (38 clocks, or 40 for a negative register the bound
    # comparison passes, which it judges by the sign of bound - Dn alone) and a zero divide (38),
    # each plus the operand's EA time.
    def trapped(vector: int, ins: str) -> list[str]:
        return [f"move.l #.h@@,(${4 * vector:X}).l", ins, "bra.s .e@@", ".h@@:", "nop", "rte", ".e@@:"]
    for name, dn, bound, t in (("Dn > bound", "$200", "$100", 38), ("Dn < 0", "$FFFF", "$100", 40),
                               ("Dn < bound < 0", "$8000", "$FFFF", 40), ("bound < Dn < 0", "$FFFF", "$8000", 38),
                               ("Dn < 0, overflow", "$8001", "$7FFF", 38), ("Dn > bound, overflow", "$7FFF", "$8001", 38)):
        regs = [f"move.w #{dn},d2", f"move.w #{bound},d3", "move.w d3,(SCRATCH+$900).l"]
        out.append(Case(f"chk Dn traps, {name}", trapped(6, "chk d3,d2"), 28 + t + 4 + 20 + 10, setup=regs))
        out.append(Case(f"chk abs.L traps, {name}", trapped(6, "chk (SCRATCH+$900).l,d2"), 28 + t + 12 + 4 + 20 + 10, setup=regs))
    for op in ("divu", "divs"):
        regs = ["move.l #$12345,d2", "moveq #0,d3", "move.w d3,(SCRATCH+$900).l"]
        out.append(Case(f"{op} Dn by zero", trapped(5, f"{op} d3,d2"), 28 + 38 + 4 + 20 + 10, setup=regs))
        out.append(Case(f"{op} abs.L by zero", trapped(5, f"{op} (SCRATCH+$900).l,d2"), 28 + 38 + 12 + 4 + 20 + 10, setup=regs))
    out.append(Case("trapv traps", trapped(7, "ori #2,ccr\n        trapv"), 28 + 20 + 34 + 4 + 20 + 10))
    # A polling loop, as a program waits for an interrupt: the test and the branch, three times.
    out.append(Case("polling loop", ["moveq #2,d3", ".t@@:", "move.b (SCRATCH).l,d0", "dbf d3,.t@@"],
                    4 + 3 * 16 + 2 * 10 + 14))
    return out


MOVEM_POOL = ["d0", "d1", "d2", "d3", "d5", "d7", "a5", "a6"]


def cases_movem() -> list[Case]:
    out = []
    for size in ("w", "l"):
        mul = 8 if size == "l" else 4
        for n in (1, 3, 8):
            mask = "/".join(MOVEM_POOL[:n])
            for kind, base in (("(An)", 8), ("-(An)", 8), ("d16(An)", 12), ("d8(An,Xn)", 14), ("abs.W", 12),
                               ("abs.L", 16)):
                target = "-(a3)" if kind == "-(An)" else opnd(kind, "d")
                out.append(Case(f"movem{sx(size)} R,{kind} n={n}", [f"movem{sx(size)} {mask},{target}"],
                                base + mul * n))
            for kind, base in (("(An)", 12), ("(An)+", 12), ("d16(An)", 16), ("d8(An,Xn)", 18), ("abs.W", 16),
                               ("abs.L", 20), ("d16(PC)", 16), ("d8(PC,Xn)", 18)):
                out.append(Case(f"movem{sx(size)} {kind},R n={n}", [f"movem{sx(size)} {opnd(kind, 's')},{mask}"],
                                base + mul * n))
    return out


def cases_multi() -> list[Case]:
    out = []
    for size in SIZES:
        out.append(Case(f"addx{sx(size)} Dn,Dn", [f"addx{sx(size)} d1,d2"], 8 if size == "l" else 4))
        out.append(Case(f"subx{sx(size)} Dn,Dn", [f"subx{sx(size)} d1,d2"], 8 if size == "l" else 4))
        out.append(Case(f"addx{sx(size)} -(An),-(An)", [f"addx{sx(size)} -(a2),-(a3)"], 30 if size == "l" else 18))
        out.append(Case(f"subx{sx(size)} -(An),-(An)", [f"subx{sx(size)} -(a2),-(a3)"], 30 if size == "l" else 18))
        out.append(Case(f"cmpm{sx(size)}", [f"cmpm{sx(size)} (a0)+,(a1)+"], 20 if size == "l" else 12))
    out.append(Case("abcd Dn,Dn", ["abcd d1,d2"], 6))
    out.append(Case("sbcd Dn,Dn", ["sbcd d1,d2"], 6))
    out.append(Case("abcd -(An),-(An)", ["abcd -(a2),-(a3)"], 18))
    out.append(Case("sbcd -(An),-(An)", ["sbcd -(a2),-(a3)"], 18))
    return out


def cases_misc() -> list[Case]:
    out = []
    out.append(Case("andi #,ccr", ["andi #$1f,ccr"], 20))
    out.append(Case("ori #,ccr", ["ori #0,ccr"], 20))
    out.append(Case("eori #,ccr", ["eori #0,ccr"], 20))
    out.append(Case("andi #,sr", ["andi #$f8ff,sr"], 20))
    out.append(Case("ori #,sr", ["ori #0,sr"], 20))
    out.append(Case("eori #,sr", ["eori #0,sr"], 20))
    for kind in ALL_KINDS:
        if kind == "An":
            continue
        fill_chk, operand_chk, pcd_chk = sr_source(kind, "$0100")
        out.append(Case(f"chk {kind}", [f"chk {operand_chk},d2"], 10 + ea(kind, "w"), setup=fill_chk, pcd=pcd_chk))
        out.append(Case(f"move {kind},ccr", [f"move {opnd(kind, 's', 'w')},ccr"], 12 + ea(kind, "w")))
        fill, operand, pcd = sr_source(kind)
        out.append(Case(f"move {kind},sr", [f"move {operand},sr"], 12 + ea(kind, "w"), setup=fill, pcd=pcd))
    out.append(Case("move sr,Dn", ["move sr,d2"], 6))
    for kind in MEM_KINDS:
        out.append(Case(f"move sr,{kind}", [f"move sr,{opnd(kind, 'd', 'w')}"], 8 + ea(kind, "w")))
    out.append(Case("move a,usp", ["move a5,usp"], 4))
    out.append(Case("move usp,a", ["move usp,a5"], 4))
    out.append(Case("trapv no trap", ["trapv"], 4))
    out.append(Case("link+unlk", ["link a5,#-4", "unlk a5"], 16 + 12))
    out.append(Case("movep.w Dn,(d,An)", ["movep.w d1,4(a1)"], 16))
    out.append(Case("movep.w (d,An),Dn", ["movep.w 4(a1),d2"], 16))
    out.append(Case("movep.l Dn,(d,An)", ["movep.l d1,4(a1)"], 24))
    out.append(Case("movep.l (d,An),Dn", ["movep.l 4(a1),d2"], 24))
    return out


def mulu_clocks(src: int) -> int:
    return 38 + 2 * bin(src & 0xFFFF).count("1")


def muls_clocks(src: int) -> int:
    src &= 0xFFFF
    return 38 + 2 * bin((src ^ (src << 1)) & 0xFFFF).count("1")


def divu_clocks(dividend: int, divisor: int) -> int:
    """J. Cwik's cycle-exact DIVU (unsigned 32 / 16); the overflow case is 10 clocks."""
    mask = 0xFFFFFFFF
    if (dividend >> 16) >= divisor:
        return 10
    mcycles, hdivisor, dvd = 38, divisor << 16, dividend
    for _ in range(15):
        carry = dvd & 0x80000000
        dvd = (dvd << 1) & mask
        if carry:
            dvd = (dvd - hdivisor) & mask
        else:
            mcycles += 2
            if dvd >= hdivisor:
                dvd = (dvd - hdivisor) & mask
                mcycles -= 1
    return mcycles * 2


def divs_clocks(dividend: int, divisor: int) -> int:
    """The same for DIVS (signed 32 / 16); the pre-check overflow is 16 or 18 clocks."""
    mcycles = 6 + (1 if dividend < 0 else 0)
    if (abs(dividend) >> 16) >= abs(divisor):
        return (mcycles + 2) * 2
    aquot = abs(dividend) // abs(divisor)
    mcycles += 55
    if divisor >= 0:
        mcycles += -1 if dividend >= 0 else 1
    for _ in range(15):
        if not aquot & 0x8000:
            mcycles += 1
        aquot = (aquot << 1) & 0xFFFF
    return mcycles * 2


def cases_muldiv() -> list[Case]:
    out = []
    for op, fn in ("mulu", mulu_clocks), ("muls", muls_clocks):
        for kind in ALL_KINDS:
            if kind == "An":
                continue
            values = [0x0000, 0xFFFF, 0x5555, 0xAAAA, 0x8000, 0x0001, 0x1234] if kind == "Dn" else [0x1234]
            for v in values:
                fill, operand, pcd = sr_source(kind, f"${v:04X}")
                out.append(Case(f"{op} {kind} [{v:04X}]", [f"{op} {operand},d2"],
                                fn(v) + ea(kind, "w"), setup=fill, pcd=pcd))
    unsigned = [(100, 7), (0x12345678, 0x2345), (0x12345678, 0x1234), (0x7FFFFFFF, 0x8000),
                (0xFFFFFFFF, 0xFFFF), (0x0000FFFF, 1), (0xFFFEFFFF, 0xFFFF), (1, 1), (0xFFFF0000, 0xFFFF)]
    signed = [(100, 7), (-100, 7), (100, -7), (-100, -7), (0x7FFFFFFF, 2), (-32768 * 3, 3),
              (0x00007FFF, -1), (-0x80000000, 1), (0x12345678, 0x2345), (-0x12345678, 0x2345),
              (0x00FF1234, -0x123), (-0x00FF1234, 0x123), (32767, 1), (-32768, 1), (65535, 1)]
    for op, fn, pairs in (("divu", divu_clocks, unsigned), ("divs", divs_clocks, signed)):
        for dividend, divisor in pairs:
            fill, operand, pcd = sr_source("Dn", f"${divisor & 0xFFFF:04X}")
            out.append(Case(f"{op} Dn [{dividend & 0xFFFFFFFF:08X}/{divisor & 0xFFFF:04X}]",
                            ["move.l d6,d2", f"{op} {operand},d2"], 4 + fn(dividend, divisor),
                            setup=fill + [f"move.l #${dividend & 0xFFFFFFFF:08X},d6"], pcd=pcd))
        for kind in ALL_KINDS:
            if kind in ("An", "Dn"):
                continue
            fill, operand, pcd = sr_source(kind, "$0123")
            out.append(Case(f"{op} {kind}", ["move.l d6,d2", f"{op} {operand},d2"],
                            4 + fn(0x00FF1234, 0x0123) + ea(kind, "w"),
                            setup=fill + ["move.l #$00FF1234,d6"], pcd=pcd))
    return out


# The same instructions with a level-3 interrupt requested and held off by mask 7: a
# request the mask holds off must cost no time (until 2026-12-09 it deferred every
# instruction boundary, which made each instruction several clocks slower).
# (Armed before the case's own setup: the SR write clears the condition codes it sets.)
MASKED_IRQ_SETUP = ["move.w #$2700,sr", "move.w #0,(IRQ0_DELAY).l", "move.w #3,(IRQ0_LEVEL).l"]
MASKED_IRQ_NAMES = ["nop", "moveq", "move.l Dn,Dn", "move.w Dn,(An)+", "add.w (An),Dn", "tst.w d16(An)",
                    "lea d16(An)", "bra.s", "bcc.s taken", "bcc.s not taken", "dbcc loop", "bsr.s + rts"]


def cases_masked_irq(base: list[Case]) -> list[Case]:
    by_name = {c.name: c for c in base}
    return [Case(f"{n}, masked interrupt pending", by_name[n].body, by_name[n].clocks,
                 setup=MASKED_IRQ_SETUP + by_name[n].setup, exact=by_name[n].exact, pcd=by_name[n].pcd)
            for n in MASKED_IRQ_NAMES]


def all_cases() -> list[Case]:
    base = (cases_move() + cases_alu() + cases_immediate() + cases_single() + cases_shift() +
            cases_bit() + cases_control() + cases_movem() + cases_multi() + cases_misc() +
            cases_muldiv())
    return base + cases_masked_irq(base)
