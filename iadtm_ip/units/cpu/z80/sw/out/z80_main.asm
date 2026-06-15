;--------------------------------------------------------
; File Created by SDCC : free open source ANSI-C Compiler
; Version 4.0.0 #11528 (Linux)
;--------------------------------------------------------
	.module main
	.optsdcc -mz80
	
;--------------------------------------------------------
; Public variables in this module
;--------------------------------------------------------
	.globl _main
	.globl _g_mem_sink
	.globl _g_sum
	.globl _g_acc
;--------------------------------------------------------
; special function registers
;--------------------------------------------------------
;--------------------------------------------------------
; ram data
;--------------------------------------------------------
	.area _DATA
_g_acc::
	.ds 1
_g_sum::
	.ds 1
_g_mem_sink::
	.ds 1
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
;src/main.c:12: static unsigned char accumulate(unsigned char n)
;	---------------------------------
; Function accumulate
; ---------------------------------
_accumulate:
;src/main.c:15: unsigned char acc = 0;
;src/main.c:17: for (i = 0; i < n; i++) {
	ld	bc, #0x0000
00103$:
	ld	hl, #2
	add	hl, sp
	ld	a, b
	sub	a, (hl)
	jr	NC,00101$
;src/main.c:18: acc += i;
	ld	a, c
	add	a, b
	ld	c, a
;src/main.c:17: for (i = 0; i < n; i++) {
	inc	b
	jr	00103$
00101$:
;src/main.c:21: return acc;
	ld	l, c
;src/main.c:22: }
	ret
;src/main.c:24: int main(void)
;	---------------------------------
; Function main
; ---------------------------------
_main::
;src/main.c:31: g_sum = (unsigned char)(a + b);
	ld	iy, #_g_sum
	ld	0 (iy), #0x46
;src/main.c:32: g_acc = (unsigned char)(g_sum ^ c);
	ld	a, 0 (iy)
	xor	a, #0x56
	ld	(_g_acc+0), a
;src/main.c:34: if (g_acc & 0x01) {
	ld	a,(#_g_acc + 0)
	rrca
	jr	NC,00102$
;src/main.c:35: g_acc = (unsigned char)(g_acc + d);
	ld	hl, #_g_acc
	ld	a, (hl)
	add	a, #0x78
	ld	(hl), a
	jr	00103$
00102$:
;src/main.c:37: g_acc = (unsigned char)(g_acc - d);
	ld	hl, #_g_acc
	ld	a, (hl)
	add	a, #0x88
	ld	(hl), a
00103$:
;src/main.c:40: g_mem_sink = accumulate(10u);
	ld	a, #0x0a
	push	af
	inc	sp
	call	_accumulate
	inc	sp
	ld	a, l
	ld	(_g_mem_sink+0), a
00105$:
;src/main.c:45: __endasm;
	halt
;src/main.c:48: return 0;
;src/main.c:49: }
	jr	00105$
	.area _CODE
	.area _INITIALIZER
	.area _CABS (ABS)
