#!/usr/bin/env python3
"""Instruction-level regression definitions for the ricoh_5a22 core in emulation mode.

The mos_6502 directed suite is reused as-is (the 65C816 in emulation mode runs
the NMOS instruction set), minus tests that pin NMOS-only quirks. 65C02 additions
and emulation-mode behavior specific to the 65C816 are added below.

Protocol matches mos_6502/sw: code written at 0xFFFC is relocated to 0x8000 with
a reset vector pointing at it, and each test checks one result byte.
"""

from __future__ import annotations

import importlib.util
import sys
from dataclasses import replace
from pathlib import Path

_MOS_DEFS = Path(__file__).resolve().parents[2] / "mos_6502" / "sw" / "test_defs.py"
_spec = importlib.util.spec_from_file_location("mos_6502_test_defs", _MOS_DEFS)
_mos = importlib.util.module_from_spec(_spec)
sys.modules["mos_6502_test_defs"] = _mos
_spec.loader.exec_module(_mos)

MemBlock = _mos.MemBlock
TestCase = _mos.TestCase

# NMOS-only behavior that the 65C816 deliberately fixes.
NMOS_ONLY = {"jmp_ind_page_wrap"}

# These read the BRK-pushed status byte at $01FB, which assumes the 6502's S=$FD after
# reset. The 65C816 resets S to $01FF, so the same byte lands at $01FD.
SP_RESET_DEPENDENT = {
    "cli_clears_irq_disable", "sei_sets_irq_disable",
    "sed_sets_decimal", "cld_clears_decimal",
}


def _adapt(t: TestCase) -> TestCase:
    if t.name in SP_RESET_DEPENDENT:
        return replace(t, check_addr=t.check_addr + 2)
    return t


INHERITED: list[TestCase] = [_adapt(t) for t in _mos.TESTS if t.name not in NMOS_ONLY]

ENTRY = 0xFFFC


def prog(*chunks: bytes) -> list[MemBlock]:
    return [MemBlock(ENTRY, bytes(b"".join(chunks)))]


EXTRA: list[TestCase] = [
    TestCase(
        name="reset_sp",
        description="Reset leaves S at $01FF",
        blocks=prog(bytes([0xBA, 0x86, 0xF1])),               # TSX; STX $F1
        check_addr=0x00F1, check_val=0xFF,
    ),
    TestCase(
        name="stack_page1",
        description="PHA writes into page 1",
        blocks=prog(bytes([0xA9, 0xA5, 0x48,                   # LDA #$A5; PHA
                           0xAD, 0xFF, 0x01, 0x8D, 0xF2, 0x00])),  # LDA $01FF; STA $F2
        check_addr=0x00F2, check_val=0xA5,
    ),
    TestCase(
        name="php_b_flag",
        description="PHP pushes P with bits 5 and 4 set in emulation mode",
        blocks=prog(bytes([0x08, 0x68, 0x29, 0x30, 0x8D, 0xF0, 0x00])),  # PHP; PLA; AND #$30; STA $F0
        check_addr=0x00F0, check_val=0x30,
    ),
    TestCase(
        name="bra",
        description="BRA always branches",
        blocks=prog(bytes([0x80, 0x02, 0xA9, 0x11, 0xA9, 0x77, 0x8D, 0xF0, 0x00])),
        check_addr=0x00F0, check_val=0x77,
    ),
    TestCase(
        name="phx_plx",
        description="PHX/PLX round trip",
        blocks=prog(bytes([0xA2, 0x3C, 0xDA, 0xA2, 0x00, 0xFA, 0x86, 0xF1])),
        check_addr=0x00F1, check_val=0x3C,
    ),
    TestCase(
        name="phy_ply",
        description="PHY/PLY round trip",
        blocks=prog(bytes([0xA0, 0x5D, 0x5A, 0xA0, 0x00, 0x7A, 0x84, 0xF1])),
        check_addr=0x00F1, check_val=0x5D,
    ),
    TestCase(
        name="stz_abs",
        description="STZ abs clears memory",
        blocks=prog(bytes([0xA9, 0xFF, 0x8D, 0xF2, 0x00, 0x9C, 0xF2, 0x00])),
        check_addr=0x00F2, check_val=0x00,
    ),
    TestCase(
        name="stz_zpx",
        description="STZ zp,X clears memory",
        blocks=prog(bytes([0xA9, 0x5A, 0x85, 0xF3, 0xA2, 0x03, 0x74, 0xF0])),
        check_addr=0x00F3, check_val=0x00,
    ),
    TestCase(
        name="inc_a",
        description="INC A",
        blocks=prog(bytes([0xA9, 0x41, 0x1A, 0x8D, 0xF4, 0x00])),
        check_addr=0x00F4, check_val=0x42,
    ),
    TestCase(
        name="dec_a",
        description="DEC A",
        blocks=prog(bytes([0xA9, 0x41, 0x3A, 0x8D, 0xF4, 0x00])),
        check_addr=0x00F4, check_val=0x40,
    ),
    TestCase(
        name="tsb_zp",
        description="TSB sets accumulator bits in memory",
        blocks=prog(bytes([0xA9, 0xF0, 0x85, 0xF6, 0xA9, 0x0F, 0x04, 0xF6])),
        check_addr=0x00F6, check_val=0xFF,
    ),
    TestCase(
        name="trb_zp",
        description="TRB clears accumulator bits in memory",
        blocks=prog(bytes([0xA9, 0xFF, 0x85, 0xF7, 0xA9, 0x0F, 0x14, 0xF7])),
        check_addr=0x00F7, check_val=0xF0,
    ),
    TestCase(
        name="bit_imm_z_only",
        description="BIT #imm sets only Z; BEQ then skips the clobber",
        blocks=prog(bytes([0xA9, 0x01, 0x89, 0x80, 0xF0, 0x02, 0xA9, 0xEE, 0x8D, 0xF8, 0x00])),
        check_addr=0x00F8, check_val=0x01,
    ),
    TestCase(
        name="lda_dp_indirect",
        description="LDA (dp) loads through a direct-page pointer",
        blocks=prog(bytes([
            0xA9, 0x00, 0x85, 0xE0, 0xA9, 0x02, 0x85, 0xE1,    # ptr $E0 -> $0200
            0xA9, 0x9C, 0x8D, 0x00, 0x02,                      # [$0200] = $9C
            0xA9, 0x00, 0xB2, 0xE0, 0x8D, 0xF9, 0x00,          # LDA ($E0); STA $F9
        ])),
        check_addr=0x00F9, check_val=0x9C,
    ),
    TestCase(
        name="sta_dp_indirect",
        description="STA (dp) stores through a direct-page pointer",
        blocks=prog(bytes([
            0xA9, 0x00, 0x85, 0xE0, 0xA9, 0x02, 0x85, 0xE1,
            0xA9, 0x3C, 0x92, 0xE0,                            # STA ($E0)
            0xAD, 0x00, 0x02, 0x8D, 0xFA, 0x00,                # LDA $0200; STA $FA
        ])),
        check_addr=0x00FA, check_val=0x3C,
    ),
    TestCase(
        name="jmp_abs_x_indirect",
        description="JMP (abs,X) fetches the target from a table",
        blocks=[
            MemBlock(ENTRY, bytes([0xA2, 0x02, 0x7C, 0xFE, 0x0F])),
            MemBlock(0x1000, bytes([0x00, 0x03])),
            MemBlock(0x0300, bytes([0xA9, 0x6B, 0x8D, 0xFB, 0x00])),
        ],
        check_addr=0x00FB, check_val=0x6B,
    ),
    TestCase(
        name="jsr_abs_x_indirect",
        description="JSR (abs,X) calls through a table and RTS returns",
        blocks=[
            MemBlock(ENTRY, bytes([0xA2, 0x02, 0xFC, 0xFE, 0x0F, 0x8D, 0xFC, 0x00])),
            MemBlock(0x1000, bytes([0x00, 0x03])),
            MemBlock(0x0300, bytes([0xA9, 0x4D, 0x60])),
        ],
        check_addr=0x00FC, check_val=0x4D,
    ),
    TestCase(
        name="jmp_ind_no_page_bug",
        description="JMP (abs) at $xxFF reads the high byte from the next page (65816 fix)",
        blocks=[
            MemBlock(ENTRY, bytes([0x6C, 0xFF, 0x12])),
            MemBlock(0x12FF, bytes([0x00])),
            MemBlock(0x1300, bytes([0x03])),
            MemBlock(0x1200, bytes([0x04])),
            MemBlock(0x0300, bytes([0xA9, 0x5A, 0x8D, 0xF7, 0x00])),
        ],
        check_addr=0x00F7, check_val=0x5A,
    ),
    TestCase(
        name="zp_x_wraps",
        description="LDA zp,X wraps within the direct page in emulation mode",
        blocks=prog(bytes([0xA9, 0x77, 0x85, 0x08, 0xA2, 0x10, 0xB5, 0xF8, 0x8D, 0xF3, 0x00])),
        check_addr=0x00F3, check_val=0x77,
    ),
    TestCase(
        name="brk_sets_i_clears_d",
        description="BRK sets I and clears D (65C02/65816 behavior)",
        blocks=[
            MemBlock(ENTRY, bytes([0xF8, 0x00, 0xEA])),        # SED; BRK; (signature)
            MemBlock(0xFFFE, bytes([0x00, 0x03])),
            MemBlock(0x0300, bytes([0x08, 0x68, 0x29, 0x0C,    # PHP; PLA; AND #$0C
                                    0x8D, 0xFD, 0x00])),
        ],
        check_addr=0x00FD, check_val=0x04,
    ),
]

