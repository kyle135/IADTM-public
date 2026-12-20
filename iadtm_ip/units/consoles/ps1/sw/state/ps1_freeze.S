# Author: Kyle D. Gilsdorf
# SPDX-License-Identifier: CERN-OHL-P-2.0
# ps1_freeze.S - the hook ps1_freeze.tcl puts at 0x7600 in a running PS1's kernel RAM and
# points the exception vector at. At the next exception it saves the CPU's, the GTE's and
# some devices' registers and the scratchpad at 0xA000, sets the word at 0x7F00 to 1 and waits
# for a 1 at 0x7F04 (written by the debugger); then it goes on to the kernel's handler, as the
# vector would have. The words at 0x7600-0x7FFF and 0xA000-0xA5FF must be unused (the script checks).
# The PS1's caches are not told of the debugger's writes, so each read of 0x7F04 is preceded
# by one of 0x17F04, which takes its place in both (ps1_ddr's 8 KB, and ps1_cpu's data cache
# of up to 64 KB: 0x5F04 did for 4 KB only, and left a board with 32 KB waiting for ever).
# Layout from 0xA000: GPR n at 4n; 0x80 HI LO SR CAUSE EPC, 0x94 I_STAT I_MASK DPCR DICR
# D2_CHCR GPUSTAT, 0xAC cache control, 0xB0 the timers' mode, target and count; 0x100 the
# GTE's data and 0x180 its control registers; 0x200 the scratchpad.
    .set noreorder
    .set noat
    .text
    .macro SAVE off, ins:vararg
    \ins
    nop
    sw    $1, \off($k0)
    .endm
    sw    $k1, 0x7e00($0)
    lui   $k1, 1
    lw    $k1, 0x7f04($k1)
    nop
    lw    $k1, 0x7f04($0)
    nop
    bnez  $k1, 9f                 # already let go: straight to the kernel
    nop
    ori   $k0, $0, 0xa000
    .irp  r, 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,28,29,30,31
    sw    $\r, 4*\r($k0)
    .endr
    SAVE  108,  lw $1, 0x7e00($0)
    SAVE  0x80, mfhi $1
    SAVE  0x84, mflo $1
    SAVE  0x88, mfc0 $1, $12
    SAVE  0x8c, mfc0 $1, $13
    SAVE  0x90, mfc0 $1, $14
    lui   $8, 0x1f80
    SAVE  0x94, lw $1, 0x1070($8)
    SAVE  0x98, lw $1, 0x1074($8)
    SAVE  0x9c, lw $1, 0x10f0($8)
    SAVE  0xa0, lw $1, 0x10f4($8)
    SAVE  0xa4, lw $1, 0x10a8($8)
    SAVE  0xa8, lw $1, 0x1814($8)
    lui   $9, 0xfffe
    SAVE  0xac, lw $1, 0x130($9)
    .irp  t, 0,1,2
    SAVE  0xb0+12*\t, lw $1, 0x1104+16*\t($8)
    SAVE  0xb4+12*\t, lw $1, 0x1108+16*\t($8)
    SAVE  0xb8+12*\t, lw $1, 0x1100+16*\t($8)
    .endr
    .irp  r, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    SAVE  0x100+4*\r, mfc2 $1, $\r
    .endr
    .irp  r, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    SAVE  0x180+4*\r, cfc2 $1, $\r
    .endr
    addiu $9, $k0, 0x200
    addiu $10, $8, 0x400
1:  lw    $1, 0($8)
    addiu $8, $8, 4
    sw    $1, 0($9)
    bne   $8, $10, 1b
    addiu $9, $9, 4
    ori   $1, $0, 1
    sw    $1, 0x7f00($0)
2:  lui   $1, 1
    lw    $1, 0x7f04($1)
    nop
    lw    $1, 0x7f04($0)
    nop
    beqz  $1, 2b
    nop
    ori   $1, $0, 2
    sw    $1, 0x7f00($0)
    lw    $8, 32($k0)
    lw    $9, 36($k0)
    lw    $10, 40($k0)
    lw    $1, 4($k0)
9:  lw    $k1, 0x7e00($0)
    addiu $k0, $0, 0xc80
    jr    $k0
    nop
