; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; 32X Gate 3 cartridge test (self-written): the FIFO with the SH-2s' DMA channel 0, and
; the cartridge shared by the 68000, the Z80, the Mega Drive VDP's DMA and both SH-2s.
; The SH-2s' half is sw/s32x_gate3_sh2.c, which describes the commands. The cartridge is
; 4 MiB; from $10000 up hvl/s32x_gate3_tb.sv fills it with a word that is different in
; each bank: the one at word address i is (7 i) xor (i / 8192).
; The bench port is in unmapped space:
;   BENCH_TEST  W  the test now running; 10 = all done
;   BENCH_FAIL  W  a check failed: the test id ($EE: an unexpected exception)
;
;   1  both SH-2s started by the boot ROMs
;   2  the FIFO by hand: FULL, 68S, the length, words nobody should get
;   3  DMA channel 0 of the master, 4 to 4,096 words    4  of the slave
;   5  a transfer cut short by 68S = 0, then a whole one
;   6  the four banks and the fixed window: 68000, VDP DMA, Z80
;   7  the same while both SH-2s read the ROM, with the 68000's code in the window too
;   8  RV = 1 and VDP DMA from $000000 up, again and again, while they read
;   9  65,536 words (length 0) from the ROM to the master while both SH-2s read the ROM
;
; Registers: D7 = current test id, D6 = the command's running number.
;---------------------------------------------------------------------------------------

VDP_DATA        equ     $C00000
VDP_CTRL        equ     $C00004
Z80             equ     $A00000
Z_CMD           equ     Z80+$1F00
Z_BUF           equ     Z80+$1E00
BUSREQ          equ     $A11100
ZRESET          equ     $A11200
ADAPTER         equ     $A15100
BANK_REG        equ     $A15104
DREQ            equ     $A15106         ; D7 FULL, D2 68S, D0 RV
DREQ_SRC        equ     $A15108
DREQ_DST        equ     $A1510C
DREQ_LEN        equ     $A15110
FIFO            equ     $A15112
COMM            equ     $A15120
BENCH_TEST      equ     $BFFFF0
BENCH_FAIL      equ     $BFFFF4
RAM             equ     $FF0000         ; the program's copy
STACK_TOP       equ     $00FFFE00
FIXED           equ     $880000
BANKED          equ     $900000
TIMEOUT         equ     $FFFF

OP_FIFO         equ     1
OP_PEEK         equ     2
OP_DMA          equ     3
OP_DONE         equ     4
OP_STOP         equ     5
OP_ROMS         equ     6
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

; The word at $A15106 is \1, and the length \2
STATE   macro
        cmp.w   #\1,(DREQ).l
        bne.w   failed
        cmp.w   #\2,(DREQ_LEN).l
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
        dc.b    "32X GATE 3 TEST                                 "
        dc.b    "32X GATE 3 TEST                                 "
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
        dc.b    "IADTM GATE3 TEST"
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
done:   move.l  #60000,d0
.wait:  cmp.w   (COMM+$8).l,d6
        bne.s   .not
        cmp.w   (COMM+$A).l,d6
        beq.s   .ok
.not:   subq.l  #1,d0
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

z80_get:
        move.w  #$0100,(BUSREQ).l
        move.w  #TIMEOUT,d3
.w:     btst    #0,(BUSREQ).l
        beq.s   .ok
        dbra    d3,.w
        bra.w   failed
.ok:    rts

z80_put:
        move.w  #$0000,(BUSREQ).l
        rts

; Ask the Z80 for command D2 on D1 bytes at 68000 address D0, and wait until it is done.
; Returns with the Z80 stopped.
z80_do: bsr.s   z80_get
        lea     (Z_CMD).l,a3
        move.b  d1,1(a3)
        move.l  d0,d3
        move.b  d3,2(a3)                ; window address: $8000 + A14-A0
        lsr.l   #8,d3
        or.b    #$80,d3
        move.b  d3,3(a3)
        move.l  d0,d3
        lsr.l   #8,d3
        lsr.l   #7,d3
        move.b  d3,4(a3)                ; bank: A23-A15
        lsr.l   #8,d3
        move.b  d3,5(a3)
        move.b  d2,(a3)
        move.w  #TIMEOUT,d5
.wait:  bsr.s   z80_put
        moveq   #60,d4
.d:     dbra    d4,.d
        bsr.s   z80_get
        tst.b   (a3)
        beq.s   .done
        dbra    d5,.wait
        bra.w   failed
.done:  rts