TESTS: list[TestCase] = INHERITED + EXTRA

# ---------------------------------------------------------------------------
# Gate 4: native mode and 8/16-bit accumulator and index widths
# ---------------------------------------------------------------------------
NAT = bytes([0x18, 0xFB])                  # CLC; XCE        -> native mode (M=X=1)
REP20, REP10, REP30 = bytes([0xC2, 0x20]), bytes([0xC2, 0x10]), bytes([0xC2, 0x30])
SEP20, SEP10 = bytes([0xE2, 0x20]), bytes([0xE2, 0x10])


def multi(name: str, description: str, blocks: list[MemBlock], checks: dict[int, int],
          budget: int = 300) -> list[TestCase]:
    """One TestCase per checked byte, so 16-bit results can be verified byte by byte."""
    return [
        TestCase(name=f"{name}_{addr:04x}", description=description, blocks=blocks,
                 check_addr=addr, check_val=val, cycle_budget=budget)
        for addr, val in checks.items()
    ]


def native(name: str, description: str, body: bytes, checks: dict[int, int],
           extra: list[MemBlock] | None = None) -> list[TestCase]:
    return multi(name, description, prog(NAT, body) + (extra or []), checks)


NATIVE: list[TestCase] = [
    *native("nat_lda_sta16", "LDA #imm16 / STA abs write two bytes",
            REP20 + bytes([0xA9, 0x34, 0x12, 0x8D, 0xF0, 0x00]), {0xF0: 0x34, 0xF1: 0x12}),
    *native("nat_ldx_stx16", "LDX #imm16 / STX abs",
            REP10 + bytes([0xA2, 0xCD, 0xAB, 0x8E, 0xF0, 0x00]), {0xF0: 0xCD, 0xF1: 0xAB}),
    *native("nat_ldy_sty16", "LDY #imm16 / STY abs",
            REP10 + bytes([0xA0, 0x57, 0x13, 0x8C, 0xF0, 0x00]), {0xF0: 0x57, 0xF1: 0x13}),
    *native("nat_adc16", "16-bit ADC carries between bytes",
            REP20 + bytes([0x18, 0xA9, 0xFF, 0x12, 0x69, 0x01, 0x00, 0x8D, 0xF0, 0x00]),
            {0xF0: 0x00, 0xF1: 0x13}),
    *native("nat_sbc16", "16-bit SBC borrows between bytes",
            REP20 + bytes([0x38, 0xA9, 0x00, 0x13, 0xE9, 0x01, 0x00, 0x8D, 0xF0, 0x00]),
            {0xF0: 0xFF, 0xF1: 0x12}),
    *native("nat_adc16_bcd", "16-bit decimal ADC",
            REP20 + bytes([0xF8, 0x18, 0xA9, 0x99, 0x12, 0x69, 0x01, 0x00, 0x8D, 0xF0, 0x00]),
            {0xF0: 0x00, 0xF1: 0x13}),
    *native("nat_adc16_overflow", "16-bit ADC sets V on signed overflow",
            REP20 + bytes([0x18, 0xA9, 0xFF, 0x7F, 0x69, 0x01, 0x00, 0x70, 0x03,
                           0xA9, 0x00, 0x00, 0x8D, 0xF0, 0x00]),
            {0xF0: 0x00, 0xF1: 0x80}),
    *native("nat_inc_mem16", "INC abs on a 16-bit datum",
            REP20 + bytes([0xA9, 0xFF, 0x00, 0x8D, 0xF0, 0x00, 0xEE, 0xF0, 0x00]),
            {0xF0: 0x00, 0xF1: 0x01}),
    *native("nat_asl_mem16", "ASL abs on a 16-bit datum",
            REP20 + bytes([0xA9, 0x81, 0x40, 0x8D, 0xF0, 0x00, 0x0E, 0xF0, 0x00]),
            {0xF0: 0x02, 0xF1: 0x81}),
    *native("nat_dec_a16", "DEC A in 16-bit mode",
            REP20 + bytes([0xA9, 0x00, 0x01, 0x3A, 0x8D, 0xF0, 0x00]), {0xF0: 0xFF, 0xF1: 0x00}),
    *native("nat_rol_a16", "ROL A shifts the carry into a 16-bit accumulator",
            REP20 + bytes([0x38, 0xA9, 0x00, 0x80, 0x2A, 0x8D, 0xF0, 0x00]), {0xF0: 0x01, 0xF1: 0x00}),
    *native("nat_stz16", "STZ abs clears two bytes",
            REP20 + bytes([0xA9, 0xFF, 0xFF, 0x8D, 0xF0, 0x00, 0x9C, 0xF0, 0x00]),
            {0xF0: 0x00, 0xF1: 0x00}),
    *native("nat_tsb16", "TSB abs on a 16-bit datum",
            REP20 + bytes([0xA9, 0xF0, 0x00, 0x8D, 0xF0, 0x00, 0xA9, 0x0F, 0x0F, 0x0C, 0xF0, 0x00]),
            {0xF0: 0xFF, 0xF1: 0x0F}),
    *native("nat_trb16", "TRB abs on a 16-bit datum",
            REP20 + bytes([0xA9, 0xFF, 0xFF, 0x8D, 0xF0, 0x00, 0xA9, 0x0F, 0x0F, 0x1C, 0xF0, 0x00]),
            {0xF0: 0xF0, 0xF1: 0xF0}),
    *native("nat_pha_pla16", "PHA/PLA move two bytes",
            REP20 + bytes([0xA9, 0xEF, 0xBE, 0x48, 0xA9, 0x00, 0x00, 0x68, 0x8D, 0xF0, 0x00]),
            {0xF0: 0xEF, 0xF1: 0xBE}),
    *native("nat_phx_plx16", "PHX/PLX move two bytes",
            REP10 + bytes([0xA2, 0x34, 0x12, 0xDA, 0xA2, 0x00, 0x00, 0xFA, 0x8E, 0xF0, 0x00]),
            {0xF0: 0x34, 0xF1: 0x12}),
    *native("nat_php_plp_m", "PLP restores M=0 so the next LDA # is 16-bit",
            REP20 + bytes([0x08, 0xE2, 0x20, 0x28, 0xA9, 0x34, 0x12, 0x8D, 0xF0, 0x00]),
            {0xF0: 0x34, 0xF1: 0x12}),
    *native("nat_sep_clears_idx_high", "SEP #$10 zeroes the index high bytes",
            REP10 + bytes([0xA2, 0x34, 0x12]) + SEP10 + REP10 + bytes([0x8E, 0xF0, 0x00]),
            {0xF0: 0x34, 0xF1: 0x00}),
    *native("nat_tax_txa16", "TAX/TXA move 16 bits",
            REP30 + bytes([0xA9, 0x34, 0x12, 0xAA, 0xA9, 0x00, 0x00, 0x8A, 0x8D, 0xF0, 0x00]),
            {0xF0: 0x34, 0xF1: 0x12}),
    *native("nat_tax_m8_x16", "TAX is 16 bits when X=0 even with M=1",
            REP30 + bytes([0xA9, 0x34, 0x12]) + SEP20 + bytes([0xAA, 0x86, 0xF0]),
            {0xF0: 0x34, 0xF1: 0x12}),
    *native("nat_cmp16_bcs", "16-bit CMP sets carry and BCS skips the next load",
            REP20 + bytes([0xA9, 0x00, 0x80, 0xC9, 0xFF, 0x7F, 0xB0, 0x03,
                           0xA9, 0x01, 0x00, 0x8D, 0xF0, 0x00]),
            {0xF0: 0x00, 0xF1: 0x80}),
    *native("nat_bit_imm16_z", "BIT #imm16 sets Z",
            REP20 + bytes([0xA9, 0x00, 0x01, 0x89, 0xFF, 0x00, 0xF0, 0x03,
                           0xA9, 0x05, 0x05, 0x8D, 0xF0, 0x00]),
            {0xF0: 0x00, 0xF1: 0x01}),
    *native("nat_inx_wrap16", "INX wraps at 16 bits",
            REP10 + bytes([0xA2, 0xFF, 0xFF, 0xE8, 0x8E, 0xF0, 0x00]), {0xF0: 0x00, 0xF1: 0x00}),
    *native("nat_dex_borrow16", "DEX borrows across bytes",
            REP10 + bytes([0xA2, 0x00, 0x01, 0xCA, 0x8E, 0xF0, 0x00]), {0xF0: 0xFF, 0xF1: 0x00}),
    *native("nat_abs_x16", "LDA abs,X with a 16-bit index",
            REP10 + bytes([0xA2, 0x00, 0x01, 0xBD, 0x00, 0x10, 0x8D, 0xF0, 0x00]),
            {0xF0: 0x5C}, extra=[MemBlock(0x1100, bytes([0x5C]))]),
    *native("nat_mixed_widths", "M=1 with X=0: 8-bit A and 16-bit X",
            REP10 + bytes([0xA2, 0x34, 0x12, 0xA9, 0x56, 0x8D, 0xF0, 0x00, 0x86, 0xF1]),
            {0xF0: 0x56, 0xF1: 0x34, 0xF2: 0x12}),
    *native("nat_mixed_m16_x8", "M=0 with X=1: 16-bit A and 8-bit X",
            REP20 + bytes([0xA2, 0x56, 0xA9, 0x34, 0x12, 0x8D, 0xF0, 0x00, 0x8E, 0xF2, 0x00]),
            {0xF0: 0x34, 0xF1: 0x12, 0xF2: 0x56, 0xF3: 0xEA}),
    *native("nat_ldx_abs16", "LDX abs reads two bytes",
            REP30 + bytes([0xA9, 0xEF, 0xBE, 0x8D, 0xF0, 0x00, 0xAE, 0xF0, 0x00, 0x86, 0xF2]),
            {0xF2: 0xEF, 0xF3: 0xBE}),
    *native("nat_dp_page_cross16", "16-bit STA dp at $FF continues at $0100 in native mode",
            REP20 + bytes([0xA9, 0xCD, 0xAB, 0x85, 0xFF]), {0x00FF: 0xCD, 0x0100: 0xAB}),
    *native("nat_dp_indirect16", "LDA (dp) with a 16-bit datum",
            REP20 + bytes([0xA9, 0x00, 0x02, 0x85, 0xE0, 0xA9, 0x34, 0x12, 0x8D, 0x00, 0x02,
                           0xA9, 0x00, 0x00, 0xB2, 0xE0, 0x8D, 0xF0, 0x00]),
            {0xF0: 0x34, 0xF1: 0x12}),
    *native("nat_dp_indirect_y16", "LDA (dp),Y with 16-bit Y and A",
            REP30 + bytes([0xA9, 0x00, 0x02, 0x85, 0xE0, 0xA9, 0x34, 0x12, 0x8D, 0x01, 0x02,
                           0xA9, 0x00, 0x00, 0xA0, 0x01, 0x00, 0xB1, 0xE0, 0x8D, 0xF0, 0x00]),
            {0xF0: 0x34, 0xF1: 0x12}),
    *native("nat_stack_beyond_page1", "Native S is 16 bits: PHA lands outside page 1",
            REP10 + bytes([0xA2, 0x00, 0x03, 0x9A, 0xA9, 0x5A, 0x48, 0xAD, 0x00, 0x03, 0x8D, 0xF0, 0x00]),
            {0xF0: 0x5A}),
    *native("nat_jsr_rts", "JSR/RTS in native mode",
            bytes([0xA9, 0x10, 0x20, 0x00, 0x02, 0x8D, 0xF0, 0x00]), {0xF0: 0x77},
            extra=[MemBlock(0x0200, bytes([0xA9, 0x77, 0x60]))]),
    *multi("xce_back_to_emulation", "XCE into emulation forces S high byte to $01",
           prog(NAT, REP10, bytes([0xA2, 0xBC, 0x5A, 0x9A, 0x38, 0xFB, 0xA9, 0x77, 0x48,
                                   0xAD, 0xBC, 0x01, 0x8D, 0xF0, 0x00])), {0xF0: 0x77}),
    *multi("xce_clears_idx_high", "XCE into emulation zeroes the index high bytes",
           prog(NAT, REP10, bytes([0xA2, 0x34, 0x12, 0x38, 0xFB, 0x18, 0xFB]), REP10,
                bytes([0x86, 0xF0])), {0xF0: 0x34, 0xF1: 0x00}),
    *multi("emu_rep_no_effect", "REP cannot clear M/X while E=1",
           prog(REP30, bytes([0xA9, 0x12, 0x8D, 0xF0, 0x00])), {0xF0: 0x12}),
]

TESTS += NATIVE
