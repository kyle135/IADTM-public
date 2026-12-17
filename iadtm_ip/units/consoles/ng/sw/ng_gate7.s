; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo Gate 7 system ROM test (self-written; see ../README.md): the P ROM bank latch
; of a standard cartridge, through ng_cart's request and acknowledge port. Built with
; mot_68000's vasm into a 128 KiB system ROM image and run by hvl/ng_gate7_tb.sv, whose
; P ROM answers each request after a random delay and holds, at word index i (byte
; address 2 i), the word i[15:0] ^ (i[22:16] << 9). So in MiB m the word at offset 0
; is m << 12, and the last word ($xFFFFE) is ~((m << 12) | $0E00). The bench port sits
; in unmapped space:
;
;   BENCH_TEST  $FFFFF0  W  the test now running (1-8; 8 = all done)
;   BENCH_FAIL  $FFFFF4  W  a check failed: the test id ($EE: an unexpected exception)
;
; Registers: D7 = current test id.
;---------------------------------------------------------------------------------------

SROM            equ     $C00000
PWIN            equ     $200000
PWIN_END        equ     $2FFFFE         ; last word of the window
BANKSEL         equ     $2FFFF0         ; the bank latch: $2FFFF0-$2FFFFF
REG_DIPSW       equ     $300001
BENCH_TEST      equ     $FFFFF0
BENCH_FAIL      equ     $FFFFF4
STACK_TOP       equ     $00110000
PASS_PC         equ     SROM+$100
FAIL_PC         equ     SROM+$180

;--- macros -----------------------------------------------------------------------------

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        move.b  d0,(REG_DIPSW).l        ; kick the watchdog
        endm

CHKW    macro   ; address, value
        cmp.w   #(\2)&$FFFF,(\1).l
        bne.w   failed
        endm

; The window shows MiB \1 (1-8): its first and last words.
WINDOW  macro
        CHKW    PWIN,(\1)<<12
        CHKW    PWIN_END,~(((\1)<<12)|$0E00)
        endm

;--- vectors (seen at $000000-$00007F while the BIOS vectors are mapped) -------------------
        org     SROM
        dc.l    STACK_TOP               ; 0: reset SSP
        dc.l    start                   ; 1: reset PC
        rept    30
        dc.l    exception               ; 2-31
        endr

        org     PASS_PC
pass:   bra.s   pass

        org     FAIL_PC
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

;--- tests ------------------------------------------------------------------------------
        org     SROM+$400
start:
        move.w  #$2700,sr

;--- 1: after reset the window shows MiB 1, the fixed bank MiB 0 -------------------------
        TEST    1
        WINDOW  1
        CHKW    $000100,$0080           ; word index $80 of MiB 0
        CHKW    $0FFFFE,~$0E00

;--- 2: every bank, by word writes to $2FFFF0: its first 32 words and its last ---------
        TEST    2
        moveq   #0,d1                   ; bank
        lea     (PWIN).l,a0
.bank:  move.w  d1,(BANKSEL).l
        move.w  d1,d2                   ; D2 = (bank + 1) << 12, the first word
        addq.w  #1,d2
        lsl.w   #8,d2
        lsl.w   #4,d2
        cmp.w   (a0),d2
        bne.w   failed
        moveq   #31,d3                  ; words 0-31: (bank + 1) << 12 | k
        move.l  a0,a1
.word:  cmp.w   (a1)+,d2
        bne.w   failed
        addq.w  #1,d2
        dbra    d3,.word
        subq.w  #8,d2                   ; back to (bank + 1) << 12
        sub.w   #24,d2
        or.w    #$0E00,d2               ; the last word: ~(D2 | $0E00)
        not.w   d2
        cmp.w   (PWIN_END).l,d2
        bne.w   failed
        addq.w  #1,d1
        cmp.w   #8,d1
        bne.s   .bank

;--- 3: byte writes on either lane, anywhere in $2FFFF0-$2FFFFF; D7-D3 ignored ----------
        TEST    3
        move.b  #5,(BANKSEL+1).l        ; odd byte
        WINDOW  6
        move.b  #3,(BANKSEL+$E).l       ; even byte, at $2FFFFE
        WINDOW  4
        move.w  #$FFFA,(BANKSEL+8).l    ; D2-D0 = 2
        WINDOW  3
        move.b  #$F9,(BANKSEL+$F).l     ; D2-D0 = 1, at $2FFFFF
        WINDOW  2

;--- 4: writes elsewhere in the window and to the fixed bank leave the latch ------------
        TEST    4
        move.w  #7,(PWIN).l
        move.w  #7,(PWIN_END-$10).l     ; $2FFFEE, just below the latch
        move.b  #7,(PWIN_END-$F).l      ; $2FFFEF
        move.w  #7,($1FFFF0).l          ; work RAM mirror, not the window
        move.w  #7,($0FFFF0).l          ; the fixed bank
        WINDOW  2

;--- 5: long reads and MOVEM through the window (two requests each) ---------------------
        TEST    5
        move.w  #6,(BANKSEL).l          ; MiB 7
        move.l  (PWIN).l,d1             ; words $7000 and $7001
        cmp.l   #$70007001,d1
        bne.w   failed
        movem.w (PWIN+$20).l,d1-d4      ; word indices $10-$13 of MiB 7
        cmp.w   #$7010,d1
        bne.w   failed
        cmp.w   #$7013,d4
        bne.w   failed

;--- 6: byte reads of the window -------------------------------------------------------
        TEST    6
        cmp.b   #$70,(PWIN).l           ; even byte of $7000
        bne.w   failed
        cmp.b   #$01,(PWIN+3).l         ; odd byte of $7001
        bne.w   failed

;--- 7: the fixed bank ignores the latch -----------------------------------------------
        TEST    7
        move.w  #7,(BANKSEL).l          ; MiB 8, the last
        WINDOW  8
        CHKW    $000100,$0080
        CHKW    $0FFFFE,~$0E00
        move.w  #0,(BANKSEL).l
        WINDOW  1

;--- done -------------------------------------------------------------------------------
        TEST    8
        jmp     (pass).l

;--- the last words of the 128 KiB image ------------------------------------------------
        org     SROM+$1FFFC
        dc.w    $E0D7,$E0D8
