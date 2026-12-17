; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; shift_bit_mem: memory shifts/rotates (word, by one bit) and bit operations on
; memory and #<data> (byte, bit number modulo 8), static and dynamic, including the
; static form's EA words after the bit number, PC-relative and (An)+/-(An) EAs,
; illegal EAs, and address errors. Test ids $0Bxx. CCR values are X N Z V C.
;---------------------------------------------------------------------------------------
shift_bit_mem_tests:
        TEST    $0b00                   ; ASL.W <ea>: sign change sets V; low word untouched
        lea     (SCRATCH).l,a0
        move.l  #$40001234,(a0)
        SETCCR  $00
        asl.w   (a0)
        CHECK_CCR $0a
        move.l  (a0),d0
        CHECK_L d0,$80001234

        TEST    $0b01                   ; ASR.W: sign fills, bit 0 to C/X
        move.w  #$8001,(2,a0)
        SETCCR  $00
        asr.w   (2,a0)
        CHECK_CCR $19
        move.l  (a0),d0
        CHECK_L d0,$8000c000

        TEST    $0b02                   ; LSL.W (An)+ / LSR.W -(An)
        SETCCR  $00
        lsl.w   (a0)+                   ; $8000 -> 0
        CHECK_CCR $15
        CHECK_A a0,SCRATCH+2
        move.w  #3,(SCRATCH).l
        SETCCR  $00
        lsr.w   -(a0)                   ; 3 -> 1
        CHECK_CCR $11
        CHECK_A a0,SCRATCH
        move.w  (a0),d0
        CHECK_W d0,$0001

        TEST    $0b03                   ; ROL/ROR: X untouched
        move.w  #$8001,($10,a0)
        SETCCR  $10
        rol.w   ($10,a0)
        CHECK_CCR $11
        move.w  ($10,a0),d0
        CHECK_W d0,$0003
        move.w  #$0001,(SCRATCH+$12).l
        SETCCR  $00
        ror.w   (SCRATCH+$12).l
        CHECK_CCR $09
        move.w  ($12,a0),d0
        CHECK_W d0,$8000

        TEST    $0b04                   ; ROXL/ROXR through X
        move.w  #0,($14,a0)
        SETCCR  $10
        roxl.w  ($14,a0)
        CHECK_CCR $00
        move.w  ($14,a0),d0
        CHECK_W d0,$0001
        SETCCR  $00
        roxr.w  ($14,a0)
        CHECK_CCR $15
        move.w  ($14,a0),d0
        CHECK_W d0,$0000

        TEST    $0b05                   ; ASL.W with no sign change: V clear
        move.w  #$c000,(a0)
        SETCCR  $00
        asl.w   (a0)
        CHECK_CCR $19
        move.w  (a0),d0
        CHECK_W d0,$8000

        TEST    $0b06                   ; (An)+ read-modify-write lands where it was read
        move.w  #1,(a0)
        move.w  #$ffff,(2,a0)
        lsl.w   (a0)+
        move.l  (SCRATCH).l,d0
        CHECK_L d0,$0002ffff
        lea     (SCRATCH).l,a0

        TEST    $0b07                   ; BTST on memory: bit number modulo 8, only Z changes
        move.b  #$80,(a0)
        SETCCR  $1f
        btst    #7,(a0)
        CHECK_CCR $1b
        moveq   #15,d1
        SETCCR  $00
        btst    d1,(a0)
        CHECK_CCR $00
        SETCCR  $00
        btst    #6,(a0)
        CHECK_CCR $04

        TEST    $0b08                   ; BSET/BCLR/BCHG on memory bytes (odd and even)
        move.b  #0,(1,a0)
        SETCCR  $00
        bset    #0,(1,a0)
        CHECK_CCR $04
        SETCCR  $00
        bclr    #7,(a0)
        CHECK_CCR $00
        moveq   #9,d1                   ; 9 mod 8 = 1
        SETCCR  $00
        bchg    d1,(a0)+
        CHECK_CCR $04
        CHECK_A a0,SCRATCH+1
        move.w  (SCRATCH).l,d0
        CHECK_W d0,$0201

        TEST    $0b09                   ; BTST PC-relative and BTST Dn,#<data>
        SETCCR  $00
        btst    #3,(.bits,pc)
        CHECK_CCR $00
        moveq   #1,d1
        SETCCR  $00
        btst    d1,(.bits,pc)
        CHECK_CCR $04
        moveq   #3,d1
        SETCCR  $04
        btst    d1,#$08
        CHECK_CCR $00
        bra.s   .bits_done
.bits:
        dc.b    $08,$00
.bits_done:

        TEST    $0b0a                   ; static forms: EA words after the bit number
        lea     (SCRATCH).l,a0
        move.b  #0,(SCRATCH+$21).l
        bset    #4,(SCRATCH+$21).l      ; 4 words
        moveq   #0,d0
        move.b  ($21,a0),d0
        CHECK_L d0,$00000010
        move.b  #$ff,($22,a0)
        SETCCR  $00
        bchg    #2,($22,a0)
        CHECK_CCR $00
        moveq   #0,d0
        move.b  ($22,a0),d0
        CHECK_L d0,$fb

        TEST    $0b0b                   ; illegal EAs
        EXPECT_EXC 4,.i1
        dc.w    $08fa,$0000,$0000       ; BSET #0,(0,PC)
        TEST_FAIL
.i1:    CHECK_TAKEN
        EXPECT_EXC 4,.i2
        dc.w    $083c,$0000,$0001       ; BTST #0,#1
        TEST_FAIL
.i2:    CHECK_TAKEN
        EXPECT_EXC 4,.i3
        dc.w    $017c,$0001             ; BCHG D0,#1
        TEST_FAIL
.i3:    CHECK_TAKEN
        EXPECT_EXC 4,.i4
        dc.w    $e3fa,$0000             ; LSL.W (0,PC)
        TEST_FAIL
.i4:    CHECK_TAKEN
        EXPECT_EXC 4,.i5
        dc.w    $0808,$0000             ; BTST #0,A0
        TEST_FAIL
.i5:    CHECK_TAKEN

        TEST    $0b0c                   ; address error: odd word shift
        lea     (SCRATCH+1).l,a1
        EXPECT_EXC 3,.ae
        asl.w   (a1)
        TEST_FAIL
.ae:    CHECK_TAKEN
        NO_EXC
