; Author: Kyle D. Gilsdorf
; ---------------------------------------------------------------------------
;  IADTM EP4CE6 platform monitor for EhBASIC V2.22
;  Replaces min_mon.asm with IADTM-specific I/O.
;
;  Memory map:
;    $0000-$00FF  zero page (EhBASIC ZP variables)
;    $0100-$01FF  stack
;    $0200-$02FF  EhBASIC page-2 vectors (VEC_IN, VEC_OUT, etc.)
;    $0300-$BFFF  user BASIC RAM  (Ram_base=$0300, Ram_top=$C000)
;    $C000-$FEFF  EhBASIC ROM
;    $FF00-$FFFF  this platform monitor code + 6502 vectors
;
;  MMIO:
;    $1040  APB PS/2 DATA   (read clears rx_valid)
;    $1044  APB PS/2 STATUS (bit0 = rx_valid)
;    $1048  APB PS/2 CTRL   (bit0 = irq_enable)
;    $1080  APB UART TXDATA (write to transmit byte)
;    $108C  APB UART STATUS (bit0 = rx_valid, bit3 = tx_ready)
;    $1090  APB UART RXDATA (read clears rx_valid)
;
;  The keyboard sends PS/2 scan code set 2; ACIAin passes each byte through
;  PS2_xlat (after EhBASIC, in the CODE segment) to get ASCII. Its state:
;    $02F0  KB_FLAGS (break/extended prefix, Shift, Ctrl, Caps Lock)
;    $02F1  KB_SAVX  (X saved across the translation)
;    $02F2  KB_TMP   (character being built)
;  EhBASIC's page-2 use ends at Ibuffe ($0268).
; ---------------------------------------------------------------------------

        .include "basic_ca65.asm"

; IRQ/NMI RAM vectors (same as min_mon.asm)
IRQ_vec = VEC_SV+2      ; IRQ code vector (in page 2 RAM)
NMI_vec = IRQ_vec+$0A   ; NMI code vector

; ---------------------------------------------------------------------------
;  PS/2 scan code set 2 to ASCII (BUG-016)
;  Placed here, after EhBASIC in the CODE segment, because the MONITOR
;  segment has room only for the monitor itself.
;
;  In:  A = one byte from the PS/2 controller (raw scan code).
;  Out: C=1, A = ASCII character; or C=0, no character (prefix byte, key
;       release, modifier, or a key with no character). X and Y preserved.
;
;  $F0 marks the next code as a release, $E0 as an extended key. Shift ($12,
;  $59) and Ctrl ($14, E0 14) are tracked on press and release; Caps Lock
;  ($58) toggles on press. Of the extended keys only keypad Enter (E0 5A)
;  gives a character. The keypad gives digits (Num Lock assumed on).
; ---------------------------------------------------------------------------
KB_FLAGS        = $02F0
KB_SAVX         = $02F1
KB_TMP          = $02F2

KB_BRK          = $01           ; next code is a release ($F0 seen)
KB_EXT          = $02           ; next code is extended ($E0 seen)
KB_SHIFT        = $04           ; a Shift key is down
KB_CTRL         = $08           ; a Ctrl key is down
KB_CAPS         = $10           ; Caps Lock is on

PS2_xlat:
        CMP     #$F0
        BNE     PX_not_f0
        LDA     KB_FLAGS
        ORA     #KB_BRK
        STA     KB_FLAGS
        CLC
        RTS
PX_not_f0:
        CMP     #$E0
        BNE     PX_not_e0
        LDA     KB_FLAGS
        ORA     #KB_EXT
        STA     KB_FLAGS
        CLC
        RTS
PX_not_e0:
        STX     KB_SAVX         ; preserve X for the caller
        TAX                     ; X = scan code
        LDA     KB_FLAGS
        AND     #KB_BRK
        BEQ     PX_make

        ; release: clear both prefixes, drop a released modifier
        LDA     KB_FLAGS
        AND     #$FC            ; ~(KB_BRK | KB_EXT)
        STA     KB_FLAGS
        CPX     #$12            ; left Shift
        BEQ     PX_shift_up
        CPX     #$59            ; right Shift
        BEQ     PX_shift_up
        CPX     #$14            ; Ctrl (left, or right after E0)
        BEQ     PX_ctrl_up
        JMP     PX_none         ; PX_none is out of branch range here
PX_ctrl_up:
        AND     #$F7            ; ~KB_CTRL (A still holds KB_FLAGS)
        STA     KB_FLAGS
        JMP     PX_none
PX_shift_up:
        AND     #$FB            ; ~KB_SHIFT
        STA     KB_FLAGS
        JMP     PX_none

PX_make:
        LDA     KB_FLAGS
        AND     #KB_EXT
        BEQ     PX_plain
        LDA     KB_FLAGS        ; extended press: clear the prefix
        AND     #$FD            ; ~KB_EXT
        STA     KB_FLAGS
        CPX     #$14            ; right Ctrl
        BEQ     PX_ctrl_down
        CPX     #$5A            ; keypad Enter
        BNE     PX_none
        LDA     #$0D
        JMP     PX_char

PX_plain:
        CPX     #$12            ; left Shift
        BEQ     PX_shift_down
        CPX     #$59            ; right Shift
        BEQ     PX_shift_down
        CPX     #$14            ; left Ctrl
        BEQ     PX_ctrl_down
        CPX     #$58            ; Caps Lock
        BEQ     PX_caps
        CPX     #$80            ; no table entry ($83 is F7)
        BCS     PX_none
        LDA     KB_FLAGS
        AND     #KB_SHIFT
        BNE     PX_shifted
        LDA     KB_NORMAL,X
        JMP     PX_lookup
PX_shifted:
        LDA     KB_SHIFTED,X
PX_lookup:
        BEQ     PX_none         ; $00: key has no character
        STA     KB_TMP

        ; Caps Lock flips the case of letters only
        LDA     KB_FLAGS
        AND     #KB_CAPS
        BEQ     PX_no_caps
        LDA     KB_TMP
        AND     #$DF            ; fold to upper case for the range test
        CMP     #'A'
        BCC     PX_no_caps
        CMP     #'Z'+1
        BCS     PX_no_caps
        LDA     KB_TMP
        EOR     #$20
        STA     KB_TMP
