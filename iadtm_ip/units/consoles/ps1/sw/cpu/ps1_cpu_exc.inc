// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// ps1_cpu_exc.inc - exception handler and helpers for the Gate 3 programs
//
// Layout of a program that takes exceptions:
//
//     _start:  j main
//              nop
//              .org 0x180
//              EXC_HANDLER          // the general vector while SR.BEV is set
//     main:    EXC_INIT
//
// The handler logs the exception to kseg1 RAM, clears the software interrupt bits,
// lowers the bench's interrupt sources and acknowledges every I_STAT bit, and resumes:
//   * at the address in EXC_RESUME, if the program set one (it is then cleared), and
//     with SR set to EXC_SR instead of RFE if that is nonzero (to leave user mode);
//   * otherwise at EPC for an interrupt and EPC + 4 for anything else, through RFE.
// It uses only $k0 and $k1.
//---------------------------------------------------------------------------------------
#define EXC_LOG     0x1000          /* offsets from 0xA0000000 */
#define EXC_COUNT   0x1000          /* exceptions taken */
#define EXC_CAUSE   0x1004          /* Cause at entry */
#define EXC_EPC     0x1008
#define EXC_BADV    0x100C          /* BadVAddr at entry */
#define EXC_SR      0x1010          /* SR at entry */
#define EXC_RESUME  0x1014          /* resume address set by the program, or 0 */
#define EXC_MARK    0x1018          /* written by the RAM-vector stub */
#define EXC_NEWSR   0x101C          /* SR to load instead of RFE, or 0 */
#define IRQ_PORT_LO 0x2104          /* bench interrupt port, 0xBF802104 */
#define I_STAT_LO   0x1070          /* interrupt controller, 0xBF801070 */
#define I_MASK_LO   0x1074

.macro EXC_HANDLER
exc_handler:
    lui   $k1, 0xA000
    mfc0  $k0, $13
    nop
    sw    $k0, EXC_CAUSE($k1)
    mfc0  $k0, $14
    nop
    sw    $k0, EXC_EPC($k1)
    mfc0  $k0, $8
    nop
    sw    $k0, EXC_BADV($k1)
    mfc0  $k0, $12
    nop
    sw    $k0, EXC_SR($k1)
    lw    $k0, EXC_COUNT($k1)
    nop
    addiu $k0, $k0, 1
    sw    $k0, EXC_COUNT($k1)
    // Clear the interrupt sources; the load after the stores makes sure they have
    // reached the bus before RFE re-enables interrupts.
    mtc0  $zero, $13
    lui   $k0, CTRL_HI
    sw    $zero, IRQ_PORT_LO($k0)
    sw    $zero, I_STAT_LO($k0)
    lw    $k0, EXC_NEWSR($k1)
    nop
    bne   $k0, $zero, 3f
    nop
    lw    $k0, EXC_RESUME($k1)
    nop
    bne   $k0, $zero, 2f
    sw    $zero, EXC_RESUME($k1)
    mfc0  $k0, $14
    lw    $k1, EXC_CAUSE($k1)
    nop
    andi  $k1, $k1, 0x7C
    beq   $k1, $zero, 2f             // interrupt: back to EPC
    nop
    addiu $k0, $k0, 4
2:  jr    $k0
    rfe
3:  mtc0  $k0, $12                   // leave with this SR instead of RFE
    sw    $zero, EXC_NEWSR($k1)
    lw    $k0, EXC_RESUME($k1)
    nop
    sw    $zero, EXC_RESUME($k1)
    jr    $k0
    nop
.endm

// Zero the log
.macro EXC_INIT
    lui   $t9, 0xA000
    sw    $zero, EXC_COUNT($t9)
    sw    $zero, EXC_CAUSE($t9)
    sw    $zero, EXC_EPC($t9)
    sw    $zero, EXC_BADV($t9)
    sw    $zero, EXC_SR($t9)
    sw    $zero, EXC_RESUME($t9)
    sw    $zero, EXC_MARK($t9)
    sw    $zero, EXC_NEWSR($t9)
.endm

// Check a log word against a value or an address. Clobbers $t8, $at, $k1.
.macro CHECK_LOG off, value, id
    lui   $t8, 0xA000
    lw    $t8, \off($t8)
    nop
    CHECK $t8, \value, \id
.endm

.macro CHECK_LOG_ADDR off, label, id
    lui   $t8, 0xA000
    lw    $t8, \off($t8)
    nop
    CHECK_ADDR $t8, \label, \id
.endm

// Fail unless \lo <= EPC <= \hi (labels). Clobbers $t8, $at, $k1.
.macro CHECK_EPC_IN lo, hi, id
    lui   $t8, 0xA000
    lw    $t8, EXC_EPC($t8)
    la    $at, \lo
    sltu  $at, $t8, $at
    bne   $at, $zero, fail
    addiu $k1, $zero, \id
    la    $at, \hi
    sltu  $at, $at, $t8
    bne   $at, $zero, fail
    nop
.endm

// Make the handler resume at \label. Clobbers $t8, $t9.
.macro SET_RESUME label
    la    $t8, \label
    lui   $t9, 0xA000
    sw    $t8, EXC_RESUME($t9)
.endm

// Copy \count words from \label to \dst. Clobbers $t6-$t9.
.macro COPY_WORDS label, dst, count
    la    $t8, \label
    li    $t9, \dst
    li    $t7, \count
4:  lw    $t6, 0($t8)
    addiu $t8, $t8, 4
    sw    $t6, 0($t9)
    addiu $t7, $t7, -1
    bne   $t7, $zero, 4b
    addiu $t9, $t9, 4
.endm