; Both SH-2s start reading the ROM; roms_off stops them and takes their verdict
roms_on:
        move.w  #BOTH,(COMM+2).l
        addq.w  #1,d6
        bset    #7,d6
        lsl.w   #8,d6
        move.b  #OP_ROMS,d6
        move.w  d6,(COMM).l
        rts
roms_off:
        move.w  #0,(COMM+2).l
        bsr.w   done
        lsr.w   #8,d6
        cmp.w   #4,d3                   ; rounds of 16 reads
        bcs.w   failed
        cmp.w   #4,d4
        bcs.w   failed
        rts

; D3 = the ROM's word at byte offset D0. Uses D4.
pattern:
        move.l  d0,d4
        lsr.l   #1,d4
        move.w  d4,d3
        mulu    #7,d3
        lsr.l   #8,d4
        lsr.l   #5,d4
        eor.w   d4,d3
        rts

; D1 words at A0 are the ROM's from offset D0 on
rom_chk:
        subq.w  #1,d1
.r:     bsr.s   pattern
        cmp.w   (a0)+,d3
        bne.w   failed
        addq.l  #2,d0
        dbra    d1,.r
        rts

; VDP DMA of D1 words from 68000 address D2, the ROM's offset D0, to VRAM $4000
dma_chk:
        lea     (VDP_CTRL).l,a6
        lsr.l   #1,d2
        move.w  #$9300,d4
        move.b  d1,d4
        move.w  d4,(a6)
        move.w  d1,d3
        lsr.w   #8,d3
        move.w  #$9400,d4
        move.b  d3,d4
        move.w  d4,(a6)
        move.w  #$9500,d4
        move.b  d2,d4
        move.w  d4,(a6)
        lsr.l   #8,d2
        move.w  #$9600,d4
        move.b  d2,d4
        move.w  d4,(a6)
        lsr.l   #8,d2
        move.w  #$9700,d4
        move.b  d2,d4
        and.b   #$7F,d4
        move.w  d4,(a6)
        move.l  #$40000081,(a6)         ; VRAM write at $4000, DMA
        move.l  #$00000001,(a6)         ; VRAM read at $4000
        subq.w  #1,d1
.v:     bsr.s   pattern
        cmp.w   (VDP_DATA).l,d3
        bne.w   failed
        addq.l  #2,d0
        dbra    d1,.v
        rts

; The Z80 reads 16 bytes at 68000 address D0, the ROM's offset D5
z80_chk:
        move.l  d5,-(sp)
        moveq   #16,d1
        moveq   #1,d2
        bsr.w   z80_do
        move.l  (sp)+,d0
        lea     (Z_BUF).l,a0
        moveq   #7,d1
.b:     bsr.w   pattern
        move.b  (a0)+,d2                ; a byte at a time: the Z80's RAM is 8 bits wide
        lsl.w   #8,d2
        move.b  (a0)+,d2
        cmp.w   d2,d3
        bne.w   failed
        addq.l  #2,d0
        dbra    d1,.b
        bra.w   z80_put

; Every bank and the fixed window, with all three readers. A5 = the ROM reader to use.
windows:
        lea     places(pc),a4
.next:  move.l  (a4)+,d5                ; ROM offset
        beq.s   .end
        move.l  d5,d0
        swap    d0
        lsr.w   #4,d0
        move.w  d0,(BANK_REG).l
        move.l  d5,d2
        and.l   #$FFFFF,d2
        add.l   #BANKED,d2              ; its address in the banked window
        bsr.s   .three
        cmp.l   #$80000,d5
        bcc.s   .next
        move.w  #3,(BANK_REG).l         ; the fixed window does not follow the bank
        move.l  d5,d2
        add.l   #FIXED,d2
        bsr.s   .three
        bra.s   .next
.end:   rts
.three: move.l  d2,-(sp)
        move.l  d2,a0
        move.l  d5,d0
        moveq   #60,d1
        jsr     (a5)
        move.l  (sp),d2
        move.l  d5,d0
        moveq   #120,d1
        bsr.w   dma_chk
        move.l  (sp)+,d0
        movem.l d5/a4-a5,-(sp)
        bsr.w   z80_chk
        movem.l (sp)+,d5/a4-a5
        rts

; The DREQ registers for a transfer of D1 words from ROM offset D0 to the SH-2s' D2
dreq_set:
        move.w  #0,(DREQ).l
        move.l  d0,(DREQ_SRC).l
        move.l  d2,(DREQ_DST).l
        move.w  d1,(DREQ_LEN).l
        move.w  #$0004,(DREQ).l
        rts

