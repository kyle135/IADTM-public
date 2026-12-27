// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// ps1_zed_demo.S - the PS1 ZedBoard demo: a spinning textured cube, a tune with reverb
//
// Runs as the BIOS (from 0xBFC00000; tcl/ps7_program.tcl writes the binary to the
// BIOS's place in the DDR, 0120_0000h). Each frame:
//   * DMA channel 6 clears a 64-entry ordering table in main RAM.
//   * The CPU builds a rotation matrix from two angles (a sine table), and the GTE
//     rotates and projects the cube's eight corners (RTPT x 3).
//   * For each face, NCLIP drops it if it faces away and AVSZ4 gives its depth, the
//     ordering-table entry its packet goes into: a textured, Gouraud-shaded quad
//     (GP0 3Ch) lit by how squarely it faces the viewer and darker with depth.
//   * A shaded background (deepest entry) and four step bars (entry 0) join them.
//   * DMA channel 2 sends the list to the GPU (SyncMode 2), into a buffer not on
//     show; at the next vblank (I_STAT bit 0, polled) it goes on show (GP1 05h).
// Three frame buffers, (0, 0), (320, 0) and (640, 0), 320 x 240 each: the VGA scan-out
// runs on its own clock and takes a new display start only at the end of its frame, so
// it may still be showing the previous buffer for up to a frame after the swap; the
// buffer drawn next is the one shown two swaps ago. The texture is 64 x 64 at 4 bits
// (a check, rings in the middle, a light border), built by the CPU at start and
// written to VRAM (960, 0) with GP0 A0h; each face has its own 16-colour palette at
// (960, 64 + face).
//
// The tune: a four-chord arpeggio (C, Am, F, G), four steps a chord, on two SPU voices
// playing one looping ADPCM square-wave block: voice 0 the arpeggio, voice 1 the chord's
// bass note, both into the reverb (a 16 KB buffer at the top of sound RAM, cleared
// first: the DDR holds garbage at power-on). The main volume is low (1000h). Steps
// are counted in vblanks, so the tempo follows the video timing. Each step lights its
// bar; each chord colours the background's lower edge.
//
// The controller ports are read once a frame. A pad's twelve buttons show as a row of
// squares at the top, lit while pressed, in the order they sit on the pad: L1, left, up,
// down, right, select, start, square, triangle, cross, circle, R1 (port 2's row is under
// port 1's; an empty port has none). The D-pad of either turns the cube that way in place
// of its own spin, Cross holds it still and Start puts it back to its first position.
//
// Pitches: SPU pitch = f x 28 x 4096 / fs for the 28-sample block, with the board's
// fs = 33.854 MHz / 768 = 44,081 Hz (ps1_zedboard_clk; a PS1's is 44,100 Hz). Equal
// temperament, A4 = 440 Hz.
//---------------------------------------------------------------------------------------
#define IO      0xBF801000          /* $s0 */
#define GP0     0x810
#define GP1     0x814
#define ISTAT   0x070
#define KON     0xD88
#define KOFF    0xD8C
#define V(n, r) (0xC00 + 16 * (n) + (r))
#define RV(k)   (0xDC0 + 2 * (k))
#define XY(x, y) (((y) << 16) | (x))
#define MADR(n) (0x080 + 16 * (n))
#define BCR(n)  (0x084 + 16 * (n))
#define CHCR(n) (0x088 + 16 * (n))
#define DPCR    0x0F0
#define FRAMES  10                  /* vblanks a step */
#define GATE    7                   /* vblanks before the key off */
#define DIM     0x00404040
#define LIT     0x0030E0F0          /* GP0 colours are 0xBBGGRR */
#define TOP     0x00401008          /* the background's upper edge */

// The controller ports
#define JDATA   0x040
#define JSTAT   0x044
#define JMODE   0x048
#define JCTRL   0x04A
#define JBAUD   0x04E
#define JPORT   0x1003              /* TXEN, select port 1, /ACK interrupt; + 2000h: port 2 */
#define B_START 0x0008              /* a pad's bits, pressed = 1 */
#define B_UP    0x0010
#define B_RIGHT 0x0020
#define B_DOWN  0x0040
#define B_LEFT  0x0080
#define B_CROSS 0x4000
#define TURN    3                   /* steering speed, 1/256 turns a frame */

// Main RAM (kseg1, uncached), and the physical addresses DMA uses
#define PADS    0xA0006000          /* each port's buttons, or -1: empty */
#define VERT    0xA0007000          /* SXY[9] at +0, SZ[9] at +48, light[6] at +96 */
#define OT      0xA0008000          /* 64 entries */
#define OTN     64
#define OT_LAST (0x00008000 + 4 * (OTN - 1))
#define PKT     0xA0009000          /* this frame's packets */

// The cube and the view
#define S       0x140               /* half the cube's side */
#define ZDIST   0x500               /* its centre's depth */
#define ZMID    0x500               /* depth of normal brightness */
#define HPROJ   200                 /* projection distance */
#define ZSF4    30                  /* OTZ = 30 x (four SZ) >> 12: 21 to 54 */
#define TPAGE   0x000F              /* texture page (960, 0), 4-bit */
#define CLUT0   ((64 << 6) | (960 >> 4))    /* face 0's palette at (960, 64) */

    .set noreorder
    .set noat
    .text
    .globl _start

.macro PUT off, value
    li    $t0, \value
    sh    $t0, \off($s0)
.endm

.macro PUTW off, value
    li    $t0, \value
    sw    $t0, \off($s0)
.endm

.macro GP0W value
    li    $t0, \value
    sw    $t0, GP0($s0)
.endm

.macro GP1W value
    li    $t0, \value
    sw    $t0, GP1($s0)
.endm

// Wait for GPUSTAT bit 26 (ready for a command)
.macro GPUIDLE
1:  lw    $t1, GP1($s0)
    nop
    srl   $t1, $t1, 26
    andi  $t1, $t1, 1
    beq   $t1, $zero, 1b
    nop
.endm

// Wait for a DMA channel's CHCR bit 24 (busy) to clear
.macro DMAWAIT n
1:  lw    $t1, CHCR(\n)($s0)
    nop
    srl   $t1, $t1, 24
    andi  $t1, $t1, 1
    bne   $t1, $zero, 1b
    nop
.endm

// A halfword to sound RAM at the transfer address
.macro RAM value
    li    $t0, \value
    sh    $t0, 0xDA8($s0)
.endm

// \rd = (\rs x \rt) >> 12, in 4.12 (the nop keeps the next mult two after mflo)
.macro MUL12 rd, rs, rt
    mult  \rs, \rt
    mflo  \rd
    sra   \rd, \rd, 12
    nop
.endm

// A GTE command
.macro GTE fields
    .word 0x4A000000 | (\fields)
.endm

// A vertex colour, grey, from its depth \sz and the face's brightness $v1:
// \dst = c x 010101h, c = $v1 + (ZMID - \sz) / 16 clamped to 10h-F0h. Uses $at.
.macro VCOL dst, sz
    li    $at, ZMID
    subu  $at, $at, \sz
    sra   $at, $at, 4
    addu  $at, $at, $v1
    slti  \dst, $at, 0x10
    beq   \dst, $zero, 1f
    slti  \dst, $at, 0xF1
    li    $at, 0x10
    li    \dst, 1
1:  bne   \dst, $zero, 2f
    nop
    li    $at, 0xF0
2:  sll   \dst, $at, 8
    or    \dst, \dst, $at
    sll   \dst, \dst, 8
    or    \dst, \dst, $at
.endm

_start:
    li    $s0, IO
    li    $t0, 0x40400000           // CU2 (the GTE), BEV
    mtc0  $t0, $12
    nop

    //-----------------------------------------------------------------------------------
    // The GPU: 320 x 240, display off until the first frame is drawn
    //-----------------------------------------------------------------------------------
    GP1W  0x00000000                // reset (display off)
    GP1W  0x08000001                // 320 x 240, NTSC, 15-bit
    GP1W  0x05000000                // display start (0, 0)
    GP1W  0x04000002                // DMA direction: CPU to GP0
    GP0W  0xE1000200                // dither

    // The texture: 16 halfwords x 64 rows at (960, 0), eight texels a word
    GPUIDLE
    GP0W  0xA0000000
    GP0W  XY(960, 0)
    GP0W  XY(16, 64)
    li    $a1, 0                    // y
tex_y:
    li    $a2, 0                    // x of the word's first texel
tex_x:
    li    $a3, 0                    // texel in the word
    li    $v1, 0
tex_k:
    jal   texel
    addu  $a0, $a2, $a3
    sll   $t0, $a3, 2
    sllv  $v0, $v0, $t0
    or    $v1, $v1, $v0
    addiu $a3, $a3, 1
    slti  $t0, $a3, 8
    bne   $t0, $zero, tex_k
    nop
    sw    $v1, GP0($s0)
    addiu $a2, $a2, 8
    slti  $t0, $a2, 64
    bne   $t0, $zero, tex_x
    nop
    addiu $a1, $a1, 1
    slti  $t0, $a1, 64
    bne   $t0, $zero, tex_y
    nop

    // The palettes: 16 x 6 at (960, 64)
    GPUIDLE
    GP0W  0xA0000000
    GP0W  XY(960, 64)
    GP0W  XY(16, 6)
    la    $t2, clut
    li    $t3, 48
1:  lw    $t0, 0($t2)
    addiu $t2, $t2, 4
    addiu $t3, $t3, -1
    bne   $t3, $zero, 1b
    sw    $t0, GP0($s0)

    //-----------------------------------------------------------------------------------
    // The GTE: screen centre (160, 120), projection distance, AVSZ4's scale
    //-----------------------------------------------------------------------------------
    li    $t0, 160 << 16
    ctc2  $t0, $24                  // OFX
    li    $t0, 120 << 16
    ctc2  $t0, $25                  // OFY
    li    $t0, HPROJ
    ctc2  $t0, $26                  // H
    li    $t0, ZSF4
    ctc2  $t0, $30                  // ZSF4
    ctc2  $zero, $5                 // TRX

    //-----------------------------------------------------------------------------------
    // The SPU: one looping square-wave block at 1000h, two voices on it, reverb
    //-----------------------------------------------------------------------------------
    PUT   0xDAA, 0xC000             // SPUCNT: enabled, unmuted (reverb writes off)
    PUT   0xD80, 0x1000             // main volume: low
    PUT   0xD82, 0x1000
    PUT   0xDA6, 0x0200             // transfer address 1000h
    RAM   0x0701                    // loop start, end + repeat; filter 0, shift 1
    RAM   0x7777                    // 14 samples of +7, 14 of -7
    RAM   0x7777
    RAM   0x7777
    RAM   0x9977
    RAM   0x9999
    RAM   0x9999
    RAM   0x9999
    // The reverb buffer: 7C000h-7FFFFh (ESA F800h, 2000h halfwords), cleared
    PUT   0xDA2, 0xF800
    PUT   0xDA6, 0xF800
    li    $t3, 0x2000
1:  addiu $t3, $t3, -1
    bne   $t3, $zero, 1b
    sh    $zero, 0xDA8($s0)
    // Offsets in 8-byte units. Writes: LSAME 7F0h, RSAME 6F0h, LDIFF 5F0h, RDIFF 4F0h,
    // LAPF1 3F0h, RAPF1 2F0h, LAPF2 1F0h, RAPF2 0F0h; each one's reads lie between it
    // and the next below, so every value written is read (20-45 ms later) before it is
    // written over.
    PUT   RV(0),  0x0080            // dAPF1
    PUT   RV(1),  0x0060            // dAPF2
    PUT   RV(2),  0x6000            // vIIR
    PUT   RV(3),  0x5000            // vCOMB1
    PUT   RV(4),  0xC800            // vCOMB2
    PUT   RV(5),  0x3800            // vCOMB3
    PUT   RV(6),  0xD000            // vCOMB4
    PUT   RV(7),  0x4000            // vWALL
    PUT   RV(8),  0x5000            // vAPF1
    PUT   RV(9),  0xB000            // vAPF2
    PUT   RV(10), 0x07F0            // mLSAME
    PUT   RV(11), 0x06F0            // mRSAME
    PUT   RV(12), 0x0780            // mLCOMB1
    PUT   RV(13), 0x06A0            // mRCOMB1
    PUT   RV(14), 0x0640            // mLCOMB2
    PUT   RV(15), 0x0700            // mRCOMB2
    PUT   RV(16), 0x0740            // dLSAME
    PUT   RV(17), 0x0660            // dRSAME
    PUT   RV(18), 0x05F0            // mLDIFF
    PUT   RV(19), 0x04F0            // mRDIFF
    PUT   RV(20), 0x05A0            // mLCOMB3
    PUT   RV(21), 0x04A0            // mRCOMB3
    PUT   RV(22), 0x0430            // mLCOMB4
    PUT   RV(23), 0x0530            // mRCOMB4
    PUT   RV(24), 0x0560            // dLDIFF
    PUT   RV(25), 0x0460            // dRDIFF
    PUT   RV(26), 0x03F0            // mLAPF1
    PUT   RV(27), 0x02F0            // mRAPF1
    PUT   RV(28), 0x01F0            // mLAPF2
    PUT   RV(29), 0x00F0            // mRAPF2
    PUT   RV(30), 0x5000            // vLIN
    PUT   RV(31), 0x5000            // vRIN
    PUT   0xD84, 0x2800             // vLOUT
    PUT   0xD86, 0x2800             // vROUT
    PUT   0xD98, 0x0003             // EON: voices 0 and 1
    PUT   V(0, 0x0), 0x1800         // voice 0: the arpeggio
    PUT   V(0, 0x2), 0x1800
    PUT   V(0, 0x6), 0x0200         // start address 1000h
    PUT   V(0, 0x8), 0x1F6A         // attack linear 1Fh, decay 6, sustain level Ah
    PUT   V(0, 0xA), 0xD40B         // sustain exponential decrease 50h, release linear 0Bh
    PUT   V(1, 0x0), 0x1400         // voice 1: the bass
    PUT   V(1, 0x2), 0x1400
    PUT   V(1, 0x6), 0x0200
    PUT   V(1, 0x8), 0x1F6F
    PUT   V(1, 0xA), 0xD40E
    PUT   0xDAA, 0xC080             // reverb writes on

    //-----------------------------------------------------------------------------------
    // DMA: channels 2 (GPU) and 6 (ordering-table clear) enabled
    //-----------------------------------------------------------------------------------
    PUTW  DPCR, 0x0F654B21

    //-----------------------------------------------------------------------------------
    // The controller ports: reset, then 8 bits at 250 kHz
    //-----------------------------------------------------------------------------------
    PUT   JCTRL, 0x0040
    PUT   JMODE, 0x000D
    PUT   JBAUD, 0x0088
    li    $t1, PADS
    li    $t0, -1
    sw    $t0, 0($t1)
    sw    $t0, 4($t1)

    move  $s1, $zero                // the tune's step, 0-15
    move  $s2, $zero                // vblanks into the step
    move  $s3, $zero                // angle about x (256 a turn)
    move  $s4, $zero                // angle about y
    move  $s5, $zero                // the buffer being drawn: x = 0, 320 or 640
    move  $s7, $zero                // frames

frame:
    // The ordering table: OT[i] links to OT[i - 1], OT[0] ends the list
    PUTW  MADR(6), OT_LAST
    PUTW  BCR(6), OTN
    PUTW  CHCR(6), 0x11000002
    DMAWAIT 6

    //-----------------------------------------------------------------------------------
    // The rotation: R = Ry(b) Rx(a) =
    //   [ cb   sb sa   sb ca ]
    //   [ 0    ca      -sa   ]
    //   [ -sb  cb sa   cb ca ]
    //-----------------------------------------------------------------------------------
    la    $t9, sintab
    andi  $t0, $s3, 255
    sll   $t0, $t0, 1
    addu  $t0, $t0, $t9
    lh    $a0, 0($t0)               // sa
    addiu $t0, $s3, 64
    andi  $t0, $t0, 255
    sll   $t0, $t0, 1
    addu  $t0, $t0, $t9
    lh    $a1, 0($t0)               // ca
    andi  $t0, $s4, 255
    sll   $t0, $t0, 1
    addu  $t0, $t0, $t9
    lh    $a2, 0($t0)               // sb
    addiu $t0, $s4, 64
    andi  $t0, $t0, 255
    sll   $t0, $t0, 1
    addu  $t0, $t0, $t9
    lh    $a3, 0($t0)               // cb
    nop
    MUL12 $t4, $a2, $a0             // R12 = sb sa
    MUL12 $t5, $a2, $a1             // R13 = sb ca
    MUL12 $t6, $a3, $a0             // R32 = cb sa
    MUL12 $t7, $a3, $a1             // R33 = cb ca
    andi  $t0, $a3, 0xFFFF          // R11 | R12
    sll   $t1, $t4, 16
    or    $t0, $t0, $t1
    ctc2  $t0, $0
    andi  $t0, $t5, 0xFFFF          // R13 | R21 = 0
    ctc2  $t0, $1
    andi  $t0, $a1, 0xFFFF          // R22 | R23
    subu  $t1, $zero, $a0
    sll   $t1, $t1, 16
    or    $t0, $t0, $t1
    ctc2  $t0, $2
    subu  $t0, $zero, $a2           // R31 | R32
    andi  $t0, $t0, 0xFFFF
    sll   $t1, $t6, 16
    or    $t0, $t0, $t1
    ctc2  $t0, $3
    ctc2  $t7, $4                   // R33
    // Each face's light: minus its turned normal's z (faces -Z, +Z, +X, -X, +Y, -Y)
    li    $t9, VERT
    sw    $t7, 96($t9)              // -Z: R33
    subu  $t0, $zero, $t7
    sw    $t0, 100($t9)             // +Z: -R33
    sw    $a2, 104($t9)             // +X: -R31 = sb
    subu  $t0, $zero, $a2
    sw    $t0, 108($t9)             // -X: -sb
    subu  $t0, $zero, $t6
    sw    $t0, 112($t9)             // +Y: -R32
    sw    $t6, 116($t9)             // -Y: R32
    // The translation: a slow bob up and down
    sll   $t0, $s7, 1
    andi  $t0, $t0, 255
    sll   $t0, $t0, 1
    la    $t1, sintab
    addu  $t0, $t0, $t1
    lh    $t0, 0($t0)
    nop
    sra   $t0, $t0, 7               // +/- 32
    ctc2  $t0, $6                   // TRY
    li    $t0, ZDIST
    ctc2  $t0, $7                   // TRZ

    //-----------------------------------------------------------------------------------
    // The corners: three RTPTs (the last repeats corner 7)
    //-----------------------------------------------------------------------------------
    la    $t8, cube
    li    $v0, 3
corner:
    lw    $t0, 0($t8)
    lw    $t1, 4($t8)
    lw    $t2, 8($t8)
    lw    $t3, 12($t8)
    lw    $t4, 16($t8)
    lw    $t5, 20($t8)
    mtc2  $t0, $0                   // VXY0, VZ0, VXY1, VZ1, VXY2, VZ2
    mtc2  $t1, $1
    mtc2  $t2, $2
    mtc2  $t3, $3
    mtc2  $t4, $4
    mtc2  $t5, $5
    nop
    nop
    GTE   (1 << 19) | 0x30          // RTPT, sf = 1
    mfc2  $t0, $12                  // SXY0-2
    mfc2  $t1, $13
    mfc2  $t2, $14
    mfc2  $t3, $17                  // SZ1-3
    mfc2  $t4, $18
    mfc2  $t5, $19
    sw    $t0, 0($t9)
    sw    $t1, 4($t9)
    sw    $t2, 8($t9)
    sw    $t3, 48($t9)
    sw    $t4, 52($t9)
    sw    $t5, 56($t9)
    addiu $t9, $t9, 12
    addiu $t8, $t8, 24
    addiu $v0, $v0, -1
    bne   $v0, $zero, corner
    nop

    //-----------------------------------------------------------------------------------
    // The background (OT[63]): navy above, the chord's colour (dimmed) below
    //-----------------------------------------------------------------------------------
    li    $s6, PKT
    srl   $t0, $s1, 2
    sll   $t0, $t0, 2
    la    $t1, colour
    addu  $t1, $t1, $t0
    lw    $t2, 0($t1)
    li    $t3, 0x007F7F7F
    srl   $t2, $t2, 1
    and   $t2, $t2, $t3             // the lower edge
    li    $t0, 0x38000000 | TOP
    sw    $t0, 4($s6)
    li    $t0, XY(0, 0)
    sw    $t0, 8($s6)
    li    $t0, TOP
    sw    $t0, 12($s6)
    li    $t0, XY(320, 0)
    sw    $t0, 16($s6)
    sw    $t2, 20($s6)
    li    $t0, XY(0, 240)
    sw    $t0, 24($s6)
    sw    $t2, 28($s6)
    li    $t0, XY(320, 240)
    sw    $t0, 32($s6)
    li    $a0, OTN - 1
    jal   link
    li    $a1, 8

    //-----------------------------------------------------------------------------------
    // The faces
    //-----------------------------------------------------------------------------------
    la    $t8, faces
    li    $t9, VERT
    move  $fp, $zero
face:
    lbu   $t0, 0($t8)               // its corners: top left, top right, bottom left,
    lbu   $t1, 1($t8)               // bottom right, seen from outside
    lbu   $t2, 2($t8)
    lbu   $t3, 3($t8)
    sll   $t0, $t0, 2
    sll   $t1, $t1, 2
    sll   $t2, $t2, 2
    sll   $t3, $t3, 2
    addu  $t0, $t0, $t9
    addu  $t1, $t1, $t9
    addu  $t2, $t2, $t9
    addu  $t3, $t3, $t9
    lw    $a0, 0($t0)               // SXY of each
    lw    $a1, 0($t1)
    lw    $a2, 0($t2)
    lw    $a3, 0($t3)
    mtc2  $a0, $12
    mtc2  $a1, $13
    mtc2  $a2, $14
    nop
    nop
    GTE   0x06                      // NCLIP
    mfc2  $t4, $24                  // MAC0
    nop
    blez  $t4, next_face            // facing away (or edge on)
    nop
    // Brightness: 40h + 60h x light
    sll   $t4, $fp, 2
    addu  $t4, $t4, $t9
    lw    $v1, 96($t4)
    li    $t4, 0x60
    mult  $v1, $t4
    mflo  $v1
    sra   $v1, $v1, 12
    addiu $v1, $v1, 0x40
    // Depth: AVSZ4 of the four SZ, clamped to OT[1]-OT[62]
    lw    $t4, 48($t0)
    lw    $t5, 48($t1)
    lw    $t6, 48($t2)
    lw    $t7, 48($t3)
    mtc2  $t4, $16
    mtc2  $t5, $17
    mtc2  $t6, $18
    mtc2  $t7, $19
    nop
    nop
    GTE   0x2E                      // AVSZ4
    mfc2  $v0, $7                   // OTZ
    nop
    bne   $v0, $zero, 1f
    slti  $at, $v0, OTN - 1
    li    $v0, 1
1:  bne   $at, $zero, 2f
    nop
    li    $v0, OTN - 2
2:
    VCOL  $t0, $t4                  // the corners' colours
    VCOL  $t1, $t5
    VCOL  $t2, $t6
    VCOL  $t3, $t7
    // GP0 3Ch: shaded, textured, four-point
    lui   $at, 0x3C00
    or    $t0, $t0, $at
    sw    $t0, 4($s6)
    sw    $a0, 8($s6)
    sll   $t4, $fp, 6               // this face's palette, U 0 V 0
    addiu $t4, $t4, CLUT0
    sll   $t4, $t4, 16
    sw    $t4, 12($s6)
    sw    $t1, 16($s6)
    sw    $a1, 20($s6)
    li    $t4, (TPAGE << 16) | 0x003F       // the page, U 63 V 0
    sw    $t4, 24($s6)
    sw    $t2, 28($s6)
    sw    $a2, 32($s6)
    li    $t4, 0x3F00               // U 0 V 63
    sw    $t4, 36($s6)
    sw    $t3, 40($s6)
    sw    $a3, 44($s6)
    li    $t4, 0x3F3F               // U 63 V 63
    sw    $t4, 48($s6)
    move  $a0, $v0
    jal   link
    li    $a1, 12
next_face:
    addiu $t8, $t8, 4
    addiu $fp, $fp, 1
    slti  $t4, $fp, 6
    bne   $t4, $zero, face
    nop

    //-----------------------------------------------------------------------------------
    // The step bars (OT[0], drawn last): GP0 60h rectangles
    //-----------------------------------------------------------------------------------
    move  $t5, $zero
    addiu $t6, $s6, 4
    andi  $t7, $s1, 3
bar:
    li    $t0, DIM
    bne   $t5, $t7, 1f
    nop
    li    $t0, LIT
1:  lui   $at, 0x6000
    or    $t0, $t0, $at
    sw    $t0, 0($t6)
    sll   $t1, $t5, 6               // x = 32 + 64 x i, y = 208
    addiu $t1, $t1, 32
    lui   $at, 208
    or    $t1, $t1, $at
    sw    $t1, 4($t6)
    li    $t1, XY(48, 16)
    sw    $t1, 8($t6)
    addiu $t6, $t6, 12
    addiu $t5, $t5, 1
    slti  $t1, $t5, 4
    bne   $t1, $zero, bar
    nop
    move  $a0, $zero
    jal   link
    li    $a1, 12

    //-----------------------------------------------------------------------------------
    // Each pad's buttons, also in OT[0]: 12 squares a port
    //-----------------------------------------------------------------------------------
    li    $t9, PADS
    li    $t8, 16                   // y
row:
    lw    $t4, 0($t9)
    nop
    bltz  $t4, row_next             // nothing in this port
    nop
    move  $t5, $zero
    addiu $t6, $s6, 4
    li    $t7, 30                   // x
square:
    la    $t0, rowbits
    addu  $t0, $t0, $t5
    lbu   $t0, 0($t0)
    nop
    srlv  $t0, $t4, $t0
    andi  $t0, $t0, 1
    li    $t1, DIM
    beq   $t0, $zero, 1f
    nop
    li    $t1, LIT
1:  lui   $at, 0x6000
    or    $t1, $t1, $at
    sw    $t1, 0($t6)
    sll   $t1, $t8, 16
    or    $t1, $t1, $t7
    sw    $t1, 4($t6)
    li    $t1, XY(16, 10)
    sw    $t1, 8($t6)
    addiu $t6, $t6, 12
    addiu $t7, $t7, 22
    addiu $t5, $t5, 1
    slti  $t1, $t5, 12
    bne   $t1, $zero, square
    nop
    move  $a0, $zero
    jal   link
    li    $a1, 36
row_next:
    addiu $t9, $t9, 4
    addiu $t8, $t8, 14
    slti  $t1, $t8, 40
    bne   $t1, $zero, row
    nop

    //-----------------------------------------------------------------------------------
    // Draw: the area and offset of the buffer not on show, then the list by DMA
    //-----------------------------------------------------------------------------------
    GPUIDLE
    lui   $t0, 0xE300               // drawing area top left (x, 0)
    or    $t0, $t0, $s5
    sw    $t0, GP0($s0)
    li    $t0, 0xE4000000 | (239 << 10) | 319
    addu  $t0, $t0, $s5             // bottom right (x + 319, 239)
    sw    $t0, GP0($s0)
    lui   $t0, 0xE500               // offset (x, 0)
    or    $t0, $t0, $s5
    sw    $t0, GP0($s0)
    PUTW  MADR(2), OT_LAST
    PUTW  BCR(2), 0
    PUTW  CHCR(2), 0x01000401       // SyncMode 2 (linked list), from RAM, start
    DMAWAIT 2
    GPUIDLE

    //-----------------------------------------------------------------------------------
    // At the vblank: show it, step the tune, turn the cube
    //-----------------------------------------------------------------------------------
    jal   vblank
    nop
    lui   $t0, 0x0500               // display start (x, 0)
    or    $t0, $t0, $s5
    sw    $t0, GP1($s0)
    GP1W  0x03000000                // display on
    jal   tune
    nop
    addiu $s5, $s5, 320             // the next buffer
    li    $t0, 960
    bne   $s5, $t0, 1f
    nop
    move  $s5, $zero
1:
    // The pads, then the cube: steered, held, or its own spin
    li    $a2, PADS
    jal   readpad
    li    $a3, JPORT
    li    $a2, PADS + 4
    jal   readpad
    li    $a3, JPORT + 0x2000
    li    $t9, PADS
    lw    $t0, 0($t9)
    lw    $t1, 4($t9)
    nop
    bgez  $t0, 1f                   // an empty port presses nothing
    nop
    move  $t0, $zero
1:  bgez  $t1, 2f
    nop
    move  $t1, $zero
2:  or    $t0, $t0, $t1
    andi  $t1, $t0, B_UP | B_RIGHT | B_DOWN | B_LEFT | B_CROSS
    bne   $t1, $zero, 1f
    nop
    addiu $s3, $s3, 1
    addiu $s4, $s4, 2
1:  andi  $t1, $t0, B_UP
    beq   $t1, $zero, 1f
    nop
    addiu $s3, $s3, -TURN
1:  andi  $t1, $t0, B_DOWN
    beq   $t1, $zero, 1f
    nop
    addiu $s3, $s3, TURN
1:  andi  $t1, $t0, B_RIGHT
    beq   $t1, $zero, 1f
    nop
    addiu $s4, $s4, -TURN
1:  andi  $t1, $t0, B_LEFT
    beq   $t1, $zero, 1f
    nop
    addiu $s4, $s4, TURN
1:  andi  $t1, $t0, B_START
    beq   $t1, $zero, 1f
    nop
    move  $s3, $zero
    move  $s4, $zero
1:  b     frame
    addiu $s7, $s7, 1

//---------------------------------------------------------------------------------------
// Read one controller port ($a3: its JOY_CTRL value) into the word at $a2: the buttons,
// pressed = 1, or -1 without a digital pad (ID 5A41h). The bytes 01 42 00 00 00 go out,
// each but the first after the pad's /ACK, which sets JOY_STAT bit 9. The waits are
// counted, so an empty or odd port costs a fraction of a millisecond. Clobbers $t0-$t5.
//---------------------------------------------------------------------------------------
readpad:
    sh    $a3, JCTRL($s0)           // select the port
    li    $t0, 16                   // let the pad notice
1:  addiu $t0, $t0, -1
    bne   $t0, $zero, 1b
    nop
    la    $t5, padcmd
    move  $t4, $zero                // the last four answers, the newest in the top byte
    li    $t3, 5                    // bytes to go
padbyte:
    ori   $t0, $a3, 0x10
    sh    $t0, JCTRL($s0)           // clear bit 9
    lbu   $t0, 0($t5)
    addiu $t5, $t5, 1
    sb    $t0, JDATA($s0)
    li    $t2, 200
1:  lw    $t0, JSTAT($s0)           // wait for the answer (32 us)
    addiu $t2, $t2, -1
    andi  $t0, $t0, 2
    bne   $t0, $zero, 2f
    nop
    bne   $t2, $zero, 1b
    nop
2:  lbu   $t0, JDATA($s0)
    addiu $t3, $t3, -1
    srl   $t4, $t4, 8
    sll   $t0, $t0, 24
    beq   $t3, $zero, padend        // the last byte has no /ACK
    or    $t4, $t4, $t0
    li    $t2, 50
1:  lw    $t0, JSTAT($s0)           // wait for /ACK
    addiu $t2, $t2, -1
    andi  $t0, $t0, 0x200
    bne   $t0, $zero, padbyte
    nop
    bne   $t2, $zero, 1b
    nop
padnone:
    li    $t4, -1
    b     padstore
    nop
