; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; movep: MOVEP.W/.L between Dx and every other byte from (d16,Ay) -- even and odd
; addresses (either byte lane), negative and positive displacements, the bytes in
; between left alone, Dx's upper word kept by a .W load, flags unchanged, A7 as the
; base, and a bus error part-way through a store. Test ids $11xx.
;---------------------------------------------------------------------------------------
movep_tests:
        TEST    $1100                   ; MOVEP.W Dx,(d16,Ay) at an even address
        lea     (SCRATCH).l,a0
        LDI     $ffffffff,d1
        move.l  d1,(a0)
        move.l  d1,(4,a0)
        LDI     $12345678,d0
        SETCCR  $1f
        movep.w d0,(0,a0)
        CHECK_CCR $1f                   ; flags unchanged
        move.l  (a0),d1
        CHECK_L d1,$56ff78ff            ; +0 and +2 only
        move.l  (4,a0),d1
        CHECK_L d1,$ffffffff

        TEST    $1101                   ; MOVEP.L Dx,(d16,Ay): odd address, negative d16
        moveq   #0,d1
        move.l  d1,(SCRATCH+$10).l
        move.l  d1,(SCRATCH+$14).l
        move.l  d1,(SCRATCH+$18).l
        lea     (SCRATCH+$20).l,a1
        LDI     $89abcdef,d0
        SETCCR  $00
        movep.l d0,(-$f,a1)             ; SCRATCH+$11, $13, $15, $17
        CHECK_CCR $00
        move.l  (SCRATCH+$10).l,d1
        CHECK_L d1,$008900ab
        move.l  (SCRATCH+$14).l,d1
        CHECK_L d1,$00cd00ef
        move.l  (SCRATCH+$18).l,d1
        CHECK_L d1,0

        TEST    $1102                   ; MOVEP.W (d16,Ay),Dx: Dx[31:16] kept
        lea     (SCRATCH+$30).l,a2
        LDI     $a1b2c3d4,d1
        move.l  d1,(a2)
        LDI     $e5f60718,d1
        move.l  d1,(4,a2)
        LDI     $11112222,d2
        SETCCR  $1f
        movep.w (0,a2),d2               ; $A1, $C3
        CHECK_CCR $1f
        CHECK_L d2,$1111a1c3

        TEST    $1103                   ; MOVEP.L (d16,Ay),Dx from an odd address
        LDI     $00000000,d3
        SETCCR  $00
        movep.l (1,a2),d3               ; $B2, $D4, $F6, $18
        CHECK_CCR $00
        CHECK_L d3,$b2d4f618

        TEST    $1104                   ; A7 as the base: store and load back, SP unchanged
        moveq   #0,d1
        move.l  d1,(-$20,a7)
        move.l  d1,(-$1c,a7)
        LDI     $cafe1234,d0
        movep.l d0,(-$20,a7)
        CHECK_A a7,STACK_TOP
        move.l  (-$20,a7),d1
        CHECK_L d1,$ca00fe00
        move.l  (-$1c,a7),d1
        CHECK_L d1,$12003400
        moveq   #0,d2
        movep.l (-$20,a7),d2
        CHECK_L d2,$cafe1234

        TEST    $1105                   ; bus error on the third byte of a MOVEP.L store
        moveq   #0,d1
        move.l  d1,($0001fffc).l
        lea     ($00020000).l,a0        ; first unmapped address
        LDI     $a5b6c7d8,d0
        EXPECT_EXC 2,.berr
        movep.l d0,(-4,a0)              ; $1FFFC, $1FFFE, then $20000 faults
        TEST_FAIL
.berr:  CHECK_TAKEN
        move.l  (-12,a7),d1             ; long frame: access address
        CHECK_L d1,$00020000
        move.w  (-8,a7),d1              ; long frame: IR
        CHECK_W d1,$01c8
        move.l  ($0001fffc).l,d1        ; the two bytes before the fault were written
        CHECK_L d1,$a500b600
        lea     (SCRATCH).l,a0
        moveq   #0,d1
        move.l  d1,(a0)
        movep.w d0,(1,a0)               ; the sequencer recovered: $C7, $D8 at +1, +3
        move.l  (a0),d1
        CHECK_L d1,$00c700d8
        move.w  #$2700,sr
