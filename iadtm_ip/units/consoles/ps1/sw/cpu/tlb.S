// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// tlb.S - the R3000's TLB (TLB_ENABLE = 1; make cpu_trace_tlb)
//
// A PS1 has no TLB: this program runs only on the cpu_trace_tlb bench, against
// sw/tools/r3000_tlb_ref.py (IDT 79R3081 manual, chapters 5 and 6). It checks:
//   * the reset contents (an entry reads back as VPN 0x80000 + i, EntryLo 0), the
//     register write masks (Index keeps P, EntryLo 0xFFFFFF00, EntryHi 0xFFFFFFC0,
//     Context's PTEBase only), SR.TS read-only, Random moving and staying within
//     8-63 over 64 samples, and TLBR keeping N and D apart;
//   * TLBWI/TLBR round trips with N, D, V and G, and TLBP hits (PID, or G) and misses;
//   * loads and stores through kuseg and kseg2 pages, by PID and by G;
//   * UTLB miss (kuseg, vector 0xBFC00100) and TLB miss (kseg2, general vector), TLBL for
//     a load and a fetch, TLBS for a store, an invalid entry (TLBL/TLBS at the general
//     vector), Mod for a store to a page with D clear, each loading BadVAddr,
//     Context.BadVPN and EntryHi.VPN with the PID kept; an address error leaves Context
//     and EntryHi alone, and outranks a TLB miss on a misaligned access;
//   * a fetch miss in a branch delay slot (BD, EPC = the branch, BadVAddr = the slot);
//   * user mode running from a mapped page: a mapped load, kseg2 (AdEL, no lookup) and
//     TLBP (Coprocessor Unusable);
//   * TLBWR at Random, and the manual's UTLB refill handler (figure 6.21) refilling a
//     miss from the page table Context points into, the access then retried;
//   * two entries matching one page: SR.TS set, the lower entry used.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

#define UTLB_MARK   0x1040          /* offsets from 0xA0000000: set by the UTLB vector */
#define REFILL_MODE 0x1044          /* nonzero: the UTLB vector refills from Context */
#define REFILLS     0x1048          /* refills done */
#define USER_OUT    0x1050          /* user-mode results */
#define PTE_BASE    0xA0000000      /* Context.PTEBase: the page table at physical 0 */

    .set  noreorder

_start:
    j     main
    nop

    // The UTLB miss vector (SR.BEV set). In refill mode, the manual's handler: the PTE
    // Context points at goes into EntryLo, TLBWR writes it with EntryHi (loaded by the
    // miss), and the access runs again. Otherwise it marks the UTLB vector and logs the
    // exception through the general handler.
    .org  0x100
utlb_vector:
    lui   $k1, 0xA000
    lw    $k0, REFILL_MODE($k1)
    nop
    beq   $k0, $zero, 1f
    nop
    lw    $k0, REFILLS($k1)
    nop
    addiu $k0, $k0, 1
    sw    $k0, REFILLS($k1)
    mfc0  $k0, $4                    // Context: the PTE's address
    mfc0  $k1, $14                   // EPC
    lw    $k0, 0($k0)
    nop
    mtc0  $k0, $2                    // EntryLo
    nop
    tlbwr
    jr    $k1
    rfe
1:  li    $k0, 1
    sw    $k0, UTLB_MARK($k1)
    j     exc_handler
    nop

    .org  0x180
    EXC_HANDLER

// Write TLB entry \i: EntryHi \hi, EntryLo \lo. Clobbers $t0.
.macro TLBW i, hi, lo
    li    $t0, (\i) << 8
    mtc0  $t0, $0
    li    $t0, \hi
    mtc0  $t0, $10
    li    $t0, \lo
    mtc0  $t0, $2
    nop
    tlbwi
.endm

// Read COP0 register \cr into \reg
.macro RDC0 reg, cr
    mfc0  \reg, \cr
    nop
.endm

