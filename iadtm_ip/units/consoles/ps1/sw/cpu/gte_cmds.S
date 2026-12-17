// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// gte_cmds.S - Gate 4: GTE geometry commands (RTPS, RTPT, NCLIP, AVSZ3, AVSZ4, SQR, OP,
// MVMVA, including its bugged cv=2 FC translation)
//
// Cases whose results can be worked out by hand: an identity rotation, a point at
// depth 0x400 seen with H = 0x200 (screen X/Y halve), a right triangle's NCLIP, Z
// averages, squares with one IR saturating, a cross product against RT's diagonal,
// a MAC1 overflow, a divide overflow, divides that need the UNR algorithm's rounding,
// and MVMVA's bugged FC translation (cv=2), whose discarded first part still sets
// flags. Each command is read back straight away, so every read also waits out the
// GTE's busy time. The trace comparison checks every register and FLAG bit the
// commands write.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_gte_test.inc"

_start:
    li    $t0, 0x40400000            // CU2, BEV
    mtc0  $t0, $12
    nop
    nop

    // Identity rotation, no translation
    SETC  0, 0x00001000              // RT11 = 1.0, RT12 = 0
    SETC  1, 0x00000000              // RT13, RT21
    SETC  2, 0x00001000              // RT22 = 1.0, RT23
    SETC  3, 0x00000000              // RT31, RT32
    SETC  4, 0x00001000              // RT33 = 1.0
    SETC  5, 0
    SETC  6, 0
    SETC  7, 0

    // MVMVA RT * V0, no translation, sf = 1
    SETD  0, 0xFF380064              // VX0 = 100, VY0 = -200
    SETD  1, 300                     // VZ0
    GTECMD (SF | MX(0) | VX(0) | CV(3) | 0x12)
    GETD  25, 100, 1                 // MAC1
    GETD  26, 0xFFFFFF38, 2          // MAC2
    GETD  27, 300, 3                 // MAC3
    GETD  9, 100, 4                  // IR1
    GETD  10, 0xFFFFFF38, 5          // IR2
    GETC  31, 0, 6                   // FLAG

    // RTPS: (0x100, 0x80, 0x400), H = 0x200: n = 0x8000, SX = 128, SY = 64
    SETC  24, 0                      // OFX
    SETC  25, 0                      // OFY
    SETC  26, 0x200                  // H
    SETC  27, 0                      // DQA
    SETC  28, 0x01000000             // DQB: IR0 = 0x1000000 >> 12 = 0x1000
    SETD  0, 0x00800100
    SETD  1, 0x400
    GTECMD (SF | 0x01)
    GETD  27, 0x400, 10              // MAC3
    GETD  19, 0x400, 11              // SZ3
    GETD  14, 0x00400080, 12         // SXY2 = (128, 64)
    GETD  8, 0x1000, 13              // IR0
    GETD  24, 0x01000000, 14         // MAC0
    GETC  31, 0, 15

    // RTPT: three points at depth 0x400 push all of the SXY FIFO
    SETD  0, 0x00000100              // V0 = (0x100, 0, 0x400)
    SETD  1, 0x400
    SETD  2, 0x01000000              // V1 = (0, 0x100, 0x400)
    SETD  3, 0x400
    SETD  4, 0xFF00FF00              // V2 = (-0x100, -0x100, 0x400)
    SETD  5, 0x400
    GTECMD (SF | 0x30)
    GETD  12, 0x00000080, 20         // SXY0 = (128, 0)
    GETD  13, 0x00800000, 21         // SXY1 = (0, 128)
    GETD  14, 0xFF80FF80, 22         // SXY2 = (-128, -128)
    GETD  17, 0x400, 23              // SZ1-SZ3
    GETD  19, 0x400, 24

    // NCLIP of (0,0), (10,0), (0,10): 100
    SETD  12, 0x00000000
    SETD  13, 0x0000000A
    SETD  14, 0x000A0000
    GTECMD (0x06)
    GETD  24, 100, 30

    // AVSZ3: ZSF3 = 0x555, SZ1-3 = 0x300: MAC0 = 0x2FFD00, OTZ = 0x2FF
    SETD  17, 0x300
    SETD  18, 0x300
    SETD  19, 0x300
    SETC  29, 0x555
    GTECMD (0x2D)
    GETD  24, 0x002FFD00, 31
    GETD  7, 0x2FF, 32
    // AVSZ4: ZSF4 = 0x400, SZ0-3 = 0x100..0x400: MAC0 = 0x280000, OTZ = 0x280
    SETD  16, 0x100
    SETD  17, 0x200
    SETD  18, 0x300
    SETD  19, 0x400
    SETC  30, 0x400
    GTECMD (0x2E)
    GETD  24, 0x00280000, 33
    GETD  7, 0x280, 34

    // SQR sf = 1: 0x800^2 >> 12 = 0x400; (-0x1000)^2 >> 12 = 0x1000; 0x7FFF^2 >> 12
    // = 0x3FFF0, so IR3 saturates (FLAG bit 22, which bit 31 does not include)
    SETD  9, 0x800
    SETD  10, 0xFFFFF000
    SETD  11, 0x7FFF
    GTECMD (SF | 0x28)
    GETD  25, 0x400, 40
    GETD  26, 0x1000, 41
    GETD  27, 0x3FFF0, 42
    GETD  11, 0x7FFF, 43
    GETC  31, 0x00400000, 44

    // OP sf = 0 with diagonal (2, 3, 4) and IR (5, 6, 7): (-3, 6, -3)
    SETC  0, 2
    SETC  2, 3
    SETC  4, 4
    SETD  9, 5
    SETD  10, 6
    SETD  11, 7
    GTECMD (0x0C)
    GETD  25, 0xFFFFFFFD, 50
    GETD  26, 6, 51
    GETD  27, 0xFFFFFFFD, 52

    // MVMVA overflow: TRX << 12 + RT11 * VX0 passes 2^43 - 1 (FLAG bit 30, IR1 bit 24)
    SETC  5, 0x7FFFFFFF              // TRX
    SETC  0, 0x7FFF                  // RT11
    SETD  0, 0x7FFF                  // VX0
    GTECMD (MX(0) | VX(0) | CV(0) | 0x12)
    cfc2  $t1, $31
    li    $t2, 0xC1000000
    and   $t1, $t1, $t2
    CHECK $t1, 0xC1000000, 60

    // RTPS divide overflow: H = 0x200 is not below 2 * SZ3 = 0x200 (FLAG 17 and 31)
    SETC  0, 0x1000
    SETC  5, 0
    SETD  0, 0
    SETD  1, 0x100                   // SZ3 = 0x100
    GTECMD (SF | 0x01)
    cfc2  $t1, $31
    li    $t2, 0x80020000
    and   $t1, $t1, $t2
    CHECK $t1, 0x80020000, 61

    // RTPS divides whose result needs the UNR algorithm's rounding of d2 (80h before
    // the >> 8; without it each n would be one less): identity rotation, V0 = 0,
    // translation (0, 0, SZ3) (VZ0 is signed, TRZ is not limited to 7FFFh),
    // DQA = 1 and DQB = 0, so MAC0 = n. The trace compares each MAC0 with the
    // reference model's.
    SETC  0, 0x1000
    SETC  1, 0
    SETC  2, 0x1000
    SETC  3, 0
    SETC  4, 0x1000
    SETC  5, 0
    SETC  6, 0
    SETC  7, 0
    SETC  27, 1                      // DQA
    SETC  28, 0                      // DQB
    SETD  0, 0
    SETD  1, 0
.irp hz, 0xA6E36553, 0x02910C9C, 0x8227E922, 0xF2DD957F
    SETC  26, (\hz >> 16)            // H
    SETC  7, (\hz & 0xFFFF)          // TRZ = SZ3
    GTECMD (SF | 0x01)
    mfc2  $t1, $24                   // MAC0 = n
    nop
.endr

    // MVMVA with the bugged FC translation (cv=2): each row's FC << 12 + first product
    // only sets flags, and MAC/IR come from the other two products.
    //   RT row 1 = (1.0, 1.0, 1.0), V0 = (0x100, 0x200, 0x300), FC1 = 0x7FFFFFFF:
    //     0x7FFFFFFF << 12 + 0x100000 passes 2^43 (FLAG 30) and wraps to -2^31 + 0xFF
    //     after the shift (IR1's flag, 24); MAC1 = 0x200 + 0x300 = 0x500
    //   row 2 = (0, 1.0, 0), FC2 = 0x8000: 0x8000 is above IR2's range (FLAG 23);
    //     MAC2 = 0x200
    //   row 3 = (0, 0, 1.0), FC3 = 0: no flag; MAC3 = 0x300
    SETC  0, 0x10001000              // RT11, RT12
    SETC  1, 0x00001000              // RT13, RT21
    SETC  2, 0x00001000              // RT22, RT23
    SETC  3, 0                       // RT31, RT32
    SETC  4, 0x1000                  // RT33
    SETC  21, 0x7FFFFFFF             // RFC
    SETC  22, 0x8000                 // GFC
    SETC  23, 0                      // BFC
    SETD  0, 0x02000100
    SETD  1, 0x300
    GTECMD (SF | MX(0) | VX(0) | CV(2) | 0x12)
    GETD  25, 0x500, 62
    GETD  26, 0x200, 63
    GETD  27, 0x300, 64
    GETD  9, 0x500, 65
    GETD  10, 0x200, 66
    GETD  11, 0x300, 67
    GETC  31, 0xC1800000, 68

    END_TEST
