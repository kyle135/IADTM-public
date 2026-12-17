// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// ps1_cpu_test.inc - shared definitions for the Gate 1 directed CPU programs
//
// Each program runs from the BIOS reset vector (0xBFC00000), checks its own results,
// and ends with a word store to the trace bench's control port: 0 means every check
// passed, any other value is the id of the first check that failed. The same image runs
// on sw/tools/ps1_mips_ref.py, whose trace the RTL trace must match.
//
// Programs avoid behavior that Gate 1 does not cover: exceptions and COP0/COP2.
//---------------------------------------------------------------------------------------
#define CTRL_HI   0xBF80          /* kseg1 view of the control port, 0x1F802100 */
#define CTRL_LO   0x2100
#define DATA0     0x80010000      /* kseg0 data window, physical 0x00010000 */
#define DATA1     0xA0020000      /* kseg1 data window, physical 0x00020000 */

    .set noreorder
    .set noat
    .text
    .globl _start

// Fail with status \id unless \reg holds \value. Clobbers $at and $k1.
.macro CHECK reg, value, id
    li    $at, \value
    bne   \reg, $at, fail
    addiu $k1, $zero, \id
.endm

// As CHECK, for an address: \label is a symbol.
.macro CHECK_ADDR reg, label, id
    la    $at, \label
    bne   \reg, $at, fail
    addiu $k1, $zero, \id
.endm

// End of program: report pass, or the failing check id from fail.
.macro END_TEST
    lui   $k0, CTRL_HI
    sw    $zero, CTRL_LO($k0)
99: b     99b
    nop
fail:
    lui   $k0, CTRL_HI
    sw    $k1, CTRL_LO($k0)
98: b     98b
    nop
.endm
