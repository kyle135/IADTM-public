#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Minimal SGI IP7 (4D/340) reference model: a big-endian R3000 that runs the CPU PROM.

usage: ip7sim.py <prom.bin> [--max N] [--ram MB] [--trace] [--io-log FILE] [--input TEXT]

Models: the MIPS-I integer ISA, the R3000 CP0 (KU/IE stack, RFE, 64-entry TLB, BEV
vectors, cache isolation and swap), RAM, and the devices found in the PROM so far
(see doc/prom_analysis.md). Every other I/O access is logged and reads 0.
"""
import sys, argparse, collections, struct, math

M32 = 0xFFFFFFFF

class BusError(Exception):
    pass

class Halt(Exception):
    pass

def sx16(v):
    return v - 0x10000 if v & 0x8000 else v

def s32(v):
    return v - 0x100000000 if v & 0x80000000 else v

# ---------------------------------------------------------------- devices
class Duart2681:
    """SCN2681: registers every 16 bytes, byte at the lowest address of each."""
    def __init__(self, name, out):
        self.name, self.out = name, out
        self.mr = [[0, 0], [0, 0]]
        self.mrp = [0, 0]
        self.rx = [collections.deque(), collections.deque()]
        self.imr = 0
        self.opr = 0

    def loopback(self, ch):
        return (self.mr[ch][1] >> 6) & 3 in (1, 2)   # auto echo / local loopback

    def read(self, reg):
        ch = 1 if reg >= 8 else 0
        r = reg & 7
        if r == 0:                                    # MR1/MR2
            v = self.mr[ch][self.mrp[ch]]
            self.mrp[ch] = 1
            return v
        if r == 1:                                    # SR
            return 0x0C | (1 if self.rx[ch] else 0)  # TxEMT | TxRDY | RxRDY
        if r == 3:                                    # RHR
            return self.rx[ch].popleft() if self.rx[ch] else 0
        if reg == 5:                                  # ISR
            return 0x11 | (0x02 if self.rx[0] else 0) | (0x20 if self.rx[1] else 0)
        if reg == 0xD:                                # input port
            return 0
        return 0

    def write(self, reg, v):
        ch = 1 if reg >= 8 else 0
        r = reg & 7
        if r == 0:
            self.mr[ch][self.mrp[ch]] = v
            self.mrp[ch] = 1
        elif r == 2:                                  # CR
            if (v >> 4) & 7 == 1:
                self.mrp[ch] = 0
            elif (v >> 4) & 7 == 2:
                self.rx[ch].clear()
        elif r == 3:                                  # THR
            if self.loopback(ch):
                self.rx[ch].append(v)
            elif self.out:
                self.out(self.name, ch, v)
        elif reg == 5:
            self.imr = v
        elif reg == 0xE:
            self.opr |= v
        elif reg == 0xF:
            self.opr &= ~v

class Machine:
    # With the cache isolated, do uncached loads and stores go to it as well? The IP7 PROM's cache
    # test keeps its stack in kseg1 meanwhile, so not here; the IP4 PROM needs it (ip4sim.py).
    ISOLATE_UNCACHED = False

    def __init__(self, prom, ram_mb=16, cpu=0, io_log=None, console_input=b''):
        self.prom = prom
        self.main = ram_mb << 20
        self.alias = True                                  # physical 0 aliases 0x1000_0000
        self.ram = bytearray(self.main + self.LOCAL)
        self.cpu_id = cpu
        self.r = [0] * 32
        self.hi = self.lo = 0
        self.pc = 0xBFC00000
        self.npc = self.pc + 4
        # CP0
        self.status = 0x00400000
        self.cause = 0
        self.epc = 0
        self.badvaddr = 0
        self.context = 0
        self.entryhi = 0
        self.entrylo = 0
        self.index = 0
        self.tlb = [(0, 0)] * 64
        self.prid = 0x0230                                 # R3000A; Gate 1 to confirm
        self.random = 63
        # caches (direct mapped, word granular, tags ignored)
        n = 64 * 1024 // 4                                 # 64 KB each, one-word lines
        self.dcache = ([0] * n, [-1] * n)                  # (data, tag = word address or -1)
        self.icache = ([0] * n, [-1] * n)
        self.map_ram = {}
        self.map_sel = 0
        self.io_type = 3                                   # IO3; to confirm
        self.icount = 0
        self.leds = None
        self.io = collections.Counter()
        self.io_first = {}
        self.io_log = io_log
        self.console = []
        self.duart0 = Duart2681('duart0', self.tx)
        self.duart2 = Duart2681('duart2', None)
        self.hw_ip = 0                                     # Cause IP bits driven by devices
        self.timer_count = [0, 0, 0]
        self.timer_next = [None, None]                     # icount of the next tick
        self.timer_lsb = [True, True, True]
        self.TICK = 1000                                   # instructions per timer input count
        # R3010
        self.fgr = [0] * 32
        self.fcr31 = 0
        self.fcr0 = 0x0300                                 # R3010 implementation 3; Gate 1 to confirm
        for b in console_input:
            self.duart0.rx[0].append(b)
        self.regs = {}                                     # misc I/O registers by phys addr
        self.wbflush_addr = 0x1C000000
        self.unmapped = 'berr'
        self.low_log = None
        self.low_seen = set()
        self.cur_pc = 0

    # ------------------------------------------------------------ console
    def tx(self, name, ch, v):
        c = chr(v)
        self.console.append(c)
        sys.stdout.write(c if ch == 0 else '')
        sys.stdout.flush()

    # ------------------------------------------------------------ address translation
    def translate(self, va, write):
        if va < 0x80000000 or va >= 0xC0000000:
            if va >= 0x80000000 and (self.status & 2):      # kseg2 from user mode
                raise BusError('kseg2 user')
            vpn = va & 0xFFFFF000
            asid = self.entryhi & 0xFC0
            for hi, lo in self.tlb:
                if (hi & 0xFFFFF000) == vpn and ((lo & 0x100) or (hi & 0xFC0) == asid):
                    if not lo & 0x200:
                        self.tlb_exc(va, write, refill=False)
                    if write and not lo & 0x400:
                        self.badvaddr = va
                        self.set_entryhi_from(va)
                        raise Exc(1)                         # TLB modified
                    return (lo & 0xFFFFF000) | (va & 0xFFF), not (lo & 0x800)
            self.tlb_exc(va, write, refill=True)
        if va < 0xA0000000:
            return va - 0x80000000, True                    # kseg0 cached
        return va - 0xA0000000, False                       # kseg1 uncached

    def set_entryhi_from(self, va):
        self.entryhi = (va & 0xFFFFF000) | (self.entryhi & 0xFC0)
        self.context = (self.context & 0xFFE00000) | ((va >> 10) & 0x1FFFFC)

    def tlb_exc(self, va, write, refill):
        self.badvaddr = va
        self.set_entryhi_from(va)
        raise Exc(3 if write else 2, utlb=refill and va < 0x80000000)

    # ------------------------------------------------------------ physical bus
    LOCAL = 1 << 20                                        # separate low window when not aliased

    def ram_phys(self, pa):
        # Main memory is at physical 0x1000_0000 (the PROM tests it there, through
        # 0xB000_0000). With alias (the default) physical 0 shows the same memory, which
        # the kseg0 exception vectors at 0x8000_0000 use.
        if 0x10000000 <= pa < 0x10000000 + self.main:
            return pa - 0x10000000
        if pa < (self.main if self.alias else self.LOCAL):
            return pa if self.alias else self.main + pa
        return None

    def log_io(self, kind, pa, size, v):
        key = (pa, kind)
        self.io[key] += 1
        if key not in self.io_first:
            self.io_first[key] = (self.pc, v)
        if self.io_log:
            self.io_log.write('%10d %08X %s%d %08X %s\n' % (self.icount, self.pc, kind, size, pa,
                                                            '' if v is None else '%X' % v))

    # Physical ranges that answer. Anything else raises a bus error on a read, the way a
    # probe of an absent board does. Widen this as Gate 1 identifies devices.
    MAPPED = [
        (0x17F00000, 0x18000000, 'IO board / sync bus space'),   # 0x1700_0000 is graphics
        (0x1C000000, 0x1C000004, 'write-buffer flush'),
        (0x1C800000, 0x1C900000, 'unknown 1C8'),
        (0x1F000000, 0x1F000010, 'CPU board status/control'),
        (0x1F080000, 0x1F080010, 'MPSR'),
        (0x1F100000, 0x1F100010, 'unknown 1F1'),
        (0x1F200000, 0x1F200010, 'LEDs'),
        (0x1F400000, 0x1F410000, 'I/O mapper table'),
        (0x1F600000, 0x1F600010, 'interval timer'),
        (0x1FA00000, 0x1FA00100, 'DUART 0'),
        (0x1F180000, 0x1F180010, 'timer 1 acknowledge'),
        (0x1F800000, 0x1F800100, 'DUART 2'),
        (0x1E400000, 0x1E400100, 'sync bus controller'),
    ]

    def mapped(self, pa):
        for lo, hi, _ in self.MAPPED:
            if lo <= pa < hi:
                return True
        return False

    def io_read(self, pa, size):
        v = 0
        if not (0x1FC00000 <= pa < 0x1FC80000) and not self.mapped(pa):
            self.log_io('R!', pa, size, None)
            if self.unmapped == 'berr':
                raise BusError(pa)
            return ((1 << (8 * size)) - 1) if self.unmapped == 'ones' else 0
        if 0x1FC00000 <= pa < 0x1FC80000:
            off = (pa - 0x1FC00000) % len(self.prom)
            return int.from_bytes(self.prom[off:off + size], 'big')
        if pa == 0x1F000000:
            v = (self.cpu_id & 7) | 0x8                 # bit 3 = 1, bit 7 = 0: an IP7
        elif 0x1FA00000 <= pa < 0x1FA00100 and size == 1:
            v = self.duart0.read((pa - 0x1FA00000) >> 4)
        elif 0x1F800000 <= pa < 0x1F800100 and size == 1:
            v = self.duart2.read((pa - 0x1F800000) >> 4)
        elif pa == 0x1F100000:
            self.hw_ip &= ~0x1000                        # timer 0 acknowledge (IP4)
        elif pa == 0x1F180000:
            self.hw_ip &= ~0x4000                        # timer 1 acknowledge (IP6)
        elif pa == 0x17FFFFF0:
            v = self.io_type                             # IO board type byte
        elif pa == 0x17F28000 and size == 4:
            v = (self.map_ram.get(self.map_sel, 0) << 12) & M32   # I/O map read port
        else:
            v = self.reg_read(pa, size)
            if 0x1E400040 <= pa < 0x1E400080:            # SBC level regs clear the pending reg
                self.reg_write(0x1E4000D8, 4, 0)
            elif pa == 0x1E400080:
                self.reg_write(0x1E4000C8, 4, 0)
            elif pa == 0x1E4000A0:
                self.reg_write(0x1E4000D0, 4, 0)
        self.log_io('R', pa, size, v)
        return v

    def reg_read(self, pa, size):
        g = self.regs.get
        v = 0
        for k in range(size):
            v = (v << 8) | g(pa + k, 0)
        return v

    def reg_write(self, pa, size, v):
        for k in range(size):
            self.regs[pa + k] = (v >> (8 * (size - 1 - k))) & 0xFF

    def io_write(self, pa, size, v):
        if not self.mapped(pa):
            self.log_io('W!', pa, size, v)
            return
        self.log_io('W', pa, size, v)
        if pa == 0x1F200001:
            self.leds = (~v) & 0xFF
            return
        if 0x1FA00000 <= pa < 0x1FA00100 and size == 1:
            self.duart0.write((pa - 0x1FA00000) >> 4, v)
            return
        if 0x1F800000 <= pa < 0x1F800100 and size == 1:
            self.duart2.write((pa - 0x1F800000) >> 4, v)
            return
        if 0x1F600000 <= pa < 0x1F600010 and size == 1:
            self.timer_write((pa - 0x1F600000) >> 2, v)
        if pa == 0x17FA0000 and size == 4:              # I/O map write: index << 16 | value
            self.map_ram[(v >> 16) & 0xFFF] = v & 0xFFFF
            return
        if pa == 0x17FB0000 and size == 4:              # I/O map select
            self.map_sel = (v >> 16) & 0xFFF
            return
        self.reg_write(pa, size, v)

    # ---- R3000 caches: direct mapped, one-word lines, physically tagged, write-through
    def cache_for_data(self):
        return self.icache if self.status & 0x20000 else self.dcache   # SwC swaps them

    @staticmethod
    def cline(cache, pa):
        return (pa >> 2) & (len(cache[0]) - 1)

    def load(self, va, size, signed=False):
        if va & (size - 1):
            self.badvaddr = va
            raise Exc(4)
        pa, cached = self.translate(va, False)
        sh = (4 - size - (pa & 3)) * 8
        mask = (1 << (8 * size)) - 1
        if self.status & 0x10000 and (cached or self.ISOLATE_UNCACHED):  # IsC: loads come from the D-cache
            data, tag = self.cache_for_data()
            i = (pa >> 2) & (len(data) - 1)
            if tag[i] != pa >> 2:
                self.status |= 0x80000                   # CM: the isolated load missed
            else:
                self.status &= ~0x80000
            v = (data[i] >> sh) & mask
        else:
            o = self.ram_phys(pa)
            if o is None and cached and 0x1FC00000 <= pa < 0x1FC80000:
                data, tag = self.cache_for_data()       # cached PROM reads go through the D-cache
                i = (pa >> 2) & (len(data) - 1)
                if tag[i] != pa >> 2:
                    data[i] = self.io_read(pa & ~3, 4)
                    tag[i] = pa >> 2
                    self.status |= 0x80000
                else:
                    self.status &= ~0x80000
                v = (data[i] >> sh) & mask
            elif o is None:
                v = self.io_read(pa, size)
            elif cached:
                data, tag = self.cache_for_data()
                i = (pa >> 2) & (len(data) - 1)
                if tag[i] != pa >> 2:                    # miss: refill the word
                    w = o & ~3
                    data[i] = int.from_bytes(self.ram[w:w + 4], 'big')
                    tag[i] = pa >> 2
                    self.status |= 0x80000               # CM follows the last D-cache load
                else:
                    self.status &= ~0x80000
                v = (data[i] >> sh) & mask
            else:
                v = int.from_bytes(self.ram[o:o + size], 'big')
        if signed and v & (1 << (8 * size - 1)):
            v -= 1 << (8 * size)
        return v & M32

    def store(self, va, size, v):
        if va & (size - 1):
            self.badvaddr = va
            raise Exc(5)
        pa, cached = self.translate(va, True)
        v &= (1 << (8 * size)) - 1
        if self.status & 0x10000 and (cached or self.ISOLATE_UNCACHED):  # IsC: stores reach the cache only
            data, tag = self.cache_for_data()
            i = (pa >> 2) & (len(data) - 1)
            if size == 4:
                data[i] = v
                tag[i] = pa >> 2
            else:
                tag[i] = -1                              # a partial store invalidates the line
            return
        o = self.ram_phys(pa)
        if o is None:
            if cached and 0x1FC00000 <= pa < 0x1FC80000:
                # Write-through to ROM changes nothing there, but the D-cache keeps it.
                data, tag = self.cache_for_data()
                i = (pa >> 2) & (len(data) - 1)
                if size == 4:
                    data[i] = v
                    tag[i] = pa >> 2
                elif tag[i] == pa >> 2:
                    sh = (4 - size - (pa & 3)) * 8
                    m_ = ((1 << (8 * size)) - 1) << sh
                    data[i] = (data[i] & ~m_ & M32) | (v << sh)
            self.io_write(pa, size, v)
            return
        self.ram[o:o + size] = v.to_bytes(size, 'big')
        if self.low_log is not None and pa < 0x10000000:
            k = (self.cur_pc, pa & ~0xFFF)
            if k not in self.low_seen:
                self.low_seen.add(k)
                self.low_log.write('%10d pc %08X stores to phys %08X\n' % (self.icount, self.cur_pc, pa))
        if cached:
            data, tag = self.cache_for_data()
            i = (pa >> 2) & (len(data) - 1)
            if size == 4:
                data[i] = v
                tag[i] = pa >> 2
            elif tag[i] == pa >> 2:
                w = o & ~3
                data[i] = int.from_bytes(self.ram[w:w + 4], 'big')

    def fetch(self, va):
        if va & 3:
            self.badvaddr = va
            raise Exc(4)
        pa, cached = self.translate(va, False)
        if cached:
            data, tag = self.dcache if self.status & 0x20000 else self.icache
            i = (pa >> 2) & (len(data) - 1)
            if tag[i] == pa >> 2:
                return data[i]
        if 0x1FC00000 <= pa < 0x1FC80000:
            off = (pa - 0x1FC00000) % len(self.prom)
            w = int.from_bytes(self.prom[off:off + 4], 'big')
        else:
            o = self.ram_phys(pa)
            if o is None:
                raise Exc(6)                             # IBE
            w = int.from_bytes(self.ram[o:o + 4], 'big')
        if cached:
            data[i] = w
            tag[i] = pa >> 2
        return w

    # ------------------------------------------------------------ 8254 timer (simplified)
    def timer_write(self, reg, v):
        if reg == 3:                                     # control word: select counter, LSB first
            c = v >> 6
            if c < 3:
                self.timer_lsb[c] = True
                self.timer_count[c] = 0
            return
        if self.timer_lsb[reg]:
            self.timer_count[reg] = v
        else:
            self.timer_count[reg] |= v << 8
            if reg < 2 and self.timer_count[reg]:
                self.timer_next[reg] = self.icount + self.timer_count[reg] * self.TICK
        self.timer_lsb[reg] = not self.timer_lsb[reg]

    def tick(self):
        for t, bit in ((0, 0x1000), (1, 0x4000)):
            n = self.timer_next[t]
            if n is not None and self.icount >= n:
                self.hw_ip |= bit
                self.timer_next[t] = n + self.timer_count[t] * self.TICK

    # ------------------------------------------------------------ exceptions
    def take(self, e, pc, in_delay):
        code = e.code
        self.cause = (self.cause & ~0x8000007C) | (code << 2) | (0x80000000 if in_delay else 0)
        if code == 11:
            self.cause = (self.cause & ~0x30000000) | (e.ce << 28)
        self.epc = (pc - 4) & M32 if in_delay else pc
        self.status = (self.status & ~0x3F) | ((self.status << 2) & 0x3C)
        if self.status & 0x00400000:
            vec = 0xBFC00100 if e.utlb else 0xBFC00180
        else:
            vec = 0x80000000 if e.utlb else 0x80000080
        self.pc, self.npc = vec, vec + 4

    def irq_pending(self):
        return (self.status & 1) and (self.status & self.cause & 0xFF00)

    # ------------------------------------------------------------ execution
    def step(self):
        pc = self.pc
        in_delay = self.in_delay
        if self.icount & 63 == 0:
            self.tick()
        try:
            if (self.status & 1) and (self.status & (self.cause | self.hw_ip) & 0xFF00):
                raise Exc(0)
            ins = self.fetch(pc)
            self.in_delay = False
            self.pc, self.npc = self.npc, (self.npc + 4) & M32
            self.execute(ins, pc)
        except Exc as e:
            self.in_delay = False
            self.take(e, pc, in_delay)
        except BusError:
            self.in_delay = False
            self.take(Exc(7), pc, in_delay)           # DBE
        self.r[0] = 0
        self.icount += 1

    def branch(self, target):
        self.npc = target & M32
        self.in_delay = True

    def execute(self, ins, pc):
        self.cur_pc = pc
        r = self.r
        op = ins >> 26
        rs = (ins >> 21) & 31
        rt = (ins >> 16) & 31
        rd = (ins >> 11) & 31
        sa = (ins >> 6) & 31
        imm = ins & 0xFFFF
        simm = sx16(imm)
        if op == 0:
            fn = ins & 63
            a, b = r[rs], r[rt]
            if fn == 0x00: r[rd] = (b << sa) & M32
            elif fn == 0x02: r[rd] = b >> sa
            elif fn == 0x03: r[rd] = (s32(b) >> sa) & M32
            elif fn == 0x04: r[rd] = (b << (a & 31)) & M32
            elif fn == 0x06: r[rd] = b >> (a & 31)
            elif fn == 0x07: r[rd] = (s32(b) >> (a & 31)) & M32
            elif fn == 0x08: self.branch(a)
            elif fn == 0x09: r[rd] = (pc + 8) & M32; self.branch(a)
            elif fn == 0x0C: raise Exc(8)
            elif fn == 0x0D: raise Exc(9)
            elif fn == 0x10: r[rd] = self.hi
            elif fn == 0x11: self.hi = a
            elif fn == 0x12: r[rd] = self.lo
            elif fn == 0x13: self.lo = a
            elif fn == 0x18:
                p = s32(a) * s32(b); self.lo = p & M32; self.hi = (p >> 32) & M32
            elif fn == 0x19:
                p = a * b; self.lo = p & M32; self.hi = (p >> 32) & M32
            elif fn == 0x1A:
                if b:
                    q = abs(s32(a)) // abs(s32(b))
                    if (s32(a) < 0) != (s32(b) < 0): q = -q
                    self.lo = q & M32; self.hi = (s32(a) - q * s32(b)) & M32
            elif fn == 0x1B:
                if b: self.lo = a // b; self.hi = a % b
            elif fn == 0x20:
                v = s32(a) + s32(b)
                if not -0x80000000 <= v <= 0x7FFFFFFF: raise Exc(12)
                r[rd] = v & M32
            elif fn == 0x21: r[rd] = (a + b) & M32
            elif fn == 0x22:
                v = s32(a) - s32(b)
                if not -0x80000000 <= v <= 0x7FFFFFFF: raise Exc(12)
                r[rd] = v & M32
            elif fn == 0x23: r[rd] = (a - b) & M32
            elif fn == 0x24: r[rd] = a & b
            elif fn == 0x25: r[rd] = a | b
            elif fn == 0x26: r[rd] = a ^ b
            elif fn == 0x27: r[rd] = ~(a | b) & M32
            elif fn == 0x2A: r[rd] = int(s32(a) < s32(b))
            elif fn == 0x2B: r[rd] = int(a < b)
            else: raise Exc(10)
        elif op == 1:
            a = s32(r[rs])
            self.in_delay = True                         # a delay slot follows, taken or not (Cause.BD)
            if rt & 0x10:
                r[31] = (pc + 8) & M32
            if (rt & 1 and a >= 0) or (not rt & 1 and a < 0):
                self.branch(pc + 4 + (simm << 2))
        elif op == 2: self.branch(((pc + 4) & 0xF0000000) | ((ins & 0x3FFFFFF) << 2))
        elif op == 3:
            r[31] = (pc + 8) & M32
            self.branch(((pc + 4) & 0xF0000000) | ((ins & 0x3FFFFFF) << 2))
        elif op == 4:
            self.in_delay = True
            if r[rs] == r[rt]: self.branch(pc + 4 + (simm << 2))
        elif op == 5:
            self.in_delay = True
            if r[rs] != r[rt]: self.branch(pc + 4 + (simm << 2))
        elif op == 6:
            self.in_delay = True
            if s32(r[rs]) <= 0: self.branch(pc + 4 + (simm << 2))
        elif op == 7:
            self.in_delay = True
            if s32(r[rs]) > 0: self.branch(pc + 4 + (simm << 2))
        elif op == 8:
            v = s32(r[rs]) + simm
            if not -0x80000000 <= v <= 0x7FFFFFFF: raise Exc(12)
            r[rt] = v & M32
        elif op == 9: r[rt] = (r[rs] + simm) & M32
        elif op == 10: r[rt] = int(s32(r[rs]) < simm)
        elif op == 11: r[rt] = int(r[rs] < (simm & M32))
        elif op == 12: r[rt] = r[rs] & imm
        elif op == 13: r[rt] = r[rs] | imm
        elif op == 14: r[rt] = r[rs] ^ imm
        elif op == 15: r[rt] = (imm << 16) & M32
        elif op == 16: self.cop0(ins, rs, rt, rd)
        elif op in (17, 18, 19):
            if not self.status & (1 << (28 + op - 16)):
                raise Exc(11, ce=op - 16)
            self.cop1(ins, op, rs, rt, rd)
        elif op == 0x20: r[rt] = self.load((r[rs] + simm) & M32, 1, True)
        elif op == 0x21: r[rt] = self.load((r[rs] + simm) & M32, 2, True)
        elif op == 0x22 or op == 0x26:
            ea = (r[rs] + simm) & M32
            try:
                w = self.load(ea & ~3, 4)
            except Exc:
                self.badvaddr = ea                       # the address itself, not the word's
                raise
            n = ea & 3
            if op == 0x22:   # LWL big-endian
                r[rt] = ((w << (8 * n)) & M32) | (r[rt] & ((1 << (8 * n)) - 1))
            else:            # LWR
                sh = 8 * (3 - n)
                keep = (M32 << (32 - sh)) & M32 if sh else 0
                r[rt] = (r[rt] & keep) | (w >> sh)
        elif op == 0x23: r[rt] = self.load((r[rs] + simm) & M32, 4)
        elif op == 0x24: r[rt] = self.load((r[rs] + simm) & M32, 1)
        elif op == 0x25: r[rt] = self.load((r[rs] + simm) & M32, 2)
        elif op == 0x28: self.store((r[rs] + simm) & M32, 1, r[rt])
        elif op == 0x29: self.store((r[rs] + simm) & M32, 2, r[rt])
        elif op == 0x2A or op == 0x2E:
            # Byte stores, the one at the address first: a fault is a store's, and nothing is read
            ea = (r[rs] + simm) & M32
            v = r[rt]
            if (op == 0x2A and ea & 3 == 0) or (op == 0x2E and ea & 3 == 3):
                try:         # the whole word
                    self.store(ea & ~3, 4, v)
                except Exc:
                    self.badvaddr = ea
                    raise
            elif op == 0x2A: # SWL: the high bytes, from ea to the end of its word
                for k in range(4 - (ea & 3)):
                    self.store(ea + k, 1, v >> (24 - 8 * k))
            else:            # SWR: the low bytes, from ea back to the start of its word
                for k in range((ea & 3) + 1):
                    self.store(ea - k, 1, v >> (8 * k))
        elif op == 0x2B: self.store((r[rs] + simm) & M32, 4, r[rt])
        elif op in (0x31, 0x39):
            if not self.status & 0x20000000:
                raise Exc(11, ce=1)
            ea = (r[rs] + simm) & M32
            if op == 0x31:
                self.fgr[rt] = self.load(ea, 4)
            else:
                self.store(ea, 4, self.fgr[rt])
        elif op in (0x32, 0x33, 0x3A, 0x3B) and not self.status & (1 << (28 + (op & 3))):
            raise Exc(11, ce=op & 3)                     # LWC2, LWC3, SWC2, SWC3
        else:
            raise Exc(10)

    def cop0(self, ins, rs, rt, rd):
        if rs == 0:      # MFC0
            self.r[rt] = {0: self.index, 1: ((63 - self.icount % 56) << 8), 2: self.entrylo, 4: self.context,
                          8: self.badvaddr, 10: self.entryhi, 12: self.status, 13: self.cause | self.hw_ip,
                          14: self.epc, 15: self.prid}.get(rd, 0) & M32
        elif rs == 4:    # MTC0
            v = self.r[rt]
            if rd == 0: self.index = (self.index & 0x80000000) | (v & 0x3F00)   # P is TLBP's
            elif rd == 2: self.entrylo = v & 0xFFFFFF00
            elif rd == 4: self.context = (self.context & 0x1FFFFC) | (v & 0xFFE00000)
            elif rd == 10: self.entryhi = v & 0xFFFFFFC0
            elif rd == 12: self.status = (v & 0xF26FFF3F) | (self.status & ~v & 0x100000)   # a 1 clears PE
            elif rd == 13: self.cause = (self.cause & ~0x300) | (v & 0x300)
        elif rs == 16:
            f = ins & 63
            if f == 1:   # TLBR
                self.entryhi, self.entrylo = self.tlb[(self.index >> 8) & 63]
            elif f == 2: # TLBWI
                self.tlb[(self.index >> 8) & 63] = (self.entryhi, self.entrylo)
            elif f == 6: # TLBWR
                self.random = 63 - self.icount % 56          # counts down 63..8, once a cycle
                self.tlb[self.random] = (self.entryhi, self.entrylo)
            elif f == 8: # TLBP
                self.index = 0x80000000
                for i, (hi, lo) in enumerate(self.tlb):
                    if (hi & 0xFFFFF000) == (self.entryhi & 0xFFFFF000) and \
                            ((lo & 0x100) or (hi & 0xFC0) == (self.entryhi & 0xFC0)):
                        self.index = i << 8
                        break
            elif f == 16: # RFE
                self.status = (self.status & ~0xF) | ((self.status >> 2) & 0xF)
            else:
                raise Exc(10)
        else:
            raise Exc(10)

    # ---- R3010: single and double precision, round to nearest only
    def fget(self, fmt, n):
        if fmt == 16:
            return struct.unpack('>f', self.fgr[n].to_bytes(4, 'big'))[0]
        if fmt == 17:
            return struct.unpack('>d', ((self.fgr[n | 1] << 32) | self.fgr[n & ~1]).to_bytes(8, 'big'))[0]
        return s32(self.fgr[n])

    def fset(self, fmt, n, v):
        if fmt == 16:
            try:
                self.fgr[n] = int.from_bytes(struct.pack('>f', v), 'big')
            except OverflowError:
                self.fgr[n] = 0x7F800000 if v > 0 else 0xFF800000
                self.fcr31 |= 0x5014
        elif fmt == 17:
            w = int.from_bytes(struct.pack('>d', v), 'big')
            self.fgr[n & ~1] = w & M32
            self.fgr[n | 1] = w >> 32
        else:
            self.fgr[n] = int(v) & M32

    def cop1(self, ins, op, rs, rt, rd):
        if op != 17:
            raise Exc(11, ce=op - 16)
        r = self.r
        fs, ft, fd = rd, rt, (ins >> 6) & 31
        if rs == 0: r[rt] = self.fgr[fs]; return                     # MFC1
        if rs == 2: r[rt] = (self.fcr0 if fs == 0 else self.fcr31 if fs == 31 else 0); return
        if rs == 4: self.fgr[fs] = r[rt]; return                     # MTC1
        if rs == 6:
            if fs == 31: self.fcr31 = r[rt] & 0x0183FFFF
            return
        if rs == 8:                                                  # BC1F/BC1T
            cond = bool(self.fcr31 & 0x00800000)
            self.in_delay = True
            if cond == bool(rt & 1):
                self.branch(self.cur_pc + 4 + (sx16(ins & 0xFFFF) << 2))
            return
        fmt = rs
        if fmt not in (16, 17, 20):
            raise Exc(11, ce=1)
        f = ins & 63
        a = self.fget(fmt, fs)
        b = self.fget(fmt, ft) if f < 4 or f >= 48 else None
        try:
            if f == 0: self.fset(fmt, fd, a + b)
            elif f == 1: self.fset(fmt, fd, a - b)
            elif f == 2: self.fset(fmt, fd, a * b)
            elif f == 3:
                if b == 0:
                    self.fcr31 |= 0x8020                     # divide by zero flag and cause
                    if self.fcr31 & 0x400:
                        raise Exc(15)
                    self.fset(fmt, fd, math.copysign(math.inf, a) if a else math.nan)
                else:
                    self.fset(fmt, fd, a / b)
            elif f == 5: self.fset(fmt, fd, abs(a))
            elif f == 6: self.fset(fmt, fd, a)
            elif f == 7: self.fset(fmt, fd, -a)
            elif f == 32: self.fset(16, fd, a)                       # CVT.S
            elif f == 33: self.fset(17, fd, a)                       # CVT.D
            elif f == 36: self.fset(20, fd, round(a))                # CVT.W, nearest
            elif f >= 48:
                c = f & 15
                un = math.isnan(a) or math.isnan(b)
                res = ((c & 4) and not un and a < b) or ((c & 2) and not un and a == b) or ((c & 1) and un)
                self.fcr31 = (self.fcr31 | 0x00800000) if res else (self.fcr31 & ~0x00800000)
            else:
                self.fcr31 |= 0x20000                    # unimplemented operation
                raise Exc(15)
        except (OverflowError, ValueError):
            self.fset(fmt, fd, math.nan)

class Exc(Exception):
    def __init__(self, code, utlb=False, ce=0):
        self.code, self.utlb, self.ce = code, utlb, ce

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('prom')
    ap.add_argument('--max', type=int, default=20_000_000)
    ap.add_argument('--ram', type=int, default=16)
    ap.add_argument('--cpu', type=int, default=0)
    ap.add_argument('--io-log')
    ap.add_argument('--input', default='')
    ap.add_argument('--stop-pc', type=lambda x: int(x, 0), action='append', default=[])
    ap.add_argument('--trace-from', type=int, default=-1)
    ap.add_argument('--calls', help='write the first entry into each called function here')
    ap.add_argument('--unmapped', choices=['berr', 'zero', 'ones'], default='berr',
                    help='what a read of an absent address does')
    ap.add_argument('--low-log', help='log stores below physical 0x1000_0000')
    ap.add_argument('--no-alias', action='store_true',
                    help='give physical 0 its own 1 MB instead of aliasing main memory')
    ap.add_argument('--io-type', type=int, default=3, help='IO board type byte at 0x17FFFFF0')
    ap.add_argument('--exc', action='store_true', help='report each exception taken')
    a = ap.parse_args()
    log = open(a.io_log, 'w') if a.io_log else None
    m = Machine(open(a.prom, 'rb').read(), a.ram, a.cpu, log,
                a.input.encode().decode('unicode_escape').encode('latin-1'))
    m.in_delay = False
    m.unmapped = a.unmapped
    m.io_type = a.io_type
    m.alias = not a.no_alias
    if a.low_log:
        m.low_log = open(a.low_log, 'w')
    last_leds = None
    calls = open(a.calls, 'w') if a.calls else None
    seen = set()
    if a.exc:
        orig_take = m.take
        def take(e, pc, in_delay, orig=orig_take):
            sys.stderr.write('[%d] exception %d at %08X badvaddr %08X\n' % (m.icount, e.code, pc, m.badvaddr))
            orig(e, pc, in_delay)
        m.take = take
    try:
        while m.icount < a.max:
            if a.trace_from >= 0 and m.icount >= a.trace_from:
                sys.stderr.write('%10d %08X\n' % (m.icount, m.pc))
            if m.pc in a.stop_pc:
                break
            prev = m.pc
            m.step()
            if calls and m.in_delay and m.npc not in seen:
                ins = m.prom[(prev - 0xBFC00000) % len(m.prom):][:4] if prev >= 0xBFC00000 else b''
                if len(ins) == 4 and (int.from_bytes(ins, 'big') >> 26) == 3:
                    seen.add(m.npc)
                    calls.write('%10d %08X -> fn_%08X\n' % (m.icount, prev, m.npc))
            if m.leds != last_leds:
                sys.stderr.write('[%d] LEDs %02X at %08X\n' % (m.icount, m.leds, m.pc))
                last_leds = m.leds
    except KeyboardInterrupt:
        pass
    sys.stderr.write('\n[stop] %d instructions, pc %08X, status %08X, cause %08X, epc %08X, badvaddr %08X\n'
                     % (m.icount, m.pc, m.status, m.cause, m.epc, m.badvaddr))
    sys.stderr.write('[io] distinct accesses outside RAM/PROM:\n')
    for (pa, kind), n in sorted(m.io.items()):
        if 0x1FC00000 <= pa < 0x1FC80000:
            continue
        pc, v = m.io_first[(pa, kind)]
        sys.stderr.write('  %s %08X x%-6d first pc %08X value %s\n' % (kind, pa, n, pc, '' if v is None else '%X' % v))

if __name__ == '__main__':
    main()