// Fail with \id unless one exception was taken, with Cause \cause, through the UTLB
// vector if \utlb is 1, with BadVAddr \bad; then clear the mark and the count.
.macro CHECK_TLB_EXC cause, utlb, bad, id
    CHECK_LOG EXC_COUNT, 1, \id
    CHECK_LOG EXC_CAUSE, \cause, \id + 1
    CHECK_LOG UTLB_MARK, \utlb, \id + 2
    CHECK_LOG EXC_BADV, \bad, \id + 3
    lui   $t8, 0xA000
    sw    $zero, EXC_COUNT($t8)
    sw    $zero, UTLB_MARK($t8)
.endm

main:
    EXC_INIT
    lui   $t9, 0xA000
    sw    $zero, UTLB_MARK($t9)
    sw    $zero, REFILL_MODE($t9)
    sw    $zero, REFILLS($t9)

    // ── Reset state and registers ──────────────────────────────────────────────────
    li    $t0, 40 << 8               // an entry nothing has written
    mtc0  $t0, $0
    nop
    tlbr
    nop
    RDC0  $t1, $10
    RDC0  $t2, $2
    CHECK $t1, 0x80028000, 1
    CHECK $t2, 0x00000000, 2
    RDC0  $t1, $1                    // Random: 8-63 in bits 13:8
    srl   $t1, $t1, 8
    sltiu $at, $t1, 8
    bne   $at, $zero, fail
    addiu $k1, $zero, 3
    sltiu $at, $t1, 64
    beq   $at, $zero, fail
    addiu $k1, $zero, 4
    RDC0  $t2, $1                    // Random moves: three reads are not all equal
    RDC0  $t3, $1
    srl   $t2, $t2, 8
    srl   $t3, $t3, 8
    bne   $t1, $t2, 1f
    nop
    beq   $t1, $t3, fail
    addiu $k1, $zero, 15
1:  li    $t5, 0                     // 64 samples, each gap a little longer than the last:
2:  RDC0  $t1, $1                    // Random stays within 8-63 (wraps from 8 to 63)
    srl   $t1, $t1, 8
    sltiu $at, $t1, 8
    bne   $at, $zero, fail
    addiu $k1, $zero, 16
    move  $t6, $t5
