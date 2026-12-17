; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; xy_bcd: ABCD/SBCD/NBCD (register and memory), ADDX/SUBX -(Ay),-(Ax) and CMPM
; (Ay)+,(Ax)+ -- multi-precision BCD and binary arithmetic through memory with X and
; the sticky Z, A7's two-byte byte step, Ax = Ay, and address errors. N and V are
; undefined for the BCD instructions, so only X, Z and C are checked there (mask
; $15). Test ids $0Fxx.
;---------------------------------------------------------------------------------------
; Check X, Z and C only.
CHECK_XZC macro ; value (X Z C bits of X N Z V C)
        move.w  sr,d4
        moveq   #$15,d6
        and.l   d6,d4
        moveq   #\1,d6
        cmp.l   d6,d4
        beq.s   .ok\@
        TEST_FAIL
.ok\@:
        endm

xy_bcd_tests:
        TEST    $0f00                   ; ABCD Dy,Dx: decimal add, carry, sticky Z
        moveq   #$45,d0
        moveq   #$38,d1
        SETCCR  $04
        abcd    d1,d0
        CHECK_XZC $00                   ; nonzero: Z cleared
        CHECK_L d0,$83
        LDI     $00000099,d0
        moveq   #$01,d1
        SETCCR  $10
        abcd    d1,d0                   ; 99 + 01 + 1 = 101
        CHECK_XZC $11
        CHECK_L d0,$01
        moveq   #0,d0
        moveq   #0,d1
        SETCCR  $04
        abcd    d1,d0                   ; zero: Z unchanged
        CHECK_XZC $04
        SETCCR  $00
        abcd    d1,d0                   ; zero with Z clear: stays clear
        CHECK_XZC $00

        TEST    $0f01                   ; SBCD Dy,Dx: decimal subtract, borrow
        moveq   #$45,d0
        moveq   #$38,d1
        SETCCR  $00
        sbcd    d1,d0
        CHECK_XZC $00
        CHECK_L d0,$07
        moveq   #0,d0
        moveq   #1,d1
        SETCCR  $00
        sbcd    d1,d0                   ; 00 - 01 = 99, borrow
        CHECK_XZC $11
        CHECK_L d0,$99
        moveq   #$10,d0
        moveq   #$05,d1
        SETCCR  $10
        sbcd    d1,d0                   ; 10 - 05 - 1
        CHECK_XZC $00
        CHECK_L d0,$04

        TEST    $0f02                   ; NBCD Dn: 0 - Dn - X
        moveq   #$25,d0
        SETCCR  $00
        nbcd    d0
        CHECK_XZC $11
        CHECK_L d0,$75
        moveq   #$25,d0
        SETCCR  $10
        nbcd    d0
        CHECK_L d0,$74
        moveq   #0,d0
        SETCCR  $04
        nbcd    d0                      ; zero, no borrow, Z unchanged
        CHECK_XZC $04
        CHECK_L d0,0

        TEST    $0f03                   ; 4-byte BCD add, ABCD -(Ay),-(Ax): 12345678 + 87654322
        lea     (SCRATCH).l,a0
        move.l  #$12345678,(a0)
        move.l  #$87654322,($10,a0)
        addq.l  #4,a0
        lea     (SCRATCH+$14).l,a1
        SETCCR  $04
        abcd    -(a0),-(a1)
        abcd    -(a0),-(a1)
        abcd    -(a0),-(a1)
        abcd    -(a0),-(a1)
        CHECK_XZC $15                   ; carry out of the top byte; every byte zero: Z kept
        CHECK_A a0,SCRATCH
        CHECK_A a1,SCRATCH+$10
        move.l  (a1),d0
        CHECK_L d0,0

        TEST    $0f04                   ; 64-bit add, ADDX.L -(Ay),-(Ax)
        move.l  #$00000001,($20,a0)
        move.l  #$ffffffff,($24,a0)
        move.l  #$00000002,($30,a0)
        move.l  #$00000001,($34,a0)
        lea     (SCRATCH+$28).l,a0
        lea     (SCRATCH+$38).l,a1
        SETCCR  $04
        addx.l  -(a0),-(a1)
        addx.l  -(a0),-(a1)
        CHECK_CCR $00                   ; no carry out; high long nonzero: Z cleared
        move.l  (SCRATCH+$30).l,d0
        CHECK_L d0,$00000004
        move.l  (SCRATCH+$34).l,d0
        CHECK_L d0,$00000000
        lea     (SCRATCH+$40).l,a0      ; low longs 1 + 1, high longs 0 + 0
        clr.l   (a0)+
        move.l  #1,(a0)+
        clr.l   (a0)+
        move.l  #1,(a0)+
        lea     (SCRATCH+$48).l,a0
        lea     (SCRATCH+$50).l,a1
        SETCCR  $04
        addx.l  -(a0),-(a1)
        addx.l  -(a0),-(a1)             ; zero high long: Z stays clear
        CHECK_CCR $00
        move.l  (SCRATCH+$4c).l,d0
        CHECK_L d0,2

        TEST    $0f05                   ; SUBX.W with X in; SUBX.B on A7 steps by two
        lea     (SCRATCH).l,a0
        move.w  #$0001,($40,a0)
        move.w  #$1000,($50,a0)
        lea     (SCRATCH+$42).l,a0
        lea     (SCRATCH+$52).l,a1
        SETCCR  $10
        subx.w  -(a0),-(a1)
        move.w  (SCRATCH+$50).l,d0
        CHECK_W d0,$0ffe
        lea     (SCRATCH+$60).l,a7      ; A7 as both operands, byte size
        move.b  #$05,(SCRATCH+$5e).l    ; source: SP-2
        move.b  #$09,(SCRATCH+$5c).l    ; destination: SP-4
        SETCCR  $00
        subx.b  -(a7),-(a7)
        CHECK_A a7,SCRATCH+$5c
        move.b  (SCRATCH+$5c).l,d0
        moveq   #$7f,d1
        and.l   d1,d0
        CHECK_L d0,$04
        lea     (STACK_TOP).l,a7

        TEST    $0f06                   ; CMPM: string compare, and Ax = Ay
        lea     (.str1,pc),a0
        lea     (.str2,pc),a1
        SETCCR  $00
        cmpm.b  (a0)+,(a1)+
        CHECK_CCR $04
        cmpm.b  (a0)+,(a1)+
        CHECK_CCR $04
        SETCCR  $10
        cmpm.b  (a0)+,(a1)+             ; 'C' vs 'D': D - C, X untouched
        CHECK_CCR $10
        CHECK_A a0,.str1+3
        CHECK_A a1,.str2+3
        lea     (.words,pc),a0
        SETCCR  $00
        cmpm.w  (a0)+,(a0)+             ; $0001 then $0003: 3 - 1
        CHECK_CCR $00
        CHECK_A a0,.words+4
        cmpm.l  (a0)+,(a0)+             ; equal longs
        CHECK_CCR $04
        bra.s   .str_done
.str1:  dc.b    "ABC",0
.str2:  dc.b    "ABD",0
.words: dc.w    $0001,$0003
        dc.l    $12345678,$12345678
.str_done:

        TEST    $0f07                   ; NBCD on memory
        lea     (SCRATCH).l,a0
        move.b  #$25,(a0)
        move.b  #$50,(1,a0)
        SETCCR  $00
        nbcd    (a0)
        CHECK_XZC $11
        addq.l  #2,a0
        SETCCR  $00
        nbcd    -(a0)                   ; A0 back to SCRATCH+1
        CHECK_A a0,SCRATCH+1
        move.w  (SCRATCH).l,d0
        CHECK_W d0,$7550

        TEST    $0f08                   ; address error: word operand at an odd address
        lea     (SCRATCH+3).l,a0
        lea     (SCRATCH+$12).l,a1
        EXPECT_EXC 3,.ae
        addx.w  -(a0),-(a1)
        TEST_FAIL
.ae:    CHECK_TAKEN
        NO_EXC
