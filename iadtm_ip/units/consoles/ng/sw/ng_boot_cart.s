; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo Gate 7 boot cartridge (self-written; see ../README.md): the P ROM of a test
; cartridge for a BIOS. hvl/ng_boot_tb.sv runs it with ngdevkit's nullbios as the
; system ROM (make bios_boot_check NGDEVKIT=<dir>). A cartridge BIOS calls USER ($122)
; twice: request 0 (SystemInit) with its own vectors mapped and the interrupts masked,
; then, after REG_SWPROM, request 2 (Game) in mode 1 (demo) with the cartridge's vectors
; and the interrupts on. The tests call the BIOS through the fixed addresses every
; cartridge uses. The bench port sits in unmapped space, as in sw/ng_gate7.s:
;
;   BENCH_TEST  $FFFFF0  W  the test now running (1-6; 6 = all done)
;   BENCH_FAIL  $FFFFF4  W  a check failed: the test id ($EE: an unexpected exception,
;                           $E1: a USER request other than 0 or 2)
;
; Tests: 1 SystemInit, 2 Game entry, 3 VBlank (three interrupts through the cartridge's
; level 1 vector, each calling SYSTEM_IO), 4 FIX_CLEAR, 5 LSP_1ST, 6 done.
; Registers: D7 = current test id.
;---------------------------------------------------------------------------------------

SYSTEM_RETURN   equ     $C00444
SYSTEM_IO       equ     $C0044A
FIX_CLEAR       equ     $C004C2
LSP_1ST         equ     $C004C8
BIOS_USER_REQUEST equ   $10FDAE
BIOS_USER_MODE  equ     $10FDAF
REG_WATCHDOGW   equ     $300001
REG_VRAMADDR    equ     $3C0000
REG_IRQACK      equ     $3C000C
BENCH_TEST      equ     $FFFFF0
BENCH_FAIL      equ     $FFFFF4
INIT_SEEN       equ     $100000         ; work RAM: $5A once SystemInit has run
VBL_COUNT       equ     $100002         ; work RAM: VBlank interrupts taken
CART_RESET_PC   equ     $00C00402       ; the reset vector cartridges carry
STACK_TOP       equ     $0010F300
VBL_FRAMES      equ     3
VBL_TIMEOUT     equ     40000           ; wait-loop passes, about 13 frames
VBL_PC          equ     $000800
PASS_PC         equ     $001000
FAIL_PC         equ     $001080

;--- macros -----------------------------------------------------------------------------

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        move.b  d0,(REG_WATCHDOGW).l    ; kick the watchdog
        endm

;--- vectors (seen at $000000-$00007F after REG_SWPROM) --------------------------------
        org     $000000
        dc.l    STACK_TOP               ; 0: reset SSP
        dc.l    CART_RESET_PC           ; 1: reset PC
        rept    23
        dc.l    exception               ; 2-24
        endr
        dc.l    vblank                  ; 25: level 1, VBlank
        rept    38
        dc.l    exception               ; 26-63
        endr

;--- header -----------------------------------------------------------------------------
        org     $000100
        dc.b    "NEO-GEO",0             ; signature; system version 0
        dc.w    $0F07                   ; $108: NGH number
        dc.l    $00100000               ; $10A: P ROM size
        dc.l    $00100100               ; $10E: backup RAM data (unused: size 0)
        dc.w    0                       ; $112: backup RAM size
        dc.b    2,0                     ; $114: no eye catcher; its sprite bank
        dc.l    dips,dips,dips          ; $116: soft DIP tables, JP, US, EU
        jmp     (user).l                ; $122: USER
        jmp     (player_start).l        ; $128: PLAYER_START
        jmp     (demo_end).l            ; $12E: DEMO_END
        jmp     (coin_sound).l          ; $134: COIN_SOUND

dips:   dc.b    "NG GATE 7 BOOT  "      ; name, then no DIP settings
        dcb.b   16,$FF

;--- USER: the BIOS's request in BIOS_USER_REQUEST ------------------------------------
        org     $000200
user:   move.b  (BIOS_USER_REQUEST).l,d0
        beq.s   sysinit
        cmp.b   #2,d0
        beq.w   game
        move.w  #$E1,(BENCH_FAIL).l
.hang:  bra.s   .hang

