// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// gte_regs.S - Gate 4: COP2 register transfers and the GTE register file
//
// With SR.CU2 set, MFC2/CFC2 (delayed like loads), MTC2/CTC2, LWC2 and SWC2 reach the
// GTE's 32 data and 32 control registers, which follow psx-spx and DuckStation:
// 16-bit registers are stored sign- or zero-extended (H reads back sign-extended, as on
// the hardware); SXYP pushes the SXY FIFO and reads SXY2; IRGB sets IR1-3 and reads,
// like ORGB, IR1-3 / 0x80 saturated to 5 bits; LZCR counts LZCS's leading sign bits;
// ORGB and LZCR ignore writes; FLAG keeps bits 30:12 and reads bit 31 as the OR of
// bits 30:23 and 18:13. LWC2 and SWC2 go through the same rules.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

.macro DATA_RW reg, wvalue, rvalue, id
    li    $t0, \wvalue
    mtc2  $t0, $\reg
    mfc2  $t1, $\reg
    nop
    CHECK $t1, \rvalue, \id
.endm

.macro LZC value, count, id
    li    $t0, \value
    mtc2  $t0, $30
    mfc2  $t1, $31
    nop
    CHECK $t1, \count, \id
.endm

.macro CTRL_RW reg, wvalue, rvalue, id
    li    $t0, \wvalue
    ctc2  $t0, $\reg
    cfc2  $t1, $\reg
    nop
    CHECK $t1, \rvalue, \id
.endm

_start:
    j     main
    nop

    .org  0x180
    EXC_HANDLER

main:
    EXC_INIT
    li    $t0, 0x40400000            // CU2, BEV
    mtc0  $t0, $12
    nop
    nop

    // Data registers kept as written (2x16 or 32 bits)
    DATA_RW  0, 0x87654321, 0x87654321, 1      // VXY0
    DATA_RW  2, 0x12348765, 0x12348765, 2      // VXY1
    DATA_RW  4, 0xFEDCBA98, 0xFEDCBA98, 3      // VXY2
    DATA_RW  6, 0x11223344, 0x11223344, 4      // RGBC
    DATA_RW 20, 0xA1B2C3D4, 0xA1B2C3D4, 5      // RGB0
    DATA_RW 23, 0x0F0F0F0F, 0x0F0F0F0F, 6      // RES1
    DATA_RW 24, 0x80000001, 0x80000001, 7      // MAC0
    DATA_RW 27, 0x7FFFFFFF, 0x7FFFFFFF, 8      // MAC3

    // Sign-extended (VZ0-2, IR0-3) and zero-extended (OTZ, SZ0-3) halves
    DATA_RW  1, 0x12348765, 0xFFFF8765, 10     // VZ0
    DATA_RW  5, 0xFFFF7FFF, 0x00007FFF, 11     // VZ2
    DATA_RW  8, 0x00018000, 0xFFFF8000, 12     // IR0
    DATA_RW 11, 0x0000FFFF, 0xFFFFFFFF, 13     // IR3
    DATA_RW  7, 0xFFFF8001, 0x00008001, 14     // OTZ
    DATA_RW 19, 0x1234FFFF, 0x0000FFFF, 15     // SZ3

    // SXYP pushes the SXY FIFO and reads SXY2
    li    $t0, 0x00010001
    mtc2  $t0, $12
    li    $t0, 0x00020002
    mtc2  $t0, $13
    li    $t0, 0x00030003
    mtc2  $t0, $14
    li    $t0, 0x00040004
    mtc2  $t0, $15
    mfc2  $t1, $12
    mfc2  $t2, $13
    mfc2  $t3, $14
    mfc2  $t4, $15
    nop
    CHECK $t1, 0x00020002, 20
    CHECK $t2, 0x00030003, 21
    CHECK $t3, 0x00040004, 22
    CHECK $t4, 0x00040004, 23

    // IRGB sets IR1-3; IRGB and ORGB read IR1-3 / 0x80, saturated to 0-31
    li    $t0, 0xFFFF7C1F            // red 31, green 0, blue 31
    mtc2  $t0, $28
    mfc2  $t1, $9
    mfc2  $t2, $10
    mfc2  $t3, $11
    mfc2  $t4, $28
    mfc2  $t5, $29
    nop
    CHECK $t1, 0x00000F80, 30
    CHECK $t2, 0x00000000, 31
    CHECK $t3, 0x00000F80, 32
    CHECK $t4, 0x00007C1F, 33
    CHECK $t5, 0x00007C1F, 34
    li    $t0, 0x00001000            // IR1 above 31 * 0x80: saturates
    mtc2  $t0, $9
    li    $t0, 0x00008000            // IR2 negative: 0
    mtc2  $t0, $10
    li    $t0, 0x0000017F            // IR3 0x17F / 0x80 = 2
    mtc2  $t0, $11
    li    $t0, 0x12345678
    mtc2  $t0, $29                   // ORGB ignores writes
    mfc2  $t1, $29
    nop
    CHECK $t1, 0x0000081F, 35

    // LZCR counts LZCS's leading sign bits and ignores writes
    LZC   0x00000000, 32, 40
    LZC   0xFFFFFFFF, 32, 41
    LZC   0x00010000, 15, 42
    LZC   0x80000000,  1, 43
    LZC   0xFFF00000, 12, 44
    LZC   0x7FFFFFFF,  1, 45
    li    $t0, 7
    mtc2  $t0, $31                   // ignored
    mfc2  $t1, $31
    mfc2  $t2, $30
    nop
    CHECK $t1, 1, 46
    CHECK $t2, 0x7FFFFFFF, 47

    // Control registers: 32-bit, sign-extended halves, FLAG
    CTRL_RW  0, 0x11112222, 0x11112222, 50     // RT11RT12
    CTRL_RW  5, 0x80000000, 0x80000000, 51     // TRX
    CTRL_RW 13, 0xDEADBEEF, 0xDEADBEEF, 52     // RBK
    CTRL_RW 24, 0x00012345, 0x00012345, 53     // OFX
    CTRL_RW 28, 0xCAFEF00D, 0xCAFEF00D, 54     // DQB
    CTRL_RW  4, 0x00008000, 0xFFFF8000, 55     // RT33
    CTRL_RW 12, 0x12347FFF, 0x00007FFF, 56     // L33
    CTRL_RW 20, 0x0000FFFF, 0xFFFFFFFF, 57     // LB3
    CTRL_RW 26, 0x0000F000, 0xFFFFF000, 58     // H: reads back sign-extended
    CTRL_RW 27, 0x00018001, 0xFFFF8001, 59     // DQA
    CTRL_RW 29, 0x00000123, 0x00000123, 60     // ZSF3
    CTRL_RW 30, 0xFFFF8765, 0xFFFF8765, 61     // ZSF4
    CTRL_RW 31, 0xFFFFFFFF, 0xFFFFF000, 62     // FLAG: bits 30:12, error bit 31
    CTRL_RW 31, 0x00001000, 0x00001000, 63     // bit 12: not an error bit
    CTRL_RW 31, 0x00040000, 0x80040000, 64     // bit 18: error
    CTRL_RW 31, 0x00400000, 0x00400000, 65     // bit 22: not an error bit
    CTRL_RW 31, 0x00800000, 0x80800000, 66     // bit 23: error

    // MFC2 and CFC2 have a delay slot
    li    $t0, 0x5555
    mfc2  $t0, $6
    addu  $t1, $t0, $zero
    addu  $t2, $t0, $zero
    CHECK $t1, 0x5555, 70
    CHECK $t2, 0x11223344, 71
    li    $t0, 0x6666
    cfc2  $t0, $0
    addu  $t1, $t0, $zero
    CHECK $t1, 0x6666, 72

    // LWC2 and SWC2 go through the same rules
    li    $s0, DATA1
    li    $t0, 0x0001ABCD
    sw    $t0, 0($s0)
    lwc2  $9, 0($s0)                 // IR1: sign-extended
    mfc2  $t1, $9
    nop
    CHECK $t1, 0xFFFFABCD, 80
    lwc2  $15, 0($s0)                // SXYP: pushes
    swc2  $15, 4($s0)                // reads SXY2
    swc2  $13, 8($s0)                // the old SXY2, now SXY1
    swc2  $28, 12($s0)               // IRGB reads ORGB
    lw    $t1, 4($s0)
    lw    $t2, 8($s0)
    lw    $t3, 12($s0)
    nop
    CHECK $t1, 0x0001ABCD, 81
    CHECK $t2, 0x00040004, 82
    CHECK $t3, 0x00000800, 83        // IR1 and IR2 negative: 0; IR3 0x17F: 2

    // Misaligned LWC2/SWC2 and LWC2 with CU2 clear
lwc2_bad:
    lwc2  $9, 2($s0)
    CHECK_LOG EXC_CAUSE, 0x00000010, 90
    CHECK_LOG EXC_BADV, DATA1 + 2, 91
swc2_bad:
    swc2  $9, 1($s0)
    CHECK_LOG EXC_CAUSE, 0x00000014, 92
    li    $t0, 0x00400000
    mtc0  $t0, $12                   // CU2 clear
    nop
    nop
lwc2_cpu:
    lwc2  $9, 0($s0)
    CHECK_LOG EXC_CAUSE, 0x2000002C, 93
    CHECK_LOG_ADDR EXC_EPC, lwc2_cpu, 94
    CHECK_LOG EXC_COUNT, 3, 95

    END_TEST
