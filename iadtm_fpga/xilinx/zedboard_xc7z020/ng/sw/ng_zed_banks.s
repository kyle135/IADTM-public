; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo ZedBoard test of the cartridge types (FEAT-092, FEAT-097; self-written), run as
; the system ROM by make banks_check. The P ROM and S ROM are ng_cart_image.py's
; banks-gfx: each 64 KB page n of the 2 MB P ROM is full of the word $5000 + n, and tile 1
; is solid colour b + 1 in S ROM bank b.
;
; First the P ROM: the window after reset and the standard latch. Then, by BOARD:
;   0, 1, 2  the SMA chip's bank register with numbers 1, 5 and 48 as that chip scrambles
;            them (0: the green chip, MAME's mslug3; 1: the white one, mslug3a; 2: Garou's),
;            at both ends of the window, and the check word at $2FE446; for Garou also
;            number 16, a window that starts at an odd 32 KB, and the random number
;   3        Metal Slug X's chip, as the game uses it: questions 5 and 2 of banks-gfx's
;            table at $0DEDD2, and 1,024 answer bits to each
; A wrong word gives a red screen and no text.
;
; Then the S ROM: tile 1 everywhere, and a bank list that sets a bank at entries 0, 2, 3,
; 4, 10 and 12, with a near miss at entry 11. hvl/ng_zed_core_tb.sv (+banks) knows the
; bank, and so the colour, that each map row must have.
;---------------------------------------------------------------------------------------

SROM            equ     $C00000
PWIN            equ     $200000
BANKSEL         equ     $2FFFF0
SMA_CHECK       equ     $2FE446
PAL             equ     $400000
REG_DIPSW       equ     $300001         ; write: kick the watchdog
REG_VRAMADDR    equ     $3C0000
REG_VRAMRW      equ     $3C0002
REG_VRAMMOD     equ     $3C0004
REG_IRQACK      equ     $3C000C
STACK_TOP       equ     $0010F300
FIX_MAP         equ     $7000
LIST_A          equ     $7500           ; $0200 in an entry that sets a bank
LIST_B          equ     $7580           ; $FF00 + the bank
SCB3            equ     $8200
MSX             equ     $2FFFE0
MSX_TABLE       equ     $0DEDD2
SMA_RANDOM      equ     $2FFFCC
SMA_RANDOM2     equ     $2FFFF0
    ifnd BOARD
BOARD           equ     0
    endif

; The words that give bank numbers 1, 5 and 48, and the 64 KB pages they select (of the
; 32 in the P ROM: the address lines above wrap)
    ifeq BOARD
SMA_BANK        equ     $2FFFE4
NUM_1           equ     $4000           ; D14
NUM_5           equ     $C000           ; D15 and D14
NUM_48          equ     $0208           ; D9 and D3
PAGE_1          equ     $12
PAGE_5          equ     $19
PAGE_48         equ     $5C
    endif
    ifeq BOARD-1
SMA_BANK        equ     $2FFFE4
NUM_1           equ     $8000           ; D15
NUM_5           equ     $8002           ; D1 and D15
NUM_48          equ     $1800           ; D11 and D12
PAGE_1          equ     $13
PAGE_5          equ     $1A
PAGE_48         equ     $5C
    endif
    ifeq BOARD-2
SMA_BANK        equ     $2FFFC0
NUM_1           equ     $0020           ; D5
NUM_5           equ     $00A0           ; D7 and D5
NUM_16          equ     $4000           ; D14
NUM_48          equ     $5000           ; D12 and D14
PAGE_1          equ     $20
PAGE_5          equ     $48
PAGE_16         equ     $59             ; Its second half
PAGE_48         equ     $6D
    endif

; The window starts at page \1: its first word, and one in its last page
WINDOW  macro
        cmp.w   #$5000+((\1)&$1F),(PWIN).l
        bne.w   failed
        cmp.w   #$5000+(((\1)+15)&$1F),(PWIN+$F8000).l
        bne.w   failed
        endm

        org     SROM
        dc.l    STACK_TOP
        dc.l    start
        rept    62
        dc.l    failed
        endr

        org     SROM+$400
start:  move.w  #$2700,sr
        lea     STACK_TOP,sp
        move.w  #7,(REG_IRQACK).l
        move.w  #1,(REG_VRAMMOD).l
        move.b  d0,(REG_DIPSW).l
        move.w  #$0003,PAL+$1FFE        ; Dark blue backdrop

        ; Text off first: tile 0 everywhere, no list, no sprites
        move.w  #FIX_MAP,(REG_VRAMADDR).l
        move.w  #$0600-1,d1
.fix:   move.w  #0,(REG_VRAMRW).l
        move.b  d0,(REG_DIPSW).l
        dbra    d1,.fix
        move.w  #SCB3,(REG_VRAMADDR).l
        move.w  #$0200-1,d1
.spr:   move.w  #0,(REG_VRAMRW).l
        move.b  d0,(REG_DIPSW).l
        dbra    d1,.spr

        ; The P ROM
        WINDOW  $10
        move.w  #1,(BANKSEL).l          ; MiB 2
        WINDOW  $20
    iflt BOARD-3
        move.w  #NUM_1,(SMA_BANK).l
        WINDOW  PAGE_1
        move.w  #NUM_48,(SMA_BANK).l
        WINDOW  PAGE_48
        move.w  #NUM_5,(SMA_BANK).l
        WINDOW  PAGE_5
        cmp.w   #$9A37,(SMA_CHECK).l
        bne.w   failed
        cmp.w   #$5000+((PAGE_5+15)&$1F),(SMA_CHECK+2).l
        bne.w   failed
    endif
    ifeq BOARD-2
        move.w  #NUM_16,(SMA_BANK).l
        cmp.w   #$5000+(PAGE_16&$1F),(PWIN).l
        bne.w   failed
        cmp.w   #$5000+(PAGE_16&$1F),(PWIN+$7FFE).l
        bne.w   failed
        cmp.w   #$5000+((PAGE_16+1)&$1F),(PWIN+$8000).l
        bne.w   failed
        cmp.w   #$5000+((PAGE_16+16)&$1F),(PWIN+$F8000).l
        bne.w   failed
        cmp.w   #$2345,(SMA_RANDOM).l
        bne.w   failed
        cmp.w   #$468A,(SMA_RANDOM2).l
        bne.w   failed
    endif
    ifeq BOARD-3
        ; The chip's reset, then two questions
        lea     (MSX).l,a1
        move.w  #$0050,(10,a1)
        move.w  #$00A0,(10,a1)
        lea     (MSX_TABLE+5*512).l,a0
        bsr.w   ask
        lea     (MSX_TABLE+2*512).l,a0
        bsr.w   ask
    endif

        ; Palette 0, colours 1-4
        lea     PAL+2,a1
        move.w  #$4F00,(a1)+            ; Bank 0 red
        move.w  #$20F0,(a1)+            ; Bank 1 green
        move.w  #$100F,(a1)+            ; Bank 2 blue
        move.w  #$6FF0,(a1)+            ; Bank 3 yellow

        ; The bank list, then tile 1 everywhere
        lea     banklist(pc),a0
        move.w  #LIST_A,d2
        moveq   #32-1,d1
.list:  move.w  d2,(REG_VRAMADDR).l
        move.w  (a0)+,(REG_VRAMRW).l
        move.w  d2,d3
        add.w   #LIST_B-LIST_A,d3
        move.w  d3,(REG_VRAMADDR).l
        move.w  (a0)+,(REG_VRAMRW).l
        addq.w  #2,d2
        dbra    d1,.list
        move.w  #FIX_MAP,(REG_VRAMADDR).l
        move.w  #40*32-1,d1
.tile:  move.w  #1,(REG_VRAMRW).l
        move.b  d0,(REG_DIPSW).l
        dbra    d1,.tile
.hang:  move.b  d0,(REG_DIPSW).l
        bra.s   .hang

    ifeq BOARD-3
; Metal Slug X's question at a0, 256 bytes; the answer after it, 128 bytes checked
ask:    move.w  #256+128-1,d1
.byte:  move.b  (a0)+,d2
        moveq   #7,d3
.bit:   moveq   #0,d4                   ; Zeros while the chip answers
        cmp.w   #128,d1
        blt.s   .zero
        btst    d3,d2
        sne     d4
.zero:  move.w  d4,(a1)
        move.w  #$0FFF,(2,a1)
        move.w  #0,(2,a1)
        move.w  #$0FFF,(4,a1)
        move.w  #0,(4,a1)
        move.w  (8,a1),d5
        cmp.w   #128,d1
        bge.s   .next
        moveq   #0,d4
        btst    d3,d2
        beq.s   .want
        moveq   #1,d4
.want:  cmp.w   d4,d5
        bne.w   failed
.next:  dbra    d3,.bit
        move.b  d0,(REG_DIPSW).l
        cmp.w   #128,d1                 ; The question's last byte
        bne.s   .more
        move.w  #$00FF,(6,a1)
        move.w  #0,(6,a1)
.more:  dbra    d1,.byte
        rts
    endif

failed: move.w  #$4F00,PAL+$1FFE
.hang:  move.b  d0,(REG_DIPSW).l
        bra.s   .hang

; Entry: the words for LIST_A and LIST_B
banklist:
        dc.w    $0200,$FF00             ; 0: bank 0, rows 2-3
        dc.w    $0020,$0020             ; 1: row 4
        dc.w    $0200,$FF01             ; 2: bank 1, rows 5-6
        dc.w    $0200,$FF02             ; 3: bank 2, rows 7-8
        dc.w    $0200,$FF03             ; 4: bank 3, rows 9-10
        rept    5
        dc.w    $0020,$0020             ; 5-9: rows 11-15
        endr
        dc.w    $0200,$FF01             ; 10: bank 1, rows 16-17
        dc.w    $0201,$FF03             ; 11: a near miss, row 18
        dc.w    $0200,$FF02             ; 12: bank 2, rows 19-20
        rept    19
        dc.w    $0020,$0020             ; 13-31: rows 21 on
        endr

        org     SROM+$20000-2
        dc.w    $FFFF
