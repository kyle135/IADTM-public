/* Author: Kyle D. Gilsdorf */
/*
 * dkboot: a standalone program for the IP4 PROM to load from a SCSI disk
 * (boot -f dksc(0,1,8)dkboot). It prints on the console DUART, checks a 12 KB
 * pattern that came in over SCSI DMA (25 blocks), and returns to the monitor.
 * Built by mkvh.py's --coff wrapper; see the unit README.
 */
	.set	noreorder
	.set	noat
	.text
	.globl	_start
_start:
	move	$s7, $ra			# the PROM's return address
	la	$a0, hello
	bal	puts
	nop

	la	$t0, pattern			# byte i of the pattern is (i * 7) & 0xff
	li	$t1, PATTERN_SIZE
	move	$t2, $zero			# i
	move	$t3, $zero			# i * 7
1:	addu	$t4, $t0, $t2
	lbu	$t5, 0($t4)
	andi	$t6, $t3, 0xff
	bne	$t5, $t6, bad
	addiu	$t2, $t2, 1
	bne	$t2, $t1, 1b
	addiu	$t3, $t3, 7

	la	$a0, good
	b	done
	nop
bad:	la	$a0, broken
done:	bal	puts
	nop
	jr	$s7
	move	$v0, $zero

/* puts: $a0 = NUL-terminated string; uses $t7-$t9 */
puts:	lui	$t9, 0xbfb8
2:	lbu	$t8, 0($a0)
	nop				# load delay slot
	beqz	$t8, 4f
	nop
3:	lbu	$t7, 0x14($t9)			# DUART 1 SRA: wait for TxRDY
	nop				# load delay slot
	andi	$t7, $t7, 0x04
	beqz	$t7, 3b
	nop
	sb	$t8, 0x34($t9)			# DUART 1 THRA
	b	2b
	addiu	$a0, $a0, 1
4:	jr	$ra
	nop

	.data
hello:	.asciz	"\r\ndkboot: loaded from SCSI disk by the WD33C93 and IP4 DMA\r\n"
good:	.asciz	"dkboot: 12 KB pattern read back from 25 blocks: good\r\n"
broken:	.asciz	"dkboot: 12 KB pattern read back from 25 blocks: BAD\r\n"
	.balign	4
	.equ	PATTERN_SIZE, 12288
pattern:
	.set	i, 0
	.rept	PATTERN_SIZE
	.byte	(i * 7) & 0xff
	.set	i, i + 1
	.endr
