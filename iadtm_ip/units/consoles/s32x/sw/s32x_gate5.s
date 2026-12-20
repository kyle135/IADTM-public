; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; 32X Gate 5 cartridge test (self-written): both machines' pictures in one, and the PWM.
; The SH-2s' half is sw/s32x_gate5_sh2.c, which has the 32X's formulas and the commands.
; hvl/s32x_gate5_tb.sv compares every pixel and every pulse width. The bench port is in
; unmapped space:
;   BENCH_TEST  W  the test now running; 11 = all done
;   BENCH_FAIL  W  a check failed: the test id ($EE: an unexpected exception)
;   BENCH_SHOW  W  the screen that is on show from the next line 0 on; 0: none to check
;
;   1  both SH-2s started by the boot ROMs
;   2  screen 1: the Mega Drive's two planes and a sprite alone, 320 pixels
;   3  screen 2: the 32X's direct colour with them, PRI = 1 from line 112 on
;   4  screen 3: the 32X's packed pixels with the Mega Drive at 256 pixels, the same PRI
;   5  screen 4: the 32X's picture with the Mega Drive's display off
;   6  screen 5: the 32X blank, the Mega Drive at 256 pixels
;   7  PWM: 200 pairs of widths from the master, by FULL; a PSG tone beside it
;   8  the same from the slave's DMA channel 1, by DREQ1
;   9  from the 68000, sides exchanged: both registers, the mono register, single bytes
;  10  the SH-2s' serial link: both ways, asynchronous and clocked, by polling, interrupts
;      and DMA (sw/s32x_gate5_sh2.c)
;
; The Mega Drive's picture: tile t has at (x, y) colour ((x xor y) + t) and 15, and 0 where
; x + y + t is a multiple of 4. Plane A's cell (cx, cy) is tile (3 cx + cy) and 31 in palette
; cy and 3, plane B's tile ((cx + 2 cy) and 15) + 16 in palette 3. A sprite of 4 by 4 tiles
; from tile 8, palette 2, is at (100, 60). Colour i is (i * $135 + $222) and $EEE.
;
; Registers: D7 = current test id, D6 = the command's running number.
;---------------------------------------------------------------------------------------

ADAPTER         equ     $A15100         ; D15 FM
PWM             equ     $A15130
COMM            equ     $A15120
VDP_DATA        equ     $C00000
VDP_CTRL        equ     $C00004
PSG             equ     $C00011
BENCH_TEST      equ     $BFFFF0
BENCH_FAIL      equ     $BFFFF4
BENCH_SHOW      equ     $BFFFF8
RAM             equ     $FF0000         ; the program's copy
STACK_TOP       equ     $00FFFE00
FIXED           equ     $880000
TIMEOUT         equ     $FFFF

OP_PAL          equ     1
OP_PACKED       equ     2
OP_DIRECT       equ     3
OP_SHOW         equ     4
OP_WAIT         equ     5
OP_SPLIT        equ     6
OP_MODE         equ     7
OP_PLAY         equ     8
OP_DMA          equ     9
OP_SCI          equ     10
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

        org     $000000
        dc.l    STACK_TOP
        dc.l    boot
        rept    62
        dc.l    exception
        endr

        org     $000100
        dc.b    "SEGA 32X        "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "32X GATE 5 TEST                                 "
        dc.b    "32X GATE 5 TEST                                 "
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
        dc.b    "IADTM GATE5 TEST"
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

; The Mega Drive's tiles, planes, sprite and colours
picture:
        lea     (VDP_DATA).l,a0
        move.l  #$40000000,(VDP_CTRL).l ; VRAM $0000
        moveq   #0,d5                   ; tile
.tile:  moveq   #0,d4                   ; y
.row:   moveq   #0,d3                   ; x
        moveq   #0,d0
.dot:   lsl.l   #4,d0
        move.w  d3,d1
        add.w   d4,d1
        add.w   d5,d1
        and.w   #3,d1
        beq.s   .none
        move.w  d3,d1
        eor.w   d4,d1
        add.w   d5,d1
        and.w   #15,d1
        or.w    d1,d0
.none:  addq.w  #1,d3
        cmp.w   #8,d3
        bne.s   .dot
        move.l  d0,(a0)
        addq.w  #1,d4
        cmp.w   #8,d4
        bne.s   .row
        addq.w  #1,d5
        cmp.w   #32,d5
        bne.s   .tile

        move.l  #$40000003,(VDP_CTRL).l ; plane A, $C000: 64 by 32 cells
        moveq   #0,d4
.ay:    moveq   #0,d3
.ax:    move.w  d3,d0
        add.w   d3,d0
        add.w   d3,d0
        add.w   d4,d0
        and.w   #31,d0
        move.w  d4,d1
        and.w   #3,d1
        ror.w   #3,d1                   ; D14-D13
        or.w    d1,d0
        move.w  d0,(a0)
        addq.w  #1,d3
        cmp.w   #64,d3
        bne.s   .ax
        addq.w  #1,d4
        cmp.w   #32,d4
        bne.s   .ay

        move.l  #$60000003,(VDP_CTRL).l ; plane B, $E000
        moveq   #0,d4