3:  bne   $t6, $zero, 3b
    addiu $t6, $t6, -1
    addiu $t5, $t5, 1
    sltiu $at, $t5, 64
    bne   $at, $zero, 2b
    nop
    li    $t0, 0xFFFFFFFF
    mtc0  $t0, $0
    mtc0  $t0, $2
    mtc0  $t0, $10
    mtc0  $t0, $4
    mtc0  $t0, $1                    // Random: read-only
    RDC0  $t1, $0
    RDC0  $t2, $2
    RDC0  $t3, $10
    RDC0  $t4, $4
    CHECK $t1, 0x00003F00, 5         // P is not written
    CHECK $t2, 0xFFFFFF00, 6
    CHECK $t3, 0xFFFFFFC0, 7
    CHECK $t4, 0xFFE00000, 8         // BadVPN is the hardware's
    li    $t0, 0x00600000            // BEV, TS
    mtc0  $t0, $12
    RDC0  $t1, $12
    CHECK $t1, 0x00400000, 9         // TS is read-only

    // ── TLBWI, TLBR, TLBP ──────────────────────────────────────────────────────────
    TLBW  0, 0x00100040, 0x00010600  // kuseg 0x00100000, PID 1 -> 0x10000, D V
    TLBW  1, 0x00101FC0, 0x00011F00  // kuseg 0x00101000, G (PID 63 ignored) -> 0x11000, N D V
    TLBW  2, 0xC0000000, 0x00011700  // kseg2 0xC0000000, G -> 0x11000, D V
    TLBW  3, 0x00102000, 0x00010300  // kuseg 0x00102000, G -> 0x10000, V (D clear)
    TLBW  4, 0x00103000, 0x00012100  // kuseg 0x00103000, G, V clear
    TLBW  5, 0x00001000, 0x00001700  // kuseg 0x00001000, G -> 0x01000 (the log page), D V
    TLBW  6, 0x00200000, 0x00014300  // kuseg 0x00200000, G -> 0x14000 (user code), V
    TLBW  7, 0x00300000, 0x00015300  // kuseg 0x00300000, G -> 0x15000, V
    mtc0  $zero, $10
    mtc0  $zero, $2
    li    $t0, 1 << 8
    mtc0  $t0, $0
    nop
    tlbr
    nop
    RDC0  $t1, $10
    RDC0  $t2, $2
    CHECK $t1, 0x00101FC0, 10
    CHECK $t2, 0x00011F00, 11
    mtc0  $zero, $0                  // TLBR keeps N and D apart: entry 0 (D V)
    nop
    tlbr
    nop
    RDC0  $t1, $10
    RDC0  $t2, $2
    CHECK $t1, 0x00100040, 17
    CHECK $t2, 0x00010600, 18
    li    $t0, 4 << 8                // and entry 4 (N G)
    mtc0  $t0, $0
    nop
    tlbr
    nop
    RDC0  $t2, $2
    CHECK $t2, 0x00012100, 19
    li    $t0, 0x00100040            // entry 0's VPN and PID
    mtc0  $t0, $10
    nop
    tlbp
    nop
    RDC0  $t1, $0
    CHECK $t1, 0x00000000, 12
    li    $t0, 0x00101000            // entry 1 with PID 0: G matches any PID
    mtc0  $t0, $10
    nop
    tlbp
    nop
    RDC0  $t1, $0
    CHECK $t1, 0x00000100, 13
    li    $t0, 0x00100080            // entry 0's VPN with PID 2: no match
    mtc0  $t0, $10
    nop
    tlbp
    nop
    RDC0  $t1, $0
    CHECK $t1, 0x80000100, 14        // P set, Index kept

    // ── Translation ───────────────────────────────────────────────────────────────
    li    $t0, 0xA0010000
    li    $t1, 0x12345678
    sw    $t1, 0x10($t0)
    li    $t0, 0xA0011000
    li    $t1, 0x9ABCDEF0
    sw    $t1, 0x20($t0)
    li    $t0, 0x00000040            // PID 1
    mtc0  $t0, $10
    nop
    li    $t2, 0x00100000
    lw    $t3, 0x10($t2)             // entry 0
    li    $t4, 0x00101000
    lw    $t5, 0x20($t4)             // entry 1 (G)
    li    $t6, 0xC0000000
    lw    $t7, 0x20($t6)             // entry 2: kseg2
    CHECK $t3, 0x12345678, 20
    CHECK $t5, 0x9ABCDEF0, 21
    CHECK $t7, 0x9ABCDEF0, 22
    li    $t1, 0x0BADF00D
    sw    $t1, 0x14($t2)             // a store through entry 0
    sh    $t1, 0x26($t6)             // and through kseg2
    li    $t0, 0xA0010000
    lw    $t3, 0x14($t0)
    li    $t0, 0xA0011000
    lw    $t5, 0x24($t0)
    nop
    CHECK $t3, 0x0BADF00D, 23
    CHECK $t5, 0xF00D0000, 24
    li    $t3, 0x00102000
    lw    $t5, 0x10($t3)             // entry 3: a load needs no D
    nop
    CHECK $t5, 0x12345678, 25

    // ── TLB exceptions ────────────────────────────────────────────────────────────
    li    $t0, 0xA0000000            // Context.PTEBase
    mtc0  $t0, $4
    li    $t0, 0x00000080            // PID 2: entry 0 no longer matches
    mtc0  $t0, $10
    nop
    lw    $t1, 0x10($t2)             // UTLB miss, TLBL
    CHECK_TLB_EXC 0x08, 1, 0x00100010, 30
    RDC0  $t1, $4
    RDC0  $t3, $10
    CHECK $t1, 0xA0000400, 34        // BadVPN 0x00100
    CHECK $t3, 0x00100080, 35        // VPN loaded, PID 2 kept
    sw    $t1, 0x8($t2)              // UTLB miss, TLBS
    CHECK_TLB_EXC 0x0C, 1, 0x00100008, 36
    li    $t4, 0xC0001000
    lw    $t1, 0x4($t4)              // kseg2 miss: TLBL at the general vector
    CHECK_TLB_EXC 0x08, 0, 0xC0001004, 40
    RDC0  $t1, $4
    RDC0  $t3, $10
    CHECK $t1, 0xA0100004, 44        // BadVPN 0x40001
    CHECK $t3, 0xC0001080, 45
    li    $t4, 0x00103000
    lw    $t1, 0($t4)                // entry 4, V clear: TLBL, general vector
    CHECK_TLB_EXC 0x08, 0, 0x00103000, 46
    sb    $t1, 3($t4)                // ...TLBS
    CHECK_TLB_EXC 0x0C, 0, 0x00103003, 50
    li    $t4, 0x00102000
    sw    $t1, 0x30($t4)             // entry 3, D clear: Mod
    CHECK_TLB_EXC 0x04, 0, 0x00102030, 54
    RDC0  $t3, $10
    CHECK $t3, 0x00102080, 58
    li    $t0, 0x00000080
    mtc0  $t0, $10
    li    $t0, 0xA0000000
    mtc0  $t0, $4
    nop
    lw    $t1, 0x12($t2)             // misaligned and unmapped: AdEL wins
    CHECK_TLB_EXC 0x10, 0, 0x00100012, 60
    sw    $t1, 0x31($t4)             // misaligned, D clear: AdES wins
    CHECK_TLB_EXC 0x14, 0, 0x00102031, 64
    RDC0  $t1, $4
    RDC0  $t3, $10
    CHECK $t1, 0xA0000408, 68        // an address error leaves Context (BadVPN: Mod's)
    CHECK $t3, 0x00000080, 69        // and EntryHi alone

    // ── Fetch misses ──────────────────────────────────────────────────────────────
    SET_RESUME fetch1_back
    li    $t0, 0x00400000            // unmapped kuseg: UTLB miss on the fetch
    jr    $t0
    nop
