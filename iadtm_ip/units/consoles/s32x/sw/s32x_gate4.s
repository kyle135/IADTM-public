; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; 32X Gate 4 cartridge test (self-written): the VDP's test screens. The SH-2s' half is
; sw/s32x_gate4_sh2.c, which has the pictures' formulas and the commands; the 68000 draws
; screen 4. hvl/s32x_gate4_tb.sv compares every dot that the 32X shows. The bench port is
; in unmapped space:
;   BENCH_TEST  W  the test now running; 10 = all done
;   BENCH_FAIL  W  a check failed: the test id ($EE: an unexpected exception)
;   BENCH_SHOW  W  the screen that is on show from the next line 0 on; 0: none to check
; A screen stays on show, and is compared, while the next one is drawn in the other buffer.
;
;   1  both SH-2s started by the boot ROMs
;   2  FM: each side alone has the VDP, its palette and the frame buffer
;   3  screen 1: packed pixel, from the SDRAM by the master's DMA
;   4  screen 2: packed pixel with the shift, by both SH-2s; one line's address ends in $FF
;   5  screen 3: direct colour, by both SH-2s, with PRI
;   6  screen 4: run length, drawn, coloured and put on show by the 68000
;   7  screen 5: the fill unit, the overwrite image, bytes of 0
;   8  screen 6: three modes on one screen, changed in the picture
;   9  the palette from the 68000 in the picture: it waits; then screen 7, blank mode
;
; Registers: D7 = current test id, D6 = the command's running number.
;---------------------------------------------------------------------------------------

ADAPTER         equ     $A15100         ; D15 FM
VDP             equ     $A15180
VDP_FB          equ     $A1518A         ; D15 VBLK, D0 FS
PALETTE         equ     $A15200
FB              equ     $840000
COMM            equ     $A15120
VDP_CTRL        equ     $C00004
BENCH_TEST      equ     $BFFFF0
BENCH_FAIL      equ     $BFFFF4
BENCH_SHOW      equ     $BFFFF8
RAM             equ     $FF0000         ; the program's copy
STACK_TOP       equ     $00FFFE00
FIXED           equ     $880000
TIMEOUT         equ     $FFFF

OP_PEEK         equ     1
OP_PAL          equ     2
OP_PACKED       equ     3
OP_SHIFTED      equ     4
OP_DIRECT       equ     5
OP_FILLED       equ     6
OP_MIXED        equ     7
OP_SHOW         equ     8
OP_WAIT         equ     9
OP_SPLIT        equ     10
OP_FIFO         equ     11
OP_BLANK        equ     12
BOTH            equ     $C000           ; parameter: which SH-2
MASTER          equ     $4000
SLAVE           equ     $8000

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        endm

CMD     macro   ; operation, parameter [, value for both]
        move.w  #\1,d0
        move.w  #\2,d1
        bsr.w   command
        endm

VREG    macro   ; register word
        move.w  #\1,(VDP_CTRL).l
        endm

SHOW    macro   ; screen
        move.w  #\1,(BENCH_SHOW).l
        endm

; The word at \1 is \2
IS      macro
        cmp.w   #\2,(\1).l
        bne.w   failed
        endm

        org     $000000
        dc.l    STACK_TOP
        dc.l    boot
        rept    62
        dc.l    exception
        endr

        org     $000100
        dc.b    "SEGA 32X        "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "32X GATE 4 TEST                                 "
        dc.b    "32X GATE 4 TEST                                 "
        org     $0001A0
        dc.l    0
        dc.l    rom_end-1

;--- the jump table the vector ROM points at, vector 1 up -------------------------------
        org     $000200
        jmp     (FIXED+boot).l
        rept    46
        jmp     (FIXED+exception).l
        endr

;--- the 32X header ---------------------------------------------------------------------
        org     $0003C0
        dc.b    "IADTM GATE4 TEST"
        dc.l    0
        dc.l    sh2_image
        dc.l    0
        dc.l    sh2_image_end-sh2_image
        dc.l    $06000800               ; _m_start, _s_start
        dc.l    $06000808
        dc.l    $06000000               ; vector bases
        dc.l    $06000400

        org     $000400
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

boot:   move.w  #$2700,sr
        lea     (STACK_TOP).l,sp
        lea     ($000000).l,a0
        lea     (RAM).l,a1
        move.w  #(code_end+3)/4-1,d0
.copy:  move.l  (a0)+,(a1)+
        dbra    d0,.copy
        jmp     (RAM+start).l

;--- helpers ----------------------------------------------------------------------------
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang

; Give both SH-2s the operation D0 with the parameter D1 and wait for both. D3, D4 = the
; master's and the slave's result. Uses D0.
command:
        move.w  d1,(COMM+2).l
        addq.w  #1,d6
        bset    #7,d6                   ; never 0
        lsl.w   #8,d6
        move.b  d0,d6
        move.w  d6,(COMM).l
        bsr.w   done
        lsr.w   #8,d6
        rts
done:   move.l  #600000,d0
.wait:  cmp.w   (COMM+$8).l,d6
        bne.s   .not
        cmp.w   (COMM+$A).l,d6
        beq.s   .ok
.not:   cmp.b   #$EE,(COMM+$8).l
        beq.s   failed
        cmp.b   #$EE,(COMM+$A).l
        beq.s   failed
        subq.l  #1,d0
        bne.s   .wait
        bra.s   failed
.ok:    move.w  (COMM+$C).l,d3
        move.w  (COMM+$E).l,d4
        rts

; Both SH-2s have written their words; D5 = the check sum. Then let them go on.
handshake:
        move.l  #40000,d0
.m:     subq.l  #1,d0
        beq.w   failed
        cmp.l   #"M_OK",(COMM).l
        bne.s   .m
.s:     subq.l  #1,d0
        beq.w   failed
        cmp.l   #"S_OK",(COMM+4).l
        bne.s   .s
        cmp.w   (COMM+8).l,d5
        bne.w   failed
        moveq   #0,d0
        move.l  d0,(COMM+8).l
        move.l  d0,(COMM+$C).l
        move.l  d0,(COMM+4).l
        move.l  d0,(COMM).l
        rts

; The palette written by the 68000, each word read back
pal_wr: lea     (PALETTE).l,a1          ; D2 = the set's number times $1357
        moveq   #0,d0                   ; i times $0B25
        moveq   #0,d1                   ; i in the high byte
        move.w  #255,d3
.p:     move.w  d0,d4
        add.w   d2,d4
        eor.w   d1,d4
        move.w  d4,(a1)
        cmp.w   (a1)+,d4
        bne.w   failed
        add.w   #$0B25,d0
        add.w   #$0100,d1
        dbra    d3,.p
        rts

; The run length screen: line y from word 256 + 288 y. Each run is read back.
runs:   lea     (FB).l,a1
        moveq   #0,d5                   ; y
.line:  move.w  d5,d0
        mulu    #288,d0
        add.w   #256,d0
        move.w  d0,(a1)+
        and.l   #$FFFF,d0
        add.l   d0,d0
        lea     (FB).l,a0
        add.l   d0,a0
        move.w  d5,d1
        mulu    #13,d1                  ; 13 y + 29 k
        move.w  d5,d2
        add.w   d5,d2
        add.w   d5,d2                   ; 3 y + 37 k
        move.w  d5,d3                   ; y + 5 k
        move.w  #320,a2                 ; dots left
.run:   move.w  d5,d0
        and.w   #15,d0
        beq.s   .short
        subq.w  #1,d0
        beq.s   .long
        moveq   #63,d0
        and.w   d1,d0
        bra.s   .have
.short: moveq   #3,d0
        and.w   d3,d0
        bra.s   .have
.long:  move.w  #255,d0
.have:  move.w  d0,d4
        lsl.w   #8,d4
        move.b  d2,d4
        move.w  d4,(a0)
        cmp.w   (a0)+,d4
        bne.w   failed
        add.w   #29,d1
        add.w   #37,d2
        addq.w  #5,d3
        addq.w  #1,d0
        sub.w   d0,a2
        cmp.w   #0,a2
        bgt.s   .run
        addq.w  #1,d5
        cmp.w   #224,d5
        bne.s   .line
        rts

; Wait for the picture, then for V blank
vblank: move.l  #200000,d0
.pic:   subq.l  #1,d0
        beq.w   failed
        tst.w   (VDP_FB).l
        bmi.s   .pic
.vbl:   subq.l  #1,d0
        beq.w   failed
        tst.w   (VDP_FB).l
        bpl.s   .vbl
        rts

;--- the tests, in work RAM -------------------------------------------------------------
start:  VREG    $8004
        VREG    $8114                   ; display off, Mode 5
        VREG    $8C81
        VREG    $8F02
        TEST    1
        lea     ($000200).l,a0          ; the sum the master's boot ROM makes
        move.l  ($0001A4).l,d0
        addq.l  #1,d0
        sub.l   a0,d0
        lsr.l   #1,d0
        moveq   #0,d5
