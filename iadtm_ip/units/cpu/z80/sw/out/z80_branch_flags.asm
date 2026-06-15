;--------------------------------------------------------
; File Created by SDCC : free open source ANSI-C Compiler
; Version 4.0.0 #11528 (Linux)
;--------------------------------------------------------
	.module branch_flags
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
;src/branch_flags.c:8: int main(void)
;	---------------------------------
; Function main
; ---------------------------------
_main::
;src/branch_flags.c:46: __endasm;
	ld	b, #0x10
	ld	c, #0x00
	ld	d, #0x00
	ld	e, #0x00
	bfl_loop$:
	ld	a, b
	and	#0x03
	jr	z, bfl_case_c$
	cp	#0x01
	jr	z, bfl_case_d$
	inc	e
	jr	bfl_next$
	bfl_case_c$:
	inc	c
	jr	bfl_next$
	bfl_case_d$:
	inc	d
	bfl_next$:
	djnz	bfl_loop$
;	Verify bucket totals: C=4, D=4, E=8.
	ld	a, c
	cp	#0x04
	jr	nz, bfl_fail$
	ld	a, d
	cp	#0x04
	jr	nz, bfl_fail$
	ld	a, e
	cp	#0x08
	jr	nz, bfl_fail$
	halt
	bfl_fail$:
	jr	bfl_fail$
00102$:
;src/branch_flags.c:51: __endasm;
	halt
;src/branch_flags.c:54: return 0;
;src/branch_flags.c:55: }
	jr	00102$
	.area _CODE
	.area _INITIALIZER
	.area _CABS (ABS)
