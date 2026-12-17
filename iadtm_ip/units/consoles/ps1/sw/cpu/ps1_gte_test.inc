// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// ps1_gte_test.inc - GTE command fields and register access for the Gate 4 programs
// (after ps1_cpu_test.inc). Each GETD/GETC reads one register and checks it; the read
// also waits out the GTE's busy time.
//---------------------------------------------------------------------------------------
#define SF        (1 << 19)
#define LM        (1 << 10)
#define MX(m)     ((m) << 17)
#define VX(v)     ((v) << 15)
#define CV(c)     ((c) << 13)

// A GTE command: COP2 with bit 25 set and the command fields
.macro GTECMD fields
    .word 0x4A000000 | (\fields)
.endm

.macro SETD reg, value
    li    $t0, \value
    mtc2  $t0, $\reg
.endm

.macro SETC reg, value
    li    $t0, \value
    ctc2  $t0, $\reg
.endm

.macro GETD reg, value, id
    mfc2  $t1, $\reg
    nop
    CHECK $t1, \value, \id
.endm

.macro GETC reg, value, id
    cfc2  $t1, $\reg
    nop
    CHECK $t1, \value, \id
.endm
