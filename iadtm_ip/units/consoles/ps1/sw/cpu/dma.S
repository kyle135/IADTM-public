// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// dma.S - Gate 9: the DMA controller (ps1_dma)
//
// Registers (masks, DPCR's reset value, DICR's flags and bit 31, IRQ3), channel 6 (the
// ordering-table clear), channel 2 to the GPU in blocks (a CPU-to-VRAM image) and as a
// linked list (a fill, an empty node and a drawing-area command), channel 2 from the GPU
// (VRAM-to-CPU through GPUREAD into RAM, started before its command so the CPU runs
// while it waits for DREQ), channel 4 to and from sound RAM, two channels started
// together by DPCR, run in priority order, a channel that never gets DREQ, chopping,
// and the slice interrupt mode. The CPU runs between a transfer's segments, so the
// program polls CHCR bit 24 before it looks at a transfer's results; the trace
// comparison checks every word a device took or gave, and every register value read
// mid-transfer, against the reference model, and the channel order against its
// priorities.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

// Offsets from $s0 = 0xBF801000
#define I_STAT  0x070
#define MADR(n) (0x080 + 0x10 * (n))
#define BCR(n)  (0x084 + 0x10 * (n))
#define CHCR(n) (0x088 + 0x10 * (n))
#define DPCR    0x0F0
#define DICR    0x0F4
#define GP0     0x810
#define GP1     0x814
#define SPU_TADDR 0xDA6
#define SPU_FIFO  0xDA8
#define SPU_CNT   0xDAA
#define SPU_STAT  0xDAE

// RAM areas (kseg1 views)
#define OT      0xA0001000
#define IMG     0xA0002000
#define LIST    0xA0003000
#define BACK    0xA0004000
#define SND     0xA0005000
#define SNDB    0xA0005100

.macro W off, value
    li    $t0, \value
    sw    $t0, \off($s0)
.endm
.macro R reg, off
    lw    \reg, \off($s0)
    nop
.endm
.macro RAMW base, index, value
    li    $t0, \value
    sw    $t0, (4 * \index)($s2)
.endm
.macro RAMCHECK index, value, id
    lw    $t1, (4 * \index)($s2)
    nop
    CHECK $t1, \value, \id
.endm

// Wait for channel \ch's CHCR bit 24 to clear; $t1 holds CHCR. Clobbers $t2, $t4.
.macro WAITCH ch, id
    li    $t2, 100000
