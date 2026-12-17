// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// spu_reverb.S - Gate 6: SPU reverb and the sound RAM interrupt
//
// Reverb: a 256-halfword buffer at the top of sound RAM (ESA FFC0h, so the buffer
// address wraps every 512 frames), every register set, voices 0 and 1 into it (EON)
// and voice 2 dry. The offsets place each write's data where a later read takes it
// before another write covers it (a comb or all-pass read between it and the next
// write below), so both inputs reach the output; one m register is 0 so "m - 2" wraps
// below the start and its data comes back through a read at the top. vRIN is -8000h.
// It runs with the master enable on, then through a key off, with the master enable
// off (reads only), muted, and after an ESA write moves the buffer. The trace
// comparison checks every audio sample (A records) against the reference model, so
// every reverb output is checked.
//
// Interrupt (IRQ9): capture writes (not counted with RAM_CTRL bits 3-2 clear, then
// counted), a 1DA8h transfer write, a voice's block, the reverb buffer; SPUSTAT bit 6
// and I_STAT bit 9, the acknowledge (SPUCNT bit 6 cleared), and no flag without SPUCNT
// bit 15.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define IO     0xBF801000           /* $s0 */
#define V(n, r) (0xC00 + 16 * (n) + (r))
#define I_STAT 0x070
#define SPUCNT 0xDAA
#define SPUSTAT 0xDAE
#define IRQA   0xDA4
#define RAMCTL 0xDAC
#define RV(k)  (0xDC0 + 2 * (k))

.macro PUT off, value
    li    $t0, \value
    sh    $t0, \off($s0)
.endm

// Read a halfword into $t1 (the trace compares it)
.macro PEEK off
    lhu   $t1, \off($s0)
    nop
.endm

.macro RAM value
    li    $t0, \value
    sh    $t0, 0xDA8($s0)
.endm

.macro BLOCK hdr, d1, d2, d3, d4, d5, d6, d7
    RAM \hdr
    RAM \d1
    RAM \d2
    RAM \d3
    RAM \d4
    RAM \d5
    RAM \d6
    RAM \d7
.endm

// Spin about \n x 4 clocks
.macro WAIT n
    li    $t3, \n
1:  addiu $t3, $t3, -1
    bne   $t3, $zero, 1b
    nop
.endm

// SPUSTAT bit 6 into $t1
.macro FLAG
    lhu   $t1, SPUSTAT($s0)
    nop
    andi  $t1, $t1, 0x40
.endm

// I_STAT bit 9 into $t1
.macro ISTAT9
    lw    $t1, I_STAT($s0)
    nop
    andi  $t1, $t1, 0x200
.endm

// Poll SPUSTAT bit 6 until set; fail with \id after about \n polls
.macro WAITFLAG n, id
    li    $t2, \n
1:  lhu   $t1, SPUSTAT($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, \id
    andi  $t1, $t1, 0x40
    beq   $t1, $zero, 1b
    nop
.endm

_start:
    li    $s0, IO
    PUT   I_STAT, 0
    // The reverb reads its buffer even with its master enable off: keep it at the top
    PUT   0xDA2, 0xFFC0             // ESA: 3FF00h halfwords, 256 of them

    //-----------------------------------------------------------------------------------
    // Capture writes: not counted while RAM_CTRL bits 3-2 are clear. IRQA 0010h is CD
    // left's capture at 80h, written in frame 64 (the capture position is the frame
    // count x 2, modulo 400h).
    //-----------------------------------------------------------------------------------
    PUT   IRQA, 0x0010
    PUT   SPUCNT, 0x8040            // enabled, interrupt enabled
    WAIT  14000                     // past frame 67 (fewer than 384 on either bench)
    FLAG
    CHECK $t1, 0, 1
    ISTAT9
    CHECK $t1, 0, 2
    // Counted with RAM_CTRL 4: IRQA 0061h (308h, frame 388; 300h, frame 384, is the
    // other half of its 16 bytes and must not count)
    PUT   RAMCTL, 0x0004
    PUT   IRQA, 0x0061
    WAITFLAG 200000, 3
    ISTAT9
    CHECK $t1, 0x200, 4
    PEEK  SPUSTAT
    PUT   SPUCNT, 0x8000            // acknowledge
    FLAG
    CHECK $t1, 0, 5
    PUT   I_STAT, 0

    //-----------------------------------------------------------------------------------
    // A transfer write raises the flag at once
    //-----------------------------------------------------------------------------------
    PUT   IRQA, 0x0300              // 1800h
    PUT   0xDA6, 0x02FF             // transfer address 17F8h
    PUT   SPUCNT, 0x8040
    RAM   0x1111                    // 17F8h-17FEh: no
    RAM   0x2222
    RAM   0x3333
    RAM   0x4444
    FLAG
    CHECK $t1, 0, 6
    RAM   0x5555                    // 1800h
    FLAG
    CHECK $t1, 0x40, 7
    ISTAT9
    CHECK $t1, 0x200, 8
    PUT   SPUCNT, 0x8000
    PUT   I_STAT, 0

    //-----------------------------------------------------------------------------------
    // Sound RAM: a looping square wave at 1000h, a looping ramp at 1010h, a looping
    // block at 1020h
    //-----------------------------------------------------------------------------------
    PUT   0xDA6, 0x0200
    BLOCK 0x0700, 0x7777, 0x7777, 0x7777, 0x8877, 0x8888, 0x8888, 0x8888
    BLOCK 0x0702, 0x3210, 0x7654, 0xBA98, 0xFEDC, 0x0123, 0x4567, 0x89AB
    BLOCK 0x0711, 0x1357, 0x2468, 0x9BDF, 0xACE0, 0x7531, 0x8642, 0x0F0F

    //-----------------------------------------------------------------------------------
    // Reverb registers
    //-----------------------------------------------------------------------------------
    // Writes (units of 4 halfwords): LSAME 62, RSAME 58, LDIFF 52, RDIFF 0, LAPF1 40,
    // RAPF1 34, LAPF2 28, RAPF2 22. Reads: 63 (RDIFF, wrapped), 61-59 (LSAME), 57-54
    // (RSAME), 51-45 (LDIFF), 37 (LAPF1), 31 (RAPF1), 26 (LAPF2), 20 (RAPF2).
    PUT   RV(0),  0x0003            // dAPF1
    PUT   RV(1),  0x0002            // dAPF2
    PUT   RV(2),  0x6000            // vIIR
    PUT   RV(3),  0x3000            // vCOMB1
    PUT   RV(4),  0xD800            // vCOMB2
    PUT   RV(5),  0x2000            // vCOMB3
    PUT   RV(6),  0xE800            // vCOMB4
    PUT   RV(7),  0x5800            // vWALL
    PUT   RV(8),  0x4000            // vAPF1
    PUT   RV(9),  0xC800            // vAPF2
    PUT   RV(10), 0x003E            // mLSAME
    PUT   RV(11), 0x003A            // mRSAME
    PUT   RV(12), 0x003D            // mLCOMB1
    PUT   RV(13), 0x0039            // mRCOMB1
    PUT   RV(14), 0x0038            // mLCOMB2
    PUT   RV(15), 0x003C            // mRCOMB2
    PUT   RV(16), 0x0031            // dLSAME
    PUT   RV(17), 0x0036            // dRSAME
    PUT   RV(18), 0x0034            // mLDIFF
    PUT   RV(19), 0x0000            // mRDIFF: "- 2" wraps below the start
    PUT   RV(20), 0x0033            // mLCOMB3
    PUT   RV(21), 0x003F            // mRCOMB3: mRDIFF's data, wrapped
    PUT   RV(22), 0x0032            // mLCOMB4
    PUT   RV(23), 0x002D            // mRCOMB4
    PUT   RV(24), 0x003B            // dLDIFF
    PUT   RV(25), 0x002F            // dRDIFF
    PUT   RV(26), 0x0028            // mLAPF1
    PUT   RV(27), 0x0022            // mRAPF1
    PUT   RV(28), 0x001C            // mLAPF2
    PUT   RV(29), 0x0016            // mRAPF2
    PUT   RV(30), 0x7FFF            // vLIN
    PUT   RV(31), 0x8000            // vRIN
    PUT   0xD84, 0x6000             // vLOUT
    PUT   0xD86, 0xA000             // vROUT
    PUT   0xD98, 0x0003             // EON: voices 0 and 1
    PEEK  RV(31)
    PEEK  0xD98

    // Voices: 0 the square wave, 1 the ramp (both into the reverb), 2 dry
    PUT   V(0, 0x0), 0x3000
    PUT   V(0, 0x2), 0x1800
    PUT   V(0, 0x4), 0x0C00
    PUT   V(0, 0x6), 0x0200
    PUT   V(0, 0x8), 0x00FF
    PUT   V(0, 0xA), 0x0005
    PUT   V(1, 0x0), 0x1000
    PUT   V(1, 0x2), 0x3800
    PUT   V(1, 0x4), 0x1600
    PUT   V(1, 0x6), 0x0202
    PUT   V(1, 0x8), 0x00FF
    PUT   V(1, 0xA), 0x0000
    PUT   V(2, 0x0), 0x0800
    PUT   V(2, 0x2), 0x0800
    PUT   V(2, 0x4), 0x0900
    PUT   V(2, 0x6), 0x0204
    PUT   V(2, 0x8), 0x00FF
    PUT   V(2, 0xA), 0x0000
    PUT   0xD80, 0x3FFF             // main volume
    PUT   0xD82, 0x3FFF
    PUT   SPUCNT, 0xC080            // enabled, unmuted, reverb master enable
    PUT   0xD88, 0x0007             // key on 0-2

    //-----------------------------------------------------------------------------------
    // A voice's block: IRQA at the square wave (1000h)
    //-----------------------------------------------------------------------------------
    PUT   IRQA, 0x0200
    PUT   SPUCNT, 0xC0C0
    WAITFLAG 20000, 10
    ISTAT9
    CHECK $t1, 0x200, 11
    PUT   SPUCNT, 0xC080
    PUT   I_STAT, 0
    WAIT  3000                      // the voice reads its block again: no flag
    FLAG
    CHECK $t1, 0, 12

    //-----------------------------------------------------------------------------------
    // The reverb buffer: IRQA FFF8h (7FFC0h, halfwords 3FFE0h-3FFE3h)
    //-----------------------------------------------------------------------------------
    PUT   IRQA, 0xFFF8
    PUT   SPUCNT, 0xC0C0
    WAITFLAG 40000, 13
    ISTAT9
    CHECK $t1, 0x200, 14
    PUT   SPUCNT, 0xC080
    PUT   I_STAT, 0

    WAIT  12000                     // the reverb builds up (past a buffer wrap)
    PEEK  0xDAE
    PUT   0xD8C, 0x0001             // key off voice 0: its tail
    WAIT  6000

    // SPUCNT bit 6 without bit 15: no flag (the voices stop; the reverb goes on)
    PUT   SPUCNT, 0x40C0
    WAIT  3000
    FLAG
    CHECK $t1, 0, 15
    ISTAT9
    CHECK $t1, 0, 16
    PUT   SPUCNT, 0xC080
    PUT   0xD88, 0x0006             // key on 1-2 again

    // Reverb master enable off: reads only
    WAIT  4000
    PUT   SPUCNT, 0xC000
    WAIT  6000
    // Muted: no new input, the master enable back on
    PUT   SPUCNT, 0x8080
    WAIT  6000
    PUT   SPUCNT, 0xC080
    WAIT  2000
    // ESA moves the buffer (to 3FE00h, 512 halfwords): the address starts there at once
    PUT   0xDA2, 0xFF80
    WAIT  3000

    END_TEST
