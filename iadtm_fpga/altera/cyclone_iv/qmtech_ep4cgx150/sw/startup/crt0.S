/* Author: Kyle D. Gilsdorf */
/*
 * Stage-0 reset entry, linked at the reset vector 0xBFC0_0000 (kseg1).
 *
 * All four cores reset here, and each first reads its START_PC in mips32_1x4_irq_ctrl
 * (0xBFFE_0080 + 4 * CPUNum): a nonzero START_PC is jumped to. Otherwise core 0
 * (EBase.CPUNum = 0) sets up the stack, .data and .bss and calls main, and cores 1-3
 * spin at park. Cores 1-3 are held in reset (mips32_1x4 CORE_RUN_RESET = 0001) until
 * core 0 writes their START_PC and sets their CORE_RUN bit (0xBFFE_00C0). START_PC[0]
 * resets to 0 and stage-0 never writes it; the JTAG debugger (HW-017) sets it, then
 * holds and releases core 0 to start it in a program it has loaded. The BEV exception vectors are at fixed offsets from the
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
    sll   $t1, $t0, 2
    lui   $t2, 0xBFFE           /* mips32_1x4_irq_ctrl window (kseg1)           */
    addu  $t2, $t2, $t1
    lw    $t2, 0x80($t2)        /* START_PC[CPUNum]                             */
    nop
    bnez  $t2, start_pc         /* released by core 0, or by the JTAG debugger  */
    nop
    bnez  $t0, park             /* core 1-3 with no START_PC                    */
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
    b     park                  /* main does not return                         */
    nop

start_pc:                       /* jump to START_PC[CPUNum]                     */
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
