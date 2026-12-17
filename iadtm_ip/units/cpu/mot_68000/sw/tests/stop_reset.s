; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; stop_reset: STOP and RESET. STOP loads SR from its immediate word and waits for an
; interrupt above the new mask (the bench's timed requests, autovectored), which
; stacks the address of the next instruction. A request already pending is taken at
; once, a masked one doesn't wake it, level 7 always does, and a trace owed by STOP
; is taken at once. RESET drives /RESET for 124 CPU clocks (248 bus states, measured
; by the bench) and changes no processor state. Both are privileged. Test ids $10xx.
; Runs in supervisor mode with SR = $27xx on entry and exit.
;---------------------------------------------------------------------------------------
stop_reset_tests:
        TEST    $1000                   ; STOP #$2015: woken by a level-3 interrupt
        EXPECT_EXC 27,.t0               ; autovector 3
        move.w  #400,(IRQ0_DELAY).l
        move.w  #3,(IRQ0_LEVEL).l
        stop    #$2015
.t0next:
        TEST_FAIL                       ; STOP must not fall through
.t0:    CHECK_TAKEN
        move.l  (-4,a7),d0              ; stacked PC: the instruction after STOP
        CHECK_L d0,.t0next
        move.w  (-6,a7),d0              ; stacked SR: the one STOP loaded
        CHECK_W d0,$2015
        CHECK_SYS $00002300             ; entry: S set, mask raised to 3
        move.w  #$2700,sr

        TEST    $1001                   ; a request already pending is taken at once
        EXPECT_EXC 28,0                 ; autovector 4; RTE resumes after the STOP
        move.w  #0,(IRQ0_DELAY).l
        move.w  #4,(IRQ0_LEVEL).l       ; raised now, masked by I = 7
        stop    #$2000
        CHECK_TAKEN
        CHECK_SYS $00002000
        move.w  #$2700,sr

        TEST    $1002                   ; a masked request doesn't wake STOP; a higher one does
        EXPECT_EXC 29,0                 ; autovector 5 (level 2 would be vector 26: a fail)
        move.w  #20,(IRQ0_DELAY).l
        move.w  #2,(IRQ0_LEVEL).l       ; level 2: not above the new mask of 3
        move.w  #600,(IRQ1_DELAY).l
        move.w  #5,(IRQ1_LEVEL).l
        stop    #$2300
        CHECK_TAKEN
        move.w  #0,(IRQ0_LEVEL).l       ; withdraw the level-2 request
        CHECK_SYS $00002300
        move.w  #$2700,sr

        TEST    $1003                   ; level 7 wakes STOP even with a mask of 7
        EXPECT_EXC 31,0
        move.w  #400,(IRQ0_DELAY).l
        move.w  #7,(IRQ0_LEVEL).l
        stop    #$2700
        CHECK_TAKEN
        CHECK_SYS $00002700

        TEST    $1004                   ; STOP that began with T set is traced at once
        move.w  #3000,(IRQ0_DELAY).l    ; safety net: level 7 (a fail) if still stopped
        move.w  #7,(IRQ0_LEVEL).l
        EXPECT_EXC 9,0                  ; trace; RTE resumes after the STOP
        ori     #$8000,sr               ; T set: the next instruction is traced
        stop    #$2700                  ; T clear in the loaded SR
        CHECK_TAKEN
        move.w  #0,(IRQ0_LEVEL).l
        CHECK_SYS $00002700

        TEST    $1005                   ; STOP #$0000 drops to user mode; interrupt on SSP
        lea     (USER_SP).l,a0
        move.l  a0,usp
        EXPECT_EXC 26,0                 ; autovector 2
        move.w  #400,(IRQ0_DELAY).l
        move.w  #2,(IRQ0_LEVEL).l
        stop    #$0000
        CHECK_TAKEN                     ; RTE returned to user mode
        CHECK_SYS $00000000
        CHECK_A a7,USER_SP              ; A7 is USP again
        EXPECT_EXC 8,.t5                ; STOP is privileged: user mode traps (vector 8)
        stop    #$2000
.t5next:
        TEST_FAIL
.t5:    CHECK_TAKEN
        move.l  (-4,a7),d0              ; stacked PC: the STOP itself
        CHECK_L d0,.t5next-4
        move.w  #$2700,sr

        TEST    $1006                   ; RESET: /RESET low 124 CPU clocks, no state change
        move.w  (RESET_COUNT).l,d2
        LDI     $12345678,d0
        lea     ($00abcdef).l,a0
        SETCCR  $15
        reset
        CHECK_SR $2715                  ; SR untouched
        CHECK_L d0,$12345678
        CHECK_A a0,$00abcdef
        moveq   #0,d0
        move.w  (RESET_LEN).l,d0
        CHECK_L d0,248                  ; bus states = 2 x CPU clocks
        moveq   #0,d1
        move.w  (RESET_COUNT).l,d1
        sub.w   d2,d1
        CHECK_L d1,1

        TEST    $1007                   ; RESET is privileged: user mode traps, no pulse
        move.w  (RESET_COUNT).l,d2
        TO_USER
        EXPECT_EXC 8,.t7
        reset
.t7next:
        TEST_FAIL
.t7:    CHECK_TAKEN
        move.l  (-4,a7),d0              ; stacked PC: the RESET itself
        CHECK_L d0,.t7next-2
        move.w  (RESET_COUNT).l,d1
        cmp.w   d2,d1
        beq.s   .t7ok
        TEST_FAIL
.t7ok:  move.w  #$2700,sr
