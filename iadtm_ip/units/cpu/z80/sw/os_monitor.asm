;--------------------------------------------------------
; File Created by SDCC : free open source ANSI-C Compiler
; Version 4.2.0 #13081 (Linux)
;--------------------------------------------------------
	.module os_monitor
	.optsdcc -mz80
	
;--------------------------------------------------------
; Public variables in this module
;--------------------------------------------------------
	.globl _main
	.globl _os_scheduler_init
	.globl _os_peripheral_demo
	.globl _os_memory_test
	.globl _memory_verify_pattern
	.globl _memory_write_pattern
	.globl _io_read_port
	.globl _io_write_port
	.globl _sys_status
	.globl _gpio_port_b
	.globl _gpio_port_a
	.globl _tasks
;--------------------------------------------------------
; special function registers
;--------------------------------------------------------
;--------------------------------------------------------
; ram data
;--------------------------------------------------------
	.area _DATA
_tasks::
	.ds 6
;--------------------------------------------------------
; ram data
;--------------------------------------------------------
	.area _INITIALIZED
_gpio_port_a::
	.ds 2
_gpio_port_b::
	.ds 2
_sys_status::
	.ds 2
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
;src/os_monitor.c:18: void io_write_port(uint16_t port, uint8_t value) {
;	---------------------------------
; Function io_write_port
; ---------------------------------
_io_write_port::
;src/os_monitor.c:19: volatile uint8_t *p = (volatile uint8_t *)port;
;src/os_monitor.c:20: *p = value;
	ld	iy, #2
	add	iy, sp
	ld	a, 0 (iy)
	ld	(hl), a
;src/os_monitor.c:21: }
	pop	hl
	inc	sp
	jp	(hl)
;src/os_monitor.c:23: uint8_t io_read_port(uint16_t port) {
;	---------------------------------
; Function io_read_port
; ---------------------------------
_io_read_port::
;src/os_monitor.c:24: volatile uint8_t *p = (volatile uint8_t *)port;
;src/os_monitor.c:25: return *p;
	ld	a, (hl)
;src/os_monitor.c:26: }
	ret
;src/os_monitor.c:29: void memory_write_pattern(uint16_t start_addr, uint16_t count, uint8_t pattern) {
;	---------------------------------
; Function memory_write_pattern
; ---------------------------------
_memory_write_pattern::
	push	ix
	ld	ix,#0
	add	ix,sp
	push	af
	ex	(sp), hl
;src/os_monitor.c:31: for (i = 0; i < count; i++) {
	ld	bc, #0x0000
00103$:
	ld	a, c
	sub	a, e
	ld	a, b
	sbc	a, d
	jr	NC, 00105$
;src/os_monitor.c:32: *(volatile uint8_t *)(start_addr + i) = pattern;
	pop	hl
	push	hl
	add	hl, bc
	ld	a, 4 (ix)
	ld	(hl), a
;src/os_monitor.c:31: for (i = 0; i < count; i++) {
	inc	bc
	jr	00103$
00105$:
;src/os_monitor.c:34: }
	ld	sp, ix
	pop	ix
	pop	hl
	inc	sp
	jp	(hl)
;src/os_monitor.c:36: uint8_t memory_verify_pattern(uint16_t start_addr, uint16_t count, uint8_t pattern) {
;	---------------------------------
; Function memory_verify_pattern
; ---------------------------------
_memory_verify_pattern::
	push	ix
	ld	ix,#0
	add	ix,sp
	push	af
	push	af
	ld	-2 (ix), l
	ld	-1 (ix), h
	inc	sp
	inc	sp
	push	de
;src/os_monitor.c:38: for (i = 0; i < count; i++) {
	ld	bc, #0x0000
00105$:
	ld	a, c
	sub	a, -4 (ix)
	ld	a, b
	sbc	a, -3 (ix)
	jr	NC, 00103$
;src/os_monitor.c:39: if (*(volatile uint8_t *)(start_addr + i) != pattern) {
	ld	l, -2 (ix)
	ld	h, -1 (ix)
	add	hl, bc
	ld	e, (hl)
	ld	a, 4 (ix)
	sub	a, e
	jr	Z, 00106$
;src/os_monitor.c:40: return 0;  // Verify failed
	xor	a, a
	jr	00107$
00106$:
;src/os_monitor.c:38: for (i = 0; i < count; i++) {
	inc	bc
	jr	00105$
00103$:
;src/os_monitor.c:43: return 1;  // Verify passed
	ld	a, #0x01
00107$:
;src/os_monitor.c:44: }
	ld	sp, ix
	pop	ix
	pop	hl
	inc	sp
	jp	(hl)
;src/os_monitor.c:46: uint8_t os_memory_test(void) {
;	---------------------------------
; Function os_memory_test
; ---------------------------------
_os_memory_test::
;src/os_monitor.c:47: uint8_t result = 1;
	ld	c, #0x01
;src/os_monitor.c:50: memory_write_pattern(0x1000, 256, 0x55);
	push	bc
	ld	a, #0x55
	push	af
	inc	sp
	ld	de, #0x0100
	ld	hl, #0x1000
	call	_memory_write_pattern
	ld	a, #0x55
	push	af
	inc	sp
	ld	de, #0x0100
	ld	hl, #0x1000
	call	_memory_verify_pattern
	pop	bc
;src/os_monitor.c:52: result = 0;
	or	a,a
	jr	NZ, 00102$
	ld	c,a
00102$:
;src/os_monitor.c:56: memory_write_pattern(0x2000, 256, 0xAA);
	push	bc
	ld	a, #0xaa
	push	af
	inc	sp
	ld	de, #0x0100
	ld	hl, #0x2000
	call	_memory_write_pattern
	ld	a, #0xaa
	push	af
	inc	sp
	ld	de, #0x0100
	ld	hl, #0x2000
	call	_memory_verify_pattern
	pop	bc
;src/os_monitor.c:58: result = 0;
	or	a,a
	jr	NZ, 00104$
	ld	c,a
00104$:
;src/os_monitor.c:61: return result;
	ld	a, c
;src/os_monitor.c:62: }
	ret
;src/os_monitor.c:65: void os_peripheral_demo(void) {
;	---------------------------------
; Function os_peripheral_demo
; ---------------------------------
_os_peripheral_demo::
;src/os_monitor.c:70: io_write_port(4, 0xAA);
	ld	a, #0xaa
	push	af
	inc	sp
	ld	hl, #0x0004
	call	_io_write_port
;src/os_monitor.c:73: for (i = 0; i < loop_count; i++) {
	ld	c, #0x00
00103$:
	ld	a, c
	sub	a, #0x05
	ret	NC
;src/os_monitor.c:74: io_write_port(4, 0x55);  // Output 0x55 to GPIO
	push	bc
	ld	a, #0x55
	push	af
	inc	sp
	ld	hl, #0x0004
	call	_io_write_port
	ld	a, #0xaa
	push	af
	inc	sp
	ld	hl, #0x0004
	call	_io_write_port
	pop	bc
;src/os_monitor.c:73: for (i = 0; i < loop_count; i++) {
	inc	c
;src/os_monitor.c:77: }
	jr	00103$
;src/os_monitor.c:89: void os_scheduler_init(void) {
;	---------------------------------
; Function os_scheduler_init
; ---------------------------------
_os_scheduler_init::
;src/os_monitor.c:90: tasks[0].id = 0;
	ld	hl, #_tasks
	ld	(hl), #0x00
;src/os_monitor.c:91: tasks[0].priority = 1;
	ld	hl, #(_tasks + 1)
	ld	(hl), #0x01
;src/os_monitor.c:92: tasks[0].state = 0;  // ready
	ld	hl, #(_tasks + 2)
	ld	(hl), #0x00
;src/os_monitor.c:94: tasks[1].id = 1;
	ld	hl, #(_tasks + 3)
	ld	(hl), #0x01
;src/os_monitor.c:95: tasks[1].priority = 2;
	ld	hl, #(_tasks + 4)
	ld	(hl), #0x02
;src/os_monitor.c:96: tasks[1].state = 2;  // halted
	ld	hl, #(_tasks + 5)
	ld	(hl), #0x02
;src/os_monitor.c:97: }
	ret
;src/os_monitor.c:100: int main(void) {
;	---------------------------------
; Function main
; ---------------------------------
_main::
;src/os_monitor.c:107: io_write_port(4, 0x01);
	ld	a, #0x01
	push	af
	inc	sp
	ld	hl, #0x0004
	call	_io_write_port
;src/os_monitor.c:110: os_scheduler_init();
	call	_os_scheduler_init
;src/os_monitor.c:113: for (data = 0; data < 5; data++) {
	ld	c, #0x00
;src/os_monitor.c:115: while (i < 100) { i++; }
00131$:
	xor	a, a
00101$:
	cp	a, #0x64
	jr	NC, 00121$
	inc	a
	jr	00101$
00121$:
;src/os_monitor.c:113: for (data = 0; data < 5; data++) {
	inc	c
	ld	a, c
	sub	a, #0x05
	jr	C, 00131$
;src/os_monitor.c:120: mem_test_result = os_memory_test();
	call	_os_memory_test
;src/os_monitor.c:123: if (mem_test_result) {
	or	a, a
	jr	Z, 00106$
;src/os_monitor.c:124: io_write_port(4, 0x55);  // Memory test passed
	ld	a, #0x55
	push	af
	inc	sp
	ld	hl, #0x0004
	call	_io_write_port
	jr	00107$
00106$:
;src/os_monitor.c:126: io_write_port(4, 0xEE);  // Memory test failed
	ld	a, #0xee
	push	af
	inc	sp
	ld	hl, #0x0004
	call	_io_write_port
00107$:
;src/os_monitor.c:131: os_peripheral_demo();
	call	_os_peripheral_demo
;src/os_monitor.c:135: while (i < 50) { i++; }
	xor	a, a
00108$:
	cp	a, #0x32
	jr	NC, 00110$
	inc	a
	jr	00108$
00110$:
;src/os_monitor.c:139: for (i = 0; i < 8; i++) {
	ld	b, #0x00
00122$:
;src/os_monitor.c:140: io_write_port(4, i);         // Write incrementing value to GPIO A
	push	bc
	push	bc
	inc	sp
	ld	hl, #0x0004
	call	_io_write_port
	pop	bc
;src/os_monitor.c:141: io_write_port(5, 0xFF - i);  // Write to GPIO Port B
	ld	c, b
	ld	a, #0xff
	sub	a, c
	push	bc
	push	af
	inc	sp
	ld	hl, #0x0005
	call	_io_write_port
	pop	bc
;src/os_monitor.c:139: for (i = 0; i < 8; i++) {
	inc	b
	ld	a, b
	sub	a, #0x08
	jr	C, 00122$
;src/os_monitor.c:146: for (i = 0; i < 4; i++) {
	ld	c, #0x00
00124$:
;src/os_monitor.c:147: data = i * 10;
	ld	a, c
	add	a, a
	add	a, a
	add	a, c
	add	a, a
	ld	b, a
;src/os_monitor.c:148: *(volatile uint8_t *)(0x1000 + i) = data;
	ld	e, c
	ld	d, #0x00
	ld	hl, #0x1000
	add	hl, de
	ld	(hl), b
;src/os_monitor.c:149: *(volatile uint8_t *)(0x2000 + i) = i * 20;
	ld	hl, #0x2000
	add	hl, de
	ex	de, hl
	ld	a, c
	add	a, a
	add	a, a
	add	a, c
	add	a, a
	add	a, a
	ld	(de), a
;src/os_monitor.c:146: for (i = 0; i < 4; i++) {
	inc	c
	ld	a, c
	sub	a, #0x04
	jr	C, 00124$
;src/os_monitor.c:153: io_write_port(4, 0x77);
	ld	a, #0x77
	push	af
	inc	sp
	ld	hl, #0x0004
	call	_io_write_port
;src/os_monitor.c:157: while (i < 20) { i++; }
	xor	a, a
00113$:
	cp	a, #0x14
	jr	NC, 00115$
	inc	a
	jr	00113$
00115$:
;src/os_monitor.c:160: io_write_port(4, 0xCC);
	ld	a, #0xcc
	push	af
	inc	sp
	ld	hl, #0x0004
	call	_io_write_port
;src/os_monitor.c:163: for (data = 0; data < 10; data++) {
	ld	c, #0x00
;src/os_monitor.c:165: while (i < 50) { i++; }
00144$:
	xor	a, a
00116$:
	cp	a, #0x32
	jr	NC, 00127$
	inc	a
	jr	00116$
00127$:
;src/os_monitor.c:163: for (data = 0; data < 10; data++) {
	inc	c
	ld	a, c
	sub	a, #0x0a
	jr	C, 00144$
;src/os_monitor.c:169: io_write_port(4, 0xFF);
	ld	a, #0xff
	push	af
	inc	sp
	ld	hl, #0x0004
	call	_io_write_port
;src/os_monitor.c:174: __endasm;
	halt
;src/os_monitor.c:177: return 0;
	ld	de, #0x0000
;src/os_monitor.c:178: }
	ret
	.area _CODE
	.area _INITIALIZER
__xinit__gpio_port_a:
	.dw #0x0004
__xinit__gpio_port_b:
	.dw #0x0005
__xinit__sys_status:
	.dw #0x0010
	.area _CABS (ABS)