;--- 1: SystemInit, with the BIOS's vectors and the interrupts masked ------------------
sysinit:
        TEST    1
        tst.b   (BIOS_USER_MODE).l      ; mode 0
        bne.w   failed
        move.w  sr,d0
        and.w   #$0700,d0
        cmp.w   #$0700,d0
        bne.w   failed
        cmp.l   #vblank,($000064).l     ; not this cartridge's vectors yet
        beq.w   failed
        cmp.l   #CART_RESET_PC,($000004).l
        beq.w   failed
        clr.w   (VBL_COUNT).l
        move.w  #$5A,(INIT_SEEN).l
        jmp     (SYSTEM_RETURN).l

;--- 2: Game, demo mode, with the cartridge's vectors and the interrupts on -------------
game:   TEST    2
        cmp.w   #$5A,(INIT_SEEN).l      ; SystemInit ran first
        bne.w   failed
        cmp.b   #1,(BIOS_USER_MODE).l
        bne.w   failed
        move.w  sr,d0
        and.w   #$0700,d0
        bne.w   failed
        cmp.l   #STACK_TOP,($000000).l  ; this cartridge's vectors
        bne.w   failed
        cmp.l   #vblank,($000064).l
        bne.w   failed

;--- 3: three VBlank interrupts, each through the level 1 vector and SYSTEM_IO ----------
        TEST    3
        clr.w   (VBL_COUNT).l
        move.l  #VBL_TIMEOUT,d1
.wait:  move.b  d0,(REG_WATCHDOGW).l
        cmp.w   #VBL_FRAMES,(VBL_COUNT).l
        bhs.s   .vbl_done
        subq.l  #1,d1
        bne.s   .wait
        bra.w   failed
.vbl_done:

;--- 4: FIX_CLEAR: fix map columns 0 and 39 tile $20, columns 1-38 tile $FF -------------
        TEST    4
        jsr     (FIX_CLEAR).l
        lea     (REG_VRAMADDR).l,a0
        moveq   #1,d4                   ; step: one entry down a column
        move.w  #$7000,d1
        move.w  #$0020,d2
        moveq   #32-1,d3
        bsr.w   vram_check
        move.w  #$00FF,d2
        move.w  #32*38-1,d3
        bsr.w   vram_check
        move.w  #$0020,d2
        moveq   #32-1,d3
        bsr.w   vram_check

;--- 5: LSP_1ST: SCB2 $0FFF, SCB3 0, SCB4 x = 380; sprite 0's tiles $FF ----------------
        TEST    5
        jsr     (LSP_1ST).l
        lea     (REG_VRAMADDR).l,a0
        moveq   #1,d4
        move.w  #$8000,d1               ; SCB2: shrink $F, $FF
        move.w  #$0FFF,d2
        move.w  #512-1,d3
        bsr.w   vram_check
        moveq   #0,d2                   ; SCB3: y 0, not sticky, height 0
        move.w  #512-1,d3
        bsr.w   vram_check
        move.w  #380<<7,d2              ; SCB4: x 380
        move.w  #512-1,d3
        bsr.w   vram_check
        moveq   #2,d4                   ; SCB1 of sprite 0: the even words of $0000-$003F
        moveq   #0,d1
        move.w  #$00FF,d2
        moveq   #32-1,d3
        bsr.w   vram_check

;--- done -------------------------------------------------------------------------------
        TEST    6
        jmp     (PASS_PC).l

player_start:
demo_end:
coin_sound:
        rts

; D3 + 1 VRAM words from address D1, D4 apart, must equal D2 (A0 = REG_VRAMADDR).
vram_check:
.next:  move.w  d1,(a0)
        cmp.w   (2,a0),d2
        bne.w   failed
        add.w   d4,d1
        dbra    d3,.next
        rts

;--- VBlank: acknowledge, kick the watchdog, count, then the BIOS's SYSTEM_IO ------------
; Its own org, with nothing executable before it: the 68000 prefetches past an RTS, and
; the bench counts fetches of this address as handler entries.
        org     VBL_PC
vblank: movem.l d0-d7/a0-a6,-(sp)
        move.w  #4,(REG_IRQACK).l
        move.b  d0,(REG_WATCHDOGW).l
        addq.w  #1,(VBL_COUNT).l
        jsr     (SYSTEM_IO).l
        movem.l (sp)+,d0-d7/a0-a6
        rte

;--- pass and fail ----------------------------------------------------------------------
        org     PASS_PC
pass:   bra.s   pass

        org     FAIL_PC
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang
