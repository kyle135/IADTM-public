#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""SCU DSP assembler (Saturn Gate 4 step 5, doc/SS_GATE4.md).

Takes the syntax of Sega's SCU DSP Assembler Instruction Manual (1994-07-08), an
appendix of the SCU User's Manual: a label in the first column or ending in ":"; the
operations of one arithmetic instruction separated by blanks (ALU, X-bus, Y-bus, D1-bus,
in any order); ";" starts a comment; "\\" at the end of a line continues it; numbers
as $hex, %binary or decimal, an immediate with or without "#"; expressions with
+ - * / % ~ & | ^ << >> and the manual's priorities; NAME = value and NAME EQU value;
ORG; ENDS; IF/IFDEF/ELSE/ENDIF; "$" as the current address. DMA's address add is a
suffix (DMA0, DMA1, DMA2, DMA4 ... DMA64, DMAH0 ...), 1 when left out.

    scu_dsp_asm.py SOURCE.dsp -o OUT.hex [-l LISTING]

The output has one instruction word a line, in hex, from address 0 (a gap left by ORG
holds 0, a NOP). assemble(text) returns the 256 words of program RAM.
"""

import argparse
import re
import sys

from scu_dsp_ref import COND_NAMES, DMA_ADD, D1_DST, D1_SRC, MVI_DST, SRC_NAMES

RESERVED = {"ALH", "ALL", "ALU", "M0", "M1", "M2", "M3", "MC0", "MC1", "MC2", "MC3", "MUL"}
ALU_OPS = {"NOP": 0x0, "AND": 0x1, "OR": 0x2, "XOR": 0x3, "ADD": 0x4, "SUB": 0x5,
           "AD2": 0x6, "SR": 0x8, "RR": 0x9, "SL": 0xA, "RL": 0xB, "RL8": 0xF}
CONDS = {v: k for k, v in COND_NAMES.items()}
SRC = {n: i for i, n in enumerate(SRC_NAMES)}
D1S = {v: k for k, v in D1_SRC.items()}
D1D = {v: k for k, v in D1_DST.items()}
MVID = {v: k for k, v in MVI_DST.items()}


class AsmError(Exception):
    pass


class Expr:
    """The manual's operators and priorities: unary + - ~; * / %; + -; << >>; &; | ^."""

    def __init__(self, text, syms, here):
        self.t = re.findall(r"\$[0-9A-Fa-f]+|%[01]+|\d+|[A-Za-z_]\w*|<<|>>|\$|[-+*/%~&|^()]",
                            text.replace(" ", ""))
        self.i = 0
        self.syms = syms
        self.here = here

    def value(self):
        v = self.orx()
        if self.i != len(self.t):
            raise AsmError(f"bad expression near {''.join(self.t[self.i:])}")
        return v

    def peek(self):
        return self.t[self.i] if self.i < len(self.t) else None

    def eat(self):
        self.i += 1
        return self.t[self.i - 1]

    def orx(self):
        v = self.andx()
        while self.peek() in ("|", "^"):
            v = v | self.andx() if self.eat() == "|" else v ^ self.andx()
        return v

    def andx(self):
        v = self.shx()
        while self.peek() == "&":
            self.eat()
            v &= self.shx()
        return v

    def shx(self):
        v = self.add()
        while self.peek() in ("<<", ">>"):
            v = v << self.add() if self.eat() == "<<" else v >> self.add()
        return v

    def add(self):
        v = self.mul()
        while self.peek() in ("+", "-"):
            v = v + self.mul() if self.eat() == "+" else v - self.mul()
        return v

    def mul(self):
        v = self.unary()
        while self.peek() in ("*", "/", "%"):
            op = self.eat()
            r = self.unary()
            v = v * r if op == "*" else (int(v / r) if op == "/" else v % r)
        return v

    def unary(self):
        t = self.peek()
        if t in ("+", "-", "~"):
            self.eat()
            v = self.unary()
            return v if t == "+" else (-v if t == "-" else ~v)
        return self.atom()

    def atom(self):
        t = self.eat() if self.peek() is not None else None
        if t is None:
            raise AsmError("missing operand")
        if t == "(":
            v = self.orx()
            if self.peek() != ")":
                raise AsmError("missing )")
            self.eat()
            return v
        if t == "$":
            return self.here
        if t.startswith("$"):
            return int(t[1:], 16)
        if t.startswith("%"):
            return int(t[1:], 2)
        if t.isdigit():
            return int(t)
        k = t.upper()
        if k not in self.syms:
            raise AsmError(f"undefined label {t}")
        return self.syms[k]


def fits(v, bits, name):
    lo, hi = -(1 << (bits - 1)), (1 << bits) - 1
    if not lo <= v <= hi:
        raise AsmError(f"{name} {v} does not fit in {bits} bits")
    return v & ((1 << bits) - 1)


