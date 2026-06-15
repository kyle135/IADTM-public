;--------------------------------------------------------
; File Created by SDCC : free open source ANSI-C Compiler
; Version 4.0.0 #11528 (Linux)
;--------------------------------------------------------
	.module branch_corner_cases
	.optsdcc -mz80
	
;--------------------------------------------------------
; Public variables in this module
;--------------------------------------------------------
	.globl _main
;--------------------------------------------------------
; special function registers
;--------------------------------------------------------
;--------------------------------------------------------
; ram data
;--------------------------------------------------------
	.area _DATA
;--------------------------------------------------------
; ram data
;--------------------------------------------------------
	.area _INITIALIZED
;--------------------------------------------------------
; absolute external ram data
;--------------------------------------------------------
	.area _DABS (ABS)
;--------------------------------------------------------
; global & static initialisations
;--------------------------------------------------------
	.area _HOME
	.area _GSINIT
	.area _GSFINAL
	.area _GSINIT
;--------------------------------------------------------
; Home
;--------------------------------------------------------
	.area _HOME
	.area _HOME
;--------------------------------------------------------
; code
;--------------------------------------------------------
	.area _CODE
;src/branch_corner_cases.c:8: int main(void)
;	---------------------------------
; Function main
; ---------------------------------
_main::
;src/branch_corner_cases.c:41: __endasm;
;	Backward tiny loop with negative displacement.
	ld	b, #0x05
	bcc_tiny_loop$:
	dec	b
	jr	nz, bcc_tiny_loop$
;	Forward taken and not-taken paths.
	xor	a, a
	cp	#0x00
	jr	z, bcc_forward_taken$
	jr	bcc_forward_join$
	bcc_forward_taken$:
	ld	a, #0x33
	bcc_forward_join$:
	cp	#0x33
	jr	nz, bcc_fail$
;	Mixed JR/DJNZ path with two exits.
	ld	c, #0x03
	ld	b, #0x06
	bcc_mix_loop$:
	dec	c
	jr	nz, bcc_mix_next$
	ld	c, #0x03
	bcc_mix_next$:
	djnz	bcc_mix_loop$
	halt
	bcc_fail$:
	jr	bcc_fail$
00102$:
;src/branch_corner_cases.c:46: __endasm;
	halt
;src/branch_corner_cases.c:49: return 0;
;src/branch_corner_cases.c:50: }
	jr	00102$
	.area _CODE
	.area _INITIALIZER
	.area _CABS (ABS)