padend:
    andi  $t0, $t4, 0xFFFF
    li    $t1, 0x5A41
    bne   $t0, $t1, padnone
    nop
    srl   $t4, $t4, 16
    xori  $t4, $t4, 0xFFFF
padstore:
    sh    $zero, JCTRL($s0)         // let go of the port
    jr    $ra
    sw    $t4, 0($a2)

//---------------------------------------------------------------------------------------
// Link the packet at $s6 ($a1 words after its tag) into OT[$a0], then step $s6 past it.
// Clobbers $t0-$t3.
//---------------------------------------------------------------------------------------
link:
    li    $t0, OT
    sll   $t1, $a0, 2
    addu  $t0, $t0, $t1
    lw    $t1, 0($t0)               // the entry's link
    lui   $t2, 0x00FF
    ori   $t2, $t2, 0xFFFF
    and   $t1, $t1, $t2
    sll   $t3, $a1, 24
    or    $t1, $t1, $t3
    sw    $t1, 0($s6)               // tag: length, then the old link
    and   $t3, $s6, $t2
    sw    $t3, 0($t0)               // the entry now links to the packet
    sll   $t3, $a1, 2
    addiu $t3, $t3, 4
    jr    $ra
    addu  $s6, $s6, $t3

//---------------------------------------------------------------------------------------
// One vblank of the tune. Clobbers $t0-$t5.
//---------------------------------------------------------------------------------------
tune:
    bne   $s2, $zero, 3f            // not a step's first vblank
    nop
    la    $t2, melody               // voice 0's pitch
    sll   $t3, $s1, 1
    addu  $t2, $t2, $t3
    lhu   $t4, 0($t2)
    nop
    sh    $t4, V(0, 0x4)($s0)
    andi  $t5, $s1, 3
    bne   $t5, $zero, 2f            // not a chord's first step
    li    $t0, 1                    // key on mask: voice 0
    srl   $t5, $s1, 2               // the chord's bass pitch
    la    $t2, bass
    sll   $t3, $t5, 1
    addu  $t2, $t2, $t3
    lhu   $t4, 0($t2)
    nop
    sh    $t4, V(1, 0x4)($s0)
    li    $t0, 3                    // key on mask: voices 0 and 1
2:  sh    $t0, KON($s0)
3:  li    $t0, GATE
    bne   $s2, $t0, 5f
    nop
    andi  $t5, $s1, 3               // key off: voice 0, and voice 1 at a chord's end
    xori  $t5, $t5, 3
    bne   $t5, $zero, 4f
    li    $t0, 1
    li    $t0, 3
4:  sh    $t0, KOFF($s0)
5:  addiu $s2, $s2, 1
    li    $t0, FRAMES
    bne   $s2, $t0, 6f
    nop
    move  $s2, $zero
    addiu $s1, $s1, 1
    andi  $s1, $s1, 15
6:  jr    $ra
    nop

//---------------------------------------------------------------------------------------
// Texel ($a0, $a1) of the 64 x 64 texture into $v0: 15 on the 2-texel border, 3-9 for
// rings within about 21 texels of the centre, else a check of 8 x 8 squares (1, 2).
// Clobbers $t0-$t2.
//---------------------------------------------------------------------------------------
texel:
    sltiu $t0, $a0, 2
    bne   $t0, $zero, 9f
    sltiu $t0, $a0, 62
    beq   $t0, $zero, 9f
    sltiu $t0, $a1, 2
    bne   $t0, $zero, 9f
    sltiu $t0, $a1, 62
    beq   $t0, $zero, 9f
    sll   $t0, $a0, 1
    addiu $t0, $t0, -63             // 2x - 63
    mult  $t0, $t0
    mflo  $t1
    sll   $t2, $a1, 1
    addiu $t2, $t2, -63             // 2y - 63
    mult  $t2, $t2
    mflo  $t2
    addu  $t1, $t1, $t2             // (2 x distance)^2
    sltiu $t0, $t1, 1792
    beq   $t0, $zero, 8f
    srl   $t1, $t1, 8
    jr    $ra
    addiu $v0, $t1, 3
8:  srl   $t0, $a0, 3
    srl   $t2, $a1, 3
    xor   $t0, $t0, $t2
    andi  $t0, $t0, 1
    jr    $ra
    addiu $v0, $t0, 1
9:  jr    $ra
    li    $v0, 15

// Wait for the next vblank and acknowledge it. Clobbers $t1.
vblank:
    lw    $t1, ISTAT($s0)
    nop
    andi  $t1, $t1, 1
    beq   $t1, $zero, vblank
    nop
    li    $t1, -2                   // a 0 bit acknowledges
    jr    $ra
    sw    $t1, ISTAT($s0)

padcmd:                             // address the pad, read it
    .byte 0x01, 0x42, 0x00, 0x00, 0x00
rowbits:                            // the buttons' bits, in the row's order
    .byte 10, 7, 4, 6, 5, 0, 3, 15, 12, 14, 13, 11

    .align 2
melody:                             // C5 E5 G5 C6, A4 C5 E5 A5, F4 A4 C5 F5, G4 B4 D5 G5
    .half 0x0551, 0x06B3, 0x07F8, 0x0AA3
    .half 0x0479, 0x0551, 0x06B3, 0x08F2
    .half 0x038D, 0x0479, 0x0551, 0x0719
    .half 0x03FC, 0x0505, 0x05F8, 0x07F8
bass:                               // C3, A2, F2, G2
    .half 0x0154, 0x011E, 0x00E3, 0x00FF
colour:                             // each chord's colour for the background
    .word 0x0030A0F0, 0x00F07030, 0x0040D060, 0x00C040D0
cube:                               // corner i: x, y, z = +S if bit 0, 1, 2 of i
    .word 0xFEC0FEC0, -S, 0xFEC00140, -S, 0x0140FEC0, -S, 0x01400140, -S
    .word 0xFEC0FEC0,  S, 0xFEC00140,  S, 0x0140FEC0,  S, 0x01400140,  S
    .word 0x01400140,  S            // corner 7 again: three RTPTs take nine
faces:                              // -Z, +Z, +X, -X, +Y, -Y
    .byte 0, 1, 2, 3,  5, 4, 7, 6,  1, 5, 3, 7,  4, 0, 6, 2,  2, 3, 6, 7,  4, 5, 0, 1
    .align 2
sintab:                             // sin(2 pi i / 256) x 4096
    .half 0, 101, 201, 301, 401, 501, 601, 700
    .half 799, 897, 995, 1092, 1189, 1285, 1380, 1474
    .half 1567, 1660, 1751, 1842, 1931, 2019, 2106, 2191
    .half 2276, 2359, 2440, 2520, 2598, 2675, 2751, 2824
    .half 2896, 2967, 3035, 3102, 3166, 3229, 3290, 3349
    .half 3406, 3461, 3513, 3564, 3612, 3659, 3703, 3745
    .half 3784, 3822, 3857, 3889, 3920, 3948, 3973, 3996
    .half 4017, 4036, 4052, 4065, 4076, 4085, 4091, 4095
    .half 4096, 4095, 4091, 4085, 4076, 4065, 4052, 4036
    .half 4017, 3996, 3973, 3948, 3920, 3889, 3857, 3822
    .half 3784, 3745, 3703, 3659, 3612, 3564, 3513, 3461
    .half 3406, 3349, 3290, 3229, 3166, 3102, 3035, 2967
    .half 2896, 2824, 2751, 2675, 2598, 2520, 2440, 2359
    .half 2276, 2191, 2106, 2019, 1931, 1842, 1751, 1660
    .half 1567, 1474, 1380, 1285, 1189, 1092, 995, 897
    .half 799, 700, 601, 501, 401, 301, 201, 101
    .half 0, -101, -201, -301, -401, -501, -601, -700
    .half -799, -897, -995, -1092, -1189, -1285, -1380, -1474
    .half -1567, -1660, -1751, -1842, -1931, -2019, -2106, -2191
    .half -2276, -2359, -2440, -2520, -2598, -2675, -2751, -2824
    .half -2896, -2967, -3035, -3102, -3166, -3229, -3290, -3349
    .half -3406, -3461, -3513, -3564, -3612, -3659, -3703, -3745
    .half -3784, -3822, -3857, -3889, -3920, -3948, -3973, -3996
    .half -4017, -4036, -4052, -4065, -4076, -4085, -4091, -4095
    .half -4096, -4095, -4091, -4085, -4076, -4065, -4052, -4036
    .half -4017, -3996, -3973, -3948, -3920, -3889, -3857, -3822
    .half -3784, -3745, -3703, -3659, -3612, -3564, -3513, -3461
    .half -3406, -3349, -3290, -3229, -3166, -3102, -3035, -2967
    .half -2896, -2824, -2751, -2675, -2598, -2520, -2440, -2359
    .half -2276, -2191, -2106, -2019, -1931, -1842, -1751, -1660
    .half -1567, -1474, -1380, -1285, -1189, -1092, -995, -897
    .half -799, -700, -601, -501, -401, -301, -201, -101
clut:                               // a palette a face: 1-2 checks, 3-9 rings, 15 border
    .half 0x086B, 0x086B, 0x0CB3, 0x7FFF, 0x6F7E, 0x5AFE, 0x4A7D, 0x35FD, 0x257C, 0x10FC, 0x151F, 0x151F, 0x151F, 0x151F, 0x151F, 0x5F1F   // red
    .half 0x0D42, 0x0D42, 0x1A24, 0x7FFF, 0x6FDB, 0x5FB7, 0x5392, 0x436E, 0x334A, 0x2326, 0x2786, 0x2786, 0x2786, 0x2786, 0x2786, 0x63D8   // green
    .half 0x2C82, 0x2C82, 0x4CE4, 0x7FFF, 0x7B9B, 0x7B17, 0x76B2, 0x764E, 0x71CA, 0x7166, 0x7D86, 0x7D86, 0x7D86, 0x7D86, 0x7D86, 0x7F38   // blue
    .half 0x052B, 0x052B, 0x0A13, 0x7FFF, 0x6BDE, 0x5BBE, 0x477D, 0x335D, 0x1F3C, 0x0F1C, 0x0F5F, 0x0F5F, 0x0F5F, 0x0F5F, 0x0F5F, 0x5FDF   // yellow
    .half 0x284A, 0x284A, 0x4491, 0x7FFF, 0x7B7E, 0x76FD, 0x725C, 0x6DDB, 0x695A, 0x64D9, 0x70DC, 0x70DC, 0x70DC, 0x70DC, 0x70DC, 0x7B1E   // magenta
    .half 0x2921, 0x2921, 0x4A02, 0x7FFF, 0x7BDA, 0x7BB6, 0x7771, 0x734C, 0x6F27, 0x6F03, 0x7743, 0x7743, 0x7743, 0x7743, 0x7743, 0x7FD7   // cyan
