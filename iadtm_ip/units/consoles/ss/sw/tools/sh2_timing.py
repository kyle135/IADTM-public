#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""SH-2 (and SH-1) pipeline timing model for hit_sh2's cycle-count check (Saturn Gate 1).

sh2_ref.py says what each instruction does; this model says when. It reads the
instruction stream of a reference trace (the I, R and X records), places every
instruction's pipeline stages in slots by the rules of the Hitachi SH-1/SH-2
Programming Manual, section 7 (summarized in units/cpu/hit_sh2/doc/HIT_SH2_PIPELINE.md),
and gives the state (clock) at which each instruction's EX stage ends, for memory that
answers every access in one state: the CPU side of the cache on a hit.

    sh2_timing.py model   --ref REF.trace --out REF.timing [--sh1]
    sh2_timing.py compare --ref REF.timing --rtl RTL.timing
    sh2_timing.py selftest

A timing file has one line per I record, in trace order: "E <pc> <state>". The RTL
bench writes it with +TIMING=<file> (the state is its clock count when the
instruction's EX ends). compare checks the differences between consecutive EX ends,
which are the manual's execution states (PM 7.3), so the two files may start at
different clocks. The model writes "W" instead of "E" for the first instruction after a
SLEEP: how long the CPU slept is the bench's, so that difference is not checked.

The rules (PM 7.1-7.7; section numbers are the manual's):
  * Stages advance together, a slot at a time. A slot lasts one state unless an MA
    makes it longer: an MA and a bus fetch (IF, not if) in one slot split it, MA
    first, then the rest (7.4.1); so does a load's MA in the slot of the next
    instruction's EX when that instruction uses the loaded register (7.5). A split slot
    lasts MA states + 1.
  * Fetches read a longword: an instruction at 4n+2 that follows the one at 4n is an
    if, with no bus cycle (7.4.2). A branch target, and every instruction at 4n, is an
    IF.
  * Instruction i is fetched in the slot of instruction i-1's ID, and decoded no earlier
    than the slot after that, nor before i-1's ID plus i-1's issue gap (the "ID of the
    next instruction stalls N slots" of 7.7: gap = N + 1).
  * Branches (7.7.5): the target is fetched in the slot after the branch's EX. BT and
    BF taken fetch and discard the next two instructions; BT/S and BF/S taken run the
    next one (the delay slot) and discard the one after. Delayed branches stall the slot
    instruction's ID one slot. RTE (7.7.6) fetches its target after its second MA and
    stalls its slot's ID three slots. TRAPA, illegal instructions and slot illegal
    (7.7.7) run nine stages and fetch the handler in the ninth; an interrupt and an
    address error replace an instruction after its ID with ten stages and fetch the
    handler in the tenth.
  * The multiplier (7.7.2): a multiply runs mm cycles, in states, after its last MA
    (MULS.W and MULU.W 2, or 3 on the SH-1; MAC.W 2, or 3 on the SH-1; MAC.L, MUL.L,
    DMULS.L and DMULU.L 4). An MA that uses the multiplier (the last MA of a multiply or
    MAC, and the MA of STS, STS.L, LDS, LDS.L to or from MACH and MACL, and CLRMAC)
    cannot end before the previous multiply's last mm; the slot is stretched until it
    does. Every MA, a multiplier access too, splits a slot it shares with a bus fetch.
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sh2_ref                                                      # noqa: E402

# ---------------------------------------------------------------------------------------
# Instruction classes
# ---------------------------------------------------------------------------------------
# A stage after ID is "EX", "WB", or ("MA", mult, mm): mult = the MA uses the multiplier,
# mm = the multiply cycles that follow it.


class Kind:
    __slots__ = ("stages", "gap", "load", "uses", "reads", "flow", "mac")

    def __init__(self, stages, gap=1, load=None, uses=(), flow=None, mac=False, reads=None):
        self.stages = stages        # after ID
        self.gap = gap              # slots from this ID to the next instruction's ID
        self.load = load            # the register a WB writes (int, or "pr")
        self.uses = frozenset(uses) # registers read or written (ints, "pr")
        self.flow = flow            # None, "bc" (BT/BF), "bcs" (BT/S, BF/S), "br", "rte",
        self.mac = mac              # "trap"; mac: MAC.W/MAC.L (no load-use split)
        self.reads = frozenset(uses if reads is None else reads)   # of a load: not its dest


def _fields(pattern, op):
    """The n and m register fields of an opcode, as the pattern places them."""
    regs = {}
    for letter in "nm":
        if letter * 4 in pattern:
            shift = 12 - pattern.index(letter * 4)
            regs[letter] = (op >> shift) & 0xF
    return regs


def _implicit_r0(pattern):
    """Instructions whose R0 operand is not in an n or m field."""
    if pattern.startswith("1100"):                               # GBR, MOVA, #imm R0
        return pattern[4:8] != "0011"                              # not TRAPA
    if pattern[:8] in ("10000000", "10000001", "10000100", "10000101", "10001000"):
        return True                                                # MOV.B/W R0 disp, CMP/EQ #imm
    if pattern.startswith("0000") and pattern[12:16] in ("0100", "0101", "0110",
                                                          "1100", "1101", "1110"):
        return True                                                # @(R0,Rn)
    return False


def _is_load(pattern):
    """MOV loads: their data reaches the register in WB."""
    p = pattern
    if p[:4] in ("1001", "1101", "0101"):                          # @(disp,PC), @(disp,Rm)
        return True
    if p.startswith("0110") and p[12:] in ("0000", "0001", "0010", "0100", "0101", "0110"):
        return True
    if p[:8] in ("10000100", "10000101", "11000100", "11000101", "11000110"):
        return True
    if p.startswith("0000") and p[12:] in ("1100", "1101", "1110"):
        return True
    return False


def _is_store(pattern):
    p = pattern
    if p[:4] == "0001":
        return True
    if p.startswith("0010") and p[12:] in ("0000", "0001", "0010", "0100", "0101", "0110"):
        return True
    if p[:8] in ("10000000", "10000001", "11000000", "11000001", "11000010"):
        return True
    if p.startswith("0000") and p[12:] in ("0100", "0101", "0110"):
        return True
    return False


def classify(pattern, mnemonic, op, sh1):
    regs = _fields(pattern, op)
    uses = set(regs.values())
    if _implicit_r0(pattern):
        uses.add(0)
    n = regs.get("n")
    if mnemonic in ("bsr", "bsrf", "jsr", "rts"):
        uses.add("pr")
    mn = mnemonic
    mul_mm = 3 if sh1 else 2
    ma = ("MA", False, 0)
    ma_mult = ("MA", True, 0)

    if _is_load(pattern):
        gbr_or_disp = pattern[:8] in ("10000100", "10000101", "11000100", "11000101",
                                      "11000110")
        dest = 0 if gbr_or_disp else n
        reads = set()
        if "m" in regs:
            reads.add(regs["m"])
        if pattern.startswith("0000"):                             # @(R0,Rm): R0 is read
            reads.add(0)
        return Kind(["EX", ma, "WB"], load=dest, uses=uses, reads=reads)
    if _is_store(pattern):
        return Kind(["EX", ma], uses=uses)
    if mn in ("muls.w", "mulu.w"):
        return Kind(["EX", ("MA", True, mul_mm)], uses=uses)
    if mn in ("mul.l", "dmuls.l", "dmulu.l"):
        return Kind(["EX", ma, ("MA", True, 4)], gap=2, uses=uses)
    if mn == "mac.w":
        return Kind(["EX", ma, ("MA", True, mul_mm)], gap=2, uses=uses, mac=True)
    if mn == "mac.l":
        return Kind(["EX", ma, ("MA", True, 4)], gap=2, uses=uses, mac=True)
    if mn in ("and.b", "or.b", "xor.b", "tst.b"):
        return Kind(["EX", ma, "EX", ma], gap=3, uses=uses)
    if mn == "tas.b":
        return Kind(["EX", ma, "EX", ma], gap=4, uses=uses)
    if mn == "clrmac":
        return Kind(["EX", ma_mult], uses=uses)
    low = pattern[8:]
    if mn == "lds" and low in ("00001010", "00011010"):           # LDS Rm,MACH/MACL
        return Kind(["EX", ma_mult], uses=uses)
    if mn == "lds.l" and low in ("00000110", "00010110"):         # LDS.L @Rm+,MACH/MACL
        return Kind(["EX", ma_mult], uses=uses)
    if mn == "lds.l":                                              # LDS.L @Rm+,PR: a load
        return Kind(["EX", ma, "WB"], load="pr", uses=uses)
    if mn == "lds" and low == "00101010":
        return Kind(["EX"], uses=uses | {"pr"})
    if mn == "sts" and low in ("00001010", "00011010"):           # STS MACH/MACL,Rn
        return Kind(["EX", ma_mult, "WB"], load=n, uses=uses)
    if mn == "sts" and low == "00101010":
        return Kind(["EX"], uses=uses | {"pr"})
    if mn == "sts.l" and low in ("00000010", "00010010"):         # STS.L MACH/MACL,@-Rn
        return Kind(["EX", ma_mult], uses=uses)
    if mn == "sts.l":                                              # STS.L PR,@-Rn: a store
        return Kind(["EX", ma], uses=uses | {"pr"})
    if mn == "ldc.l":
        return Kind(["EX", ma, "EX"], gap=3, uses=uses)
    if mn == "stc.l":
        return Kind(["EX", ma], gap=2, uses=uses)
    if mn in ("bt", "bf"):
        return Kind(["EX"], uses=uses, flow="bc")
    if mn in ("bt.s", "bf.s"):
        return Kind(["EX"], uses=uses, flow="bcs")
    if mn in ("bra", "braf", "bsr", "bsrf", "jmp", "jsr", "rts"):
        return Kind(["EX"], gap=2, uses=uses, flow="br")
    if mn == "rte":
        return Kind(["EX", ma, ma], gap=4, uses=uses | {15}, flow="rte")
    if mn == "trapa":
        return Kind(TRAP_STAGES, uses=uses | {15}, flow="trap")
    return Kind(["EX"], uses=uses)


# TRAPA, illegal instruction and slot illegal: IF ID EX EX MA MA MA EX EX (7.7.6-7).
TRAP_STAGES = ["EX", "EX", ("MA", False, 0), ("MA", False, 0), ("MA", False, 0), "EX", "EX"]
# Interrupt and address error: IF ID EX EX MA MA EX MA EX EX (7.7.7).
INT_STAGES = ["EX", "EX", ("MA", False, 0), ("MA", False, 0), "EX", ("MA", False, 0),
              "EX", "EX"]
SLEEP_OP = 0x001B
ILLEGAL = Kind(TRAP_STAGES, flow="trap")
INTERRUPT = Kind(INT_STAGES, flow="int")
# An IRL interrupt with ICR.VECMD = 1 also reads its vector number from outside (HM
# figure 5.4): one more bus cycle, before the vector table read, that figure 7.95 omits.
INTERRUPT_EXT = Kind(INT_STAGES[:5] + [("MA", False, 0)] + INT_STAGES[5:], flow="int")

_KINDS = {}


def kind_table(sh1):
    if sh1 not in _KINDS:
        table = [None] * 65536
        decode = sh2_ref.decode_table(sh1)
        by_entry = {}
        for pattern, mnemonic, fn, _flags in sh2_ref.INSTRUCTIONS:
            by_entry[id(fn), mnemonic] = pattern
        for op in range(65536):
            entry = decode[op]
            if entry is None:
                continue
            pattern = by_entry[id(entry.fn), entry.mnemonic]
            table[op] = (pattern, entry.mnemonic)
        _KINDS[sh1] = table
    return _KINDS[sh1]


def kind_of(op, sh1):
    if op is None:
        return INTERRUPT                       # a faulted fetch: address error
    info = kind_table(sh1)[op]
    if info is None:
        return ILLEGAL
    pattern, mnemonic = info
    return classify(pattern, mnemonic, op, sh1)


# ---------------------------------------------------------------------------------------
# The stream
# ---------------------------------------------------------------------------------------

class Item:
    """One pipeline occupant: an instruction of the trace (index >= 0), or an interrupt
    or address error that replaced one after its ID (index None)."""
    __slots__ = ("index", "pc", "op", "kind", "taken", "target", "slot", "exc",
                 "if_slot", "id_slot", "stages")

    def __init__(self, index, pc, op, kind):
        self.index, self.pc, self.op, self.kind = index, pc, op, kind
        self.taken = False      # BT/BF/BT/S/BF/S taken
        self.target = False     # fetched by a branch or exception (an IF, not an if)
        self.slot = False       # a delay-slot instruction
        self.exc = False        # this instruction ends in an exception sequence
        self.if_slot = self.id_slot = None
        self.stages = []        # (slot, stage)


def read_stream(path, sh1):
    """The I and X records of a trace, in order, with the SR value each I saw."""
    items = []
    sr = 0xF0
    index = 0
    with open(path, encoding="ascii") as handle:
        for line in handle:
            f = line.split()
            if not f:
                continue
            if f[0] == "I":
                op = None if f[2].startswith("-") else int(f[2], 16)
                it = Item(index, int(f[1], 16), op, kind_of(op, sh1))
                it.exc = op is None
                index += 1
                if it.kind.flow in ("bc", "bcs"):
                    t = sr & 1
                    is_bt = not op & 0x0200                              # BT, BT/S
                    it.taken = bool(t) == is_bt
                items.append(("I", it))
            elif f[0] == "R" and f[1] == "sr":
                sr = int(f[2], 16)
            elif f[0] == "X":
                items.append(("X", int(f[1]), int(f[2], 16), f[4] if len(f) > 4 else None))
    return items


def build(items, ext_vector=False):
    """Turn trace records into pipeline occupants. ext_vector: IRL interrupts fetch
    their vector number from outside (ICR.VECMD = 1)."""
    out = []
    for rec in items:
        if rec[0] == "I":
            out.append(rec[1])
            continue
        _, vec, pushed, tag = rec
        prev = out[-1] if out else None
        if prev is not None and prev.index is not None and (
                prev.kind.flow == "trap" or (prev.exc and prev.op is None)):
            pass                                # TRAPA, illegal, faulted fetch: itself
        elif prev is not None and prev.index is not None and vec in (4, 6) and tag is None:
            prev.kind = ILLEGAL                 # slot illegal on a legal opcode
            prev.exc = True
        else:
            ext = ext_vector and tag is not None and tag.startswith("irl")
            occ = Item(None, pushed, None, INTERRUPT_EXT if ext else INTERRUPT)
            occ.exc = True
            out.append(occ)
    return out


# ---------------------------------------------------------------------------------------
# Slots
# ---------------------------------------------------------------------------------------

def _place(seq, contention):
    slots = {}

    def add(s, entry):
        slots.setdefault(s, []).append(entry)

    prev = None
    prev_gap = 1
    redirect = None
    in_slot = False
    pending_target = None       # the branch target slot, applied after the delay slot
    for it in seq:
        if prev is None:
            if_slot = 0
        else:
            if_slot = prev.id_slot
            if redirect is not None:
                if_slot = max(if_slot, redirect)
        it.target = prev is None or redirect is not None
        it.slot = in_slot
        it.if_slot = if_slot
        id_slot = if_slot + 1
        if prev is not None:
            id_slot = max(id_slot, prev.id_slot + prev_gap)
        it.id_slot = id_slot
        bus = (it.target or (it.pc & 2) == 0) and not (it.exc and it.op is None)
        add(if_slot, ("IF", bus and contention))     # a faulted fetch makes no bus cycle
        it.stages = []
        s = id_slot
        first = True
        for st in it.kind.stages:
            s += 1
            if st == "EX":
                add(s, ("EX", it, first))
                first = False
            elif st == "WB":
                add(s, ("WB",))
            else:
                add(s, ("MA", st[1], st[2], it))
            it.stages.append((s, st))

        flow = it.kind.flow
        gap = it.kind.gap
        redirect = None
        next_in_slot = False
        if it.exc:
            redirect = it.stages[-1][0]
            gap = len(it.kind.stages) + 1
            # overrun fetches: one for an interrupt or address error, two for an illegal
            # instruction (as TRAPA)
            add(id_slot, ("IF", contention and ((it.pc + 2) & 2) == 0))
            if it.kind is ILLEGAL:
                add(id_slot + 1, ("IF", contention and ((it.pc + 4) & 2) == 0))
            pending_target = None
        elif flow == "trap":
            redirect = it.stages[-1][0]
            gap = len(it.kind.stages) + 1
            add(id_slot, ("IF", contention and ((it.pc + 2) & 2) == 0))
            add(id_slot + 1, ("IF", contention and ((it.pc + 4) & 2) == 0))
        elif flow == "bc" and it.taken:
            redirect = id_slot + 2
            gap = 3
            add(id_slot, ("IF", contention and ((it.pc + 2) & 2) == 0))
            add(id_slot + 1, ("IF", contention and ((it.pc + 4) & 2) == 0))
        elif flow == "bcs" and it.taken:
            gap = 2
            next_in_slot = True
            pending_target = id_slot + 2
            add(id_slot + 1, ("IF", contention and ((it.pc + 4) & 2) == 0))
        elif flow == "br":
            next_in_slot = True
            pending_target = id_slot + 2
        elif flow == "rte":
            next_in_slot = True
            pending_target = it.stages[-1][0] + 1
        elif in_slot:
            redirect = pending_target
            pending_target = None
        in_slot = next_in_slot
        prev, prev_gap = it, gap
    # The run ends with SLEEP, which is issued until the IF of the next instruction
    # (figure 7.94): that fetch, in its ID slot, is in no traced record.
    if prev is not None and not prev.exc and prev.kind.flow is None:
        add(prev.id_slot, ("IF", contention and ((prev.pc + 2) & 2) == 0))
    return slots


def load_use(seq):
    """Slots split by a load whose register the next instruction uses (7.5)."""
    split = set()
    for a, b in zip(seq, seq[1:]):
        dest = a.kind.load
        if dest is None or a.exc or b.exc or b.index is None:
            continue
        if b.kind.mac or (b.kind.load == dest and dest not in b.kind.reads):
            continue
        if dest not in b.kind.uses:
            continue
        ma_slot = next(s for s, st in a.stages if st != "EX" and st != "WB")
        b_ex = next((s for s, st in b.stages if st == "EX"), None)
        if b_ex == ma_slot:
            split.add(ma_slot)
    return split


def timing(seq, contention=True):
    """{item: EX end state} for the trace's instructions; and the slot lengths."""
    slots = _place(seq, contention)
    split_lu = load_use(seq) if contention else set()
    state = 0
    busy_end = -1               # last mm state of the multiplier
    ex_end = {}
    lengths = {}
    for s in range(max(slots) + 1):
        entries = slots.get(s, [])
        ma = [e for e in entries if e[0] == "MA"]
        bus_if = any(e[0] == "IF" and e[1] for e in entries)
        length = 1
        if ma:
            assert len(ma) == 1, f"two MAs in slot {s}"
            _, mult, mm, _it = ma[0]
            ma_len = 1
            if mult:
                ma_len = max(1, busy_end - state + 1)
                if mm:
                    busy_end = state + ma_len - 1 + mm
            length = ma_len + (1 if (bus_if or s in split_lu) else 0)
        state += length
        lengths[s] = length
        for e in entries:
            if e[0] == "EX" and e[2]:
                ex_end[id(e[1])] = state - 1
    return [(it, ex_end[id(it)]) for it in seq if it.index is not None
            and id(it) in ex_end], lengths


# ---------------------------------------------------------------------------------------
# Files
# ---------------------------------------------------------------------------------------

def model(ref_path, out_path, sh1, ext_vector=False):
    seq = build(read_stream(ref_path, sh1), ext_vector)
    result, _ = timing(seq)
    with open(out_path, "w", encoding="ascii") as f:
        prev = None
        for it, t in result:
            # "W": the first instruction after a SLEEP. The CPU slept until an interrupt
            # came, so the states since the SLEEP are the bench's, not the pipeline's.
            tag = "W" if prev is not None and prev.op == SLEEP_OP else "E"
            f.write(f"{tag} {it.pc:08x} {t}\n")
            prev = it
    return len(result)


def read_timing(path):
    """[(pc, EX end, after a sleep)]: E records, and the model's W records."""
    out = []
    with open(path, encoding="ascii") as f:
        for line in f:
            p = line.split()
            if p and p[0] in ("E", "W"):
                out.append((int(p[1], 16), int(p[2]), p[0] == "W"))
    return out


def compare(ref_path, rtl_path, limit=8):
    ref, rtl = read_timing(ref_path), read_timing(rtl_path)
    fails = []
    n = min(len(ref), len(rtl))
    if len(rtl) < len(ref):
        fails.append(f"the RTL timed {len(rtl)} instructions, the model {len(ref)}")
    for i in range(1, n):
        if ref[i][0] != rtl[i][0]:
            fails.append(f"#{i}: pc {rtl[i][0]:08x}, the model has {ref[i][0]:08x}")
            break
        dm, dr = ref[i][1] - ref[i - 1][1], rtl[i][1] - rtl[i - 1][1]
        if dm != dr and not ref[i][2]:
            fails.append(f"#{i} {ref[i - 1][0]:08x} -> {ref[i][0]:08x}: {dr} states, "
                         f"the model {dm}")
            if len(fails) >= limit:
                break
    total_m = ref[n - 1][1] - ref[0][1] if n else 0
    total_r = rtl[n - 1][1] - rtl[0][1] if n else 0
    return fails, total_m, total_r


# ---------------------------------------------------------------------------------------
# Selftest: the manual's figures
# ---------------------------------------------------------------------------------------

def _seq(ops, base=0x1000, sh1=False, taken=()):
    seq = []
    pc = base
    for i, op in enumerate(ops):
        if isinstance(op, tuple):            # (pc, op): a jump in the stream
            pc, op = op
        it = Item(i, pc, op, kind_of(op, sh1))
        it.taken = i in taken
        seq.append(it)
        pc += 2
    return seq


def _deltas(seq, contention=True):
    result, lengths = timing(seq, contention)
    t = [x for _, x in result]
    return [b - a for a, b in zip(t, t[1:])], lengths


NOP = 0x0009
ADD_R1_R2 = 0x321C          # ADD R1,R2
MOVW_R0_R1 = 0x6101         # MOV.W @R0,R1
MOVL_R4_R5 = 0x6542         # MOV.L @R4,R5
MOVL_ST = 0x2462            # MOV.L R6,@R4
MACW = 0x412F               # MAC.W @R2+,@R1+
MACL = 0x012F               # MAC.L @R2+,@R1+
MULS = 0x232F               # MULS.W R2,R3
DMULS = 0x332D              # DMULS.L R2,R3
STS_MACL = 0x041A           # STS MACL,R4
STSL_MACL = 0x4512          # STS.L MACL,@-R5
LDS_MACL = 0x441A           # LDS R4,MACL
TAS = 0x461B                # TAS.B @R6
ANDB = 0xCD01               # AND.B #1,@(R0,GBR)
LDCL = 0x4607               # LDC.L @R6+,SR
STCL = 0x4603               # STC.L SR,@-R6
BT = 0x8902                 # BT +4 (target pc+8)
BTS = 0x8D02                # BT/S
BRA = 0xA002                # BRA
RTE = 0x002B
TRAPA = 0xC320


def selftest():
    fails = []

    def check(name, got, want):
        if got != want:
            fails.append(f"{name}: got {got}, the manual {want}")

    # Table B.1 counts, no contention (every fetch an if): instruction then NOPs.
    def count(op, want, taken=False, sh1=False):
        seq = _seq([op, NOP, NOP, NOP], sh1=sh1, taken={0} if taken else ())
        d, _ = _deltas(seq, contention=False)
        check(f"B.1 {op:04x}{' taken' if taken else ''}", d[0], want)

    count(NOP, 1)
    count(ADD_R1_R2, 1)
    count(MOVW_R0_R1, 1)
    count(MOVL_ST, 1)
    count(STCL, 2)
    count(LDCL, 3)
    count(ANDB, 3)
    count(TAS, 4)
    count(MULS, 1)
    count(DMULS, 2)
    count(MACW, 2)
    count(MACL, 2)
    count(BT, 1)
    count(BTS, 1)
    # taken branches: the target is the next item in the stream
    for op, want in ((BT, 3), (BTS, 2), (BRA, 2)):
        ops = [op, NOP, (0x2000, NOP), NOP, NOP] if op != BT else [op, (0x2000, NOP), NOP, NOP]
        seq = _seq(ops, taken={0})
        d, _ = _deltas(seq, contention=False)
        check(f"B.1 {op:04x} taken", d[0] + (d[1] if op != BT else 0), want + (1 if op != BT else 0))
    seq = _seq([RTE, NOP, (0x2000, NOP), NOP, NOP])
    d, _ = _deltas(seq, contention=False)
    check("B.1 RTE", d[0], 4)
    seq = _seq([TRAPA, (0x3000, NOP), NOP, NOP])
    d, _ = _deltas(seq, contention=False)
    check("B.1 TRAPA", d[0], 8)

    # Figure 7.6: a load's MA meeting a bus IF splits the slot.
    seq = _seq([MOVL_R4_R5, MOVL_R4_R5, NOP, NOP, NOP, NOP, NOP], base=0x1002)
    d, _ = _deltas(seq)
    # #1 at 1002 (IF, target), MA in slot 3 with the IF of #4 (0x1008: a bus IF): the
    # slot splits, and #2's EX, in it, ends a state later; #2's MA meets an if (100A)
    check("7.6 split", d[:4], [2, 1, 1, 1])
    # Figure 7.8: a load at 4n: its MA meets an if (no split)
    seq = _seq([MOVL_R4_R5, NOP, NOP, NOP, NOP], base=0x1000)
    d, _ = _deltas(seq)
    check("7.8 no split", d[:3], [1, 1, 1])
    # Figure 7.9: load-use (no contention: the split is the load's)
    seq = _seq([MOVW_R0_R1, ADD_R1_R2, NOP, NOP])
    d, _ = _deltas(seq, contention=False)
    check("7.9 load-use (no IF contention)", d[:2], [1, 1])
    seq = _seq([MOVW_R0_R1, ADD_R1_R2, NOP, NOP], base=0x1000)
    d, lengths = _deltas(seq)
    check("7.9 load-use split", d[:2], [2, 1])
    # 7.24: MAC.W, MAC.W: 2 states each, the second's last MA meets the first's last mm
    seq = _seq([MACW, MACW, NOP, NOP, NOP])
    d, lengths = _deltas(seq, contention=False)
    check("7.24 MAC.W MAC.W", d[:2], [2, 2])
    # 7.27: MAC.L after MAC.W: likewise no stretch
    seq = _seq([MACW, MACL, NOP, NOP, NOP])
    d, _ = _deltas(seq, contention=False)
    check("7.27 MAC.W MAC.L", d[:2], [2, 2])
    # 7.28: MULS.W right after MAC.W: its MA stretched to two states
    seq = _seq([MACW, MULS, NOP, NOP, NOP])
    d, _ = _deltas(seq, contention=False)
    check("7.28 MAC.W MULS.W", d[:3], [2, 2, 1])
    # 7.28 second case: one instruction between: no stretch
    seq = _seq([MACW, NOP, MULS, NOP, NOP, NOP])
    d, _ = _deltas(seq, contention=False)
    check("7.28 MAC.W x MULS.W", d[:4], [2, 1, 1, 1])
    # 7.29: DMULS.L after MAC.W: no stretch
    seq = _seq([MACW, DMULS, NOP, NOP, NOP])
    d, _ = _deltas(seq, contention=False)
    check("7.29 MAC.W DMULS.L", d[:2], [2, 2])
    # 7.64: MAC.L right after DMULS.L: its second MA stretched to three states; the
    # third instruction's EX shares that slot
    seq = _seq([DMULS, MACL, NOP, NOP, NOP, NOP])
    d, _ = _deltas(seq, contention=False)
    check("7.64 DMULS.L MAC.L", d[:3], [2, 4, 1])
    # 7.68: MULS.W right after DMULS.L: its MA stretched to four states
    seq = _seq([DMULS, MULS, NOP, NOP, NOP])
    d, _ = _deltas(seq, contention=False)
    check("7.68 DMULS.L MULS.W", d[:3], [2, 4, 1])
    # 7.68 second case: three unrelated instructions between: no stretch
    seq = _seq([DMULS, NOP, NOP, NOP, MULS, NOP, NOP])
    d, _ = _deltas(seq, contention=False)
    check("7.68 DMULS.L xxx MULS.W", d[:5], [2, 1, 1, 1, 1])
    # 7.49-style: STS MACL right after MULS.W waits for the product
    seq = _seq([MULS, STS_MACL, NOP, NOP, NOP])
    d, _ = _deltas(seq, contention=False)
    check("MULS.W STS", d[:3], [1, 2, 1])
    # SH-1: MULS.W runs three mm cycles
    seq = _seq([MULS, STS_MACL, NOP, NOP, NOP], sh1=True)
    d, _ = _deltas(seq, contention=False)
    check("SH-1 MULS.W STS", d[:3], [1, 3, 1])
    for f in fails:
        print("FAIL", f)
    print(f"sh2_timing selftest: {'FAIL' if fails else 'PASS'}")
    return 1 if fails else 0


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = p.add_subparsers(dest="cmd", required=True)
    m = sub.add_parser("model")
    m.add_argument("--ref", required=True)
    m.add_argument("--out", required=True)
    m.add_argument("--sh1", action="store_true")
    m.add_argument("--ext-vector", action="store_true",
                   help="IRL interrupts fetch their vector number (ICR.VECMD = 1)")
    c = sub.add_parser("compare")
    c.add_argument("--ref", required=True)
    c.add_argument("--rtl", required=True)
    sub.add_parser("selftest")
    a = p.parse_args(argv)
    if a.cmd == "selftest":
        return selftest()
    if a.cmd == "model":
        n = model(a.ref, a.out, a.sh1, a.ext_vector)
        print(f"sh2_timing model: {n} instructions")
        return 0
    fails, tm, tr = compare(a.ref, a.rtl)
    for f in fails:
        print(f)
    print(f"sh2_timing compare: {'FAIL' if fails else 'PASS'} (RTL {tr} states, model {tm})")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