; Write D1 words from ROM offset D0 (below $80000) to the FIFO, as Sega's Supplement 1
; has it: look at FULL before each four
send:   lea     (FIXED).l,a0
        add.l   d0,a0
        lea     (FIFO).l,a1
        lea     (DREQ+1).l,a2
        lsr.w   #2,d1
        subq.w  #1,d1
        and.w   #$3FFF,d1               ; 0: 16,384 times four
.four:  move.w  #TIMEOUT,d3
.full:  tst.b   (a2)
        bpl.s   .room
        dbra    d3,.full
        bra.w   failed
.room:  move.w  (a0)+,(a1)
        move.w  (a0)+,(a1)
        move.w  (a0)+,(a1)
        move.w  (a0)+,(a1)
        dbra    d1,.four
        rts

; A whole transfer to the SH-2 in D5: offset D0, words D1, destination D2
transfer:
        movem.l d0-d1,-(sp)
        bsr.s   dreq_set
        move.w  #OP_DMA,d0
        move.w  d5,d1
        bsr.w   command
        movem.l (sp)+,d0-d1
        bsr.s   send
        STATE   $0000,0
        move.w  #OP_DONE,d0
        move.w  d5,d1
        bra.w   command

; The transfers of the list, to the SH-2 in D5
transfers:
        lea     lengths(pc),a4
.next:  move.w  (a4)+,d1
        beq.s   .end
        move.l  (a4)+,d0
        move.l  (a4)+,d2
        bsr.s   transfer
        bra.s   .next
.end:   rts

;--- the tests, in work RAM -------------------------------------------------------------
start:  VREG    $8004
        VREG    $8114                   ; display off, DMA on, Mode 5
        VREG    $8C81
        VREG    $8F02
        move.w  #$0100,(ZRESET).l       ; the Z80's program
        bsr.w   z80_get
        lea     z80_prog(pc),a0
        lea     (Z80).l,a1
        move.w  #z80_prog_end-z80_prog-1,d0
.load:  move.b  (a0)+,(a1)+
        dbra    d0,.load
        clr.b   (Z_CMD).l
        move.w  #$0000,(ZRESET).l
        moveq   #40,d0
.rst:   dbra    d0,.rst
        move.w  #$0100,(ZRESET).l
        bsr.w   z80_put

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
        move.l  #$12340,d0
        move.w  #16,d1
        move.l  #$06010000,d2
        lea     (FIXED+$12340).l,a0
        lea     (FIFO).l,a1
        move.w  (a0),(a1)               ; 68S = 0: goes nowhere
        bsr.w   dreq_set
        CMD     OP_FIFO,BOTH            ; they start at the source register's word
        STATE   $0004,16
        move.l  (a0)+,d0                ; four words: a block, and room for another
        swap    d0
        move.w  d0,(a1)
        swap    d0
        move.w  d0,(a1)
        move.w  (a0)+,(a1)
        STATE   $0004,13
        move.w  (a0)+,(a1)
        STATE   $0004,12
        move.w  (a0)+,(a1)
        move.w  (a0)+,(a1)
        move.w  (a0)+,(a1)
        STATE   $0004,9
        move.w  (a0)+,(a1)
        STATE   $0084,8
        move.w  (a0),(a1)               ; full: goes nowhere
        STATE   $0084,8
        CMD     OP_PEEK,BOTH+$06        ; FULL here is the frame buffer's: not this one
        cmp.w   #$4004,d3
        bne.w   failed
        CMD     OP_FIFO,SLAVE+3
        STATE   $0084,8                 ; the block is still being read
        CMD     OP_FIFO,SLAVE+1
        STATE   $0004,8
        CMD     OP_FIFO,MASTER+2        ; either SH-2 can read it
        move.w  (a0)+,(a1)
        move.w  (a0)+,(a1)
        move.w  (a0)+,(a1)
        move.w  (a0)+,(a1)
        STATE   $0084,4
        CMD     OP_FIFO,MASTER+6
        STATE   $0004,4
        move.w  (a0)+,(a1)
        move.w  (a0)+,(a1)
        move.w  (a0)+,(a1)
        move.w  (a0)+,(a1)
        STATE   $0000,0                 ; ended by itself, with four words to read
        CMD     OP_FIFO,MASTER+4
        move.w  d3,d2
        CMD     OP_PEEK,MASTER+$12      ; nothing there: the last word again
        cmp.w   d2,d3
        bne.w   failed
        cmp.w   -2(a0),d3
        bne.w   failed
        move.w  (a0),(a1)               ; 68S = 0 again
        STATE   $0000,0

        TEST    3
        move.w  #MASTER,d5
        bsr.w   transfers

        TEST    4
        move.w  #SLAVE,d5
        bsr.w   transfers

        TEST    5
        move.w  #MASTER,d5
        bsr.s   .cut
        move.w  #SLAVE,d5
        bsr.s   .cut
        bra.w   .six
