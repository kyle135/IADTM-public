// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// cdrom_spu.S - byte and halfword registers reached by lane (BUG-048), and the CD-ROM
//               and SPU registers that need no commands or sound
//
// ps1_cpu issues word addresses with byte enables. The SPU's halfword registers sit
// two to a word (lanes 0-1 at +0, lanes 2-3 at +2) and the CD-ROM's four byte
// registers share one word, so every check here depends on each access reaching the
// register of its lanes and its data travelling in them. Before BUG-048 the top level
// took the offsets from address bits that are always 0: every SPU access reached the
// +0 halfword and every CD-ROM access register 0.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define IO_KSEG1  0xBF801000      /* kseg1 view of the I/O page */
#define IO_KUSEG  0x1F801000

// Load with \op from \off($s0) into $t1 and check it holds \value
.macro EXPECT op, off, value, id
    li    $t1, 0xFFFFFFFF
    \op   $t1, \off($s0)
    nop
    CHECK $t1, \value, \id
.endm

// Store \value with \op to \off($s0). Clobbers $t0.
.macro PUT op, off, value
    li    $t0, \value
    \op   $t0, \off($s0)
.endm

_start:
    li    $s0, IO_KSEG1
    li    $s1, IO_KUSEG

    //-----------------------------------------------------------------------------------
    // SPU
    //-----------------------------------------------------------------------------------
    // From power-up SPUSTAT reads 0 (mode 0)
    EXPECT lhu, 0xDAE, 0, 1

    // Halfwords at +0 and +2 of a word are separate registers: voice 0's volumes
    PUT   sh,  0xC00, 0x1111
    PUT   sh,  0xC02, 0x2222
    EXPECT lhu, 0xC00, 0x1111, 2
    EXPECT lhu, 0xC02, 0x2222, 3
    EXPECT lw,  0xC00, 0x22221111, 4

    // A word write sets both: voice 0's pitch (+4) and start address (+6)
    PUT   sw,  0xC04, 0x66665555
    EXPECT lhu, 0xC04, 0x5555, 5
    EXPECT lhu, 0xC06, 0x6666, 6
    EXPECT lh,  0xC06, 0x6666, 7

    // Byte writes change their own byte only; byte loads pick their lane
    PUT   sw,  0xC08, 0xAABBCCDD
    PUT   sb,  0xC08, 0x11
    PUT   sb,  0xC0B, 0x44
    EXPECT lw,  0xC08, 0x44BBCC11, 8
    EXPECT lbu, 0xC0B, 0x44, 9
    EXPECT lbu, 0xC0A, 0xBB, 10

    // SPUSTAT follows SPUCNT's bits 5-0 (bit 7 its bit 5; transfer mode 3, DMA read:
    // bit 10, the FIFO busy filling, before bit 9, the DMA read request once it is full)
    // and ignores writes
    PUT   sh,  0xDAA, 0xC03F
    EXPECT lhu, 0xDAA, 0xC03F, 11
    EXPECT lhu, 0xDAE, 0x04BF, 12
    PUT   sh,  0xDAA, 0x8001
    EXPECT lhu, 0xDAE, 0x0001, 13
    PUT   sh,  0xDAE, 0xFFFF
    EXPECT lhu, 0xDAE, 0x0001, 14
    PUT   sh,  0xDAC, 0x0004             // transfer control, the +0 half of SPUSTAT's word
    EXPECT lw,  0xDAC, 0x00010004, 15
    PUT   sw,  0xDAC, 0xFFFF0002         // a word write: the +2 half is SPUSTAT
    EXPECT lw,  0xDAC, 0x00010002, 16

    // Both ends of the window, and kuseg
    PUT   sh,  0xFFE, 0xBEEF
    PUT   sh,  0xFFC, 0xCAFE
    EXPECT lw,  0xFFC, 0xBEEFCAFE, 17
    lhu   $t1, 0xFFE($s1)
    nop
    CHECK $t1, 0xBEEF, 18

    //-----------------------------------------------------------------------------------
    // CD-ROM: 0x1F801800 index/status, 0x1F801801-03 by index
    //-----------------------------------------------------------------------------------
    // Reset status: index 0, parameter FIFO empty and not full
    EXPECT lbu, 0x800, 0x18, 21
    // The response and data FIFOs read 0; interrupt enable (index 0) reads 0xE0
    EXPECT lbu, 0x801, 0x00, 22
    EXPECT lbu, 0x802, 0x00, 23
    EXPECT lbu, 0x803, 0xE0, 24

    // Index 1: offset 2 is the interrupt enable (written), offset 3 the flags (read)
    PUT   sb,  0x800, 1
    EXPECT lbu, 0x800, 0x19, 25
    PUT   sb,  0x802, 0x1F
    EXPECT lbu, 0x803, 0xE0, 26          // flags: none set
    PUT   sb,  0x800, 0
    EXPECT lbu, 0x803, 0xFF, 27          // enable, index 0
    PUT   sb,  0x800, 2
    EXPECT lbu, 0x803, 0xFF, 28          // enable mirror, index 2
    PUT   sb,  0x800, 3
    EXPECT lbu, 0x803, 0xE0, 29          // flags mirror, index 3
    EXPECT lbu, 0x801, 0x00, 30

    // Index 0: offset 2 is the parameter FIFO
    PUT   sb,  0x800, 0
    PUT   sb,  0x802, 0xAA
    EXPECT lbu, 0x800, 0x10, 31          // not empty, not full
    li    $t3, 14
1:  sb    $t3, 0x802($s0)
    addiu $t3, $t3, -1
    bne   $t3, $zero, 1b
    nop
    EXPECT lbu, 0x800, 0x10, 40          // 15 bytes: not full yet
    PUT   sb,  0x802, 0x0F
    EXPECT lbu, 0x800, 0x00, 32          // 16 bytes: full
    PUT   sb,  0x802, 0x55               // a 17th is dropped
    EXPECT lbu, 0x800, 0x00, 33
    // Index 1, offset 3: bit 6 empties the FIFO; 1s in bits 0-4 acknowledge
    PUT   sb,  0x800, 1
    PUT   sb,  0x803, 0x5F
    EXPECT lbu, 0x800, 0x19, 34

    // Wider reads repeat the register at their first byte (the PS1's bus interface does
    // not increment the address for the CD-ROM): the status, or two bytes of sector data
    PUT   sb,  0x800, 0
    EXPECT lw,  0x800, 0x18181818, 35
    EXPECT lhu, 0x800, 0x1818, 41
    EXPECT lhu, 0x802, 0x0000, 36
    // A word write acts on every lane with the index from before it (1): lane 0 selects
    // index 2, lane 2 still writes the interrupt enable, not index 2's audio volume
    PUT   sb,  0x802, 0x77               // one parameter
    PUT   sb,  0x800, 1
    PUT   sw,  0x800, 0x00070002
    EXPECT lbu, 0x800, 0x12, 37          // index 2, the parameter still there
    EXPECT lbu, 0x803, 0xE7, 38          // the enable (mirror, index 2)
    PUT   sb,  0x800, 0
    lbu   $t1, 0x800($s1)                // kuseg
    nop
    CHECK $t1, 0x10, 39

    END_TEST
