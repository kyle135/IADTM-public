; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; branch: every Bcc condition taken and not taken, BRA .S/.W, DBcc, JMP and JSR in
; several addressing modes, BSR/JSR/RTS nesting with the stack pointer checked.
; Test ids $06xx. Flag values are N Z V C (= $8 $4 $2 $1).
;---------------------------------------------------------------------------------------
TAKEN   macro   ; cc, flags
        SETCCR  \2
        b\1.s   .ok\@
        TEST_FAIL
.ok\@:
        endm

NOTTAKEN macro  ; cc, flags
        SETCCR  \2
        b\1.s   .bad\@
        bra.s   .ok\@
.bad\@:
        TEST_FAIL
.ok\@:
        endm

branch_tests:
        TEST    $0600                   ; unsigned and simple conditions
        TAKEN   hi,$0
        NOTTAKEN hi,$1
        NOTTAKEN hi,$4
        TAKEN   ls,$1
        TAKEN   ls,$4
        NOTTAKEN ls,$0
        TAKEN   cc,$0
        NOTTAKEN cc,$1
        TAKEN   cs,$1
        NOTTAKEN cs,$0
        TAKEN   ne,$0
        NOTTAKEN ne,$4
        TAKEN   eq,$4
        NOTTAKEN eq,$0
        TAKEN   vc,$0
        NOTTAKEN vc,$2
        TAKEN   vs,$2
        NOTTAKEN vs,$0
        TAKEN   pl,$0
        NOTTAKEN pl,$8
        TAKEN   mi,$8
        NOTTAKEN mi,$0

        TEST    $0601                   ; signed conditions
        TAKEN   ge,$0
        TAKEN   ge,$a
        NOTTAKEN ge,$8
        NOTTAKEN ge,$2
        TAKEN   lt,$8
        TAKEN   lt,$2
        NOTTAKEN lt,$0
        NOTTAKEN lt,$a
        TAKEN   gt,$0
        TAKEN   gt,$a
        NOTTAKEN gt,$4
        NOTTAKEN gt,$8
        NOTTAKEN gt,$2
        TAKEN   le,$4
        TAKEN   le,$8
        TAKEN   le,$2
        NOTTAKEN le,$0
        NOTTAKEN le,$a

        TEST    $0602                   ; BRA.W forward over a block, then back
        bra.w   .fwd
.back:
        bra.w   .done_bra
        dcb.w   200,$4afc               ; ILLEGAL if either branch lands here
.fwd:
        bra.w   .back
.done_bra:

        TEST    $0603                   ; DBF: body runs count+1 times, Dn.W ends at -1
        moveq   #4,d0
        moveq   #0,d1
.dbf_loop:
        addq.l  #1,d1
        dbf     d0,.dbf_loop
        CHECK_L d1,5
        CHECK_L d0,$0000ffff

        TEST    $0604                   ; DBcc: condition true -> no decrement, no branch
        moveq   #3,d0
        SETCCR  $4
        dbeq    d0,.dbcc_bad
        CHECK_L d0,3
        moveq   #0,d0                   ; condition false and count expires: falls through
        SETCCR  $4
        dbne    d0,.dbcc_bad
        CHECK_L d0,$0000ffff
        bra.s   .dbcc_ok
.dbcc_bad:
        TEST_FAIL
.dbcc_ok:

        TEST    $0605                   ; BSR / JSR in four modes / RTS, nested; SP restored
        move.l  a7,d3
        moveq   #0,d2
        bsr.w   .sub
        lea     (.sub,pc),a0
        jsr     (a0)
        jsr     (.sub).l
        jsr     (.sub,pc)
        lea     (.sub-8,pc),a1
        jsr     (8,a1)
        CHECK_L d2,$55555
        move.l  a7,d4
        cmp.l   d3,d4
        beq.s   .sp_ok
        TEST_FAIL
.sp_ok:
        bra.s   .jmp_tests
.sub:
        lsl.l   #4,d2
        addq.l  #5,d2
        bsr.s   .leaf
        rts
.leaf:
        rts

.jmp_tests:
        TEST    $0606                   ; JMP (d8,PC,Xn) through a jump table
        moveq   #4,d0
        jmp     (.table,pc,d0.w)
.table:
        bra.s   .t_bad
        bra.s   .t_bad
        bra.s   .t_ok
.t_bad:
        TEST_FAIL
.t_ok:

        TEST    $0607                   ; JMP (An), (d16,An), absolute
        lea     (.j1,pc),a0
        jmp     (a0)
        TEST_FAIL
.j1:
        lea     (.j2-$20,pc),a0
        jmp     ($20,a0)
        TEST_FAIL
.j2:
        jmp     (.j3).l
        TEST_FAIL
.j3:
