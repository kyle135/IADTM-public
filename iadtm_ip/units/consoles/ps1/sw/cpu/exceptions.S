// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// exceptions.S - Gate 3: synchronous exceptions, EPC, Cause, BadVAddr and the SR stack
//
// Each case takes one exception and checks what the handler logged: the count, Cause
// (ExcCode, CE, BD, BT), EPC, BadVAddr where it applies, and SR at entry, whose KU/IE stack
// has been pushed; RFE pops it on the way back. Expected values follow the R3000A as
// psx-spx and DuckStation describe it: Cause.BD and EPC = the branch whenever the
// faulting instruction sits in a delay slot, taken or not, and Cause.BT when the branch
// is taken (TAR is checked in debugregs.S); BadVAddr = the faulting
// address for AdEL/AdES, including a misaligned jump target.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

#define USER_CODE 0x00002000         /* kuseg; copied through 0xA0002000 */

_start:
    j     main
    nop

    .org  0x180
    EXC_HANDLER

main:
    EXC_INIT

    // SYSCALL, with the KU/IE stack pushed on entry and popped by RFE
    li    $t0, 0x00400015            // BEV, IEc, IEp, IEo (IM is 0: no interrupts)
    mtc0  $t0, $12
    nop
sys1:
    syscall
    mfc0  $t1, $12
    nop
    CHECK_LOG EXC_COUNT, 1, 1
    CHECK_LOG EXC_CAUSE, 0x00000020, 2
    CHECK_LOG_ADDR EXC_EPC, sys1, 3
    CHECK_LOG EXC_SR, 0x00400014, 4
    CHECK $t1, 0x00400015, 5
    li    $t0, 0x00400000
    mtc0  $t0, $12

    // BREAK and a reserved instruction
brk1:
    break
    CHECK_LOG EXC_CAUSE, 0x00000024, 10
    CHECK_LOG_ADDR EXC_EPC, brk1, 11
ri1:
    .word 0xFC000000
    CHECK_LOG EXC_CAUSE, 0x00000028, 12
    CHECK_LOG_ADDR EXC_EPC, ri1, 13
    CHECK_LOG EXC_COUNT, 3, 14

    // Coprocessor unusable: COP1 and COP3 always, COP2 while SR.CU2 is clear
cpu1:
    .word 0x44000000                 // mfc1 $0,$0
    CHECK_LOG EXC_CAUSE, 0x1000002C, 20
    CHECK_LOG_ADDR EXC_EPC, cpu1, 21
cpu2:
    .word 0x48000000                 // mfc2 $0,$0
    CHECK_LOG EXC_CAUSE, 0x2000002C, 22
    CHECK_LOG_ADDR EXC_EPC, cpu2, 23
cpu3:
    .word 0x4C000000                 // cop3
    CHECK_LOG EXC_CAUSE, 0x3000002C, 24
    CHECK_LOG_ADDR EXC_EPC, cpu3, 25

    // Overflow: the destination keeps its value
    li    $t0, 0x7FFFFFFF
    li    $t1, 0x80000000
    li    $t2, 0x5555
ov1:
    add   $t2, $t0, $t0
    CHECK $t2, 0x5555, 30
    CHECK_LOG EXC_CAUSE, 0x00000030, 31
    CHECK_LOG_ADDR EXC_EPC, ov1, 32
ov2:
    addi  $t2, $t0, 1
    CHECK $t2, 0x5555, 33
    CHECK_LOG_ADDR EXC_EPC, ov2, 34
ov3:
    sub   $t2, $t1, $t0
    CHECK $t2, 0x5555, 35
    CHECK_LOG_ADDR EXC_EPC, ov3, 36
    add   $t3, $t0, $t1              // no overflow: 0x7FFFFFFF + 0x80000000
    CHECK $t3, 0xFFFFFFFF, 37
    CHECK_LOG EXC_COUNT, 9, 38

    // Address errors: misaligned loads (AdEL) and stores (AdES) set BadVAddr
    li    $s0, DATA1
adel1:
    lw    $t2, 2($s0)
    CHECK_LOG EXC_CAUSE, 0x00000010, 40
    CHECK_LOG_ADDR EXC_EPC, adel1, 41
    CHECK_LOG EXC_BADV, DATA1 + 2, 42
    CHECK $t2, 0x5555, 43
adel2:
    lhu   $t2, 5($s0)
    CHECK_LOG EXC_CAUSE, 0x00000010, 44
    CHECK_LOG EXC_BADV, DATA1 + 5, 45
ades1:
    sw    $t0, 1($s0)
    CHECK_LOG EXC_CAUSE, 0x00000014, 46
    CHECK_LOG_ADDR EXC_EPC, ades1, 47
    CHECK_LOG EXC_BADV, DATA1 + 1, 48
ades2:
    sh    $t0, 7($s0)
    CHECK_LOG EXC_CAUSE, 0x00000014, 49
    CHECK_LOG EXC_BADV, DATA1 + 7, 50

    // A misaligned jump target faults at the target: EPC = BadVAddr = the target
    la    $t0, fetch_ok
    addiu $t0, $t0, 2
    SET_RESUME fetch_ok
    jr    $t0
    nop
    b     fail
    addiu $k1, $zero, 51
fetch_ok:
    CHECK_LOG EXC_CAUSE, 0x00000010, 52
    CHECK_LOG_ADDR EXC_EPC, fetch_ok + 2, 53
    CHECK_LOG_ADDR EXC_BADV, fetch_ok + 2, 54
    CHECK_LOG EXC_COUNT, 14, 55

    // In delay slots: EPC is the branch, Cause.BD is set, and Cause.BT when it is taken
    SET_RESUME ds1_done
ds1:
    beq   $zero, $zero, ds1_done     // taken
    syscall
ds1_done:
    CHECK_LOG EXC_CAUSE, 0xC0000020, 60
    CHECK_LOG_ADDR EXC_EPC, ds1, 61
    SET_RESUME ds2_done
ds2:
    bne   $zero, $zero, fail         // not taken
    syscall
ds2_done:
    CHECK_LOG EXC_CAUSE, 0x80000020, 62
    CHECK_LOG_ADDR EXC_EPC, ds2, 63
    SET_RESUME ds3_done
ds3:
    j     ds3_done
    break
ds3_done:
    CHECK_LOG EXC_CAUSE, 0xC0000024, 64
    CHECK_LOG_ADDR EXC_EPC, ds3, 65
    li    $t0, 0x7FFFFFFF
    la    $t5, ds4_done
    SET_RESUME ds4_done
ds4:
    jr    $t5
    add   $t2, $t0, $t0              // overflow in a JR delay slot
ds4_done:
    CHECK_LOG EXC_CAUSE, 0xC0000030, 66
    CHECK_LOG_ADDR EXC_EPC, ds4, 67
    CHECK_LOG EXC_COUNT, 18, 68

    // SR.BEV clear: the vector is 0x80000080 (a stub in RAM that marks the log)
    COPY_WORDS ram_vector, 0xA0000080, 6
    mtc0  $zero, $12
    nop
bev0:
    syscall
    li    $t0, 0x00400000
    mtc0  $t0, $12
    CHECK_LOG EXC_MARK, 0xA0000000, 70
    CHECK_LOG_ADDR EXC_EPC, bev0, 71
    CHECK_LOG EXC_SR, 0x00000000, 72

    // User mode: kernel addresses and COP0 are off limits
    COPY_WORDS user_code, 0xA0000000 + USER_CODE, (user_code_end - user_code) / 4
    li    $t0, 0x00400008            // KUp: RFE drops into user mode
    mtc0  $t0, $12
    li    $t0, USER_CODE
    jr    $t0
    rfe
kernel_return:
    CHECK_LOG EXC_COUNT, 24, 80
    CHECK_LOG EXC_CAUSE, 0x00000010, 81  // the fetch of kernel_return in user mode
    CHECK_LOG_ADDR EXC_EPC, kernel_return, 82
    CHECK_LOG_ADDR EXC_BADV, kernel_return, 83
    CHECK_LOG EXC_SR, 0x00400008, 84
    lui   $t8, 0xA000                // user-mode results, stored by user_code
    lw    $t1, 0x1020($t8)
    lw    $t2, 0x1024($t8)
    lw    $t3, 0x1028($t8)
    lw    $t4, 0x102C($t8)
    nop
    CHECK $t1, 0x00000010, 85        // AdEL on a kseg1 load
    CHECK $t2, 0x0000002C, 86        // CpU (CE 0) on MFC0
    CHECK $t3, 0x00000020, 87        // Syscall
    CHECK $t4, 0x00000014, 88        // AdES on a kseg1 store
    mfc0  $t0, $12
    nop
    CHECK $t0, 0x00400000, 89        // back in kernel mode

    END_TEST

// Copied to 0x80000080 for the BEV-clear case
ram_vector:
    lui   $k0, 0xA000
    sw    $k0, EXC_MARK($k0)
    lui   $k0, 0xBFC0
    ori   $k0, $k0, 0x0180
    jr    $k0
    nop

// Copied to kuseg 0x00002000 and run in user mode. After each exception it copies the
// logged Cause through kuseg (allowed in user mode) for the kernel to check, then
// returns to kernel code with a jump the fetch of which faults.
user_code:
    lui   $t0, 0xA002
    lw    $t1, 0($t0)                // AdEL
    lw    $t5, 0x1004($zero)         // logged Cause, through kuseg
    nop
    sw    $t5, 0x1020($zero)
    mfc0  $t2, $12                   // CpU, CE 0
    lw    $t5, 0x1004($zero)
    nop
    sw    $t5, 0x1024($zero)
    syscall
    lw    $t5, 0x1004($zero)
    nop
    sw    $t5, 0x1028($zero)
    sw    $t1, 0($t0)                // AdES
    lw    $t5, 0x1004($zero)
    nop
    sw    $t5, 0x102C($zero)
    li    $t5, 0x00400000            // the handler leaves with this SR
    sw    $t5, 0x101C($zero)
    la    $t5, kernel_return
    sw    $t5, 0x1014($zero)
    jr    $t5                        // fetching kernel_return in user mode: AdEL
    nop
user_code_end:
