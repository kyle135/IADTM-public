#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Disassemble a big-endian MIPS-I SGI PROM image and map its absolute accesses.

usage: disprom.py <prom.bin> <out_dir> [base=0xBFC00000]

Writes:
  listing.s    full disassembly, with resolved constants, string references and labels
  strings.txt  printable strings with their addresses
  io_map.txt   every absolute load/store address outside the PROM, with the code using it
"""
import sys, os, re, collections
import capstone
from capstone import mips as M

prom_path, out_dir = sys.argv[1], sys.argv[2]
BASE = int(sys.argv[3], 0) if len(sys.argv) > 3 else 0xBFC00000
data = open(prom_path, 'rb').read()
END = BASE + len(data)
os.makedirs(out_dir, exist_ok=True)

# ---- strings -------------------------------------------------------------------
strings = {}
for m in re.finditer(rb'[\x20-\x7e\t\n\r]{4,}\x00', data):
    s = m.group()[:-1].decode('ascii')
    if sum(c.isalnum() or c == ' ' for c in s) >= 0.6 * len(s):
        strings[BASE + m.start()] = s

def in_string(addr):
    return any(a <= addr < a + len(s) + 1 for a, s in strings.items())

# ---- disassembly ---------------------------------------------------------------
md = capstone.Cs(capstone.CS_ARCH_MIPS, capstone.CS_MODE_MIPS32 | capstone.CS_MODE_BIG_ENDIAN)
md.detail = True
insns = {}
for off in range(0, len(data) - 3, 4):
    a = BASE + off
    got = list(md.disasm(data[off:off + 4], a))
    insns[a] = got[0] if got else None

CP0_NAMES = {0: 'c0_index', 1: 'c0_random', 2: 'c0_entrylo', 4: 'c0_context',
             8: 'c0_badvaddr', 10: 'c0_entryhi', 12: 'c0_status', 13: 'c0_cause',
             14: 'c0_epc', 15: 'c0_prid'}
LOADS = {'lb', 'lbu', 'lh', 'lhu', 'lw', 'lwl', 'lwr', 'lwc1'}
STORES = {'sb', 'sh', 'sw', 'swl', 'swr', 'swc1'}
regs = {}                      # reg name -> known constant
labels = set()
calls = collections.Counter()
io = collections.defaultdict(lambda: collections.defaultdict(set))  # addr -> op -> {pc}
notes = {}

def s32(v):
    v &= 0xFFFFFFFF
    return v - (1 << 32) if v & 0x80000000 else v

def func_of(pc):
    # nearest preceding call target
    best = None
    for l in func_starts:
        if l <= pc and (best is None or l > best):
            best = l
    return best

# Pass 1: call targets / branch targets
for a, i in insns.items():
    if i is None:
        continue
    if i.mnemonic in ('jal', 'j') or i.mnemonic.startswith('b'):
        for op in i.operands:
            if op.type == M.MIPS_OP_IMM and BASE <= (op.imm & 0xFFFFFFFF) < END:
                t = op.imm & 0xFFFFFFFF
                labels.add(t)
                if i.mnemonic == 'jal':
                    calls[t] += 1
func_starts = sorted(set(calls) | {BASE + 0x200})

# Pass 2: constant tracking and annotations
CALLER_SAVED = ('v0', 'v1', 'a0', 'a1', 'a2', 'a3', 't0', 't1', 't2', 't3',
                't4', 't5', 't6', 't7', 't8', 't9', 'at', 'ra')
xref = collections.defaultdict(list)   # string addr -> [pc]
ACCESSORS = {BASE + 0x730: 'rd8', BASE + 0x798: 'rd16', BASE + 0x800: 'rd32',
             BASE + 0x868: 'wr8', BASE + 0x8CC: 'wr16', BASE + 0x930: 'wr32'}
pending_access = None
pending_clear = False
for a in sorted(insns):
    if pending_clear:              # the call's delay slot has run: forget caller-saved regs
        pass
    i = insns[a]
    if i is None or in_string(a):
        regs.clear()
        pending_clear = False
        continue
    if a in labels:
        regs.clear()
    mn, ops = i.mnemonic, i.operands
    note = ''
    try:
        if mn == 'lui':
            regs[i.reg_name(ops[0].reg)] = (ops[1].imm << 16) & 0xFFFFFFFF
        elif mn in ('ori', 'addiu', 'addi') and len(ops) == 3 and ops[1].type == M.MIPS_OP_REG:
            src = i.reg_name(ops[1].reg)
            dst = i.reg_name(ops[0].reg)
            if src == 'zero':
                regs[dst] = ops[2].imm & 0xFFFF if mn == 'ori' else ops[2].imm & 0xFFFFFFFF
            elif src in regs:
                v = regs[src] | (ops[2].imm & 0xFFFF) if mn == 'ori' else regs[src] + ops[2].imm
                regs[dst] = v & 0xFFFFFFFF
            else:
                regs.pop(dst, None)
            if dst in regs:
                v = regs[dst]
                note = '0x%08X' % v
                if v in strings:
                    note += ' "%s"' % strings[v][:60].replace('\n', '\\n')
                    xref[v].append(a)
        elif mn in LOADS | STORES and ops[1].type == M.MIPS_OP_MEM:
            base = i.reg_name(ops[1].mem.base)
            if base in regs:
                ea = (regs[base] + ops[1].mem.disp) & 0xFFFFFFFF
                note = '[0x%08X]' % ea
                if not (BASE <= ea < END):
                    io[ea][mn].add(a)
            if mn in LOADS:
                regs.pop(i.reg_name(ops[0].reg), None)
        else:
            # any other write to a register forgets it
            for op in ops[:1]:
                if op.type == M.MIPS_OP_REG and mn not in STORES and not mn.startswith('b') \
                        and mn not in ('jr', 'mtc0', 'mtc1', 'ctc1', 'jalr', 'j', 'jal'):
                    regs.pop(i.reg_name(op.reg), None)
    except (IndexError, capstone.CsError):
        pass
    if note:
        notes[a] = note
    if pending_access and pending_clear:
        kind, call_pc = pending_access
        if 'a0' in regs:
            ea = regs['a0']
            tag = kind if kind.startswith('rd') or 'a1' not in regs else '%s=0x%X' % (kind, regs['a1'])
            io[ea][tag].add(call_pc)
            notes[call_pc] = (notes.get(call_pc, '') + ' %s [0x%08X]' % (kind, ea)).strip()
        pending_access = None
    if pending_clear:
        for r in CALLER_SAVED:
            regs.pop(r, None)
        pending_clear = False
    if mn in ('jal', 'jalr'):
        pending_clear = True
        if mn == 'jal' and (ops[0].imm & 0xFFFFFFFF) in ACCESSORS:
            pending_access = (ACCESSORS[ops[0].imm & 0xFFFFFFFF], a)

# ---- write listing -------------------------------------------------------------
with open(os.path.join(out_dir, 'listing.s'), 'w') as f:
    f.write('# %s  base 0x%08X  %d bytes\n' % (os.path.basename(prom_path), BASE, len(data)))
    a = BASE
    while a < END:
        if a in strings:
            s = strings[a]
            f.write('\n%08X:  .asciiz "%s"\n' % (a, s.replace('\\', '\\\\').replace('\n', '\\n').replace('"', '\\"')))
            a += (len(s) + 1 + 3) & ~3
            continue
        if a in calls:
            f.write('\n# ---- function fn_%08X (called %d times)\n' % (a, calls[a]))
        if a in labels:
            f.write('L_%08X:\n' % a)
        off = a - BASE
        w = int.from_bytes(data[off:off + 4], 'big')
        i = insns.get(a)
        if i and i.mnemonic in ('mtc0', 'mfc0', 'mtc1', 'mfc1', 'ctc1', 'cfc1'):
            rd = (w >> 11) & 31
            rt = i.op_str.split(',')[0]
            name = CP0_NAMES.get(rd, '$%d' % rd) if i.mnemonic.endswith('c0') else \
                   ('$f%d' % rd if i.mnemonic in ('mtc1', 'mfc1') else '$fcr%d' % rd)
            text = '%-8s %s, %s' % (i.mnemonic, rt, name)
        else:
            text = '%-8s %s' % (i.mnemonic, i.op_str) if i else '.word    0x%08X' % w
        n = notes.get(a, '')
        f.write('%08X:  %08X  %-44s%s\n' % (a, w, text, ('# ' + n) if n else ''))
        a += 4

with open(os.path.join(out_dir, 'strings.txt'), 'w') as f:
    for a in sorted(strings):
        f.write('%08X  %s\n' % (a, strings[a].replace('\n', '\\n')))

with open(os.path.join(out_dir, 'io_map.txt'), 'w') as f:
    f.write('# absolute data addresses outside the PROM, by physical address\n')
    f.write('# %-10s %-10s %-24s %s\n' % ('vaddr', 'phys', 'ops (count)', 'first PCs (function)'))
    for ea in sorted(io, key=lambda v: (v & 0x1FFFFFFF, v)):
        ops = io[ea]
        pcs = sorted(set().union(*ops.values()))
        opstr = ','.join('%s(%d)' % (k, len(v)) for k, v in sorted(ops.items()))
        where = ' '.join('%08X(fn_%08X)' % (p, func_of(p) or 0) for p in pcs[:4])
        f.write('%08X   %08X   %-24s %s%s\n' % (ea, ea & 0x1FFFFFFF, opstr, where,
                                                ' ...+%d' % (len(pcs) - 4) if len(pcs) > 4 else ''))

with open(os.path.join(out_dir, 'fn_strings.txt'), 'w') as f:
    byfn = collections.defaultdict(list)
    for sa, pcs in xref.items():
        for pc in pcs:
            byfn[func_of(pc) or 0].append((pc, sa))
    for fn in sorted(byfn):
        f.write('fn_%08X\n' % fn)
        for pc, sa in sorted(byfn[fn]):
            f.write('    %08X  "%s"\n' % (pc, strings[sa][:90].replace('\n', '\\n')))

print('instructions decoded: %d / %d words' % (sum(1 for v in insns.values() if v), len(insns)))
print('strings: %d  functions: %d  labels: %d  absolute I/O addresses: %d'
      % (len(strings), len(calls), len(labels), len(io)))
