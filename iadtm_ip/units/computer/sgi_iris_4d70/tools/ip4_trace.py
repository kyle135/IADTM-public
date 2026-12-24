#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Compares an RTL instruction trace of the IP4 board with the reference model, ip4sim.py.

usage: ip4_trace.py <prom.bin> <trace> [--disk IMAGE] [--idprom F] [--sysid F] [--nvram F] [--switches N]

hvl/ip4_trace_monitor.sv writes the trace (its header lists the records). The model runs one
instruction for each I record. Every PC, instruction word, register write, store on the bus
(address, lanes, data) and exception (code, EPC, BD, CE, BadVAddr) must be the model's.

What depends on time comes from the RTL, as an instruction-level model cannot know it:
  * where an interrupt is taken. The model must have it enabled, and the EPC and BD must be
    its own; whether the source was due is not checked;
  * the timer and local I/O bits of Cause (14, 12, 11) that MFC0 reads;
  * CP0 Random, which counts clocks;
  * the data an isolated load reads from an invalid cache line (undefined; SR.CM is compared);
  * (not time) a cached partial store invalidates its data cache line, r3000_caches' R2000
    setting, where the model updates it: software sees only SR.CM differ;
  * reads of the TIMED registers below, among them what is typed on a serial port. Any other device read must match.
Cause.CE, undefined after any exception but Coprocessor Unusable, is taken as 0 there, and at a CPU reset the model's registers are cleared as the RTL's are (a real R2000 leaves them
undefined).
Those reads are counted, and the count that differed from the model is printed.
"""
import argparse, collections, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ip4sim                                                   # noqa: E402
from ip4sim import BusError, Exc, M32, ip7sim, scsi             # noqa: E402

LOOKAHEAD = 400                                                 # records read past the current one
TIMED_IP = 0x5800


def timed(pa):
    """The name of a device register whose value depends on time, or None."""
    if 0x1FB80000 <= pa < 0x1FB80100:
        reg = ((pa - 0x1FB80000) >> 2) >> 2
        return {3: 'DUART RHR', 11: 'DUART RHR', 1: 'DUART SR', 9: 'DUART SR', 5: 'DUART ISR'}.get(reg)
    if 0x1FB40000 <= pa < 0x1FB40010:
        return 'PIT'
    if pa & ~3 == 0x1F980000:
        return 'LIO ISR'
    if pa == 0x1FB00001:
        return 'SCSI AUX'
    if pa & ~3 == 0x1FBC0000 + 4 * 0x7FF:
        return 'DS1215'
    return None


class Mismatch(Exception):
    pass


class Regs(list):
    """The GPRs, noting which one an instruction writes."""
    wrote = None

    def __setitem__(self, n, v):
        super().__setitem__(n, v)
        if n:
            self.wrote = n


class Model(ip4sim.IP4):
    def __init__(self, *a):
        super().__init__(*a)
        self.r = Regs(self.r)
        self.stores = collections.deque()                       # on the bus: (word address, lanes, data)
        self.dev = None                                         # (address, size) of a timed read
        self.part = None
        self.invalid = False                                    # an isolated load read an invalid line
        self.taken = None
        self.rand = None

    def tick(self):
        pass                                                    # the RTL says when interrupts come

    def tx(self, name, ch, v):
        pass

    def io_read(self, pa, size):
        v = super().io_read(pa, size)
        if self.vme_ram(pa) is None and timed(pa):
            self.dev = (pa, size)
        return v

    def load(self, va, size, signed=False):
        v = super().load(va, size, signed)
        if self.status & 0x10000:                               # isolated: is the line it selects valid?
            tag = self.cache_for_data()[1]
            self.invalid = tag[((va & 0x1FFFFFFF) >> 2) & (len(tag) - 1)] == -1
        return v

    def store(self, va, size, v):
        iso = self.status & 0x10000
        super().store(va, size, v)
        if iso:
            return
        pa, cached = self.translate(va, True)
        o = pa & 3
        be = ((0xF << (4 - size)) & 0xF) >> o
        v = (v & ((1 << (8 * size)) - 1)) << (8 * (4 - size - o))
        if self.part is not None:                               # SWL, SWR: bytes of one store
            be, v = be | self.part[1], v | self.part[2]
            self.part = (pa & ~3, be, v)
        else:
            self.stores.append((pa & ~3, be, v))
        if cached and be != 0xF:                                # r3000_caches with R2000 = 1
            tag = self.cache_for_data()[1]
            tag[(pa >> 2) & (len(tag) - 1)] = -1

    def take(self, e, pc, in_delay):
        super().take(e, pc, in_delay)
        if e.code != 11:
            self.cause &= ~0x30000000                           # CE: undefined but for CpU; the RTL clears it
        self.taken = e.code

    def one(self, pc_want, ins_want):
        """One instruction, with no interrupt."""
        pc, in_delay = self.pc, self.in_delay
        self.r.wrote = self.dev = self.part = self.taken = None
        self.invalid = False
        if pc != pc_want:
            raise Mismatch('PC %08x, the model is at %08x' % (pc_want, pc))
        try:
            ins = self.fetch(pc)
            if ins != ins_want:
                raise Mismatch('instruction %08x, the model fetches %08x' % (ins_want, ins))
            op = ins >> 26
            if op in (0x2A, 0x2E):                              # SWL, SWR: the model stores bytes
                self.part = (0, 0, 0)
            if self.rand is not None:                           # TLBWR, MFC0 of Random
                self.icount = 63 - self.rand
            self.in_delay = False
            self.pc, self.npc = self.npc, (self.npc + 4) & M32
            self.execute(ins, pc)
            if self.part:
                self.stores.append(self.part)
        except Exc as e:
            self.in_delay = False
            self.r.wrote = None
            self.take(e, pc, in_delay)
        except BusError:
            self.in_delay = False
            self.r.wrote = None
            self.take(Exc(7), pc, in_delay)
        self.r[0] = 0
        self.icount += 1

    def interrupt(self):
        in_delay, self.in_delay = self.in_delay, False
        self.take(Exc(0), self.pc, in_delay)


class Trace:
    """The records, a queue for each kind with the I, X and Z records in one order."""
    def __init__(self, f):
        self.f, self.eof = f, False
        self.main, self.q = collections.deque(), {'R': collections.deque(), 'S': collections.deque()}

    def fill(self):
        while not self.eof and len(self.main) < LOOKAHEAD and not (self.main and self.main[-1][0] == 'Z'):
            line = self.f.readline()
            if not line.endswith('\n'):                         # the end, or a line cut short
                self.eof = True
                break
            t = line.split()
            if t[0] == 'R':
                self.q['R'].append((int(t[1]), int(t[2], 16)))
            elif t[0] == 'S':
                self.q['S'].append((int(t[1], 16), int(t[2], 16), int(t[3], 16)))
            elif t[0] in 'XW':
                self.main.append((t[0], int(t[1])) + tuple(int(x, 16) for x in t[2:]))
            else:
                self.main.append((t[0],) + tuple(int(x, 16) for x in t[1:]))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('prom')
    ap.add_argument('trace')
    ap.add_argument('--ram', type=int, default=8)
    ap.add_argument('--disk')
    ap.add_argument('--idprom')
    ap.add_argument('--sysid')
    ap.add_argument('--nvram')
    ap.add_argument('--switches', type=lambda x: int(x, 0), default=0)
    a = ap.parse_args()

    def image(path):
        with open(path, 'rb') as f:
            return f.read()
    m = Model(image(a.prom), a.ram, None, b'', image(a.nvram) if a.nvram else None)
    m.in_delay, m.unmapped, m.switches = False, 'berr', a.switches
    if a.idprom:
        m.idprom = image(a.idprom)
    if a.sysid:
        m.sysid_prom = image(a.sysid)
    if a.disk:
        m.scsi.targets[1] = scsi.ScsiDisk(a.disk)
    m.scsi.log = None

    n = collections.Counter()
    seen, differ = collections.Counter(), collections.Counter()
    codes = collections.Counter()
    last = collections.deque(maxlen=12)
    due = 0                                                     # instructions with a software interrupt due
    f = sys.stdin if a.trace == '-' else open(a.trace)
    t = Trace(f)
    rq, sq = t.q['R'], t.q['S']
    try:
        while True:
            t.fill()
            if not t.main:
                break
            rec = t.main.popleft()
            if rec[0] == 'Z':
                # What was in the pipeline when the reset came may have no R or S record
                if rq or len(m.stores) > 1 or sq:
                    raise Mismatch('at a reset: %d register writes and %d stores left over' % (len(rq), len(sq)))
                if not m.reset_pending:
                    raise Mismatch('the CPU was reset, the model asked for no reset')
                m.stores.clear()
                m.soft_reset()
                m.r[:] = [0] * 32                               # undefined after a reset; the RTL clears them
                m.hi = m.lo = 0
                m.fgr[:] = [0] * len(m.fgr)
                m.fcr31, m.flatch = 0, None
                n['resets'] += 1
                continue
            if rec[0] == 'W':
                m.rand = rec[1]
                continue
            if rec[0] == 'X':
                _, code, cause, epc, bad = rec
                if code != 0:
                    raise Mismatch('exception %d with no instruction' % code)
                im = m.status & 0xFF00
                if not (m.status & 1 and im & cause):
                    raise Mismatch('interrupt (Cause %08x), masked in the model: SR %08x' % (cause, m.status))
                m.interrupt()
                due = 0
                if (epc, cause >> 31) != (m.epc, m.cause >> 31):
                    raise Mismatch('interrupt: EPC %08x BD %d, the model %08x %d'
                                   % (epc, cause >> 31, m.epc, m.cause >> 31))
                n['interrupts'] += 1
                continue
            _, pc, ins = rec
            last.append('%08x %08x' % (pc, ins))
            m.one(pc, ins)
            m.rand = None
            n['instructions'] += 1
            due = due + 1 if m.status & 1 and m.status & m.cause & 0x300 else 0
            if due > 8:
                raise Mismatch('no interrupt, 8 instructions after a software interrupt was due')
            if m.taken is not None:
                if not t.main or t.main[0][0] != 'X':
                    raise Mismatch('the model takes exception %d, the RTL none' % m.taken)
                _, code, cause, epc, bad = t.main.popleft()
                mask = 0xB000007C if code == 11 else 0x8000007C # BD, CE and ExcCode
                if (cause ^ m.cause) & mask or epc != m.epc or (1 <= code <= 5 and bad != m.badvaddr):
                    raise Mismatch('exception: Cause %08x EPC %08x BadVAddr %08x, the model %08x %08x %08x'
                                   % (cause, epc, bad, m.cause, m.epc, m.badvaddr))
                n['exceptions'] += 1
                codes[code] += 1
            elif t.main and t.main[0][0] == 'X' and t.main[0][1] != 0:
                raise Mismatch('exception %d, the model takes none' % t.main[0][1])
            if m.r.wrote is not None:
                w = m.r.wrote
                if not rq:
                    if t.eof or (t.main and t.main[-1][0] == 'Z'):  # cut off by the end or a reset
                        continue
                    raise Mismatch('no register write; the model writes $%d = %08x' % (w, m.r[w]))
                reg, v = rq.popleft()
                if reg != w:
                    raise Mismatch('writes $%d = %08x, the model $%d = %08x' % (reg, v, w, m.r[w]))
                if v != m.r[w]:
                    d = v ^ m.r[w]
                    if ins >> 21 == 0x200 and (ins >> 11) & 31 == 0 and v & m.r[w] & 0x80000000:
                        m.index = v                             # after a TLBP that failed only P counts
                    elif m.invalid:
                        differ['invalid cache line'] += 1
                    elif m.dev:
                        differ[timed(m.dev[0])] += 1
                    elif not (ins >> 21 == 0x200 and (ins >> 11) & 31 == 13 and not d & ~TIMED_IP):
                        raise Mismatch('$%d = %08x, the model has %08x' % (reg, v, m.r[w]))
                    else:
                        differ['Cause'] += 1
                    m.r[w] = v
                if m.invalid:
                    seen['invalid cache line'] += 1
                elif m.dev:
                    seen[timed(m.dev[0])] += 1
                elif ins >> 21 == 0x200 and (ins >> 11) & 31 == 13:
                    seen['Cause'] += 1
                n['register writes'] += 1
            while m.stores and sq:
                s, w = sq.popleft(), m.stores.popleft()
                if s != w:
                    raise Mismatch('stores %08x lanes %x data %08x, the model %08x %x %08x' % (s + w))
                n['stores'] += 1
            if len(m.stores) > 4:
                raise Mismatch('no store; the model stored %08x %x %08x' % m.stores[0])
        # The simulation may stop with one store on the bus and its instruction still in EX
        if rq or len(sq) > 1 or len(m.stores) > 4:
            raise Mismatch('at the end: %d register writes, %d stores left over' % (len(rq), len(sq)))
        if n['instructions'] == 0:
            raise Mismatch('the trace is empty')
    except Mismatch as e:
        print('ip4_trace: FAIL after %d instructions: RTL %s' % (n['instructions'], e))
        for x in last:
            print('    ' + x)
        sys.exit(1)
    print('ip4_trace: PASS ' + ', '.join('%d %s' % (n[k], k) for k in
          ('instructions', 'register writes', 'stores', 'exceptions', 'interrupts', 'resets')))
    print('ip4_trace: exception codes ' + ' '.join('%d:%d' % c for c in sorted(codes.items())))
    print('ip4_trace: timed reads taken from the RTL (differed/all) ' +
          ', '.join('%s %d/%d' % (k, differ[k], seen[k]) for k in sorted(seen)))


if __name__ == '__main__':
    main()