.by:    moveq   #0,d3
.bx:    move.w  d4,d0
        add.w   d4,d0
        add.w   d3,d0
        and.w   #15,d0
        add.w   #$6010,d0
        move.w  d0,(a0)
        addq.w  #1,d3
        cmp.w   #64,d3
        bne.s   .bx
        addq.w  #1,d4
        cmp.w   #32,d4
        bne.s   .by

        move.l  #$78000003,(VDP_CTRL).l ; the sprite, $F800
        move.l  #$00BC0F00,(a0)         ; y 60, 4 by 4, the last one
        move.l  #$C00800E4,(a0)         ; in front, palette 2, tile 8, x 100
        move.l  #$7C000003,(VDP_CTRL).l ; no scroll, $FC00
        move.l  #0,(a0)
        move.l  #$40000010,(VDP_CTRL).l
        move.l  #0,(a0)
        move.l  #$C0000000,(VDP_CTRL).l ; colours
        move.w  #$222,d0
        moveq   #63,d3
.col:   move.w  d0,d1
        and.w   #$EEE,d1
        move.w  d1,(a0)
        add.w   #$135,d0
        dbra    d3,.col
        rts

; Wait until the register at (A1) is not FULL
room:   move.w  #TIMEOUT,d0
.w:     tst.w   (a1)
        bpl.s   .ok
        dbra    d0,.w
        bra.w   failed
.ok:    rts

;--- the tests, in work RAM -------------------------------------------------------------
start:  VREG    $8004
        VREG    $8104                   ; display off, Mode 5
        VREG    $8230                   ; plane A $C000, B $E000, sprites $F800
        VREG    $8407
        VREG    $857C
        VREG    $8700                   ; backdrop: colour 0
        VREG    $8B00
        VREG    $8C81                   ; 320 pixels
        VREG    $8D3F                   ; scroll table $FC00
        VREG    $8F02
        VREG    $9001                   ; planes of 64 by 32
        VREG    $9100                   ; no window
        VREG    $9200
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
        bsr.w   picture
        move.w  #$8003,(ADAPTER).l      ; the 32X's VDP is the SH-2s' from here on
        VREG    $8144                   ; display on
        CMD     OP_WAIT,MASTER+1
        SHOW    1
        CMD     OP_PAL,MASTER+1
        CMD     OP_DIRECT,BOTH
        CMD     OP_WAIT,MASTER+1

        TEST    3
        SHOW    0
        CMD     OP_SHOW,MASTER+$02
        CMD     OP_WAIT,SLAVE+1
        SHOW    2
        CMD     OP_SPLIT,MASTER+2
        SHOW    0

        TEST    4
        CMD     OP_PACKED,SLAVE
        CMD     OP_SHOW,SLAVE+$01
        VREG    $8C00                   ; 256 pixels
        SHOW    3
        CMD     OP_SPLIT,MASTER+1
        SHOW    0

        TEST    5
        VREG    $8104                   ; display off
        SHOW    4
        CMD     OP_WAIT,MASTER+2
        SHOW    0

        TEST    6
        VREG    $8144
        CMD     OP_MODE,MASTER+0
        SHOW    5
        CMD     OP_WAIT,MASTER+2
        SHOW    0

        TEST    7
        move.b  #$8A,(PSG).l            ; tone 0: 3.58 MHz / 32 / 10
        move.b  #$00,(PSG).l
        move.b  #$94,(PSG).l
        CMD     OP_PLAY,MASTER

        TEST    8
        CMD     OP_DMA,SLAVE

        TEST    9
        move.w  #$0F8A,(PWM).l          ; TM and RTP are the SH-2s': no change
        cmp.w   #$010A,(PWM).l
        bne.w   failed
        moveq   #0,d3                   ; k
        moveq   #1,d4                   ; left: 1 + 37 k mod 1040
        move.w  #501,d5                 ; right: 1 + (91 k + 500) mod 1040
.next:  lea     (PWM+4).l,a1
        bsr.w   room
        lea     (PWM+6).l,a1
        bsr.w   room
        btst    #0,d3
        bne.s   .mono
        move.w  d4,(PWM+4).l
        move.w  d5,d0                   ; the right one in bytes
        lsr.w   #8,d0
        move.b  d0,(PWM+6).l
        move.b  d5,(PWM+7).l
        bra.s   .step
.mono:  move.w  d4,(PWM+8).l            ; odd k: the left one for both
.step:  add.w   #37,d4
        cmp.w   #1040,d4
        bls.s   .l
        sub.w   #1040,d4
.l:     add.w   #91,d5
        cmp.w   #1040,d5
        bls.s   .r
        sub.w   #1040,d5
.r:     addq.w  #1,d3
        cmp.w   #200,d3
        bne.s   .next
        move.w  #TIMEOUT,d0
.drain: btst    #6,(PWM+8).l            ; EMPTY
        bne.s   .done
        dbra    d0,.drain
        bra.w   failed
.done:  move.w  #2000,d0                ; a few cycles more: the last width stays
.hold:  dbra    d0,.hold

        TEST    10
        CMD     OP_SCI,BOTH
        cmp.w   #6,d3                   ; both did all six steps
        bne.w   failed
        cmp.w   #6,d4
        bne.w   failed

        TEST    11
.end:   bra.s   .end

code_end:

;--- the SH-2s' program -----------------------------------------------------------------
        org     $001000
sh2_image:
        incbin  "sw/out/s32x_gate5_sh2.bin"
sh2_image_end:
rom_end:
