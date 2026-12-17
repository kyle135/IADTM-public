; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; stack_mem: PEA, LINK/UNLK, and MOVEM -- to and from memory, word and long,
; control modes, -(An) (reversed mask, An stored with its original value), (An)+
; (word loads sign-extend; a loaded An is overwritten by the updated address),
; PC-relative loads, the empty mask, illegal EAs, address and bus errors. Each test
; sets SP to STACK_TOP first so stacked addresses are constants. Test ids $0Dxx.
;---------------------------------------------------------------------------------------
stack_mem_tests:
        TEST    $0d00                   ; PEA: control EAs, pushed as a long
        lea     (STACK_TOP).l,a7
        pea     (SCRATCH).l
        CHECK_A a7,STACK_TOP-4
        move.l  (a7),d0
        CHECK_L d0,SCRATCH
        lea     (SCRATCH).l,a0
        pea     ($10,a0)
        pea     (.pea_here,pc)
.pea_here:
        CHECK_A a7,STACK_TOP-12
        move.l  (a7)+,d0
        CHECK_L d0,.pea_here
        move.l  (a7)+,d0
        CHECK_L d0,SCRATCH+$10
        CHECK_A a7,STACK_TOP-4
        lea     (STACK_TOP).l,a7

        TEST    $0d01                   ; LINK / UNLK
        lea     ($55555555).l,a2
        link    a2,#-8
        CHECK_A a2,STACK_TOP-4          ; frame pointer
        CHECK_A a7,STACK_TOP-12         ; SP - 4 - 8
        move.l  (STACK_TOP-4).l,d0
        CHECK_L d0,$55555555            ; old A2 saved
        unlk    a2
        CHECK_A a7,STACK_TOP
        CHECK_A a2,$55555555
        link    a2,#$10                 ; positive displacement
        CHECK_A a7,STACK_TOP+$0c
        unlk    a2
        CHECK_A a7,STACK_TOP

        TEST    $0d02                   ; LINK A7: pushes SP as it was before the
        link    a7,#-4                  ; decrement (the 68000; the manual's sequence
        CHECK_A a7,STACK_TOP-8          ; would push SP-4)
        move.l  (STACK_TOP-4).l,d0
        CHECK_L d0,STACK_TOP
        lea     (STACK_TOP).l,a7

        TEST    $0d03                   ; MOVEM store, control EA: increasing addresses
        lea     (SCRATCH).l,a0
        moveq   #1,d0
        moveq   #2,d1
        lea     ($aaaa0003).l,a1
        movem.l d0-d1/a1,(a0)
        CHECK_A a0,SCRATCH
        move.l  (a0),d2
        CHECK_L d2,1
        move.l  (4,a0),d2
        CHECK_L d2,2
        move.l  (8,a0),d2
        CHECK_L d2,$aaaa0003
        movem.w d0-d1,($20,a0)
        move.l  ($20,a0),d2
        CHECK_L d2,$00010002

        TEST    $0d04                   ; MOVEM store -(An): reversed, An = lowest address
        lea     (SCRATCH+$40).l,a0
        movem.l d0-d1/a1,-(a0)
        CHECK_A a0,SCRATCH+$34
        move.l  (SCRATCH+$3c).l,d2
        CHECK_L d2,$aaaa0003
        move.l  (SCRATCH+$38).l,d2
        CHECK_L d2,2
        move.l  (SCRATCH+$34).l,d2
        CHECK_L d2,1
        lea     (SCRATCH+$60).l,a0
        movem.l d0/a0,-(a0)             ; An in the list: its original value is stored
        CHECK_A a0,SCRATCH+$58
        move.l  (SCRATCH+$5c).l,d2
        CHECK_L d2,SCRATCH+$60
        move.l  (SCRATCH+$58).l,d2
        CHECK_L d2,1

        TEST    $0d05                   ; MOVEM load: control, (An)+, PC-relative, sign extension
        lea     (.tbl,pc),a0
        movem.l (a0),d0-d1/a1
        CHECK_L d0,$11111111
        CHECK_L d1,$22222222
        CHECK_A a1,$33333333
        CHECK_A a0,.tbl
        lea     (.wtbl,pc),a0
        movem.w (a0)+,d2-d3/a2
        CHECK_L d2,$ffff8000
        CHECK_L d3,$00000001
        CHECK_A a2,$ffffffff
        CHECK_A a0,.wtbl+6
        movem.l (.tbl+4,pc),d0-d1
        CHECK_L d0,$22222222
        CHECK_L d1,$33333333
        bra.s   .tbl_done
.tbl:   dc.l    $11111111,$22222222,$33333333
.wtbl:  dc.w    $8000,$0001,$ffff
.tbl_done:

        TEST    $0d06                   ; MOVEM (An)+ with An in the list: An = updated address
        lea     (SCRATCH).l,a0
        move.l  #$44444444,(a0)
        move.l  #$55555555,(4,a0)
        movem.l (a0)+,d0/a0
        CHECK_L d0,$44444444
        CHECK_A a0,SCRATCH+8

        TEST    $0d07                   ; empty register list: nothing moves
        lea     (SCRATCH).l,a0
        moveq   #7,d0
        dc.w    $48d0,$0000             ; MOVEM.L <none>,(A0)
        dc.w    $4cd8,$0000             ; MOVEM.L (A0)+,<none>
        CHECK_A a0,SCRATCH
        CHECK_L d0,7

        TEST    $0d08                   ; illegal EAs
        EXPECT_EXC 4,.i1
        dc.w    $48d8,$0001             ; MOVEM.L D0,(A0)+
        TEST_FAIL
.i1:    CHECK_TAKEN
        EXPECT_EXC 4,.i2
        dc.w    $4ce0,$0001             ; MOVEM.L -(A0),D0
        TEST_FAIL
.i2:    CHECK_TAKEN
        EXPECT_EXC 4,.i3
        dc.w    $48fa,$0001,$0000       ; MOVEM.L D0,(0,PC)
        TEST_FAIL
.i3:    CHECK_TAKEN
        EXPECT_EXC 4,.i4
        dc.w    $4858                   ; PEA (A0)+
        TEST_FAIL
.i4:    CHECK_TAKEN

        TEST    $0d09                   ; address errors: odd MOVEM address, odd UNLK frame
        lea     (SCRATCH+1).l,a0
        EXPECT_EXC 3,.ae1
        movem.l d0-d1,(a0)
        TEST_FAIL
.ae1:   CHECK_TAKEN
        lea     (SCRATCH+1).l,a2
        EXPECT_EXC 3,.ae2
        unlk    a2
        TEST_FAIL
.ae2:   CHECK_TAKEN
        CHECK_A a7,STACK_TOP

        TEST    $0d0a                   ; bus error part way through a MOVEM
        lea     ($0001fffc).l,a0        ; last mapped long, then unmapped
        moveq   #9,d0
        EXPECT_EXC 2,.be
        movem.l d0-d1,(a0)
        TEST_FAIL
.be:    CHECK_TAKEN
        move.l  ($0001fffc).l,d1
        CHECK_L d1,9                    ; the first transfer completed
        lea     (STACK_TOP).l,a7
        NO_EXC