.cut:   move.l  #$20000,d0
        move.w  #64,d1
        move.l  #$06012000,d2
        bsr.w   dreq_set
        move.w  #OP_DMA,d0
        move.w  d5,d1
        bsr.w   command
        move.l  #$20000,d0              ; 20 words, and two of a block that never fills
        moveq   #20,d1
        bsr.w   send
        move.w  (a0)+,(a1)
        move.w  (a0)+,(a1)
        STATE   $0004,42
        move.w  #$0000,(DREQ).l
        btst    #2,(DREQ+1).l
        bne.w   failed
        move.w  #OP_STOP,d0
        move.w  d5,d1
        bsr.w   command
        cmp.w   #MASTER,d5
        beq.s   .m
        move.w  d4,d3
.m:     cmp.w   #44,d3                  ; the 20 went over, the two did not
        bne.w   failed
        move.l  #$30000,d0
        move.w  #40,d1
        move.l  #$06012000,d2
        bra.w   transfer

.six:   TEST    6
        lea     rom_chk(pc),a5
        bsr.w   windows

        TEST    7
        bsr.w   roms_on
        lea     rom_chk(pc),a5
        bsr.w   windows
        lea     (FIXED+rom_chk).l,a5    ; the code from the window as well
        bsr.w   windows
        bsr.w   roms_off

        TEST    8
        bsr.w   roms_on
        moveq   #23,d5
        move.l  #$2FFF0,d2
.rv:    move.w  #1,(DREQ).l
        movem.l d2/d5,-(sp)
        move.l  d2,d0
        moveq   #100,d1
        bsr.w   dma_chk
        movem.l (sp),d2/d5
        move.l  d2,d0
        move.l  d2,a0
        moveq   #20,d1
        bsr.w   rom_chk                 ; $000000 up is the ROM's now
        move.w  #0,(DREQ).l
        movem.l (sp),d2/d5
        move.l  d2,d0
        and.l   #$7FFFF,d0
        lea     (FIXED).l,a0
        add.l   d0,a0
        moveq   #10,d1
        bsr.w   rom_chk
        movem.l (sp)+,d2/d5
        add.l   #$1E342,d2
        dbra    d5,.rv
        bsr.w   roms_off

        TEST    9
        move.l  #$20000,d0
        moveq   #0,d1
        move.l  #$06010000,d2
        bsr.w   dreq_set
        CMD     OP_DMA,MASTER
        bsr.w   roms_on
        move.l  #$20000,d0
        moveq   #0,d1
        bsr.w   send
        STATE   $0000,0
        bsr.w   roms_off
        CMD     OP_DONE,MASTER

        TEST    10
.end:   bra.s   .end

;--- tables -----------------------------------------------------------------------------
places: dc.l    $010000,$07FE00,$0FFE00,$100000,$1ABC80,$2FFE00,$234560,$300000,$3FFE00,0
lengths:                                ; words, ROM offset, destination
        dc.w    4
        dc.l    $10000,$06010000
        dc.w    8
        dc.l    $11110,$06010102
        dc.w    12
        dc.l    $12220,$06010200
        dc.w    16
        dc.l    $13330,$0601030E
        dc.w    20
        dc.l    $14440,$06010400
        dc.w    24
        dc.l    $15550,$06010500
        dc.w    28
        dc.l    $16660,$06010600
        dc.w    64
        dc.l    $17770,$06010700
        dc.w    252
        dc.l    $18880,$06010800
        dc.w    256
        dc.l    $19990,$06011002
        dc.w    260
        dc.l    $1AAA0,$06011800
        dc.w    4096
        dc.l    $7E000,$06020000
        dc.w    0
z80_prog:
        incbin  "sw/out/s32x_gate1_z80.bin"
z80_prog_end:
        even
code_end:

;--- the SH-2s' program -----------------------------------------------------------------
        org     $001800
sh2_image:
        incbin  "sw/out/s32x_gate3_sh2.bin"
sh2_image_end:
rom_end:
