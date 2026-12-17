// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// cdrom_dma.S - the CD-ROM drive through the whole console (hvl/ps1_cdrom_system_tb.sv)
//
// Reads the disc as a program does: Init, Setmode, Setloc and ReadN, waiting for each
// interrupt in I_STAT bit 2; three sectors go to main RAM by DMA channel 3 and every
// byte is checked against the disc model's rule (ps1_cd_disc_model). Then Pause, and Play
// of track 3 with the SPU's CD input on; the bench compares the samples that come out.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define IO        0xBF801000      /* $s0: kseg1 view of the I/O page */
#define BUF       0xA0020000      /* $s1: the sector buffer */
#define I_STAT    0x070
#define D3_MADR   0x0B0
#define D3_BCR    0x0B4
#define D3_CHCR   0x0B8
#define DPCR      0x0F0
#define SECTOR    16              /* first sector read: 00:02:16 */

.macro PUT op, off, value
    li    $t0, \value
    \op   $t0, \off($s0)
.endm
// Send command \cmd (parameters already in their FIFO)
.macro CMD cmd
    PUT   sb, 0x800, 0
    PUT   sb, 0x801, \cmd
.endm
// Wait for interrupt \int and first response byte \stat, then acknowledge both ends
.macro EXPECT_INT int, stat, id
1:  lw    $t1, I_STAT($s0)
    nop
    andi  $t1, $t1, 4
    beq   $t1, $zero, 1b
    nop
    PUT   sb, 0x800, 1
    lbu   $t2, 0x803($s0)
    lbu   $t3, 0x801($s0)
    li    $at, 0xE0 + \int
    bne   $t2, $at, fail
    addiu $k1, $zero, \id
    li    $at, \stat
    bne   $t3, $at, fail
    addiu $k1, $zero, \id + 1
    PUT   sb, 0x803, 7
    PUT   sw, I_STAT, 0xFFFFFFFB
.endm

_start:
    li    $s0, IO
    li    $s1, BUF
    PUT   sw, DPCR, 0x0F65CB21           // channel 3 on too
    PUT   sb, 0x800, 1
    PUT   sb, 0x803, 0x1F
    PUT   sb, 0x802, 0x1F
    PUT   sw, I_STAT, 0

    CMD   0x0A                           // Init
    EXPECT_INT 3, 0x02, 1
    EXPECT_INT 2, 0x02, 3
    PUT   sb, 0x800, 0
    PUT   sb, 0x802, 0x80                // double speed, 2048 bytes
    CMD   0x0E
    EXPECT_INT 3, 0x02, 5
    PUT   sb, 0x800, 0
    PUT   sb, 0x802, 0x00
    PUT   sb, 0x802, 0x02
    PUT   sb, 0x802, 0x16
    CMD   0x02
    EXPECT_INT 3, 0x02, 7
    CMD   0x06                           // ReadN
    EXPECT_INT 3, 0x02, 9

    li    $s2, SECTOR
sector:
    EXPECT_INT 1, 0x22, 11
    PUT   sb, 0x800, 0
    PUT   sb, 0x803, 0
    PUT   sb, 0x803, 0x80                // take the sector
2:  lbu   $t1, 0x800($s0)                // until it is there
    nop
    andi  $t1, $t1, 0x40
    beq   $t1, $zero, 2b
    nop
    sw    $s1, D3_MADR($s0)
    PUT   sw, D3_BCR, 0x00010200
    PUT   sw, D3_CHCR, 0x11000000
3:  lw    $t1, D3_CHCR($s0)
    lui   $t2, 0x0100
    and   $t1, $t1, $t2
    bne   $t1, $zero, 3b
    nop
    // Byte i of the user data is n * 37 + (i + 24) * 5 + ((i + 24) >> 8) + (n >> 3)
    li    $t4, 24
    addiu $t5, $s1, 0
    sll   $t6, $s2, 5
    sll   $t7, $s2, 2
    addu  $t6, $t6, $t7
    addu  $t6, $t6, $s2
    srl   $t7, $s2, 3
    addu  $t6, $t6, $t7                  // n * 37 + (n >> 3)
4:  sll   $t7, $t4, 2
    addu  $t7, $t7, $t4
    srl   $t8, $t4, 8
    addu  $t7, $t7, $t8
    addu  $t7, $t7, $t6
    lbu   $t9, 0($t5)
    andi  $t7, $t7, 0xFF
    bne   $t7, $t9, fail
    addiu $k1, $zero, 13
    addiu $t4, $t4, 1
    addiu $t7, $zero, 24 + 2048
    bne   $t4, $t7, 4b
    addiu $t5, $t5, 1
    addiu $s2, $s2, 1
    addiu $t7, $zero, SECTOR + 3
    bne   $s2, $t7, sector
    nop

    CMD   0x09                           // Pause
    // A sector's INT1 can still come before Pause's INT3: acknowledge it
5:  lw    $t1, I_STAT($s0)
    nop
    andi  $t1, $t1, 4
    beq   $t1, $zero, 5b
    nop
    PUT   sb, 0x800, 1
    lbu   $t2, 0x803($s0)
    addiu $t3, $zero, 0xE1
    bne   $t2, $t3, 6f
    nop
    PUT   sb, 0x803, 7
    PUT   sw, I_STAT, 0xFFFFFFFB
    b     5b
    nop
6:
    EXPECT_INT 3, 0x22, 14
    EXPECT_INT 2, 0x02, 16

    // CD audio: full CD volume, main volume 3FFFh, SPU on with its CD input
    PUT   sh, 0xD80, 0x3FFF
    PUT   sh, 0xD82, 0x3FFF
    PUT   sh, 0xDB0, 0x7FFF
    PUT   sh, 0xDB2, 0x7FFF
    PUT   sh, 0xDAA, 0xC001
    PUT   sb, 0x800, 0
    PUT   sb, 0x802, 0x00                // single speed
    CMD   0x0E
    EXPECT_INT 3, 0x02, 18
    PUT   sb, 0x800, 0
    PUT   sb, 0x802, 0x03
    CMD   0x03                           // Play track 3
    EXPECT_INT 3, 0x02, 20
    END_TEST
