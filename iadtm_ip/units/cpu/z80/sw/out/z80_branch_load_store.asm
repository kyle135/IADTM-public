;--------------------------------------------------------
; File Created by SDCC : free open source ANSI-C Compiler
; Version 4.0.0 #11528 (Linux)
;--------------------------------------------------------
	.module branch_load_store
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
;src/branch_load_store.c:8: int main(void)
;	---------------------------------
; Function main
; ---------------------------------
_main::
;src/branch_load_store.c:33: __endasm;
;	Write 8 bytes to 0x2000..0x2007 using DJNZ and LD (HL),A.
	ld	hl, #0x2000
	ld	b, #0x08
	ld	a, #0x10
	bls_fill_loop$:
	ld	(hl), a
	inc	hl
	add	a, #0x03
	djnz	bls_fill_loop$
;	Fold a small checksum from memory with a C-controlled loop.
	ld	hl, #0x2000
	ld	c, #0x08
	xor	a, a
	bls_fold_loop$:
	add	a, (hl)
	inc	hl
	dec	c
	jr	nz, bls_fold_loop$
;	End after loops complete.
	halt
00102$:
;src/branch_load_store.c:38: __endasm;
	halt
;src/branch_load_store.c:41: return 0;
;src/branch_load_store.c:42: }
	jr	00102$
	.area _CODE
	.area _INITIALIZER
	.area _CABS (ABS)
