// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// ps1_zed_cd.S - the PS1 ZedBoard CD demo: a picture and a tune from a disc
//
// Runs as the BIOS (as ps1_zed_demo.S). The disc is an SD card in the PmodSD holding the
// image `make disc` builds (sw/ps1_zed_cd_disc.py). The program:
//   * waits for the disc (GetTN until it answers INT3); after about two seconds without
//     one the screen turns red, and it goes on asking;
//   * reads 75 sectors from LBA 16 at double speed (ReadN, I_STAT bit 2 polled, DMA
//     channel 3), sends them to VRAM (DMA channel 2) and turns the display on;
//   * plays track 2 through the SPU's CD input at a low volume (main volume 1000h), and
//     again each time the disc reports its end (INT4).
// A failed command (INT5) starts the whole thing again.
//---------------------------------------------------------------------------------------
#define IO      0xBF801000          /* $s0 */
#define GP0     0x810
#define GP1     0x814
#define ISTAT   0x070
#define CD      0x800
#define MADR(n) (0x080 + 16 * (n))
#define BCR(n)  (0x084 + 16 * (n))
#define CHCR(n) (0x088 + 16 * (n))
#define DPCR    0x0F0
#define XY(x, y) (((y) << 16) | (x))
#define PICTURE 0x00010000          /* main RAM, physical */
#define SECTORS 75
#define TRIES   60                  /* of GetTN before the screen turns red */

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
.macro CDW reg, value
    li    $t0, \value
    sb    $t0, CD+\reg($s0)
.endm
// A command (its parameters already written), then its interrupt into $v0
.macro CMD cmd
    CDW   0, 0
    CDW   1, \cmd
    jal   cdint
    nop
.endm
// The same, and back to the start unless it is \int
.macro MUST cmd, int
    CMD   \cmd
    li    $t0, \int
    bne   $v0, $t0, restart
    nop
.endm
.macro DMAWAIT n
1:  lw    $t1, CHCR(\n)($s0)
    nop
    srl   $t1, $t1, 24
    andi  $t1, $t1, 1
    bne   $t1, $zero, 1b
    nop
.endm

_start:
    li    $s0, IO
    li    $t0, 0x00400000           // BEV
    mtc0  $t0, $12
    nop
    PUTW  GP1, 0x00000000           // reset (display off)
    PUTW  GP1, 0x08000001           // 320 x 240, NTSC, 15-bit
    PUTW  GP1, 0x05000000           // display start (0, 0)
    PUTW  GP1, 0x04000002           // DMA direction: CPU to GP0
    PUTW  DPCR, 0x0F65CB21          // channels 2, 3 and 6
    PUT   0xDAA, 0xC001             // SPUCNT: on, unmuted, CD input
    PUT   0xD80, 0x1000             // main volume: low
    PUT   0xD82, 0x1000
    PUT   0xDB0, 0x7FFF             // CD volume
    PUT   0xDB2, 0x7FFF

restart:
    CDW   0, 1
    CDW   3, 0x5F                   // acknowledge everything, no parameters
    CDW   2, 0x1F                   // all interrupts
    PUTW  ISTAT, 0
    li    $s4, TRIES

    //-----------------------------------------------------------------------------------
    // Wait for the disc
    //-----------------------------------------------------------------------------------
find:
    CMD   0x13                      // GetTN
    li    $t0, 3
    beq   $v0, $t0, found
    nop
    li    $t1, 100000               // about 35 ms
1:  addiu $t1, $t1, -1
    bne   $t1, $zero, 1b
    nop
    addiu $s4, $s4, -1
    bne   $s4, $zero, find
    nop
    PUTW  GP0, 0x02000080           // no disc: red
    PUTW  GP0, XY(0, 0)
    PUTW  GP0, XY(320, 240)
    PUTW  GP1, 0x03000000           // display on
    b     find
    nop

found:
    MUST  0x0A, 3                   // Init
    jal   cdint
    nop
    CDW   0, 0
    CDW   2, 0x80                   // double speed, 2048 bytes a sector
    MUST  0x0E, 3                   // Setmode
    CDW   0, 0
    CDW   2, 0x00                   // 00:02:16
    CDW   2, 0x02
    CDW   2, 0x16
    MUST  0x02, 3                   // Setloc
    MUST  0x06, 3                   // ReadN

    //-----------------------------------------------------------------------------------
    // The picture: sectors to main RAM, then all of it to VRAM (0, 0)
    //-----------------------------------------------------------------------------------
    li    $s1, PICTURE
    li    $s2, SECTORS
read:
    jal   cdint
    nop
    li    $t0, 1
    bne   $v0, $t0, restart
    nop
    CDW   0, 0
    CDW   3, 0x00
    CDW   3, 0x80                   // take the sector
1:  lbu   $t1, CD($s0)
    nop
    andi  $t1, $t1, 0x40
    beq   $t1, $zero, 1b
    nop
    sw    $s1, MADR(3)($s0)
    PUTW  BCR(3), 0x00010200
    PUTW  CHCR(3), 0x11000000
    DMAWAIT 3
    addiu $s2, $s2, -1
    bne   $s2, $zero, read
    addiu $s1, $s1, 2048

pause:                              // (a sector can still come first)
    CDW   0, 0
    CDW   1, 0x09
1:  jal   cdint
    nop
    li    $t0, 2
    bne   $v0, $t0, 1b              // INT3 (or a late INT1), then INT2
    nop

1:  lw    $t1, GP1($s0)             // GPUSTAT bit 26: ready for a command
    nop
    srl   $t1, $t1, 26
    andi  $t1, $t1, 1
    beq   $t1, $zero, 1b
    nop
    PUTW  GP0, 0xA0000000
    PUTW  GP0, XY(0, 0)
    PUTW  GP0, XY(320, 240)
    PUTW  MADR(2), PICTURE
    PUTW  BCR(2), 0x09600010        // 2400 blocks of 16 words
    PUTW  CHCR(2), 0x01000201
    DMAWAIT 2
    PUTW  GP1, 0x03000000           // display on

    //-----------------------------------------------------------------------------------
    // The tune, over and over
    //-----------------------------------------------------------------------------------
    CDW   0, 0
    CDW   2, 0x00                   // single speed
    MUST  0x0E, 3
play:
    CDW   0, 0
    CDW   2, 0x02
    MUST  0x03, 3                   // Play track 2
    jal   cdint                     // INT4: the end of the disc
    nop
    li    $t0, 4
    beq   $v0, $t0, play
    nop
    b     restart
    nop

// Wait for the drive's interrupt, acknowledge it, return its number in $v0. Uses $t0, $t1.
cdint:
1:  lw    $t1, ISTAT($s0)
    nop
    andi  $t1, $t1, 4
    beq   $t1, $zero, 1b
    nop
    CDW   0, 1
    lbu   $v0, CD+3($s0)
    nop
    andi  $v0, $v0, 7
    PUTW  ISTAT, 0xFFFFFFFB
    CDW   3, 0x07
    jr    $ra
    nop
