// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// spu_fifo.S - FEAT-040: the SPU's transfer FIFO, SPUSTAT's busy bit and 1DA8h reads
//
// ps1_spu's 32-halfword transfer FIFO between DMA4 and sound RAM (one halfword every 16
// clocks): DMA writes in blocks the FIFO's size, then read back through it in blocks
// smaller and larger than it fills; SPUSTAT read again and again while it works (bit 8,
// the DMA write request, with the FIFO empty; bit 9, the read request, with it full;
// bit 10, busy, while it moves data), so the trace comparison checks every value
// against the reference model; write data left in it when the mode goes back to Stop,
// still draining with bit 10 set; a 1DA8h write that waits for it; the sound RAM
// interrupt from a fill; and a CPU read of 1DA8h, FFFFh, which moves nothing.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

// Offsets from $s0 = 0xBF801000
#define I_STAT  0x070
#define MADR(n) (0x080 + 0x10 * (n))
#define BCR(n)  (0x084 + 0x10 * (n))
#define CHCR(n) (0x088 + 0x10 * (n))
#define DPCR    0x0F0
#define SPU_IRQA  0xDA4
#define SPU_TADDR 0xDA6
#define SPU_FIFO  0xDA8
#define SPU_CNT   0xDAA
#define SPU_STAT  0xDAE

// RAM areas (kseg1 views; physical 5000h, 5400h, 5600h)
#define SRC     0xA0005000
#define DST     0xA0005400
#define DST2    0xA0005600
#define WORD19  0x269083ED              /* the source's word 19 */

.macro W off, value
    li    $t0, \value
    sw    $t0, \off($s0)
.endm
.macro R reg, off
    lw    \reg, \off($s0)
    nop
.endm
.macro H off, value
    li    $t0, \value
    sh    $t0, \off($s0)
.endm
.macro RAMCHECK index, value, id
    lw    $t1, (4 * \index)($s2)
    nop
    CHECK $t1, \value, \id
.endm
// SPUSTAT bits 10-0 into \reg
.macro STAT reg
    lhu   \reg, SPU_STAT($s0)
    nop
    andi  \reg, \reg, 0x07FF
.endm
// Wait until SPUSTAT AND \mask equals \want; $t1 holds SPUSTAT. Clobbers $t2.
.macro SPUWAIT mask, want, id
    li    $t2, 100000
1:  lhu   $t1, SPU_STAT($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, \id
    andi  $t1, $t1, \mask
    li    $at, \want
    bne   $t1, $at, 1b
    nop
.endm
// Wait for channel 4's CHCR bit 24 to clear, ORing every SPUSTAT read meanwhile into
// $t6; $t1 holds CHCR. Clobbers $t2, $t4.
.macro WAIT4 id
    li    $t2, 100000
1:  lhu   $t4, SPU_STAT($s0)
    nop
    or    $t6, $t6, $t4
    lw    $t1, CHCR(4)($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, \id
    srl   $t4, $t1, 24
    andi  $t4, $t4, 1
    bne   $t4, $zero, 1b
    nop
.endm
// The source's words: w(0) = 13572468h, w(i + 1) = w(i) + 01030507h; $t3 the next one
.macro FIRST
    li    $t3, 0x13572468
.endm
.macro NEXT
    li    $at, 0x01030507
    addu  $t3, $t3, $at
.endm

_start:
    li    $s0, 0xBF801000
    W     DPCR, 0x076D4321             // enable channel 4
    W     I_STAT, 0

    //-----------------------------------------------------------------------------------
    // 1DA8h read: FFFFh, and the transfer address does not move
    //-----------------------------------------------------------------------------------
    H     SPU_TADDR, 0x0400            // 2000h
    H     SPU_CNT, 0x8010              // transfer mode 1: manual write
    lhu   $t1, SPU_FIFO($s0)
    nop
    CHECK $t1, 0xFFFF, 1
    H     SPU_FIFO, 0x1234             // 2000h
    H     SPU_FIFO, 0x5678             // 2002h: the read did not step the address
    STAT  $t1
    CHECK $t1, 0x0010, 2               // mode 1: no request, not busy

    //-----------------------------------------------------------------------------------
    // DMA write: 48 words in three blocks of 16 (each fills the FIFO), at 2008h
    //-----------------------------------------------------------------------------------
    li    $s2, SRC
    li    $t5, 48
    FIRST
1:  sw    $t3, 0($s2)
    NEXT
    addiu $t5, $t5, -1
    bne   $t5, $zero, 1b
    addiu $s2, $s2, 4
    H     SPU_TADDR, 0x0401            // 2008h
    H     SPU_CNT, 0x8020              // transfer mode 2: DMA write
    STAT  $t1
    CHECK $t1, 0x01A0, 3               // bits 7, 8 (request: the FIFO is empty), mode
    li    $t6, 0
    W     MADR(4), 0x00005000
    W     BCR(4), 0x00030010
    W     CHCR(4), 0x01000201          // SyncMode 1, from RAM
    WAIT4 4
    CHECK $t1, 0x00000201, 4
    andi  $t6, $t6, 0x0400             // busy was seen (the DMA takes the bus as soon
    CHECK $t6, 0x0400, 5               // as the request rises; the trace checks each read)
    SPUWAIT 0x0400, 0, 6               // the last block drains
    STAT  $t1
    CHECK $t1, 0x01A0, 7

    //-----------------------------------------------------------------------------------
    // Read back from 2000h through the FIFO: 50 words in five blocks of 10 (each DREQ
    // waits for the FIFO to fill again)
    //-----------------------------------------------------------------------------------
    H     SPU_CNT, 0x8000              // stop: no read data yet
    H     SPU_TADDR, 0x0400            // 2000h
    H     SPU_CNT, 0x8030              // transfer mode 3: the FIFO fills
    STAT  $t1
    CHECK $t1, 0x04B0, 8               // bits 7, 10 (busy), mode; no request yet
    SPUWAIT 0x0200, 0x0200, 9          // full: the read request
    STAT  $t1
    CHECK $t1, 0x02B0, 10              // bit 9, not busy
    li    $t6, 0
    W     MADR(4), 0x00005400
    W     BCR(4), 0x0005000A
    W     CHCR(4), 0x01000200          // SyncMode 1, to RAM
    WAIT4 11
    CHECK $t1, 0x00000200, 11
    andi  $t6, $t6, 0x0400             // busy was seen, refilling between blocks
    CHECK $t6, 0x0400, 12
    H     SPU_CNT, 0x8000              // stop: the read data go
    STAT  $t1
    CHECK $t1, 0x0000, 13
    li    $s2, DST
    RAMCHECK 0, 0x56781234, 14         // the two manual writes
    RAMCHECK 1, 0x00000000, 15         // 2004h, never written
    addiu $s2, $s2, 8
    li    $s3, SRC
    li    $t5, 48
1:  lw    $t1, 0($s2)
    lw    $t4, 0($s3)
    addiu $s2, $s2, 4
    addiu $s3, $s3, 4
    bne   $t1, $t4, fail
    addiu $k1, $zero, 16
    addiu $t5, $t5, -1
    bne   $t5, $zero, 1b
    nop

    //-----------------------------------------------------------------------------------
    // Stop with write data in the FIFO: it still drains, with bit 10 set
    //-----------------------------------------------------------------------------------
    H     SPU_TADDR, 0x0480            // 2400h
    H     SPU_CNT, 0x8020
    W     MADR(4), 0x00005000
    W     BCR(4), 0x00000008           // 8 words, SyncMode 0
    W     CHCR(4), 0x01000001
    li    $t6, 0
    WAIT4 17
    H     SPU_CNT, 0x8000              // stop at once
    STAT  $t1
    CHECK $t1, 0x0400, 18              // busy: the FIFO still drains
    SPUWAIT 0x0400, 0, 19
    STAT  $t1
    CHECK $t1, 0x0000, 20

    //-----------------------------------------------------------------------------------
    // A 1DA8h write waits for the FIFO's write data: it lands after them
    //-----------------------------------------------------------------------------------
    H     SPU_TADDR, 0x04A0            // 2500h
    H     SPU_CNT, 0x8020
    W     MADR(4), 0x00005010
    W     BCR(4), 0x00000010           // 16 words, a full FIFO: 2500h-251Fh, 512 clocks
    W     CHCR(4), 0x01000001
    li    $t2, 100000                  // CHCR only: the FIFO is still nearly full after
1:  lw    $t1, CHCR(4)($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, 21
    srl   $t4, $t1, 24
    andi  $t4, $t4, 1
    bne   $t4, $zero, 1b
    nop
    H     SPU_CNT, 0x8010              // manual write, the FIFO still draining
    H     SPU_FIFO, 0xBEEF             // at 2520h, once the 32 halfwords are in
    STAT  $t1
    CHECK $t1, 0x0010, 22              // so the FIFO is empty

    //-----------------------------------------------------------------------------------
    // Read 2400h-240Fh and 2500h-2513h back; the fill passing 2508h raises the sound RAM
    // interrupt
    //-----------------------------------------------------------------------------------
    H     SPU_CNT, 0x8000
    H     SPU_IRQA, 0x04A1             // 2508h
    H     SPU_TADDR, 0x0480            // 2400h
    H     SPU_CNT, 0x8030
    W     MADR(4), 0x00005600
    W     BCR(4), 0x00000004           // 4 words, SyncMode 0 (after DREQ: the FIFO full)
    W     CHCR(4), 0x01000000
    WAIT4 23
    H     SPU_CNT, 0x8000
    li    $s2, DST2
    RAMCHECK 0, 0x13572468, 24         // the source's first words
    RAMCHECK 3, 0x1660337D, 25
    STAT  $t1
    andi  $t1, $t1, 0x0040
    CHECK $t1, 0x0000, 26              // 2508h not reached yet with the interrupt off
    H     SPU_TADDR, 0x04A0            // 2500h
    H     SPU_CNT, 0x8070              // mode 3, the interrupt enabled
    SPUWAIT 0x0200, 0x0200, 27         // full: past 2508h
    STAT  $t1
    CHECK $t1, 0x02F0, 28              // bit 6: the interrupt
    R     $t1, I_STAT
    andi  $t1, $t1, 0x0200
    CHECK $t1, 0x0200, 29
    W     MADR(4), 0x00005640
    W     BCR(4), 0x00000011           // 17 words: more than the FIFO holds
    W     CHCR(4), 0x01000000
    WAIT4 30
    H     SPU_CNT, 0x8000              // stop, acknowledge
    W     I_STAT, 0
    li    $s2, 0xA0005640
    RAMCHECK 0, 0x17633884, 31         // the source's words 4-19 (from 5010h)
    RAMCHECK 15, WORD19, 32
    RAMCHECK 16, 0x0000BEEF, 33        // the 1DA8h write, after them
    STAT  $t1
    CHECK $t1, 0x0000, 34

    W     DPCR, 0x07654321
    END_TEST