def split_ops(text):
    """'AD2 MOV MC0,X MOV MUL,P CLR A' -> [['AD2'], ['MOV','MC0,X'], ...]"""
    toks = text.split()
    ops = []
    i = 0
    while i < len(toks):
        t = toks[i].upper()
        if t in ("MOV", "CLR", "MVI", "JMP") or t.startswith("DMA"):
            arg = toks[i + 1] if i + 1 < len(toks) else ""
            ops.append([t, arg])
            i += 2
        else:
            ops.append([t])
            i += 1
    return ops


class Assembler:
    def __init__(self):
        self.syms = {}

    def lines(self, text):
        """Logical lines: (number, label, body) with comments and continuations taken out."""
        out, buf, first = [], "", None
        for n, raw in enumerate(text.splitlines(), 1):
            line = raw.split(";", 1)[0].rstrip()
            cont = line.endswith("\\")
            if cont:
                line = line[:-1]
            buf = (buf + " " + line) if buf else line
            first = first or n
            if cont:
                continue
            out.append((first, buf))
            buf, first = "", None
        if buf:
            out.append((first, buf))
        return out

    def parse(self, line):
        """(label, operation text)"""
        if not line.strip():
            return None, ""
        m = re.match(r"^\s*([A-Za-z_]\w*):(.*)$", line)
        if m:
            return m.group(1), m.group(2).strip()
        if line[0] not in " \t":
            parts = line.split(None, 1)
            return parts[0], (parts[1] if len(parts) > 1 else "")
        return None, line.strip()

    def assemble(self, text):
        words = {}
        for pas in (1, 2):
            here = 0
            cond = []                                       # IF stack: assembling?
            for n, line in self.lines(text):
                label, body = self.parse(line)
                head = body.split(None, 1)[0].upper() if body else ""
                rest = body.split(None, 1)[1] if len(body.split(None, 1)) > 1 else ""
                try:
                    if head in ("IF", "IFDEF"):
                        on = all(cond)
                        if head == "IF":
                            val = self.expr(rest, here, pas) if on else 0
                        else:
                            val = rest.strip().upper() in self.syms
                        cond.append(bool(val))
                        continue
                    if head == "ELSE":
                        cond[-1] = not cond[-1]
                        continue
                    if head == "ENDIF":
                        cond.pop()
                        continue
                    if not all(cond):
                        continue
                    if head == "ENDS":
                        break
                    m = re.match(r"^=\s*(.*)$", body) or (re.match(r"^EQU\s+(.*)$", body, re.I))
                    if label and m:
                        if label.upper() in RESERVED:
                            raise AsmError(f"{label} is reserved")
                        self.syms[label.upper()] = self.expr(m.group(1), here, pas)
                        continue
                    if label:
                        if label.upper() in RESERVED:
                            raise AsmError(f"{label} is reserved")
                        if pas == 1 and label.upper() in self.syms:
                            raise AsmError(f"{label} defined twice")
                        self.syms[label.upper()] = here
                    if not body:
                        continue
                    if head == "ORG":
                        here = self.expr(rest, here, pas)
                        continue
                    w = self.instr(body, here, pas)
                    if pas == 2:
                        if here > 255:
                            raise AsmError("past the 256 instructions of program RAM")
                        words[here] = w
                    here += 1
                except AsmError as e:
                    raise AsmError(f"line {n}: {e}: {line.strip()}") from None
                except (IndexError, KeyError, ValueError) as e:
                    raise AsmError(f"line {n}: cannot assemble ({e}): {line.strip()}") from None
        prog = [0] * 256
        for a, w in words.items():
            prog[a] = w
        self.words = words
        return prog

    def expr(self, text, here, pas):
        text = text.strip().lstrip("#")
        try:
            return Expr(text, self.syms, here).value()
        except AsmError:
            if pas == 1:
                return 0                                   # a label defined later
            raise

    def ram_code(self, name):
        k = name.upper()
        if k not in SRC:
            raise AsmError(f"{name} is not M0-M3 or MC0-MC3")
        return SRC[k]

    def instr(self, body, here, pas):
        ops = split_ops(body)
        h = ops[0][0]
        if h == "MVI":
            a = ops[0][1].split(",")
            imm = self.expr(a[0], here, pas)
            d = MVID.get(a[1].upper())
            if d is None:
                raise AsmError(f"MVI cannot write {a[1]}")
            if len(a) > 2:
                c = CONDS.get(a[2].upper())
                if c is None:
                    raise AsmError(f"unknown condition {a[2]}")
                return (2 << 30) | (d << 26) | (1 << 25) | (c << 19) | fits(imm, 19, "MVI immediate")
            return (2 << 30) | (d << 26) | fits(imm, 25, "MVI immediate")
        if h.startswith("DMA"):
            m = re.match(r"^DMA(H?)(\d*)$", h)
            if not m:
                raise AsmError(f"unknown operation {h}")
            add = int(m.group(2)) if m.group(2) else 1
            if add not in DMA_ADD:
                raise AsmError(f"DMA add {add} is not 0, 1, 2, 4 ... 64")
            a = [x.strip().upper() for x in ops[0][1].split(",")]
            w = (0xC << 28) | (DMA_ADD.index(add) << 15) | ((1 if m.group(1) else 0) << 14)
            if a[0] == "D0":                               # D0 -> RAM
                if add > 1:
                    raise AsmError("a DMA from D0 adds 0 or 1")
                ram = 4 if a[1] == "PR" else int(a[1][-1]) if re.match(r"^MC?[0-3]$", a[1]) else None
                if ram is None:
                    raise AsmError(f"DMA cannot write {a[1]}")
            elif a[1] == "D0":
                ram = int(a[0][-1]) if re.match(r"^MC?[0-3]$", a[0]) else None
                if ram is None:
                    raise AsmError(f"DMA cannot read {a[0]}")
                w |= 1 << 12
            else:
                raise AsmError("DMA needs D0 on one side")
            w |= ram << 8
            if a[2].upper() in SRC:
                return w | (1 << 13) | SRC[a[2].upper()]
            return w | fits(self.expr(a[2], here, pas), 8, "DMA count") & 0xFF
        if h == "JMP":
            a = ops[0][1].split(",")
            if len(a) > 1:
                c = CONDS.get(a[0].upper())
                if c is None:
                    raise AsmError(f"unknown condition {a[0]}")
                return (0xD << 28) | (1 << 25) | (c << 19) | (self.expr(a[1], here, pas) & 0xFF)
            return (0xD << 28) | (self.expr(a[0], here, pas) & 0xFF)
        if h == "BTM":
            return 0xE << 28
        if h == "LPS":
            return (0xE << 28) | (1 << 27)
        if h == "END":
            return 0xF << 28
        if h == "ENDI":
            return (0xF << 28) | (1 << 27)
        return self.arith(ops, here, pas)

    def arith(self, ops, here, pas):
        w = 0
        used = set()

        def take(field):
            if field in used:
                raise AsmError(f"two operations on the {field}")
            used.add(field)

        for op in ops:
            k = op[0]
            if k in ALU_OPS and len(op) == 1:
                take("ALU")
                w |= ALU_OPS[k] << 26
                continue
            if k == "CLR":
                if op[1].upper() != "A":
                    raise AsmError("CLR takes A")
                take("Y-bus A")
                w |= 1 << 17
                continue
            if k != "MOV":
                raise AsmError(f"unknown operation {k}")
            s, d = [x.strip() for x in op[1].split(",")]
            su, du = s.upper(), d.upper()
            if du == "X" and su in SRC:
                take("X-bus X")
                xs = SRC[su]
                if "X-bus src" in used and ((w >> 20) & 7) != xs:
                    raise AsmError("X and P read different RAMs")
                used.add("X-bus src")
                w |= (1 << 25) | (xs << 20)
            elif du == "P" and su == "MUL":
                take("X-bus P")
                w |= 2 << 23
            elif du == "P" and su in SRC:
                take("X-bus P")
                xs = SRC[su]
                if "X-bus src" in used and ((w >> 20) & 7) != xs:
                    raise AsmError("X and P read different RAMs")
                used.add("X-bus src")
                w |= (3 << 23) | (xs << 20)
            elif du == "Y" and su in SRC:
                take("Y-bus Y")
                ys = SRC[su]
                if "Y-bus src" in used and ((w >> 14) & 7) != ys:
                    raise AsmError("Y and A read different RAMs")
                used.add("Y-bus src")
                w |= (1 << 19) | (ys << 14)
            elif du == "A" and su == "ALU":
                take("Y-bus A")
                w |= 2 << 17
            elif du == "A" and su in SRC:
                take("Y-bus A")
                ys = SRC[su]
                if "Y-bus src" in used and ((w >> 14) & 7) != ys:
                    raise AsmError("Y and A read different RAMs")
                used.add("Y-bus src")
                w |= (3 << 17) | (ys << 14)
            elif du in D1D:
                take("D1-bus")
                w |= D1D[du] << 8
                if su in D1S:
                    w |= (3 << 12) | D1S[su]
                else:
                    w |= (1 << 12) | fits(self.expr(s, here, pas), 8, "MOV immediate")
            else:
                raise AsmError(f"MOV {s},{d} is not an instruction")
        return w


def assemble(text):
    return Assembler().assemble(text)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("source")
    ap.add_argument("-o", "--out", required=True)
    ap.add_argument("-l", "--listing")
    a = ap.parse_args()
    asm = Assembler()
    with open(a.source, encoding="ascii") as f:
        try:
            prog = asm.assemble(f.read())
        except AsmError as e:
            print(f"{a.source}: {e}", file=sys.stderr)
            return 1
    last = max(asm.words) if asm.words else -1
    with open(a.out, "w", encoding="ascii") as f:
        for w in prog[:last + 1]:
            f.write(f"{w:08x}\n")
    if a.listing:
        from scu_dsp_ref import disasm
        with open(a.listing, "w", encoding="ascii") as f:
            for adr in sorted(asm.words):
                f.write(f"{adr:02x}  {asm.words[adr]:08x}  {disasm(asm.words[adr])}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
