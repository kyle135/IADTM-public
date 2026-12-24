; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; quirk: what the MC68000 does that its manual leaves out, leaves undefined, or that
; later members of the family do differently (Gate 16; the list is in the unit README).
; Values for undefined results are SingleStepTests/m68000 cases. Bus accesses are told
; apart by which one meets unmapped or read-only memory first. Test ids $11xx.
;---------------------------------------------------------------------------------------
; The bus or address error just taken: its access address, and R/W with FC ($15 a read,
; $05 a write, both supervisor data).
QFAULT  macro ; access address, status bits 4-0
        CHECK_TAKEN
        move.l  (-12,a7),d0
        CHECK_L d0,\1
        move.w  (-14,a7),d0
        moveq   #$1f,d1
        and.l   d1,d0
        CHECK_L d0,\2
        endm
; <op> d1,d0 with undefined digits: result and all five flags.
QBCD    macro ; op, src, dst, ccr in, result, ccr out
        LDI     \2,d1
        LDI     \3,d0
        SETCCR  \4
        \1      d1,d0
        CHECK_CCR \6
        CHECK_L d0,\5
        endm
QNBCD   macro ; dst, ccr in, result, ccr out
        LDI     \1,d0
        SETCCR  \2
        nbcd    d0
        CHECK_CCR \4
        CHECK_L d0,\3
        endm

quirk_tests:
        TEST    $1100                   ; CLR, Scc and MOVE from SR read memory before writing
        lea     (UNMAPPED).l,a0
        EXPECT_EXC 2,.rb1
        clr.w   (a0)
        TEST_FAIL
.rb1:   QFAULT  UNMAPPED,$15
        EXPECT_EXC 2,.rb2
        st      (a0)
        TEST_FAIL
.rb2:   QFAULT  UNMAPPED,$15
        EXPECT_EXC 2,.rb3
        move.w  sr,(a0)
        TEST_FAIL
.rb3:   QFAULT  UNMAPPED,$15

        TEST    $1101                   ; MOVE from SR is not privileged (it is from the 68010 on)
        EXPECT_EXC 34,.usr              ; the TRAP #2, not a privilege violation
        TO_USER
        move.w  sr,d3
        trap    #2                      ; back to supervisor
        TEST_FAIL
.usr:   CHECK_TAKEN
        lsr.w   #8,d3
        CHECK_W d3,$0007

        TEST    $1102                   ; MOVE to CCR and MOVE to SR read a word, not a byte
        lea     (SCRATCH).l,a0
        move.w  #$ff15,(a0)
        move.w  (a0),ccr
        CHECK_CCR $15
        EXPECT_EXC 3,.cc
        move.w  (1,a0),ccr
        TEST_FAIL
.cc:    QFAULT  SCRATCH+1,$15

        TEST    $1103                   ; MOVEM's load reads one word past its last register
        lea     ($1fffc).l,a0
        LDI     $11223344,d2
        move.l  d2,(a0)
        EXPECT_EXC 2,.mx
        movem.l (a0),d3
        TEST_FAIL
.mx:    QFAULT  $20000,$15
        NO_EXC
        movem.l d3,(a0)                 ; a store doesn't

        TEST    $1104                   ; MOVEM with its own address register in the list
        lea     (SCRATCH+$10).l,a0
        movem.l d3/a0,-(a0)             ; stores A0 as it was before the instruction
        CHECK_A a0,SCRATCH+$8
        move.l  (SCRATCH+$c).l,d0
        CHECK_L d0,SCRATCH+$10
        move.l  #$12345678,(SCRATCH+$c).l
        movem.l (a0)+,d2/a0             ; the loaded value is lost: A0 is the final address
        CHECK_A a0,SCRATCH+$10
        move.w  #$8001,(a0)
        moveq   #0,d2
        movem.w (a0),d2                 ; a word is sign-extended to the whole register
        CHECK_L d2,$ffff8001

        TEST    $1105                   ; long writes that go out low word first
        lea     ($20002).l,a0
        move.w  #$1234,($1fffe).l
        moveq   #-1,d1
        EXPECT_EXC 2,.lw1
        move.l  d1,-(a0)                ; MOVE.L to -(An)
        TEST_FAIL
.lw1:   QFAULT  $20000,$05
        move.w  ($1fffe).l,d0
        CHECK_W d0,$1234                ; the high word was not written
        lea     ($1fffe).l,a0
        moveq   #-1,d1
        EXPECT_EXC 2,.lw2
        move.l  d1,(a0)                 ; ...any other MOVE.L: high word first
        TEST_FAIL
.lw2:   QFAULT  $20000,$05
        move.w  ($1fffe).l,d0
        CHECK_W d0,$ffff

        TEST    $1106                   ; ABCD, SBCD, NBCD: digits above 9, and N and V
        QBCD    abcd,$2c664abe,$19b13fcc,$07,$19b13ff0,$19
        QBCD    abcd,$391a27c6,$ceab69a0,$04,$ceab69c6,$1b
        QBCD    abcd,$0e7834d5,$8abb1ee6,$1f,$8abb1e22,$11
        QBCD    sbcd,$94cd88d8,$08ae5d0b,$03,$08ae5dd3,$19
        QBCD    sbcd,$69a1e578,$dea0070c,$1f,$dea00733,$13
        QBCD    sbcd,$83be55f9,$f19dbfd8,$1c,$f19dbf78,$13
        QNBCD   $f1ff5bbf,$17,$f1ff5bda,$19
        QNBCD   $f2f43d3f,$0b,$f2f43d5b,$13

        TEST    $1107                   ; DIVU, DIVS overflow: N=1 Z=0 V=1 C=0, Dn unchanged
        LDI     $2c85451d,d1
        LDI     $6be81ec0,d0
        SETCCR  $1c
        divu    d1,d0
        CHECK_CCR $1a
        CHECK_L d0,$6be81ec0
        LDI     $708bee80,d1
        LDI     $7c8259cf,d0
        SETCCR  $05
        divs    d1,d0
        CHECK_CCR $0a
        CHECK_L d0,$7c8259cf

        TEST    $1108                   ; CHK clears Z, V and C, and N when it doesn't trap
        moveq   #5,d0
        moveq   #9,d1
        NO_EXC
        SETCCR  $1f
        chk     d1,d0
        CHECK_CCR $10
        EXPECT_EXC 6,0
        moveq   #-1,d0
        SETCCR  $17
        chk     d1,d0
        CHECK_CCR $18

        TEST    $1109                   ; shift counts are taken modulo 64, not 32
        moveq   #33,d1
        LDI     $80000001,d0
        SETCCR  $00
        lsr.l   d1,d0                   ; 33: everything goes, the last bit out is a 0
        CHECK_CCR $04
        CHECK_L d0,0
        moveq   #64,d1
        LDI     $80000001,d0
        SETCCR  $13
        lsr.l   d1,d0                   ; 64 = 0: C cleared, X kept
        CHECK_CCR $18
        CHECK_L d0,$80000001
        LDI     $00000001,d0
        SETCCR  $10
        roxl.w  d1,d0                   ; ...but ROXL, ROXR copy X to C
        CHECK_CCR $11
        CHECK_L d0,1

        TEST    $110a                   ; a byte pushed or popped with A7 moves it by 2
        moveq   #$5a,d1
        move.b  d1,-(a7)
        CHECK_A a7,STACK_TOP-2
        move.w  (a7),d0                 ; ...and is the high half of the word
        lsr.w   #8,d0
        CHECK_W d0,$005a
        move.b  (a7)+,d0
        CHECK_A a7,STACK_TOP

        TEST    $110b                   ; LINK A7 pushes A7 as it was before the push
        link    a7,#-8
        lea     (8,a7),a0
        move.l  (a0),d0
        lea     (4,a0),a7
        CHECK_L d0,STACK_TOP
        CHECK_A a7,STACK_TOP

        TEST    $110c                   ; the brief extension word's bits 10-8 are ignored
        lea     (SCRATCH).l,a0
        move.w  #$4321,(4,a0)
        moveq   #4,d1
        moveq   #0,d0
        dc.w    $3030,$1700             ; MOVE.W (0,A0,D1.W),D0 with 68020 scale and format bits
        CHECK_L d0,$4321

        TEST    $110d                   ; address bits 31-24 don't reach the bus
        lea     (SCRATCH+$ab000004).l,a0
        moveq   #0,d0
        move.w  (a0),d0
        CHECK_L d0,$4321

        TEST    $110e                   ; the unused SR bits read as 0
        move.w  #$7fff,sr      
        move.w  sr,d3
        move.w  #$2700,sr
        CHECK_W d3,$271f

        TEST    $110f                   ; BTST takes an immediate destination and PC-relative ones
        moveq   #5,d1
        SETCCR  $1f
        dc.w    $033c,$0020             ; BTST D1,#$20
        CHECK_CCR $1b
        SETCCR  $1f
        btst    d1,(.bt,pc)
        CHECK_CCR $1b
        bra.s   .btend
.bt:    dc.b    $20,0
.btend:

        TEST    $1110                   ; an expired DBcc has read one word at its destination
        moveq   #0,d0
        EXPECT_EXC 2,.dx
.dxa:   dc.w    $51c8,$8000             ; DBF D0,*-$7FFE: below address 0, unmapped
        TEST_FAIL
.dx:    QFAULT  (.dxa+2-$8000)&$ffffff,$16
        moveq   #0,d0
        NO_EXC
        dc.w    $50c8,$8000             ; DBT: the condition is true, and it does not
        CHECK_NOT_TAKEN
        moveq   #0,d0
.dl:    dbf     d0,.dl                  ; and the usual case still ends with D0.W = -1
        CHECK_L d0,$0000ffff
