/* Author: Kyle D. Gilsdorf
   The start of ps7_unpack.c on CPU 0 of the Zynq's PS, from the OCM at 0: the caches and the branch prediction on, with a
   flat map (the DDR and the OCM cached, all else not); at the end the data cache is written back and all is off again, as
   after a reset. Then it waits: tcl/ps7_program.tcl looks at status. */
    .syntax unified
    .arch armv7-a
    .arm
    .section .start, "ax"
    b       _start                      /* The vectors, at 0 */
    .rept   7
    b       fault
    .endr
    .global status
status:                                 /* At 32 */
    .word   0, 0, 0
    .global _start
_start:
    cpsid   if, #19                     /* Supervisor */
    ldr     sp, =_stack
    mrc     p15, 0, r0, c1, c0, 0       /* Off, whatever they were */
    bic     r0, r0, #0x1800
    bic     r0, r0, #0x2000             /* The vectors are at 0 */
    bic     r0, r0, #5
    mcr     p15, 0, r0, c1, c0, 0
    mov     r0, #0
    mcr     p15, 0, r0, c12, c0, 0      /* VBAR */
    mcr     p15, 0, r0, c8, c7, 0       /* Nothing old in the TLB, the instruction cache, the prediction */
    mcr     p15, 0, r0, c7, c5, 0
    mcr     p15, 0, r0, c7, c5, 6
    mov     r4, #0
    bl      data_cache                  /* nor in the data cache: after a reset it holds anything */
    ldr     r0, =_bss                   /* Variables */
    ldr     r1, =_bss_end
    mov     r2, #0
1:  cmp     r0, r1
    strlo   r2, [r0], #4
    blo     1b
    ldr     r0, =_table                 /* 4,096 sections of 1 MB */
    mov     r1, #0
    ldr     r2, =0x1C0E                 /* Normal memory, written back */
    ldr     r3, =0x0C12                 /* Strongly ordered, no code */
2:  cmp     r1, #0x200                  /* 512 MB of DDR, with the OCM at 0 */
    orrlo   r5, r2, r1, lsl #20
    orrhs   r5, r3, r1, lsl #20
    str     r5, [r0, r1, lsl #2]
    add     r1, r1, #1
    cmp     r1, #0x1000
    blo     2b
    dsb
    mcr     p15, 0, r0, c2, c0, 0       /* TTBR0 */
    mov     r1, #0
    mcr     p15, 0, r1, c2, c0, 2
    mov     r1, #1
    mcr     p15, 0, r1, c3, c0, 0       /* Domain 0: a client */
    isb
    mrc     p15, 0, r0, c1, c0, 0
    orr     r0, r0, #0x1800
    orr     r0, r0, #5
    mcr     p15, 0, r0, c1, c0, 0
    isb
    ldr     r0, =status
    ldr     r1, =0x57524B53
    str     r1, [r0]
    bl      ps7_unpack
off:
    mov     r4, #1
    bl      data_cache                  /* Written back, and with the cache off once more for what is left */
    mrc     p15, 0, r0, c1, c0, 0
    bic     r0, r0, #0x1800
    bic     r0, r0, #5
    mcr     p15, 0, r0, c1, c0, 0
    isb
    bl      data_cache
    mov     r0, #0
    mcr     p15, 0, r0, c8, c7, 0
    mcr     p15, 0, r0, c7, c5, 0
    dsb
    isb
    .global finished
finished:
    wfe
    b       finished
fault:
    ldr     sp, =_stack
    ldr     r0, =status
    ldr     r1, =0xBAD00004
    str     r1, [r0]
    str     lr, [r0, #4]
    b       off
/* The level 1 data cache: 256 sets of 4 ways of 32 bytes. r4 0: forget what is in it, 1: write it back and forget it */
data_cache:
    dsb
    mov     r0, #0
3:  mov     r1, #0
4:  lsl     r2, r1, #5
    orr     r2, r2, r0, lsl #30
    cmp     r4, #0
    mcreq   p15, 0, r2, c7, c6, 2
    mcrne   p15, 0, r2, c7, c14, 2
    add     r1, r1, #1
    cmp     r1, #256
    blo     4b
    add     r0, r0, #1
    cmp     r0, #4
    blo     3b
    dsb
    bx      lr
    .ltorg
