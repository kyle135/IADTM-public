#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Reference model of the SGI IP4 board (Professional IRIS 4D/50 and 4D/70): runs the CPU PROM.

usage: ip4sim.py <prom.bin> [--max N] [--input TEXT] [--io-log FILE] [--exc] ...

The R2000/R3000 core (MIPS-I, CP0, TLB, caches, R2010 FPU) is the 4D/340 model's
(../../sgi_iris_4d340/tools/ip7sim.py). This file replaces its board: memory at
physical 0, the IP4 devices at the addresses MAME's src/mame/sgi/ip4.cpp uses, and VME
space above 0x1000_0000 with no cards, so every VME probe takes a bus error.

The console is DUART 1 channel A (serial port 0); its output goes to stdout.
"""
import os, sys, argparse, pickle

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                '..', '..', 'sgi_iris_4d340', 'tools'))
import ip7sim                                                   # noqa: E402
from ip7sim import BusError, Exc, Duart2681, M32                # noqa: E402
import scsi                                                      # noqa: E402

PROM_LO, PROM_HI = 0x1FC00000, 0x1FC40000


class _Unimpl(Exception):
    """An FPU operation the R2010 leaves to software."""


class _Invalid(Exception):
    pass


class _Overflow(Exception):
    def __init__(self, bits):
        self.bits = bits


class Pit8254:
    """8254 at 0x1FB4_0000. Counter 2 divides 3.6864 MHz; its output clocks counters 0 and 1.
    Counter 0 drives CPU interrupt 2 (Cause bit 12), counter 1 interrupt 4 (bit 14)."""
    def __init__(self):
        self.count = [0, 0, 0]
        self.lsb = [True, True, True]
        self.latch = [None, None, None]
        self.start = [0, 0, 0]                                  # icount when each was loaded

    # Instructions per 3.6864 MHz input clock: about 3.4 at a 12.5 MHz R2000. The ratio is
    # rounded; the PROM only needs ticks to arrive.
    IPC = 3.4

    def write(self, reg, v, icount):
        if reg == 3:
            c = v >> 6
            if c == 3:
                return
            if (v >> 4) & 3 == 0:                               # counter latch command
                self.latch[c] = self.value(c, icount)
                return
            self.lsb[c] = True
            return
        if self.lsb[reg]:
            self.count[reg] = (self.count[reg] & 0xFF00) | v
        else:
            self.count[reg] = (self.count[reg] & 0x00FF) | (v << 8)
            self.start[reg] = icount
        self.lsb[reg] = not self.lsb[reg]

    def period(self, c):
        n = self.count[c] or 0x10000
        if c == 2:
            return n * self.IPC
        return n * (self.count[2] or 0x10000) * self.IPC

    def value(self, c, icount):
        n = self.count[c] or 0x10000
        el = icount - self.start[c]
        div = self.IPC if c == 2 else (self.count[2] or 0x10000) * self.IPC
        return (n - int(el / div) % n) & 0xFFFF

    def read(self, reg, icount):
        if reg == 3:
            return 0
        v = self.latch[reg] if self.latch[reg] is not None else self.value(reg, icount)
        if self.lsb[reg]:
            self.lsb[reg] = False
            return v & 0xFF
        self.lsb[reg] = True
        self.latch[reg] = None
        return v >> 8


class Ds1215:
    """DS1215 SmartWatch behind NVRAM byte 0x7FF (MAME: nvram_r/nvram_w). A read resets
    the pattern match; 64 writes of the recognition pattern on bit 0 open the clock; then
    64 reads or writes move its eight BCD registers through bit 0, least significant
    bit of register 0 first."""
    PATTERN = [(b >> i) & 1 for b in (0xC5, 0x3A, 0xA3, 0x5C) * 2 for i in range(8)]

    def __init__(self, now=None):
        self.match = 0
        self.active = False
        self.bit = 0
        self.regs = [0] * 8
        self.now = now
        self.offset = 0                                         # seconds from host time to clock time
        self.writes = 0                                         # bits written in this transfer

    @staticmethod
    def bcd(v):
        return ((v // 10) << 4) | (v % 10)

    @staticmethod
    def unbcd(v):
        return (v >> 4) * 10 + (v & 0xF)

    def host(self):
        import time
        return self.now if self.now is not None else time.time()

    def set_time(self, when):
        """Make the clock read `when` (seconds since 1970, UTC) now, and run on from there."""
        self.offset = when - self.host()

    def snapshot(self):
        import time
        t = time.gmtime(self.host() + getattr(self, 'offset', 0))
        self.regs = [0, self.bcd(t.tm_sec), self.bcd(t.tm_min), self.bcd(t.tm_hour),
                     (t.tm_wday + 1) % 7 + 1, self.bcd(t.tm_mday), self.bcd(t.tm_mon),
                     self.bcd(t.tm_year % 100)]

    def read(self):
        if not self.active:
            self.match = 0
            return 0
        v = (self.regs[self.bit >> 3] >> (self.bit & 7)) & 1
        self.advance()
        return v

    def write(self, d):
        if self.active:
            r, i = self.bit >> 3, self.bit & 7
            self.regs[r] = (self.regs[r] & ~(1 << i)) | ((d & 1) << i)
            self.writes = getattr(self, 'writes', 0) + 1
            if self.bit == 63 and self.writes == 64:
                self.commit()
            self.advance()
            return
        if (d & 1) == self.PATTERN[self.match]:
            self.match += 1
            if self.match == 64:
                self.active, self.bit, self.match, self.writes = True, 0, 0, 0
                self.snapshot()
        else:
            self.match = 0

    def commit(self):
        """A whole transfer was written: the clock keeps that time and counts on from it.
        Two-digit years 70-99 are 1970-1999, 00-69 are 2000-2069."""
        import calendar
        r = self.regs
        y = self.unbcd(r[7])
        try:
            when = calendar.timegm((y + (1900 if y >= 70 else 2000), self.unbcd(r[6] & 0x1F),
                                    self.unbcd(r[5] & 0x3F), self.unbcd(r[3] & 0x3F),
                                    self.unbcd(r[2] & 0x7F), self.unbcd(r[1] & 0x7F), 0, 0, 0))
        except (ValueError, OverflowError):
            return
        self.set_time(when)

    def advance(self):
        self.bit += 1
        if self.bit == 64:
            self.active = False


class IP4(ip7sim.Machine):
    ISOLATE_UNCACHED = True                                 # the PROM flushes a kseg1 disk buffer this way
    CPUCFG_MAIL, CPUCFG_SIN, CPUCFG_RPAR, CPUCFG_SLA, CPUCFG_BAD = 0x100, 0x200, 0x400, 0x800, 0x2000

    def __init__(self, prom, ram_mb=8, io_log=None, console_input=b'', nvram=None):
        super().__init__(prom, ram_mb, 0, io_log, b'')
        self.alias = False
        self.ram = bytearray(ram_mb << 20)
        self.prid = 0x0100                                      # R2000; MAME's value is to confirm
        self.fcr0 = 0x0200                                      # R2010
        # R2000 on IP4: 64 KB I-cache, 32 KB D-cache
        self.icache = ([0] * (64 * 1024 // 4), [-1] * (64 * 1024 // 4))
        self.dcache = ([0] * (32 * 1024 // 4), [-1] * (32 * 1024 // 4))
        self.duart = [Duart2681('duart%d' % i, self.tx) for i in range(3)]
        for b in console_input:
            self.duart[1].rx[0].append(b)
        self.pit = Pit8254()
        self.cpucfg = 0
        self.lio_isr = 0xFF
        self.vme_isr = self.vme_imr = 0
        self.parerr = 0
        self.erradr = 0
        self.dma_lo = 0
        self.dma_hi = [0] * 32
        self.dma_page = 0
        self.nvram = bytearray(nvram) if nvram else bytearray(0x800)
        self.idprom = bytes(0x20)                               # ID PROM, 32 bytes at 0x1FAE_0000
        self.sysid = 0                                          # bit 1 set = no FPU (MAME)
        self.sysid_prom = bytes(0x20)                           # SYSTEM ID PROM, 256 bits read serially
        self.sysid_pos = 0
        self.switches = 0
        self.timer_next = [None, None]
        self.other_tx = []
        self.reset_pending = False
        self.rtc = Ds1215()
        self.bad_parity = set()                                 # RAM byte addresses written with bad parity
        self.scsi = scsi.Wd33c93()
        self.scsi.dma = self.scsi_dma
        self.scsi.irq = self.scsi_irq
        self.scsi_irq(True)                                     # the power-on reset interrupt

    # ---- parity (MAME's model): with CPUCFG_BAD set, RAM writes store bad parity; with
    # CPUCFG_RPAR set, reading such a byte sets the parity error register, latches the
    # word address and takes a bus error.
    def ram_pa(self, va):
        if 0x80000000 <= va < 0xC0000000:
            pa = va & 0x1FFFFFFF
            return pa if pa < len(self.ram) else None
        return None

    def store(self, va, size, v):
        if self.cpucfg & self.CPUCFG_BAD or self.bad_parity:
            pa = self.ram_pa(va)
            if pa is not None and not (self.status & 0x10000):
                for k in range(size):
                    if self.cpucfg & self.CPUCFG_BAD:
                        self.bad_parity.add(pa + k)
                    else:
                        self.bad_parity.discard(pa + k)
        super().store(va, size, v)

    def load(self, va, size, signed=False):
        if self.bad_parity and self.cpucfg & self.CPUCFG_RPAR and not (self.status & 0x10000):
            pa = self.ram_pa(va)
            if pa is not None:
                err = 0
                for k in range(size):
                    if pa + k in self.bad_parity:
                        err |= 0x80 >> ((pa + k) & 3)
                if err:
                    self.parerr |= err | 0x04                   # byte bits | PAR_CPU
                    self.erradr = pa & ~3
                    raise BusError(pa)
        return super().load(va, size, signed)

    # ---- VME. With CPUCFG_SLA the board answers VME slave cycles with its own RAM: A24
    # (AM 0x39-0x3F) at 0 and A32 (AM 0x09/0x0A) at 0. CPU windows (MAME): 0x1C00_0000
    # A24 AM 0x3D, 0x1E00_0000 A24 AM 0x39, 0x2000_0000 A32 AM 0x09, 0x1D10_0000 A16 AM 0x29
    # (the mailbox at A16 0x1000-0x13FF).
    @staticmethod
    def is_vme(pa):
        return 0x10000000 <= pa < 0x1F000000 or 0x20000000 <= pa < 0x30000000

    def vme_ram(self, pa):
        if not self.cpucfg & self.CPUCFG_SLA:
            return None
        for base, span in ((0x1C000000, 0x800000), (0x1E000000, 0x800000), (0x20000000, len(self.ram))):
            if base <= pa < base + span:
                return pa - base if pa - base < len(self.ram) else None
        return None

    # ---- console: DUART 1 A is serial port 0, the console. Others are kept, not printed.
    def tx(self, name, ch, v):
        if name == 'duart1' and ch == 0:
            self.console.append(chr(v))
            sys.stdout.write(chr(v))
            sys.stdout.flush()
        else:
            self.other_tx.append((name, ch, v))

    # ---- memory: RAM at physical 0 only
    def ram_phys(self, pa):
        return pa if pa < len(self.ram) else None

    def fetch(self, va):
        # PROM is 256 KB at 0x1FC0_0000; MAME maps nothing above it in that window.
        return super().fetch(va)

    # ---- devices
    def lane(self, pa, size, want_off, want_size):
        return (pa & 3) == want_off and size == want_size

    def io_read(self, pa, size):
        if PROM_LO <= pa < PROM_HI:
            off = pa - PROM_LO
            return int.from_bytes(self.prom[off:off + size], 'big')
        o = self.vme_ram(pa)
        if o is not None:
            v = int.from_bytes(self.ram[o:o + size], 'big')
            self.log_io('R', pa, size, v)
            return v
        v = self._dev_read(pa, size)
        if v is None:
            self.log_io('R!', pa, size, None)
            if not self.is_vme(pa):
                return 0                                        # unmapped local I/O reads 0 (MAME)
            if self.unmapped == 'berr':
                raise BusError(pa)                              # a data bus error (DBE)
            return ((1 << (8 * size)) - 1) if self.unmapped == 'ones' else 0
        self.log_io('R', pa, size, v)
        return v

    def _dev_read(self, pa, size):
        w = pa & ~3
        b = pa & 3
        if 0x1FB80000 <= pa < 0x1FB80100:                       # DUARTs, byte lane 0
            off = (pa - 0x1FB80000) >> 2
            if (off & 3) == 3:
                return 0
            v = self.duart[off & 3].read(off >> 2)
            if off >> 2 == 0xD:                                 # the input port: bit 7 reads 1 (SCN2681)
                v |= 0x80
            if off >> 2 == 0xD and off & 3:                     # DUARTs 1 and 2: OP3 feeds IP5 and IP6
                v |= 0 if self.duart[off & 3].opr & 8 else 0x60
            self.duart_irqs()
            return v
        if 0x1FBC0000 <= pa < 0x1FBC2000:                       # NVRAM, byte lane 0
            if (pa & 3) != 0:
                return 0
            i = (pa - 0x1FBC0000) >> 2
            if i == 0x7FF:                                      # SmartWatch shares this byte
                if self.rtc.active:
                    return self.rtc.read()
                self.rtc.read()
            return self.nvram[i]
        if 0x1FB40000 <= pa < 0x1FB40010:
            return self.pit.read((pa - 0x1FB40000) >> 2, self.icount)
        if w == 0x1F880000:                                     # cpucfg, low half
            return self._half(pa, size, self.cpucfg)
        if w == 0x1F800000:                                     # system id / FPU present, byte 1
            return self._lane8(pa, size, 1, self.sysid_read() if self._hits(pa, size, 1) else self.sysid)
        if w == 0x1F840000:
            return self._lane8(pa, size, 3, self.vme_isr)
        if w == 0x1F840008:
            return self._lane8(pa, size, 3, self.vme_imr)
        if w == 0x1F900000:
            return self._half(pa, size, self.dma_lo)
        if 0x1F920000 <= pa < 0x1F920040:
            return self._half(pa, size, self.dma_hi[(pa - 0x1F920000) >> 2])
        if w == 0x1F980000:
            return self._lane8(pa, size, 3, self.lio_isr)
        if w == 0x1F9A0000:
            return self._half(pa, size, self.switches)
        if w == 0x1FA00000:                                     # acknowledge IRQ4 (timer 1)
            self.hw_ip &= ~0x4000
            return 0
        if w == 0x1FA20000:                                     # acknowledge IRQ2 (timer 0)
            self.hw_ip &= ~0x1000
            return 0
        if w == 0x1FA40000:                                     # error address, acknowledge IRQ5
            self.hw_ip &= ~0x8000
            return self.erradr if size == 4 else 0
        if w == 0x1FA80000:                                     # SCSI reset: release
            return 0
        if w == 0x1FA80004:                                     # SCSI reset: assert (master reset)
            self.scsi.hw_reset()
            return 0
        if w == 0x1FAA0000:
            self.parerr &= ~(0xF0 | (1 << b))
            return 0
        if w == 0x1FAA0004:
            # Byte bits 7-4 read active low while an error is latched (-008/-009/-010 all
            # expect 0x70 after a bad byte 0), but a cleared register reads 0: -010 checks
            # the whole byte is 0 before each parity sub-test.
            v = self.parerr ^ 0xF0 if self.parerr & 0x0F else self.parerr
            return self._lane8(pa, size, 1, v)
        if 0x1FAE0000 <= pa < 0x1FAE0020:
            o = pa - 0x1FAE0000
            return int.from_bytes(self.idprom[o:o + size], 'big')
        if w == 0x1FB00000:                                     # WD33C93 auxiliary status, byte lane 1
            return self._lane8(pa, size, 1, self.scsi.addr_read() if self._hits(pa, size, 1) else 0)
        if w == 0x1FB00100:                                     # WD33C93 register data, byte lane 1
            return self._lane8(pa, size, 1, self.scsi.reg_read() if self._hits(pa, size, 1) else 0)
        if 0x1FB00000 <= pa < 0x1FB00200:
            return 0
        if 0x1F600000 <= pa < 0x1F600020:                       # SAA1099 is write-only
            return 0
        return None

    @staticmethod
    def _lane8(pa, size, lane, v):
        if size == 1:
            return v & 0xFF if (pa & 3) == lane else 0
        if size == 2:
            return (v & 0xFF) << (8 * (1 - ((lane - (pa & 2)) & 1))) if (pa & 2) == (lane & 2) else 0
        return (v & 0xFF) << (8 * (3 - lane))

    @staticmethod
    def _half(pa, size, v):
        v &= 0xFFFF
        if size == 4:
            return v
        if size == 2:
            return v if pa & 2 else 0
        return (v >> 8) if (pa & 3) == 2 else (v & 0xFF) if (pa & 3) == 3 else 0

    def io_write(self, pa, size, v):
        o = self.vme_ram(pa)
        if o is not None:
            self.ram[o:o + size] = v.to_bytes(size, 'big')
            self.log_io('W', pa, size, v)
            return
        if 0x1D101000 <= pa < 0x1D101400 and self.cpucfg & self.CPUCFG_SLA:
            if self.cpucfg & self.CPUCFG_MAIL:                  # VME mailbox: LIO bit 6, active low
                self.lio_set(6, False)
            self.log_io('W', pa, size, v)
            return
        if self._dev_write(pa, size, v):
            self.log_io('W', pa, size, v)
        else:
            self.log_io('W!', pa, size, v)
            if self.is_vme(pa) and self.unmapped == 'berr':
                # VME write with no card: the CPU has gone on, so it is CPU interrupt 5 with
                # the error address (the PROM's "Write Bus Error Address"), not an exception
                self.erradr = pa & ~3
                self.hw_ip |= 0x8000

    @staticmethod
    def _put_half(pa, size, old, v):
        if size == 4:
            return v & 0xFFFF
        if size == 2:
            return v & 0xFFFF if pa & 2 else old
        if (pa & 3) == 2:
            return (old & 0xFF) | ((v & 0xFF) << 8)
        if (pa & 3) == 3:
            return (old & 0xFF00) | (v & 0xFF)
        return old

    @staticmethod
    def _byte(pa, size, v, lane):
        """The byte a write puts on a lane, or None if that lane is not written."""
        if size == 1:
            return v & 0xFF if (pa & 3) == lane else None
        if size == 2:
            if (pa & 2) != (lane & 2):
                return None
            return (v >> (8 * (1 - (lane & 1)))) & 0xFF
        return (v >> (8 * (3 - lane))) & 0xFF

    def _dev_write(self, pa, size, v):
        w = pa & ~3
        if 0x1FB80000 <= pa < 0x1FB80100:
            off = (pa - 0x1FB80000) >> 2
            x = self._byte(pa, size, v, 0)
            if x is not None and (off & 3) < 3:
                self.duart[off & 3].write(off >> 2, x)
                self.duart_irqs()
            return True
        if 0x1FBC0000 <= pa < 0x1FBC2000:
            x = self._byte(pa, size, v, 0)
            if x is not None:
                i = (pa - 0x1FBC0000) >> 2
                if i != 0x7FF or not self.rtc.active:
                    self.nvram[i] = x
                if i == 0x7FF:
                    self.rtc.write(x)
            return True
        if 0x1FB40000 <= pa < 0x1FB40010:
            x = self._byte(pa, size, v, 0)
            if x is not None:
                self.pit.write((pa - 0x1FB40000) >> 2, x, self.icount)
                self.arm_timers()
            return True
        if w == 0x1F880000:
            new = self._put_half(pa, size, self.cpucfg, v)
            if self.cpucfg & self.CPUCFG_MAIL and not new & self.CPUCFG_MAIL:
                self.lio_set(6, True)                           # disabling the mailbox clears it
            self.cpucfg = new
            if new & 0x0200:
                # SIN asserts VME SYSRESET, which resets this board too (MAME: soft reset).
                # The 3.0 PROM does this once after power-on, flagged in NVRAM byte 0xB8.
                sys.stderr.write('[%d] cpucfg SIN: VME sysreset, CPU restarts\n' % self.icount)
                self.reset_pending = True
            self.leds = new & 0x3F
            return True
        if w == 0x1F800000:                                     # any write restarts the SYSTEM ID PROM
            if self._byte(pa, size, v, 1) is not None:
                self.sysid_pos = 0
            return True
        if w == 0x1F840000:
            x = self._byte(pa, size, v, 3)
            if x is not None: self.vme_isr = x
            return True
        if w == 0x1F840008:
            x = self._byte(pa, size, v, 3)
            if x is not None: self.vme_imr = x
            return True
        if w == 0x1F900000:
            self.dma_lo = self._put_half(pa, size, self.dma_lo, v)
            self.dma_page = 0                                   # MAME: writing dma_lo restarts at page 0
            return True
        if 0x1F920000 <= pa < 0x1F920040:
            i = (pa - 0x1F920000) >> 2
            self.dma_hi[i] = self._put_half(pa, size, self.dma_hi[i], v)
            return True
        if w == 0x1F940000:                                     # DMA flush
            return True
        if w == 0x1FAA0000:
            self.parerr &= ~(0xF0 | (1 << (pa & 3)))
            return True
        if w == 0x1FB00000:
            x = self._byte(pa, size, v, 1)
            if x is not None: self.scsi.addr_write(x)
            return True
        if w == 0x1FB00100:
            x = self._byte(pa, size, v, 1)
            if x is not None: self.scsi.reg_write(x)
            return True
        if 0x1FB00000 <= pa < 0x1FB00200:
            return True
        if 0x1F600000 <= pa < 0x1F600020:                       # SAA1099 sound
            return True
        return False

    # ---- SYSTEM ID PROM: 256 bits, one per read of 0x1F80_0001 in bit 0, least significant
    # bit of byte 0 first; a write there starts again at bit 0 (the PROM's ID test,
    # 0xBFC0_6834). Bit 1 of the same byte is the no-FPU flag.
    def sysid_read(self):
        i = self.sysid_pos
        self.sysid_pos = (i + 1) & 0xFF
        return (self.sysid & ~1) | ((self.sysid_prom[i >> 3] >> (i & 7)) & 1)

    @staticmethod
    def _hits(pa, size, lane):
        """True if an access of this size at pa includes byte lane `lane` (reads have side effects)."""
        o = pa & 3
        return o <= lane < o + size

    # ---- SCSI: interrupt on LIO bit 4 (active low); DMA a byte at a time through dma_lo/dma_hi
    def scsi_irq(self, level):
        self.lio_set(4, not level)

    def scsi_dma(self, to_memory, data=None, count=0):
        """MAME's scsi_drq, one call per transfer: address = dma_hi[page] << 12 | dma_lo[11:0]."""
        out = bytearray()
        n = len(data) if to_memory else count
        if self.scsi.log:
            self.scsi.log('DMA %s %d bytes, dma_lo %04X page %d dma_hi %s' % (
                'to memory' if to_memory else 'from memory', n, self.dma_lo, self.dma_page,
                ' '.join('%X' % h for h in self.dma_hi[:4])))
        if bool(self.dma_lo & 0x8000) != to_memory and self.io_log:
            self.io_log.write('[scsi] DMA direction bit disagrees with the transfer\n')
        for i in range(n):
            pa = (self.dma_hi[self.dma_page] << 12) | (self.dma_lo & 0xFFF)
            if to_memory:
                if pa < len(self.ram):
                    self.ram[pa] = data[i]
                    self.bad_parity.discard(pa)
            else:
                out.append(self.ram[pa] if pa < len(self.ram) else 0)
            self.dma_lo = (self.dma_lo & 0x8000) | ((self.dma_lo + 1) & 0x0FFF)
            if (self.dma_lo & 0xFFF) == 0:
                self.dma_page = (self.dma_page + 1) & 0xF
        return out

    # ---- local I/O interrupts: lio_isr is active low; any low bit raises CPU interrupt 1
    def lio_set(self, bit, inactive):
        if inactive:
            self.lio_isr |= 1 << bit
        else:
            self.lio_isr &= ~(1 << bit)
        if self.lio_isr != 0xFF:
            self.hw_ip |= 0x0800
        else:
            self.hw_ip &= ~0x0800

    def duart_irqs(self):
        """DUART d's interrupt line, status AND mask, is local I/O bit d (MAME's map)."""
        for d, u in enumerate(self.duart):
            self.lio_set(d, not u.read(5) & u.imr)

    # ---- timers: interrupts from the 8254 outputs
    def arm_timers(self):
        for c in (0, 1):
            if self.pit.count[c] and self.pit.count[2]:
                self.timer_next[c] = self.icount + max(1, int(self.pit.period(c)))
            else:
                self.timer_next[c] = None

    def tick(self):
        for c, bit in ((0, 0x1000), (1, 0x4000)):
            n = self.timer_next[c]
            if n is not None and self.icount >= n:
                self.hw_ip |= bit
                self.timer_next[c] = n + max(1, int(self.pit.period(c)))

    # ---- reset: RAM and NVRAM keep their contents
    def soft_reset(self):
        self.reset_pending = False
        self.pc, self.npc = 0xBFC00000, 0xBFC00004
        self.in_delay = False
        self.status = 0x00400000
        self.cause = 0
        self.hw_ip = 0
        self.cpucfg = 0
        self.leds = 0
        self.timer_next = [None, None]
        self.pit = Pit8254()

    def step(self):
        if self.reset_pending:
            self.soft_reset()
        if self.pc in self.spin_loops and not self.in_delay:
            self.skip_spin()
        super().step()

    # The PROM's microsecond delay counts down in one two-instruction loop, BGTZ v0,self
    # with ADDIU v0,v0,-1 in its delay slot; the SCSI test sleeps 10 s in it (71M passes).
    # Run those passes at once: v0 and icount move exactly as stepping would, stopping at
    # the next timer event when interrupts are on so the interrupt is still taken there.
    SPIN = bytes.fromhex('1c40ffff2442ffff')

    @property
    def spin_loops(self):
        if '_spin' not in self.__dict__:
            self._spin, i = set(), self.prom.find(self.SPIN)
            while i >= 0:
                if i % 4 == 0:
                    self._spin.add(0xBFC00000 + i)
                i = self.prom.find(self.SPIN, i + 4)
        return self._spin

    def skip_spin(self):
        v0 = self.r[2]
        k = v0 - 1 if 0 < v0 < 0x80000000 else 0
        if k and (self.status & 1):
            for n in self.timer_next:
                if n is not None:
                    k = min(k, max(0, (n - self.icount) // 2))
        if k > 0:
            self.r[2] = v0 - k
            self.icount += 2 * k

    # ---- R2010 FPU. Arithmetic is exact (Fraction) and rounded in the FCSR's mode;
    # infinities follow IEEE 754 in hardware. What the R2010 leaves to software (MAME's
    # notes, the PROM's own FPU test, which passes, and the manuals in doc/prom_analysis.md):
    # a tiny result, denormal and quiet NaN operands, an invalid operation (a signalling NaN
    # and cvt.w out of range included) with the V trap off, and conversions that disagree with
    # the last-result latch below raise Unimplemented (cause E only, destination
    # unchanged). A cause whose enable is set, or E, drives CPU interrupt 3 (Cause bit 13)
    # until the FCSR is rewritten; the interrupt stops the instruction that raised it.
    FMTS = {16: (8, 24), 17: (11, 53)}                          # exponent bits, precision

    def f_bits(self, fmt, n):
        if fmt == 17:
            return (self.fgr[n | 1] << 32) | self.fgr[n & ~1]
        return self.fgr[n]

    # Last-result latch (inferred from the PROM's FPU test). The R2010 remembers the
    # register pair and format (single, double or word) of its most recent result. A
    # CVT.S or CVT.D that reads that pair in the other floating-point format goes to
    # software (Unimplemented). Arithmetic and conversions set the latch, even when they
    # trap and write nothing; moves (MOV, ABS, NEG) leave it; a compare that completes
    # clears it, one that traps does not. Table entries that pin this down: 172 (cvt.s.d
    # right after mul.s wrote the pair, with only a move and a trapped compare between),
    # 174 (cvt.d.s twice in a row on one register), 27 (a trapped cvt.w.d in between: no
    # trap), 106 (a completed c.ole.d in between: no trap) and 207 (another conversion in
    # between: no trap). The latch also lapses once the pair's value changes another way
    # (a load); the PROM's interrupt handler restores the same values, which keeps it.
    def f_put(self, fmt, n, v):
        if fmt == 17:
            self.fgr[n & ~1], self.fgr[n | 1] = v & M32, v >> 32
        else:
            self.fgr[n] = v & M32
        self.f_latch(fmt, n)

    def f_latch(self, fmt, n):
        e = n & ~1
        self.flatch = (e, fmt, self.fgr[e], self.fgr[e | 1])

    def f_mismatch(self, fmt, n):
        """True if a conversion reading pair n as fmt disagrees with the latch."""
        t = self.__dict__.get('flatch')
        e = n & ~1
        if t is None or t[0] != e or t[2] != self.fgr[e] or t[3] != self.fgr[e | 1]:
            return False
        return t[1] in (16, 17) and fmt in (16, 17) and t[1] != fmt

    def f_decode(self, fmt, bits):
        """('num', Fraction) | ('inf', sign) | ('denormal' | 'qnan' | 'snan', None)."""
        from fractions import Fraction
        if fmt == 20:
            v = bits - (1 << 32) if bits & 0x80000000 else bits
            return 'num', Fraction(v)
        eb, p = self.FMTS[fmt]
        tot = eb + p
        sign = bits >> (tot - 1) & 1
        e = (bits >> (p - 1)) & ((1 << eb) - 1)
        m = bits & ((1 << (p - 1)) - 1)
        if e == (1 << eb) - 1:
            if m == 0:
                return 'inf', sign
            return ('snan' if m >> (p - 2) else 'qnan'), None   # legacy MIPS NaNs
        if e == 0:
            return ('num', Fraction(0) if not sign else -Fraction(0)) if m == 0 else ('denormal', None)
        bias = (1 << (eb - 1)) - 1
        v = Fraction((1 << (p - 1)) | m) * Fraction(2) ** (e - bias - (p - 1))
        return 'num', -v if sign else v

    def f_round_int(self, v, rm):
        import math
        q = math.floor(v)
        r = v - q
        if r:
            if rm == 0:
                if r > 0.5 or (r == 0.5 and q & 1): q += 1
            elif rm == 1:
                if v < 0: q += 1                                # toward zero
            elif rm == 2:
                q += 1                                          # toward +inf
        return q, r != 0

    def f_encode(self, fmt, v, sign_of_zero=0):
        """Round exact v into fmt. Returns (bits, inexact) or raises 'unimpl'."""
        rm = self.fcr31 & 3
        if fmt == 20:
            q, inex = self.f_round_int(v, rm)
            if not -0x80000000 <= q <= 0x7FFFFFFF:
                # Out of range: Invalid if that trap is enabled, else left to software.
                self.f_invalid()
            return q & M32, inex
        eb, p = self.FMTS[fmt]
        tot = eb + p
        if v == 0:
            return sign_of_zero << (tot - 1), False
        sign = 1 if v < 0 else 0
        a = -v if sign else v
        e = a.numerator.bit_length() - a.denominator.bit_length()
        if a < 2 ** e if e >= 0 else a < __import__('fractions').Fraction(1, 2 ** -e):
            e -= 1
        from fractions import Fraction
        scaled = a * Fraction(2) ** (p - 1 - e)
        q, inex = self.f_round_int(-scaled if sign else scaled, rm)
        q = abs(q)
        if q == 1 << p:
            q >>= 1
            e += 1
        bias = (1 << (eb - 1)) - 1
        if e > bias:
            # Overflow, with O and I: infinity, or the largest finite number when the mode
            # rounds away from infinity.
            big = ((((1 << eb) - 2) << (p - 1)) | ((1 << (p - 1)) - 1))
            to_inf = rm == 0 or (rm == 2 and not sign) or (rm == 3 and sign)
            mag = (((1 << eb) - 1) << (p - 1)) if to_inf else big
            raise _Overflow((sign << (tot - 1)) | mag)
        if e < 1 - bias:
            raise _Unimpl()                                     # tiny result: software
        return (sign << (tot - 1)) | ((e + bias) << (p - 1)) | (q & ((1 << (p - 1)) - 1)), inex

    def f_inf_bits(self, fmt, sign):
        eb, p = self.FMTS[fmt]
        return (sign << (eb + p - 1)) | (((1 << eb) - 1) << (p - 1))

    def f_invalid(self):
        """An invalid operation: V if its trap is enabled, else left to software, as the FPU
        makes no NaN (IDT 79R3081 manual, table 6.9)."""
        raise _Invalid() if self.fcr31 & 0x800 else _Unimpl()

    def f_infinity(self, f, fmt, out, fd, ka, a, kb, b, sa, sb):
        """Arithmetic with an infinite operand, done in hardware (IEEE 754). sa and sb are
        the operands' sign bits, a zero's included."""
        invalid = False
        if f in (0, 1):
            sb ^= f == 1
            if ka == 'inf' and kb == 'inf' and sa != sb:
                invalid = True
            res = ('inf', sa if ka == 'inf' else sb)
        elif f == 2:
            if (ka != 'inf' and a == 0) or (kb != 'inf' and b == 0):
                invalid = True
            res = ('inf', sa ^ sb)
        elif f == 3:
            if ka == 'inf' and kb == 'inf':
                invalid = True
            res = ('inf', sa ^ sb) if ka == 'inf' else ('zero', sa ^ sb)
        elif f in (32, 33):
            res = ('inf', sa)
        elif f == 36:                                           # cvt.w of infinity
            self.f_invalid()
        else:
            raise _Unimpl()
        if invalid:
            self.f_invalid()
        eb, p = self.FMTS[out]
        if res[0] == 'inf':
            self.f_put(out, fd, self.f_inf_bits(out, res[1]))
        else:
            self.f_put(out, fd, res[1] << (eb + p - 1))

    def f_trap_latch(self):
        f, out, fd = self.__dict__.get('f_cur', (48, 16, 0))
        if f < 4 or f in (32, 33, 36):                          # not ABS, NEG or a compare
            self.f_latch(out, fd)

    def fpu_irq(self, precise=False):
        c = (self.fcr31 >> 12) & 0x3F
        en = ((self.fcr31 >> 7) & 0x1F) | 0x20
        if c & en:
            self.hw_ip |= 0x2000
            # The R2010's interrupt stops the instruction that raised it: EPC points at the
            # FP instruction itself, which the handler steps over (the PROM's FPU test).
            if precise and (self.status & 1) and (self.status & 0x2000):
                self.pc, self.npc = self.cur_pc, self.cur_pc + 4
                raise Exc(0)
        else:
            self.hw_ip &= ~0x2000

    def f_raise(self, causes, write):
        """Set cause bits; enabled ones interrupt and suppress the write, others set flags."""
        self.fcr31 |= causes << 12
        en = (self.fcr31 >> 7) & 0x1F
        if causes & en:
            self.f_trap_latch()                                 # trapped: no value, but the latch
            self.fpu_irq()
            return False
        self.fcr31 |= (causes & 0x1F) << 2
        return write

    def cop1(self, ins, op, rs, rt, rd):
        from fractions import Fraction
        if op != 17:
            raise Exc(11, ce=op - 16)
        r = self.r
        fs, ft, fd = rd, rt, (ins >> 6) & 31
        if rs == 0: r[rt] = self.fgr[fs]; return
        if rs == 2: r[rt] = (self.fcr0 if fs == 0 else self.fcr31 if fs == 31 else 0); return
        if rs == 4: self.fgr[fs] = r[rt]; return
        if rs == 6:
            if fs == 31:
                self.fcr31 = r[rt] & 0x0183FFFF
                self.fpu_irq()
            return
        if rs == 8:
            self.in_delay = True
            if bool(self.fcr31 & 0x00800000) == bool(rt & 1):
                self.branch(self.cur_pc + 4 + (ip7sim.sx16(ins & 0xFFFF) << 2))
            return
        fmt = rs
        f = ins & 63
        if fmt not in (16, 17, 20) or (fmt == 20 and f != 32 and f != 33):
            self.fcr31 = (self.fcr31 & ~0x3F000) | 0x20000
            self.fpu_irq()
            return
        self.fcr31 &= ~0x3F000                                  # each operation sets its own causes
        out = {32: 16, 33: 17, 36: 20}.get(f, fmt)
        self.f_cur = (f, out, fd)
        try:
            if f == 6:                                          # MOV: any value, causes cleared
                self.fgr[fd] = self.fgr[fs]
                if fmt == 17:
                    self.fgr[fd | 1] = self.fgr[fs | 1]
                self.fpu_irq()
                return
            two = f < 4 or f >= 48
            if not two and f not in (5, 7, 32, 33, 36):
                raise _Unimpl()                                 # an encoding the R2010 lacks
            ka, a = self.f_decode(fmt, self.f_bits(fmt, fs))
            kb, b = self.f_decode(fmt, self.f_bits(fmt, ft)) if two else ('num', None)
            if 'denormal' in (ka, kb) or f in (32, 33) and self.f_mismatch(fmt, fs):
                raise _Unimpl()
            if 'snan' in (ka, kb):
                self.f_invalid()
            if 'qnan' in (ka, kb):                              # invalid in CVT.W, signalling compares
                if f == 36 or f >= 48 and f & 8:
                    self.f_invalid()
                raise _Unimpl()
            if f >= 48:                                         # a compare that completes clears the latch
                self.flatch = None
            if f >= 48:                                         # C.cond
                if ka == 'inf' or kb == 'inf':
                    av = Fraction(10) ** 400 * (-1 if a else 1) if ka == 'inf' else a
                    bv = Fraction(10) ** 400 * (-1 if b else 1) if kb == 'inf' else b
                else:
                    av, bv = a, b
                c = f & 15
                res = ((c & 4) and av < bv) or ((c & 2) and av == bv)
                self.fcr31 = (self.fcr31 | 0x00800000) if res else (self.fcr31 & ~0x00800000)
                self.fpu_irq()
                return
            if f in (5, 7):                                     # ABS NEG: sign changes
                bits = self.f_bits(fmt, fs)
                top = 1 << (self.FMTS[fmt][0] + self.FMTS[fmt][1] - 1)
                if f == 5: bits &= ~top
                if f == 7: bits ^= top
                if fmt == 17:                                   # moves leave the latch alone
                    self.fgr[fd & ~1], self.fgr[fd | 1] = bits & M32, bits >> 32
                else:
                    self.fgr[fd] = bits & M32
                self.fpu_irq()
                return
            out = {32: 16, 33: 17, 36: 20}.get(f, fmt)
            def sgn(n):                                         # sign bit of a register operand
                if fmt == 20:
                    return self.fgr[n] >> 31
                eb, p = self.FMTS[fmt]
                return (self.f_bits(fmt, n) >> (eb + p - 1)) & 1
            sa = sgn(fs)
            sb = sgn(ft) if two else 0
            if ka == 'inf' or kb == 'inf':
                self.f_infinity(f, fmt, out, fd, ka, a, kb, b, sa, sb)
                self.fpu_irq(True)
                return
            # Sign of an exact zero result (IEEE 754): products and quotients XOR the signs;
            # a sum of two zeros of one sign keeps it; any other zero sum is +0, or -0 when
            # rounding toward minus infinity; conversions keep the operand's sign.
            if f in (2, 3):
                zsign = sa ^ sb
            elif f in (0, 1):
                sb_eff = sb ^ (f == 1)
                zsign = sa if (a == 0 and b == 0 and sa == sb_eff) else int((self.fcr31 & 3) == 3)
            else:
                zsign = sa
            if f == 0: v = a + b
            elif f == 1: v = a - b
            elif f == 2: v = a * b
            elif f == 3:
                if b == 0:
                    if a == 0:
                        self.f_invalid()
                    if self.f_raise(0x08, True):                # Z: result is infinity
                        eb, p = self.FMTS[fmt]
                        s = (a < 0) != (self.f_bits(fmt, ft) >> (eb + p - 1) & 1)
                        self.f_put(fmt, fd, (int(s) << (eb + p - 1)) | (((1 << eb) - 1) << (p - 1)))
                    self.fpu_irq(True)
                    return
                v = a / b
            elif f in (32, 33, 36): v = a
            else:
                raise _Unimpl()
            bits, inex = self.f_encode(out, v, zsign)
            if self.f_raise(0x01, True) if inex else True:
                self.f_put(out, fd, bits)
            self.fpu_irq(True)
        except _Invalid:
            self.f_raise(0x10, False)
            self.f_trap_latch()
            self.fpu_irq(True)
        except _Overflow as o:
            if self.f_raise(0x05, True):                        # O and I
                self.f_put(out, fd, o.bits)
            self.fpu_irq(True)
        except _Unimpl:
            self.fcr31 = (self.fcr31 & ~0x3F000) | 0x20000
            self.f_trap_latch()
            self.fpu_irq(True)

    # ---- BC0T/BC0F: CpCond 0 is "write buffer empty", always true on IP4 (MAME)
    def cop0(self, ins, rs, rt, rd):
        if rs == 8:
            self.in_delay = True
            if rt & 1:                                          # BC0T
                self.branch(self.cur_pc + 4 + (ip7sim.sx16(ins & 0xFFFF) << 2))
            return
        super().cop0(ins, rs, rt, rd)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('prom')
    ap.add_argument('--max', type=int, default=50_000_000)
    ap.add_argument('--ram', type=int, default=8)
    ap.add_argument('--io-log')
    ap.add_argument('--input', default='', help='console input; C escapes allowed')
    ap.add_argument('--input-at', type=int, default=0,
                    help='hold the input until this many instructions have run')
    ap.add_argument('--nvram', help='2 KB NVRAM image to load')
    ap.add_argument('--idprom', help='32-byte ID PROM image (0x1FAE_0000)')
    ap.add_argument('--sysid', help='32-byte SYSTEM ID PROM image (read a bit at a time at 0x1F80_0001)')
    ap.add_argument('--rtc', help='start the DS1215 clock at this UTC time, YYYY-MM-DD[THH:MM[:SS]]; '
                    'default host time (the PROMs accept only years 1972-1999)')
    ap.add_argument('--switches', type=lambda x: int(x, 0), default=0)
    ap.add_argument('--stop-pc', type=lambda x: int(x, 0), action='append', default=[])
    ap.add_argument('--stop-on', help='stop when the console prints this text')
    ap.add_argument('--trace-from', type=int, default=-1)
    ap.add_argument('--unmapped', choices=['berr', 'zero', 'ones'], default='berr')
    ap.add_argument('--exc', action='store_true', help='report each exception taken')
    ap.add_argument('--save', help='write the machine state here (with --save-on, or at the end)')
    ap.add_argument('--save-on', help='save and stop once the console output ends with this text')
    ap.add_argument('--load', help='start from a state written by --save instead of reset')
    ap.add_argument('--disk', action='append', default=[], metavar='[ID=]IMAGE',
                    help='SCSI disk image (512-byte blocks), ID 1 unless given; repeatable')
    ap.add_argument('--cdrom', metavar='[ID=]IMAGE', help='SCSI CD-ROM image (read-only), ID 4 unless given')
    ap.add_argument('--scsi-log', action='store_true', help='report each WD33C93 command and DMA transfer')
    a = ap.parse_args()
    log = open(a.io_log, 'w') if a.io_log else None
    nv = open(a.nvram, 'rb').read() if a.nvram else None
    text = a.input.encode().decode('unicode_escape').encode('latin-1')
    if a.load:
        with open(a.load, 'rb') as f:
            m = pickle.load(f)
        m.io_log = log
        m.duart[1].rx[0].extend(b'' if a.input_at else text)
        sys.stdout.write(''.join(m.console))
    else:
        m = IP4(open(a.prom, 'rb').read(), a.ram, log, b'' if a.input_at else text, nv)
        m.in_delay = False
    m.unmapped = a.unmapped
    if not hasattr(m, 'sysid_prom'):                            # a state saved before the SYSTEM ID PROM model
        m.sysid_prom, m.sysid_pos = bytes(0x20), 0
    def image32(path):
        b = open(path, 'rb').read()
        if len(b) != 0x20:
            sys.exit('%s: %d bytes, not 32' % (path, len(b)))
        return b
    if a.idprom:
        m.idprom = image32(a.idprom)
    if a.sysid:
        m.sysid_prom = image32(a.sysid)
    if not hasattr(m, 'scsi'):                                  # a state saved before the SCSI model
        m.scsi = scsi.Wd33c93()
        m.scsi.dma, m.scsi.irq, m.dma_page = m.scsi_dma, m.scsi_irq, 0
        m.scsi_irq(True)
    def target(spec, default_id):
        i, _, path = spec.rpartition('=')
        return (int(i) if i else default_id), path
    for spec in a.disk:
        i, path = target(spec, 1)
        m.scsi.targets[i] = scsi.ScsiDisk(path)
    if a.cdrom:
        i, path = target(a.cdrom, 4)
        m.scsi.targets[i] = scsi.ScsiDisk(path, product='IP4 CDROM IMAGE', writable=False, cdrom=True)
    m.scsi.log = (lambda t: sys.stderr.write('[%d] scsi %s\n' % (m.icount, t))) if a.scsi_log else None
    m.switches = a.switches
    if a.rtc:
        import calendar, datetime
        m.rtc.set_time(calendar.timegm(datetime.datetime.fromisoformat(a.rtc).timetuple()))
    if a.exc:
        orig = m.take
        def take(e, pc, in_delay):
            sys.stderr.write('[%d] exception %d at %08X badvaddr %08X\n' % (m.icount, e.code, pc, m.badvaddr))
            orig(e, pc, in_delay)
        m.take = take
    last_leds = None
    fed = not a.input_at
    try:
        while m.icount < a.max:
            if not fed and m.icount >= a.input_at:
                m.duart[1].rx[0].extend(text)
                m.duart_irqs()
                fed = True
            if a.trace_from >= 0 and m.icount >= a.trace_from:
                sys.stderr.write('%10d %08X\n' % (m.icount, m.pc))
            if m.pc in a.stop_pc:
                break
            m.step()
            if m.leds != last_leds:
                sys.stderr.write('[%d] LEDs %02X at %08X\n' % (m.icount, m.leds, m.pc))
                last_leds = m.leds
            if a.stop_on and (m.icount & 1023) == 0 and a.stop_on in ''.join(m.console[-200:]):
                break
            if a.save_on and m.console and m.console[-1] == a.save_on[-1] and \
                    ''.join(m.console[-len(a.save_on):]) == a.save_on:
                break
    except KeyboardInterrupt:
        pass
    if a.save:
        m.io_log = None
        m.scsi.log = None
        m.__dict__.pop('take', None)
        with open(a.save, 'wb') as f:
            pickle.dump(m, f)
        sys.stderr.write('[save] state at %d instructions written to %s\n' % (m.icount, a.save))
    sys.stderr.write('\n[stop] %d instructions, pc %08X, status %08X, cause %08X, epc %08X, badvaddr %08X\n'
                     % (m.icount, m.pc, m.status, m.cause | m.hw_ip, m.epc, m.badvaddr))
    if m.other_tx:
        sys.stderr.write('[tx] %d bytes sent on other serial channels\n' % len(m.other_tx))
        for name, ch in sorted({(n, c) for n, c, _ in m.other_tx}):
            text = bytes(v for n, c, v in m.other_tx if (n, c) == (name, ch))
            sys.stderr.write('[tx] %s %s: %r\n' % (name, 'AB'[ch], text[-400:]))
    sys.stderr.write('[io] distinct accesses outside RAM/PROM:\n')
    for (pa, kind), n in sorted(m.io.items()):
        if PROM_LO <= pa < PROM_HI:
            continue
        pc, v = m.io_first[(pa, kind)]
        sys.stderr.write('  %s %08X x%-7d first pc %08X value %s\n' % (kind, pa, n, pc, '' if v is None else '%X' % v))


if __name__ == '__main__':
    main()
