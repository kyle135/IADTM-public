; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; mot_68000 test harness, part 1 of 2 (see sw/README.md). A test program is:
;
;       include "harness_head.inc"
;       include "tests/<group>.s"        ; one or more test bodies
;       include "harness_tail.inc"
;
; Result protocol: TRAP #0 = pass, TRAP #1 = fail. The program bench
; (hvl/mot_68000_program_tb.sv) ends the run when the CPU fetches vector 32 or 33.
;
; Register convention -- test bodies use D0-D3 and A0-A4 only:
;   D7      current test id (TEST macro); reported by the bench on failure
;   D5      exception vector the test expects next (EXPECT_EXC); -1 once taken
;   A5      where the handler continues after an expected exception (0 = RTE)
;   D4, D6, A6   harness scratch: clobbered by every macro and by the handler
;   A7      supervisor stack; USP starts at USER_SP
;
; Memory map: vectors $000-$3FF, exception stubs and handler $400-$FFF, test code
; from $1000 (with $0000-$6FFF read-only in the bench: writes there answer /BERR),
; scratch RAM at SCRATCH ($8000-$8FFF), user stack below $F000,
; supervisor stack below $10000. Tests must not read $80-$87 (vectors 32/33): the
; bench reads a supervisor-data read there as TRAP #0/#1. RAM is 128 KB;
; anything at or above $20000 is unmapped and answers /BERR (UNMAPPED below),
; except the bench's I/O registers at BENCH_IO: two timed interrupt requests
; (autovectored) and a monitor of the RESET instruction's /RESET pulse.
;---------------------------------------------------------------------------------------

STACK_TOP       equ     $00010000
USER_SP         equ     $0000F000
UNMAPPED        equ     $00100000
SCRATCH         equ     $00008000      ; 4 KB of scratch RAM for tests
BENCH_IO        equ     $00F00000      ; program bench I/O (word registers)
IRQ0_DELAY      equ     BENCH_IO+0     ; W: bus states from arming until raised
IRQ0_LEVEL      equ     BENCH_IO+2     ; W: level 1-7 (0 cancels); arms request 0
IRQ1_DELAY      equ     BENCH_IO+4     ; W: request 1's delay
IRQ1_LEVEL      equ     BENCH_IO+6     ; W: request 1's level; arms it
RESET_LEN       equ     BENCH_IO+8     ; R: bus states /RESET was low, last RESET
RESET_COUNT     equ     BENCH_IO+10    ; R: RESET pulses so far
IRQ_VECTOR      equ     BENCH_IO+18    ; W: vector number of an interrupt (0: autovector)

;--- macros -----------------------------------------------------------------------------

; Load a 32-bit constant into a data register. LEA + MOVE.L rather than MOVE #imm,
; so every check depends only on the earliest-verified instructions.
; Clobbers A6 and the CCR (MOVE sets N/Z, clears V/C; X is kept).
LDI     macro   ; value, Dn
        lea     (\1).l,a6
        move.l  a6,\2
        endm

; Set the whole CCR (X N Z V C in bits 4-0).
SETCCR  macro   ; value
        moveq   #\1,d4
        move.w  d4,ccr
        endm

; Start a new check: D7 = id, reported by the bench if this check fails.
TEST    macro   ; id
        LDI     \1,d7
        endm

TEST_FAIL macro
        trap    #1
        endm

; Compare a data register (all 32 bits, or the low word/byte) with a constant.
CHECK_L macro   ; Dn, value
        LDI     \2,d4
        cmp.l   d4,\1
        beq.s   .ok\@
        TEST_FAIL
.ok\@:
        endm

CHECK_W macro   ; Dn, value (low word)
        LDI     \2,d4
        cmp.w   d4,\1
        beq.s   .ok\@
        TEST_FAIL
.ok\@:
        endm

; Compare an address register with a constant.
CHECK_A macro   ; An, value
        move.l  \1,d4
        LDI     \2,d6
        cmp.l   d6,d4
        beq.s   .ok\@
        TEST_FAIL
.ok\@:
        endm

; Compare the CCR (X N Z V C) with a constant. Must come straight after the
; instruction under test: every other macro changes the flags.
CHECK_CCR macro ; value
        move.w  sr,d4
        moveq   #$1f,d6
        and.l   d6,d4
        moveq   #\1,d6
        cmp.l   d6,d4
        beq.s   .ok\@
        TEST_FAIL
.ok\@:
        endm

; Compare the whole SR with a constant.
CHECK_SR macro  ; value
        move.w  sr,d4
        LDI     \1,d6
        cmp.w   d6,d4
        beq.s   .ok\@
        TEST_FAIL
.ok\@:
        endm

; Expect exception <vector> next. The handler checks the vector, sets D5 = -1, and
; continues at <label> (after dropping the frame, SR left as entry set it), or
; with RTE when <label> is 0 -- only for exceptions that stack the next PC
; (TRAP, TRAPV, CHK, trace).
EXPECT_EXC macro ; vector, label
        moveq   #\1,d5
        lea     (\2).l,a5
        endm

; No exception expected from here on.
NO_EXC  macro
        moveq   #-2,d5
        endm

; Fail if an exception was taken since NO_EXC.
CHECK_NOT_TAKEN macro
        moveq   #-2,d6
        cmp.l   d6,d5
        beq.s   .ok\@
        TEST_FAIL
.ok\@:
        endm

; Drop to user mode (SR $0700); A0 = USP = USER_SP.
TO_USER macro
        lea     (USER_SP).l,a0
        move.l  a0,usp
        andi    #$dfff,sr               ; clear S only
        endm

; Check the upper byte of SR (T, S, I2-I0), e.g. after an exception handler has
; clobbered the CCR. Uses D0/D1.
CHECK_SYS macro ; value of SR & $ff00
        move.w  sr,d0
        LDI     $0000ff00,d1
        and.l   d1,d0
        CHECK_L d0,\1
        endm

; Fail unless the expected exception was taken.
CHECK_TAKEN macro
        moveq   #-1,d6
        cmp.l   d6,d5
        beq.s   .ok\@
        TEST_FAIL
.ok\@:
        endm

;--- vector table ----------------------------------------------------------------------
        org     0
        dc.l    STACK_TOP               ; 0: reset SSP
        dc.l    harness_start           ; 1: reset PC
        rept    254                     ; 2-255: one stub each
        dc.l    exc_stubs+REPTN*6
        endr

;--- exception stubs: D6 = vector number, then the common handler --------------------------
        org     $400
exc_stubs:
        rept    254
        moveq   #(((REPTN+2)+128)&255)-128,d6   ; vectors 128-255 as signed bytes
        bra.w   exc_common
        endr

; An exception the test didn't ask for fails the run (D6 = its vector). An expected
; one marks D5 taken and either returns with RTE (A5 = 0) or drops its frame --
; 14 bytes for bus/address error, 6 otherwise -- and jumps to A5.
exc_common:
        cmp.l   d5,d6
        beq.s   .expected
        TEST_FAIL
.expected:
        moveq   #-1,d5
        move.l  a5,d4
        tst.l   d4
        beq.s   .rte
        moveq   #3,d4
        cmp.l   d4,d6
        bgt.s   .short
        addq.l  #8,a7
.short:
        addq.l  #6,a7
        jmp     (a5)
.rte:
        rte

;--- entry ----------------------------------------------------------------------------------
        org     $1000
harness_start:
        lea     (USER_SP).l,a0
        move.l  a0,usp
        moveq   #-2,d5                  ; no exception expected
        suba.l  a5,a5
        moveq   #0,d7
