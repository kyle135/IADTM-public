// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// ps1_card_test.S - the memory card in port 1, for the whole image's bench (make save_sim)
//
// Runs as the BIOS, a start at a time. Each start reads sector 0, which must be a formatted
// card's, then sector 3F5h: a count of the starts so far, and bytes made from it. It checks
// them, writes the sector for the next count, reads it back, and reads the pad's ID on the
// same port. The result goes to main RAM 6000h: 600D0000h + the new count, or BAD00000h + the
// step that failed. The flag byte the first read got is at 6004h.
//---------------------------------------------------------------------------------------
#define IO      0xBF801000          /* $s0 */
#define JDATA   0x040
#define JSTAT   0x044
#define JMODE   0x048
#define JCTRL   0x04A
#define JBAUD   0x04E
#define PORT1   0x1003              /* TXEN, select port 1, /ACK interrupt */
#define RESULT  0xA0006000          /* $s1 */
#define BUF     0xA0006100
#define SECTOR  0x3F5
#define WAITS   20000               /* polls for an /ACK: a read's late one is 0.9 ms */

    .set reorder
    .set noat
    .text
    .globl _start
_start:
    li    $s0, IO
    li    $s1, RESULT
    sw    $zero, 0($s1)
    li    $t0, 0x40
    sh    $t0, JCTRL($s0)           // reset the port
    li    $t0, 0x0D
    sh    $t0, JMODE($s0)
    li    $t0, 0x88                 // 250 kHz
    sh    $t0, JBAUD($s0)

    // Step 1: sector 0 starts with "MC"
    li    $s7, 1
    li    $a0, 0
    jal   read
    sw    $s6, 4($s1)               // the flag byte
    li    $t0, 0x47
    bne   $v0, $t0, bad
    li    $t8, BUF
    lhu   $t1, 0($t8)
    li    $t0, 0x434D
    bne   $t1, $t0, bad

    // Step 2: the count so far, and the bytes made from it
    li    $s7, 2
    li    $a0, SECTOR
    jal   read
    li    $t0, 0x47
    bne   $v0, $t0, bad
    li    $t8, BUF
    lbu   $s2, 0($t8)               // the count
    beq   $s2, $zero, first         // a blank sector: the first start
    jal   verify
    bne   $v0, $zero, bad
first:

    // Step 3: write the next count's
    li    $s7, 3
    addiu $s2, $s2, 1
    li    $t8, BUF
    li    $t1, 0
1:  addu  $t2, $t8, $t1
    sll   $t3, $t1, 3
    subu  $t3, $t3, $t1             // 7 i + count
    addu  $t3, $t3, $s2
    sb    $t3, 0($t2)
    addiu $t1, $t1, 1
    li    $t0, 128
    bne   $t1, $t0, 1b
    li    $a0, SECTOR
    jal   write
    li    $t0, 0x47
    bne   $v0, $t0, bad

    // Step 4: read it back
    li    $s7, 4
    li    $t8, BUF
    li    $t1, 32
1:  sw    $zero, 0($t8)
    addiu $t8, $t8, 4
    addiu $t1, $t1, -1
    bne   $t1, $zero, 1b
    li    $a0, SECTOR
    jal   read
    li    $t0, 0x47
    bne   $v0, $t0, bad
    jal   verify
    bne   $v0, $zero, bad
    bne   $s6, $zero, bad           // the flag has gone

    // Step 5: the pad answers on the same port
    li    $s7, 5
    jal   select
    li    $a0, 0x01
    jal   byte
    li    $a0, 0x42
    jal   byte
    li    $t0, 0x41
    bne   $v0, $t0, bad
    sh    $zero, JCTRL($s0)

    li    $t0, 0x600D0000
    or    $t0, $t0, $s2
    sw    $t0, 0($s1)
2:  b     2b

bad:
    li    $t0, 0xBAD00000
    or    $t0, $t0, $s7
    sw    $t0, 0($s1)
3:  b     3b

// $v0 = 0 when BUF holds the bytes of count $s2
verify:
    li    $t8, BUF
    li    $t1, 0
    li    $v0, 0
1:  addu  $t2, $t8, $t1
    lbu   $t4, 0($t2)
    sll   $t3, $t1, 3
    subu  $t3, $t3, $t1
    addu  $t3, $t3, $s2
    xor   $t3, $t3, $t4
    andi  $t3, $t3, 0xFF
    or    $v0, $v0, $t3
    addiu $t1, $t1, 1
    li    $t0, 128
    bne   $t1, $t0, 1b
    jr    $ra

select:
    li    $t0, PORT1
    sh    $t0, JCTRL($s0)
    li    $t0, 40
1:  addiu $t0, $t0, -1
    bne   $t0, $zero, 1b
    jr    $ra

// Send $a0, the answer in $v0; then wait for /ACK, not for ever
byte:
    li    $t0, PORT1 | 0x10
    sh    $t0, JCTRL($s0)           // clear the /ACK interrupt
    sb    $a0, JDATA($s0)
1:  lw    $t0, JSTAT($s0)
    andi  $t0, $t0, 2
    beq   $t0, $zero, 1b
    lbu   $v0, JDATA($s0)
    li    $t1, WAITS
1:  lw    $t0, JSTAT($s0)
    andi  $t0, $t0, 0x200
    bne   $t0, $zero, 2f
    addiu $t1, $t1, -1
    bne   $t1, $zero, 1b
    li    $v0, -1                   // none came
2:  jr    $ra

// A byte without an /ACK after it: the last
last:
    li    $t0, PORT1 | 0x10
    sh    $t0, JCTRL($s0)
    sb    $a0, JDATA($s0)
1:  lw    $t0, JSTAT($s0)
    andi  $t0, $t0, 2
    beq   $t0, $zero, 1b
    lbu   $v0, JDATA($s0)
    sh    $zero, JCTRL($s0)         // let go of the port
    li    $t0, 200
1:  addiu $t0, $t0, -1
    bne   $t0, $zero, 1b
    jr    $ra

// 81h, the command $a1, two zeros, sector $a0. The flag byte in $s6
head:
    move  $s5, $ra
    move  $s4, $a0
    jal   select
    li    $a0, 0x81
    jal   byte
    move  $a0, $a1
    jal   byte
    move  $s6, $v0
    li    $a0, 0
    jal   byte
    li    $a0, 0
    jal   byte
    srl   $a0, $s4, 8
    jal   byte
    andi  $a0, $s4, 0xFF
    jal   byte
    jr    $s5

// Sector $a0 into BUF; $v0 is the end byte, or 0 when the sum is wrong
read:
    move  $s3, $ra
    li    $a1, 0x52
    jal   head
    li    $a2, 4                    // 5C 5D MSB LSB
1:  li    $a0, 0
    jal   byte
    addiu $a2, $a2, -1
    bne   $a2, $zero, 1b
    srl   $a3, $s4, 8
    xor   $a3, $a3, $s4             // the sum
    li    $t8, BUF
    li    $a2, 128
1:  li    $a0, 0
    jal   byte
    sb    $v0, 0($t8)
    xor   $a3, $a3, $v0
    addiu $t8, $t8, 1
    addiu $a2, $a2, -1
    bne   $a2, $zero, 1b
    li    $a0, 0
    jal   byte
    xor   $a3, $a3, $v0
    li    $a0, 0
    jal   last
    andi  $a3, $a3, 0xFF
    beq   $a3, $zero, 2f
    li    $v0, 0
2:  jr    $s3

// BUF into sector $a0; $v0 is the end byte
write:
    move  $s3, $ra
    li    $a1, 0x57
    jal   head
    srl   $a3, $s4, 8
    xor   $a3, $a3, $s4
    li    $t8, BUF
    li    $a2, 128
1:  lbu   $a0, 0($t8)
    xor   $a3, $a3, $a0
    jal   byte
    addiu $t8, $t8, 1
    addiu $a2, $a2, -1
    bne   $a2, $zero, 1b
    andi  $a0, $a3, 0xFF
    jal   byte
    li    $a0, 0
    jal   byte
    li    $a0, 0
    jal   byte
    li    $a0, 0
    jal   last
    jr    $s3
