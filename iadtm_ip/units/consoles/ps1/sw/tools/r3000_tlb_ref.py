#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""R3000 TLB reference model: mips32_1's R3000A mode with TLB_ENABLE = 1.

Source: IDT 79R3081 RISController Hardware User's Manual, Rev 1.2 (1992), the
"extended" (R3081E) versions: chapter 5, "Memory Management", and chapter 6's TLB
exceptions and Context register. ps1_mips_ref.py uses it with --tlb (a PS1 has no TLB).

Segments
  * kuseg (0x00000000-0x7FFFFFFF) and kseg2 (0xC0000000 up) are mapped through the TLB;
    kseg0 and kseg1 are physical = vaddr & 0x1FFFFFFF (kseg0 cacheable, kseg1 not).
  * In user mode (SR.KUc) an address with bit 31 set is an address error, before any
    lookup.

TLB: 64 entries, each mapping one 4 KB page: VPN, PID | PFN, N, D, V, G.
  * An address matches entry i when VPN[i] = vaddr[31:12] and either G[i] or PID[i] is
    EntryHi's PID. No match: a UTLB miss in kuseg (vector 0x80000000, or 0xBFC00100
    with SR.BEV), a TLB miss in kseg2 (the general vector); TLBL for a fetch or load,
    TLBS for a store. A match with V clear: TLBL/TLBS at the general vector. A store
    matching an entry with D clear: Mod (1).
  * Each of these loads BadVAddr, Context.BadVPN (vaddr[30:12]) and EntryHi.VPN
    (vaddr[31:12]); EntryHi.PID is kept. An address error loads BadVAddr only (the
    manual leaves Context's and EntryHi's VPN undefined; they are kept here).
  * A lookup that matches two entries sets SR.TS, which only a reset clears. The manual
    leaves the translation undefined then; here the lowest-numbered entry wins, as in
    the RTL.
  * The manual leaves the entries undefined at reset; mips32_1 resets entry i to VPN
    0x80000 + i (a kseg0 page, never looked up), PID 0, EntryLo 0, and so does this
    model.

Registers (COP0)
  * 0 Index: P (31) and Index (13:8). TLBP sets P when no entry matches EntryHi (VPN, and
    PID unless the entry is global), else clears it and loads Index. MTC0 writes Index
    and keeps P.
  * 1 Random (13:8): counts down every clock from 63 to 8 and round again. The RTL
    trace carries the value each TLBWR and MFC0 used (W records); without a trace the
    model uses 63 - (instruction count % 56).
  * 2 EntryLo: PFN (31:12), N, D, V, G (11:8); 4 Context: PTEBase (31:21, written by
    MTC0), BadVPN (20:2); 10 EntryHi: VPN (31:12), PID (11:6).
  * TLBR loads EntryHi and EntryLo from entry Index; TLBWI writes entry Index, TLBWR
    entry Random, from EntryHi and EntryLo.
"""

import unittest

EXC_MOD, EXC_TLBL, EXC_TLBS = 1, 2, 3
ENTRIES = 64


class TlbFault(Exception):
    """A TLB exception: Mod, TLBL or TLBS, with utlb set for a kuseg miss."""

    def __init__(self, code, vaddr, utlb=False):
        super().__init__(code)
        self.code = code
        self.vaddr = vaddr
        self.utlb = utlb


def mapped(vaddr):
    """kuseg and kseg2 go through the TLB."""
    return vaddr < 0x80000000 or vaddr >= 0xC0000000


class R3000Tlb:
    def __init__(self):
        self.vpn = [0x80000 + i for i in range(ENTRIES)]
        self.pid = [0] * ENTRIES
        self.lo = [0] * ENTRIES          # EntryLo layout: PFN, N, D, V, G
        self.index = 0                   # Index (13:8) as 0-63
        self.probe_fail = False          # Index.P
        self.entry_hi = 0
        self.entry_lo = 0
        self.pte_base = 0                # Context (31:21)
        self.bad_vpn = 0                 # Context (20:2)
        self.ts = False                  # SR.TS

    # Lookup --------------------------------------------------------------------------
    def matches(self, vpn, pid):
        return [i for i in range(ENTRIES)
                if self.vpn[i] == vpn and (self.lo[i] & 0x100 or self.pid[i] == pid)]

    def translate(self, vaddr, store=False):
        """(physical address, cacheable) for vaddr, or a TlbFault. Sets TS on a double
        match. The caller has already raised any address error."""
        if not mapped(vaddr):
            return vaddr & 0x1FFFFFFF, vaddr < 0xA0000000
        hits = self.matches(vaddr >> 12, (self.entry_hi >> 6) & 0x3F)
        if len(hits) > 1:
            self.ts = True
        if not hits:
            raise TlbFault(EXC_TLBS if store else EXC_TLBL, vaddr, utlb=vaddr < 0x80000000)
        lo = self.lo[hits[0]]
        if not lo & 0x200:                                      # V
            raise TlbFault(EXC_TLBS if store else EXC_TLBL, vaddr)
        if store and not lo & 0x400:                            # D
            raise TlbFault(EXC_MOD, vaddr)
        return (lo & 0xFFFFF000) | (vaddr & 0xFFF), not lo & 0x800

    def phys(self, vaddr):
        """The physical address of an access translate() has already allowed."""
        if not mapped(vaddr):
            return vaddr & 0x1FFFFFFF
        hits = self.matches(vaddr >> 12, (self.entry_hi >> 6) & 0x3F)
        return (self.lo[hits[0]] & 0xFFFFF000) | (vaddr & 0xFFF)

    def fault(self, vaddr):
        """A TLB exception's effect on Context and EntryHi (BadVAddr is the CPU's)."""
        self.bad_vpn = (vaddr >> 12) & 0x7FFFF
        self.entry_hi = (vaddr & 0xFFFFF000) | (self.entry_hi & 0xFC0)

    # Instructions --------------------------------------------------------------------
    def tlbr(self):
        i = self.index
        self.entry_hi = (self.vpn[i] << 12) | (self.pid[i] << 6)
        self.entry_lo = self.lo[i]

    def write(self, i):
        self.vpn[i] = self.entry_hi >> 12
        self.pid[i] = (self.entry_hi >> 6) & 0x3F
        self.lo[i] = self.entry_lo

    def tlbp(self):
        hits = self.matches(self.entry_hi >> 12, (self.entry_hi >> 6) & 0x3F)
        self.probe_fail = not hits
        if hits:
            self.index = hits[0]

    # COP0 registers ------------------------------------------------------------------
    def mfc0(self, rd):
        if rd == 0:
            return (int(self.probe_fail) << 31) | (self.index << 8)
        if rd == 2:
            return self.entry_lo
        if rd == 4:
            return (self.pte_base << 21) | (self.bad_vpn << 2)
        return self.entry_hi                                    # 10

    def mtc0(self, rd, value):
        if rd == 0:
            self.index = (value >> 8) & 0x3F
        elif rd == 2:
            self.entry_lo = value & 0xFFFFFF00
        elif rd == 4:
            self.pte_base = (value >> 21) & 0x7FF
        elif rd == 10:
            self.entry_hi = value & 0xFFFFFFC0


class R3000TlbTest(unittest.TestCase):
    def setUp(self):
        self.t = R3000Tlb()

    def put(self, i, hi, lo):
        self.t.mtc0(10, hi)
        self.t.mtc0(2, lo)
        self.t.write(i)

    def test_unmapped_segments(self):
        self.assertEqual(self.t.translate(0x80012344), (0x00012344, True))
        self.assertEqual(self.t.translate(0xBFC00000), (0x1FC00000, False))

    def test_reset_entries_match_nothing(self):
        for va in (0x00000000, 0x7FFFF000, 0xC0000000, 0xFFFFF000):
            with self.assertRaises(TlbFault):
                self.t.translate(va)
        self.assertFalse(self.t.ts)

    def test_miss_kinds(self):
        with self.assertRaises(TlbFault) as c:
            self.t.translate(0x00400000, store=True)
        self.assertEqual((c.exception.code, c.exception.utlb), (EXC_TLBS, True))
        with self.assertRaises(TlbFault) as c:
            self.t.translate(0xC0001000)
        self.assertEqual((c.exception.code, c.exception.utlb), (EXC_TLBL, False))

    def test_translate_pid_global_n(self):
        self.put(9, 0x00400000 | (5 << 6), 0x00123000 | 0x600)          # V, D
        self.assertEqual(self.t.translate(0x00400ABC), (0x00123ABC, True))
        self.t.mtc0(10, 6 << 6)                                          # another PID
        with self.assertRaises(TlbFault):
            self.t.translate(0x00400ABC)
        self.put(10, 0x00401000, 0x00124000 | 0xF00)                     # N D V G
        self.t.mtc0(10, 33 << 6)
        self.assertEqual(self.t.translate(0x00401004, store=True), (0x00124004, False))

    def test_invalid_and_mod(self):
        self.put(1, 0xC0002000, 0x00002000)                              # V clear
        with self.assertRaises(TlbFault) as c:
            self.t.translate(0xC0002000)
        self.assertEqual((c.exception.code, c.exception.utlb), (EXC_TLBL, False))
        self.put(2, 0x00003000, 0x00003200)                              # V, D clear
        self.assertEqual(self.t.translate(0x00003010)[0], 0x00003010)
        with self.assertRaises(TlbFault) as c:
            self.t.translate(0x00003010, store=True)
        self.assertEqual(c.exception.code, EXC_MOD)

    def test_double_match_sets_ts(self):
        self.put(3, 0x00005000, 0x00006200)
        self.put(4, 0x00005000, 0x00007200)
        self.assertEqual(self.t.translate(0x00005000)[0], 0x00006000)    # lowest wins
        self.assertTrue(self.t.ts)

    def test_probe_read_and_masks(self):
        self.put(17, 0x12345FFF, 0xABCDEFFF)
        self.t.mtc0(10, 0x12345000)
        self.t.tlbp()
        self.assertEqual(self.t.mfc0(0), 17 << 8)
        self.t.mtc0(10, 0x99999000)
        self.t.tlbp()
        self.assertEqual(self.t.mfc0(0), 0x80000000 | (17 << 8))
        self.t.mtc0(0, 0xFFFFFFFF)
        self.assertEqual(self.t.mfc0(0), 0x80003F00)                     # P kept
        self.t.index = 17
        self.t.tlbr()
        self.assertEqual((self.t.mfc0(10), self.t.mfc0(2)), (0x12345FC0, 0xABCDEF00))

    def test_fault_loads_context_and_entryhi(self):
        self.t.mtc0(4, 0xFFFFFFFF)
        self.t.mtc0(10, 0x00000FC0)
        self.t.fault(0xC1234567)
        self.assertEqual(self.t.mfc0(4), 0xFFE00000 | (0x41234 << 2))
        self.assertEqual(self.t.mfc0(10), 0xC1234FC0)


if __name__ == "__main__":
    unittest.main()