fetch1_back:
    CHECK_TLB_EXC 0x08, 1, 0x00400000, 70
    CHECK_LOG EXC_EPC, 0x00400000, 74
    li    $t0, 0xA0015FF8            // the last two words of entry 7's page
    sw    $zero, 0($t0)              // nop
    li    $t1, 0x14000001            // bne $zero, $zero, .+8: the slot is the next page
    sw    $t1, 4($t0)
    SET_RESUME fetch2_back
    li    $t0, 0x00300FF8
    jr    $t0
    nop
fetch2_back:
    CHECK_TLB_EXC 0x80000008, 1, 0x00301000, 75  // BD: in the slot
    CHECK_LOG EXC_EPC, 0x00300FFC, 79
    SET_RESUME fetch3_back
    li    $t0, 0x00103000            // entry 4 (V clear): TLBL at the general vector
    jr    $t0
    nop
fetch3_back:
    CHECK_TLB_EXC 0x08, 0, 0x00103000, 81

    // ── User mode from a mapped page ──────────────────────────────────────────────
    COPY_WORDS user_code, 0xA0014000, (user_code_end - user_code) / 4
    li    $t0, 0x00000040            // PID 1 for entry 0
    mtc0  $t0, $10
    li    $t0, 0x00400008            // KUp: RFE drops into user mode
    mtc0  $t0, $12
    li    $t0, 0x00200000
    jr    $t0
    rfe
kernel_return:
    lui   $t8, 0xA000
    lw    $t1, USER_OUT($t8)
    lw    $t2, USER_OUT + 4($t8)
    lw    $t3, USER_OUT + 8($t8)
    lw    $t4, USER_OUT + 12($t8)
    nop
    CHECK $t1, 0x12345678, 85        // a mapped load in user mode
    CHECK $t2, 0x00000010, 86        // kseg2 in user mode: AdEL
    CHECK $t3, 0xC0000000, 87        // ...with BadVAddr the address (no lookup)
    CHECK $t4, 0x0000002C, 88        // TLBP in user mode: CpU (CE 0)
    RDC0  $t0, $12
    CHECK $t0, 0x00400000, 89        // back in kernel mode
    sw    $zero, EXC_COUNT($t8)

    // ── TLBWR and the UTLB refill handler ─────────────────────────────────────────
    li    $t0, 0x00120000
    mtc0  $t0, $10
    li    $t0, 0x00013600            // -> 0x13000, D V
    mtc0  $t0, $2
    nop
    tlbwr
    nop
    tlbp
    nop
    RDC0  $t1, $0
    srl   $t2, $t1, 8                // Random put it at 8-63
    sltiu $at, $t2, 8
    bne   $at, $zero, fail
    addiu $k1, $zero, 90
    sltiu $at, $t1, 64 << 8          // and P is clear
    beq   $at, $zero, fail
    addiu $k1, $zero, 91
    li    $t0, 0xA0013000
    li    $t1, 0x55AA00FF
    sw    $t1, 0($t0)
    li    $t0, 0x00120000
    lw    $t1, 0($t0)
    nop
    CHECK $t1, 0x55AA00FF, 92
    li    $t0, PTE_BASE + (0x00110 << 2) // the PTE of page 0x00110000: -> 0x12000, D V
    li    $t1, 0x00012600
    sw    $t1, 0($t0)
    li    $t0, 0xA0012000
    li    $t1, 0x600DCAFE
    sw    $t1, 0x48($t0)
    li    $t0, PTE_BASE
    mtc0  $t0, $4
    li    $t0, 1
    sw    $t0, REFILL_MODE($t8)
    li    $t0, 0x00110000
    lw    $t1, 0x48($t0)             // UTLB miss, refilled, run again
    nop
    sw    $zero, REFILL_MODE($t8)
    CHECK $t1, 0x600DCAFE, 93
    CHECK_LOG REFILLS, 1, 94
    CHECK_LOG EXC_COUNT, 0, 95       // the refill went straight back

    // ── Two entries for one page: TLB shutdown ────────────────────────────────────
    RDC0  $t0, $12
    CHECK $t0, 0x00400000, 96        // TS still clear
    TLBW  9, 0x00130000, 0x00010700  // 0x00130000 -> 0x10000, G
    TLBW  10, 0x00130000, 0x00011700 // and -> 0x11000, G
    li    $t0, 0x00130000
    lw    $t1, 0x10($t0)
    nop
    CHECK $t1, 0x12345678, 97        // the lower entry
    RDC0  $t0, $12
    CHECK $t0, 0x00600000, 98        // TS set
    mtc0  $zero, $12
    RDC0  $t0, $12
    CHECK $t0, 0x00200000, 99        // and only a reset clears it
    li    $t0, 0x00400000
    mtc0  $t0, $12

    END_TEST

// Copied to 0x14000 and run in user mode at kuseg 0x00200000 (entry 6). The log page is
// kuseg 0x00001000 (entry 5). It ends with a SYSCALL whose handler leaves for
// kernel_return with a kernel SR.
user_code:
    lui   $t0, 0x0010
    lw    $t1, 0x10($t0)             // entry 0, PID 1
    nop
    sw    $t1, USER_OUT($zero)
    lui   $t0, 0xC000
    lw    $t1, 0($t0)                // AdEL, no lookup
    lw    $t5, EXC_CAUSE($zero)
    nop
    sw    $t5, USER_OUT + 4($zero)
    lw    $t5, EXC_BADV($zero)
    nop
    sw    $t5, USER_OUT + 8($zero)
    tlbp                             // CpU
    lw    $t5, EXC_CAUSE($zero)
    nop
    sw    $t5, USER_OUT + 12($zero)
    li    $t5, 0x00400000            // the handler leaves with this SR
    sw    $t5, EXC_NEWSR($zero)
    la    $t5, kernel_return
    sw    $t5, EXC_RESUME($zero)
    syscall
    nop
user_code_end:
