/*
 * Stage-0 reset entry, linked at the reset vector 0xBFC0_0000 (kseg1).
 *
 * All four cores reset here. Core 0 (EBase.CPUNum = 0) sets up the stack, .data and
 * .bss and calls main. Cores 1-3 are held in reset (mips32_1x4 CORE_RUN_RESET = 0001)
 * until core 0 writes their START_PC and sets their CORE_RUN bit in mips32_1x4_irq_ctrl
 * (0xBFFE_0080 + 4 * CPUNum and 0xBFFE_00C0); a released core jumps to its START_PC,
 * or spins at park if it is 0. The BEV exception vectors are at fixed offsets from the
 * reset vector, so they are reserved here: an exception in stage-0 stops the core at
 * its vector.
 */
.set noreorder
.set noat

.section .text.boot, "ax"
.globl _start
_start:
    mfc0  $t0, $15, 1           /* EBase                                       */
    nop                         /* mips32_1 has no MFC0 interlock: pad the use */
    nop
    nop
    nop
    andi  $t0, $t0, 0x3ff       /* CPUNum                                      */
    bnez  $t0, secondary
    nop

    la    $sp, _stack_top

    la    $t0, _data_load       /* copy .data from the ROM to SDRAM            */
    la    $t1, _data_start
    la    $t2, _data_end
1:
    beq   $t1, $t2, 2f
    nop
    lw    $t3, 0($t0)
    addiu $t0, $t0, 4
    sw    $t3, 0($t1)
    b     1b
    addiu $t1, $t1, 4
2:
    la    $t0, _bss_start       /* zero .bss                                   */
    la    $t1, _bss_end
3:
    beq   $t0, $t1, 4f
    nop
    sw    $zero, 0($t0)
    b     3b
    addiu $t0, $t0, 4
4:
    jal   main
    nop

secondary:                      /* released core: jump to its START_PC          */
    sll   $t0, $t0, 2
    lui   $t1, 0xBFFE           /* mips32_1x4_irq_ctrl window (kseg1)           */
    addu  $t1, $t1, $t0
    lw    $t2, 0x80($t1)        /* START_PC[CPUNum]                             */
    nop
    beqz  $t2, park
    nop
    jr    $t2
    nop

.globl park
park:
    b     park
    nop

.org 0x200                      /* TLB refill (Status.BEV = 1)                 */
.globl exc_tlb_refill
exc_tlb_refill:
    b     exc_tlb_refill
    nop

.org 0x380                      /* general exception                           */
.globl exc_general
exc_general:
    b     exc_general
    nop

.org 0x400                      /* interrupt (Cause.IV = 1)                    */
.globl exc_interrupt
exc_interrupt:
    b     exc_interrupt
    nop
