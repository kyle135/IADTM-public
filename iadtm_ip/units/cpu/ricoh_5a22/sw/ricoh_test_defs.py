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