PX_no_caps:
        ; Ctrl gives the control code (Ctrl-C = $03 for EhBASIC's break)
        LDA     KB_FLAGS
        AND     #KB_CTRL
        BEQ     PX_no_ctrl
        LDA     KB_TMP
        AND     #$1F
        STA     KB_TMP
PX_no_ctrl:
        LDA     KB_TMP
PX_char:
        LDX     KB_SAVX
        SEC
        RTS

PX_shift_down:
        LDA     KB_FLAGS
        ORA     #KB_SHIFT
        STA     KB_FLAGS
        JMP     PX_none
PX_ctrl_down:
        LDA     KB_FLAGS
        ORA     #KB_CTRL
        STA     KB_FLAGS
        JMP     PX_none
PX_caps:
        LDA     KB_FLAGS
        EOR     #KB_CAPS
        STA     KB_FLAGS
PX_none:
        LDX     KB_SAVX
        CLC
        RTS

; Set 2 make code -> ASCII, US layout; $00 = no character.
KB_NORMAL:
        .byte   $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$09,$60,$00   ; $00-$0F
        .byte   $00,$00,$00,$00,$00,$71,$31,$00,$00,$00,$7A,$73,$61,$77,$32,$00   ; $10-$1F
        .byte   $00,$63,$78,$64,$65,$34,$33,$00,$00,$20,$76,$66,$74,$72,$35,$00   ; $20-$2F
        .byte   $00,$6E,$62,$68,$67,$79,$36,$00,$00,$00,$6D,$6A,$75,$37,$38,$00   ; $30-$3F
        .byte   $00,$2C,$6B,$69,$6F,$30,$39,$00,$00,$2E,$2F,$6C,$3B,$70,$2D,$00   ; $40-$4F
        .byte   $00,$00,$27,$00,$5B,$3D,$00,$00,$00,$00,$0D,$5D,$00,$5C,$00,$00   ; $50-$5F
        .byte   $00,$00,$00,$00,$00,$00,$08,$00,$00,$31,$00,$34,$37,$00,$00,$00   ; $60-$6F
        .byte   $30,$2E,$32,$35,$36,$38,$1B,$00,$00,$2B,$33,$2D,$2A,$39,$00,$00   ; $70-$7F
KB_SHIFTED:
        .byte   $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$09,$7E,$00   ; $00-$0F
        .byte   $00,$00,$00,$00,$00,$51,$21,$00,$00,$00,$5A,$53,$41,$57,$40,$00   ; $10-$1F
        .byte   $00,$43,$58,$44,$45,$24,$23,$00,$00,$20,$56,$46,$54,$52,$25,$00   ; $20-$2F
        .byte   $00,$4E,$42,$48,$47,$59,$5E,$00,$00,$00,$4D,$4A,$55,$26,$2A,$00   ; $30-$3F
        .byte   $00,$3C,$4B,$49,$4F,$29,$28,$00,$00,$3E,$3F,$4C,$3A,$50,$5F,$00   ; $40-$4F
        .byte   $00,$00,$22,$00,$7B,$2B,$00,$00,$00,$00,$0D,$7D,$00,$7C,$00,$00   ; $50-$5F
        .byte   $00,$00,$00,$00,$00,$00,$08,$00,$00,$31,$00,$34,$37,$00,$00,$00   ; $60-$6F
        .byte   $30,$2E,$32,$35,$36,$38,$1B,$00,$00,$2B,$33,$2D,$2A,$39,$00,$00   ; $70-$7F


        .segment "MONITOR"
        .org    $FF00

; MMIO addresses
PS2_DATA        = $1040
PS2_STATUS      = $1044
PS2_CTRL        = $1048
UART_TXDATA     = $1080
UART_STATUS     = $108C
UART_RXDATA     = $1090

        ; Keep the .org above: basic_ca65.asm leaves ca65 in absolute mode
        ; (.org $C000), so without it this code would be assembled for the
        ; address after EhBASIC while ld65 places it at the MONITOR start.
        ; The monitor is $9D bytes, so MONITOR in iadtm.cfg starts at $FF00
        ; ($FF80 leaves only $7A bytes below the vectors).

; ---------------------------------------------------------------------------
;  RESET entry point
; ---------------------------------------------------------------------------
RES_vec:
        CLD
        LDX     #$FF
        TXS

        ; enable PS/2 receive, clear the keyboard state
        LDA     #$01
        STA     PS2_CTRL
        LDA     #$00
        STA     KB_FLAGS

        ; copy I/O vector table and IRQ/NMI code into page 2 RAM
        LDY     #END_CODE-LAB_vec
LAB_stlp:
        LDA     LAB_vec-1,Y
        STA     VEC_IN-1,Y
        DEY
        BNE     LAB_stlp

        ; print signon (Y=0 here)
LAB_signon:
        LDA     LAB_mess,Y
        BEQ     LAB_nokey
        JSR     V_OUTP
        INY
        BNE     LAB_signon

        ; wait for C or W keypress
LAB_nokey:
        JSR     V_INPT
        BCC     LAB_nokey

        AND     #$DF            ; force upper case
        CMP     #'W'
        BEQ     LAB_dowarm
        CMP     #'C'
        BNE     RES_vec
        JMP     LAB_COLD

LAB_dowarm:
        JMP     LAB_WARM

; ---------------------------------------------------------------------------
;  Character output – write A to UART TXDATA once the UART can take it. It has
;  no FIFO and drops a byte written while it is sending (STATUS bit 3 = 0).
;  A, X and Y are kept.
; ---------------------------------------------------------------------------
ACIAout:
        PHA
CO_wait:
        LDA     UART_STATUS
        AND     #$08            ; tx_ready
        BEQ     CO_wait
        PLA
        STA     UART_TXDATA
        RTS

; ---------------------------------------------------------------------------
;  Character input – try PS/2 first, then UART RX
;  A PS/2 byte that gives no character (prefix, release, modifier) returns
;  C=0 without trying the UART; EhBASIC polls again.
;  Returns: C=1 + char in A = byte received
;           C=0            = no byte yet
; ---------------------------------------------------------------------------
ACIAin:
        LDA     PS2_STATUS
        AND     #$01
        BEQ     CI_try_uart
        LDA     PS2_DATA        ; clears rx_valid in RTL
        JMP     PS2_xlat        ; scan code -> ASCII; returns C and A itself
CI_try_uart:
        LDA     UART_STATUS
        AND     #$01
        BEQ     CI_none
        LDA     UART_RXDATA     ; clears rx_valid in RTL
        SEC
        RTS
CI_none:
no_load:
no_save:
        CLC
        RTS

; ---------------------------------------------------------------------------
;  Vector table copied into page-2 RAM at startup
; ---------------------------------------------------------------------------
LAB_vec:
        .word   ACIAin          ; VEC_IN  – char in
        .word   ACIAout         ; VEC_OUT – char out
        .word   no_load         ; VEC_LD  – load (not implemented)
        .word   no_save         ; VEC_SV  – save (not implemented)

; ---------------------------------------------------------------------------
;  IRQ handler (copied to RAM at IRQ_vec)
; ---------------------------------------------------------------------------
IRQ_CODE:
        PHA
        LDA     IrqBase
        LSR
        ORA     IrqBase
        STA     IrqBase
        PLA
        RTI

; ---------------------------------------------------------------------------
;  NMI handler (copied to RAM at NMI_vec)
; ---------------------------------------------------------------------------
NMI_CODE:
        PHA
        LDA     NmiBase
        LSR
        ORA     NmiBase
        STA     NmiBase
        PLA
        RTI

END_CODE:

LAB_mess:
        .byte   $0D,$0A,"IADTM EhBASIC [C]old/[W]arm ?",$00

; ---------------------------------------------------------------------------
;  6502 hardware vectors
; ---------------------------------------------------------------------------
        .segment "VECTORS"
        .org    $FFFA
        .word   NMI_vec
        .word   RES_vec
        .word   IRQ_vec
