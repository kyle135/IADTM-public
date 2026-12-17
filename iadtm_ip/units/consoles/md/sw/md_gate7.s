; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Mega Drive Gate 7 cartridge test (self-written; see ../README.md): the VDP's DMA from
; the 68000. Tests 1-8 check transfers by reading the memories back through the ports;
; tests 9-13 are Gate 6's five screens, uploaded by DMA, for the bench to compare with
; the same reference frames.
;
; hvl/md_gate7_tb.sv runs it and reads the bench port in unmapped space:
;   BENCH_TEST  W  the test now running (1-13); 14 = all done
;   BENCH_FAIL  W  a check failed: the test id ($EE: an unexpected exception)
;   BENCH_SHOT  W  screen n is up: compare the next whole frame with frame n
;
;   1  cartridge to VRAM            5  VRAM copy
;   2  work RAM to CRAM and VSRAM   6  the command's second word and a register write in
;   3  the source's 128 KiB wrap       one MOVE.L: the write must come after the DMA
;   4  VRAM fill, polling busy      7  DMA on active lines while the Z80 reads the
;   8  64 KiB fill: clears VRAM        cartridge through its window
; Registers: D7 = current test id.
;---------------------------------------------------------------------------------------

VCOUNT          equ     $FF0000         ; word: V-interrupts taken
BUF             equ     $FF8000         ; work RAM source
VDP_DATA        equ     $C00000
VDP_CTRL        equ     $C00004
Z80             equ     $A00000
Z_STATE         equ     Z80+$1F00
Z_ERR           equ     Z80+$1F01
Z_EXPECT        equ     Z80+$1F02
Z_LOOPS         equ     Z80+$1F03
BUSREQ          equ     $A11100
ZRESET          equ     $A11200
BENCH_TEST      equ     $BFFFF0
BENCH_FAIL      equ     $BFFFF4
BENCH_SHOT      equ     $BFFFF8
STACK_TOP       equ     $00FFFE00
PASS_PC         equ     $000200
FAIL_PC         equ     $000210
TIMEOUT         equ     $FFFF           ; polls before a wait counts as failed
FIRST_SCREEN    equ     9               ; the test id of screen 0
VRAM_W          equ     $40000080       ; DMA commands (add the address)
CRAM_W          equ     $C0000080
VSRAM_W         equ     $40000090
VRAM_CP         equ     $000000C0

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        endm

VREG    macro   ; register word
        move.w  #\1,(VDP_CTRL).l
        endm

; A DMA: source (68000 byte address, or VRAM address x 2), length, register 23's top
; bits, command long.
DMA     macro
        move.l  #\1,d0
        move.l  #\2,d1
        move.w  #\3,d3
        move.l  #\4,d2
        bsr.w   dma
        endm

;--- vectors ----------------------------------------------------------------------------
        org     $000000
        dc.l    STACK_TOP
        dc.l    start
        rept    28
        dc.l    exception               ; 2-29
        endr
        dc.l    int6                    ; 30: level 6 autovector (V-interrupt)
        rept    33
        dc.l    exception               ; 31-63
        endr

        org     $000100
        dc.b    "SEGA MEGA DRIVE "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "MD GATE 7 TEST                                  "
        dc.b    "MD GATE 7 TEST                                  "

        org     PASS_PC
pass:   bra.s   pass

        org     FAIL_PC
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

int6:   addq.w  #1,(VCOUNT).l
        rte

;--- helpers ----------------------------------------------------------------------------
; Wait until D0 more V-interrupts have been taken.
wait_vints:
        add.w   (VCOUNT).l,d0
        move.l  #TIMEOUT*4,d6
.w:     cmp.w   (VCOUNT).l,d0
        beq.s   .ok
        subq.l  #1,d6
        bne.s   .w
        bra.w   failed
.ok:    rts

; Start a DMA: D0 = source byte address, D1 = length, D3 = register 23's top bits, D2 =
; command. The 68000 goes on once a 68000-bus transfer is done; a fill waits for its data.
dma:    lsr.l   #1,d0
        lea     VDP_CTRL,a6
        move.w  #$9300,d4
        move.b  d1,d4
        move.w  d4,(a6)
        lsr.w   #8,d1
        move.w  #$9400,d4
        move.b  d1,d4
        move.w  d4,(a6)
        move.w  #$9500,d4
        move.b  d0,d4
        move.w  d4,(a6)
        lsr.l   #8,d0
        move.w  #$9600,d4
        move.b  d0,d4
        move.w  d4,(a6)
        lsr.l   #8,d0
        move.w  #$9700,d4
        move.b  d0,d4
        or.b    d3,d4
        move.w  d4,(a6)
        move.l  d2,(a6)
        rts

; Wait until no DMA runs and the FIFO is empty.
wait_dma:
        move.l  #TIMEOUT*4,d6
.w:     move.w  (VDP_CTRL).l,d0
        and.w   #$0202,d0
        cmp.w   #$0200,d0
        beq.s   .ok
        subq.l  #1,d6
        bne.s   .w
        bra.w   failed
.ok:    rts

; Read command D0, then compare D1 + 1 data-port words with those at A0.
verify: move.l  d0,(VDP_CTRL).l
        lea     VDP_DATA,a1
.v:     move.w  (a1),d2
        cmp.w   (a0)+,d2
        bne.w   failed
        dbra    d1,.v
        rts

; Compare D1 + 1 data-port words with D2 (a read command is already set).
verify_same:
        lea     VDP_DATA,a1
.v:     cmp.w   (a1),d2
        bne.w   failed
        dbra    d1,.v
        rts

; Write the register words at A0 (ending with 0).
set_regs:
        move.w  (a0)+,d0
        beq.s   .done
        move.w  d0,(VDP_CTRL).l
        bra.s   set_regs
.done:  rts

; Upload the blocks at A0 by DMA: {command long, 8-word groups - 1, words}, ending with a
; 0 command.
dma_blocks:
        VREG    $8134                   ; display off, DMA on
.block: move.l  (a0)+,d2
        beq.s   .done
        or.b    #$80,d2                 ; CD5
        moveq   #0,d1
        move.w  (a0)+,d1
        addq.w  #1,d1
        lsl.w   #3,d1                   ; words
        move.l  a0,d0
        move.w  d1,d5
        add.w   d5,d5
        add.w   d5,a0                   ; past the data (under 32 KiB a block)
        moveq   #0,d3
        bsr.w   dma
        bra.s   .block
.done:  rts

z80_get:
        move.w  #$0100,(BUSREQ).l
        move.w  #TIMEOUT,d6
.w:     btst    #0,(BUSREQ).l
        beq.s   .ok
        dbra    d6,.w
        bra.w   failed
.ok:    rts

z80_put:
        move.w  #$0000,(BUSREQ).l
        rts

;--- tests ------------------------------------------------------------------------------
        org     $000400
start:
        move.w  #$2700,sr
        clr.w   (VCOUNT).l
        VREG    $8004
        VREG    $8134                   ; display off, V-interrupt on, DMA on, Mode 5
        VREG    $8500                   ; sprite table at $0000
        VREG    $8C81                   ; H40
        VREG    $8F02

        ; 1: 2,048 words of the cartridge to VRAM $4000, then one word.
        TEST    1
        DMA     scr0_blocks+6,2048,0,VRAM_W
        lea     scr0_blocks+6,a0
        move.l  #$00000000,d0
        move.w  #2047,d1
        bsr.w   verify
        DMA     scr0_blocks+8,1,0,VRAM_W+$30000000
        lea     scr0_blocks+8,a0
        move.l  #$30000000,d0
        moveq   #0,d1
        bsr.w   verify

        ; 2: work RAM to CRAM and VSRAM.
        TEST    2
        lea     BUF,a0
        move.w  #$0135,d0
        moveq   #63,d1
.fill:  move.w  d0,d2
        and.w   #$0EEE,d2               ; only bits CRAM keeps
        move.w  d2,(a0)+
        add.w   #$0357,d0
        dbra    d1,.fill
        DMA     BUF,64,0,CRAM_W
        lea     BUF,a0
        move.l  #$00000020,d0
        moveq   #63,d1
        bsr.w   verify
        DMA     BUF+16,40,0,VSRAM_W
        lea     BUF+16,a0
        moveq   #39,d1
        move.l  #$00000010,(VDP_CTRL).l
        lea     VDP_DATA,a1
.vs:    move.w  (a1),d2
        move.w  (a0)+,d3
        and.w   #$07FF,d3
        cmp.w   d3,d2
        bne.w   failed
        dbra    d1,.vs

        ; 3: from $01FFF0: eight words, then on from $000000.
        TEST    3
        DMA     $01FFF0,40,0,VRAM_W+$10000000
        lea     $01FFF0,a0
        move.l  #$10000000,d0
        moveq   #7,d1
        bsr.w   verify
        lea     0.w,a0
        moveq   #31,d1
        bsr.w   .more
        bra.s   .t4
.more:  lea     VDP_DATA,a1
.m:     move.w  (a1),d2
        cmp.w   (a0)+,d2
        bne.w   failed
        dbra    d1,.m
        rts

        ; 4: a fill of 1,000 bytes: busy before the data write, then until the end.
.t4:    TEST    4
        VREG    $8F01
        DMA     0,1001,$80,VRAM_W+$20000000
        move.w  (VDP_CTRL).l,d0
        btst    #1,d0
        beq.w   failed
        move.w  #$6969,(VDP_DATA).l
        move.w  (VDP_CTRL).l,d0
        btst    #1,d0
        beq.w   failed
        bsr.w   wait_dma
        VREG    $8F02
        move.l  #$20000000,(VDP_CTRL).l
        move.w  #500,d1
        move.w  #$6969,d2
        bsr.w   verify_same

        ; 5: copy 512 bytes of the cartridge data in VRAM $0000 to $5000.
        TEST    5
        VREG    $8F01
        DMA     0,512,$C0,VRAM_CP+$10000000
        bsr.w   wait_dma
        VREG    $8F02
        lea     scr0_blocks+6,a0
        move.l  #$10000000,d0
        move.w  #255,d1
        bsr.w   verify

        ; 6: registers by hand, the command's first word, then a MOVE.L of its second
        ; word and a write of register 15: the increment must change after the DMA.
        TEST    6
        VREG    $9300
        VREG    $9401                   ; 256 words
        move.l  #(scr0_blocks+$406)/2,d0
        move.w  #$9500,d1
        move.b  d0,d1
        move.w  d1,(VDP_CTRL).l
        lsr.l   #8,d0
        move.w  #$9600,d1
        move.b  d0,d1
        move.w  d1,(VDP_CTRL).l
        VREG    $9700
        VREG    $6000                   ; VRAM write $2000...
        move.l  #$00808F04,(VDP_CTRL).l ; ...with CD5; register 15 = 4
        move.l  #$20000000,(VDP_CTRL).l ; read back, every other word
        lea     scr0_blocks+$406,a0
        lea     VDP_DATA,a1
        moveq   #127,d1
.f1:    move.w  (a1),d2
        cmp.w   (a0),d2
        bne.w   failed
        addq.l  #4,a0
        dbra    d1,.f1
        VREG    $8F02
        move.l  #$20000000,d0
        lea     scr0_blocks+$406,a0
        move.w  #255,d1
        bsr.w   verify

        ; 7: start the Z80 summing the cartridge, then 24 transfers with the display on.
        TEST    7
        move.w  #$0100,(BUSREQ).l
        move.w  #$0100,(ZRESET).l
        lea     z80_prog,a0
        lea     Z80,a1
        move.w  #z80_end-z80_prog-1,d0
.load:  move.b  (a0)+,(a1)+
        dbra    d0,.load
        lea     $000400,a0
        moveq   #0,d1
        move.w  #255,d0
.sum:   add.b   (a0)+,d1
        dbra    d0,.sum
        move.b  #0,(Z_STATE).l
        move.b  d1,(Z_EXPECT).l
        move.w  #$0000,(ZRESET).l
        nop
        nop
        nop
        nop
        move.w  #$0100,(ZRESET).l
        bsr.w   z80_put
        move.w  #$2500,sr
        moveq   #1,d0
        bsr.w   wait_vints
        VREG    $8174                   ; display on, DMA on
        moveq   #23,d5
.many:  DMA     scr0_blocks+$806,300,0,VRAM_W+$20000000
        lea     scr0_blocks+$806,a0
        move.l  #$20000000,d0
        moveq   #31,d1
        bsr.w   verify
        dbra    d5,.many
        VREG    $8134
        move.l  #$20000000,d0
        lea     scr0_blocks+$806,a0
        move.w  #299,d1
        bsr.w   verify
        bsr.w   z80_get
        cmp.b   #$5A,(Z_STATE).l
        bne.w   failed
        tst.b   (Z_ERR).l
        bne.w   failed
        cmp.b   #4,(Z_LOOPS).l
        blo.w   failed
        move.w  #$0000,(ZRESET).l       ; stop it
        bsr.w   z80_put

        ; 8: clear VRAM with a fill of length 0 (65,536 bytes), and CRAM and VSRAM from
        ; work RAM, for the screens.
        TEST    8
        VREG    $8F01
        DMA     0,0,$80,VRAM_W
        move.w  #$0000,(VDP_DATA).l
        bsr.w   wait_dma
        VREG    $8F02
        move.l  #$00000000,(VDP_CTRL).l
        move.w  #$7FFF,d1
        moveq   #0,d2
        bsr.w   verify_same
        lea     BUF,a0
        moveq   #63,d1
.clr:   clr.w   (a0)+
        dbra    d1,.clr
        DMA     BUF,64,0,CRAM_W
        DMA     BUF,40,0,VSRAM_W

        ; 9-13: the screens.
        moveq   #0,d5
.screen:
        move.w  d5,d7
        add.w   #FIRST_SCREEN,d7
        move.w  d7,(BENCH_TEST).l
        moveq   #1,d0                   ; set up just after a V-interrupt
        bsr.w   wait_vints
        move.w  d5,-(sp)
        move.w  d5,d4
        lsl.w   #4,d4                   ; 16 bytes a table entry
        lea     screen_table,a2
        add.w   d4,a2
        move.l  0(a2),a0
        bsr.w   set_regs
        move.l  4(a2),a0
        bsr.w   dma_blocks
        move.l  8(a2),a0
        bsr.w   set_regs
        bsr.w   wait_dma
        move.w  (sp)+,d5
        VREG    DISPLAY_ON
        moveq   #1,d0
        bsr.w   wait_vints
        move.w  (VDP_CTRL).l,d0         ; clear the sprite flags
        move.w  d5,(BENCH_SHOT).l
        moveq   #1,d0
        bsr.w   wait_vints
        move.w  (VDP_CTRL).l,d0         ; the flags over the frame compared
        and.w   #$0060,d0
        cmp.w   12(a2),d0
        bne.w   failed
        addq.w  #1,d5
        cmp.w   #NSCREENS,d5
        bne.w   .screen
        move.w  #FIRST_SCREEN+NSCREENS,(BENCH_TEST).l
        move.w  #$2700,sr
        jmp     (PASS_PC).l

;--- data -------------------------------------------------------------------------------
        even
z80_prog:
        incbin  "sw/out/md_gate7_z80.bin"
z80_end:
        even
        include "sw/out/md_gate6_data.inc"