1:  lw    $t1, CHCR(\ch)($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, \id
    srl   $t4, $t1, 24
    andi  $t4, $t4, 1
    bne   $t4, $zero, 1b
    nop
.endm

// Wait as WAITCH, counting in $t3 the reads that found the channel busy.
.macro BUSYCOUNT ch, id
    move  $t3, $zero
    li    $t2, 100000
1:  lw    $t1, CHCR(\ch)($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, \id
    srl   $t4, $t1, 24
    andi  $t4, $t4, 1
    beq   $t4, $zero, 2f
    nop
    b     1b
    addiu $t3, $t3, 1
2:
.endm

// Fill 32 words at IMG with GP0 E5h (drawing offset) commands E5000000h-E500001Fh.
// Clobbers $t0, $t2, $s2.
.macro E5WORDS
    li    $s2, IMG
    li    $t0, 0xE5000000
    li    $t2, 32
1:  sw    $t0, 0($s2)
    addiu $s2, $s2, 4
    addiu $t2, $t2, -1
    bne   $t2, $zero, 1b
    addiu $t0, $t0, 1
.endm

// Wait for GPUSTAT bit 26 (idle). Clobbers $t1, $t2.
.macro IDLE id
    li    $t2, 100000
1:  lw    $t1, GP1($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, \id
    srl   $t1, $t1, 26
    andi  $t1, $t1, 1
    beq   $t1, $zero, 1b
    nop
.endm

_start:
    li    $s0, 0xBF801000

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    R     $t1, DPCR
    CHECK $t1, 0x07654321, 1
    W     MADR(0), 0xFFFFFFFF          // bits 0-23
    R     $t1, MADR(0)
    CHECK $t1, 0x00FFFFFF, 2
    W     BCR(0), 0x12345678
    R     $t1, BCR(0)
    CHECK $t1, 0x12345678, 3
    W     CHCR(0), 0xFFFFFFFF          // channel 0 is not enabled in DPCR: nothing runs
    R     $t1, CHCR(0)
    CHECK $t1, 0x71770703, 4
    W     CHCR(0), 0
    W     CHCR(6), 0xFFFFFFFF          // 24, 28, 30; bit 1 always set
    R     $t1, CHCR(6)
    CHECK $t1, 0x51000002, 5
    W     CHCR(6), 0
    R     $t1, CHCR(6)
    CHECK $t1, 0x00000002, 6
    R     $t1, 0x0F8
    CHECK $t1, 0x7FFAC68B, 7
    R     $t1, 0x0FC
    CHECK $t1, 0x00FFFFF7, 8
    li    $t0, 0x00000008              // byte write to MADR's top lane: masked away
    sb    $t0, (MADR(1) + 3)($s0)
    R     $t1, MADR(1)
    CHECK $t1, 0x00000000, 9

    // DICR: stored bits, bit 15 sets bit 31, whose rise latches IRQ3 in I_STAT
    W     I_STAT, 0
    W     DICR, 0x7FFFFFFF             // flags are write-1-to-clear: none set
    R     $t1, DICR
    CHECK $t1, 0x80FF807F, 10
    R     $t1, I_STAT
    andi  $t1, $t1, 8
    CHECK $t1, 8, 11
    W     I_STAT, 0
    W     DICR, 0x00800000             // master enable alone: no flag, bit 31 clear
    R     $t1, DICR
    CHECK $t1, 0x00800000, 12
    W     DICR, 0

    //-----------------------------------------------------------------------------------
    // Channel 6: clear an ordering table of 8 entries, 1000h-101Ch
    //-----------------------------------------------------------------------------------
    li    $s2, OT
    W     DPCR, 0x0F654321             // enable channel 6
    W     MADR(6), 0x0000101C
    W     BCR(6), 8
    W     CHCR(6), 0x11000002          // start, trigger
    WAITCH 6, 20                       // busy and trigger clear
    CHECK $t1, 0x00000002, 20
    RAMCHECK 7, 0x00001018, 21
    RAMCHECK 6, 0x00001014, 22
    RAMCHECK 1, 0x00001000, 23
    RAMCHECK 0, 0x00FFFFFF, 24
    R     $t1, MADR(6)                 // SyncMode 0: MADR and BCR stay
    CHECK $t1, 0x0000101C, 25
    R     $t1, BCR(6)
    CHECK $t1, 8, 26

    // Again with its interrupt enabled: the flag, bit 31 and IRQ3
    W     I_STAT, 0
    W     DICR, 0x00C00000             // channel 6 enable, master enable
    W     MADR(6), 0x00001008
    W     BCR(6), 3
    W     CHCR(6), 0x11000002
    WAITCH 6, 27
    R     $t1, DICR
    CHECK $t1, 0xC0C00000, 27
    R     $t1, I_STAT
    andi  $t1, $t1, 8
    CHECK $t1, 8, 28
    W     DICR, 0x40C00000             // acknowledge the flag
    R     $t1, DICR
    CHECK $t1, 0x00C00000, 29
    W     DICR, 0x00400000             // channel 6 enabled, master enable clear: no flag
    W     CHCR(6), 0x11000002
    WAITCH 6, 19
    W     DICR, 0x00C00000             // and none appears when master is then enabled
    R     $t1, DICR
    CHECK $t1, 0x00C00000, 19
    W     DICR, 0
    W     I_STAT, 0

    //-----------------------------------------------------------------------------------
    // Channel 2 to the GPU in blocks: an 8 x 2 image at (40h, 40h), two blocks of 4 words
    //-----------------------------------------------------------------------------------
    li    $s2, IMG
    RAMW  IMG, 0, 0x11110000
    RAMW  IMG, 1, 0x33332222
    RAMW  IMG, 2, 0x55554444
    RAMW  IMG, 3, 0x77776666
    RAMW  IMG, 4, 0x99998888
    RAMW  IMG, 5, 0xBBBBAAAA
    RAMW  IMG, 6, 0xDDDDCCCC
    RAMW  IMG, 7, 0xFFFFEEEE
    W     GP1, 0x04000002              // DMA direction: CPU to GP0
    W     GP0, 0xA0000000
    W     GP0, 0x00400040
    W     GP0, 0x00020008
    W     DPCR, 0x07654B21             // enable channel 2
    W     MADR(2), 0x00002000
    W     BCR(2), 0x00020004
    W     CHCR(2), 0x01000201          // to the device, SyncMode 1, start
    WAITCH 2, 30
    CHECK $t1, 0x00000201, 30
    R     $t1, MADR(2)                 // the end address
    CHECK $t1, 0x00002020, 31
    R     $t1, BCR(2)                  // no blocks left
    CHECK $t1, 0x00000004, 32
    IDLE  33
    W     GP0, 0xC0000000              // read the image back by the CPU
    W     GP0, 0x00400040
    W     GP0, 0x00020008
    R     $t1, GP0
    CHECK $t1, 0x11110000, 34
    R     $t1, GP0
    CHECK $t1, 0x33332222, 35
    R     $t1, GP0
    R     $t1, GP0
    R     $t1, GP0
    CHECK $t1, 0x99998888, 36
    R     $t1, GP0
    R     $t1, GP0
    R     $t1, GP0
    CHECK $t1, 0xFFFFEEEE, 37
    IDLE  38

    //-----------------------------------------------------------------------------------
    // Channel 2 linked list: a fill (3 words), an empty node, a drawing-area command
    //-----------------------------------------------------------------------------------
    li    $s2, LIST
    RAMW  LIST, 0, 0x03003100          // 3 words, next 3100h
    RAMW  LIST, 1, 0x02123456          // fill, colour 123456h
    RAMW  LIST, 2, 0x00800050          // at (50h, 80h)
    RAMW  LIST, 3, 0x00400100          // 256 x 64: the next node waits for DREQ
    li    $s2, LIST + 0x100
    RAMW  LIST, 0, 0x00403200          // no words, next 3200h through the mirror (bit 22)
    li    $s2, LIST + 0x200
    RAMW  LIST, 0, 0x01800000          // 1 word, then the end (bit 23 alone)
    RAMW  LIST, 1, 0xE3012C05          // drawing area top-left (5, 4Bh)
    W     MADR(2), 0x00003000
    W     BCR(2), 0
    W     CHCR(2), 0x01000401          // SyncMode 2, start
    BUSYCOUNT 2, 40                    // the CPU runs while the fill holds back DREQ
    CHECK $t1, 0x00000401, 40
    sltu  $t3, $zero, $t3
    CHECK $t3, 1, 46
    R     $t1, MADR(2)                 // the end marker
    CHECK $t1, 0x00800000, 41
    IDLE  42
    W     GP1, 0x10000003              // GPU info: drawing area top-left
    R     $t1, GP0
    CHECK $t1, 0x00012C05, 43
    W     GP0, 0xC0000000              // the fill
    W     GP0, 0x00810058
    W     GP0, 0x00010002
    R     $t1, GP0
    CHECK $t1, 0x08CA08CA, 44          // 123456h as 15-bit: B 12h>>3, G 34h>>3, R 56h>>3
    IDLE  45

    //-----------------------------------------------------------------------------------
    // Channel 2 from the GPU: the image back into RAM at 4000h, two blocks of 4 words
    //-----------------------------------------------------------------------------------
    // Started before the C0h command: no DREQ, so the CPU runs and sees it busy. The
    // command then waits in the FIFO behind a fill (64 x 16, away from the image), so
    // the channel is waiting for DREQ when the GPU starts fetching the first word
    W     GP1, 0x04000003              // DMA direction: GPUREAD to CPU
    W     MADR(2), 0x00004000
    W     BCR(2), 0x00020004
    W     CHCR(2), 0x01000200          // to RAM, SyncMode 1, start
    R     $t1, CHCR(2)
    CHECK $t1, 0x01000200, 56
    R     $t1, MADR(2)
    CHECK $t1, 0x00004000, 57
    W     GP0, 0x02000000
    W     GP0, 0x01000100
    W     GP0, 0x00100040
    W     GP0, 0xC0000000
    W     GP0, 0x00400040
    W     GP0, 0x00020008
    WAITCH 2, 50
    CHECK $t1, 0x00000200, 50
    li    $s2, BACK
    RAMCHECK 0, 0x11110000, 51
    RAMCHECK 3, 0x77776666, 52
    RAMCHECK 4, 0x99998888, 53
    RAMCHECK 7, 0xFFFFEEEE, 54
    IDLE  55
    W     GP1, 0x04000000

    //-----------------------------------------------------------------------------------
    // Channel 4: four words into sound RAM at 1000h, then back into RAM at 5100h
    //-----------------------------------------------------------------------------------
    li    $s2, SND
    RAMW  SND, 0, 0x0123ABCD
    RAMW  SND, 1, 0x4567EF01
    RAMW  SND, 2, 0x89AB2345
    RAMW  SND, 3, 0xCDEF6789
    li    $t0, 0x0201                  // SPU interrupt address 1008h: the DMA hits it
    sh    $t0, 0xDA4($s0)
    W     I_STAT, 0
    li    $t0, 0x8060                  // enabled, interrupt, transfer mode 2: DMA write
    sh    $t0, SPU_CNT($s0)
    lhu   $t1, SPU_STAT($s0)           // bits 7 (SPUCNT 5), 8 (DMA write), 5 (mode)
    nop
    andi  $t1, $t1, 0x07FF             // bit 11 is the capture half
    CHECK $t1, 0x01A0, 60
    li    $t0, 0x0200                  // transfer address 1000h
    sh    $t0, SPU_TADDR($s0)
    W     DPCR, 0x076D4321             // enable channel 4
    W     MADR(4), 0x00005000
    W     BCR(4), 0x00010004
    W     CHCR(4), 0x01000201
    WAITCH 4, 61
    CHECK $t1, 0x00000201, 61
1:  lhu   $t1, SPU_STAT($s0)           // the FIFO drains to sound RAM (bit 10, busy)
    nop
    andi  $t1, $t1, 0x0400
    bnez  $t1, 1b
    nop
    lhu   $t1, SPU_STAT($s0)           // the DMA write raised the SPU interrupt
    nop
    andi  $t1, $t1, 0x0040
    CHECK $t1, 0x0040, 68
    R     $t1, I_STAT
    andi  $t1, $t1, 0x0200
    CHECK $t1, 0x0200, 69
    W     I_STAT, 0
    li    $t0, 0x8000                  // acknowledge, and stop (mode 3 would start a fill)
    sh    $t0, SPU_CNT($s0)
    li    $t0, 0x0200                  // the address first: mode 3 starts the FIFO filling
    sh    $t0, SPU_TADDR($s0)
    li    $t0, 0x8070                  // interrupt again, transfer mode 3: DMA read
    sh    $t0, SPU_CNT($s0)
    lhu   $t1, SPU_STAT($s0)           // bits 7, 10 (filling; 9, DMA read, once full), 5-4
    nop
    andi  $t1, $t1, 0x07FF
    CHECK $t1, 0x04B0, 62
    W     MADR(4), 0x00005100
    W     BCR(4), 0x00010004
    W     CHCR(4), 0x01000200
    WAITCH 4, 63
    CHECK $t1, 0x00000200, 63
    lhu   $t1, SPU_STAT($s0)           // and so did the DMA read
    nop
    andi  $t1, $t1, 0x0040
    CHECK $t1, 0x0040, 58
    R     $t1, I_STAT
    andi  $t1, $t1, 0x0200
    CHECK $t1, 0x0200, 59
    W     I_STAT, 0
    li    $s2, SNDB
    RAMCHECK 0, 0x0123ABCD, 64
    RAMCHECK 1, 0x4567EF01, 65
    RAMCHECK 2, 0x89AB2345, 66
    RAMCHECK 3, 0xCDEF6789, 67
    li    $t0, 0x0000
    sh    $t0, SPU_CNT($s0)

    //-----------------------------------------------------------------------------------
    // Two channels started together by DPCR: channel 6 (priority 1) before channel 2
    // (priority 3), each setting its flag; then the reverse, and a tie (the higher
    // channel first). The trace comparison checks the order.
    //-----------------------------------------------------------------------------------
    W     DPCR, 0
    W     GP1, 0x04000001              // DMA direction: FIFO
    li    $s2, IMG
    RAMW  IMG, 0, 0xE4012C10           // drawing area bottom-right
    RAMW  IMG, 1, 0xE5000801           // offset
    W     MADR(2), 0x00002000
    W     BCR(2), 2
    W     CHCR(2), 0x01000001          // SyncMode 0 to the GPU (DREQ: FIFO not full)
    W     MADR(6), 0x00001004
    W     BCR(6), 2
    W     CHCR(6), 0x11000002
    W     DICR, 0x00C40000             // flags for channels 2 and 6
    W     DPCR, 0x09000B00             // channel 6 priority 1, channel 2 priority 3
    WAITCH 6, 70
    WAITCH 2, 70
    R     $t1, DICR
    CHECK $t1, 0xC4C40000, 70
    R     $t1, CHCR(2)
    CHECK $t1, 0x00000001, 71
    W     GP1, 0x10000004
    R     $t1, GP0
    CHECK $t1, 0x00012C10, 72
    W     GP1, 0x10000005
    R     $t1, GP0
    CHECK $t1, 0x00000801, 73
    W     DICR, 0x44C40000
    W     DPCR, 0
    W     CHCR(2), 0x01000001
    W     CHCR(6), 0x11000002
    W     DPCR, 0x0F000900             // channel 2 priority 1, channel 6 priority 7
    WAITCH 2, 74
    WAITCH 6, 74
    R     $t1, DICR
    CHECK $t1, 0xC4C40000, 74
    W     DICR, 0x44C40000
    W     DPCR, 0
    W     CHCR(2), 0x01000001
    W     CHCR(6), 0x11000002
    W     DPCR, 0x0C000C00             // both priority 4: channel 6 first
    WAITCH 6, 75
    CHECK $t1, 0x00000002, 75
    WAITCH 2, 76
    W     DICR, 0
    W     I_STAT, 0

    //-----------------------------------------------------------------------------------
    // A channel that never gets DREQ (channel 5, SyncMode 0, no bit 28) does not hold
    // the CPU: it stays busy until cancelled
    //-----------------------------------------------------------------------------------
    W     DPCR, 0x07D54321             // enable channel 5
    W     MADR(5), 0x00006000
    W     BCR(5), 4
    W     CHCR(5), 0x01000000
    R     $t1, CHCR(5)
    CHECK $t1, 0x01000000, 80
    W     CHCR(5), 0
    R     $t1, CHCR(5)
    CHECK $t1, 0x00000000, 81

    //-----------------------------------------------------------------------------------
    // Chopping: 32 words to GP0 in windows of 4 words (CHCR 18-16 = 2) with 128 cycles
    // for the CPU after each (22-20 = 7). MADR and BCR follow the windows: the CPU must
    // see MADR mid-transfer, and at the end MADR past the last word and BCR 0.
    //-----------------------------------------------------------------------------------
    W     GP1, 0x04000001              // DMA direction: FIFO
    E5WORDS
    W     DPCR, 0x07654B21             // enable channel 2
    W     MADR(2), 0x00002000
    W     BCR(2), 32
    W     CHCR(2), 0x01720101          // to the device, SyncMode 0, chopping, start
    move  $t3, $zero
    li    $t5, 0x00002000
    li    $t2, 100000
1:  lw    $t6, MADR(2)($s0)
    lw    $t1, CHCR(2)($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, 82
    srl   $t4, $t1, 24
    andi  $t4, $t4, 1
    beq   $t4, $zero, 2f
    nop
    beq   $t6, $t5, 1b                 // busy: count a MADR that has moved on
    nop
    b     1b
    addiu $t3, $t3, 1
2:  CHECK $t1, 0x00720101, 82
    sltu  $t3, $zero, $t3
    CHECK $t3, 1, 83
    R     $t1, MADR(2)
    CHECK $t1, 0x00002080, 84
    R     $t1, BCR(2)
    CHECK $t1, 0x00000000, 85
    IDLE  86
    W     GP1, 0x10000005              // the last offset command
    R     $t1, GP0
    CHECK $t1, 0x0000001F, 87

    //-----------------------------------------------------------------------------------
    // The slice interrupt mode (DICR bit 2): 32 blocks of one word to GP0; channel 2's
    // flag is set after the first block, so the CPU sees it while the channel is busy
    //-----------------------------------------------------------------------------------
    W     GP1, 0x04000002              // DMA direction: CPU to GP0
    E5WORDS
    W     DICR, 0x7F840004             // clear every flag; slice mode, enable and master
                                       // for channel 2
    W     MADR(2), 0x00002000
    W     BCR(2), 0x00200001
    W     CHCR(2), 0x01000201          // to the device, SyncMode 1, start
    move  $t3, $zero
    li    $t2, 100000
1:  lw    $t6, DICR($s0)
    lw    $t1, CHCR(2)($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, 88
    srl   $t4, $t1, 24
    andi  $t4, $t4, 1
    beq   $t4, $zero, 2f
    nop
    b     1b
    or    $t3, $t3, $t6                // busy: collect DICR
2:  CHECK $t1, 0x00000201, 88
    srl   $t3, $t3, 26
    andi  $t3, $t3, 1
    CHECK $t3, 1, 89
    R     $t1, DICR
    CHECK $t1, 0x84840004, 90
    R     $t1, MADR(2)
    CHECK $t1, 0x00002080, 91
    IDLE  92
    W     DICR, 0

    //-----------------------------------------------------------------------------------
    // Chopping on a channel without a device (channel 5, to RAM: zeros), started by bit
    // 28: after its first window it goes on with neither DREQ nor bit 28
    //-----------------------------------------------------------------------------------
    li    $s2, 0xA0006000
    RAMW  0, 0, 0x5A5A5A5A
    RAMW  0, 3, 0x5A5A5A5A
    RAMW  0, 7, 0x5A5A5A5A
    RAMW  0, 8, 0x5A5A5A5A
    W     DPCR, 0x07D54321             // enable channel 5
    W     MADR(5), 0x00006000
    W     BCR(5), 8
    W     CHCR(5), 0x11110100          // to RAM, SyncMode 0, chopping (2 words, 2 cycles)
    WAITCH 5, 93
    CHECK $t1, 0x00110100, 93
    R     $t1, MADR(5)
    CHECK $t1, 0x00006020, 94
    R     $t1, BCR(5)
    CHECK $t1, 0x00000000, 95
    RAMCHECK 0, 0x00000000, 96
    RAMCHECK 3, 0x00000000, 97
    RAMCHECK 7, 0x00000000, 98
    RAMCHECK 8, 0x5A5A5A5A, 99
    W     DPCR, 0x07654321
    W     I_STAT, 0
    W     GP1, 0x04000000

    END_TEST
