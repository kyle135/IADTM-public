# Author: Kyle D. Gilsdorf
# SPDX-License-Identifier: CERN-OHL-P-2.0
# ps1_restore.S - runs from the reset vector in simulation (ps1_state_run.py puts it over the
# start of the BIOS) and puts back what ps1_freeze.S saved at 0xA000 in the main RAM image, then
# returns to the interrupted instruction. The interrupt that was being taken is lost, the GPU gets
# its mode back but not its VRAM, and the SPU, the CD-ROM and the controllers start from reset.
    .set noreorder
    .set noat
    .text
    .macro GET off
    lw    $1, \off($26)
    nop
    .endm
    .macro PUT off, adr
    GET   \off
    sw    $1, \adr($8)
    .endm
    .macro GP1 v
    li    $1, \v
    sw    $1, 0x1814($8)
    .endm
    lui   $8, 0xfffe
    lui   $26, 0xa000
    ori   $26, $26, 0xa000
    PUT   0xac, 0x130
    lui   $1, 0x4040                # BEV, CU2
    mtc0  $1, $12
    nop
    nop
    nop
    lui   $8, 0x1f80
    PUT   0x9c, 0x10f0
    lw    $1, 0xa0($26)             # DICR, acknowledging nothing
    lui   $2, 0x00ff
    ori   $2, $2, 0xffff
    and   $1, $1, $2
    sw    $1, 0x10f4($8)
    sw    $0, 0x1814($8)            # GPU reset
    lw    $2, 0xa8($26)             # the DMA direction and the display mode from GPUSTAT
    nop
    srl   $1, $2, 29
    andi  $1, $1, 3
    lui   $3, 0x0400
    or    $1, $1, $3
    sw    $1, 0x1814($8)
    srl   $1, $2, 17
    andi  $1, $1, 0x3f
    srl   $3, $2, 10
    andi  $3, $3, 0x40
    or    $1, $1, $3
    lui   $3, 0x0800
    or    $1, $1, $3
    sw    $1, 0x1814($8)
    GP1   0x06c60260
    GP1   0x07040010
    GP1   0x03000000
    .irp  t, 0,1,2
    PUT   0xb0+12*\t, 0x1104+16*\t
    PUT   0xb4+12*\t, 0x1108+16*\t
    PUT   0xb8+12*\t, 0x1100+16*\t
    .endr
    sw    $0, 0x1070($8)
    PUT   0x98, 0x1074
    addiu $9, $26, 0x200
    addiu $10, $8, 0x400
1:  lw    $1, 0($9)
    addiu $9, $9, 4
    sw    $1, 0($8)
    addiu $8, $8, 4
    bne   $8, $10, 1b
    nop
    .irp  r, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    GET   0x180+4*\r
    ctc2  $1, $\r
    .endr
    # Not 15 (a write pushes the screen FIFO), 28 (it writes IR1-IR3), 29 and 31 (read only)
    .irp  r, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,16,17,18,19,20,21,22,23,24,25,26,27,30
    GET   0x100+4*\r
    mtc2  $1, $\r
    .endr
    lw    $1, 0x80($26)
    lw    $2, 0x84($26)
    mthi  $1
    mtlo  $2
    GET   0x88
    mtc0  $1, $12
    .irp  r, 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,27,28,29,30,31
    lw    $\r, 4*\r($26)
    .endr
    lw    $26, 0x90($26)
    nop
    jr    $26
    rfe
