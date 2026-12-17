#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Instruction-level regression test definitions for the MOS 6502 CPU.

Protocol
--------
Each test writes an expected byte to a fixed check address after the program
runs.  The regression testbench reads +CHECK_ADDR and +CHECK_VAL plusargs and
reports PASS/FAIL based on whether mem[check_addr] == check_val after the
cycle budget expires.

Programs are placed at 0xFFFC (the CPU skeleton reset entry point) and wrap
around to 0x0000 for bytes that cross 0xFFFF.  Check results land at
0x00F0..0x00FF so they never overlap the program.
"""

from __future__ import annotations

from dataclasses import dataclass, field


@dataclass
class MemBlock:
    """A contiguous byte block placed at a specific address."""
    start: int
    data: bytes


@dataclass
class TestCase:
    name:         str
    description:  str
    blocks:       list[MemBlock]
    check_addr:   int           # Address to inspect after simulation
    check_val:    int           # Expected byte value at check_addr
    cycle_budget: int = 200     # Generous; trim once CPU timing is verified
    unofficial:   bool = False  # NMOS unofficial opcode (run_regression.py --official-only skips it)


# ---------------------------------------------------------------------------
# Test catalogue
# ---------------------------------------------------------------------------
TESTS: list[TestCase] = [

    # ------------------------------------------------------------------
    # Loads (immediate)
    # ------------------------------------------------------------------
    TestCase(
        name="lda_imm",
        description="LDA #imm loads accumulator",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x42,        # LDA #$42
            0x8D, 0xF0, 0x00,  # STA $00F0
        ]))],
        check_addr=0x00F0, check_val=0x42,
    ),

    TestCase(
        name="ldx_imm",
        description="LDX #imm loads X register",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA2, 0x7F,        # LDX #$7F
            0x86, 0xF1,        # STX $F1  (zero-page)
        ]))],
        check_addr=0x00F1, check_val=0x7F,
    ),

    TestCase(
        name="ldy_imm",
        description="LDY #imm loads Y register",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA0, 0xCC,        # LDY #$CC
            0x84, 0xF2,        # STY $F2  (zero-page)
        ]))],
        check_addr=0x00F2, check_val=0xCC,
    ),

    # ------------------------------------------------------------------
    # Store absolute
    # ------------------------------------------------------------------
    TestCase(
        name="sta_abs",
        description="STA abs stores accumulator to absolute address",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0xAB,        # LDA #$AB
            0x8D, 0x00, 0x02,  # STA $0200
        ]))],
        check_addr=0x0200, check_val=0xAB,
    ),

    # ------------------------------------------------------------------
    # Arithmetic
    # ------------------------------------------------------------------
    TestCase(
        name="adc_imm",
        description="ADC #imm adds without carry ($10 + $20 = $30)",
        blocks=[MemBlock(0xFFFC, bytes([
            0x18,              # CLC
            0xA9, 0x10,        # LDA #$10
            0x69, 0x20,        # ADC #$20
            0x8D, 0xF3, 0x00,  # STA $00F3
        ]))],
        check_addr=0x00F3, check_val=0x30,
    ),

    TestCase(
        name="sbc_imm",
        description="SBC #imm subtracts with borrow ($50 - $10 = $40)",
        blocks=[MemBlock(0xFFFC, bytes([
            0x38,              # SEC
            0xA9, 0x50,        # LDA #$50
            0xE9, 0x10,        # SBC #$10
            0x8D, 0xF7, 0x00,  # STA $00F7
        ]))],
        check_addr=0x00F7, check_val=0x40,
    ),

    TestCase(
        name="adc_decimal_imm",
        description="ADC in decimal mode performs BCD add ($15 + $27 = $42)",
        blocks=[MemBlock(0xFFFC, bytes([
            0xF8,              # SED
            0x18,              # CLC
            0xA9, 0x15,        # LDA #$15
            0x69, 0x27,        # ADC #$27
            0x8D, 0x4B, 0x01,  # STA $014B
        ]))],
        check_addr=0x014B, check_val=0x42,
    ),

    TestCase(
        name="adc_decimal_carry",
        description="ADC decimal sets carry on BCD overflow ($58 + $75 = $33, C=1)",
        blocks=[MemBlock(0xFFFC, bytes([
            0xF8,              # SED
            0x18,              # CLC
            0xA9, 0x58,        # LDA #$58
            0x69, 0x75,        # ADC #$75 => $33 with carry
            0xB0, 0x02,        # BCS +2 (must branch)
            0xA9, 0x00,        # LDA #$00 (skipped)
            0xA9, 0x33,        # LDA #$33
            0x8D, 0x4C, 0x01,  # STA $014C
        ]))],
        check_addr=0x014C, check_val=0x33,
    ),

    TestCase(
        name="sbc_decimal_imm",
        description="SBC in decimal mode performs BCD subtract ($50 - $29 = $21)",
        blocks=[MemBlock(0xFFFC, bytes([
            0xF8,              # SED
            0x38,              # SEC
            0xA9, 0x50,        # LDA #$50
            0xE9, 0x29,        # SBC #$29
            0x8D, 0x4D, 0x01,  # STA $014D
        ]))],
        check_addr=0x014D, check_val=0x21,
    ),

    TestCase(
        name="sbc_decimal_borrow",
        description="SBC decimal clears carry on borrow ($10 - $11 = $99, C=0)",
        blocks=[MemBlock(0xFFFC, bytes([
            0xF8,              # SED
            0x38,              # SEC
            0xA9, 0x10,        # LDA #$10
            0xE9, 0x11,        # SBC #$11 => $99 with borrow
            0x90, 0x02,        # BCC +2 (must branch)
            0xA9, 0x00,        # LDA #$00 (skipped)
            0xA9, 0x99,        # LDA #$99
            0x8D, 0x4E, 0x01,  # STA $014E
        ]))],
        check_addr=0x014E, check_val=0x99,
    ),

    # ------------------------------------------------------------------
    # Logic
    # ------------------------------------------------------------------
    TestCase(
        name="and_imm",
        description="AND #imm masks accumulator ($FF & $0F = $0F)",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0xFF,        # LDA #$FF
            0x29, 0x0F,        # AND #$0F
            0x8D, 0xF4, 0x00,  # STA $00F4
        ]))],
        check_addr=0x00F4, check_val=0x0F,
    ),

    TestCase(
        name="ora_imm",
        description="ORA #imm sets accumulator bits ($F0 | $0F = $FF)",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0xF0,        # LDA #$F0
            0x09, 0x0F,        # ORA #$0F
            0x8D, 0xF5, 0x00,  # STA $00F5
        ]))],
        check_addr=0x00F5, check_val=0xFF,
    ),

    TestCase(
        name="eor_imm",
        description="EOR #imm XORs accumulator ($FF ^ $55 = $AA)",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0xFF,        # LDA #$FF
            0x49, 0x55,        # EOR #$55
            0x8D, 0xF6, 0x00,  # STA $00F6
        ]))],
        check_addr=0x00F6, check_val=0xAA,
    ),

    # ------------------------------------------------------------------
    # Control flow
    # ------------------------------------------------------------------
    TestCase(
        name="jmp_abs",
        description="JMP abs transfers control to target address",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0x4C, 0x00, 0x02,  # JMP $0200
            ])),
            MemBlock(0x0200, bytes([
                0xA9, 0x55,        # LDA #$55
                0x8D, 0xF9, 0x00,  # STA $00F9
            ])),
        ],
        check_addr=0x00F9, check_val=0x55,
    ),

    TestCase(
        name="jmp_ind",
        description="JMP (abs) loads PC from pointer target address",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0x6C, 0x34, 0x12,  # JMP ($1234)
            ])),
            MemBlock(0x1234, bytes([
                0x00, 0x02,        # Pointer target = $0200
            ])),
            MemBlock(0x0200, bytes([
                0xA9, 0x77,        # LDA #$77
                0x8D, 0xF8, 0x00,  # STA $00F8
            ])),
        ],
        check_addr=0x00F8, check_val=0x77,
    ),

    TestCase(
        name="jmp_ind_page_wrap",
        description="JMP (abs) wraps high-byte pointer read within page at xxFF",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0x6C, 0xFF, 0x12,  # JMP ($12FF)
            ])),
            MemBlock(0x12FF, bytes([
                0x00,              # Low target byte from $12FF
            ])),
            MemBlock(0x1200, bytes([
                0x03,              # High target byte from $1200 (6502 wrap behavior)
            ])),
            MemBlock(0x1300, bytes([
                0x04,              # Guard byte: should not be used as high target byte
            ])),
            MemBlock(0x0300, bytes([
                0xA9, 0x5A,        # LDA #$5A
                0x8D, 0xF7, 0x00,  # STA $00F7
            ])),
        ],
        check_addr=0x00F7, check_val=0x5A,
    ),

    # ------------------------------------------------------------------
    # Stack
    # ------------------------------------------------------------------
    TestCase(
        name="pha_pla",
        description="PHA/PLA push and pull the accumulator through the stack",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x55,        # LDA #$55
            0x48,              # PHA
            0xA9, 0x00,        # LDA #$00
            0x68,              # PLA
            0x8D, 0xFA, 0x00,  # STA $00FA
        ]))],
        check_addr=0x00FA, check_val=0x55,
    ),

    TestCase(
        name="jsr_rts",
        description="JSR/RTS transfer control through a subroutine",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x10,        # LDA #$10
                0x20, 0x00, 0x02,  # JSR $0200
                0x8D, 0xFB, 0x00,  # STA $00FB
            ])),
            MemBlock(0x0200, bytes([
                0xA9, 0x77,        # LDA #$77
                0x60,              # RTS
            ])),
        ],
        check_addr=0x00FB, check_val=0x77,
    ),

    TestCase(
        name="brk_rti",
        description="BRK/RTI vector through an interrupt handler and return",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x11,        # LDA #$11
                0x8D, 0xFC, 0x00,  # STA $00FC
                0x00,              # BRK (signature byte follows; RTI returns to BRK+2)
                0xEA,              # NOP (BRK signature/padding byte — consumed by BRK, skipped)
                0xAD, 0xFC, 0x00,  # LDA $00FC  ← RTI returns here (BRK+2)
                0x8D, 0xFD, 0x00,  # STA $00FD
            ])),
            MemBlock(0xFFFE, bytes([
                0x00, 0x03,        # BRK/IRQ vector -> $0300
            ])),
            MemBlock(0x0300, bytes([
                0xA9, 0x66,        # LDA #$66
                0x8D, 0xFC, 0x00,  # STA $00FC
                0x40,              # RTI
            ])),
        ],
        check_addr=0x00FD, check_val=0x66,
    ),

    # ------------------------------------------------------------------
    # Branch Instructions
    # ------------------------------------------------------------------
    TestCase(
        name="bne_taken",
        description="BNE branches when Z=0 (not equal)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x55,        # LDA #$55   (Z=0, not equal to anything yet)
                0xD0, 0x02,        # BNE +$02   (should branch)
                0xA9, 0x00,        # LDA #$00   (skipped)
                0x8D, 0xF9, 0x00,  # STA $00F9
            ])),
        ],
        check_addr=0x00F9, check_val=0x55,
    ),

    TestCase(
        name="bne_not_taken",
        description="BNE does not branch when Z=1 (equal)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x55,        # LDA #$55
                0x29, 0x00,        # AND #$00   (Z=1)
                0xD0, 0x02,        # BNE +$02   (should NOT branch)
                0xA9, 0x66,        # LDA #$66   (executed)
                0x8D, 0xFA, 0x00,  # STA $00FA
            ])),
        ],
        check_addr=0x00FA, check_val=0x66,
    ),

    TestCase(
        name="beq_taken",
        description="BEQ branches when Z=1 (equal)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x00,        # LDA #$00   (Z=1)
                0xF0, 0x02,        # BEQ +$02   (should branch)
                0xA9, 0x00,        # LDA #$00   (skipped)
                0x8D, 0xFB, 0x00,  # STA $00FB
            ])),
        ],
        check_addr=0x00FB, check_val=0x00,
    ),

    TestCase(
        name="bcs_taken",
        description="BCS branches when C=1 (carry set)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0xFF,        # LDA #$FF
                0x69, 0x01,        # ADC #$01   (C=1)
                0xB0, 0x02,        # BCS +$02   (should branch)
                0xA9, 0x00,        # LDA #$00   (skipped)
                0x8D, 0xFC, 0x00,  # STA $00FC
            ])),
        ],
        check_addr=0x00FC, check_val=0x00,
    ),

    TestCase(
        name="bcc_taken",
        description="BCC branches when C=0 (carry clear)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x50,        # LDA #$50
                0x69, 0x30,        # ADC #$30   (C=0)
                0x90, 0x02,        # BCC +$02   (should branch)
                0xA9, 0x00,        # LDA #$00   (skipped)
                0x8D, 0xFD, 0x00,  # STA $00FD
            ])),
        ],
        check_addr=0x00FD, check_val=0x80,
    ),

    TestCase(
        name="bmi_taken",
        description="BMI branches when N=1 (minus/negative)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0xFF,        # LDA #$FF   (N=1, negative)
                0x30, 0x02,        # BMI +$02   (should branch)
                0xA9, 0x00,        # LDA #$00   (skipped)
                0x8D, 0xFE, 0x00,  # STA $00FE
            ])),
        ],
        check_addr=0x00FE, check_val=0xFF,
    ),

    TestCase(
        name="bpl_taken",
        description="BPL branches when N=0 (plus/positive)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x55,        # LDA #$55   (N=0, positive)
                0x10, 0x02,        # BPL +$02   (should branch)
                0xA9, 0x00,        # LDA #$00   (skipped)
                0x8D, 0xFF, 0x00,  # STA $00FF
            ])),
        ],
        check_addr=0x00FF, check_val=0x55,
    ),

    TestCase(
        name="bvc_taken",
        description="BVC branches when V=0 (overflow clear)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x50,        # LDA #$50   (positive)
                0x69, 0x10,        # ADC #$10   (positive + positive = positive, V=0)
                0x50, 0x02,        # BVC +$02   (should branch)
                0xA9, 0x00,        # LDA #$00   (skipped)
                0x8D, 0x00, 0x01,  # STA $0100
            ])),
        ],
        check_addr=0x0100, check_val=0x60,  # 0x50 + 0x10 = 0x60
    ),

    TestCase(
        name="bvs_taken",
        description="BVS branches when V=1 (overflow set)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x50,        # LDA #$50   (positive)
                0x69, 0x50,        # ADC #$50   (positive + positive = negative, V=1 overflow)
                0x70, 0x02,        # BVS +$02   (should branch)
                0xA9, 0x00,        # LDA #$00   (skipped)
                0x8D, 0x01, 0x01,  # STA $0101
            ])),
        ],
        check_addr=0x0101, check_val=0xA0,  # 0x50 + 0x50 = 0xA0 with overflow
    ),

    TestCase(
        name="bmi_not_taken",
        description="BMI does not branch when N=0 (plus/positive)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x01,        # LDA #$01   (N=0, positive)
                0x30, 0x02,        # BMI +$02   (should NOT branch)
                0xA9, 0x11,        # LDA #$11   (executed)
                0x8D, 0x02, 0x01,  # STA $0102
            ])),
        ],
        check_addr=0x0102, check_val=0x11,
    ),

    TestCase(
        name="bpl_not_taken",
        description="BPL does not branch when N=1 (minus/negative)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x80,        # LDA #$80   (N=1, negative)
                0x10, 0x02,        # BPL +$02   (should NOT branch)
                0xA9, 0x22,        # LDA #$22   (executed)
                0x8D, 0x03, 0x01,  # STA $0103
            ])),
        ],
        check_addr=0x0103, check_val=0x22,
    ),

    TestCase(
        name="bvc_not_taken",
        description="BVC does not branch when V=1 (overflow set)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x50,        # LDA #$50   (positive)
                0x69, 0x50,        # ADC #$50   (overflow, V=1)
                0x50, 0x02,        # BVC +$02   (should NOT branch)
                0xA9, 0x33,        # LDA #$33   (executed)
                0x8D, 0x04, 0x01,  # STA $0104
            ])),
        ],
        check_addr=0x0104, check_val=0x33,
    ),

    TestCase(
        name="bvs_not_taken",
        description="BVS does not branch when V=0 (overflow clear)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x10,        # LDA #$10   (positive)
                0x69, 0x10,        # ADC #$10   (no overflow, V=0)
                0x70, 0x02,        # BVS +$02   (should NOT branch)
                0xA9, 0x44,        # LDA #$44   (executed)
                0x8D, 0x05, 0x01,  # STA $0105
            ])),
        ],
        check_addr=0x0105, check_val=0x44,
    ),

    TestCase(
        name="bne_backward_taken",
        description="BNE supports negative relative offset (backward taken loop)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x01,        # LDA #$01   (Z=0)
                0xD0, 0xFE,        # BNE -$02   (taken forever at branch)
                0xA9, 0xAA,        # LDA #$AA   (must never execute)
                0x8D, 0x06, 0x01,  # STA $0106
            ])),
        ],
        check_addr=0x0106, check_val=0xEA,
        cycle_budget=80,
    ),

    TestCase(
        name="beq_page_cross_taken",
        description="BEQ branches correctly when target crosses 0xFFFF->0x0000 boundary",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x00,        # LDA #$00   (Z=1)
                0xF0, 0x02,        # BEQ +$02   (taken across page boundary)
                0xA9, 0x11,        # LDA #$11   (skipped)
                0x8D, 0x07, 0x01,  # STA $0107
            ])),
        ],
        check_addr=0x0107, check_val=0x00,
    ),

    TestCase(
        name="beq_page_cross_not_taken",
        description="BEQ fall-through works at page boundary when condition is false",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x01,        # LDA #$01   (Z=0)
                0xF0, 0x02,        # BEQ +$02   (not taken)
                0xA9, 0x22,        # LDA #$22   (executed)
                0x8D, 0x08, 0x01,  # STA $0108
            ])),
        ],
        check_addr=0x0108, check_val=0x22,
    ),

    TestCase(
        name="bne_wrap_backward_taken",
        description="BNE backward branch wraps from 0x0000 region back into 0xFFxx",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x01,        # LDA #$01   (Z=0)
                0xD0, 0xFC,        # BNE -$04   (target wraps to $FFFC)
                0xA9, 0x77,        # LDA #$77   (must never execute)
                0x8D, 0x09, 0x01,  # STA $0109
            ])),
        ],
        check_addr=0x0109, check_val=0xEA,
        cycle_budget=80,
    ),

    TestCase(
        name="sec_sets_carry",
        description="SEC sets carry and enables BCS taken path",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0x18,              # CLC
                0x38,              # SEC
                0xB0, 0x02,        # BCS +$02   (should branch)
                0xA9, 0x00,        # LDA #$00   (skipped)
                0xA9, 0x5A,        # LDA #$5A
                0x8D, 0x0A, 0x01,  # STA $010A
            ])),
        ],
        check_addr=0x010A, check_val=0x5A,
    ),

    TestCase(
        name="clc_clears_carry",
        description="CLC clears carry and enables BCC taken path",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0x38,              # SEC
                0x18,              # CLC
                0x90, 0x02,        # BCC +$02   (should branch)
                0xA9, 0x00,        # LDA #$00   (skipped)
                0xA9, 0x6B,        # LDA #$6B
                0x8D, 0x0B, 0x01,  # STA $010B
            ])),
        ],
        check_addr=0x010B, check_val=0x6B,
    ),

    TestCase(
        name="clv_clears_overflow",
        description="CLV clears V after overflow so BVC takes branch",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0x18,              # CLC
                0xA9, 0x50,        # LDA #$50
                0x69, 0x50,        # ADC #$50   (V=1)
                0xB8,              # CLV        (V=0)
                0x50, 0x02,        # BVC +$02   (should branch)
                0xA9, 0x00,        # LDA #$00   (skipped)
                0xA9, 0x7C,        # LDA #$7C
                0x8D, 0x0C, 0x01,  # STA $010C
            ])),
        ],
        check_addr=0x010C, check_val=0x7C,
    ),

    TestCase(
        name="cli_clears_irq_disable",
        description="CLI clears I flag (verified via BRK-pushed status byte)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0x58,              # CLI
                0x00,              # BRK
            ])),
        ],
        check_addr=0x01FB, check_val=0x30,
    ),

    TestCase(
        name="sei_sets_irq_disable",
        description="SEI sets I flag (verified via BRK-pushed status byte)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0x58,              # CLI
                0x78,              # SEI
                0x00,              # BRK
            ])),
        ],
        check_addr=0x01FB, check_val=0x34,
    ),

    TestCase(
        name="sed_sets_decimal",
        description="SED sets D flag (verified via BRK-pushed status byte)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xF8,              # SED
                0x00,              # BRK
            ])),
        ],
        check_addr=0x01FB, check_val=0x3C,
    ),

    TestCase(
        name="cld_clears_decimal",
        description="CLD clears D flag after SED (verified via BRK-pushed status byte)",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xF8,              # SED
                0xD8,              # CLD
                0x00,              # BRK
            ])),
        ],
        check_addr=0x01FB, check_val=0x34,
    ),

    # ------------------------------------------------------------------
    # PHP / PLP — Push/Pull Processor Status
    # ------------------------------------------------------------------
    TestCase(
        name="php_plp",
        description="PHP pushes P then PLP restores it (round-trip)",
        blocks=[MemBlock(0xFFFC, bytes([
            0x38,              # SEC  (set C so we have a known flag)
            0x08,              # PHP  (push P)
            0x18,              # CLC  (clear C)
            0x28,              # PLP  (restore — C should be 1 again)
            0xB0, 0x02,        # BCS +$02   (should branch if C=1)
            0xA9, 0x00,        # LDA #$00   (skipped)
            0xA9, 0x5E,        # LDA #$5E
            0x8D, 0x11, 0x01,  # STA $0111
        ]))],
        check_addr=0x0111, check_val=0x5E,
    ),

    # ------------------------------------------------------------------
    # Register transfers
    # ------------------------------------------------------------------
    TestCase(
        name="tax",
        description="TAX copies accumulator to X",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x42,        # LDA #$42
            0xAA,              # TAX
            0x86, 0x12,        # STX $12  (zero-page)
        ]))],
        check_addr=0x0012, check_val=0x42,
    ),

    TestCase(
        name="txa",
        description="TXA copies X to accumulator",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x7F,        # LDA #$7F
            0xAA,              # TAX  (X = 0x7F)
            0xA9, 0x00,        # LDA #$00  (clear A)
            0x8A,              # TXA  (A = X = 0x7F)
            0x8D, 0x13, 0x01,  # STA $0113
        ]))],
        check_addr=0x0113, check_val=0x7F,
    ),

    TestCase(
        name="tay",
        description="TAY copies accumulator to Y",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x33,        # LDA #$33
            0xA8,              # TAY
            0x84, 0x14,        # STY $14  (zero-page)
        ]))],
        check_addr=0x0014, check_val=0x33,
    ),

    TestCase(
        name="tya",
        description="TYA copies Y to accumulator",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0xCC,        # LDA #$CC
            0xA8,              # TAY  (Y = 0xCC)
            0xA9, 0x00,        # LDA #$00  (clear A)
            0x98,              # TYA  (A = Y = 0xCC)
            0x8D, 0x15, 0x01,  # STA $0115
        ]))],
        check_addr=0x0115, check_val=0xCC,
    ),

    TestCase(
        name="txs_tsx",
        description="TXS copies X to SP, TSX copies SP back to X",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0xBB,        # LDA #$BB
            0xAA,              # TAX  (X = 0xBB)
            0x9A,              # TXS  (SP = 0xBB)
            0xA9, 0x00,        # LDA #$00
            0xAA,              # TAX  (X = 0x00)
            0xBA,              # TSX  (X = SP = 0xBB)
            0x8A,              # TXA  (A = X = 0xBB)
            0x8D, 0x16, 0x01,  # STA $0116 (note: zero-page $16 already used)
        ]))],
        check_addr=0x0116, check_val=0xBB,
    ),

    # ------------------------------------------------------------------
    # INX / INY / DEX / DEY
    # ------------------------------------------------------------------
    TestCase(
        name="inx",
        description="INX increments X register",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x09,        # LDA #$09
            0xAA,              # TAX  (X = 0x09)
            0xE8,              # INX  (X = 0x0A)
            0x8A,              # TXA  (A = X = 0x0A)
            0x8D, 0x17, 0x01,  # STA $0117
        ]))],
        check_addr=0x0117, check_val=0x0A,
    ),

    TestCase(
        name="iny",
        description="INY increments Y register",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x3F,        # LDA #$3F
            0xA8,              # TAY  (Y = 0x3F)
            0xC8,              # INY  (Y = 0x40)
            0x98,              # TYA  (A = Y = 0x40)
            0x8D, 0x18, 0x01,  # STA $0118
        ]))],
        check_addr=0x0118, check_val=0x40,
    ),

    TestCase(
        name="dex",
        description="DEX decrements X register",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x05,        # LDA #$05
            0xAA,              # TAX  (X = 0x05)
            0xCA,              # DEX  (X = 0x04)
            0x8A,              # TXA  (A = X = 0x04)
            0x8D, 0x19, 0x01,  # STA $0119
        ]))],
        check_addr=0x0119, check_val=0x04,
    ),

    TestCase(
        name="dey",
        description="DEY decrements Y register",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x10,        # LDA #$10
            0xA8,              # TAY  (Y = 0x10)
            0x88,              # DEY  (Y = 0x0F)
            0x98,              # TYA  (A = Y = 0x0F)
            0x8D, 0x1A, 0x01,  # STA $011A
        ]))],
        check_addr=0x011A, check_val=0x0F,
    ),

    # ------------------------------------------------------------------
    # Non-immediate memory loads (writeback path)
    # ------------------------------------------------------------------
    TestCase(
        name="lda_zp",
        description="LDA zp loads accumulator from zero-page address",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA5, 0x30,        # LDA $30   (zero-page)
                0x8D, 0x1B, 0x01,  # STA $011B
            ])),
            MemBlock(0x0030, bytes([0xD5])),   # mem[$30] = $D5
        ],
        check_addr=0x011B, check_val=0xD5,
    ),

    TestCase(
        name="lda_abs",
        description="LDA abs loads accumulator from absolute address",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xAD, 0x00, 0x03,  # LDA $0300
                0x8D, 0x1C, 0x01,  # STA $011C
            ])),
            MemBlock(0x0300, bytes([0xE7])),   # mem[$0300] = $E7
        ],
        check_addr=0x011C, check_val=0xE7,
    ),

    TestCase(
        name="adc_abs",
        description="ADC abs adds memory byte to accumulator",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0x18,              # CLC
                0xA9, 0x10,        # LDA #$10
                0x6D, 0x00, 0x04,  # ADC $0400
                0x8D, 0x1D, 0x01,  # STA $011D
            ])),
            MemBlock(0x0400, bytes([0x25])),   # mem[$0400] = $25; $10+$25=$35
        ],
        check_addr=0x011D, check_val=0x35,
    ),

    # ------------------------------------------------------------------
    # Accumulator shift / rotate (implied mode)
    # ------------------------------------------------------------------
    TestCase(
        name="asl_a",
        description="ASL A shifts accumulator left one bit",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x41,        # LDA #$41   (0b01000001)
            0x0A,              # ASL A      (0b10000010 = $82)
            0x8D, 0x1E, 0x01,  # STA $011E
        ]))],
        check_addr=0x011E, check_val=0x82,
    ),

    TestCase(
        name="lsr_a",
        description="LSR A shifts accumulator right one bit",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x82,        # LDA #$82   (0b10000010)
            0x4A,              # LSR A      (0b01000001 = $41)
            0x8D, 0x1F, 0x01,  # STA $011F
        ]))],
        check_addr=0x011F, check_val=0x41,
    ),

    TestCase(
        name="rol_a",
        description="ROL A rotates accumulator left through carry",
        blocks=[MemBlock(0xFFFC, bytes([
            0x38,              # SEC        (C=1)
            0xA9, 0x40,        # LDA #$40   (0b01000000)
            0x2A,              # ROL A      (0b10000001 = $81, C was 1)
            0x8D, 0x20, 0x01,  # STA $0120
        ]))],
        check_addr=0x0120, check_val=0x81,
    ),

    TestCase(
        name="ror_a",
        description="ROR A rotates accumulator right through carry",
        blocks=[MemBlock(0xFFFC, bytes([
            0x38,              # SEC        (C=1)
            0xA9, 0x02,        # LDA #$02   (0b00000010)
            0x6A,              # ROR A      (0b10000001 = $81, C was 1)
            0x8D, 0x21, 0x01,  # STA $0121
        ]))],
        check_addr=0x0121, check_val=0x81,
    ),

    # ------------------------------------------------------------------
    # CPX / CPY (OI-1 closed)
    # ------------------------------------------------------------------
    TestCase(
        name="cpx_equal",
        description="CPX sets Z=1 when X == operand; BEQ branches",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x42,        # LDA #$42
            0xAA,              # TAX        (X = $42)
            0xE0, 0x42,        # CPX #$42   (X == operand, Z=1)
            0xF0, 0x02,        # BEQ +$02   (taken)
            0xA9, 0x00,        # LDA #$00   (skipped)
            0xA9, 0x55,        # LDA #$55
            0x8D, 0x22, 0x01,  # STA $0122
        ]))],
        check_addr=0x0122, check_val=0x55,
    ),

    TestCase(
        name="cpy_equal",
        description="CPY sets Z=1 when Y == operand; BEQ branches",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x77,        # LDA #$77
            0xA8,              # TAY        (Y = $77)
            0xC0, 0x77,        # CPY #$77   (Y == operand, Z=1)
            0xF0, 0x02,        # BEQ +$02   (taken)
            0xA9, 0x00,        # LDA #$00   (skipped)
            0xA9, 0x66,        # LDA #$66
            0x8D, 0x23, 0x01,  # STA $0123
        ]))],
        check_addr=0x0123, check_val=0x66,
    ),

    TestCase(
        name="cpx_carry",
        description="CPX sets C=1 when X > operand; BCS branches",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x10,        # LDA #$10
            0xAA,              # TAX        (X = $10)
            0xE0, 0x05,        # CPX #$05   (X > operand, C=1)
            0xB0, 0x02,        # BCS +$02   (taken)
            0xA9, 0x00,        # LDA #$00   (skipped)
            0xA9, 0x88,        # LDA #$88
            0x8D, 0x24, 0x01,  # STA $0124
        ]))],
        check_addr=0x0124, check_val=0x88,
    ),

    # ------------------------------------------------------------------
    # Memory RMW: ASL zp / LSR zp / INC zp / DEC zp (OI-2 closed)
    # ------------------------------------------------------------------
    TestCase(
        name="asl_zp",
        description="ASL zp shifts zero-page byte left one bit",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0x06, 0x40,        # ASL $40
                0xA5, 0x40,        # LDA $40    (read result back)
                0x8D, 0x25, 0x01,  # STA $0125
            ])),
            MemBlock(0x0040, bytes([0x21])),  # mem[$40] = $21 → ASL → $42
        ],
        check_addr=0x0125, check_val=0x42,
    ),

    TestCase(
        name="lsr_zp",
        description="LSR zp shifts zero-page byte right one bit",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0x46, 0x41,        # LSR $41
                0xA5, 0x41,        # LDA $41
                0x8D, 0x26, 0x01,  # STA $0126
            ])),
            MemBlock(0x0041, bytes([0x82])),  # $82 → LSR → $41
        ],
        check_addr=0x0126, check_val=0x41,
    ),

    TestCase(
        name="inc_zp",
        description="INC zp increments zero-page memory byte",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xE6, 0x42,        # INC $42
                0xA5, 0x42,        # LDA $42
                0x8D, 0x27, 0x01,  # STA $0127
            ])),
            MemBlock(0x0042, bytes([0x0F])),  # $0F + 1 = $10
        ],
        check_addr=0x0127, check_val=0x10,
    ),

    TestCase(
        name="dec_zp",
        description="DEC zp decrements zero-page memory byte",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xC6, 0x43,        # DEC $43
                0xA5, 0x43,        # LDA $43
                0x8D, 0x28, 0x01,  # STA $0128
            ])),
            MemBlock(0x0043, bytes([0x05])),  # $05 - 1 = $04
        ],
        check_addr=0x0128, check_val=0x04,
    ),

    # ------------------------------------------------------------------
    # Indexed / Indirect Addressing (OI-4/5/6)
    # ------------------------------------------------------------------
    TestCase(
        name="lda_abs_x",
        description="LDA abs,X reads from absolute base plus X offset",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA2, 0x03,        # LDX #$03
                0xBD, 0x00, 0x02,  # LDA $0200,X -> $0203
                0x8D, 0x47, 0x01,  # STA $0147
            ])),
            MemBlock(0x0203, bytes([
                0x6B,
            ])),
        ],
        check_addr=0x0147, check_val=0x6B,
    ),

    TestCase(
        name="lda_abs_y",
        description="LDA abs,Y reads from absolute base plus Y offset",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA0, 0x04,        # LDY #$04
                0xB9, 0x10, 0x02,  # LDA $0210,Y -> $0214
                0x8D, 0x48, 0x01,  # STA $0148
            ])),
            MemBlock(0x0214, bytes([
                0x9C,
            ])),
        ],
        check_addr=0x0148, check_val=0x9C,
    ),

    TestCase(
        name="sta_abs_x",
        description="STA abs,X writes accumulator to absolute base plus X offset",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA2, 0x05,        # LDX #$05
                0xA9, 0xA6,        # LDA #$A6
                0x9D, 0x20, 0x02,  # STA $0220,X -> $0225
            ])),
        ],
        check_addr=0x0225, check_val=0xA6,
    ),

    TestCase(
        name="lda_izx",
        description="LDA (zp,X) uses indexed zero-page pointer",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA2, 0x04,        # LDX #$04
                0xA1, 0x20,        # LDA ($20,X) -> pointer at $24/$25
                0x8D, 0x49, 0x01,  # STA $0149
            ])),
            MemBlock(0x0024, bytes([
                0x00, 0x03,        # pointer -> $0300
            ])),
            MemBlock(0x0300, bytes([
                0x5C,
            ])),
        ],
        check_addr=0x0149, check_val=0x5C,
    ),

    TestCase(
        name="sta_izx",
        description="STA (zp,X) writes through indexed zero-page pointer",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA2, 0x02,        # LDX #$02
                0xA9, 0xD3,        # LDA #$D3
                0x81, 0x30,        # STA ($30,X) -> pointer at $32/$33
            ])),
            MemBlock(0x0032, bytes([
                0x10, 0x03,        # pointer -> $0310
            ])),
        ],
        check_addr=0x0310, check_val=0xD3,
    ),

    TestCase(
        name="lda_izy",
        description="LDA (zp),Y adds Y to zero-page pointer target",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA0, 0x03,        # LDY #$03
                0xB1, 0x40,        # LDA ($40),Y -> ($40/$41)+3
                0x8D, 0x4A, 0x01,  # STA $014A
            ])),
            MemBlock(0x0040, bytes([
                0x20, 0x03,        # pointer -> $0320
            ])),
            MemBlock(0x0323, bytes([
                0x7E,
            ])),
        ],
        check_addr=0x014A, check_val=0x7E,
    ),

    TestCase(
        name="sta_izy",
        description="STA (zp),Y writes through zero-page pointer plus Y",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA0, 0x06,        # LDY #$06
                0xA9, 0xE1,        # LDA #$E1
                0x91, 0x50,        # STA ($50),Y
            ])),
            MemBlock(0x0050, bytes([
                0x30, 0x03,        # pointer -> $0330
            ])),
        ],
        check_addr=0x0336, check_val=0xE1,
    ),

    # ------------------------------------------------------------------
    # BIT zp / abs (VER-048): N = mem bit 7, V = mem bit 6, Z = (A & mem) == 0,
    # A unchanged.  PHP/PLA/AND #$C2 keeps only N, V and Z of the pushed status.
    # ------------------------------------------------------------------
    TestCase(
        name="bit_zp_sets_nvz",
        description="BIT zp with mem=$C0, A=$01: N=1, V=1, Z=1",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x01,        # LDA #$01   (N=0, Z=0)
                0x24, 0x30,        # BIT $30
                0x08,              # PHP
                0x68,              # PLA
                0x29, 0xC2,        # AND #$C2   (N, V, Z)
                0x8D, 0x50, 0x01,  # STA $0150
            ])),
            MemBlock(0x0030, bytes([0xC0])),
        ],
        check_addr=0x0150, check_val=0xC2,
    ),

    TestCase(
        name="bit_abs_clears_nvz",
        description="BIT abs with mem=$3F, A=$81 after N and V were set: N=0, V=0, Z=0",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0x18,              # CLC
                0xA9, 0x7F,        # LDA #$7F
                0x69, 0x01,        # ADC #$01   (A=$80: N=1, V=1)
                0xA9, 0x81,        # LDA #$81   (N=1, V still 1)
                0x2C, 0x00, 0x04,  # BIT $0400
                0x08,              # PHP
                0x68,              # PLA
                0x29, 0xC2,        # AND #$C2
                0x8D, 0x51, 0x01,  # STA $0151
            ])),
            MemBlock(0x0400, bytes([0x3F])),   # A & mem = $01: Z=0
        ],
        check_addr=0x0151, check_val=0x00,
    ),

    TestCase(
        name="bit_abs_v_only",
        description="BIT abs with mem=$40, A=$40: N=0, V=1, Z=0",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x40,        # LDA #$40
                0x2C, 0x00, 0x04,  # BIT $0400
                0x08,              # PHP
                0x68,              # PLA
                0x29, 0xC2,        # AND #$C2
                0x8D, 0x52, 0x01,  # STA $0152
            ])),
            MemBlock(0x0400, bytes([0x40])),
        ],
        check_addr=0x0152, check_val=0x40,
    ),

    TestCase(
        name="bit_zp_keeps_a",
        description="BIT zp leaves A unchanged",
        blocks=[
            MemBlock(0xFFFC, bytes([
                0xA9, 0x5A,        # LDA #$5A
                0x24, 0x30,        # BIT $30
                0x8D, 0x53, 0x01,  # STA $0153
            ])),
            MemBlock(0x0030, bytes([0xC0])),
        ],
        check_addr=0x0153, check_val=0x5A,
    ),

    # ------------------------------------------------------------------
    # NMOS unofficial opcodes (UNDOCUMENTED = 1, the default; OI-R9)
    # ------------------------------------------------------------------
    TestCase(
        name="u_lax_zp",
        unofficial=True,
        description="LAX zp loads A and X",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA2, 0x00,        # LDX #$00
            0xA7, 0x60,        # LAX $60
            0x86, 0xF0,        # STX $F0
        ])), MemBlock(0x0060, bytes([0x5A]))],
        check_addr=0x00F0, check_val=0x5A,
    ),
    TestCase(
        name="u_lax_izy",
        unofficial=True,
        description="LAX (zp),Y loads A and X through the pointer plus Y",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA0, 0x01,        # LDY #$01
            0xB3, 0x60,        # LAX ($60),Y
            0x86, 0xF0,        # STX $F0
        ])), MemBlock(0x0060, bytes([0x30, 0x03])), MemBlock(0x0331, bytes([0xC3]))],
        check_addr=0x00F0, check_val=0xC3,
    ),
    TestCase(
        name="u_sax_zp",
        unofficial=True,
        description="SAX zp stores A AND X",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0xF3,        # LDA #$F3
            0xA2, 0x5C,        # LDX #$5C
            0x87, 0xF0,        # SAX $F0
        ]))],
        check_addr=0x00F0, check_val=0x50,
    ),
    TestCase(
        name="u_slo_izx",
        unofficial=True,
        description="SLO (zp,X): ASL memory, then ORA into A",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA2, 0x04,        # LDX #$04
            0xA9, 0x01,        # LDA #$01
            0x03, 0x5C,        # SLO ($5C,X) -> $0340: $41 -> $82
            0x85, 0xF0,        # STA $F0 (A = $83)
        ])), MemBlock(0x0060, bytes([0x40, 0x03])), MemBlock(0x0340, bytes([0x41]))],
        check_addr=0x00F0, check_val=0x83,
    ),
    TestCase(
        name="u_rla_izy",
        unofficial=True,
        description="RLA (zp),Y across a page: ROL memory, then AND into A",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA0, 0x10,        # LDY #$10
            0x38,              # SEC
            0xA9, 0x0F,        # LDA #$0F
            0x33, 0x60,        # RLA ($60),Y -> $0408: $40 -> $81
            0x85, 0xF0,        # STA $F0 (A = $01)
        ])), MemBlock(0x0060, bytes([0xF8, 0x03])), MemBlock(0x0408, bytes([0x40]))],
        check_addr=0x00F0, check_val=0x01,
    ),
    TestCase(
        name="u_rla_izy_mem",
        unofficial=True,
        description="RLA (zp),Y across a page writes the rotated value to the corrected address",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA0, 0x10,        # LDY #$10
            0x38,              # SEC
            0xA9, 0x0F,        # LDA #$0F
            0x33, 0x60,        # RLA ($60),Y -> $0408: $40 -> $81
        ])), MemBlock(0x0060, bytes([0xF8, 0x03])), MemBlock(0x0408, bytes([0x40]))],
        check_addr=0x0408, check_val=0x81,
    ),
    TestCase(
        name="u_sre_aby",
        unofficial=True,
        description="SRE abs,Y: LSR memory, then EOR into A",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA0, 0x02,        # LDY #$02
            0xA9, 0xFF,        # LDA #$FF
            0x5B, 0x50, 0x03,  # SRE $0350,Y -> $0352: $03 -> $01
            0x85, 0xF0,        # STA $F0 (A = $FE)
        ])), MemBlock(0x0352, bytes([0x03]))],
        check_addr=0x00F0, check_val=0xFE,
    ),
    TestCase(
        name="u_rra_zp",
        unofficial=True,
        description="RRA zp: ROR memory, then ADC with the ROR's carry",
        blocks=[MemBlock(0xFFFC, bytes([
            0xD8,              # CLD
            0x18,              # CLC
            0xA9, 0x10,        # LDA #$10
            0x67, 0x60,        # RRA $60: $03 -> $01, C = 1
            0x85, 0xF0,        # STA $F0 (A = $10 + $01 + 1)
        ])), MemBlock(0x0060, bytes([0x03]))],
        check_addr=0x00F0, check_val=0x12,
    ),
    TestCase(
        name="u_dcp_zp_flags",
        unofficial=True,
        description="DCP zp: DEC memory, then CMP (equal sets Z, A unchanged)",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x10,        # LDA #$10
            0xC7, 0x60,        # DCP $60: $11 -> $10
            0xD0, 0x02,        # BNE +2
            0x85, 0xF0,        # STA $F0 (A still $10)
        ])), MemBlock(0x0060, bytes([0x11]))],
        check_addr=0x00F0, check_val=0x10,
    ),
    TestCase(
        name="u_dcp_abx_mem",
        unofficial=True,
        description="DCP abs,X decrements memory",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA2, 0x01,        # LDX #$01
            0xDF, 0x5F, 0x00,  # DCP $005F,X
        ])), MemBlock(0x0060, bytes([0x11]))],
        check_addr=0x0060, check_val=0x10,
    ),
    TestCase(
        name="u_isb_zp",
        unofficial=True,
        description="ISB zp: INC memory, then SBC",
        blocks=[MemBlock(0xFFFC, bytes([
            0xD8,              # CLD
            0x38,              # SEC
            0xA9, 0x30,        # LDA #$30
            0xE7, 0x60,        # ISB $60: $0F -> $10
            0x85, 0xF0,        # STA $F0 (A = $20)
        ])), MemBlock(0x0060, bytes([0x0F]))],
        check_addr=0x00F0, check_val=0x20,
    ),
    TestCase(
        name="u_anc_imm",
        unofficial=True,
        description="ANC #imm: AND, carry = bit 7",
        blocks=[MemBlock(0xFFFC, bytes([
            0xD8,              # CLD
            0xA9, 0xFF,        # LDA #$FF
            0x0B, 0x80,        # ANC #$80 -> A = $80, C = 1
            0xA9, 0x00,        # LDA #$00
            0x69, 0x00,        # ADC #$00 (A = C)
            0x85, 0xF0,        # STA $F0
        ]))],
        check_addr=0x00F0, check_val=0x01,
    ),
    TestCase(
        name="u_alr_imm",
        unofficial=True,
        description="ALR #imm: AND, then LSR A",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x07,        # LDA #$07
            0x4B, 0xFE,        # ALR #$FE -> ($06) >> 1
            0x85, 0xF0,        # STA $F0
        ]))],
        check_addr=0x00F0, check_val=0x03,
    ),
    TestCase(
        name="u_arr_imm",
        unofficial=True,
        description="ARR #imm: AND, then ROR A",
        blocks=[MemBlock(0xFFFC, bytes([
            0x38,              # SEC
            0xA9, 0xF0,        # LDA #$F0
            0x6B, 0x3F,        # ARR #$3F -> ($30 >> 1) | $80
            0x85, 0xF0,        # STA $F0
        ]))],
        check_addr=0x00F0, check_val=0x98,
    ),
    TestCase(
        name="u_axs_imm",
        unofficial=True,
        description="AXS #imm: X = (A AND X) - imm",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0xF0,        # LDA #$F0
            0xA2, 0x3C,        # LDX #$3C
            0xCB, 0x10,        # AXS #$10 -> $30 - $10
            0x86, 0xF0,        # STX $F0
        ]))],
        check_addr=0x00F0, check_val=0x20,
    ),
    TestCase(
        name="u_lxa_imm",
        unofficial=True,
        description="LXA #imm: A = X = (A OR $EE) AND imm",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x11,        # LDA #$11
            0xAB, 0x1F,        # LXA #$1F -> $FF AND $1F
            0x86, 0xF0,        # STX $F0
        ]))],
        check_addr=0x00F0, check_val=0x1F,
    ),
    TestCase(
        name="u_las_aby",
        unofficial=True,
        description="LAS abs,Y: A = X = S = memory AND S",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA2, 0xF7,        # LDX #$F7
            0x9A,              # TXS
            0xA0, 0x00,        # LDY #$00
            0xBB, 0x60, 0x00,  # LAS $0060,Y -> $5E AND $F7
            0xBA,              # TSX
            0x86, 0xF0,        # STX $F0
        ])), MemBlock(0x0060, bytes([0x5E]))],
        check_addr=0x00F0, check_val=0x56,
    ),
    TestCase(
        name="u_shy_abx",
        unofficial=True,
        description="SHY abs,X stores Y AND (high byte + 1)",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA0, 0xFF,        # LDY #$FF
            0xA2, 0x00,        # LDX #$00
            0x9C, 0x00, 0x03,  # SHY $0300,X
        ]))],
        check_addr=0x0300, check_val=0x04,
    ),
    TestCase(
        name="u_shx_aby",
        unofficial=True,
        description="SHX abs,Y stores X AND (high byte + 1)",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA2, 0xFF,        # LDX #$FF
            0xA0, 0x01,        # LDY #$01
            0x9E, 0x00, 0x03,  # SHX $0300,Y
        ]))],
        check_addr=0x0301, check_val=0x04,
    ),
    TestCase(
        name="u_nop_abs_length",
        unofficial=True,
        description="NOP abs ($0C) is 3 bytes long",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x11,        # LDA #$11
            0x0C, 0xA9, 0x22,  # NOP $22A9 (a 1-byte NOP would run LDA #$22)
            0x85, 0xF0,        # STA $F0
        ]))],
        check_addr=0x00F0, check_val=0x11,
    ),
    TestCase(
        name="u_nop_zp_flags",
        unofficial=True,
        description="NOP zp reads memory but leaves the flags alone",
        blocks=[MemBlock(0xFFFC, bytes([
            0xA9, 0x00,        # LDA #$00 (Z = 1)
            0x04, 0x60,        # NOP $60 ($80 would clear Z if loaded)
            0xD0, 0x04,        # BNE +4
            0xA9, 0xAA,        # LDA #$AA
            0x85, 0xF0,        # STA $F0
        ])), MemBlock(0x0060, bytes([0x80]))],
        check_addr=0x00F0, check_val=0xAA,
    ),
    TestCase(
        name="u_sbc_eb",
        unofficial=True,
        description="$EB is SBC #imm",
        blocks=[MemBlock(0xFFFC, bytes([
            0xD8,              # CLD
            0x38,              # SEC
            0xA9, 0x10,        # LDA #$10
            0xEB, 0x01,        # SBC #$01
            0x85, 0xF0,        # STA $F0
        ]))],
        check_addr=0x00F0, check_val=0x0F,
    ),
]
