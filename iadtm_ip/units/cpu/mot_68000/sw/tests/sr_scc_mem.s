; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; sr_scc_mem: MOVE to CCR/SR from memory and #<data>, MOVE from SR to memory, Scc
; and TAS on memory, the privilege rules for them in user mode, illegal EAs, and
; address errors. Test ids $0Cxx. CCR values are X N Z V C.
;---------------------------------------------------------------------------------------
sr_scc_mem_tests:
        TEST    $0c00                   ; MOVE #<data>,CCR: low five bits of the word
        SETCCR  $00
        move.w  #$ff15,ccr
        CHECK_CCR $15
        move.w  #$001f,ccr
        CHECK_CCR $1f

        TEST    $0c01                   ; MOVE <ea>,CCR from memory and PC-relative
        lea     (SCRATCH).l,a1
        move.w  #$0005,(a1)
        move.w  (a1),ccr
        CHECK_CCR $05
        move.w  (.ccr_word,pc),ccr
        CHECK_CCR $0a
        bra.s   .ccr_done
.ccr_word:
        dc.w    $000a
.ccr_done:

        TEST    $0c02                   ; MOVE #<data>,SR and MOVE <ea>,SR (supervisor)
        move.w  #$2715,sr
        CHECK_SR $2715
        move.w  #$2304,(a1)
        move.w  (a1),sr
        CHECK_SR $2304
        move.w  #$2700,sr

        TEST    $0c03                   ; MOVE SR,<ea> to memory, including -(An)
        move.w  #$2708,sr
        move.w  sr,(a1)
        move.w  #$2701,sr
        move.w  sr,-(a1)
        CHECK_A a1,SCRATCH-2
        move.l  (a1),d0
        CHECK_L d0,$27012708
        lea     (SCRATCH).l,a1

        TEST    $0c04                   ; user mode: MOVE SR,<ea> allowed, MOVE to SR traps
        TO_USER
        move.w  sr,(a1)                 ; not privileged on the 68000
        move.w  (a1),d0
        CHECK_W d0,$0700
        EXPECT_EXC 8,.p1
        move.w  #$2700,sr
        TEST_FAIL
.p1:    CHECK_TAKEN
        CHECK_SYS $2700
        TO_USER
        move.w  #$2000,(a1)
        EXPECT_EXC 8,.p2
        move.w  (a1),sr
        TEST_FAIL
.p2:    CHECK_TAKEN
        TO_USER
        move.w  #$0011,(a1)
        move.w  (a1),ccr                ; MOVE to CCR is fine in user mode
        CHECK_CCR $11
        EXPECT_EXC 8,.p3
        move.w  #$2700,sr               ; back to supervisor via the handler
        TEST_FAIL
.p3:    CHECK_TAKEN
        NO_EXC

        TEST    $0c05                   ; Scc on memory: $ff/$00, flags untouched, byte steps
        lea     (SCRATCH).l,a1
        move.l  #$55555555,(a1)
        SETCCR  $04
        seq     (a1)
        CHECK_CCR $04
        SETCCR  $04
        sne     (1,a1)
        SETCCR  $00
        shi     (a1)+
        CHECK_A a1,SCRATCH+1
        sf      (a1)+
        CHECK_A a1,SCRATCH+2
        lea     (SCRATCH).l,a1
        move.l  (a1),d0
        CHECK_L d0,$ff005555
        st      (3,a1)
        move.l  (a1),d0
        CHECK_L d0,$ff0055ff

        TEST    $0c06                   ; TAS on memory: flags from the byte read, bit 7 set
        move.b  #$00,(a1)
        SETCCR  $03
        tas     (a1)
        CHECK_CCR $04
        SETCCR  $00
        tas     (a1)
        CHECK_CCR $08
        move.b  #$41,(1,a1)
        SETCCR  $00
        tas     (1,a1)
        CHECK_CCR $00
        move.w  (a1),d0
        CHECK_W d0,$80c1

        TEST    $0c07                   ; illegal EAs
        EXPECT_EXC 4,.i1
        dc.w    $40fa,$0000             ; MOVE SR,(0,PC)
        TEST_FAIL
.i1:    CHECK_TAKEN
        EXPECT_EXC 4,.i2
        dc.w    $44c8                   ; MOVE A0,CCR
        TEST_FAIL
.i2:    CHECK_TAKEN
        EXPECT_EXC 4,.i3
        dc.w    $57fa,$0000             ; SEQ (0,PC)
        TEST_FAIL
.i3:    CHECK_TAKEN
        EXPECT_EXC 4,.i4
        dc.w    $4afa,$0000             ; TAS (0,PC)
        TEST_FAIL
.i4:    CHECK_TAKEN

        TEST    $0c08                   ; address errors: word operand at an odd address
        lea     (SCRATCH+1).l,a1
        EXPECT_EXC 3,.ae1
        move.w  (a1),sr
        TEST_FAIL
.ae1:   CHECK_TAKEN
        EXPECT_EXC 3,.ae2
        move.w  sr,(a1)
        TEST_FAIL
.ae2:   CHECK_TAKEN
        NO_EXC

        TEST    $0c09                   ; TAS bus errors: on its read (no write follows), then on
        lea     (UNMAPPED+$20).l,a1     ; its write (ROM answers the read and refuses the write)
        EXPECT_EXC 2,.te1
        tas     (a1)
        TEST_FAIL
.te1:   CHECK_TAKEN
        move.w  (-14,a7),d0             ; status: R/W = read, supervisor data
        moveq   #$1f,d1
        and.l   d1,d0
        CHECK_L d0,$15
        move.l  (-12,a7),d0
        CHECK_L d0,UNMAPPED+$20
        lea     (.trom).l,a1
        EXPECT_EXC 2,.te2
        tas     (a1)
        TEST_FAIL
.trom:  dc.w    $4100
.te2:   CHECK_TAKEN
        move.w  (-14,a7),d0             ; status: R/W = write
        moveq   #$1f,d1
        and.l   d1,d0
        CHECK_L d0,$05
        move.l  (-12,a7),d0
        CHECK_L d0,.trom
        move.w  (.trom).l,d0
        CHECK_W d0,$4100
        NO_EXC
