// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// gte_colour.S - Gate 4: GTE colour and lighting commands (NCS, NCT, NCCS, NCCT, NCDS,
// NCDT, CC, CDP, DCPL, DPCS, DPCT, INTPL, GPF, GPL)
//
// Cases whose results can be worked out by hand, all with sf = 1 unless noted. The
// light matrix halves (diagonal 0x800) and the colour matrix is the identity, so a
// command that used one in place of the other gives other colours. RGBC is
// 0x2A804020 (CODE 0x2A, R 0x20, G 0x40, B 0x80) except where a case sets it. The
// colour FIFO starts at 0x11111111/0x22222222/0x33333333 and every case reads MAC1-3,
// the FIFO and FLAG back; the trace comparison checks IR1-3 too. The cases cover the
// lm=0 saturation of the depth cue's first half (DPCS with lm set), DPCT reading the
// FIFO's RGB0 afresh for each pass, colour saturation at both ends, GPF without the
// shift (IR and colour saturation), a colour from a MAC of -1 (MAC >> 4, not MAC / 16)
// and a MAC1 overflow in the depth cue.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_gte_test.inc"

// MAC1-3, IR1-3 or RGB0-2 against three values; checks \id .. \id+2
.macro GETMAC v1, v2, v3, id
    GETD  25, \v1, \id
    GETD  26, \v2, (\id + 1)
    GETD  27, \v3, (\id + 2)
.endm

.macro GETIR v1, v2, v3, id
    GETD  9, \v1, \id
    GETD  10, \v2, (\id + 1)
    GETD  11, \v3, (\id + 2)
.endm

.macro GETRGB v0, v1, v2, id
    GETD  20, \v0, \id
    GETD  21, \v1, (\id + 1)
    GETD  22, \v2, (\id + 2)
.endm

.macro SETRGB v0, v1, v2
    SETD  20, \v0
    SETD  21, \v1
    SETD  22, \v2
.endm

.macro SETBK r, g, b
    SETC  13, \r
    SETC  14, \g
    SETC  15, \b
.endm

.macro SETFC r, g, b
    SETC  21, \r
    SETC  22, \g
    SETC  23, \b
.endm

.macro SETIR v1, v2, v3
    SETD  9, \v1
    SETD  10, \v2
    SETD  11, \v3
.endm

_start:
    li    $t0, 0x40400000            // CU2, BEV
    mtc0  $t0, $12
    nop
    nop

    // LLM: diagonal 0x800 (0.5); LCM: identity
    SETC  8, 0x00000800              // L11, L12
    SETC  9, 0                       // L13, L21
    SETC  10, 0x00000800             // L22, L23
    SETC  11, 0                      // L31, L32
    SETC  12, 0x00000800             // L33
    SETC  16, 0x00001000             // LR1, LR2
    SETC  17, 0                      // LR3, LG1
    SETC  18, 0x00001000             // LG2, LG3
    SETC  19, 0                      // LB1, LB2
    SETC  20, 0x00001000             // LB3
    SETD  6, 0x2A804020              // RGBC

    // NCS, lm = 1: V0 = (0x1000, 0x800, -0x400) -> light (0x800, 0x400, -0x200), IR3
    // clamps to 0 (FLAG 22) -> colour (0x800, 0x400, 0) -> push (0x80, 0x40, 0x00)
    SETBK 0, 0, 0
    SETRGB 0x11111111, 0x22222222, 0x33333333
    SETD  0, 0x08001000
    SETD  1, 0xFFFFFC00
    GTECMD (SF | LM | 0x1E)
    GETMAC 0x800, 0x400, 0, 1
    GETIR 0x800, 0x400, 0, 4
    GETRGB 0x22222222, 0x33333333, 0x2A004080, 7
    GETC  31, 0x00400000, 10

    // NCT, BK = (0x10, 0x20, 0x30):
    //   V0 (0x200, 0x400, 0x600)  -> light (0x100, 0x200, 0x300) -> (0x110, 0x220, 0x330)
    //                                -> push (0x11, 0x22, 0x33)
    //   V1 (-0x200, 0, 0xFE0)     -> light (-0x100, 0, 0x7F0) -> (-0xF0, 0x20, 0x820)
    //                                -> push (0x00 clamped, FLAG 21; 0x02, 0x82)
    //   V2 (0x2000, 0x20, 0)      -> light (0x1000, 0x10, 0) -> (0x1010, 0x30, 0x30)
    //                                -> push (0xFF clamped, FLAG 21; 0x03, 0x03)
    SETBK 0x10, 0x20, 0x30
    SETD  0, 0x04000200
    SETD  1, 0x600
    SETD  2, 0x0000FE00
    SETD  3, 0xFE0
    SETD  4, 0x00202000
    SETD  5, 0
    GTECMD (SF | 0x20)
    GETMAC 0x1010, 0x30, 0x30, 11
    GETRGB 0x2A332211, 0x2A820200, 0x2A0303FF, 14
    GETC  31, 0x00200000, 17

    // NCCS, lm = 1: V0 = (0x1000, 0x800, 0x400) -> (0x800, 0x400, 0x200) -> R*IR1,
    // G*IR2, B*IR3 = 0x10000 each, << 4 >> 12 = 0x100 -> push 0x10 each
    SETBK 0, 0, 0
    SETD  0, 0x08001000
    SETD  1, 0x400
    GTECMD (SF | LM | 0x1B)
    GETMAC 0x100, 0x100, 0x100, 21
    GETRGB 0x2A820200, 0x2A0303FF, 0x2A101010, 24
    GETC  31, 0, 27

    // NCCT: V0 as NCCS -> 0x10 each; V1 = (0x800, 0x800, 0x800) -> 0x400 each ->
    // (0x80, 0x100, 0x200) -> push (0x08, 0x10, 0x20); V2 = 0 -> push 0
    SETD  2, 0x08000800
    SETD  3, 0x800
    SETD  4, 0
    SETD  5, 0
    GTECMD (SF | 0x3F)
    GETMAC 0, 0, 0, 31
    GETRGB 0x2A101010, 0x2A201008, 0x2A000000, 34
    GETC  31, 0, 37

    // CC: IR = (0x1000, 0x800, 0x400), BK = (-0x100, 0, 0x100) -> (0xF00, 0x800, 0x500)
    // -> R*IR1 << 4 >> 12 = 0x1E0, 0x200, 0x280 -> push (0x1E, 0x20, 0x28)
    SETBK 0xFFFFFF00, 0, 0x100
    SETIR 0x1000, 0x800, 0x400
    GTECMD (SF | 0x1C)
    GETMAC 0x1E0, 0x200, 0x280, 41
    GETIR 0x1E0, 0x200, 0x280, 44
    GETRGB 0x2A201008, 0x2A000000, 0x2A28201E, 47
    GETC  31, 0, 50

    // DPCS, FC = (0x800, 0x400, 0), IR0 = 0x800 (0.5): RGBC << 16 = (0x200000, 0x400000,
    // 0x800000); first half (FC << 12 - that) >> 12 = (0x600, 0, -0x800); second half
    // (IR * IR0 + start) >> 12 = (0x500, 0x400, 0x400) -> push (0x50, 0x40, 0x40),
    // halfway from RGBC to FC
    SETFC 0x800, 0x400, 0
    SETD  8, 0x800
    GTECMD (SF | 0x10)
    GETMAC 0x500, 0x400, 0x400, 51
    GETRGB 0x2A000000, 0x2A28201E, 0x2A404050, 54
    GETC  31, 0, 57

    // DPCS, lm = 1: the first half still saturates IR to -0x8000..0x7FFF, so IR3 stays
    // -0x800 and the results are the same (with IR3 clamped to 0 they would be 0x800
    // and a blue of 0x80)
    GTECMD (SF | LM | 0x10)
    GETMAC 0x500, 0x400, 0x400, 61
    GETRGB 0x2A28201E, 0x2A404050, 0x2A404050, 64
    GETC  31, 0, 67

    // INTPL: IR = (0x100, 0x200, 0x300), IR0 = 0x1000 (1.0): reaches FC exactly ->
    // (0x800, 0x400, 0) -> push (0x80, 0x40, 0x00)
    SETIR 0x100, 0x200, 0x300
    SETD  8, 0x1000
    GTECMD (SF | 0x11)
    GETMAC 0x800, 0x400, 0, 71
    GETIR 0x800, 0x400, 0, 74
    GETRGB 0x2A404050, 0x2A404050, 0x2A004080, 77
    GETC  31, 0, 80

    // DCPL: IR = 0x1000 each, IR0 = 0x400 (0.25), FC = (0xFF0, 0, 0): start (0x200000,
    // 0x400000, 0x800000); first half (0xDF0, -0x400, -0x800); second half (0x57C000,
    // 0x300000, 0x600000) >> 12 -> push (0x57, 0x30, 0x60)
    SETIR 0x1000, 0x1000, 0x1000
    SETD  8, 0x400
    SETFC 0xFF0, 0, 0
    GTECMD (SF | 0x29)
    GETMAC 0x57C, 0x300, 0x600, 81
    GETRGB 0x2A404050, 0x2A004080, 0x2A603057, 84
    GETC  31, 0, 87

    // CDP: IR = (0x1000, 0x800, 0x400), BK = 0 -> colour matrix keeps it -> start
    // 0x200000 each; IR0 = 0x800, FC = 0x400 each: (0x200 each) -> 0x300 each -> 0x30
    SETBK 0, 0, 0
    SETIR 0x1000, 0x800, 0x400
    SETD  8, 0x800
    SETFC 0x400, 0x400, 0x400
    GTECMD (SF | 0x14)
    GETMAC 0x300, 0x300, 0x300, 91
    GETRGB 0x2A004080, 0x2A603057, 0x2A303030, 94
    GETC  31, 0, 97

    // NCDS: V0 = (0x2000, 0x1000, 0x800) -> light (0x1000, 0x800, 0x400) -> as CDP
    SETD  0, 0x10002000
    SETD  1, 0x800
    GTECMD (SF | 0x13)
    GETMAC 0x300, 0x300, 0x300, 101
    GETRGB 0x2A603057, 0x2A303030, 0x2A303030, 104
    GETC  31, 0, 107

    // NCDT: V0 as NCDS -> 0x30 each; V1 = 0 -> start 0, first half 0x400 each, second
    // half 0x200 each -> 0x20 each; V2 = 0x2000 each -> 0x1000 each -> start (0x200000,
    // 0x400000, 0x800000) -> (0x200, 0, -0x400) -> (0x300, 0x400, 0x600) -> push
    // (0x30, 0x40, 0x60)
    SETD  2, 0
    SETD  3, 0
    SETD  4, 0x20002000
    SETD  5, 0x2000
    GTECMD (SF | 0x16)
    GETMAC 0x300, 0x400, 0x600, 111
    GETRGB 0x2A303030, 0x2A202020, 0x2A604030, 114
    GETC  31, 0, 117

    // DPCT, FC = 0, IR0 = 0x800: each pass halves RGB0's colour and pushes it, so the
    // next pass reads the FIFO's new RGB0 (the old RGB1)
    //   RGB0 0x11204080 -> (0x40, 0x20, 0x10)
    //   RGB1 0x22102040 -> (0x20, 0x10, 0x08)
    //   RGB2 0x33081020 -> (0x10, 0x08, 0x04); MAC = byte << 3 = (0x100, 0x80, 0x40)
    SETFC 0, 0, 0
    SETRGB 0x11204080, 0x22102040, 0x33081020
    GTECMD (SF | 0x2A)
    GETMAC 0x100, 0x80, 0x40, 121
    GETRGB 0x2A102040, 0x2A081020, 0x2A040810, 124
    GETC  31, 0, 127

    // GPF: IR = (0x100, 0x200, 0x300), IR0 = 0x800 -> (0x80, 0x100, 0x180) -> push
    // (0x08, 0x10, 0x18)
    SETIR 0x100, 0x200, 0x300
    GTECMD (SF | 0x3D)
    GETMAC 0x80, 0x100, 0x180, 131
    GETRGB 0x2A081020, 0x2A040810, 0x2A181008, 134
    GETC  31, 0, 137

    // GPL: MAC << 12 + IR * IR0 = (0xC0000, 0x180000, 0x240000) >> 12 -> push
    // (0x0C, 0x18, 0x24)
    GTECMD (SF | 0x3E)
    GETMAC 0xC0, 0x180, 0x240, 141
    GETIR 0xC0, 0x180, 0x240, 144
    GETRGB 0x2A040810, 0x2A181008, 0x2A24180C, 147
    GETC  31, 0, 150

    // GPF, sf = 0: MAC = IR * IR0 = (0x80000, 0x100000, 0x180000); IR clamps to 0x7FFF
    // (FLAG 24-22) and the colours to 0xFF (FLAG 21-19); FLAG 31 from 24 and 23
    SETIR 0x100, 0x200, 0x300
    GTECMD (0x3D)
    GETMAC 0x80000, 0x100000, 0x180000, 151
    GETIR 0x7FFF, 0x7FFF, 0x7FFF, 154
    GETRGB 0x2A181008, 0x2A24180C, 0x2AFFFFFF, 157
    GETC  31, 0x81F80000, 160

    // GPF with MAC1 = -1: a colour is MAC >> 4, not MAC / 16, so -1 stays -1 and clamps
    // to 0 with FLAG 21 (MAC / 16 would give 0 and no flag)
    SETIR 0xFFFFFFFF, 0x10, 0x100
    SETD  8, 0x1000
    GTECMD (SF | 0x3D)
    GETMAC 0xFFFFFFFF, 0x10, 0x100, 161
    GETRGB 0x2A24180C, 0x2AFFFFFF, 0x2A100100, 164
    GETC  31, 0x00200000, 167

    // DPCS MAC1 overflow: FC1 = -0x80000000, so FC1 << 12 - 0x200000 is below -2^43
    // (FLAG 27); MAC1 = 0x7FFFFE00 clamps IR1 (FLAG 24). IR0 = 0, so the second half
    // gives back the start, RGBC
    SETFC 0x80000000, 0, 0
    SETD  8, 0
    GTECMD (SF | 0x10)
    GETMAC 0x200, 0x400, 0x800, 171
    GETRGB 0x2AFFFFFF, 0x2A100100, 0x2A804020, 174
    GETC  31, 0x89000000, 177

    END_TEST
