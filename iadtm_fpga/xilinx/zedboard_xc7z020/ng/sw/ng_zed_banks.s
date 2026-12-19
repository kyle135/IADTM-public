; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo ZedBoard test of Metal Slug 3's cartridge hardware (FEAT-092; self-written), run
; as the system ROM by make banks_check. The P ROM and S ROM are ng_cart_image.py's
; banks-gfx: each 64 KB page n of the 2 MB P ROM is full of the word $5000 + n, and tile 1
; is solid colour b + 1 in S ROM bank b.
;
; First the P ROM: the window after reset, the standard latch, then the SMA chip's bank
; register with numbers 1, 5 and 48 as that chip scrambles them (WHITE=0: the green chip,
; MAME's mslug3; WHITE=1: the white one, mslug3a), at both ends of the window, and the
; check word at $2FE446. A wrong word gives a red screen and no text.
;
; Then the S ROM: tile 1 everywhere, and a bank list that sets a bank at entries 0, 2, 3,
; 4, 10 and 12, with a near miss at entry 11. hvl/ng_zed_core_tb.sv (+banks) knows the
; bank, and so the colour, that each map row must have.
;---------------------------------------------------------------------------------------

SROM            equ     $C00000
PWIN            equ     $200000
BANKSEL         equ     $2FFFF0
SMA_BANK        equ     $2FFFE4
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
    ifnd WHITE
WHITE           equ     0
    endif

; The words that give bank numbers 1, 5 and 48, and the 64 KB pages they select (of the
; 32 in the P ROM: the address lines above wrap)
    ifeq WHITE
NUM_1           equ     $4000           ; D14
NUM_5           equ     $C000           ; D15 and D14
NUM_48          equ     $0208           ; D9 and D3
PAGE_1          equ     $12
PAGE_5          equ     $19
    else
NUM_1           equ     $8000           ; D15
NUM_5           equ     $8002           ; D1 and D15
NUM_48          equ     $1800           ; D11 and D12
PAGE_1          equ     $13
PAGE_5          equ     $1A
    endif
PAGE_48         equ     $5C&$1F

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
