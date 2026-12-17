#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Small two-pass Z80 assembler for the md test programs.

The host has no SDCC (see ../README.md), so md assembles its Z80 programs with this.
It covers the subset the tests use, not the whole instruction set:

  ld    r,r' | r,n | r,(hl) | (hl),r | (hl),n | a,(bc) | a,(de) | (bc),a | (de),a
        a,(nn) | (nn),a | rr,nn | hl,(nn) | (nn),hl | sp,hl
  inc/dec r | rr           add/adc/sub/sbc/and/xor/or/cp  [a,] r | n
  add   hl,rr              push/pop bc|de|hl|af            ex de,hl
  jp    nn | cc,nn | (hl)  jr e | nz|z|nc|c,e              djnz e
  call  nn | cc,nn         ret | ret cc                    rst n
  rlca rrca rla rra cpl scf ccf nop halt di ei exx         im 0|1|2
  ldir lddr ldi neg reti retn                             bit/set/res b,r  rlc..srl r
  in a,(n)  out (n),a

r is b c d e h l (hl) a; rr is bc de hl sp; cc is nz z nc c po pe p m.
Directives: org, equ (or `name = expr`), db/defb (numbers and "strings"), dw/defw,
ds/defs n[,fill]. Numbers: decimal, $hex, 0xhex, %binary, 'c'; `$` alone is the
address of the current line. Labels end in ':'; a label starting with '.' is local to
the last global label. Comments start with ';'.

Usage: z80asm.py <source.asm> <out.bin> [listing.lst]
The image starts at the lowest org and is padded with $00 between sections.
"""
import re
import sys

R8 = {'b': 0, 'c': 1, 'd': 2, 'e': 3, 'h': 4, 'l': 5, '(hl)': 6, 'a': 7}
R16 = {'bc': 0, 'de': 1, 'hl': 2, 'sp': 3}
R16AF = {'bc': 0, 'de': 1, 'hl': 2, 'af': 3}
CC = {'nz': 0, 'z': 1, 'nc': 2, 'c': 3, 'po': 4, 'pe': 5, 'p': 6, 'm': 7}
ALU = {'add': 0, 'adc': 1, 'sub': 2, 'sbc': 3, 'and': 4, 'xor': 5, 'or': 6, 'cp': 7}
ROT = {'rlc': 0, 'rrc': 1, 'rl': 2, 'rr': 3, 'sla': 4, 'sra': 5, 'sll': 6, 'srl': 7}
SIMPLE = {'nop': [0x00], 'halt': [0x76], 'di': [0xF3], 'ei': [0xFB], 'rlca': [0x07],
          'rrca': [0x0F], 'rla': [0x17], 'rra': [0x1F], 'cpl': [0x2F], 'scf': [0x37],
          'ccf': [0x3F], 'exx': [0xD9], 'ldir': [0xED, 0xB0], 'lddr': [0xED, 0xB8],
          'ldi': [0xED, 0xA0], 'neg': [0xED, 0x44], 'reti': [0xED, 0x4D],
          'retn': [0xED, 0x45], 'ret': [0xC9]}


class AsmError(Exception):
    pass


def split_operands(text):
    """Split on commas outside quotes and parentheses."""
    out, cur, depth, quote = [], '', 0, None
    for ch in text:
        if quote:
            cur += ch
            if ch == quote:
                quote = None
        elif ch in '"\'':
            quote = ch
            cur += ch
        elif ch == '(':
            depth += 1
            cur += ch
        elif ch == ')':
            depth -= 1
            cur += ch
        elif ch == ',' and depth == 0:
            out.append(cur.strip())
            cur = ''
        else:
            cur += ch
    if cur.strip():
        out.append(cur.strip())
    return out


class Assembler:
    def __init__(self):
        self.symbols = {}
        self.final = False              # Pass 2: undefined symbols are errors

    def value(self, expr, pc, scope):
        e = expr.strip()
        e = re.sub(r"'(.)'", lambda m: str(ord(m.group(1))), e)
        e = re.sub(r'\$([0-9A-Fa-f]+)', r'0x\1', e)
        e = re.sub(r'%([01]+)', r'0b\1', e)
        e = re.sub(r'(?<![\w.])\$(?![\w])', str(pc), e)

        def sym(m):
            name = m.group(0)
            if name.startswith('0x') or name.startswith('0b') or name[0].isdigit():
                return name
            full = scope + name if name.startswith('.') else name
            if full in self.symbols:
                return str(self.symbols[full])
            if self.final:
                raise AsmError(f'undefined symbol {full}')
            return '0'
        e = re.sub(r'\.?[A-Za-z_][\w.]*|0[xb][0-9A-Fa-f]+|\d+', sym, e)
        try:
            return int(eval(e, {'__builtins__': {}}, {}))
        except Exception as exc:
            raise AsmError(f'bad expression "{expr}": {exc}')

    @staticmethod
    def is_mem(op):
        return op.startswith('(') and op.endswith(')') and op.lower() not in R8 and \
            op.lower() not in ('(bc)', '(de)', '(sp)')

    def encode(self, mn, ops, pc, scope):
        lo = [o.lower() for o in ops]
        v = lambda o: self.value(o, pc, scope)
        n8 = lambda o: v(o) & 0xFF
        w16 = lambda o: [v(o) & 0xFF, (v(o) >> 8) & 0xFF]

        def rel(o):
            d = v(o) - (pc + 2)
            if self.final and not -128 <= d <= 127:
                raise AsmError(f'relative jump out of range ({d})')
            return d & 0xFF

        if mn in SIMPLE and not ops:
            return SIMPLE[mn]
        if mn == 'ld':
            d, s = lo
            if d in R8 and s in R8 and not (d == '(hl)' and s == '(hl)'):
                return [0x40 | R8[d] << 3 | R8[s]]
            if d == 'a' and s == '(bc)':
                return [0x0A]
            if d == 'a' and s == '(de)':
                return [0x1A]
            if d == '(bc)' and s == 'a':
                return [0x02]
            if d == '(de)' and s == 'a':
                return [0x12]
            if d == 'sp' and s == 'hl':
                return [0xF9]
            if d == 'a' and self.is_mem(ops[1]):
                return [0x3A] + w16(ops[1][1:-1])
            if self.is_mem(ops[0]) and s == 'a':
                return [0x32] + w16(ops[0][1:-1])
            if d == 'hl' and self.is_mem(ops[1]):
                return [0x2A] + w16(ops[1][1:-1])
            if self.is_mem(ops[0]) and s == 'hl':
                return [0x22] + w16(ops[0][1:-1])
            if d in R16 and not self.is_mem(ops[1]):
                return [0x01 | R16[d] << 4] + w16(ops[1])
            if d in R8:
                return [0x06 | R8[d] << 3, n8(ops[1])]
        if mn in ('inc', 'dec') and len(lo) == 1:
            o = lo[0]
            if o in R8:
                return [(0x04 if mn == 'inc' else 0x05) | R8[o] << 3]
            if o in R16:
                return [(0x03 if mn == 'inc' else 0x0B) | R16[o] << 4]
        if mn == 'add' and len(lo) == 2 and lo[0] == 'hl' and lo[1] in R16:
            return [0x09 | R16[lo[1]] << 4]
        if mn in ALU:
            o = ops[-1]
            if len(lo) == 2 and lo[0] != 'a':
                raise AsmError(f'{mn} takes a as its first operand')
            if o.lower() in R8:
                return [0x80 | ALU[mn] << 3 | R8[o.lower()]]
            return [0xC6 | ALU[mn] << 3, n8(o)]
        if mn in ('push', 'pop') and lo[0] in R16AF:
            return [(0xC5 if mn == 'push' else 0xC1) | R16AF[lo[0]] << 4]
        if mn == 'ex' and lo == ['de', 'hl']:
            return [0xEB]
        if mn == 'jp':
            if lo == ['(hl)']:
                return [0xE9]
            if len(lo) == 2:
                return [0xC2 | CC[lo[0]] << 3] + w16(ops[1])
            return [0xC3] + w16(ops[0])
        if mn == 'jr':
            if len(lo) == 2:
                if lo[0] not in ('nz', 'z', 'nc', 'c'):
                    raise AsmError('jr takes nz, z, nc or c')
                return [0x20 | CC[lo[0]] << 3, rel(ops[1])]
            return [0x18, rel(ops[0])]
        if mn == 'djnz':
            return [0x10, rel(ops[0])]
        if mn == 'call':
            if len(lo) == 2:
                return [0xC4 | CC[lo[0]] << 3] + w16(ops[1])
            return [0xCD] + w16(ops[0])
        if mn == 'ret' and len(lo) == 1:
            return [0xC0 | CC[lo[0]] << 3]
        if mn == 'rst':
            t = v(ops[0])
            if t & ~0x38:
                raise AsmError('rst target must be $00-$38 in steps of 8')
            return [0xC7 | t]
        if mn == 'im':
            return [0xED, {0: 0x46, 1: 0x56, 2: 0x5E}[v(ops[0])]]
        if mn in ('bit', 'set', 'res'):
            b = v(ops[0])
            base = {'bit': 0x40, 'res': 0x80, 'set': 0xC0}[mn]
            return [0xCB, base | (b & 7) << 3 | R8[lo[1]]]
        if mn in ROT and len(lo) == 1 and lo[0] in R8:
            return [0xCB, ROT[mn] << 3 | R8[lo[0]]]
        if mn == 'in' and lo[0] == 'a' and self.is_mem(ops[1]):
            return [0xDB, n8(ops[1][1:-1])]
        if mn == 'out' and lo[1] == 'a' and self.is_mem(ops[0]):
            return [0xD3, n8(ops[0][1:-1])]
        raise AsmError(f'unsupported instruction: {mn} {", ".join(ops)}')

    def data(self, mn, ops, pc, scope):
        out = []
        if mn in ('db', 'defb'):
            for o in ops:
                if o[0] == '"' and o[-1] == '"':
                    out += [ord(c) for c in o[1:-1]]
                else:
                    out.append(self.value(o, pc, scope) & 0xFF)
        elif mn in ('dw', 'defw'):
            for o in ops:
                x = self.value(o, pc, scope)
                out += [x & 0xFF, (x >> 8) & 0xFF]
        elif mn in ('ds', 'defs'):
            fill = self.value(ops[1], pc, scope) & 0xFF if len(ops) > 1 else 0
            out = [fill] * self.value(ops[0], pc, scope)
        return out

    def run_pass(self, lines):
        pc, scope, image, listing = 0, '', {}, []
        for num, raw in enumerate(lines, 1):
            line = raw.split(';', 1)[0].rstrip()
            if not line.strip():
                listing.append((None, [], raw))
                continue
            try:
                m = re.match(r'^\s*([A-Za-z_.][\w.]*)\s*(=|\bequ\b)\s*(.+)$', line, re.I)
                if m:
                    name = m.group(1)
                    self.symbols[name] = self.value(m.group(3), pc, scope)
                    listing.append((None, [], raw))
                    continue
                m = re.match(r'^\s*([A-Za-z_.][\w.]*):(.*)$', line)
                if m:
                    name = m.group(1)
                    if name.startswith('.'):
                        name = scope + name
                    else:
                        scope = name
                    if not self.final and name in self.symbols and self.symbols[name] != pc:
                        raise AsmError(f'label {name} defined twice')
                    self.symbols[name] = pc
                    line = m.group(2)
                if not line.strip():
                    listing.append((pc, [], raw))
                    continue
                parts = line.strip().split(None, 1)
                mn = parts[0].lower()
                ops = split_operands(parts[1]) if len(parts) > 1 else []
                if mn == 'org':
                    pc = self.value(ops[0], pc, scope)
                    listing.append((pc, [], raw))
                    continue
                if mn in ('db', 'defb', 'dw', 'defw', 'ds', 'defs'):
                    code = self.data(mn, ops, pc, scope)
                else:
                    code = self.encode(mn, ops, pc, scope)
            except AsmError as exc:
                raise AsmError(f'line {num}: {exc}\n    {raw.rstrip()}')
            for i, b in enumerate(code):
                if pc + i in image and self.final:
                    raise AsmError(f'line {num}: overlaps earlier code at ${pc + i:04X}')
                image[pc + i] = b
            listing.append((pc, code, raw))
            pc += len(code)
        return image, listing


def main():
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    lines = open(sys.argv[1]).read().splitlines()
    asm = Assembler()
    try:
        asm.run_pass(lines)
        asm.final = True
        image, listing = asm.run_pass(lines)
    except AsmError as exc:
        sys.exit(f'{sys.argv[1]}: {exc}')
    if not image:
        sys.exit(f'{sys.argv[1]}: no code')
    lo, hi = min(image), max(image)
    with open(sys.argv[2], 'wb') as f:
        f.write(bytes(image.get(a, 0) for a in range(lo, hi + 1)))
    if len(sys.argv) == 4:
        with open(sys.argv[3], 'w') as f:
            for pc, code, raw in listing:
                addr = f'{pc:04X}' if pc is not None else '    '
                f.write(f'{addr}  {" ".join(f"{b:02X}" for b in code[:6]):<18} {raw}\n')


if __name__ == '__main__':
    main()