.sum:   add.w   (a0)+,d5
        subq.l  #1,d0
        bne.s   .sum
        move.w  #$0001,(ADAPTER).l      ; ADEN
        move.w  #$0003,(ADAPTER).l      ; and RES: the SH-2s run
        bsr.w   handshake
        moveq   #0,d6


        TEST    2
        SHOW    0
        IS      VDP,$8000               ; FM = 0: NTSC, blank mode, for the 68000 only
        CMD     OP_PEEK,BOTH+0
        cmp.w   #$FFFF,d3
        bne.w   failed
        cmp.w   #$FFFF,d4
        bne.w   failed
        move.w  #$1234,(FB+$1FFFE).l
        move.w  #$2345,(PALETTE).l
        move.w  #$8003,(ADAPTER).l      ; FM = 1
        IS      VDP,$FFFF
        IS      FB+$1FFFE,$FFFF
        IS      PALETTE,$FFFF
        move.w  #$0083,(VDP).l          ; all three go nowhere
        move.w  #$5555,(FB+$1FFFE).l
        move.w  #$5555,(PALETTE).l
        CMD     OP_PEEK,BOTH+0
        cmp.w   #$8000,d3
        bne.w   failed
        cmp.w   #$8000,d4
        bne.w   failed
        move.w  #$0003,(ADAPTER).l
        IS      FB+$1FFFE,$1234
        IS      PALETTE,$2345
        move.b  #0,(FB+$1FFFF).l        ; a byte of 0 is dropped, another is not
        move.b  #$56,(FB+$1FFFE).l
        IS      FB+$1FFFE,$5634
        move.w  #$0078,(FB+$3FFFE).l    ; the overwrite image
        IS      FB+$1FFFE,$5678
        IS      FB+$3FFFE,$5678
        move.w  #$0078,(FB+$1FFFE).l
        IS      FB+$1FFFE,$0078
        move.w  #$8003,(ADAPTER).l
        CMD     OP_FIFO,MASTER

        TEST    3
        CMD     OP_PAL,MASTER+1
        CMD     OP_PACKED,MASTER
        CMD     OP_SHOW,MASTER+$01
        SHOW    1

        TEST    4
        CMD     OP_SHIFTED,BOTH
        CMD     OP_WAIT,SLAVE+1
        SHOW    0
        CMD     OP_SHOW,SLAVE+$05
        SHOW    2

        TEST    5
        CMD     OP_DIRECT,BOTH
        CMD     OP_WAIT,SLAVE+1
        SHOW    0
        CMD     OP_SHOW,MASTER+$82
        SHOW    3

        TEST    6
        move.w  #$0003,(ADAPTER).l      ; the 68000's turn
        move.w  #2*$1357,d2
        bsr.w   pal_wr                  ; direct colour does not mind
        bsr.w   runs
        bsr.w   vblank
        SHOW    0
.pic:   tst.w   (VDP_FB).l
        bmi.s   .pic
        move.w  (VDP_FB).l,d1
        not.w   d1
        and.w   #1,d1
        move.w  d1,(VDP_FB).l
        move.l  #100000,d0
.swap:  subq.l  #1,d0
        beq.w   failed
        move.w  (VDP_FB).l,d2
        eor.w   d1,d2
        btst    #0,d2
        bne.s   .swap
        move.w  #$0083,(VDP).l
        SHOW    4
        IS      VDP,$8083
        bsr.w   vblank
        move.w  #$8003,(ADAPTER).l

        TEST    7
        CMD     OP_FILLED,SLAVE
        CMD     OP_WAIT,MASTER+1
        SHOW    0
        CMD     OP_SHOW,SLAVE+$01
        SHOW    5

        TEST    8
        CMD     OP_MIXED,BOTH
        CMD     OP_WAIT,MASTER+1
        SHOW    0
        CMD     OP_SHOW,MASTER+$01
        SHOW    6
        CMD     OP_SPLIT,MASTER+2
        SHOW    0

        TEST    9
        move.w  #$0003,(ADAPTER).l
        bsr.w   vblank
.pic2:  tst.w   (VDP_FB).l
        bmi.s   .pic2
        move.w  #3*$1357,d2
        bsr.w   pal_wr                  ; a few accesses in each line's blank
        move.w  #$8003,(ADAPTER).l
        CMD     OP_BLANK,MASTER
        CMD     OP_WAIT,SLAVE+1
        SHOW    7
        CMD     OP_WAIT,SLAVE+2
        SHOW    0

        TEST    10
.end:   bra.s   .end

code_end:

;--- the SH-2s' program -----------------------------------------------------------------
        org     $001000
sh2_image:
        incbin  "sw/out/s32x_gate4_sh2.bin"
sh2_image_end:
rom_end:
