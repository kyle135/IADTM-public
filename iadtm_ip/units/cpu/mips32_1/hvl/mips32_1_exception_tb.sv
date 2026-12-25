// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    mips32_1_exception_tb.sv
// Module:  mips32_1_exception_tb
// Directed end-to-end exception checks (FEAT-001) for the full core running from an
// AHB-Lite instruction ROM at the boot vector (Status.BEV = 1 at reset):
//   FETCH_MISS : clear Status.ERL, then jump to an unmapped useg address -> instruction-
//                fetch TLB miss; the refill vector (BFC0_0200) runs with EPC = BadVAddr =
//                faulting fetch PC.
//   SYSCALL    : SYSCALL at the boot PC -> general vector (BFC0_0380), EPC = SYSCALL PC.
//   SYSCALL_BD : SYSCALL in a branch delay slot -> EPC = branch PC, Cause.BD = 1.
//   INT_MADD   : a HW0 interrupt taken while MADD is in EX (BUG-035). The handler returns
//   INT_MSUB     with ERET, MADD/MSUB runs again, and Hi/Lo must hold one accumulation.
//                The bench raises HW0 only while the instruction is in EX, so the
//                interrupt is taken on it; the first exception disarms it.
//   PREF       : PREF runs as a no-op (BUG-036): no exception, no data-bus access, its
//                hint register is not written, and the next instruction runs.
//   DIVIDE     : DIV/DIVU in the iterative alu_divide: signed and unsigned results, MFLO/
//                MFHI right after a divide, forwarded operands, back-to-back divides, a
//                divide in a delay slot, a wrong-path DIVU that must not run, and 33 hold
//                cycles per divide.
//   INT_DIV    : HW0 raised while DIV is in EX stays pending; the interrupt is taken on
//                the next instruction, not on the divide, and Hi/Lo hold the result.
//   FPU_STALL  : MUL.S $f1,$f1,$f2 (1.0 x 2.0) with a store right behind it (BUG-049):
//                the op stays in EX for its whole latency and writes 2.0 once (a write per
//                held cycle would keep doubling it), MFC1 right after reads 2.0, and the
//                store reaches the data bus once. Then ADD.S $f3,$f1,$f2 gives 4.0
//                (BUG-050: the adder gave 3.0 for 1.0 + 1.0).
//   SWL_SWR    : SWL and SWR of 0xAABBCCDD at offsets 0-3 into words holding 0x11223344
//                (BUG-038): each writes only its bytes (a byte, a halfword, a word, or a
//                halfword and a byte), checked in a byte-lane data memory; 10 bus writes.
//   ERL_RESET  : Status reads BEV | ERL after reset (BUG-043). While ERL is set, kuseg is
//                unmapped: a store and a load at 0x0000_0100 reach physical 0x100, and
//                a jump to 0x1FC0_0040 fetches the ROM, with no TLB exception. ERET then
//                returns to ErrorEPC and clears ERL.
//   DS_NOTTAKEN: SYSCALL in the delay slot of a branch not taken (BUG-055): EPC = the
//                branch, Cause.BD = 1, as when it is taken.
//   LIKELY     : BEQL, BNEL and BLTZALL not taken annul their delay slots (an ADDIU and a
//                SYSCALL do not run), BLEZL taken runs its slot, BLTZALL links anyway.
//   TLBS_NOBUS : with ERL clear, a store to unmapped kuseg takes TLBS and makes no data-bus
//                access (it went out to physical 0).
//   CPU_LWC1   : LWC1 with Status.CU1 clear: Coprocessor Unusable, CE = 1, no bus access.
//   CPU_COP2   : a COP2 instruction: Coprocessor Unusable, CE = 2 (there is no CP2).
//   USER_KADDR : in user mode (TLB entry 0's even page maps page 0 onto the ROM), a load from kseg0:
//                AdEL, BadVAddr = the address, no bus access.
//   USER_CP0   : MFC0 in user mode: Coprocessor Unusable, CE = 0.
//   FETCH_ALIGN: JR to a misaligned address: AdEL, EPC = BadVAddr = that address.
//   CPU_MTC1   : MTC1 with Status.CU1 clear: Coprocessor Unusable, CE = 1, $f1 not written.
//   NO_FPU     : a core built with FPU_ENABLE = 0: with Status.CU1 set, Config1.FP reads 0
//                and MTC1 still raises Coprocessor Unusable, CE = 1.
//   FPU_CU1    : the same program on the default core: Config1.FP reads 1 and MTC1
//                writes $f1 with no exception.
//   FPU_CVT    : CVT.S.W and CVT.W.S (BUG-060) are held in EX for the FPU latency like
//                MUL.S, each with an MFC1 of its result right behind it. In FCSR.RM =
//                nearest (BUG-066): -7 -> -7.0, 3.14159 -> 3, -2.5 -> -2 (tie to even),
//                0x7FFFFFFF -> 0x4F000000 (2^31) with FCSR = Cause.I and Flags.I only
//                (that word is a NaN as a single, which MUL.S's flags, sharing the op
//                field, used to report), and 1.0e10 -> 0x7FFFFFFF with Cause = V and
//                Flags = V | I. Then with RM = +inf, 3.14159 -> 4 and SQRT.S 2.0 ->
//                0x3FB504F4; after CTC1 clears FCSR, SQRT.S 2.0 -> 0x3FB504F3 in RM =
//                nearest, with Cause.I and Flags.I.
//   FPU_UNIMP  : CVT.D.S, which this FPU does not implement (no .D): FPE (ExcCode 15) at
//                its PC, FCSR.Cause = E only, Flags unchanged, $f2 not written, no FPU
//                stall. (ROUND.W.S served here until it was implemented, 2026-12-05.)
//   FPU_TRAP   : SQRT.S of -1.0 with FCSR.Enable.V set: FPE on the SQRT.S after its FPU
//                latency, Cause = V, Flags.V not set, $f2 not written.
//   FPU_CTXSW  : lazy FP context switch (cpu/fpu_integration). Thread A loads $f1 = 3.0,
//                $f2 = 5.0 and FCSR = Flags.V (RM nearest); the kernel clears Status.CU1
//                and thread B's ADD.S traps (CpU, CE = 1). The handler sets CU1, saves
//                A's $f1, $f2 and FCSR to memory (SWC1, CFC1 + SW), loads B's (LWC1,
//                LW + CTC1: 1.0, 2^-24, RM = +inf) and ERETs. The ADD.S runs again on
//                B's state: the tie 1.0 + 2^-24 rounds up to 0x3F800001 only under B's
//                RM, FCSR = B's RM with Cause.I and Flags.I, and A's Flags.V is gone.
//   FPU_OPS    : with FCSR.RM = +inf, ROUND/TRUNC/CEIL/FLOOR.W.S round in their own mode
//                (2.5 -> 2, -2.75 -> -2, 2.5 -> 3, -2.75 -> -3; FLOOR of 3.0e9 saturates
//                with V); MOVT/MOVF.S on FCC1 and FCC0, MOVZ/MOVN.S on zero and on GPRs
//                forwarded from EX and WB move only when their condition holds and leave
//                FCSR alone; MTHC1/MFHC1 with Status.FR = 0 use $f21 for $f20, and with
//                FR = 1 the high lane of $f20; Status reads FR back; FIR = 0x00510000.
//   NO_FPU_FR  : a core built with FPU_ENABLE = 0: Status.FR stays 0 when written.
//   FPU_CMP_NAN: C.cond.S with legacy MIPS NaNs (bit 22 set = signalling). C.UEQ.S of a
//                quiet NaN sets FCC0 with no exception; C.LT.S (signalling) of it gives
//                Cause.V and Flags.V and clears FCC0; C.UEQ.S of a signalling NaN gives V
//                and sets FCC0; with Enable.V it traps (FPE at its PC, Cause = V, Flags
//                and FCC0 unchanged).
//   FPU_SIGN_NAN: ABS.S and NEG.S with legacy MIPS NaNs. Of a quiet NaN (0xFF800001)
//                they change only the sign, with no exception, and clear the Cause.I
//                CTC1 left; NEG.S of a signalling NaN gives the default NaN 0x7FBFFFFF
//                with Cause.V and Flags.V; with Enable.V, ABS.S of it traps (FPE at its
//                PC, Cause = V, FPR[fd] and Flags unchanged).
//   VEC_INT    : vectored interrupts (FEAT-051 step 4). EBase = 0xBFC0_0000, IntCtl.VS = 2
//                (64 bytes a vector), Cause.IV = 1, BEV = 0. Config3 reads VInt, Config2
//                M = 1, IntCtl IPTI = IPPCI = 7 over VS. SW1 set in Cause enters VN 1 at
//                EBase + 0x240; that handler clears IP1 and ERETs, HW0 then rises and
//                enters VN 2 at EBase + 0x280. The single interrupt vector (0x200) and
//                the general vector (0x180) do not run.
//   NMI_SRST   : NMI and soft reset (FEAT-051 step 4). The boot code at 0xBFC0_0000 sorts
//                its entries by Status.NMI and Status.SR. A normal boot sets Config.K0 = 2
//                and PerfCtl0.IE, clears Status (IE = 0) and counts in a loop. NMI rises
//                and stays high: one NMI is taken anyway (Status = BEV | NMI | ERL,
//                ErrorEPC in the loop), the handler clears NMI and ERETs to ErrorEPC, and
//                the loop runs on. A soft reset then enters with Status = BEV | SR | ERL,
//                Config.K0 back to 3 and PerfCtl0.IE clear. No other vector runs.
//   NMI_WAIT   : WAIT with interrupts disabled sleeps until NMI rises; the NMI is taken at
//                the instruction after WAIT (ErrorEPC), and ERET resumes there.
//   SRS        : shadow register sets (FEAT-051 step 4) on a core built with SHADOW_SETS = 4.
//                EBase = 0x9FC0_0000 (kseg0, fetched through the line port from an I-cache
//                that always hits, so one instruction a cycle), BEV = 0, SRSCtl.ESS = 2. SYSCALL enters set 2 with
//                PSS = 0: RDPGPR reads set 0 (and forwards to the next instruction), WRPGPR
//                writes set 0 without being forwarded into set 2 (readers 1 and 2 behind,
//                which the bench sees happen), a WRPGPR and an RDPGPR
//                right behind MTC0 SRSCtl (no EHB) use the new PSS, and ERET returns to set
//                0 with its registers intact. Then a vectored interrupt (VN 0, SRSMap.SSV0
//                = 3) runs in set 3 and reads SRSCtl.CSS = 3. Back in set 0, WRPGPR with
//                PSS = CSS is a move that forwards.
//   SRS_ONE    : the same program on the default core (one set): SRSCtl reads 0, nothing
//                switches, and RDPGPR / WRPGPR are moves within the one set.
//   EIC        : the EIC option (FEAT-051 step 4) on a core built with EIC_ENABLE and four
//                sets, driven by a model controller with three devices: A (RIPL 9, set 1),
//                B (RIPL 20, set 2) and C (RIPL 5, set 3); an acknowledge clears the device
//                presented. VS = 32 bytes, so each level has its own vector at EBase +
//                0x200 + RIPL*32. Main raises A; handler A saves EPC and SRSCtl, sets
//                IPL 9 and clears EXL, and the bench raises B and C. B (20 > 9) nests in A,
//                with PSS 1, and writes A's set through WRPGPR; C (5 <= 9) waits. A restores
//                EPC and SRSCtl and returns; C is then taken in main, reads what A left in
//                set 0 and releases main through WRPGPR.
//   HWR_USER   : RDHWR (FEAT-051 step 5) on a core built with CORE_ID = 5, 16-byte I-cache
//                lines and 32-byte D-cache lines. HWREna = CC only; in user mode (T19's TLB
//                setup) RDHWR CC reads Count and RDHWR CPUNum takes Reserved Instruction.
//   HWR_KERNEL : the same core in kernel mode: CPUNum 5, SYNCI_Step 16, CC (twice, rising),
//                CCRes 1; HWREna keeps only bits 3:0; RDHWR 4 takes Reserved Instruction.
//   HWR_CU0    : user mode with Status.CU0 set and HWREna = 0: RDHWR CPUNum reads 5.
//   LLADDR     : LLAddr (FEAT-051 step 5) reads the physical address of the last LL
//                (bits 31:4), through kseg1 and kseg0; an LL/SC pair succeeds; an ERET
//                between LL and SC clears the link, so that SC fails and writes nothing;
//                MTC0 to LLAddr changes nothing.
//   BE         : a BIG_ENDIAN core (FEAT-051 step 8): every load and store width, LWL/LWR/
//                SWL/SWR at each offset, an unaligned word read and written with a pair,
//                and Config.BE, against big-endian (BE-32) results.
//   BE_STROBES : the same with WRITE_STROBES = 1, the bench writing the lanes HWSTRB names.
//   WATCH      : WatchLo/WatchHi (FEAT-051 step 5): load, store, masked store, ASID and
//                fetch matches each take Watch (ExcCode 23) and make no access; with EXL set
//                a store and a load complete and set Cause.WP and WatchHi's status, writing
//                1 clears one status bit, and the deferred Watch follows when EXL clears.
//   EJTAG      : EJTAG debug mode (FEAT-051 step 9, EJTAG = 1). Debug at reset, Config1.EP,
//                DESAVE; SDBBP enters debug mode (DEPC, Debug.DBp, vector BFC0_0480); in
//                debug mode a misaligned load and a second SDBBP are debug mode exceptions
//                (Debug.DExcCode only); Count stops with CountDM = 0; DERET returns; DERET
//                outside debug mode is RI. Status, EPC and BadVAddr are not touched.
//   SSTEP      : single step: an ALU op, a branch with its delay slot, a load (stopped
//                before its bus read), a SYSCALL (stops at the handler), the handler, ERET.
//   DINT       : the debug interrupt in a loop, a second edge in debug mode (ignored), and
//                one that ends WAIT.
//   NO_EJTAG   : the default build: SDBBP and DERET are RI, Debug reads 0, Config1.EP = 0.
// The handlers copy EPC / BadVAddr / Cause into t1 / t2 / t3 and spin, except the
// interrupt handler, which copies EPC and Cause and returns.
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_exception_env #(parameter int TEST = 0, parameter bit FULL = 1'b0, parameter bit MULTIPLY_PIPE = 1'b0, parameter bit ADDRESS_PIPE = 1'b0) (
    output logic done,
    output int   pass_count,
    output int   fail_count
);
    localparam logic [31:0] ROM_BASE  = 32'h1FC0_0000;
    localparam int          ROM_WORDS = 1024;
    localparam logic [31:0] MACC_PC   = 32'hBFC0_0028;   // rom[10]: MADD (T3) / MSUB (T4) / DIV (T9)

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    logic        i_HSEL, i_HWRITE, i_HREADY;
    logic [1:0]  i_HTRANS;
    logic [2:0]  i_HSIZE;
    logic [3:0]  i_HPROT;
    logic [31:0] i_HADDR, i_HWDATA, i_HRDATA;
    logic        d_HSEL, d_HWRITE;
    logic [1:0]  d_HTRANS;
    logic [2:0]  d_HSIZE;
    logic [3:0]  d_HPROT;
    logic [31:0] d_HADDR, d_HWDATA;
    logic [3:0]  d_HWSTRB;

    logic [31:0] rom [0:ROM_WORDS-1];

    // Data memory: 64 words at physical 0x100 (kseg1 0xA000_0100), byte lanes from HSIZE
    // and HADDR[1:0], as on the board's SDRAM path. Reads return the addressed word.
    localparam logic [31:0] DMEM_BASE = 32'h0000_0100;
    logic [31:0] dmem [0:63];
    logic        ddph = 1'b0, ddwr = 1'b0;
    logic [31:0] ddadr = '0;
    logic [2:0]  ddsz = '0;
    wire  [5:0]  ddidx = 6'((ddadr - DMEM_BASE) >> 2);
    // A read in the ROM (physical 0x1FC0_0000...) returns the ROM word: MIPS16e LWPC (T54)
    // loads constants from code.
    wire         ddrom = (ddadr[31:12] == ROM_BASE[31:12]);
    // A stack RAM of 512 words at physical 0x1000-0x17FF (kseg1 0xA000_1000), for the C
    // program of T58.
    logic [31:0] sram [0:511];
    wire         ddsram = (ddadr[31:11] == 21'h2);
    wire  [31:0] d_HRDATA = !ddph ? 32'h0 : ddrom ? rom[ddadr[11:2]] : ddsram ? sram[ddadr[10:2]] : dmem[ddidx];
    always @(posedge clk) begin
        ddph  <= d_HSEL && d_HTRANS[1];
        ddwr  <= d_HWRITE;
        ddadr <= d_HADDR;
        ddsz  <= d_HSIZE;
        if (ddph && ddwr)
            for (int l = 0; l < 4; l++)
                if ((TEST == 44) ? d_HWSTRB[l] :      // BE_STROBES: the lanes HWSTRB names
                    ((ddsz == 3'd2) || (ddsz == 3'd1 && (l >> 1) == ddadr[1]) ||
                     (ddsz == 3'd0 && l == ddadr[1:0])))
                    if (ddsram) sram[ddadr[10:2]][8*l +: 8] <= d_HWDATA[8*l +: 8];
                    else        dmem[ddidx][8*l +: 8] <= d_HWDATA[8*l +: 8];
    end

    logic        dph = 1'b0;
    logic [31:0] dph_addr = '0;
    assign i_HREADY = 1'b1;
    assign i_HRDATA = dph ? rom[((dph_addr - ROM_BASE) >> 2) % ROM_WORDS] : 32'h0;
    always @(posedge clk) begin
        dph      <= i_HSEL && i_HTRANS[1];
        dph_addr <= i_HADDR;
    end

    // HW0 is raised only while the multiply-accumulate is in EX (T3/T4), until the first
    // exception, so the interrupt is taken on that instruction and not after ERET.
    // T9 keeps HW0 raised from the DIV's first EX cycle until the interrupt is taken.
    logic irq_armed = (TEST == 3) || (TEST == 4) || (TEST == 9);
    always @(posedge clk) if (rst_n && u_dut.exception_req) irq_armed <= 1'b0;
    wire  macc_in_ex = u_dut.ex_valid && (u_dut.ex_pc == MACC_PC);
    logic div_seen = 1'b0;
    always @(posedge clk) if (rst_n && (TEST == 9) && macc_in_ex) div_seen <= 1'b1;
    wire  irq = (irq_armed && (macc_in_ex || div_seen))
              || ((TEST == 32) && (u_dut.u_registers.gpr[16] == 32'h241));   // VEC_INT

    // NMI_SRST / NMI_WAIT (FEAT-051 step 4): levels that rise once and stay high, so each
    // gives one edge. NMI_SRST raises NMI when the loop count s0 reaches 8 and the soft
    // reset once the NMI handler has run (s5 = 1) and s0 reaches 20; NMI_WAIT raises NMI
    // after 20 cycles asleep.
    logic nmi = 1'b0, soft_reset = 1'b0;
    int   sleep_cycles = 0;
    always @(posedge clk) if (rst_n) begin
        if (u_dut.o_sleep) sleep_cycles <= sleep_cycles + 1;
        if (((TEST == 33) && (u_dut.u_registers.gpr[16] >= 32'd8))
            || ((TEST == 34) && (sleep_cycles >= 20))
            || ((TEST == 60) && (u_dut.u_registers.gpr[16] >= 32'd5)))
            nmi <= 1'b1;
        if ((TEST == 33) && (u_dut.u_registers.gpr[21] == 32'd1) && (u_dut.u_registers.gpr[16] >= 32'd20))
            soft_reset <= 1'b1;
    end
    // DINT (T47): one-cycle pulses: when the loop count s0 reaches 5, once 4 cycles into
    // debug mode (ignored there), and after 10 cycles asleep in WAIT.
    logic dint = 1'b0, dint_a = 1'b0, dint_b = 1'b0, dint_c = 1'b0;
    int   dm_cycles = 0;
    always @(posedge clk) if (rst_n && (TEST == 47)) begin
        dint <= 1'b0;
        dm_cycles <= u_dut.cp0_debug_dm ? dm_cycles + 1 : 0;
        if (!dint_a && (u_dut.u_registers.gpr[16] == 32'd5)) begin dint <= 1'b1; dint_a <= 1'b1; end
        if (!dint_b && (dm_cycles == 4))                      begin dint <= 1'b1; dint_b <= 1'b1; end
        if (!dint_c && (sleep_cycles >= 10))                  begin dint <= 1'b1; dint_c <= 1'b1; end
    end

    // SRS (T35): an I-cache that always hits answers the line port from the ROM, so kseg0
    // code runs at one instruction a cycle (the AHB fetch here gives one every two) and a
    // reader can follow a WRPGPR at distance 1.
    logic         iline_hit = 1'b0;
    logic [127:0] iline_data = '0;
    wire  [9:0]   iline_idx = 10'(((u_dut.o_iline_addr & 32'hFFFF_FFF0) - ROM_BASE) >> 2);
    always @(posedge clk) begin
        iline_hit  <= (TEST == 35) && u_dut.o_iline_req;
        iline_data <= {rom[iline_idx + 3], rom[iline_idx + 2], rom[iline_idx + 1], rom[iline_idx]};
    end

    // SRS: a WRPGPR in EX with a reader of its rd right behind it in RD (distance 1, the
    // EX->RD forward) and one entering RD (distance 2, the register file's bypass). The
    // program places both; these say the pipeline really ran them that way.
    int srs_d1 = 0, srs_d2 = 0;
    always @(posedge clk) if (rst_n && u_dut.ex_wrpgpr && !u_dut.ex_stall) begin
        if (u_dut.rd_instruction_valid && (u_dut.rd_a_adr == u_dut.ex_pgpr_rd)) srs_d1 <= srs_d1 + 1;
        if (u_dut.id_instruction_valid && (u_dut.id_a_adr == u_dut.ex_pgpr_rd)) srs_d2 <= srs_d2 + 1;
    end

    // EIC (T37): the model controller. It presents the highest pending device's RIPL on
    // hw_irq and its set on eic_ss; the core's acknowledge clears that device. Main raises
    // A (set 0 s0 = 1); handler A raises B and C (set 1 s0 = 0x55).
    logic [2:0] eic_dev = '0;                       // pending: [0] A, [1] B, [2] C
    logic       eic_a_up = 1'b0, eic_bc_up = 1'b0;
    wire  [5:0] eic_ripl = eic_dev[1] ? 6'd20 : eic_dev[0] ? 6'd9 : eic_dev[2] ? 6'd5 : 6'd0;
    wire  [3:0] eic_set  = eic_dev[1] ? 4'd2  : eic_dev[0] ? 4'd1 : eic_dev[2] ? 4'd3 : 4'd0;
    wire        eic_ack;
    int         eic_acks = 0, eic_c_held = 0;
    always @(posedge clk) if (rst_n && (TEST == 37)) begin
        if (!eic_a_up && (u_dut.u_registers.gpr[16] == 32'd1)) begin
            eic_dev[0] <= 1'b1; eic_a_up <= 1'b1;
        end
        if (!eic_bc_up && (sgpr(1, 16) == 32'h55)) begin
            eic_dev[2:1] <= 2'b11; eic_bc_up <= 1'b1;
        end
        if (eic_ack) begin
            eic_acks <= eic_acks + 1;
            if (eic_dev[1])      eic_dev[1] <= 1'b0;
            else if (eic_dev[0]) eic_dev[0] <= 1'b0;
            else                 eic_dev[2] <= 1'b0;
        end
        // C presented while handler A runs at IPL 9: it must wait
        if ((eic_ripl == 6'd5) && (u_dut.srs_css == 2'd1)) eic_c_held <= eic_c_held + 1;
    end

    // Cycles a divide held EX.
    int div_hold_cycles = 0;
    int fp_hold_cycles  = 0;
    // Not the clock a C.cond, ABS or NEG waits with FP_CMP_STAGE = 1
    always @(posedge clk) if (rst_n && u_dut.cp1_hold && !u_dut.u_coprocessor_1.fp_cls_wait) fp_hold_cycles <= fp_hold_cycles + 1;
    always @(posedge clk) if (rst_n && u_dut.w_div_hold) div_hold_cycles <= div_hold_cycles + 1;

    // Exceptions taken (ERET is not counted) and data-bus transfers started.
    int exc_count  = 0;
    int dbus_count = 0;
    // AHB-Lite: a transfer's address is aligned to its size (FEAT-051 step 8 added this
    // check after a big-endian halfword with HADDR[0] set went unnoticed here)
    int bus_misalign = 0;
    always @(posedge clk)
        if (rst_n && d_HSEL && d_HTRANS[1]
            && (((d_HSIZE == 3'd1) && d_HADDR[0]) || ((d_HSIZE == 3'd2) && (d_HADDR[1:0] != 2'b00))))
            bus_misalign <= bus_misalign + 1;
    int dwr_count  = 0;
    always @(posedge clk) if (rst_n && d_HSEL && d_HTRANS[1] && d_HWRITE) dwr_count <= dwr_count + 1;
    always @(posedge clk) if (rst_n && u_dut.exception_req) exc_count <= exc_count + 1;
    always @(posedge clk) if (rst_n && d_HSEL && d_HTRANS[1]) dbus_count <= dbus_count + 1;
    // Data reads of 0x140-0x14F (T62's data words): an EJTAG load break that compares no
    // value makes none
    int drd14_count = 0;
    always @(posedge clk) if (rst_n && d_HSEL && d_HTRANS[1] && !d_HWRITE && (d_HADDR[31:4] == 28'h000_0014))
        drd14_count <= drd14_count + 1;

    mips32_1 #(.A(32), .D(32), .O(5), .ADDRESS_PIPE(ADDRESS_PIPE), .FPU_ENABLE((TEST != 22) && (TEST != 29)),
               .SHADOW_SETS(((TEST == 35) || (TEST == 37) || FULL) ? 4 : 1), .LINE_PORT(TEST == 35),
               .EIC_ENABLE(TEST == 37),
               .CORE_ID((TEST inside {[38:40]}) ? 5 : 0), .ICACHE_CFG((TEST inside {[38:40]}) ? 9'o030 : 9'o000),
               .DCACHE_CFG((TEST inside {[38:40]}) ? 9'o040 : 9'o000),
               .BIG_ENDIAN(TEST inside {[43:44], 53, 63}), .WRITE_STROBES(TEST == 44),
               .EJTAG(FULL || (TEST inside {[45:47], 57, [59:63]})), .MIPS16(FULL || (TEST inside {[49:51], [53:58], 61})),
               .MULTIPLY_PIPE(MULTIPLY_PIPE), .SMALL_PAGES(FULL), .N(FULL ? 32 : 16),
               .EJTAG_IBRK((TEST == 60) ? 2 : 4), .EJTAG_DBRK((TEST == 63) ? 1 : 2)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA), .i_HRDATA(i_HRDATA),
        .i_HREADY(i_HREADY), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA), .d_HWSTRB(d_HWSTRB),
        .d_HRDATA(d_HRDATA), .d_HREADY(1'b1), .d_HRESP(1'b0), .nmi(nmi), .soft_reset(soft_reset), .dint(dint),
        .eic_ss(eic_set), .eic_local(), .eic_ack(eic_ack),
        .perf_ext(4'h0), .hw_irq((TEST == 37) ? eic_ripl : {5'b0, irq}), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .i_cop2_rdat(32'h0), .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),   // no CP2
        .i_iline_hit(iline_hit), .i_iline_data(iline_data),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    task automatic check(input bit cond, input string name);
        if (cond) begin
            pass_count++;
            $display("[PASS] T%0d %s", TEST, name);
        end else begin
            fail_count++;
            $display("[FAIL] T%0d %s", TEST, name);
        end
    endtask

    function automatic logic [31:0] gpr(input int r);
        return u_dut.u_registers.gpr[r];
    endfunction

    // A register of shadow set s (entry {s, r}; set 0 is gpr()).
    function automatic logic [31:0] sgpr(input int set, input int r);
        return u_dut.u_registers.gpr[32*set + r];
    endfunction

    // Hi and Lo, read from the register file.
    function automatic logic [31:0] hi();
        return u_dut.u_registers.h;
    endfunction

    function automatic logic [31:0] lo();
        return u_dut.u_registers.l;
    endfunction

    task automatic load_handler(input int word_index);
        rom[word_index + 0] = 32'h4009_7000;   // mfc0 t1, EPC
        rom[word_index + 1] = 32'h400A_4000;   // mfc0 t2, BadVAddr
        rom[word_index + 2] = 32'h400B_6800;   // mfc0 t3, Cause
        rom[word_index + 3] = 32'h1000_FFFF;   // b .
        rom[word_index + 4] = 32'h0000_0000;   // nop
    endtask

    initial begin
        done = 0; pass_count = 0; fail_count = 0;
        foreach (rom[i]) rom[i] = 32'h0000_0000;
        foreach (dmem[i]) dmem[i] = 32'h1122_3344;
        case (TEST)
            0: begin
                // ERL is set at reset and leaves kuseg unmapped; clear it (BEV stays set).
                rom[0] = 32'h3C09_0040;        // lui  t1, 0x0040 (BEV)
                rom[1] = 32'h4089_6000;        // mtc0 t1, Status
                // Placed so the fetch PC is mid-line while the jr is in RD: a jump in RD
                // while the PC is held for a line refill is not taken (separate issue).
                rom[3] = 32'h3C08_0040;        // lui t0, 0x0040
                rom[4] = 32'h0100_0008;        // jr  t0
                rom[5] = 32'h0000_0000;        //  nop (delay slot)
                load_handler(128);             // BFC0_0200 refill vector
            end
            1: begin
                rom[0] = 32'h0000_000C;        // syscall
                load_handler(224);             // BFC0_0380 general vector
            end
            2: begin
                rom[0] = 32'h1000_0001;        // b .+8
                rom[1] = 32'h0000_000C;        //  syscall (delay slot)
                load_handler(224);
            end
            3, 4: begin
                rom[0]  = 32'h3C08_0040;       // lui   t0, 0x0040
                rom[1]  = 32'h3508_0401;       // ori   t0, t0, 0x0401 (BEV, IM2, IE)
                rom[2]  = 32'h4088_6000;       // mtc0  t0, Status
                rom[3]  = 32'h2404_0003;       // addiu a0, zero, 3
                rom[4]  = 32'h2405_0004;       // addiu a1, zero, 4
                rom[5]  = 32'h2406_0064;       // addiu a2, zero, 100
                rom[6]  = 32'h2407_0001;       // addiu a3, zero, 1
                rom[7]  = 32'h00C7_0018;       // mult  a2, a3 (Hi:Lo = 0:100)
                rom[10] = (TEST == 3) ? 32'h7085_0000    // madd  a0, a1
                                      : 32'h7085_0004;   // msub  a0, a1
                rom[11] = 32'h1000_FFFF;       // b .
                rom[224] = 32'h4009_7000;      // mfc0  t1, EPC    (BFC0_0380 general vector)
                rom[225] = 32'h400B_6800;      // mfc0  t3, Cause
                rom[226] = 32'h4200_0018;      // eret
            end
            6: begin
                // Hi/Lo moves and conditional moves (BUG-039, BUG-042)
                rom[0]  = 32'h2404_0005;       // addiu a0, zero, 5
                rom[1]  = 32'h2405_0007;       // addiu a1, zero, 7
                rom[2]  = 32'h0080_0011;       // mthi  a0
                rom[3]  = 32'h00A0_0013;       // mtlo  a1
                rom[4]  = 32'h0000_4010;       // mfhi  t0
                rom[5]  = 32'h0000_4812;       // mflo  t1
                rom[6]  = 32'h0080_500A;       // movz  t2, a0, zero   (moves)
                rom[7]  = 32'h0085_580B;       // movn  t3, a0, a1     (moves)
                rom[8]  = 32'h240C_0066;       // addiu t4, zero, 0x66
                rom[9]  = 32'h0085_600A;       // movz  t4, a0, a1     (does not move)
                rom[10] = 32'h240D_0077;       // addiu t5, zero, 0x77
                rom[11] = 32'h0080_680B;       // movn  t5, a0, zero   (does not move)
                rom[12] = 32'h0085_0018;       // mult  a0, a1         (Hi:Lo = 0:35)
                rom[13] = 32'h0000_7012;       // mflo  t6             (right after the mult)
                rom[14] = 32'h0000_7810;       // mfhi  t7
                rom[15] = 32'h1000_FFFF;       // b .
                load_handler(224);
            end
            7: begin
                rom[0] = 32'h0000_000D;        // break
                load_handler(224);             // BFC0_0380 general vector
            end
            8: begin
                rom[0]  = 32'h2404_0064;       // addiu a0, zero, 100
                rom[1]  = 32'h2405_0007;       // addiu a1, zero, 7
                rom[2]  = 32'h0085_001A;       // div   a0, a1         (14 r 2)
                rom[3]  = 32'h0000_4012;       // mflo  t0             (right after the div)
                rom[4]  = 32'h0000_4810;       // mfhi  t1
                rom[5]  = 32'h2406_FF9C;       // addiu a2, zero, -100
                rom[6]  = 32'h00C5_001A;       // div   a2, a1         (-14 r -2)
                rom[7]  = 32'h240C_0055;       // addiu t4, zero, 0x55 (held behind the div)
                rom[8]  = 32'h0000_5012;       // mflo  t2
                rom[9]  = 32'h0000_5810;       // mfhi  t3
                rom[10] = 32'h2407_FFFF;       // addiu a3, zero, -1
                rom[11] = 32'h00E5_001B;       // divu  a3, a1         (0x24924924 r 3)
                rom[12] = 32'h0000_6812;       // mflo  t5
                rom[13] = 32'h0000_7010;       // mfhi  t6
                rom[14] = 32'h2410_0009;       // addiu s0, zero, 9
                rom[15] = 32'h2411_0002;       // addiu s1, zero, 2
                rom[16] = 32'h0211_001A;       // div   s0, s1         (operands forwarded)
                rom[17] = 32'h00F1_001B;       // divu  a3, s1         (back to back: 0x7FFFFFFF r 1)
                rom[18] = 32'h0000_7812;       // mflo  t7
                rom[19] = 32'h0000_9010;       // mfhi  s2
                rom[20] = 32'h1000_0002;       // b     rom[23]
                rom[21] = 32'h0085_001A;       //  div  a0, a1         (delay slot: 14 r 2)
                rom[22] = 32'h00E5_001B;       // divu  a3, a1         (wrong path: must not run)
                rom[23] = 32'h0000_A012;       // mflo  s4
                rom[24] = 32'h1000_FFFF;       // b .
                load_handler(224);
            end
            9: begin
                rom[0]  = 32'h3C08_0040;       // lui   t0, 0x0040
                rom[1]  = 32'h3508_0401;       // ori   t0, t0, 0x0401 (BEV, IM2, IE)
                rom[2]  = 32'h4088_6000;       // mtc0  t0, Status
                rom[3]  = 32'h2404_0064;       // addiu a0, zero, 100
                rom[4]  = 32'h2405_0007;       // addiu a1, zero, 7
                rom[10] = 32'h0085_001A;       // div   a0, a1         (HW0 raised while in EX)
                rom[11] = 32'h0000_6012;       // mflo  t4             (interrupt taken here)
                rom[12] = 32'h0000_6810;       // mfhi  t5
                rom[13] = 32'h1000_FFFF;       // b .
                rom[224] = 32'h4009_7000;      // mfc0  t1, EPC    (BFC0_0380 general vector)
                rom[225] = 32'h400B_6800;      // mfc0  t3, Cause
                rom[226] = 32'h4200_0018;      // eret
            end
            10: begin
                rom[0]  = 32'h3C08_2040;       // lui   t0, 0x2040 (CU1, BEV)
                rom[1]  = 32'h4088_6000;       // mtc0  t0, Status
                rom[2]  = 32'h3C05_A000;       // lui   a1, 0xA000 (kseg1: no TLB)
                rom[3]  = 32'h2404_0055;       // addiu a0, zero, 0x55
                rom[4]  = 32'h3C09_3F80;       // lui   t1, 0x3F80 (1.0f)
                rom[5]  = 32'h4489_0800;       // mtc1  t1, $f1
                rom[6]  = 32'h3C0C_4000;       // lui   t4, 0x4000 (2.0f)
                rom[7]  = 32'h448C_1000;       // mtc1  t4, $f2
                rom[9]  = 32'h4602_0842;       // mul.s $f1, $f1, $f2 (FPU latency stall)
                rom[10] = 32'hACA4_0100;       // sw    a0, 0x100(a1)
                rom[11] = 32'h440A_0800;       // mfc1  t2, $f1
                rom[12] = 32'h24C6_0001;       // addiu a2, a2, 1
                rom[13] = 32'h4602_08C0;       // add.s $f3, $f1, $f2 (2.0 + 2.0)
                rom[14] = 32'h440D_1800;       // mfc1  t5, $f3
                rom[15] = 32'h1000_FFFF;       // b .
                load_handler(224);
            end
            24: begin
                rom[0]  = 32'h3C08_2040;       // lui   t0, 0x2040 (CU1, BEV)
                rom[1]  = 32'h4088_6000;       // mtc0  t0, Status
                rom[2]  = 32'h2409_FFF9;       // addiu t1, zero, -7
                rom[3]  = 32'h4489_0800;       // mtc1  t1, $f1
                rom[5]  = 32'h4680_08A0;       // cvt.s.w $f2, $f1
                rom[6]  = 32'h440A_1000;       // mfc1  t2, $f2 (right behind it)
                rom[7]  = 32'h3C10_4049;       // lui   s0, 0x4049
                rom[8]  = 32'h3610_0FDB;       // ori   s0, s0, 0x0FDB (3.14159f)
                rom[9]  = 32'h4490_1800;       // mtc1  s0, $f3
                rom[11] = 32'h4600_1924;       // cvt.w.s $f4, $f3
                rom[12] = 32'h4411_2000;       // mfc1  s1, $f4
                rom[13] = 32'h3C12_C020;       // lui   s2, 0xC020 (-2.5f)
                rom[14] = 32'h4492_2800;       // mtc1  s2, $f5
                rom[16] = 32'h4600_29A4;       // cvt.w.s $f6, $f5
                rom[17] = 32'h4413_3000;       // mfc1  s3, $f6
                rom[18] = 32'h3C14_7FFF;       // lui   s4, 0x7FFF
                rom[19] = 32'h3694_FFFF;       // ori   s4, s4, 0xFFFF (a NaN as a single)
                rom[20] = 32'h4494_3800;       // mtc1  s4, $f7
                rom[22] = 32'h4680_3A20;       // cvt.s.w $f8, $f7
                rom[23] = 32'h4415_4000;       // mfc1  s5, $f8
                rom[24] = 32'h4456_F800;       // cfc1  s6, FCSR
                rom[25] = 32'h3C17_5015;       // lui   s7, 0x5015
                rom[26] = 32'h36F7_02F9;       // ori   s7, s7, 0x02F9 (1.0e10f)
                rom[27] = 32'h4497_4800;       // mtc1  s7, $f9
                rom[29] = 32'h4600_4AA4;       // cvt.w.s $f10, $f9
                rom[30] = 32'h4418_5000;       // mfc1  t8, $f10
                rom[31] = 32'h4459_F800;       // cfc1  t9, FCSR
                rom[32] = 32'h2404_0002;       // addiu a0, zero, 2 (RM = toward +inf)
                rom[33] = 32'h44C4_F800;       // ctc1  a0, FCSR
                rom[35] = 32'h4600_1B24;       // cvt.w.s $f12, $f3 (3.14159 -> 4)
                rom[36] = 32'h4405_6000;       // mfc1  a1, $f12
                rom[37] = 32'h3C06_4000;       // lui   a2, 0x4000 (2.0f)
                rom[38] = 32'h4486_6800;       // mtc1  a2, $f13
                rom[40] = 32'h4600_6B84;       // sqrt.s $f14, $f13 (RM = +inf)
                rom[41] = 32'h4407_7000;       // mfc1  a3, $f14
                rom[42] = 32'h44C0_F800;       // ctc1  zero, FCSR (RM = nearest, flags clear)
                rom[44] = 32'h4600_6BC4;       // sqrt.s $f15, $f13 (RM = nearest)
                rom[45] = 32'h4402_7800;       // mfc1  v0, $f15
                rom[46] = 32'h4443_F800;       // cfc1  v1, FCSR
                rom[47] = 32'h1000_FFFF;       // b .
                load_handler(224);
            end
            25: begin
                rom[0]  = 32'h3C08_2040;       // lui   t0, 0x2040 (CU1, BEV)
                rom[1]  = 32'h4088_6000;       // mtc0  t0, Status
                rom[2]  = 32'h3C10_3F80;       // lui   s0, 0x3F80 (1.0f)
                rom[3]  = 32'h4490_0800;       // mtc1  s0, $f1
                rom[5]  = 32'h4600_08A1;       // cvt.d.s $f2, $f1 (not implemented)
                rom[6]  = 32'h2405_0077;       // addiu a1, zero, 0x77 (must not run)
                rom[7]  = 32'h1000_FFFF;       // b .
                load_handler(224);
            end
            26: begin
                rom[0]  = 32'h3C08_2040;       // lui   t0, 0x2040 (CU1, BEV)
                rom[1]  = 32'h4088_6000;       // mtc0  t0, Status
                rom[2]  = 32'h3C10_BF80;       // lui   s0, 0xBF80 (-1.0f)
                rom[3]  = 32'h4490_0800;       // mtc1  s0, $f1
                rom[4]  = 32'h2404_0800;       // addiu a0, zero, 0x800 (FCSR.Enable.V)
                rom[5]  = 32'h44C4_F800;       // ctc1  a0, FCSR
                rom[7]  = 32'h4600_0884;       // sqrt.s $f2, $f1 (invalid: traps)
                rom[8]  = 32'h2405_0077;       // addiu a1, zero, 0x77 (must not run)
                rom[9]  = 32'h1000_FFFF;       // b .
                load_handler(224);
            end
            27: begin
                // Thread B's FP context, saved earlier by the kernel at 0x110.
                dmem[4] = 32'h3F80_0000;       // $f1 = 1.0
                dmem[5] = 32'h3380_0000;       // $f2 = 2^-24
                dmem[6] = 32'h0000_0002;       // FCSR: RM = toward +inf
                // Thread A owns the FPU.
                rom[0]  = 32'h3C08_2040;       // lui   t0, 0x2040 (CU1, BEV)
                rom[1]  = 32'h4088_6000;       // mtc0  t0, Status
                rom[3]  = 32'h3C09_4040;       // lui   t1, 0x4040 (3.0f)
                rom[4]  = 32'h4489_0800;       // mtc1  t1, $f1
                rom[5]  = 32'h3C09_40A0;       // lui   t1, 0x40A0 (5.0f)
                rom[6]  = 32'h4489_1000;       // mtc1  t1, $f2
                rom[7]  = 32'h240A_0040;       // addiu t2, zero, 0x40 (Flags.V, RM nearest)
                rom[8]  = 32'h44CA_F800;       // ctc1  t2, FCSR
                // Switch to thread B: the kernel clears CU1 instead of saving the FPU.
                rom[10] = 32'h3C08_0040;       // lui   t0, 0x0040 (BEV, CU1 clear)
                rom[11] = 32'h4088_6000;       // mtc0  t0, Status
                rom[14] = 32'h4602_08C0;       // add.s $f3, $f1, $f2 (CpU, then runs again)
                rom[15] = 32'h440B_1800;       // mfc1  t3, $f3
                rom[16] = 32'h444C_F800;       // cfc1  t4, FCSR
                rom[17] = 32'h2406_0066;       // addiu a2, zero, 0x66
                rom[18] = 32'h1000_FFFF;       // b .
                // CpU handler (BFC0_0380): take the FPU for thread B.
                rom[224] = 32'h4009_7000;      // mfc0  t1, EPC
                rom[225] = 32'h4010_6800;      // mfc0  s0, Cause
                rom[226] = 32'h3C1B_2040;      // lui   k1, 0x2040
                rom[227] = 32'h377B_0002;      // ori   k1, k1, 0x0002 (CU1, BEV, EXL)
                rom[228] = 32'h409B_6000;      // mtc0  k1, Status
                rom[229] = 32'h3C1A_A000;      // lui   k0, 0xA000 (kseg1: no TLB)
                rom[231] = 32'hE741_0100;      // swc1  $f1, 0x100(k0) (save A)
                rom[232] = 32'hE742_0104;      // swc1  $f2, 0x104(k0)
                rom[233] = 32'h445B_F800;      // cfc1  k1, FCSR
                rom[234] = 32'hAF5B_0108;      // sw    k1, 0x108(k0)
                rom[235] = 32'hC741_0110;      // lwc1  $f1, 0x110(k0) (restore B)
                rom[236] = 32'hC742_0114;      // lwc1  $f2, 0x114(k0)
                rom[237] = 32'h8F5B_0118;      // lw    k1, 0x118(k0)
                rom[239] = 32'h44DB_F800;      // ctc1  k1, FCSR
                rom[241] = 32'h4200_0018;      // eret  (to the ADD.S, CU1 still set)
            end
            28: begin
                rom[0]  = 32'h3C08_2040;    // lui   t0, 0x2040 (CU1, BEV; FR = 0)
                rom[1]  = 32'h4088_6000;    // mtc0  t0, Status
                rom[3]  = 32'h3C09_4020;    // lui   t1, 0x4020 (2.5f)
                rom[4]  = 32'h4489_0800;    // mtc1  t1, $f1
                rom[5]  = 32'h3C09_C030;    // lui   t1, 0xC030 (-2.75f)
                rom[6]  = 32'h4489_1000;    // mtc1  t1, $f2
                rom[7]  = 32'h240A_0002;    // addiu t2, zero, 2 (RM = toward +inf)
                rom[8]  = 32'h44CA_F800;    // ctc1  t2, FCSR
                rom[9]  = 32'h4600_08CC;    // round.w.s $f3, $f1 (2.5 -> 2, not FCSR.RM's 3)
                rom[10] = 32'h4600_110D;    // trunc.w.s $f4, $f2 (-2.75 -> -2)
                rom[11] = 32'h4600_094E;    // ceil.w.s  $f5, $f1 (2.5 -> 3)
                rom[12] = 32'h4600_118F;    // floor.w.s $f6, $f2 (-2.75 -> -3)
                rom[13] = 32'h4450_F800;    // cfc1  s0, FCSR
                rom[14] = 32'h3C0B_3F80;    // lui   t3, 0x3F80 (1.0f: not-moved marker)
                rom[15] = 32'h448B_4000;    // mtc1  t3, $f8
                rom[16] = 32'h448B_5800;    // mtc1  t3, $f11
                rom[17] = 32'h448B_6800;    // mtc1  t3, $f13
                rom[18] = 32'h448B_7000;    // mtc1  t3, $f14
                rom[19] = 32'h4601_0932;    // c.eq.s cc1, $f1, $f1 (FCC1 = 1)
                rom[20] = 32'h4605_09D1;    // movt.s $f7, $f1, cc1 (moves)
                rom[21] = 32'h4604_0A11;    // movf.s $f8, $f1, cc1 (does not move)
                rom[22] = 32'h4600_0A51;    // movf.s $f9, $f1, cc0 (FCC0 = 0: moves)
                rom[23] = 32'h4600_1292;    // movz.s $f10, $f2, zero (moves)
                rom[24] = 32'h4600_12D3;    // movn.s $f11, $f2, zero (does not move)
                rom[25] = 32'h240C_0005;    // addiu t4, zero, 5
                rom[26] = 32'h460C_1313;    // movn.s $f12, $f2, t4 (EX-forwarded 5: moves)
                rom[27] = 32'h460C_1352;    // movz.s $f13, $f2, t4 (WB-forwarded 5: does not move)
                rom[28] = 32'h240C_0000;    // addiu t4, zero, 0
                rom[29] = 32'h460C_1393;    // movn.s $f14, $f2, t4 (EX-forwarded 0: does not move)
                rom[30] = 32'h4451_F800;    // cfc1  s1, FCSR (unchanged by the moves)
                rom[31] = 32'h3C0D_4F32;    // lui   t5, 0x4F32
                rom[32] = 32'h35AD_D05E;    // ori   t5, t5, 0xD05E (3.0e9f)
                rom[33] = 32'h448D_7800;    // mtc1  t5, $f15
                rom[34] = 32'h4600_7C0F;    // floor.w.s $f16, $f15 (out of range: 0x7FFFFFFF, V)
                rom[35] = 32'h4452_F800;    // cfc1  s2, FCSR
                rom[36] = 32'h3C0E_1234;    // lui   t6, 0x1234
                rom[37] = 32'h35CE_5678;    // ori   t6, t6, 0x5678
                rom[38] = 32'h44EE_A000;    // mthc1 t6, $f20 (FR = 0: writes $f21)
                rom[39] = 32'h4473_A000;    // mfhc1 s3, $f20 (reads $f21)
                rom[40] = 32'h3C08_2440;    // lui   t0, 0x2440 (CU1, FR, BEV)
                rom[41] = 32'h4088_6000;    // mtc0  t0, Status
                rom[44] = 32'h4014_6000;    // mfc0  s4, Status
                rom[45] = 32'h3C0E_9ABC;    // lui   t6, 0x9ABC
                rom[46] = 32'h35CE_DEF0;    // ori   t6, t6, 0xDEF0
                rom[47] = 32'h44EE_A000;    // mthc1 t6, $f20 (FR = 1: high lane of $f20)
                rom[48] = 32'h4475_A000;    // mfhc1 s5, $f20
                rom[49] = 32'h4416_A800;    // mfc1  s6, $f21 (still the FR = 0 write)
                rom[50] = 32'h4457_0000;    // cfc1  s7, FIR
                rom[51] = 32'h1000_FFFF;    // b .
                load_handler(224);
            end
            30: begin
                rom[0]  = 32'h3C08_2040;       // lui   t0, 0x2040 (CU1, BEV)
                rom[1]  = 32'h4088_6000;       // mtc0  t0, Status
                rom[2]  = 32'h3C10_7FC0;       // lui   s0, 0x7FC0 (a signalling NaN)
                rom[3]  = 32'h4490_0800;       // mtc1  s0, $f1
                rom[4]  = 32'h3C11_7FBF;       // lui   s1, 0x7FBF
                rom[5]  = 32'h3631_FFFF;       // ori   s1, s1, 0xFFFF (a quiet NaN)
                rom[6]  = 32'h4491_1000;       // mtc1  s1, $f2
                rom[7]  = 32'h3C12_3F80;       // lui   s2, 0x3F80 (1.0)
                rom[8]  = 32'h4492_1800;       // mtc1  s2, $f3
                rom[10] = 32'h4603_1033;       // c.ueq.s $f2, $f3 (quiet NaN: true, no V)
                rom[12] = 32'h444C_F800;       // cfc1  t4, FCSR
                rom[13] = 32'h4603_103C;       // c.lt.s  $f2, $f3 (signalling compare: V)
                rom[15] = 32'h444D_F800;       // cfc1  t5, FCSR
                rom[16] = 32'h44C0_F800;       // ctc1  zero, FCSR
                rom[18] = 32'h4603_0833;       // c.ueq.s $f1, $f3 (signalling NaN: true, V)
                rom[20] = 32'h444E_F800;       // cfc1  t6, FCSR
                rom[21] = 32'h2404_0800;       // addiu a0, zero, 0x800 (FCSR.Enable.V)
                rom[22] = 32'h44C4_F800;       // ctc1  a0, FCSR
                rom[24] = 32'h4603_0833;       // c.ueq.s $f1, $f3 (traps)
                rom[25] = 32'h2405_0077;       // addiu a1, zero, 0x77 (must not run)
                rom[26] = 32'h1000_FFFF;       // b .
                load_handler(224);
            end
            31: begin
                rom[0]  = 32'h3C08_2040;       // lui   t0, 0x2040 (CU1, BEV)
                rom[1]  = 32'h4088_6000;       // mtc0  t0, Status
                rom[2]  = 32'h3C10_7FC0;       // lui   s0, 0x7FC0 (a signalling NaN)
                rom[3]  = 32'h4490_0800;       // mtc1  s0, $f1
                rom[4]  = 32'h3C11_FF80;       // lui   s1, 0xFF80
                rom[5]  = 32'h3631_0001;       // ori   s1, s1, 1 (a negative quiet NaN)
                rom[6]  = 32'h4491_1000;       // mtc1  s1, $f2
                rom[7]  = 32'h2404_1000;       // addiu a0, zero, 0x1000 (FCSR.Cause.I)
                rom[8]  = 32'h44C4_F800;       // ctc1  a0, FCSR
                rom[10] = 32'h4600_1105;       // abs.s $f4, $f2 (quiet NaN: sign only)
                rom[11] = 32'h4600_1147;       // neg.s $f5, $f2 (quiet NaN: sign only)
                rom[13] = 32'h444C_F800;       // cfc1  t4, FCSR
                rom[14] = 32'h4600_0987;       // neg.s $f6, $f1 (signalling NaN: V)
                rom[16] = 32'h444D_F800;       // cfc1  t5, FCSR
                rom[17] = 32'h2404_0800;       // addiu a0, zero, 0x800 (FCSR.Enable.V)
                rom[18] = 32'h44C4_F800;       // ctc1  a0, FCSR
                rom[20] = 32'h4600_09C5;       // abs.s $f7, $f1 (traps)
                rom[21] = 32'h2405_0077;       // addiu a1, zero, 0x77 (must not run)
                rom[22] = 32'h1000_FFFF;       // b .
                load_handler(224);
            end
            29: begin
                rom[0]  = 32'h3C08_2440;       // lui   t0, 0x2440 (CU1, FR, BEV)
                rom[1]  = 32'h4088_6000;       // mtc0  t0, Status
                rom[4]  = 32'h4012_6000;       // mfc0  s2, Status
                rom[5]  = 32'h1000_FFFF;       // b .
                load_handler(224);
            end
            11: begin
                rom[0]  = 32'h3C08_AABB;       // lui   t0, 0xAABB
                rom[1]  = 32'h3508_CCDD;       // ori   t0, t0, 0xCCDD
                rom[2]  = 32'h3C05_A000;       // lui   a1, 0xA000
                rom[3]  = 32'h24A5_0100;       // addiu a1, a1, 0x100 (kseg1: no TLB)
                rom[4]  = 32'hA8A8_0000;       // swl   t0,  0(a1)
                rom[5]  = 32'hA8A8_0005;       // swl   t0,  5(a1)
                rom[6]  = 32'hA8A8_000A;       // swl   t0, 10(a1)
                rom[7]  = 32'hA8A8_000F;       // swl   t0, 15(a1)
                rom[8]  = 32'hB8A8_0010;       // swr   t0, 16(a1)
                rom[9]  = 32'hB8A8_0015;       // swr   t0, 21(a1)
                rom[10] = 32'hB8A8_001A;       // swr   t0, 26(a1)
                rom[11] = 32'hB8A8_001F;       // swr   t0, 31(a1)
                rom[12] = 32'h1000_FFFF;       // b .
                load_handler(224);
            end
            13: begin
                rom[0] = 32'h1400_0001;        // bne  zero, zero, .+8 (not taken)
                rom[1] = 32'h0000_000C;        //  syscall (delay slot)
                load_handler(224);
            end
            14: begin
                rom[0]  = 32'h2404_0001;       // addiu a0, zero, 1
                rom[1]  = 32'h5004_0002;       // beql  zero, a0, .+12 (not taken)
                rom[2]  = 32'h240C_0066;       //  addiu t4, zero, 0x66 (annulled)
                rom[3]  = 32'h240D_0077;       // addiu t5, zero, 0x77
                rom[4]  = 32'h5800_0002;       // blezl zero, rom[7]   (taken)
                rom[5]  = 32'h240E_0088;       //  addiu t6, zero, 0x88 (runs)
                rom[6]  = 32'h240F_0099;       // addiu t7, zero, 0x99 (jumped over)
                rom[7]  = 32'h0492_0002;       // bltzall a0, .+12     (not taken; links)
                rom[8]  = 32'h2410_0011;       //  addiu s0, zero, 0x11 (annulled)
                rom[9]  = 32'h2411_0022;       // addiu s1, zero, 0x22
                rom[10] = 32'h5400_0001;       // bnel  zero, zero, .+8 (not taken)
                rom[11] = 32'h0000_000C;       //  syscall (annulled: no exception)
                rom[12] = 32'h1000_FFFF;       // b .
                load_handler(224);
            end
            15: begin
                rom[0] = 32'h3C09_0040;        // lui  t1, 0x0040 (BEV; ERL clear)
                rom[1] = 32'h4089_6000;        // mtc0 t1, Status
                rom[2] = 32'h2404_005A;        // addiu a0, zero, 0x5A
                rom[3] = 32'hAC04_0100;        // sw   a0, 0x100(zero) (kuseg, no TLB entry)
                load_handler(128);             // BFC0_0200 refill vector
            end
            16: begin
                rom[0] = 32'h3C05_A000;        // lui  a1, 0xA000 (kseg1)
                rom[1] = 32'hC4A1_0100;        // lwc1 $f1, 0x100(a1) (Status.CU1 clear)
                load_handler(224);
            end
            17: begin
                rom[0] = 32'h4800_0000;        // mfc2 zero, $0 (COP2)
                load_handler(224);
            end
            18, 19: begin
                // TLB entry 0 (4KEc format, FEAT-051 step 3): VPN2 0, 4 KB pages; the even
                // page (VA 0) -> the ROM page (PFN 0x1FC00, C = 3, V, G); the odd page
                // invalid, with G (an entry is global only when both EntryLo.G are set).
                rom[0]  = 32'h3C08_007F;       // lui   t0, 0x007F
                rom[1]  = 32'h3508_001B;       // ori   t0, t0, 0x001B (PFN 0x1FC00, C = 3, V, G)
                rom[2]  = 32'h4088_1000;       // mtc0  t0, EntryLo0
                rom[3]  = 32'h4080_5000;       // mtc0  zero, EntryHi
                rom[4]  = 32'h4080_0000;       // mtc0  zero, Index
                rom[5]  = 32'h2409_0001;       // addiu t1, zero, 1 (G)
                rom[6]  = 32'h4089_1800;       // mtc0  t1, EntryLo1
                rom[8]  = 32'h4200_0002;       // tlbwi
                rom[10] = 32'h2408_0100;       // addiu t0, zero, 0x100 (user PC: rom[64])
                rom[11] = 32'h4088_7000;       // mtc0  t0, EPC
                rom[12] = 32'h3C08_0040;       // lui   t0, 0x0040
                rom[13] = 32'h3508_0012;       // ori   t0, t0, 0x0012 (BEV, KSU = user, EXL)
                rom[14] = 32'h4088_6000;       // mtc0  t0, Status (ERL clear)
                rom[16] = 32'h4200_0018;       // eret  (to user mode at 0x0000_0100)
                rom[64] = (TEST == 18) ? 32'h3C04_8000    // lui  a0, 0x8000
                                       : 32'h4009_6000;   // mfc0 t1, Status
                rom[65] = 32'h8C85_0000;       // lw    a1, 0(a0) (kseg0 from user mode)
                rom[66] = 32'h1000_FFFF;       // b .
                load_handler(224);
            end
            20: begin
                rom[0] = 32'h3C08_BFC0;        // lui  t0, 0xBFC0
                rom[1] = 32'h3508_0102;        // ori  t0, t0, 0x0102
                rom[2] = 32'h0100_0008;        // jr   t0 (misaligned target)
                rom[3] = 32'h0000_0000;        //  nop
                load_handler(224);
            end
            21: begin
                rom[0] = 32'h3C09_3F80;        // lui  t1, 0x3F80 (1.0f)
                rom[1] = 32'h4489_0800;        // mtc1 t1, $f1 (Status.CU1 clear)
                load_handler(224);
            end
            22, 23: begin
                rom[0] = 32'h3C08_2040;        // lui  t0, 0x2040 (CU1, BEV)
                rom[1] = 32'h4088_6000;        // mtc0 t0, Status
                rom[2] = 32'h0000_0000;        // nop (Status hazard)
                rom[3] = 32'h4011_8001;        // mfc0 s1, Config1
                rom[4] = 32'h3C0C_3F80;        // lui  t4, 0x3F80 (1.0f)
                rom[5] = 32'h448C_0800;        // mtc1 t4, $f1
                rom[6] = 32'h2405_0077;        // addiu a1, zero, 0x77
                rom[7] = 32'h1000_FFFF;        // b .
                rom[8] = 32'h0000_0000;        //  nop
                load_handler(224);
            end
            default: begin
                rom[0] = 32'h2404_1234;        // addiu a0, zero, 0x1234
                rom[1] = 32'h2406_0055;        // addiu a2, zero, 0x55
                rom[2] = 32'hCC86_0100;        // pref  6, 0x100(a0) (unmapped useg address)
                rom[3] = 32'h2405_0077;        // addiu a1, zero, 0x77
                rom[4] = 32'h1000_FFFF;        // b .
                load_handler(224);
            end
            12: begin
                rom[0]  = 32'h4010_6000;       // mfc0  s0, Status     (BEV | ERL from reset)
                rom[1]  = 32'h2404_005A;       // addiu a0, zero, 0x5A
                rom[2]  = 32'hAC04_0100;       // sw    a0, 0x100(zero) (kuseg, unmapped)
                rom[3]  = 32'h8C06_0100;       // lw    a2, 0x100(zero)
                rom[4]  = 32'h3C08_1FC0;       // lui   t0, 0x1FC0
                rom[5]  = 32'h3508_0040;       // ori   t0, t0, 0x0040 (kuseg alias of rom[16])
                rom[6]  = 32'h0100_0008;       // jr    t0
                rom[7]  = 32'h0000_0000;       //  nop (delay slot)
                rom[16] = 32'h3C09_BFC0;       // lui   t1, 0xBFC0     (fetched through kuseg)
                rom[17] = 32'h3529_0080;       // ori   t1, t1, 0x0080 (rom[32] in kseg1)
                rom[18] = 32'h4089_F000;       // mtc0  t1, ErrorEPC
                rom[22] = 32'h4200_0018;       // eret                 (to ErrorEPC)
                rom[32] = 32'h4011_6000;       // mfc0  s1, Status     (ERL clear)
                rom[36] = 32'h2407_0001;       // addiu a3, zero, 1
                rom[37] = 32'h1000_FFFF;       // b .
                load_handler(128);             // BFC0_0200 refill vector: must not run
                load_handler(224);             // BFC0_0380 general vector: must not run
            end
            32: begin
                rom[0]  = 32'h3C08_BFC0;       // lui   t0, 0xBFC0
                rom[1]  = 32'h4088_7801;       // mtc0  t0, EBase       (0xBFC0_0000)
                rom[2]  = 32'h2408_0040;       // addiu t0, zero, 0x40
                rom[3]  = 32'h4088_6001;       // mtc0  t0, IntCtl      (VS = 2: 64 bytes)
                rom[4]  = 32'h4013_8003;       // mfc0  s3, Config3
                rom[5]  = 32'h4014_6001;       // mfc0  s4, IntCtl
                rom[6]  = 32'h4015_8002;       // mfc0  s5, Config2
                rom[7]  = 32'h3C08_0080;       // lui   t0, 0x0080
                rom[8]  = 32'h3508_0200;       // ori   t0, t0, 0x0200
                rom[9]  = 32'h4088_6800;       // mtc0  t0, Cause       (IV, IP1)
                rom[10] = 32'h3408_0601;       // ori   t0, zero, 0x0601
                rom[11] = 32'h4088_6000;       // mtc0  t0, Status      (IM2, IM1, IE; BEV = ERL = 0)
                rom[20] = 32'h1000_FFFF;       // b .
                // EBase + 0x180, general vector: must not run
                rom[96]  = 32'h2412_0180;      // addiu s2, zero, 0x180
                rom[97]  = 32'h1000_FFFF;      // b .
                // EBase + 0x200, the single interrupt vector: must not run
                rom[128] = 32'h2412_0200;      // addiu s2, zero, 0x200
                rom[129] = 32'h1000_FFFF;      // b .
                // EBase + 0x200 + 1 * 64: SW1
                rom[144] = 32'h2410_0241;      // addiu s0, zero, 0x241 (raises HW0)
                rom[145] = 32'h400B_6800;      // mfc0  t3, Cause
                rom[146] = 32'h3C08_0080;      // lui   t0, 0x0080
                rom[147] = 32'h4088_6800;      // mtc0  t0, Cause       (IV only: IP1 cleared)
                rom[148] = 32'h4009_7000;      // mfc0  t1, EPC
                rom[150] = 32'h4200_0018;      // eret
                // EBase + 0x200 + 2 * 64: HW0
                rom[160] = 32'h2411_0282;      // addiu s1, zero, 0x282
                rom[161] = 32'h400A_6800;      // mfc0  t2, Cause
                rom[162] = 32'h400C_7000;      // mfc0  t4, EPC
                rom[163] = 32'h1000_FFFF;      // b .
            end
            33, 34: begin
                // Boot: sort the entry by Status.NMI and Status.SR
                rom[0]  = 32'h4008_6000;       // mfc0  t0, Status
                rom[1]  = 32'h3C09_0008;       // lui   t1, 0x0008       (NMI)
                rom[2]  = 32'h0109_5024;       // and   t2, t0, t1
                rom[3]  = 32'h1540_0024;       // bne   t2, zero, nmi    (word 40)
                rom[5]  = 32'h3C09_0010;       // lui   t1, 0x0010       (SR)
                rom[6]  = 32'h0109_5024;       // and   t2, t0, t1
                rom[7]  = 32'h1540_0034;       // bne   t2, zero, srst   (word 60)
                if (TEST == 33) begin
                    rom[9]  = 32'h26F7_0001;   // addiu s7, s7, 1        (boots)
                    rom[10] = 32'h2408_0002;   // addiu t0, zero, 2
                    rom[11] = 32'h4088_8000;   // mtc0  t0, Config       (K0 = 2)
                    rom[12] = 32'h2408_0010;   // addiu t0, zero, 0x10
                    rom[13] = 32'h4088_C800;   // mtc0  t0, PerfCtl0     (IE)
                    rom[14] = 32'h4080_6000;   // mtc0  zero, Status     (IE = ERL = BEV = 0)
                    rom[15] = 32'h2610_0001;   // loop: addiu s0, s0, 1
                    rom[16] = 32'h1000_FFFE;   // b     loop
                end else begin
                    rom[9]  = 32'h4080_6000;   // mtc0  zero, Status     (IE = 0)
                    rom[11] = 32'h4200_0020;   // wait
                    rom[12] = 32'h2410_0077;   // addiu s0, zero, 0x77
                    rom[13] = 32'h1000_FFFF;   // b .
                end
                // NMI handler
                rom[40] = 32'h4011_6000;       // mfc0  s1, Status
                rom[41] = 32'h4012_F000;       // mfc0  s2, ErrorEPC
                rom[42] = 32'h4013_6800;       // mfc0  s3, Cause
                rom[43] = 32'h26B5_0001;       // addiu s5, s5, 1        (NMIs)
                rom[44] = 32'h2408_0004;       // addiu t0, zero, 4
                rom[45] = 32'h4088_6000;       // mtc0  t0, Status       (ERL only: NMI cleared)
                rom[47] = 32'h4200_0018;       // eret                   (to ErrorEPC)
                // Soft reset handler
                rom[60] = 32'h4014_6000;       // mfc0  s4, Status
                rom[61] = 32'h4016_F000;       // mfc0  s6, ErrorEPC
                rom[62] = 32'h400B_8000;       // mfc0  t3, Config
                rom[63] = 32'h400C_C800;       // mfc0  t4, PerfCtl0
                rom[64] = 32'h240D_005A;       // addiu t5, zero, 0x5A
                rom[65] = 32'h1000_FFFF;       // b .
                // Other vectors: must not run (0x180 and 0x200 from EBase or kseg0, 0x380 with BEV)
                rom[96]  = 32'h240E_0180;      // addiu t6, zero, 0x180
                rom[97]  = 32'h1000_FFFF;      // b .
                rom[128] = 32'h240E_0200;      // addiu t6, zero, 0x200
                rom[129] = 32'h1000_FFFF;      // b .
                rom[224] = 32'h240E_0380;      // addiu t6, zero, 0x380
                rom[225] = 32'h1000_FFFF;      // b .
            end
            35, 36: begin
                // SRS / SRS_ONE (FEAT-051 step 4): boot in set 0, the general vector
                // (EBase + 0x180) in set ESS = 2, interrupt VN 0 (EBase + 0x200) in set 3.
                // EBase = 0x9FC0_0000: the handlers run from kseg0, which T35 fetches through
                // the line port, one instruction a cycle.
                    rom[0] = 32'h3c08_9fc0; // lui $8,0x9fc0
                    rom[1] = 32'h4088_7801; // mtc0 $8,$15,1
                    rom[2] = 32'h4080_6000; // mtc0 $0,$12
                    rom[3] = 32'h2410_0100; // li $16,256
                    rom[4] = 32'h2411_0101; // li $17,257
                    rom[5] = 32'h2408_2000; // li $8,8192
                    rom[6] = 32'h4088_6002; // mtc0 $8,$12,2
                    rom[7] = 32'h0000_000c; // syscall
                    rom[8] = 32'h0220_9821; // move $19,$17
                    rom[9] = 32'h2614_0000; // addiu $20,$16,0
                    rom[10] = 32'h2408_0020; // li $8,32
                    rom[11] = 32'h4088_6001; // mtc0 $8,$12,1
                    rom[12] = 32'h2408_0003; // li $8,3
                    rom[13] = 32'h4088_6003; // mtc0 $8,$12,3
                    rom[14] = 32'h2408_0101; // li $8,257
                    rom[15] = 32'h4088_6000; // mtc0 $8,$12
                    rom[16] = 32'h3c08_0080; // lui $8,0x80
                    rom[17] = 32'h3508_0100; // ori $8,$8,0x100
                    rom[18] = 32'h4088_6800; // mtc0 $8,$13
                    rom[22] = 32'h4015_6002; // mfc0 $21,$12,2
                    rom[23] = 32'h41d4_b800; // wrpgpr $23,$20
                    rom[24] = 32'h02e0_c021; // move $24,$23
                    rom[25] = 32'h2416_0001; // li $22,1
                    rom[26] = 32'h1000_ffff; // b 68 <done>
                    rom[96] = 32'h4150_4800; // rdpgpr $9,$16
                    rom[97] = 32'h252a_0001; // addiu $10,$9,1
                    rom[98] = 32'h2410_0222; // li $16,546
                    rom[100] = 32'h41d0_8800; // wrpgpr $17,$16
                    rom[101] = 32'h0220_5821; // move $11,$17
                    rom[102] = 32'h4151_6000; // rdpgpr $12,$17
                    rom[104] = 32'h41d0_a000; // wrpgpr $20,$16
                    rom[106] = 32'h0280_c821; // move $25,$20
                    rom[107] = 32'h2408_2040; // li $8,8256
                    rom[108] = 32'h4088_6002; // mtc0 $8,$12,2
                    rom[109] = 32'h41ca_9000; // wrpgpr $18,$10
                    rom[110] = 32'h4152_6800; // rdpgpr $13,$18
                    rom[111] = 32'h2408_2000; // li $8,8192
                    rom[112] = 32'h4088_6002; // mtc0 $8,$12,2
                    rom[113] = 32'h4150_7000; // rdpgpr $14,$16
                    rom[114] = 32'h400f_7000; // mfc0 $15,$14
                    rom[115] = 32'h25ef_0004; // addiu $15,$15,4
                    rom[116] = 32'h408f_7000; // mtc0 $15,$14
                    rom[118] = 32'h4200_0018; // eret
                    rom[128] = 32'h4153_4800; // rdpgpr $9,$19
                    rom[129] = 32'h400a_6002; // mfc0 $10,$12,2
                    rom[130] = 32'h3c08_0080; // lui $8,0x80
                    rom[131] = 32'h4088_6800; // mtc0 $8,$13
                    rom[133] = 32'h4200_0018; // eret
            end
            38: begin
                // HWR_USER (FEAT-051 step 5): HWREna = 4 (CC), then T19's TLB entry and ERET to
                // user mode at 0x100 (rom[64]); the handler at 0xBFC0_0380 (BEV) copies EPC/Cause.
                    rom[0] = 32'h2408_0004; // li t0,4
                    rom[1] = 32'h4088_3800; // mtc0 t0,c0_hwrena
                    rom[2] = 32'h3c08_007f; // lui t0,0x7f
                    rom[3] = 32'h3508_001b; // ori t0,t0,0x1b
                    rom[4] = 32'h4088_1000; // mtc0 t0,c0_entrylo0
                    rom[5] = 32'h4080_5000; // mtc0 zero,c0_entryhi
                    rom[6] = 32'h4080_0000; // mtc0 zero,c0_index
                    rom[7] = 32'h2409_0001; // li t1,1
                    rom[8] = 32'h4089_1800; // mtc0 t1,c0_entrylo1
                    rom[10] = 32'h4200_0002; // tlbwi
                    rom[12] = 32'h2408_0100; // li t0,256
                    rom[13] = 32'h4088_7000; // mtc0 t0,c0_epc
                    rom[14] = 32'h3c08_0040; // lui t0,0x40
                    rom[15] = 32'h3508_0012; // ori t0,t0,0x12
                    rom[16] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[18] = 32'h4200_0018; // eret
                    rom[64] = 32'h7c04_103b; // rdhwr a0,hwr_cc
                    rom[65] = 32'h7c05_003b; // rdhwr a1,hwr_cpunum
                    rom[66] = 32'h2406_0077; // li a2,119
                    rom[67] = 32'h1000_ffff; // b 0x10c
                load_handler(224);
            end
            39: begin
                // HWR_KERNEL (FEAT-051 step 5): kernel mode from reset (ERL, BEV).
                    rom[0] = 32'h7c10_003b; // rdhwr s0,hwr_cpunum
                    rom[1] = 32'h7c11_083b; // rdhwr s1,hwr_synci_step
                    rom[2] = 32'h7c12_103b; // rdhwr s2,hwr_cc
                    rom[3] = 32'h7c14_103b; // rdhwr s4,hwr_cc
                    rom[4] = 32'h7c13_183b; // rdhwr s3,hwr_ccres
                    rom[5] = 32'h2408_ffff; // li t0,-1
                    rom[6] = 32'h4088_3800; // mtc0 t0,c0_hwrena
                    rom[7] = 32'h0000_00c0; // ehb
                    rom[8] = 32'h4015_3800; // mfc0 s5,c0_hwrena
                    rom[9] = 32'h7c0c_203b; // rdhwr t4,$4
                    rom[10] = 32'h1000_ffff; // b 0x28
                load_handler(224);
            end
            40: begin
                // HWR_CU0 (FEAT-051 step 5): HWREna = 0, user mode with Status.CU0 set.
                    rom[0] = 32'h2408_0000; // li t0,0
                    rom[1] = 32'h4088_3800; // mtc0 t0,c0_hwrena
                    rom[2] = 32'h3c08_007f; // lui t0,0x7f
                    rom[3] = 32'h3508_001b; // ori t0,t0,0x1b
                    rom[4] = 32'h4088_1000; // mtc0 t0,c0_entrylo0
                    rom[5] = 32'h4080_5000; // mtc0 zero,c0_entryhi
                    rom[6] = 32'h4080_0000; // mtc0 zero,c0_index
                    rom[7] = 32'h2409_0001; // li t1,1
                    rom[8] = 32'h4089_1800; // mtc0 t1,c0_entrylo1
                    rom[10] = 32'h4200_0002; // tlbwi
                    rom[12] = 32'h2408_0100; // li t0,256
                    rom[13] = 32'h4088_7000; // mtc0 t0,c0_epc
                    rom[14] = 32'h3c08_1040; // lui t0,0x1040
                    rom[15] = 32'h3508_0012; // ori t0,t0,0x12
                    rom[16] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[18] = 32'h4200_0018; // eret
                    rom[64] = 32'h7c04_103b; // rdhwr a0,hwr_cc
                    rom[65] = 32'h7c05_003b; // rdhwr a1,hwr_cpunum
                    rom[66] = 32'h2406_0077; // li a2,119
                    rom[67] = 32'h1000_ffff; // b 0x10c
                load_handler(224);
            end
            45: begin
                // EJTAG (FEAT-051 step 9): SDBBP, debug mode exceptions, CountDM, DERET.
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c04_a000; // lui a0,0xa000
                    rom[4] = 32'h3484_0100; // ori a0,a0,0x100
                    rom[5] = 32'h2485_0080; // addiu a1,a0,128
                    rom[6] = 32'h0000_b825; // move s7,zero
                    rom[7] = 32'h4010_b800; // mfc0 s0,c0_debug
                    rom[8] = 32'h4011_8001; // mfc0 s1,c0_config1
                    rom[9] = 32'h2408_1234; // li t0,4660
                    rom[10] = 32'h4088_f800; // mtc0 t0,c0_desave
                    rom[11] = 32'h0000_00c0; // ehb
                    rom[12] = 32'h4012_f800; // mfc0 s2,c0_desave
                    rom[13] = 32'h7000_017f; // sdbbp 0x5
                    rom[14] = 32'h2413_0001; // li s3,1
                    rom[15] = 32'h4200_001f; // deret
                    rom[16] = 32'h2414_0001; // li s4,1
                    rom[17] = 32'h4003_4000; // mfc0 v1,c0_badvaddr
                    rom[18] = 32'h2402_0001; // li v0,1
                    rom[19] = 32'h1000_ffff; // b 4c <main+0x4c>
                    rom[224] = 32'h400b_6800; // mfc0 t3,c0_cause
                    rom[225] = 32'h4009_7000; // mfc0 t1,c0_epc
                    rom[226] = 32'h2529_0004; // addiu t1,t1,4
                    rom[227] = 32'h4089_7000; // mtc0 t1,c0_epc
                    rom[228] = 32'h0000_00c0; // ehb
                    rom[229] = 32'h4200_0018; // eret
                    rom[288] = 32'h16e0_000b; // bnez s7,4b0 <dme>
                    rom[290] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[291] = 32'hacba_0000; // sw k0,0(a1)
                    rom[292] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[293] = 32'hacba_0004; // sw k0,4(a1)
                    rom[294] = 32'h24a5_0008; // addiu a1,a1,8
                    rom[295] = 32'h4015_6000; // mfc0 s5,c0_status
                    rom[296] = 32'h4016_7000; // mfc0 s6,c0_epc
                    rom[297] = 32'h2417_0001; // li s7,1
                    rom[298] = 32'h8c8c_0001; // lw t4,1(a0)
                    rom[300] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[301] = 32'hacba_0000; // sw k0,0(a1)
                    rom[302] = 32'h24a5_0004; // addiu a1,a1,4
                    rom[303] = 32'h26f7_0001; // addiu s7,s7,1
                    rom[304] = 32'h240d_0002; // li t5,2
                    rom[305] = 32'h16ed_0002; // bne s7,t5,4d0 <out>
                    rom[307] = 32'h7000_007f; // sdbbp 0x1
                    rom[308] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[309] = 32'h3c0e_fdff; // lui t6,0xfdff
                    rom[310] = 32'h35ce_ffff; // ori t6,t6,0xffff
                    rom[311] = 32'h034e_d024; // and k0,k0,t6
                    rom[312] = 32'h409a_b800; // mtc0 k0,c0_debug
                    rom[313] = 32'h0000_00c0; // ehb
                    rom[314] = 32'h400f_4800; // mfc0 t7,c0_count
                    rom[318] = 32'h4018_4800; // mfc0 t8,c0_count
                    rom[319] = 32'h3c0e_0200; // lui t6,0x200
                    rom[320] = 32'h034e_d025; // or k0,k0,t6
                    rom[321] = 32'h409a_b800; // mtc0 k0,c0_debug
                    rom[322] = 32'h0000_00c0; // ehb
                    rom[323] = 32'h4019_4800; // mfc0 t9,c0_count
                    rom[327] = 32'h401c_4800; // mfc0 gp,c0_count
                    rom[328] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[329] = 32'h275a_0004; // addiu k0,k0,4
                    rom[330] = 32'h409a_c000; // mtc0 k0,c0_depc
                    rom[331] = 32'h0000_00c0; // ehb
                    rom[332] = 32'h4200_001f; // deret
            end
            46: begin
                // SSTEP (FEAT-051 step 9): the debug handler records Debug and DEPC, turns
                // on single step at the SDBBP and turns it off at the tenth entry.
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c04_a000; // lui a0,0xa000
                    rom[4] = 32'h3484_0100; // ori a0,a0,0x100
                    rom[5] = 32'h2485_0080; // addiu a1,a0,128
                    rom[6] = 32'h7000_003f; // sdbbp
                    rom[7] = 32'h2610_0001; // addiu s0,s0,1
                    rom[8] = 32'h1000_0002; // b 2c <tgt>
                    rom[9] = 32'h2631_0001; // addiu s1,s1,1
                    rom[10] = 32'h2652_0001; // addiu s2,s2,1
                    rom[11] = 32'h8c93_0004; // lw s3,4(a0)
                    rom[12] = 32'h0000_000c; // syscall
                    rom[13] = 32'h2694_0001; // addiu s4,s4,1
                    rom[14] = 32'h2402_0001; // li v0,1
                    rom[15] = 32'h1000_ffff; // b 3c <tgt+0x10>
                    rom[224] = 32'h4009_7000; // mfc0 t1,c0_epc
                    rom[225] = 32'h2529_0004; // addiu t1,t1,4
                    rom[226] = 32'h4089_7000; // mtc0 t1,c0_epc
                    rom[227] = 32'h0000_00c0; // ehb
                    rom[228] = 32'h4200_0018; // eret
                    rom[288] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[289] = 32'hacba_0000; // sw k0,0(a1)
                    rom[290] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[291] = 32'hacba_0004; // sw k0,4(a1)
                    rom[292] = 32'h24a5_0008; // addiu a1,a1,8
                    rom[293] = 32'h277b_0001; // addiu k1,k1,1
                    rom[294] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[295] = 32'h3359_0002; // andi t9,k0,0x2
                    rom[296] = 32'h1320_0006; // beqz t9,4bc <dbg+0x3c>
                    rom[298] = 32'h4019_c000; // mfc0 t9,c0_depc
                    rom[299] = 32'h2739_0004; // addiu t9,t9,4
                    rom[300] = 32'h4099_c000; // mtc0 t9,c0_depc
                    rom[301] = 32'h375a_0100; // ori k0,k0,0x100
                    rom[302] = 32'h409a_b800; // mtc0 k0,c0_debug
                    rom[303] = 32'h2419_000a; // li t9,10
                    rom[304] = 32'h1779_0005; // bne k1,t9,4d8 <dbg+0x58>
                    rom[306] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[307] = 32'h2419_feff; // li t9,-257
                    rom[308] = 32'h0359_d024; // and k0,k0,t9
                    rom[309] = 32'h409a_b800; // mtc0 k0,c0_debug
                    rom[310] = 32'h0000_00c0; // ehb
                    rom[311] = 32'h4200_001f; // deret
            end
            47: begin
                // DINT (FEAT-051 step 9): the handler records Debug and DEPC, then stays in
                // debug mode for a short loop before DERET.
                    rom[0] = 32'h3c04_a000; // lui a0,0xa000
                    rom[1] = 32'h3484_0100; // ori a0,a0,0x100
                    rom[2] = 32'h2485_0080; // addiu a1,a0,128
                    rom[3] = 32'h2610_0001; // addiu s0,s0,1
                    rom[4] = 32'h2a08_0028; // slti t0,s0,40
                    rom[5] = 32'h1500_fffd; // bnez t0,c <loop>
                    rom[7] = 32'h2411_0001; // li s1,1
                    rom[8] = 32'h4200_0020; // wait
                    rom[9] = 32'h2412_0001; // li s2,1
                    rom[10] = 32'h2402_0001; // li v0,1
                    rom[11] = 32'h1000_ffff; // b 2c <loop+0x20>
                    rom[288] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[289] = 32'hacba_0000; // sw k0,0(a1)
                    rom[290] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[291] = 32'hacba_0004; // sw k0,4(a1)
                    rom[292] = 32'h24a5_0008; // addiu a1,a1,8
                    rom[293] = 32'h2419_0014; // li t9,20
                    rom[294] = 32'h2739_ffff; // addiu t9,t9,-1
                    rom[295] = 32'h1720_fffe; // bnez t9,498 <dbg+0x18>
                    rom[297] = 32'h4200_001f; // deret
            end
            48: begin
                // NO_EJTAG (FEAT-051 step 9): EJTAG = 0. The general handler records Cause.
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c04_a000; // lui a0,0xa000
                    rom[4] = 32'h3484_0100; // ori a0,a0,0x100
                    rom[5] = 32'h2485_0080; // addiu a1,a0,128
                    rom[6] = 32'h7000_003f; // sdbbp
                    rom[7] = 32'h4200_001f; // deret
                    rom[8] = 32'h4010_b800; // mfc0 s0,c0_debug
                    rom[9] = 32'h4011_8001; // mfc0 s1,c0_config1
                    rom[10] = 32'h2402_0001; // li v0,1
                    rom[11] = 32'h1000_ffff; // b 2c <main+0x2c>
                    rom[224] = 32'h400b_6800; // mfc0 t3,c0_cause
                    rom[225] = 32'hacab_0000; // sw t3,0(a1)
                    rom[226] = 32'h24a5_0004; // addiu a1,a1,4
                    rom[227] = 32'h4009_7000; // mfc0 t1,c0_epc
                    rom[228] = 32'h2529_0004; // addiu t1,t1,4
                    rom[229] = 32'h4089_7000; // mtc0 t1,c0_epc
                    rom[230] = 32'h0000_00c0; // ehb
                    rom[231] = 32'h4200_0018; // eret
            end
            43, 44: begin
                // BIG_ENDIAN (FEAT-051 step 8): a BIG_ENDIAN core (BE_STROBES: with
                // WRITE_STROBES, the bench taking write lanes from HWSTRB). Every load and
                // store width, and LWL/LWR/SWL/SWR at each offset, against big-endian
                // (BE-32) results: the byte at address A of a word is its lane 3 - A[1:0].
                dmem[1] = 32'h8899_AABB;
                    rom[0] = 32'h3c04_a000; // lui	a0,0xa000
                    rom[1] = 32'h3484_0100; // ori	a0,a0,0x100
                    rom[2] = 32'h9090_0000; // lbu	s0,0(a0)
                    rom[3] = 32'h9091_0003; // lbu	s1,3(a0)
                    rom[4] = 32'h8092_0004; // lb	s2,4(a0)
                    rom[5] = 32'h8493_0006; // lh	s3,6(a0)
                    rom[6] = 32'h9494_0004; // lhu	s4,4(a0)
                    rom[7] = 32'h8c95_0004; // lw	s5,4(a0)
                    rom[8] = 32'h2408_0055; // li	t0,85
                    rom[9] = 32'ha088_0008; // sb	t0,8(a0)
                    rom[10] = 32'h2408_6677; // li	t0,26231
                    rom[11] = 32'ha488_000e; // sh	t0,14(a0)
                    rom[12] = 32'h8896_0005; // lwl	s6,5(a0)
                    rom[13] = 32'h9896_0008; // lwr	s6,8(a0)
                    rom[14] = 32'h3c09_cafe; // lui	t1,0xcafe
                    rom[15] = 32'h3529_babe; // ori	t1,t1,0xbabe
                    rom[16] = 32'ha889_0011; // swl	t1,17(a0)
                    rom[17] = 32'hb889_0014; // swr	t1,20(a0)
                    rom[18] = 32'h3c0a_0102; // lui	t2,0x102
                    rom[19] = 32'h354a_0304; // ori	t2,t2,0x304
                    rom[20] = 32'h0140_5821; // move	t3,t2
                    rom[21] = 32'h888b_0004; // lwl	t3,4(a0)
                    rom[22] = 32'hac8b_0040; // sw	t3,64(a0)
                    rom[23] = 32'h0140_5821; // move	t3,t2
                    rom[24] = 32'h888b_0005; // lwl	t3,5(a0)
                    rom[25] = 32'hac8b_0044; // sw	t3,68(a0)
                    rom[26] = 32'h0140_5821; // move	t3,t2
                    rom[27] = 32'h888b_0006; // lwl	t3,6(a0)
                    rom[28] = 32'hac8b_0048; // sw	t3,72(a0)
                    rom[29] = 32'h0140_5821; // move	t3,t2
                    rom[30] = 32'h888b_0007; // lwl	t3,7(a0)
                    rom[31] = 32'hac8b_004c; // sw	t3,76(a0)
                    rom[32] = 32'h0140_5821; // move	t3,t2
                    rom[33] = 32'h988b_0004; // lwr	t3,4(a0)
                    rom[34] = 32'hac8b_0050; // sw	t3,80(a0)
                    rom[35] = 32'h0140_5821; // move	t3,t2
                    rom[36] = 32'h988b_0005; // lwr	t3,5(a0)
                    rom[37] = 32'hac8b_0054; // sw	t3,84(a0)
                    rom[38] = 32'h0140_5821; // move	t3,t2
                    rom[39] = 32'h988b_0006; // lwr	t3,6(a0)
                    rom[40] = 32'hac8b_0058; // sw	t3,88(a0)
                    rom[41] = 32'h0140_5821; // move	t3,t2
                    rom[42] = 32'h988b_0007; // lwr	t3,7(a0)
                    rom[43] = 32'hac8b_005c; // sw	t3,92(a0)
                    rom[44] = 32'ha889_0020; // swl	t1,32(a0)
                    rom[45] = 32'ha889_0025; // swl	t1,37(a0)
                    rom[46] = 32'ha889_002a; // swl	t1,42(a0)
                    rom[47] = 32'ha889_002f; // swl	t1,47(a0)
                    rom[48] = 32'hb889_0030; // swr	t1,48(a0)
                    rom[49] = 32'hb889_0035; // swr	t1,53(a0)
                    rom[50] = 32'hb889_003a; // swr	t1,58(a0)
                    rom[51] = 32'hb889_003f; // swr	t1,63(a0)
                    rom[52] = 32'h4017_8000; // mfc0	s7,c0_config
                    rom[53] = 32'h2402_0001; // li	v0,1
                    rom[54] = 32'h1000_ffff; // b	0xd8
                    rom[55] = 32'h0000_0000; // nop
                load_handler(224);
            end
            42: begin
                // WATCH (FEAT-051 step 5): kernel mode, BEV. Load, store, masked, ASID and
                // fetch matches, then a load and store with EXL set (deferred: Cause.WP).
                // The general vector (rom[224]) logs Cause, WatchHi and EPC to dmem[32...],
                // disarms WatchLo, clears WatchHi and Cause.WP, and steps EPC past the
                // watched instruction.
                    rom[0] = 32'h3c08_0040; // lui	t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0	t0,c0_status
                    rom[2] = 32'h3c04_a000; // lui	a0,0xa000
                    rom[3] = 32'h3c19_a000; // lui	t9,0xa000
                    rom[4] = 32'h3739_0180; // ori	t9,t9,0x180
                    rom[5] = 32'h240a_0077; // li	t2,119
                    rom[6] = 32'h3c0b_4000; // lui	t3,0x4000
                    rom[7] = 32'h408b_9800; // mtc0	t3,c0_watchhi
                    rom[8] = 32'h3489_010a; // ori	t1,a0,0x10a
                    rom[9] = 32'h4089_9000; // mtc0	t1,c0_watchlo
                    rom[10] = 32'h0000_00c0; // ehb
                    rom[11] = 32'h8c90_010c; // lw	s0,268(a0)
                    rom[12] = 32'h408b_9800; // mtc0	t3,c0_watchhi
                    rom[13] = 32'h3489_0111; // ori	t1,a0,0x111
                    rom[14] = 32'h4089_9000; // mtc0	t1,c0_watchlo
                    rom[15] = 32'h0000_00c0; // ehb
                    rom[16] = 32'h8c91_0110; // lw	s1,272(a0)
                    rom[17] = 32'hac8a_0114; // sw	t2,276(a0)
                    rom[18] = 32'h3569_0018; // ori	t1,t3,0x18
                    rom[19] = 32'h4089_9800; // mtc0	t1,c0_watchhi
                    rom[20] = 32'h3489_0103; // ori	t1,a0,0x103
                    rom[21] = 32'h4089_9000; // mtc0	t1,c0_watchlo
                    rom[22] = 32'h0000_00c0; // ehb
                    rom[23] = 32'hac8a_0120; // sw	t2,288(a0)
                    rom[24] = 32'hac8a_0118; // sw	t2,280(a0)
                    rom[25] = 32'h3c09_0005; // lui	t1,0x5
                    rom[26] = 32'h4089_9800; // mtc0	t1,c0_watchhi
                    rom[27] = 32'h3489_0102; // ori	t1,a0,0x102
                    rom[28] = 32'h4089_9000; // mtc0	t1,c0_watchlo
                    rom[29] = 32'h0000_00c0; // ehb
                    rom[30] = 32'h8c92_0100; // lw	s2,256(a0)
                    rom[31] = 32'h2409_0005; // li	t1,5
                    rom[32] = 32'h4089_5000; // mtc0	t1,c0_entryhi
                    rom[33] = 32'h0000_00c0; // ehb
                    rom[34] = 32'h8c93_0100; // lw	s3,256(a0)
                    rom[35] = 32'h4080_5000; // mtc0	zero,c0_entryhi
                    rom[36] = 32'h408b_9800; // mtc0	t3,c0_watchhi
                    rom[37] = 32'h3c09_bfc0; // lui	t1,0xbfc0
                    rom[38] = 32'h3529_00ac; // ori	t1,t1,0xac
                    rom[39] = 32'h4089_9000; // mtc0	t1,c0_watchlo
                    rom[40] = 32'h0000_00c0; // ehb
                    rom[41] = 32'h0000_0000; // nop
                    rom[42] = 32'h2414_0044; // li	s4,68
                    rom[43] = 32'h408b_9800; // mtc0	t3,c0_watchhi
                    rom[44] = 32'h3489_0127; // ori	t1,a0,0x127
                    rom[45] = 32'h4089_9000; // mtc0	t1,c0_watchlo
                    rom[46] = 32'h3508_0002; // ori	t0,t0,0x2
                    rom[47] = 32'h4088_6000; // mtc0	t0,c0_status
                    rom[48] = 32'h0000_00c0; // ehb
                    rom[49] = 32'hac8a_0124; // sw	t2,292(a0)
                    rom[50] = 32'h8c8c_0124; // lw	t4,292(a0)
                    rom[51] = 32'h4015_6800; // mfc0	s5,c0_cause
                    rom[52] = 32'h3569_0001; // ori	t1,t3,0x1
                    rom[53] = 32'h4089_9800; // mtc0	t1,c0_watchhi
                    rom[54] = 32'h0000_00c0; // ehb
                    rom[55] = 32'h4016_9800; // mfc0	s6,c0_watchhi
                    rom[56] = 32'h4017_8001; // mfc0	s7,c0_config1
                    rom[57] = 32'h3908_0002; // xori	t0,t0,0x2
                    rom[58] = 32'h4088_6000; // mtc0	t0,c0_status
                    rom[59] = 32'h240d_0055; // li	t5,85
                    rom[60] = 32'h4003_6800; // mfc0	v1,c0_cause
                    rom[61] = 32'h2402_0001; // li	v0,1
                    rom[62] = 32'h1000_ffff; // b	f8 <dx+0xc>
                    rom[63] = 32'h0000_0000; // nop
                    rom[224] = 32'h401a_6800; // mfc0	k0,c0_cause
                    rom[225] = 32'haf3a_0000; // sw	k0,0(t9)
                    rom[226] = 32'h401a_9800; // mfc0	k0,c0_watchhi
                    rom[227] = 32'haf3a_0004; // sw	k0,4(t9)
                    rom[228] = 32'h401a_7000; // mfc0	k0,c0_epc
                    rom[229] = 32'haf3a_0008; // sw	k0,8(t9)
                    rom[230] = 32'h2739_000c; // addiu	t9,t9,12
                    rom[231] = 32'h4080_9000; // mtc0	zero,c0_watchlo
                    rom[232] = 32'h241b_0007; // li	k1,7
                    rom[233] = 32'h409b_9800; // mtc0	k1,c0_watchhi
                    rom[234] = 32'h4080_6800; // mtc0	zero,c0_cause
                    rom[235] = 32'h275a_0004; // addiu	k0,k0,4
                    rom[236] = 32'h409a_7000; // mtc0	k0,c0_epc
                    rom[237] = 32'h0000_00c0; // ehb
                    rom[238] = 32'h4200_0018; // eret
                    rom[239] = 32'h0000_0000; // nop
            end
            41: begin
                // LLADDR (FEAT-051 step 5): kernel mode, BEV; the general vector (rom[224])
                // steps EPC past the SYSCALL and ERETs.
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h3c04_a000; // lui a0,0xa000
                    rom[3] = 32'h3c05_8000; // lui a1,0x8000
                    rom[4] = 32'hc090_0104; // ll s0,260(a0)
                    rom[5] = 32'h4011_8800; // mfc0 s1,c0_lladdr
                    rom[6] = 32'hc0b2_0120; // ll s2,288(a1)
                    rom[7] = 32'h4013_8800; // mfc0 s3,c0_lladdr
                    rom[8] = 32'h2409_0055; // li t1,85
                    rom[9] = 32'he0a9_0120; // sc t1,288(a1)
                    rom[10] = 32'hc094_0108; // ll s4,264(a0)
                    rom[11] = 32'h0000_000c; // syscall
                    rom[12] = 32'h240a_0066; // li t2,102
                    rom[13] = 32'he08a_0108; // sc t2,264(a0)
                    rom[14] = 32'h8c95_0108; // lw s5,264(a0)
                    rom[15] = 32'h240b_ffff; // li t3,-1
                    rom[16] = 32'h408b_8800; // mtc0 t3,c0_lladdr
                    rom[17] = 32'h0000_00c0; // ehb
                    rom[18] = 32'h4016_8800; // mfc0 s6,c0_lladdr
                    rom[19] = 32'h2417_0001; // li s7,1
                    rom[20] = 32'h1000_ffff; // b 0x50
                    rom[224] = 32'h401a_7000; // mfc0 k0,c0_epc
                    rom[225] = 32'h275a_0004; // addiu k0,k0,4
                    rom[226] = 32'h409a_7000; // mtc0 k0,c0_epc
                    rom[227] = 32'h0000_00c0; // ehb
                    rom[228] = 32'h4200_0018; // eret
            end
            37: begin
                // EIC (FEAT-051 step 4): boot in set 0, EIC mode with VS = 32 bytes; RIPL 5
                // at EBase + 0x2A0 (set 3), RIPL 9 at 0x320 (set 1, body at 0x640), RIPL 20
                // at 0x480 (set 2). EBase = 0x9FC0_0000.
                    rom[0] = 32'h3c08_9fc0; // lui t0,0x9fc0
                    rom[1] = 32'h4088_7801; // mtc0 t0,c0_ebase
                    rom[2] = 32'h4080_6000; // mtc0 zero,c0_status
                    rom[3] = 32'h2408_0020; // li t0,32
                    rom[4] = 32'h4088_6001; // mtc0 t0,c0_intctl
                    rom[5] = 32'h3c08_0080; // lui t0,0x80
                    rom[6] = 32'h4088_6800; // mtc0 t0,c0_cause
                    rom[7] = 32'h2408_0001; // li t0,1
                    rom[8] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[9] = 32'h2410_0001; // li s0,1
                    rom[10] = 32'h1220_ffff; // beqz s1,28 <wait>
                    rom[12] = 32'h2416_0001; // li s6,1
                    rom[13] = 32'h1000_ffff; // b 34 <done>
                    rom[96] = 32'h240e_0380; // li t6,896
                    rom[97] = 32'h1000_ffff; // b 184 <done+0x150>
                    rom[168] = 32'h4152_5000; // rdpgpr t2,s2
                    rom[169] = 32'h400b_6002; // mfc0 t3,c0_srsctl
                    rom[170] = 32'h400c_6800; // mfc0 t4,c0_cause
                    rom[171] = 32'h2409_0001; // li t1,1
                    rom[172] = 32'h41c9_8800; // wrpgpr s1,t1
                    rom[173] = 32'h4200_0018; // eret
                    rom[200] = 32'h1000_00c7; // b 640 <handler_a>
                    rom[288] = 32'h2409_000b; // li t1,11
                    rom[289] = 32'h400a_6002; // mfc0 t2,c0_srsctl
                    rom[290] = 32'h41c9_5800; // wrpgpr t3,t1
                    rom[291] = 32'h4200_0018; // eret
                    rom[400] = 32'h401a_7000; // mfc0 k0,c0_epc
                    rom[401] = 32'h401b_6002; // mfc0 k1,c0_srsctl
                    rom[402] = 32'h400d_6800; // mfc0 t5,c0_cause
                    rom[403] = 32'h2409_00a1; // li t1,161
                    rom[404] = 32'h2408_2401; // li t0,9217
                    rom[405] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[406] = 32'h2410_0055; // li s0,85
                    rom[407] = 32'h1160_ffff; // beqz t3,65c <loop_a>
                    rom[409] = 32'h0160_6021; // move t4,t3
                    rom[410] = 32'h240a_00a2; // li t2,162
                    rom[411] = 32'h2408_0003; // li t0,3
                    rom[412] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[413] = 32'h409a_7000; // mtc0 k0,c0_epc
                    rom[414] = 32'h409b_6002; // mtc0 k1,c0_srsctl
                    rom[415] = 32'h41c9_9000; // wrpgpr s2,t1
                    rom[416] = 32'h4200_0018; // eret
            end
            49: begin
                // MIPS16e: JALX from MIPS32 into a 16-bit routine that runs every 16-bit
                // ALU, shift, compare, extend, multiply/divide, load/store and move
                // instruction and stores each result to dmem[0..31] and dmem[32..47]; JR $31
                // returns to MIPS32. Assembled with mips-linux-gnu-as -mips32r2 at 0xBFC00000.
                dmem[33] = 32'h8899_AABB;
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c10_a000; // lui s0,0xa000
                    rom[4] = 32'h3610_0100; // ori s0,s0,0x100
                    rom[5] = 32'h2611_0080; // addiu s1,s0,128
                    rom[6] = 32'h261d_00c0; // addiu sp,s0,192
                    rom[7] = 32'h4012_8001; // mfc0 s2,c0_config1
                    rom[8] = 32'h77f0_0180; // jalx bfc00600 <m16>
                    rom[10] = 32'h2402_0001; // li v0,1
                    rom[11] = 32'h1000_ffff; // b bfc0002c <_ftext+0x2c>
                    rom[384] = 32'h6b07_6a64; // li v0,100 ; li v1,7
                    rom[385] = 32'hd880_e271; // addu a0,v0,v1 ; sw a0,0(s0)
                    rom[386] = 32'hd8a1_e277; // subu a1,v0,v1 ; sw a1,4(s0)
                    rom[387] = 32'hd882_428d; // addiu a0,v0,-3 ; sw a0,8(s0)
                    rom[388] = 32'hd8a3_4d9c; // addiu a1,-100 ; sw a1,12(s0)
                    rom[389] = 32'hd8c4_3660; // sll a2,v1,8 ; sw a2,16(s0)
                    rom[390] = 32'hd8c5_36a7; // sra a2,a1,1 ; sw a2,20(s0)
                    rom[391] = 32'hd8c6_36b2; // srl a2,a1,4 ; sw a2,24(s0)
                    rom[392] = 32'hd8c7_ee6b; // neg a2,v1 ; sw a2,28(s0)
                    rom[393] = 32'hd8c8_ee6f; // not a2,v1 ; sw a2,32(s0)
                    rom[394] = 32'hef6c_6f64; // li a3,100 ; and a3,v1
                    rom[395] = 32'h6f50_d8e9; // sw a3,36(s0) ; li a3,80
                    rom[396] = 32'hd8ea_ef6d; // or a3,v1 ; sw a3,40(s0)
                    rom[397] = 32'hef4e_6f0f; // li a3,15 ; xor a3,v0
                    rom[398] = 32'heb42_d8eb; // sw a3,44(s0) ; slt v1,v0
                    rom[399] = 32'hd8cc_67d8; // move a2,t8 ; sw a2,48(s0)
                    rom[400] = 32'h67d8_ed43; // sltu a1,v0 ; move a2,t8
                    rom[401] = 32'h5308_d8cd; // sw a2,52(s0) ; slti v1,8
                    rom[402] = 32'hd8ce_67d8; // move a2,t8 ; sw a2,56(s0)
                    rom[403] = 32'h67d8_7264; // cmpi v0,100 ; move a2,t8
                    rom[404] = 32'hea6a_d8cf; // sw a2,60(s0) ; cmp v0,v1
                    rom[405] = 32'hd8d0_67d8; // move a2,t8 ; sw a2,64(s0)
                    rom[406] = 32'hee91_6ef0; // li a2,240 ; seb a2
                    rom[407] = 32'hed11_d8d1; // sw a2,68(s0) ; zeb a1
                    rom[408] = 32'h6f80_d8b2; // sw a1,72(s0) ; li a3,128
                    rom[409] = 32'hefb1_37e0; // sll a3,8 ; seh a3
                    rom[410] = 32'hee6b_d8f3; // sw a3,76(s0) ; neg a2,v1
                    rom[411] = 32'hd8d4_ee31; // zeh a2 ; sw a2,80(s0)
                    rom[412] = 32'hee12_ea78; // mult v0,v1 ; mflo a2
                    rom[413] = 32'hea7a_d8d5; // sw a2,84(s0) ; div zero,v0,v1
                    rom[414] = 32'hd8d6_ee12; // mflo a2 ; sw a2,88(s0)
                    rom[415] = 32'hd8d7_ee10; // mfhi a2 ; sw a2,92(s0)
                    rom[416] = 32'h6f05_6e01; // li a2,1 ; li a3,5
                    rom[417] = 32'hd8d8_efc4; // sllv a2,a3 ; sw a2,96(s0)
                    rom[418] = 32'h6f01_ee6b; // neg a2,v1 ; li a3,1
                    rom[419] = 32'hd8d9_efc7; // srav a2,a3 ; sw a2,100(s0)
                    rom[420] = 32'hd8da_81c5; // lb a2,5(s1) ; sw a2,104(s0)
                    rom[421] = 32'hd8db_a1c7; // lbu a2,7(s1) ; sw a2,108(s0)
                    rom[422] = 32'hd8dc_89c3; // lh a2,6(s1) ; sw a2,112(s0)
                    rom[423] = 32'hd8dd_a9c2; // lhu a2,4(s1) ; sw a2,116(s0)
                    rom[424] = 32'hd8de_99c1; // lw a2,4(s1) ; sw a2,120(s0)
                    rom[425] = 32'hc1c8_6e55; // li a2,85 ; sb a2,8(s1)
                    rom[426] = 32'hc9c7_6e77; // li a2,119 ; sh a2,14(s1)
                    rom[427] = 32'h6202_63fe; // addiu sp,-16 ; sw ra,8(sp)
                    rom[428] = 32'hd603_6e33; // li a2,51 ; sw a2,12(sp)
                    rom[429] = 32'hd9e0_9703; // lw a3,12(sp) ; sw a3,0(s1)
                    rom[430] = 32'hd8df_0602; // addiu a2,sp,8 ; sw a2,124(s0)
                    rom[431] = 32'h653b_6302; // addiu sp,16 ; move t9,v1
                    rom[432] = 32'hd9c4_67d9; // move a2,t9 ; sw a2,16(s1)
                    rom[433] = 32'h6500_e820; // jr ra ; nop
                    rom[434] = 32'h6500_6500; // nop ; nop
                    rom[435] = 32'h6500_6500; // nop ; nop
            end
            50: begin
                // MIPS16e branches and jumps: a MIPS32 JALR to an odd address enters MIPS16e;
                // a counted BNEZ loop; compact B, BEQZ, BTEQZ (the next instruction never runs)
                // and BNEZ, BTNEZ not taken; JAL and JALR (16-bit delay slot); JALX to a
                // MIPS32 routine whose JR $31 returns to MIPS16e; JALRC and JRC (no delay
                // slot); JR $31 back to MIPS32. A JAL on the wrong path, 0 to 3 halfwords
                // behind a compact branch, must not join its first half to the target's. Results in dmem[0..8]; dmem[15] = 0xEE
                // marks a wrong branch.
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c10_a000; // lui s0,0xa000
                    rom[4] = 32'h3610_0100; // ori s0,s0,0x100
                    rom[5] = 32'h261d_00c0; // addiu sp,s0,192
                    rom[6] = 32'h3c06_bfc0; // lui a2,0xbfc0
                    rom[7] = 32'h24c6_0683; // addiu a2,a2,1667
                    rom[8] = 32'h3c07_bfc0; // lui a3,0xbfc0
                    rom[9] = 32'h24e7_0671; // addiu a3,a3,1649
                    rom[10] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[11] = 32'h2529_0601; // addiu t1,t1,1537
                    rom[12] = 32'h0120_f809; // jalr t1
                    rom[14] = 32'h2402_0001; // li v0,1
                    rom[15] = 32'h1000_ffff; // b bfc0003c <_ftext+0x3c>
                    rom[256] = 32'h24a5_0100; // addiu a1,a1,256
                    rom[257] = 32'h03e0_0008; // jr ra
                    rom[258] = 32'h24a5_0001; // addiu a1,a1,1
                    rom[384] = 32'h6200_63ff; // addiu sp,-8 ; sw ra,0(sp)
                    rom[385] = 32'h6b05_6a00; // li v0,0 ; li v1,5
                    rom[386] = 32'h4bff_4a03; // addiu v0,3 ; addiu v1,-1
                    rom[387] = 32'h4a64_2bfd; // bnez v1,bfc00608 <loop> ; addiu v0,100
                    rom[388] = 32'h1003_d840; // sw v0,0(s0) ; b bfc0061a <f1>
                    rom[389] = 32'h019a_1a1f; // jal bfc00668 <bad>
                    rom[390] = 32'hd841_6a78; // li v0,120 ; sw v0,4(s0)
                    rom[391] = 32'h2403_6c00; // li a0,0 ; beqz a0,bfc00626 <f2>
                    rom[392] = 32'h1a1f_6c66; // li a0,102 ; jal bfc00668 <bad>
                    rom[393] = 32'h2c20_019a; // bnez a0,bfc00668 <bad>
                    rom[394] = 32'hd882_6c09; // li a0,9 ; sw a0,8(s0)
                    rom[395] = 32'h6004_7409; // cmpi a0,9 ; bteqz bfc00638 <f3>
                    rom[396] = 32'h6c56_6c55; // li a0,85 ; li a0,86
                    rom[397] = 32'h019a_1a1f; // jal bfc00668 <bad>
                    rom[398] = 32'hd883_6117; // btnez bfc00668 <bad> ; sw a0,12(s0)
                    rom[399] = 32'h1a1f_6d00; // li a1,0 ; jal bfc0067c <sub16>
                    rom[400] = 32'h6d01_019f; // li a1,1
                    rom[401] = 32'h1e1f_d8a4; // sw a1,16(s0) ; jalx bfc00400 <m32f>
                    rom[402] = 32'h4d02_0100; // addiu a1,2
                    rom[403] = 32'h6d00_d8a5; // sw a1,20(s0) ; li a1,0
                    rom[404] = 32'h6d03_ee40; // jalr a2 ; li a1,3
                    rom[405] = 32'heec0_d8a6; // sw a1,24(s0) ; jalrc a2
                    rom[406] = 32'hef80_d8a7; // sw a1,28(s0) ; jrc a3
                    rom[407] = 32'h6d9a_6d99; // li a1,153 ; li a1,154
                    rom[408] = 32'h1a1f_6d9b; // li a1,155 ; jal bfc00668 <bad>
                    rom[409] = 32'h6500_019a; // nop
                    rom[410] = 32'hd84f_6aee; // li v0,238 ; sw v0,60(s0)
                    rom[411] = 32'h6500_17fd; // b bfc00668 <bad> ; nop
                    rom[412] = 32'h9700_d8a8; // sw a1,32(s0) ; lw a3,0(sp)
                    rom[413] = 32'h6301_65ff; // move ra,a3 ; addiu sp,8
                    rom[414] = 32'h6500_e820; // jr ra ; nop
                    rom[415] = 32'he820_4d10; // addiu a1,16 ; jr ra
                    rom[416] = 32'h4d20_6500; // nop ; addiu a1,32
                    rom[417] = 32'h6500_e8a0; // jrc ra ; nop
                    rom[418] = 32'h6500_6500; // nop ; nop
                    rom[419] = 32'h6500_6500; // nop ; nop
            end
            51: begin
                // MIPS16e exceptions. The MIPS32 handler at the general vector logs Cause, EPC
                // and BadVAddr to dmem[32...] and returns past the instruction (by 2 when EPC
                // bit 0 is set) or, when $t2 is set, to $t2. In MIPS16e: BREAK, a reserved RR
                // encoding (RI), a misaligned LW (AdEL), BREAK in a JR delay slot and in a JAL
                // delay slot (EPC = the jump, BD), and BREAK after a not-taken BNEZ (no
                // delay slot: BD = 0); ERET returns to MIPS16e each time. Then a
                // MIPS32 fetch with PC[1] set takes AdEL with EPC bit 0 clear.
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c10_a000; // lui s0,0xa000
                    rom[4] = 32'h3610_0100; // ori s0,s0,0x100
                    rom[5] = 32'h260d_0080; // addiu t5,s0,128
                    rom[6] = 32'h0000_5025; // move t2,zero
                    rom[7] = 32'h3c06_bfc0; // lui a2,0xbfc0
                    rom[8] = 32'h24c6_061d; // addiu a2,a2,1565
                    rom[9] = 32'h3c07_bfc0; // lui a3,0xbfc0
                    rom[10] = 32'h24e7_0629; // addiu a3,a3,1577
                    rom[11] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[12] = 32'h2529_0044; // addiu t1,t1,68
                    rom[13] = 32'h3c0c_bfc0; // lui t4,0xbfc0
                    rom[14] = 32'h258c_0601; // addiu t4,t4,1537
                    rom[15] = 32'h0180_f809; // jalr t4
                    rom[17] = 32'h3c0a_bfc0; // lui t2,0xbfc0
                    rom[18] = 32'h254a_005c; // addiu t2,t2,92
                    rom[19] = 32'h3c0c_bfc0; // lui t4,0xbfc0
                    rom[20] = 32'h358c_0802; // ori t4,t4,0x802
                    rom[21] = 32'h0180_0008; // jr t4
                    rom[23] = 32'h2402_0001; // li v0,1
                    rom[24] = 32'h1000_ffff; // b bfc00060 <fin+0x4>
                    rom[224] = 32'h401a_6800; // mfc0 k0,c0_cause
                    rom[225] = 32'hadba_0000; // sw k0,0(t5)
                    rom[226] = 32'h401a_7000; // mfc0 k0,c0_epc
                    rom[227] = 32'hadba_0004; // sw k0,4(t5)
                    rom[228] = 32'h401a_4000; // mfc0 k0,c0_badvaddr
                    rom[229] = 32'hadba_0008; // sw k0,8(t5)
                    rom[230] = 32'h25ad_000c; // addiu t5,t5,12
                    rom[231] = 32'h401a_7000; // mfc0 k0,c0_epc
                    rom[232] = 32'h1540_0006; // bnez t2,bfc003bc <handler+0x3c>
                    rom[234] = 32'h335b_0001; // andi k1,k0,0x1
                    rom[235] = 32'h275a_0004; // addiu k0,k0,4
                    rom[236] = 32'h035b_d023; // subu k0,k0,k1
                    rom[237] = 32'h1000_0003; // b bfc003c4 <handler+0x44>
                    rom[238] = 32'h035b_d023; // subu k0,k0,k1
                    rom[239] = 32'h0140_d025; // move k0,t2
                    rom[240] = 32'h0000_5025; // move t2,zero
                    rom[241] = 32'h409a_7000; // mtc0 k0,c0_epc
                    rom[242] = 32'h0000_00c0; // ehb
                    rom[243] = 32'h4200_0018; // eret
                    rom[384] = 32'he865_6a01; // li v0,1 ; break 0x3
                    rom[385] = 32'he81f_6b02; // li v1,2 ; .word 0x4082e81f
                    rom[386] = 32'h9ca0_4082; // lw a1,0(a0)
                    rom[387] = 32'h2c06_6c00; // li a0,0 ; bnez a0,bfc0061c <jr_t>
                    rom[388] = 32'h654e_e8c5; // break 0x6 ; move t2,a2
                    rom[389] = 32'he885_ee00; // jr a2 ; break 0x4
                    rom[390] = 32'hd84f_6aee; // li v0,238 ; sw v0,60(s0)
                    rom[391] = 32'h1a1f_654f; // move t2,a3 ; jal bfc00628 <jal_t>
                    rom[392] = 32'he8a5_018a; // break 0x5
                    rom[393] = 32'hd84f_6aee; // li v0,238 ; sw v0,60(s0)
                    rom[394] = 32'hd8a0_6d42; // li a1,66 ; sw a1,0(s0)
                    rom[395] = 32'hd862_d841; // sw v0,4(s0) ; sw v1,8(s0)
                    rom[396] = 32'hea00_6749; // move v0,t1 ; jr v0
                    rom[397] = 32'h6500_6500; // nop ; nop
                    rom[398] = 32'h6500_6500; // nop ; nop
                    rom[399] = 32'h6500_6500; // nop ; nop
            end
            52: begin
                // MIPS16=0: JALX is a Reserved Instruction and Config1.CA reads 0.
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c10_a000; // lui s0,0xa000
                    rom[4] = 32'h3610_0100; // ori s0,s0,0x100
                    rom[5] = 32'h260d_0080; // addiu t5,s0,128
                    rom[6] = 32'h0000_5025; // move t2,zero
                    rom[7] = 32'h4012_8001; // mfc0 s2,c0_config1
                    rom[8] = 32'h77f0_0100; // jalx bfc00400 <handler+0x80>
                    rom[10] = 32'h2402_0001; // li v0,1
                    rom[11] = 32'h1000_ffff; // b bfc0002c <e1+0xc>
                    rom[224] = 32'h401a_6800; // mfc0 k0,c0_cause
                    rom[225] = 32'hadba_0000; // sw k0,0(t5)
                    rom[226] = 32'h401a_7000; // mfc0 k0,c0_epc
                    rom[227] = 32'hadba_0004; // sw k0,4(t5)
                    rom[228] = 32'h401a_4000; // mfc0 k0,c0_badvaddr
                    rom[229] = 32'hadba_0008; // sw k0,8(t5)
                    rom[230] = 32'h25ad_000c; // addiu t5,t5,12
                    rom[231] = 32'h401a_7000; // mfc0 k0,c0_epc
                    rom[232] = 32'h275a_0008; // addiu k0,k0,8
                    rom[233] = 32'h409a_7000; // mtc0 k0,c0_epc
                    rom[234] = 32'h0000_00c0; // ehb
                    rom[235] = 32'h4200_0018; // eret
            end
            53: begin
                // T50 assembled big-endian, on a BIG_ENDIAN core: the halfword at the lower
                // address is the upper half of the fetched word.
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c10_a000; // lui s0,0xa000
                    rom[4] = 32'h3610_0100; // ori s0,s0,0x100
                    rom[5] = 32'h261d_00c0; // addiu sp,s0,192
                    rom[6] = 32'h3c06_bfc0; // lui a2,0xbfc0
                    rom[7] = 32'h24c6_0683; // addiu a2,a2,1667
                    rom[8] = 32'h3c07_bfc0; // lui a3,0xbfc0
                    rom[9] = 32'h24e7_0671; // addiu a3,a3,1649
                    rom[10] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[11] = 32'h2529_0601; // addiu t1,t1,1537
                    rom[12] = 32'h0120_f809; // jalr t1
                    rom[14] = 32'h2402_0001; // li v0,1
                    rom[15] = 32'h1000_ffff; // b bfc0003c <_ftext+0x3c>
                    rom[256] = 32'h24a5_0100; // addiu a1,a1,256
                    rom[257] = 32'h03e0_0008; // jr ra
                    rom[258] = 32'h24a5_0001; // addiu a1,a1,1
                    rom[384] = 32'h63ff_6200; // addiu sp,-8 ; sw ra,0(sp)
                    rom[385] = 32'h6a00_6b05; // li v0,0 ; li v1,5
                    rom[386] = 32'h4a03_4bff; // addiu v0,3 ; addiu v1,-1
                    rom[387] = 32'h2bfd_4a64; // bnez v1,bfc00608 <loop> ; addiu v0,100
                    rom[388] = 32'hd840_1003; // sw v0,0(s0) ; b bfc0061a <f1>
                    rom[389] = 32'h1a1f_019a; // jal bfc00668 <bad>
                    rom[390] = 32'h6a78_d841; // li v0,120 ; sw v0,4(s0)
                    rom[391] = 32'h6c00_2403; // li a0,0 ; beqz a0,bfc00626 <f2>
                    rom[392] = 32'h6c66_1a1f; // li a0,102 ; jal bfc00668 <bad>
                    rom[393] = 32'h019a_2c20; // bnez a0,bfc00668 <bad>
                    rom[394] = 32'h6c09_d882; // li a0,9 ; sw a0,8(s0)
                    rom[395] = 32'h7409_6004; // cmpi a0,9 ; bteqz bfc00638 <f3>
                    rom[396] = 32'h6c55_6c56; // li a0,85 ; li a0,86
                    rom[397] = 32'h1a1f_019a; // jal bfc00668 <bad>
                    rom[398] = 32'h6117_d883; // btnez bfc00668 <bad> ; sw a0,12(s0)
                    rom[399] = 32'h6d00_1a1f; // li a1,0 ; jal bfc0067c <sub16>
                    rom[400] = 32'h019f_6d01; // li a1,1
                    rom[401] = 32'hd8a4_1e1f; // sw a1,16(s0) ; jalx bfc00400 <m32f>
                    rom[402] = 32'h0100_4d02; // addiu a1,2
                    rom[403] = 32'hd8a5_6d00; // sw a1,20(s0) ; li a1,0
                    rom[404] = 32'hee40_6d03; // jalr a2 ; li a1,3
                    rom[405] = 32'hd8a6_eec0; // sw a1,24(s0) ; jalrc a2
                    rom[406] = 32'hd8a7_ef80; // sw a1,28(s0) ; jrc a3
                    rom[407] = 32'h6d99_6d9a; // li a1,153 ; li a1,154
                    rom[408] = 32'h6d9b_1a1f; // li a1,155 ; jal bfc00668 <bad>
                    rom[409] = 32'h019a_6500; // nop
                    rom[410] = 32'h6aee_d84f; // li v0,238 ; sw v0,60(s0)
                    rom[411] = 32'h17fd_6500; // b bfc00668 <bad> ; nop
                    rom[412] = 32'hd8a8_9700; // sw a1,32(s0) ; lw a3,0(sp)
                    rom[413] = 32'h65ff_6301; // move ra,a3 ; addiu sp,8
                    rom[414] = 32'he820_6500; // jr ra ; nop
                    rom[415] = 32'h4d10_e820; // addiu a1,16 ; jr ra
                    rom[416] = 32'h6500_4d20; // nop ; addiu a1,32
                    rom[417] = 32'he8a0_6500; // jrc ra ; nop
                    rom[418] = 32'h6500_6500; // nop ; nop
                    rom[419] = 32'h6500_6500; // nop ; nop
            end
            54: begin
                // MIPS16e EXTEND and the PC-relative instructions: ADDIUPC and LWPC (16-bit and
                // extended; LWPC reads the ROM through the data master), every extendable
                // instruction with an immediate only EXTEND can hold, extended branches over
                // 2 KB, ADDIUPC in a JR and a JAL delay slot (its base is the jump's address),
                // and an RI and an AdEL on extended instructions (EPC = the EXTEND). Results in
                // dmem[0..24, 35, 36, 46, 47]; exceptions logged to dmem[52...].
                dmem[33] = 32'h8899_AABB;
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c10_a000; // lui s0,0xa000
                    rom[4] = 32'h3610_0100; // ori s0,s0,0x100
                    rom[5] = 32'h2611_0080; // addiu s1,s0,128
                    rom[6] = 32'h261d_00c0; // addiu sp,s0,192
                    rom[7] = 32'h260d_00d0; // addiu t5,s0,208
                    rom[8] = 32'h0000_5025; // move t2,zero
                    rom[9] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[10] = 32'h2529_003c; // addiu t1,t1,60
                    rom[11] = 32'h3c0c_bfc0; // lui t4,0xbfc0
                    rom[12] = 32'h258c_0401; // addiu t4,t4,1025
                    rom[13] = 32'h0180_f809; // jalr t4
                    rom[15] = 32'h2402_0001; // li v0,1
                    rom[16] = 32'h1000_ffff; // b bfc00040 <back32+0x4>
                    rom[224] = 32'h401a_6800; // mfc0 k0,c0_cause
                    rom[225] = 32'hadba_0000; // sw k0,0(t5)
                    rom[226] = 32'h401a_7000; // mfc0 k0,c0_epc
                    rom[227] = 32'hadba_0004; // sw k0,4(t5)
                    rom[228] = 32'h401a_4000; // mfc0 k0,c0_badvaddr
                    rom[229] = 32'hadba_0008; // sw k0,8(t5)
                    rom[230] = 32'h25ad_000c; // addiu t5,t5,12
                    rom[231] = 32'h0140_d025; // move k0,t2
                    rom[232] = 32'h409a_7000; // mtc0 k0,c0_epc
                    rom[233] = 32'h0000_00c0; // ehb
                    rom[234] = 32'h4200_0018; // eret
                    rom[256] = 32'hd840_0a3a; // la v0,bfc004e8 <k1> ; sw v0,0(s0)
                    rom[257] = 32'hd861_b339; // lw v1,bfc004e8 <k1> ; sw v1,4(s0)
                    rom[258] = 32'h0a10_f201; // la v0,bfc00e18 <k2>
                    rom[259] = 32'hf201_d842; // sw v0,8(s0) ; lw v1,bfc00e18 <k2>
                    rom[260] = 32'hd863_b30c; // sw v1,12(s0)
                    rom[261] = 32'h6c0f_f6f7; // li a0,48879
                    rom[262] = 32'hf500_d884; // sw a0,16(s0) ; sll a1,a0,20
                    rom[263] = 32'hd8a5_3580; // sw a1,20(s0)
                    rom[264] = 32'h36a3_f440; // sra a2,a1,17
                    rom[265] = 32'hf240_d8c6; // sw a2,24(s0) ; srl a2,a1,9
                    rom[266] = 32'hd8c7_36a2; // sw a2,28(s0)
                    rom[267] = 32'h4c08_f3e0; // addiu a0,1000
                    rom[268] = 32'hf188_d888; // sw a0,32(s0) ; addiu a1,a0,-16000
                    rom[269] = 32'hd8a9_44a0; // sw a1,36(s0)
                    rom[270] = 32'hf7ff_ee8b; // neg a2,a0 ; slti a2,-5
                    rom[271] = 32'h67f8_561b; // move a3,t8
                    rom[272] = 32'hf7ff_d8ea; // sw a3,40(s0) ; sltiu a0,-5
                    rom[273] = 32'h67f8_5c1b; // move a3,t8
                    rom[274] = 32'hf222_d8eb; // sw a3,44(s0) ; cmpi a0,4660
                    rom[275] = 32'h67f8_7414; // move a3,t8
                    rom[276] = 32'hf0c0_d8ec; // sw a3,48(s0) ; addiu a3,s0,200
                    rom[277] = 32'hf7bf_40e8; // lw a2,-68(a3)
                    rom[278] = 32'hd8cd_9fdc; // sw a2,52(s0)
                    rom[279] = 32'h87dd_f7bf; // lb a2,-67(a3)
                    rom[280] = 32'hf7bf_d8ce; // sw a2,56(s0) ; lhu a2,-66(a3)
                    rom[281] = 32'hd8cf_afde; // sw a2,60(s0)
                    rom[282] = 32'ha7df_f7bf; // lbu a2,-65(a3)
                    rom[283] = 32'hf7bf_d8d0; // sw a2,64(s0) ; lh a2,-66(a3)
                    rom[284] = 32'hd8d1_8fde; // sw a2,68(s0)
                    rom[285] = 32'hf7df_6e5a; // li a2,90 ; sb a2,-59(a3)
                    rom[286] = 32'hf7df_c7c5; // sh a2,-54(a3)
                    rom[287] = 32'hf03f_cfca; // addiu sp,-2000
                    rom[288] = 32'hf7c0_6310; // addiu sp,2000
                    rom[289] = 32'hf7ff_6310; // sw a0,-8(sp)
                    rom[290] = 32'hf7ff_d418; // lw a1,-8(sp)
                    rom[291] = 32'hd8b2_9518; // sw a1,72(s0)
                    rom[292] = 32'h621c_f7ff; // sw ra,-4(sp)
                    rom[293] = 32'h0614_f7ff; // addiu a2,sp,-12
                    rom[294] = 32'h6c00_d8d3; // sw a2,76(s0) ; li a0,0
                    rom[295] = 32'h2410_f4a0; // beqz a0,bfc00e00 <far1>
                    rom[296] = 32'hd894_6cee; // li a0,238 ; sw a0,80(s0)
                    rom[297] = 32'hf4a0_7411; // cmpi a0,17 ; bteqz bfc00e08 <far2>
                    rom[298] = 32'h6cee_600f; // li a0,238
                    rom[299] = 32'hf4a0_d895; // sw a0,84(s0) ; b bfc00e12 <far3>
                    rom[300] = 32'h6cee_1010; // li a0,238
                    rom[301] = 32'hf000_d896; // sw a0,88(s0) ; la a3,bfc004c1 <ds1+0x1>
                    rom[302] = 32'hef00_0f0d; // jr a3
                    rom[303] = 32'h6500_0a01; // la v0,bfc004bc <ds0+0x2> ; nop
                    rom[304] = 32'h1a1f_d857; // sw v0,92(s0) ; jal bfc004c8 <ds2>
                    rom[305] = 32'h0b02_0132; // la v1,bfc004c8 <ds2>
                    rom[306] = 32'hf000_d878; // sw v1,96(s0) ; la v0,bfc004d5 <c1+0x1>
                    rom[307] = 32'h654a_0a0d; // move t2,v0
                    rom[308] = 32'he80c_f000; // swc2 $12,-4096(zero)
                    rom[309] = 32'h0a0d_f000; // la v0,bfc004e1 <c2+0x1>
                    rom[310] = 32'h40e1_654a; // move t2,v0 ; addiu a3,s0,1
                    rom[311] = 32'h9fcc_f120; // lw a2,300(a3)
                    rom[312] = 32'hea00_6749; // move v0,t1 ; jr v0
                    rom[313] = 32'h6500_6500; // nop ; nop
                    rom[314] = 32'h1234_5678; // beq s1,s4,bfc15ecc <__bss_start+0x50ac>
                    rom[896] = 32'hf35f_6c11; // li a0,17 ; bnez a0,bfc004a2 <back1>
                    rom[897] = 32'h6500_2c0e; // nop
                    rom[898] = 32'h7411_6c22; // li a0,34 ; cmpi a0,17
                    rom[899] = 32'h610e_f35f; // btnez bfc004ac <back2>
                    rom[900] = 32'h6c33_6500; // nop ; li a0,51
                    rom[901] = 32'h100e_f35f; // b bfc004b4 <back3>
                    rom[902] = 32'h9abc_def0; // lwr gp,-8464(s5)
                    rom[903] = 32'h6500_6500; // .word 0x65006500
            end
            55: begin
                // MIPS16e SAVE/RESTORE, restarted: an extended SAVE of two arguments, $31,
                // $16-$18 and one static register ($7) with a 32-byte frame. A Watch on the
                // doubleword of its fifth store raises an exception part way through; the
                // handler turns the Watch off and ERET runs the SAVE again from the start.
                // RESTORE then reloads the registers the program cleared.
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c10_a000; // lui s0,0xa000
                    rom[4] = 32'h3610_0100; // ori s0,s0,0x100
                    rom[5] = 32'h261d_00c0; // addiu sp,s0,192
                    rom[6] = 32'h260d_0080; // addiu t5,s0,128
                    rom[7] = 32'h0000_5025; // move t2,zero
                    rom[8] = 32'h2404_00a0; // li a0,160
                    rom[9] = 32'h2405_00a1; // li a1,161
                    rom[10] = 32'h2406_00a2; // li a2,162
                    rom[11] = 32'h2407_00a3; // li a3,163
                    rom[12] = 32'h2411_0051; // li s1,81
                    rom[13] = 32'h2412_0052; // li s2,82
                    rom[14] = 32'h3c08_a000; // lui t0,0xa000
                    rom[15] = 32'h3508_01b1; // ori t0,t0,0x1b1
                    rom[16] = 32'h4088_9000; // mtc0 t0,c0_watchlo
                    rom[17] = 32'h3c08_4000; // lui t0,0x4000
                    rom[18] = 32'h4088_9800; // mtc0 t0,c0_watchhi
                    rom[19] = 32'h0000_00c0; // ehb
                    rom[20] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[21] = 32'h2529_0068; // addiu t1,t1,104
                    rom[22] = 32'h3c0c_bfc0; // lui t4,0xbfc0
                    rom[23] = 32'h258c_0601; // addiu t4,t4,1537
                    rom[24] = 32'h0180_f809; // jalr t4
                    rom[26] = 32'h2402_0001; // li v0,1
                    rom[27] = 32'h1000_ffff; // b bfc0006c <back32+0x4>
                    rom[224] = 32'h401a_6800; // mfc0 k0,c0_cause
                    rom[225] = 32'hadba_0000; // sw k0,0(t5)
                    rom[226] = 32'h401a_7000; // mfc0 k0,c0_epc
                    rom[227] = 32'hadba_0004; // sw k0,4(t5)
                    rom[228] = 32'h25ad_0008; // addiu t5,t5,8
                    rom[229] = 32'h4080_9000; // mtc0 zero,c0_watchlo
                    rom[230] = 32'h0000_00c0; // ehb
                    rom[231] = 32'h4200_0018; // eret
                    rom[384] = 32'h64f4_f109; // save a0-a1,32,ra,s0-s2,a3
                    rom[385] = 32'hd840_675d; // move v0,sp ; sw v0,0(s0)
                    rom[386] = 32'h6900_6a00; // li v0,0 ; li s1,0
                    rom[387] = 32'h65fa_6552; // move s2,v0 ; move ra,v0
                    rom[388] = 32'hf101_6f00; // li a3,0 ; restore 32,ra,s0-s2,a3
                    rom[389] = 32'hd821_6474; // sw s1,4(s0)
                    rom[390] = 32'hd842_6752; // move v0,s2 ; sw v0,8(s0)
                    rom[391] = 32'hd843_675f; // move v0,ra ; sw v0,12(s0)
                    rom[392] = 32'h675d_d8e4; // sw a3,16(s0) ; move v0,sp
                    rom[393] = 32'h6749_d845; // sw v0,20(s0) ; move v0,t1
                    rom[394] = 32'h6500_ea00; // jr v0 ; nop
                    rom[395] = 32'h6500_6500; // nop ; nop
            end
            56: begin
                // MIPS16e SAVE/RESTORE: four arguments with $31, $16-$23 and $30 (xsregs 7) in a
                // 64-byte frame; the 16-bit form with a 128-byte frame (field 0); four static registers; SAVEs on a wrong path
                // behind B, BEQZ and BTEQZ (no store, sp unchanged); SAVE in a JR delay slot
                // (Reserved Instruction).
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c10_a000; // lui s0,0xa000
                    rom[4] = 32'h3610_0100; // ori s0,s0,0x100
                    rom[5] = 32'h261d_00c0; // addiu sp,s0,192
                    rom[6] = 32'h260d_0070; // addiu t5,s0,112
                    rom[7] = 32'h0000_5025; // move t2,zero
                    rom[8] = 32'h2404_00a0; // li a0,160
                    rom[9] = 32'h2405_00a1; // li a1,161
                    rom[10] = 32'h2406_00a2; // li a2,162
                    rom[11] = 32'h2407_00a3; // li a3,163
                    rom[12] = 32'h2411_0051; // li s1,81
                    rom[13] = 32'h2412_0052; // li s2,82
                    rom[14] = 32'h2413_0053; // li s3,83
                    rom[15] = 32'h2414_0054; // li s4,84
                    rom[16] = 32'h2415_0055; // li s5,85
                    rom[17] = 32'h2416_0056; // li s6,86
                    rom[18] = 32'h2417_0057; // li s7,87
                    rom[19] = 32'h241e_005e; // li s8,94
                    rom[20] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[21] = 32'h2529_0068; // addiu t1,t1,104
                    rom[22] = 32'h3c0c_bfc0; // lui t4,0xbfc0
                    rom[23] = 32'h258c_0601; // addiu t4,t4,1537
                    rom[24] = 32'h0180_f809; // jalr t4
                    rom[26] = 32'h2402_0001; // li v0,1
                    rom[27] = 32'h1000_ffff; // b bfc0006c <back32+0x4>
                    rom[224] = 32'h401a_6800; // mfc0 k0,c0_cause
                    rom[225] = 32'hadba_0000; // sw k0,0(t5)
                    rom[226] = 32'h401a_7000; // mfc0 k0,c0_epc
                    rom[227] = 32'hadba_0004; // sw k0,4(t5)
                    rom[228] = 32'h25ad_0008; // addiu t5,t5,8
                    rom[229] = 32'h0140_d025; // move k0,t2
                    rom[230] = 32'h409a_7000; // mtc0 k0,c0_epc
                    rom[231] = 32'h0000_00c0; // ehb
                    rom[232] = 32'h4200_0018; // eret
                    rom[384] = 32'h64f8_f70e; // save a0-a3,64,ra,s0-s8
                    rom[385] = 32'h6900_6a00; // li v0,0 ; li s1,0
                    rom[386] = 32'h6572_6552; // move s2,v0 ; move s3,v0
                    rom[387] = 32'h65b2_6592; // move s4,v0 ; move s5,v0
                    rom[388] = 32'h65f2_65d2; // move s6,v0 ; move s7,v0
                    rom[389] = 32'h65fa_65da; // move s8,v0 ; move ra,v0
                    rom[390] = 32'h6478_f700; // restore 64,ra,s0-s8
                    rom[391] = 32'h6752_d820; // sw s1,0(s0) ; move v0,s2
                    rom[392] = 32'h6753_d841; // sw v0,4(s0) ; move v0,s3
                    rom[393] = 32'h6754_d842; // sw v0,8(s0) ; move v0,s4
                    rom[394] = 32'h6755_d843; // sw v0,12(s0) ; move v0,s5
                    rom[395] = 32'h6756_d844; // sw v0,16(s0) ; move v0,s6
                    rom[396] = 32'h6757_d845; // sw v0,20(s0) ; move v0,s7
                    rom[397] = 32'h675e_d846; // sw v0,24(s0) ; move v0,s8
                    rom[398] = 32'h675f_d847; // sw v0,28(s0) ; move v0,ra
                    rom[399] = 32'h675d_d848; // sw v0,32(s0) ; move v0,sp
                    rom[400] = 32'h64d0_d849; // sw v0,36(s0) ; save 128,ra,s1
                    rom[401] = 32'hd852_675d; // move v0,sp ; sw v0,72(s0)
                    rom[402] = 32'h6a00_6900; // li s1,0 ; li v0,0
                    rom[403] = 32'h6450_65fa; // move ra,v0 ; restore 128,ra,s1
                    rom[404] = 32'h675f_d82a; // sw s1,40(s0) ; move v0,ra
                    rom[405] = 32'hf00b_d84b; // sw v0,44(s0) ; save 16,a0-a3
                    rom[406] = 32'h6c00_6482; // li a0,0
                    rom[407] = 32'h6e00_6d00; // li a1,0 ; li a2,0
                    rom[408] = 32'hf00b_6f00; // li a3,0 ; restore 16,a0-a3
                    rom[409] = 32'hd88c_6402; // sw a0,48(s0)
                    rom[410] = 32'hd8ce_d8ad; // sw a1,52(s0) ; sw a2,56(s0)
                    rom[411] = 32'h63fc_d8ef; // sw a3,60(s0) ; addiu sp,-32
                    rom[412] = 32'h64f0_1001; // b bfc00674 <w1> ; save 128,ra,s0-s1
                    rom[413] = 32'h2402_6c00; // li a0,0 ; beqz a0,bfc0067c <w2>
                    rom[414] = 32'h64f0_6c01; // li a0,1 ; save 128,ra,s0-s1
                    rom[415] = 32'h6002_7400; // cmpi a0,0 ; bteqz bfc00684 <w4>
                    rom[416] = 32'h64f0_f71e; // save a0-a3,128,ra,s0-s8
                    rom[417] = 32'hd850_675d; // move v0,sp ; sw v0,64(s0)
                    rom[418] = 32'hf000_6304; // addiu sp,32 ; la v0,bfc0069d <d2+0x1>
                    rom[419] = 32'h654a_0a15; // move t2,v0
                    rom[420] = 32'h0e09_f000; // la a2,bfc00699 <d1+0x1>
                    rom[421] = 32'h64c4_ee00; // jr a2 ; save 32,ra
                    rom[422] = 32'hd851_6aee; // li v0,238 ; sw v0,68(s0)
                    rom[423] = 32'hea00_6749; // move v0,t1 ; jr v0
                    rom[424] = 32'h6500_6500; // nop ; nop
                    rom[425] = 32'h6500_6500; // nop ; nop
                    rom[426] = 32'h6500_6500; // nop ; nop
                    rom[427] = 32'h6500_6500; // nop ; nop
            end
            57: begin
                // MIPS16e with EJTAG: single step through SAVE and RESTORE. Each is one step
                // (DSS never stops between its micro-ops, which would restart it for ever),
                // and DEPC carries bit 0 in MIPS16e. The debug handler logs DEPC to dmem[32...].
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c10_a000; // lui s0,0xa000
                    rom[4] = 32'h3610_0100; // ori s0,s0,0x100
                    rom[5] = 32'h261d_00c0; // addiu sp,s0,192
                    rom[6] = 32'h260f_0080; // addiu t7,s0,128
                    rom[7] = 32'h2411_0051; // li s1,81
                    rom[8] = 32'h7000_003f; // sdbbp
                    rom[9] = 32'h77f0_0180; // jalx bfc00600 <m16>
                    rom[11] = 32'h2402_0001; // li v0,1
                    rom[12] = 32'h1000_ffff; // b bfc00030 <back32+0x4>
                    rom[288] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[289] = 32'hadfa_0000; // sw k0,0(t7)
                    rom[290] = 32'h25ef_0004; // addiu t7,t7,4
                    rom[291] = 32'h277b_0001; // addiu k1,k1,1
                    rom[292] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[293] = 32'h3359_0002; // andi t9,k0,0x2
                    rom[294] = 32'h1320_0006; // beqz t9,bfc004b4 <dbg+0x34>
                    rom[296] = 32'h4019_c000; // mfc0 t9,c0_depc
                    rom[297] = 32'h2739_0004; // addiu t9,t9,4
                    rom[298] = 32'h4099_c000; // mtc0 t9,c0_depc
                    rom[299] = 32'h375a_0100; // ori k0,k0,0x100
                    rom[300] = 32'h409a_b800; // mtc0 k0,c0_debug
                    rom[301] = 32'h2419_0008; // li t9,8
                    rom[302] = 32'h1779_0005; // bne k1,t9,bfc004d0 <dbg+0x50>
                    rom[304] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[305] = 32'h2419_feff; // li t9,-257
                    rom[306] = 32'h0359_d024; // and k0,k0,t9
                    rom[307] = 32'h409a_b800; // mtc0 k0,c0_debug
                    rom[308] = 32'h0000_00c0; // ehb
                    rom[309] = 32'h4200_001f; // deret
                    rom[384] = 32'h64f4_6a01; // li v0,1 ; save 32,ra,s0-s1
                    rom[385] = 32'h6474_6900; // li s1,0 ; restore 32,ra,s0-s1
                    rom[386] = 32'he820_d820; // sw s1,0(s0) ; jr ra
                    rom[387] = 32'h6500_6500; // nop ; nop
            end
            58: begin
                // MIPS16e end to end: hvl/mips16_gcc/prog.c compiled by GCC 15.3.0 with
                // -mips16 -march=mips32r2 -O2 (recursion, a switch, a constant table, MIPS32
                // code called by JALX and back, SAVE/RESTORE, EXTEND, JRC), started from
                // start.S in MIPS32 with its stack in the stack RAM. The expected values are the
                // same C built for the host. Build: see hvl/mips16_gcc/README.md.
                    rom[0] = 32'h3c08_0040;
                    rom[1] = 32'h4088_6000;
                    rom[2] = 32'h0000_00c0;
                    rom[3] = 32'h3c1d_a000;
                    rom[4] = 32'h37bd_1800;
                    rom[5] = 32'h77f0_0040;
                    rom[7] = 32'h0040_b825;
                    rom[8] = 32'h2402_0001;
                    rom[9] = 32'h1000_ffff;
                    rom[11] = 32'h6011_7401;
                    rom[12] = 32'h64f4_f004;
                    rom[13] = 32'h6704_6900;
                    rom[14] = 32'h1a1f_408f;
                    rom[15] = 32'h48fe_000b;
                    rom[16] = 32'he145_5802;
                    rom[17] = 32'h9308_60f9;
                    rom[18] = 32'hea6c_6a01;
                    rom[19] = 32'h6474_e229;
                    rom[20] = 32'he820_e8a0;
                    rom[21] = 32'h6500_6a01;
                    rom[22] = 32'hb508_b407;
                    rom[23] = 32'h3348_6a00;
                    rom[24] = 32'he34d_4c02;
                    rom[25] = 32'hac5e_f7ff;
                    rom[26] = 32'h3364_ecaa;
                    rom[27] = 32'h61f7_e269;
                    rom[28] = 32'h6500_e8a0;
                    rom[29] = 32'hbfc0_01e4;
                    rom[30] = 32'hbfc0_01f4;
                    rom[31] = 32'hea8c_6a07;
                    rom[32] = 32'h6103_5a06;
                    rom[33] = 32'he820_745a;
                    rom[34] = 32'h3344_6758;
                    rom[35] = 32'he26d_0a03;
                    rom[36] = 32'he269_8b60;
                    rom[37] = 32'h6500_ea80;
                    rom[38] = 32'h0011_000d;
                    rom[39] = 32'h001b_0017;
                    rom[40] = 32'h0041_0029;
                    rom[41] = 32'h6a64_e820;
                    rom[42] = 32'he820_3284;
                    rom[43] = 32'he820_e289;
                    rom[44] = 32'hb20b_ea8b;
                    rom[45] = 32'hf7c0_ec58;
                    rom[46] = 32'hea10_3483;
                    rom[47] = 32'he28b_e820;
                    rom[48] = 32'hf7c0_b208;
                    rom[49] = 32'hec58_3383;
                    rom[50] = 32'he289_ea10;
                    rom[51] = 32'he26b_324b;
                    rom[52] = 32'he34b_334c;
                    rom[53] = 32'he44b_e820;
                    rom[54] = 32'h328b_e820;
                    rom[55] = 32'h5555_5556;
                    rom[56] = 32'h9249_2493;
                    rom[57] = 32'h6a5b_e820;
                    rom[58] = 32'h7085_1802;
                    rom[59] = 32'h0004_21c0;
                    rom[60] = 32'h0005_10c2;
                    rom[61] = 32'h0083_2026;
                    rom[62] = 32'h03e0_0008;
                    rom[63] = 32'h0082_1026;
                    rom[64] = 32'hf1b1_64f7;
                    rom[65] = 32'h1a1f_6d0b;
                    rom[66] = 32'h6c0a_000b;
                    rom[67] = 32'h6c14_f222;
                    rom[68] = 32'h6f14_b324;
                    rom[69] = 32'hefeb_0004;
                    rom[70] = 32'h003a_1e1f;
                    rom[71] = 32'hb322_db40;
                    rom[72] = 32'h0016_1a1f;
                    rom[73] = 32'h6d00_db40;
                    rom[74] = 32'hb121_b320;
                    rom[75] = 32'h1a1f_db40;
                    rom[76] = 32'h6787_001f;
                    rom[77] = 32'h4f0d_ed39;
                    rom[78] = 32'h36ca_ee10;
                    rom[79] = 32'he3cd_33c4;
                    rom[80] = 32'he56f_3364;
                    rom[81] = 32'h3368_4d01;
                    rom[82] = 32'he06d_7508;
                    rom[83] = 32'h61ef_db40;
                    rom[84] = 32'h9304_b218;
                    rom[85] = 32'hb218_da60;
                    rom[86] = 32'hda60_9305;
                    rom[87] = 32'h9306_b217;
                    rom[88] = 32'hb217_da60;
                    rom[89] = 32'hda60_9307;
                    rom[90] = 32'h9308_b216;
                    rom[91] = 32'hb216_da60;
                    rom[92] = 32'hda60_9309;
                    rom[93] = 32'hb215_6b5b;
                    rom[94] = 32'hb215_da60;
                    rom[95] = 32'hda60_b315;
                    rom[96] = 32'hb316_b215;
                    rom[97] = 32'hf24a_da60;
                    rom[98] = 32'hb215_6b13;
                    rom[99] = 32'hda60_eb6b;
                    rom[100] = 32'h6b0d_f00c;
                    rom[101] = 32'hda60_b213;
                    rom[102] = 32'he820_6477;
                    rom[103] = 32'h6500_6a00;
                    rom[104] = 32'ha000_0100;
                    rom[105] = 32'ha000_0104;
                    rom[106] = 32'ha000_0108;
                    rom[107] = 32'haaaa_aaab;
                    rom[108] = 32'ha000_010c;
                    rom[109] = 32'ha000_0110;
                    rom[110] = 32'ha000_0114;
                    rom[111] = 32'ha000_0118;
                    rom[112] = 32'ha000_011c;
                    rom[113] = 32'ha000_0120;
                    rom[114] = 32'ha000_0124;
                    rom[115] = 32'ha000_0128;
                    rom[116] = 32'hbeef_dead;
                    rom[117] = 32'ha000_012c;
                    rom[118] = 32'h04c2_9b94;
                    rom[119] = 32'ha000_0130;
                    rom[120] = 32'ha000_0134;
                    rom[121] = 32'h0001_0003;
                    rom[122] = 32'h0001_0004;
                    rom[123] = 32'h0009_0005;
                    rom[124] = 32'h0006_0002;
            end
            59: begin
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c04_a000; // lui a0,0xa000
                    rom[4] = 32'h3484_0100; // ori a0,a0,0x100
                    rom[5] = 32'h2485_0080; // addiu a1,a0,128
                    rom[6] = 32'h2486_0040; // addiu a2,a0,64
                    rom[7] = 32'h0000_b825; // move s7,zero
                    rom[8] = 32'h3c16_ff30; // lui s6,0xff30
                    rom[9] = 32'h3408_aaaa; // li t0,0xaaaa
                    rom[10] = 32'hac88_0000; // sw t0,0(a0)
                    rom[11] = 32'h7000_003f; // sdbbp
                    rom[12] = 32'h2410_0001; // li s0,1
                    rom[13] = 32'h2610_0001; // addiu s0,s0,1
                    rom[14] = 32'hac90_0000; // sw s0,0(a0)
                    rom[15] = 32'h2411_0007; // li s1,7
                    rom[16] = 32'h1000_0003; // b bfc00050 <blk>
                    rom[17] = 32'h2412_0009; // li s2,9
                    rom[18] = 32'h2412_0063; // li s2,99
                    rom[20] = 32'h2413_0003; // li s3,3
                    rom[21] = 32'h2673_0001; // addiu s3,s3,1
                    rom[22] = 32'h2673_0001; // addiu s3,s3,1
                    rom[23] = 32'h2673_0001; // addiu s3,s3,1
                    rom[24] = 32'h0000_000c; // syscall
                    rom[25] = 32'h8ec8_0000; // lw t0,0(s6)
                    rom[26] = 32'h3c08_0040; // lui t0,0x40
                    rom[27] = 32'h3508_0101; // ori t0,t0,0x101
                    rom[28] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[29] = 32'h2409_0100; // li t1,256
                    rom[30] = 32'h4089_6800; // mtc0 t1,c0_cause
                    rom[31] = 32'h0000_00c0; // ehb
                    rom[32] = 32'h2414_0001; // li s4,1
                    rom[33] = 32'h2694_0001; // addiu s4,s4,1
                    rom[34] = 32'h7000_007f; // sdbbp 0x1
                    rom[35] = 32'h2415_0001; // li s5,1
                    rom[36] = 32'h2402_0001; // li v0,1
                    rom[37] = 32'h1000_ffff; // b bfc00094 <end>
                    rom[128] = 32'h401a_6800; // mfc0 k0,c0_cause
                    rom[129] = 32'hacda_0000; // sw k0,0(a2)
                    rom[130] = 32'h401a_7000; // mfc0 k0,c0_epc
                    rom[131] = 32'hacda_0004; // sw k0,4(a2)
                    rom[132] = 32'h401b_4000; // mfc0 k1,c0_badvaddr
                    rom[133] = 32'hacdb_0008; // sw k1,8(a2)
                    rom[134] = 32'h24c6_000c; // addiu a2,a2,12
                    rom[135] = 32'h275a_0004; // addiu k0,k0,4
                    rom[136] = 32'h409a_7000; // mtc0 k0,c0_epc
                    rom[137] = 32'h0000_00c0; // ehb
                    rom[138] = 32'h4200_0018; // eret
                    rom[224] = 32'h401a_6800; // mfc0 k0,c0_cause
                    rom[225] = 32'hacda_0000; // sw k0,0(a2)
                    rom[226] = 32'h401b_7000; // mfc0 k1,c0_epc
                    rom[227] = 32'hacdb_0004; // sw k1,4(a2)
                    rom[228] = 32'h24c6_0008; // addiu a2,a2,8
                    rom[229] = 32'h335a_007c; // andi k0,k0,0x7c
                    rom[230] = 32'h1740_0004; // bnez k0,bfc003ac <end+0x318>
                    rom[232] = 32'h4080_6800; // mtc0 zero,c0_cause
                    rom[233] = 32'h0000_00c0; // ehb
                    rom[234] = 32'h4200_0018; // eret
                    rom[235] = 32'h277b_0004; // addiu k1,k1,4
                    rom[236] = 32'h409b_7000; // mtc0 k1,c0_epc
                    rom[237] = 32'h0000_00c0; // ehb
                    rom[238] = 32'h4200_0018; // eret
                    rom[288] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[289] = 32'hacba_0000; // sw k0,0(a1)
                    rom[290] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[291] = 32'hacba_0004; // sw k0,4(a1)
                    rom[292] = 32'h24a5_0008; // addiu a1,a1,8
                    rom[293] = 32'h26f7_0001; // addiu s7,s7,1
                    rom[294] = 32'h241b_0001; // li k1,1
                    rom[295] = 32'h12fb_000b; // beq s7,k1,bfc004cc <e0>
                    rom[296] = 32'h241b_0002; // li k1,2
                    rom[297] = 32'h12fb_0020; // beq s7,k1,bfc00528 <e1>
                    rom[298] = 32'h241b_0003; // li k1,3
                    rom[299] = 32'h12fb_002a; // beq s7,k1,bfc00558 <e2>
                    rom[300] = 32'h241b_0004; // li k1,4
                    rom[301] = 32'h12fb_003e; // beq s7,k1,bfc005b0 <e3>
                    rom[302] = 32'h241b_0005; // li k1,5
                    rom[303] = 32'h12fb_0046; // beq s7,k1,bfc005d8 <e4>
                    rom[305] = 32'h1000_004f; // b bfc00604 <e5>
                    rom[307] = 32'h8ec8_0000; // lw t0,0(s6)
                    rom[308] = 32'haca8_0000; // sw t0,0(a1)
                    rom[309] = 32'h8ec8_1000; // lw t0,4096(s6)
                    rom[310] = 32'haca8_0004; // sw t0,4(a1)
                    rom[311] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[312] = 32'h2529_0038; // addiu t1,t1,56
                    rom[313] = 32'haec9_1100; // sw t1,4352(s6)
                    rom[314] = 32'haec0_1108; // sw zero,4360(s6)
                    rom[315] = 32'h2408_0001; // li t0,1
                    rom[316] = 32'haec8_1118; // sw t0,4376(s6)
                    rom[317] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[318] = 32'h2529_0030; // addiu t1,t1,48
                    rom[319] = 32'haec9_1200; // sw t1,4608(s6)
                    rom[320] = 32'haec0_1208; // sw zero,4616(s6)
                    rom[321] = 32'h2408_0004; // li t0,4
                    rom[322] = 32'haec8_1218; // sw t0,4632(s6)
                    rom[323] = 32'h8ec8_1100; // lw t0,4352(s6)
                    rom[324] = 32'haca8_0008; // sw t0,8(a1)
                    rom[325] = 32'h8ec8_1218; // lw t0,4632(s6)
                    rom[326] = 32'haca8_000c; // sw t0,12(a1)
                    rom[327] = 32'h24a5_0010; // addiu a1,a1,16
                    rom[328] = 32'h1000_0040; // b bfc00624 <skip>
                    rom[330] = 32'h8c88_0000; // lw t0,0(a0)
                    rom[331] = 32'haca8_0000; // sw t0,0(a1)
                    rom[332] = 32'h8ec8_1000; // lw t0,4096(s6)
                    rom[333] = 32'haca8_0004; // sw t0,4(a1)
                    rom[334] = 32'haec0_1000; // sw zero,4096(s6)
                    rom[335] = 32'h8ec8_1000; // lw t0,4096(s6)
                    rom[336] = 32'haca8_0008; // sw t0,8(a1)
                    rom[337] = 32'h24a5_000c; // addiu a1,a1,12
                    rom[338] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[339] = 32'h2529_0044; // addiu t1,t1,68
                    rom[340] = 32'haec9_1100; // sw t1,4352(s6)
                    rom[341] = 32'h4200_001f; // deret
                    rom[342] = 32'haec0_1118; // sw zero,4376(s6)
                    rom[343] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[344] = 32'h2529_0050; // addiu t1,t1,80
                    rom[345] = 32'haec9_1300; // sw t1,4864(s6)
                    rom[346] = 32'h2408_000c; // li t0,12
                    rom[347] = 32'haec8_1308; // sw t0,4872(s6)
                    rom[348] = 32'h2408_0055; // li t0,85
                    rom[349] = 32'haec8_1310; // sw t0,4880(s6)
                    rom[350] = 32'h3c08_0080; // lui t0,0x80
                    rom[351] = 32'h3508_0001; // ori t0,t0,0x1
                    rom[352] = 32'haec8_1318; // sw t0,4888(s6)
                    rom[353] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[354] = 32'h2529_0060; // addiu t1,t1,96
                    rom[355] = 32'h3929_0004; // xori t1,t1,0x4
                    rom[356] = 32'haec9_1400; // sw t1,5120(s6)
                    rom[357] = 32'h2408_0004; // li t0,4
                    rom[358] = 32'haec8_1408; // sw t0,5128(s6)
                    rom[359] = 32'haec0_1410; // sw zero,5136(s6)
                    rom[360] = 32'h3c08_0080; // lui t0,0x80
                    rom[361] = 32'h3508_0001; // ori t0,t0,0x1
                    rom[362] = 32'haec8_1418; // sw t0,5144(s6)
                    rom[363] = 32'h4200_001f; // deret
                    rom[364] = 32'h8ec8_1000; // lw t0,4096(s6)
                    rom[365] = 32'haca8_0000; // sw t0,0(a1)
                    rom[366] = 32'haec0_1318; // sw zero,4888(s6)
                    rom[367] = 32'haec0_1418; // sw zero,5144(s6)
                    rom[368] = 32'h2408_000a; // li t0,10
                    rom[369] = 32'haec8_0000; // sw t0,0(s6)
                    rom[370] = 32'h8ec8_0000; // lw t0,0(s6)
                    rom[371] = 32'haca8_0004; // sw t0,4(a1)
                    rom[372] = 32'h24a5_0008; // addiu a1,a1,8
                    rom[373] = 32'h4200_001f; // deret
                    rom[374] = 32'h2408_001a; // li t0,26
                    rom[375] = 32'haec8_0000; // sw t0,0(s6)
                    rom[376] = 32'h4008_b800; // mfc0 t0,c0_debug
                    rom[377] = 32'h3c09_1000; // lui t1,0x1000
                    rom[378] = 32'h0109_4025; // or t0,t0,t1
                    rom[379] = 32'h4088_b800; // mtc0 t0,c0_debug
                    rom[380] = 32'h0000_00c0; // ehb
                    rom[381] = 32'h8ec8_0000; // lw t0,0(s6)
                    rom[382] = 32'h2403_0bad; // li v1,2989
                    rom[383] = 32'h1000_0009; // b bfc00624 <skip>
                    rom[385] = 32'h4008_b800; // mfc0 t0,c0_debug
                    rom[386] = 32'h3c09_efff; // lui t1,0xefff
                    rom[387] = 32'h3529_ffff; // ori t1,t1,0xffff
                    rom[388] = 32'h0109_4024; // and t0,t0,t1
                    rom[389] = 32'h4088_b800; // mtc0 t0,c0_debug
                    rom[390] = 32'h0000_00c0; // ehb
                    rom[391] = 32'h1000_0001; // b bfc00624 <skip>
                    rom[393] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[394] = 32'h275a_0004; // addiu k0,k0,4
                    rom[395] = 32'h409a_c000; // mtc0 k0,c0_depc
                    rom[396] = 32'h0000_00c0; // ehb
                    rom[397] = 32'h4200_001f; // deret
            end
            60: begin
                    rom[0] = 32'h4008_6000; // mfc0 t0,c0_status
                    rom[1] = 32'h3c09_0008; // lui t1,0x8
                    rom[2] = 32'h0109_4024; // and t0,t0,t1
                    rom[3] = 32'h1500_0013; // bnez t0,bfc0005c <nmih>
                    rom[5] = 32'h3c08_0040; // lui t0,0x40
                    rom[6] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[7] = 32'h0000_00c0; // ehb
                    rom[8] = 32'h3c04_a000; // lui a0,0xa000
                    rom[9] = 32'h3484_0100; // ori a0,a0,0x100
                    rom[10] = 32'h2485_0080; // addiu a1,a0,128
                    rom[11] = 32'h0000_b825; // move s7,zero
                    rom[12] = 32'h3c16_ff30; // lui s6,0xff30
                    rom[13] = 32'h0000_8025; // move s0,zero
                    rom[14] = 32'h7000_003f; // sdbbp
                    rom[15] = 32'h2610_0001; // addiu s0,s0,1
                    rom[16] = 32'h2408_001e; // li t0,30
                    rom[17] = 32'h1608_fffd; // bne s0,t0,bfc0003c <loop>
                    rom[19] = 32'h7000_007f; // sdbbp 0x1
                    rom[20] = 32'h2402_0001; // li v0,1
                    rom[21] = 32'h1000_ffff; // b bfc00054 <end>
                    rom[23] = 32'h4008_f000; // mfc0 t0,c0_errorepc
                    rom[24] = 32'hac88_0000; // sw t0,0(a0)
                    rom[25] = 32'h2415_0001; // li s5,1
                    rom[26] = 32'h4200_0018; // eret
                    rom[288] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[289] = 32'hacba_0000; // sw k0,0(a1)
                    rom[290] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[291] = 32'hacba_0004; // sw k0,4(a1)
                    rom[292] = 32'h24a5_0008; // addiu a1,a1,8
                    rom[293] = 32'h26f7_0001; // addiu s7,s7,1
                    rom[294] = 32'h241b_0001; // li k1,1
                    rom[295] = 32'h12fb_0008; // beq s7,k1,bfc004c0 <e0>
                    rom[297] = 32'h8ec8_0000; // lw t0,0(s6)
                    rom[298] = 32'haca8_0000; // sw t0,0(a1)
                    rom[299] = 32'h2408_001a; // li t0,26
                    rom[300] = 32'haec8_0000; // sw t0,0(s6)
                    rom[301] = 32'h24a5_0004; // addiu a1,a1,4
                    rom[302] = 32'h1000_0010; // b bfc004fc <skip>
                    rom[304] = 32'h8ec8_0000; // lw t0,0(s6)
                    rom[305] = 32'haca8_0000; // sw t0,0(a1)
                    rom[306] = 32'h8ec8_1000; // lw t0,4096(s6)
                    rom[307] = 32'haca8_0004; // sw t0,4(a1)
                    rom[308] = 32'h2408_1234; // li t0,4660
                    rom[309] = 32'haec8_1200; // sw t0,4608(s6)
                    rom[310] = 32'h8ec8_1200; // lw t0,4608(s6)
                    rom[311] = 32'haca8_0008; // sw t0,8(a1)
                    rom[312] = 32'h2408_5678; // li t0,22136
                    rom[313] = 32'haec8_1300; // sw t0,4864(s6)
                    rom[314] = 32'h8ec8_1300; // lw t0,4864(s6)
                    rom[315] = 32'haca8_000c; // sw t0,12(a1)
                    rom[316] = 32'h2408_0012; // li t0,18
                    rom[317] = 32'haec8_0000; // sw t0,0(s6)
                    rom[318] = 32'h24a5_0010; // addiu a1,a1,16
                    rom[319] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[320] = 32'h275a_0004; // addiu k0,k0,4
                    rom[321] = 32'h409a_c000; // mtc0 k0,c0_depc
                    rom[322] = 32'h0000_00c0; // ehb
                    rom[323] = 32'h4200_001f; // deret
            end
            61: begin
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c04_a000; // lui a0,0xa000
                    rom[4] = 32'h3484_0100; // ori a0,a0,0x100
                    rom[5] = 32'h248f_0080; // addiu t7,a0,128
                    rom[6] = 32'h3c16_ff30; // lui s6,0xff30
                    rom[7] = 32'h0000_b825; // move s7,zero
                    rom[8] = 32'h7000_003f; // sdbbp
                    rom[9] = 32'h77f0_0180; // jalx bfc00600 <m16>
                    rom[11] = 32'h7000_003f; // sdbbp
                    rom[12] = 32'h3c08_bfc0; // lui t0,0xbfc0
                    rom[13] = 32'h3508_0702; // ori t0,t0,0x702
                    rom[14] = 32'h0100_0008; // jr t0
                    rom[16] = 32'h2402_0001; // li v0,1
                    rom[17] = 32'h1000_ffff; // b bfc00044 <done+0x4>
                    rom[288] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[289] = 32'hadfa_0000; // sw k0,0(t7)
                    rom[290] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[291] = 32'hadfa_0004; // sw k0,4(t7)
                    rom[292] = 32'h25ef_0008; // addiu t7,t7,8
                    rom[293] = 32'h26f7_0001; // addiu s7,s7,1
                    rom[294] = 32'h241b_0001; // li k1,1
                    rom[295] = 32'h16fb_0011; // bne s7,k1,bfc004e4 <e2>
                    rom[297] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[298] = 32'h2529_0605; // addiu t1,t1,1541
                    rom[299] = 32'h3529_0001; // ori t1,t1,0x1
                    rom[300] = 32'haec9_1100; // sw t1,4352(s6)
                    rom[301] = 32'haec0_1108; // sw zero,4360(s6)
                    rom[302] = 32'h2408_0001; // li t0,1
                    rom[303] = 32'haec8_1118; // sw t0,4376(s6)
                    rom[304] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[305] = 32'h2529_0603; // addiu t1,t1,1539
                    rom[306] = 32'h240a_fffe; // li t2,-2
                    rom[307] = 32'h012a_4824; // and t1,t1,t2
                    rom[308] = 32'haec9_1200; // sw t1,4608(s6)
                    rom[309] = 32'haec0_1208; // sw zero,4616(s6)
                    rom[310] = 32'haec8_1218; // sw t0,4632(s6)
                    rom[311] = 32'h1000_0018; // b bfc00540 <step>
                    rom[313] = 32'h241b_0002; // li k1,2
                    rom[314] = 32'h16fb_0007; // bne s7,k1,bfc00508 <e3>
                    rom[316] = 32'h8ec8_1000; // lw t0,4096(s6)
                    rom[317] = 32'hade8_0000; // sw t0,0(t7)
                    rom[318] = 32'h25ef_0004; // addiu t7,t7,4
                    rom[319] = 32'haec0_1118; // sw zero,4376(s6)
                    rom[320] = 32'haec0_1218; // sw zero,4632(s6)
                    rom[321] = 32'h4200_001f; // deret
                    rom[322] = 32'h241b_0003; // li k1,3
                    rom[323] = 32'h16fb_0011; // bne s7,k1,bfc00554 <e4>
                    rom[325] = 32'haec0_1000; // sw zero,4096(s6)
                    rom[326] = 32'h3c09_bfc0; // lui t1,0xbfc0
                    rom[327] = 32'h3529_0702; // ori t1,t1,0x702
                    rom[328] = 32'haec9_1100; // sw t1,4352(s6)
                    rom[329] = 32'h2408_0001; // li t0,1
                    rom[330] = 32'haec8_1118; // sw t0,4376(s6)
                    rom[331] = 32'h4008_4000; // mfc0 t0,c0_badvaddr
                    rom[332] = 32'hade8_0000; // sw t0,0(t7)
                    rom[333] = 32'h4008_6800; // mfc0 t0,c0_cause
                    rom[334] = 32'hade8_0004; // sw t0,4(t7)
                    rom[335] = 32'h25ef_0008; // addiu t7,t7,8
                    rom[336] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[337] = 32'h275a_0004; // addiu k0,k0,4
                    rom[338] = 32'h409a_c000; // mtc0 k0,c0_depc
                    rom[339] = 32'h0000_00c0; // ehb
                    rom[340] = 32'h4200_001f; // deret
                    rom[341] = 32'h4008_4000; // mfc0 t0,c0_badvaddr
                    rom[342] = 32'hade8_0000; // sw t0,0(t7)
                    rom[343] = 32'h4008_6800; // mfc0 t0,c0_cause
                    rom[344] = 32'hade8_0004; // sw t0,4(t7)
                    rom[345] = 32'h8ec8_1000; // lw t0,4096(s6)
                    rom[346] = 32'hade8_0008; // sw t0,8(t7)
                    rom[347] = 32'h25ef_000c; // addiu t7,t7,12
                    rom[348] = 32'haec0_1118; // sw zero,4376(s6)
                    rom[349] = 32'h3c1a_bfc0; // lui k0,0xbfc0
                    rom[350] = 32'h275a_0040; // addiu k0,k0,64
                    rom[351] = 32'h409a_c000; // mtc0 k0,c0_depc
                    rom[352] = 32'h0000_00c0; // ehb
                    rom[353] = 32'h4200_001f; // deret
                    rom[384] = 32'h6d05_6d00; // li a1,0 ; li a1,5
                    rom[385] = 32'he820_6e07; // li a2,7 ; jr ra
                    rom[386] = 32'h6500_6500; // nop ; nop
                    rom[387] = 32'h6500_6500; // nop ; nop
            end
            62: begin
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c04_a000; // lui a0,0xa000
                    rom[4] = 32'h3484_0100; // ori a0,a0,0x100
                    rom[5] = 32'h248f_0080; // addiu t7,a0,128
                    rom[6] = 32'h3c16_ff30; // lui s6,0xff30
                    rom[7] = 32'h0000_b825; // move s7,zero
                    rom[8] = 32'h3c0a_2222; // lui t2,0x2222
                    rom[9] = 32'h354a_2222; // ori t2,t2,0x2222
                    rom[10] = 32'h240b_5555; // li t3,21845
                    rom[11] = 32'h240d_7777; // li t5,30583
                    rom[12] = 32'h240e_6666; // li t6,26214
                    rom[13] = 32'h7000_003f; // sdbbp
                    rom[14] = 32'hac8a_0040; // sw t2,64(a0)
                    rom[15] = 32'h8c8b_0040; // lw t3,64(a0)
                    rom[16] = 32'hac8a_0044; // sw t2,68(a0)
                    rom[17] = 32'h3c0c_3333; // lui t4,0x3333
                    rom[18] = 32'h358c_3333; // ori t4,t4,0x3333
                    rom[19] = 32'hac8c_0044; // sw t4,68(a0)
                    rom[20] = 32'h8c8b_0044; // lw t3,68(a0)
                    rom[21] = 32'h7000_003f; // sdbbp
                    rom[22] = 32'ha08a_0041; // sb t2,65(a0)
                    rom[23] = 32'ha08a_0043; // sb t2,67(a0)
                    rom[24] = 32'h8c8d_0048; // lw t5,72(a0)
                    rom[25] = 32'h908e_004a; // lbu t6,74(a0)
                    rom[26] = 32'h908c_0048; // lbu t4,72(a0)
                    rom[27] = 32'h2409_00ab; // li t1,171
                    rom[28] = 32'ha089_004a; // sb t1,74(a0)
                    rom[29] = 32'h1000_0002; // b bfc00080 <ds_out>
                    rom[30] = 32'ha08a_0043; // sb t2,67(a0)
                    rom[32] = 32'h7000_003f; // sdbbp
                    rom[33] = 32'hac8a_0040; // sw t2,64(a0)
                    rom[34] = 32'hac8a_004c; // sw t2,76(a0)
                    rom[35] = 32'h8c89_004c; // lw t1,76(a0)
                    rom[36] = 32'h7000_003f; // sdbbp
                    rom[37] = 32'hac8a_0040; // sw t2,64(a0)
                    rom[38] = 32'h8c89_0040; // lw t1,64(a0)
                    rom[39] = 32'h7000_003f; // sdbbp
                    rom[40] = 32'h2402_0001; // li v0,1
                    rom[41] = 32'h1000_ffff; // b bfc000a4 <ds_out+0x24>
                    rom[288] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[289] = 32'hadfa_0000; // sw k0,0(t7)
                    rom[290] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[291] = 32'h001a_d400; // sll k0,k0,0x10
                    rom[292] = 32'h8edb_2000; // lw k1,8192(s6)
                    rom[293] = 32'h3368_00ff; // andi t0,k1,0xff
                    rom[294] = 32'h001b_dc02; // srl k1,k1,0x10
                    rom[295] = 32'h337b_ff00; // andi k1,k1,0xff00
                    rom[296] = 32'h035b_d025; // or k0,k0,k1
                    rom[297] = 32'h0348_d025; // or k0,k0,t0
                    rom[298] = 32'hadfa_0004; // sw k0,4(t7)
                    rom[299] = 32'haec0_2000; // sw zero,8192(s6)
                    rom[300] = 32'h25ef_0008; // addiu t7,t7,8
                    rom[301] = 32'h26f7_0001; // addiu s7,s7,1
                    rom[302] = 32'h241b_0001; // li k1,1
                    rom[303] = 32'h12fb_000e; // beq s7,k1,bfc004f8 <cfg_a>
                    rom[304] = 32'h241b_0005; // li k1,5
                    rom[305] = 32'h12fb_001e; // beq s7,k1,bfc00540 <cfg_b>
                    rom[306] = 32'h241b_000b; // li k1,11
                    rom[307] = 32'h12fb_002e; // beq s7,k1,bfc00588 <ret_ds>
                    rom[308] = 32'h241b_000c; // li k1,12
                    rom[309] = 32'h12fb_0031; // beq s7,k1,bfc0059c <cfg_c>
                    rom[310] = 32'h241b_000e; // li k1,14
                    rom[311] = 32'h12fb_0041; // beq s7,k1,bfc005e4 <cfg_d>
                    rom[313] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[314] = 32'h275a_0004; // addiu k0,k0,4
                    rom[315] = 32'h409a_c000; // mtc0 k0,c0_depc
                    rom[316] = 32'h0000_00c0; // ehb
                    rom[317] = 32'h4200_001f; // deret
                    rom[318] = 32'h3c08_1111; // lui t0,0x1111
                    rom[319] = 32'h3508_1111; // ori t0,t0,0x1111
                    rom[320] = 32'hac88_0040; // sw t0,64(a0)
                    rom[321] = 32'h2488_0040; // addiu t0,a0,64
                    rom[322] = 32'haec8_2100; // sw t0,8448(s6)
                    rom[323] = 32'haec0_2108; // sw zero,8456(s6)
                    rom[324] = 32'h2408_00f1; // li t0,241
                    rom[325] = 32'haec8_2118; // sw t0,8472(s6)
                    rom[326] = 32'h2488_0044; // addiu t0,a0,68
                    rom[327] = 32'haec8_2200; // sw t0,8704(s6)
                    rom[328] = 32'haec0_2208; // sw zero,8712(s6)
                    rom[329] = 32'h3c08_3333; // lui t0,0x3333
                    rom[330] = 32'h3508_3333; // ori t0,t0,0x3333
                    rom[331] = 32'haec8_2220; // sw t0,8736(s6)
                    rom[332] = 32'h2408_1001; // li t0,4097
                    rom[333] = 32'haec8_2218; // sw t0,8728(s6)
                    rom[334] = 32'h1000_ffea; // b bfc004e4 <skip>
                    rom[336] = 32'h3c08_12ab; // lui t0,0x12ab
                    rom[337] = 32'h3508_3456; // ori t0,t0,0x3456
                    rom[338] = 32'hac88_0048; // sw t0,72(a0)
                    rom[339] = 32'h2408_0003; // li t0,3
                    rom[340] = 32'haec8_2108; // sw t0,8456(s6)
                    rom[341] = 32'h3c08_0001; // lui t0,0x1
                    rom[342] = 32'h3508_c0f1; // ori t0,t0,0xc0f1
                    rom[343] = 32'haec8_2118; // sw t0,8472(s6)
                    rom[344] = 32'h2488_0048; // addiu t0,a0,72
                    rom[345] = 32'haec8_2200; // sw t0,8704(s6)
                    rom[346] = 32'h2408_0003; // li t0,3
                    rom[347] = 32'haec8_2208; // sw t0,8712(s6)
                    rom[348] = 32'h3c08_00ab; // lui t0,0xab
                    rom[349] = 32'haec8_2220; // sw t0,8736(s6)
                    rom[350] = 32'h2408_00b1; // li t0,177
                    rom[351] = 32'haec8_2218; // sw t0,8728(s6)
                    rom[352] = 32'h1000_ffd8; // b bfc004e4 <skip>
                    rom[354] = 32'h3c1a_bfc0; // lui k0,0xbfc0
                    rom[355] = 32'h275a_0080; // addiu k0,k0,128
                    rom[356] = 32'h409a_c000; // mtc0 k0,c0_depc
                    rom[357] = 32'h0000_00c0; // ehb
                    rom[358] = 32'h4200_001f; // deret
                    rom[359] = 32'h8c88_0040; // lw t0,64(a0)
                    rom[360] = 32'hac88_0060; // sw t0,96(a0)
                    rom[361] = 32'h3c08_4444; // lui t0,0x4444
                    rom[362] = 32'h3508_4444; // ori t0,t0,0x4444
                    rom[363] = 32'hac88_004c; // sw t0,76(a0)
                    rom[364] = 32'h2408_0007; // li t0,7
                    rom[365] = 32'haec8_2110; // sw t0,8464(s6)
                    rom[366] = 32'h3c08_0080; // lui t0,0x80
                    rom[367] = 32'h3508_00f1; // ori t0,t0,0xf1
                    rom[368] = 32'haec8_2118; // sw t0,8472(s6)
                    rom[369] = 32'h2488_0008; // addiu t0,a0,8
                    rom[370] = 32'haec8_2200; // sw t0,8704(s6)
                    rom[371] = 32'h2408_0044; // li t0,68
                    rom[372] = 32'haec8_2208; // sw t0,8712(s6)
                    rom[373] = 32'h2408_10f1; // li t0,4337
                    rom[374] = 32'haec8_2218; // sw t0,8728(s6)
                    rom[375] = 32'h1000_ffc1; // b bfc004e4 <skip>
                    rom[377] = 32'h2488_0040; // addiu t0,a0,64
                    rom[378] = 32'haec8_2100; // sw t0,8448(s6)
                    rom[379] = 32'haec0_2108; // sw zero,8456(s6)
                    rom[380] = 32'h2408_20f1; // li t0,8433
                    rom[381] = 32'haec8_2118; // sw t0,8472(s6)
                    rom[382] = 32'haec0_2218; // sw zero,8728(s6)
                    rom[383] = 32'h1000_ffb9; // b bfc004e4 <skip>
            end
            63: begin
                    rom[0] = 32'h3c08_0040; // lui t0,0x40
                    rom[1] = 32'h4088_6000; // mtc0 t0,c0_status
                    rom[2] = 32'h0000_00c0; // ehb
                    rom[3] = 32'h3c04_a000; // lui a0,0xa000
                    rom[4] = 32'h3484_0100; // ori a0,a0,0x100
                    rom[5] = 32'h248f_0080; // addiu t7,a0,128
                    rom[6] = 32'h3c16_ff30; // lui s6,0xff30
                    rom[7] = 32'h0000_b825; // move s7,zero
                    rom[8] = 32'h240d_7777; // li t5,30583
                    rom[9] = 32'h240e_6666; // li t6,26214
                    rom[10] = 32'h7000_003f; // sdbbp
                    rom[11] = 32'h908b_0040; // lbu t3,64(a0)
                    rom[12] = 32'h908d_0043; // lbu t5,67(a0)
                    rom[13] = 32'h8c8e_0040; // lw t6,64(a0)
                    rom[14] = 32'h240a_0022; // li t2,34
                    rom[15] = 32'ha08a_0043; // sb t2,67(a0)
                    rom[16] = 32'h8c8c_0040; // lw t4,64(a0)
                    rom[17] = 32'h240a_0012; // li t2,18
                    rom[18] = 32'ha08a_0043; // sb t2,67(a0)
                    rom[19] = 32'h7000_003f; // sdbbp
                    rom[20] = 32'h2402_0001; // li v0,1
                    rom[21] = 32'h1000_ffff; // b bfc00054 <_ftext+0x54>
                    rom[288] = 32'h401a_b800; // mfc0 k0,c0_debug
                    rom[289] = 32'hadfa_0000; // sw k0,0(t7)
                    rom[290] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[291] = 32'hadfa_0004; // sw k0,4(t7)
                    rom[292] = 32'h8eda_2000; // lw k0,8192(s6)
                    rom[293] = 32'hadfa_0008; // sw k0,8(t7)
                    rom[294] = 32'haec0_2000; // sw zero,8192(s6)
                    rom[295] = 32'h25ef_000c; // addiu t7,t7,12
                    rom[296] = 32'h26f7_0001; // addiu s7,s7,1
                    rom[297] = 32'h241b_0001; // li k1,1
                    rom[298] = 32'h16fb_0014; // bne s7,k1,bfc004fc <skip>
                    rom[300] = 32'h8ec8_0000; // lw t0,0(s6)
                    rom[301] = 32'hade8_0000; // sw t0,0(t7)
                    rom[302] = 32'h2408_1234; // li t0,4660
                    rom[303] = 32'haec8_2200; // sw t0,8704(s6)
                    rom[304] = 32'h8ec8_2200; // lw t0,8704(s6)
                    rom[305] = 32'hade8_0004; // sw t0,4(t7)
                    rom[306] = 32'h25ef_0008; // addiu t7,t7,8
                    rom[307] = 32'h3c08_abcd; // lui t0,0xabcd
                    rom[308] = 32'h3508_ef12; // ori t0,t0,0xef12
                    rom[309] = 32'hac88_0040; // sw t0,64(a0)
                    rom[310] = 32'h2488_0040; // addiu t0,a0,64
                    rom[311] = 32'haec8_2100; // sw t0,8448(s6)
                    rom[312] = 32'h2408_0003; // li t0,3
                    rom[313] = 32'haec8_2108; // sw t0,8456(s6)
                    rom[314] = 32'h2408_0012; // li t0,18
                    rom[315] = 32'haec8_2120; // sw t0,8480(s6)
                    rom[316] = 32'h3c08_0003; // lui t0,0x3
                    rom[317] = 32'h3508_8001; // ori t0,t0,0x8001
                    rom[318] = 32'haec8_2118; // sw t0,8472(s6)
                    rom[319] = 32'h401a_c000; // mfc0 k0,c0_depc
                    rom[320] = 32'h275a_0004; // addiu k0,k0,4
                    rom[321] = 32'h409a_c000; // mtc0 k0,c0_depc
                    rom[322] = 32'h0000_00c0; // ehb
                    rom[323] = 32'h4200_001f; // deret
            end
        endcase
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat ((TEST == 58) ? 40000 : (TEST >= 45) ? 3000 : (TEST >= 8) ? 1200 : 600) @(posedge clk);
        check(bus_misalign == 0, $sformatf("bus: every data transfer is aligned to its HSIZE (%0d not)", bus_misalign));
        case (TEST)
            0: begin
                check(gpr(9)  == 32'h0040_0000, $sformatf("fetch miss: EPC = faulting PC (%08h)", gpr(9)));
                check(gpr(10) == 32'h0040_0000, $sformatf("fetch miss: BadVAddr = faulting PC (%08h)", gpr(10)));
                check(gpr(11)[6:2] == 5'd2,     $sformatf("fetch miss: ExcCode = TLBL (%0d)", gpr(11)[6:2]));
                check(gpr(11)[31] == 1'b0,      "fetch miss: Cause.BD = 0");
            end
            1: begin
                check(gpr(9)  == 32'hBFC0_0000, $sformatf("syscall: EPC = SYSCALL PC (%08h)", gpr(9)));
                check(gpr(11)[6:2] == 5'd8,     $sformatf("syscall: ExcCode = Sys (%0d)", gpr(11)[6:2]));
                check(gpr(11)[31] == 1'b0,      "syscall: Cause.BD = 0");
            end
            2: begin
                check(gpr(9)  == 32'hBFC0_0000, $sformatf("syscall in delay slot: EPC = branch PC (%08h)", gpr(9)));
                check(gpr(11)[6:2] == 5'd8,     $sformatf("syscall in delay slot: ExcCode = Sys (%0d)", gpr(11)[6:2]));
                check(gpr(11)[31] == 1'b1,      "syscall in delay slot: Cause.BD = 1");
            end
            3, 4: begin
                // Hi:Lo = 0:100, then +/- 3 * 4 once: 112 (MADD) or 88 (MSUB). Twice is 124 / 76.
                automatic string       name = (TEST == 3) ? "madd" : "msub";
                automatic logic [31:0] expect_lo = (TEST == 3) ? 32'd112 : 32'd88;
                check(exc_count == 1,           $sformatf("%s: one interrupt taken (%0d)", name, exc_count));
                check(gpr(9)  == MACC_PC,       $sformatf("%s: interrupt taken on it, EPC = its PC (%08h)", name, gpr(9)));
                check(gpr(11)[6:2] == 5'd0,     $sformatf("%s: ExcCode = Int (%0d)", name, gpr(11)[6:2]));
                check(hi() == 32'h0,            $sformatf("%s: Hi after interrupt and re-run = 0 (%08h)", name, hi()));
                check(lo() == expect_lo,        $sformatf("%s: Lo after interrupt and re-run = %0d, one accumulation (%0d)", name, expect_lo, lo()));
            end
            6: begin
                check(exc_count == 0,           $sformatf("moves: no exception (%0d taken, Cause %08h)", exc_count, gpr(11)));
                check(gpr(8)  == 32'd5,         $sformatf("moves: mthi then mfhi = 5 (%08h)", gpr(8)));
                check(gpr(9)  == 32'd7,         $sformatf("moves: mtlo then mflo = 7 (%08h)", gpr(9)));
                check(gpr(10) == 32'd5,         $sformatf("moves: movz with rt = 0 moves (%08h)", gpr(10)));
                check(gpr(11) == 32'd5,         $sformatf("moves: movn with rt != 0 moves (%08h)", gpr(11)));
                check(gpr(12) == 32'h66,        $sformatf("moves: movz with rt != 0 does not move (%08h)", gpr(12)));
                check(gpr(13) == 32'h77,        $sformatf("moves: movn with rt = 0 does not move (%08h)", gpr(13)));
                check(gpr(14) == 32'd35,        $sformatf("moves: mflo right after mult = 35 (%08h)", gpr(14)));
                check(gpr(15) == 32'd0,         $sformatf("moves: mfhi after mult = 0 (%08h)", gpr(15)));
                check(hi() == 32'd0 && lo() == 32'd35, $sformatf("moves: Hi:Lo = 0:35 (%08h:%08h)", hi(), lo()));
            end
            8: begin
                check(exc_count == 0,           $sformatf("divide: no exception (%0d taken, Cause %08h)", exc_count, gpr(11)));
                check(gpr(8)  == 32'd14,        $sformatf("divide: 100 / 7 = 14, mflo right after the div (%08h)", gpr(8)));
                check(gpr(9)  == 32'd2,         $sformatf("divide: 100 %% 7 = 2 (%08h)", gpr(9)));
                check(gpr(10) == -32'sd14,      $sformatf("divide: -100 / 7 = -14 (%08h)", gpr(10)));
                check(gpr(11) == -32'sd2,       $sformatf("divide: -100 %% 7 = -2 (%08h)", gpr(11)));
                check(gpr(12) == 32'h55,        $sformatf("divide: instruction held behind the div runs (%08h)", gpr(12)));
                check(gpr(13) == 32'h2492_4924, $sformatf("divu: 0xFFFFFFFF / 7 = 0x24924924 (%08h)", gpr(13)));
                check(gpr(14) == 32'd3,         $sformatf("divu: 0xFFFFFFFF %% 7 = 3 (%08h)", gpr(14)));
                check(gpr(15) == 32'h7FFF_FFFF, $sformatf("divu: back to back, forwarded divisor: 0x7FFFFFFF (%08h)", gpr(15)));
                check(gpr(18) == 32'd1,         $sformatf("divu: back to back remainder = 1 (%08h)", gpr(18)));
                check(gpr(20) == 32'd14,        $sformatf("divide: delay-slot div runs, wrong-path divu does not (%08h)", gpr(20)));
                check(div_hold_cycles == 6 * 33, $sformatf("divide: 6 divides held EX 33 cycles each (%0d)", div_hold_cycles));
            end
            9: begin
                check(exc_count == 1,           $sformatf("int on div: one interrupt taken (%0d)", exc_count));
                check(gpr(9)  == MACC_PC + 4,   $sformatf("int on div: taken on the next instruction, EPC = %08h (%08h)", MACC_PC + 4, gpr(9)));
                check(gpr(11)[6:2] == 5'd0,     $sformatf("int on div: ExcCode = Int (%0d)", gpr(11)[6:2]));
                check(gpr(12) == 32'd14,        $sformatf("int on div: mflo after ERET = 14 (%08h)", gpr(12)));
                check(gpr(13) == 32'd2,         $sformatf("int on div: mfhi = 2 (%08h)", gpr(13)));
                check(div_hold_cycles == 33,    $sformatf("int on div: the div ran once, 33 hold cycles (%0d)", div_hold_cycles));
            end
            10: begin
                check(exc_count == 0,           $sformatf("fpu stall: no exception (%0d taken, Cause %08h)", exc_count, gpr(11)));
                check(dwr_count == 1,           $sformatf("fpu stall: the store behind MUL.S reaches the bus once (%0d)", dwr_count));
                check(gpr(6) == 32'd1,          $sformatf("fpu stall: the next instruction runs once, a2 = 1 (%08h)", gpr(6)));
                check(gpr(10) == 32'h4000_0000, $sformatf("fpu stall: 1.0 x 2.0 written once, mfc1 reads 2.0 (%08h)", gpr(10)));
                check(fp_hold_cycles == 48,     $sformatf("fpu stall: MUL.S and ADD.S each held in EX for 24 cycles plus their last (%0d)", fp_hold_cycles));
                check(gpr(13) == 32'h4080_0000, $sformatf("fpu: add.s 2.0 + 2.0 = 4.0 (%08h)", gpr(13)));
            end
            11: begin
                automatic logic [31:0] expect_w [8] = '{32'h1122_33AA, 32'h1122_AABB, 32'h11AA_BBCC, 32'hAABB_CCDD,
                                                        32'hAABB_CCDD, 32'hBBCC_DD44, 32'hCCDD_3344, 32'hDD22_3344};
                check(exc_count == 0,           $sformatf("swl/swr: no exception (%0d taken, Cause %08h)", exc_count, gpr(11)));
                for (int w = 0; w < 8; w++)
                    check(dmem[w] == expect_w[w], $sformatf("%s offset %0d: word %08h (%08h)",
                          (w < 4) ? "swl" : "swr", w % 4, expect_w[w], dmem[w]));
                check(dmem[8] == 32'h1122_3344, $sformatf("swl/swr: the next word is untouched (%08h)", dmem[8]));
                check(dwr_count == 10,          $sformatf("swl/swr: 10 bus writes, two for the 3-byte cases (%0d)", dwr_count));
            end
            12: begin
                check(exc_count == 0,           $sformatf("erl: no exception (%0d taken, Cause %08h)", exc_count, gpr(11)));
                check(gpr(16) == 32'h0040_0004, $sformatf("erl: Status after reset = BEV | ERL (%08h)", gpr(16)));
                check(dmem[0] == 32'h0000_005A, $sformatf("erl: kuseg store reaches physical 0x100 (%08h)", dmem[0]));
                check(gpr(6) == 32'h0000_005A,  $sformatf("erl: kuseg load reads it back (%08h)", gpr(6)));
                check(gpr(9) == 32'hBFC0_0080,  $sformatf("erl: code fetched through kuseg ran (t1 = %08h)", gpr(9)));
                check(gpr(7) == 32'd1,          $sformatf("erl: ERET returned to ErrorEPC (a3 = %08h)", gpr(7)));
                check(gpr(17) == 32'h0040_0000, $sformatf("erl: ERET cleared ERL (Status %08h)", gpr(17)));
            end
            13: begin
                check(exc_count == 1,           $sformatf("not-taken delay slot: one exception (%0d)", exc_count));
                check(gpr(9)  == 32'hBFC0_0000, $sformatf("not-taken delay slot: EPC = branch PC (%08h)", gpr(9)));
                check(gpr(11)[6:2] == 5'd8,     $sformatf("not-taken delay slot: ExcCode = Sys (%0d)", gpr(11)[6:2]));
                check(gpr(11)[31] == 1'b1,      "not-taken delay slot: Cause.BD = 1");
            end
            14: begin
                check(exc_count == 0,           $sformatf("likely: no exception, the annulled SYSCALL did not run (%0d, Cause %08h)", exc_count, gpr(11)));
                check(gpr(12) == 32'd0,         $sformatf("likely: BEQL not taken annuls its slot (t4 = %08h)", gpr(12)));
                check(gpr(13) == 32'h77,        $sformatf("likely: the instruction after it runs (t5 = %08h)", gpr(13)));
                check(gpr(14) == 32'h88,        $sformatf("likely: BLEZL taken runs its slot (t6 = %08h)", gpr(14)));
                check(gpr(15) == 32'd0,         $sformatf("likely: BLEZL target reached (t7 = %08h)", gpr(15)));
                check(gpr(16) == 32'd0,         $sformatf("likely: BLTZALL not taken annuls its slot (s0 = %08h)", gpr(16)));
                check(gpr(17) == 32'h22,        $sformatf("likely: the instruction after it runs (s1 = %08h)", gpr(17)));
                check(gpr(31) == 32'hBFC0_0024, $sformatf("likely: BLTZALL links when not taken (ra = %08h)", gpr(31)));
            end
            15: begin
                check(exc_count == 1,           $sformatf("tlbs: one exception (%0d)", exc_count));
                check(gpr(11)[6:2] == 5'd3,     $sformatf("tlbs: ExcCode = TLBS (%0d)", gpr(11)[6:2]));
                check(gpr(10) == 32'h0000_0100, $sformatf("tlbs: BadVAddr = 0x100 (%08h)", gpr(10)));
                check(dbus_count == 0,          $sformatf("tlbs: the store makes no data-bus access (%0d)", dbus_count));
            end
            16: begin
                check(exc_count == 1,           $sformatf("lwc1 CU1=0: one exception (%0d)", exc_count));
                check(gpr(11)[6:2] == 5'd11,    $sformatf("lwc1 CU1=0: ExcCode = CpU (%0d)", gpr(11)[6:2]));
                check(gpr(11)[29:28] == 2'd1,   $sformatf("lwc1 CU1=0: Cause.CE = 1 (%0d)", gpr(11)[29:28]));
                check(gpr(9)  == 32'hBFC0_0004, $sformatf("lwc1 CU1=0: EPC = its PC (%08h)", gpr(9)));
                check(dbus_count == 0,          $sformatf("lwc1 CU1=0: no data-bus access (%0d)", dbus_count));
            end
            17: begin
                check(exc_count == 1,           $sformatf("cop2: one exception (%0d)", exc_count));
                check(gpr(11)[6:2] == 5'd11,    $sformatf("cop2: ExcCode = CpU (%0d)", gpr(11)[6:2]));
                check(gpr(11)[29:28] == 2'd2,   $sformatf("cop2: Cause.CE = 2 (%0d)", gpr(11)[29:28]));
            end
            18: begin
                check(exc_count == 1,           $sformatf("user kseg0 load: one exception (%0d)", exc_count));
                check(gpr(11)[6:2] == 5'd4,     $sformatf("user kseg0 load: ExcCode = AdEL (%0d)", gpr(11)[6:2]));
                check(gpr(9)  == 32'h0000_0104, $sformatf("user kseg0 load: EPC = the load, in user space (%08h)", gpr(9)));
                check(gpr(10) == 32'h8000_0000, $sformatf("user kseg0 load: BadVAddr = 0x80000000 (%08h)", gpr(10)));
                check(dbus_count == 0,          $sformatf("user kseg0 load: no data-bus access (%0d)", dbus_count));
            end
            19: begin
                check(exc_count == 1,           $sformatf("user mfc0: one exception (%0d)", exc_count));
                check(gpr(11)[6:2] == 5'd11,    $sformatf("user mfc0: ExcCode = CpU (%0d)", gpr(11)[6:2]));
                check(gpr(11)[29:28] == 2'd0,   $sformatf("user mfc0: Cause.CE = 0 (%0d)", gpr(11)[29:28]));
                check(gpr(9)  == 32'h0000_0100, $sformatf("user mfc0: EPC = the MFC0 (%08h)", gpr(9)));
            end
            20: begin
                check(exc_count == 1,           $sformatf("misaligned fetch: one exception (%0d)", exc_count));
                check(gpr(11)[6:2] == 5'd4,     $sformatf("misaligned fetch: ExcCode = AdEL (%0d)", gpr(11)[6:2]));
                check(gpr(9)  == 32'hBFC0_0102, $sformatf("misaligned fetch: EPC = the target (%08h)", gpr(9)));
                check(gpr(10) == 32'hBFC0_0102, $sformatf("misaligned fetch: BadVAddr = the target (%08h)", gpr(10)));
                check(gpr(11)[31] == 1'b0,      "misaligned fetch: Cause.BD = 0");
            end
            21: begin
                check(exc_count == 1,           $sformatf("mtc1 CU1=0: one exception (%0d)", exc_count));
                check(gpr(11)[6:2] == 5'd11,    $sformatf("mtc1 CU1=0: ExcCode = CpU (%0d)", gpr(11)[6:2]));
                check(gpr(11)[29:28] == 2'd1,   $sformatf("mtc1 CU1=0: Cause.CE = 1 (%0d)", gpr(11)[29:28]));
                check(u_dut.u_coprocessor_1.fpr[1] != 32'h3F80_0000, $sformatf("mtc1 CU1=0: $f1 not written (%08h)", u_dut.u_coprocessor_1.fpr[1]));
            end
            22: begin
                check(gpr(17)[0] == 1'b0,       $sformatf("no FPU: Config1.FP = 0 (Config1 %08h)", gpr(17)));
                check(exc_count == 1,           $sformatf("no FPU: MTC1 with CU1 set takes one exception (%0d)", exc_count));
                check(gpr(11)[6:2] == 5'd11,    $sformatf("no FPU: ExcCode = CpU (%0d)", gpr(11)[6:2]));
                check(gpr(11)[29:28] == 2'd1,   $sformatf("no FPU: Cause.CE = 1 (%0d)", gpr(11)[29:28]));
                check(gpr(9)  == 32'hBFC0_0014, $sformatf("no FPU: EPC = the MTC1 (%08h)", gpr(9)));
            end
            24: begin
                check(exc_count == 0,           $sformatf("cvt: no exception (%0d taken, Cause %08h)", exc_count, gpr(11)));
                check(gpr(10) == 32'hC0E0_0000, $sformatf("cvt.s.w: -7 -> -7.0, mfc1 right behind it (%08h)", gpr(10)));
                check(gpr(17) == 32'd3,         $sformatf("cvt.w.s: 3.14159 -> 3 (%08h)", gpr(17)));
                check(gpr(19) == 32'hFFFF_FFFE, $sformatf("cvt.w.s: -2.5 -> -2, tie to even (%08h)", gpr(19)));
                check(gpr(21) == 32'h4F00_0000, $sformatf("cvt.s.w: 0x7FFFFFFF -> 0x4F000000, round to nearest (%08h)", gpr(21)));
                check(gpr(22) == 32'h0000_1004, $sformatf("cvt.s.w: FCSR Cause.I and Flags.I only, no flags from the MUL.S slot (%08h)", gpr(22)));
                check(gpr(24) == 32'h7FFF_FFFF, $sformatf("cvt.w.s: 1.0e10 saturates to 0x7FFFFFFF (%08h)", gpr(24)));
                check(gpr(25) == 32'h0001_0044, $sformatf("cvt.w.s: FCSR Cause.V only, Flags.V and the earlier Flags.I (%08h)", gpr(25)));
                check(gpr(5)  == 32'd4,         $sformatf("cvt.w.s: 3.14159 -> 4 toward +inf (%08h)", gpr(5)));
                check(gpr(7)  == 32'h3FB5_04F4, $sformatf("sqrt.s: sqrt(2) toward +inf (%08h)", gpr(7)));
                check(gpr(2)  == 32'h3FB5_04F3, $sformatf("sqrt.s: sqrt(2) to nearest (%08h)", gpr(2)));
                check(gpr(3)  == 32'h0000_1004, $sformatf("sqrt.s: FCSR Cause.I and Flags.I only (%08h)", gpr(3)));
                check(fp_hold_cycles == 8 * 24, $sformatf("cvt/sqrt: 8 operations held in EX for 24 cycles plus their last (%0d)", fp_hold_cycles));
            end
            25: begin
                check(exc_count == 1,           $sformatf("unimp: one exception taken (%0d)", exc_count));
                check(gpr(11)[6:2] == 5'd15,    $sformatf("unimp: ExcCode = FPE (%0d)", gpr(11)[6:2]));
                check(gpr(9)  == 32'hBFC0_0014, $sformatf("unimp: EPC = the CVT.D.S (%08h)", gpr(9)));
                check(u_dut.u_coprocessor_1.fcsr == 32'h0002_0000, $sformatf("unimp: FCSR = Cause.E only (%08h)", u_dut.u_coprocessor_1.fcsr));
                check(u_dut.u_coprocessor_1.fpr[2] == 32'h0, $sformatf("unimp: $f2 not written (%08h)", u_dut.u_coprocessor_1.fpr[2]));
                check(gpr(5)  == 32'h0,         $sformatf("unimp: next instruction does not run (a1 = %08h)", gpr(5)));
                check(fp_hold_cycles == 0,      $sformatf("unimp: no FPU stall (%0d)", fp_hold_cycles));
            end
            26: begin
                check(exc_count == 1,           $sformatf("trap: one exception taken (%0d)", exc_count));
                check(gpr(11)[6:2] == 5'd15,    $sformatf("trap: ExcCode = FPE (%0d)", gpr(11)[6:2]));
                check(gpr(9)  == 32'hBFC0_001C, $sformatf("trap: EPC = the SQRT.S (%08h)", gpr(9)));
                check(u_dut.u_coprocessor_1.fcsr == 32'h0001_0800, $sformatf("trap: FCSR = Cause.V and Enable.V, Flags.V not set (%08h)", u_dut.u_coprocessor_1.fcsr));
                check(u_dut.u_coprocessor_1.fpr[2] == 32'h0, $sformatf("trap: $f2 not written (%08h)", u_dut.u_coprocessor_1.fpr[2]));
                check(gpr(5)  == 32'h0,         $sformatf("trap: next instruction does not run (a1 = %08h)", gpr(5)));
                check(fp_hold_cycles == 24,     $sformatf("trap: the SQRT.S held in EX for its latency first (%0d)", fp_hold_cycles));
            end
            27: begin
                check(exc_count == 1,           $sformatf("ctxsw: one exception taken (%0d)", exc_count));
                check(gpr(16)[6:2] == 5'd11,    $sformatf("ctxsw: ExcCode = CpU (%0d)", gpr(16)[6:2]));
                check(gpr(16)[29:28] == 2'd1,   $sformatf("ctxsw: Cause.CE = 1 (%0d)", gpr(16)[29:28]));
                check(gpr(9)  == 32'hBFC0_0038, $sformatf("ctxsw: EPC = the ADD.S (%08h)", gpr(9)));
                check(dmem[0] == 32'h4040_0000, $sformatf("ctxsw: thread A $f1 = 3.0 saved (%08h)", dmem[0]));
                check(dmem[1] == 32'h40A0_0000, $sformatf("ctxsw: thread A $f2 = 5.0 saved (%08h)", dmem[1]));
                check(dmem[2] == 32'h0000_0040, $sformatf("ctxsw: thread A FCSR = Flags.V saved (%08h)", dmem[2]));
                check(gpr(11) == 32'h3F80_0001, $sformatf("ctxsw: ADD.S on B's state, 1.0 + 2^-24 toward +inf (%08h)", gpr(11)));
                check(gpr(12) == 32'h0000_1006, $sformatf("ctxsw: FCSR = B's RM, Cause.I, Flags.I only (%08h)", gpr(12)));
                check(gpr(6)  == 32'h66,        $sformatf("ctxsw: thread B continues (a2 = %08h)", gpr(6)));
                check(fp_hold_cycles == 24,     $sformatf("ctxsw: the ADD.S ran once, after the switch (%0d)", fp_hold_cycles));
            end
            28: begin
                automatic logic [31:0] f [32];
                foreach (f[i]) f[i] = u_dut.u_coprocessor_1.fpr[i];
                check(exc_count == 0,           $sformatf("fpu ops: no exception (%0d taken, Cause %08h)", exc_count, gpr(11)));
                check(f[3] == 32'd2,            $sformatf("round.w.s: 2.5 -> 2, ties to even despite RM = +inf (%08h)", f[3]));
                check(f[4] == 32'hFFFF_FFFE,    $sformatf("trunc.w.s: -2.75 -> -2 (%08h)", f[4]));
                check(f[5] == 32'd3,            $sformatf("ceil.w.s: 2.5 -> 3 (%08h)", f[5]));
                check(f[6] == 32'hFFFF_FFFD,    $sformatf("floor.w.s: -2.75 -> -3 (%08h)", f[6]));
                check(gpr(16) == 32'h0000_1006, $sformatf("round..floor: FCSR = Cause.I, Flags.I, RM kept (%08h)", gpr(16)));
                check(f[7]  == 32'h4020_0000,   $sformatf("movt.s cc1 (FCC1 = 1): moves (%08h)", f[7]));
                check(f[8]  == 32'h3F80_0000,   $sformatf("movf.s cc1 (FCC1 = 1): does not move (%08h)", f[8]));
                check(f[9]  == 32'h4020_0000,   $sformatf("movf.s cc0 (FCC0 = 0): moves (%08h)", f[9]));
                check(f[10] == 32'hC030_0000,   $sformatf("movz.s rt = zero: moves (%08h)", f[10]));
                check(f[11] == 32'h3F80_0000,   $sformatf("movn.s rt = zero: does not move (%08h)", f[11]));
                check(f[12] == 32'hC030_0000,   $sformatf("movn.s rt = 5 forwarded from EX: moves (%08h)", f[12]));
                check(f[13] == 32'h3F80_0000,   $sformatf("movz.s rt = 5 forwarded from WB: does not move (%08h)", f[13]));
                check(f[14] == 32'h3F80_0000,   $sformatf("movn.s rt = 0 forwarded from EX: does not move (%08h)", f[14]));
                // C.EQ.S writes Cause (no exception: Cause.I from the FLOOR.W.S goes); the moves leave FCSR alone
                check(gpr(17) == 32'h0200_0006, $sformatf("moves: FCSR unchanged but FCC1 and the compare's Cause (%08h)", gpr(17)));
                check(f[16] == 32'h7FFF_FFFF,   $sformatf("floor.w.s 3.0e9: saturates (%08h)", f[16]));
                check(gpr(18) == 32'h0201_0046, $sformatf("floor.w.s 3.0e9: Cause = V, Flags V | I (%08h)", gpr(18)));
                check(fp_hold_cycles == 5 * 24, $sformatf("round..floor: 5 operations held in EX like CVT.W.S (%0d)", fp_hold_cycles));
                check(gpr(19) == 32'h1234_5678, $sformatf("FR = 0: mfhc1 $f20 reads $f21 (%08h)", gpr(19)));
                check(gpr(20) == 32'h2440_0000, $sformatf("Status reads FR = 1 back (%08h)", gpr(20)));
                check(gpr(21) == 32'h9ABC_DEF0, $sformatf("FR = 1: mfhc1 $f20 reads its high lane (%08h)", gpr(21)));
                check(u_dut.u_coprocessor_1.fpr_hi[20] == 32'h9ABC_DEF0, $sformatf("FR = 1: mthc1 wrote $f20's high lane (%08h)", u_dut.u_coprocessor_1.fpr_hi[20]));
                check(gpr(22) == 32'h1234_5678 && u_dut.u_coprocessor_1.fpr_hi[21] == 32'h0,
                      $sformatf("FR = 0: mthc1 $f20 wrote $f21, no high lane (%08h, hi %08h)", gpr(22), u_dut.u_coprocessor_1.fpr_hi[21]));
                check(gpr(23) == 32'h0051_0000, $sformatf("FIR = F64 | W | S (%08h)", gpr(23)));
            end
            30: begin
                check(gpr(12) == 32'h0080_0000, $sformatf("cmp: C.UEQ.S of a quiet NaN sets FCC0, no V (%08h)", gpr(12)));
                check(gpr(13) == 32'h0001_0040, $sformatf("cmp: C.LT.S of a quiet NaN: Cause.V, Flags.V, FCC0 clear (%08h)", gpr(13)));
                check(gpr(14) == 32'h0081_0040, $sformatf("cmp: C.UEQ.S of a signalling NaN: FCC0, Cause.V, Flags.V (%08h)", gpr(14)));
                check(exc_count == 1,           $sformatf("cmp: one exception taken (%0d)", exc_count));
                check(gpr(11)[6:2] == 5'd15,    $sformatf("cmp: ExcCode = FPE (%0d)", gpr(11)[6:2]));
                check(gpr(9)  == 32'hBFC0_0060, $sformatf("cmp: EPC = the trapping C.UEQ.S (%08h)", gpr(9)));
                check(u_dut.u_coprocessor_1.fcsr == 32'h0001_0800, $sformatf("cmp: FCSR = Cause.V and Enable.V; Flags and FCC0 unchanged (%08h)", u_dut.u_coprocessor_1.fcsr));
                check(gpr(5)  == 32'h0,         $sformatf("cmp: next instruction does not run (a1 = %08h)", gpr(5)));
            end
            31: begin
                automatic logic [31:0] f [32];
                foreach (f[i]) f[i] = u_dut.u_coprocessor_1.fpr[i];
                check(f[4] == 32'h7F80_0001,    $sformatf("abs.s of a quiet NaN: sign cleared (%08h)", f[4]));
                check(f[5] == 32'h7F80_0001,    $sformatf("neg.s of a quiet NaN: sign flipped (%08h)", f[5]));
                check(gpr(12) == 32'h0,         $sformatf("abs/neg.s of a quiet NaN: no V, Cause.I cleared (%08h)", gpr(12)));
                check(f[6] == 32'h7FBF_FFFF,    $sformatf("neg.s of a signalling NaN: the default NaN (%08h)", f[6]));
                check(gpr(13) == 32'h0001_0040, $sformatf("neg.s of a signalling NaN: Cause.V, Flags.V (%08h)", gpr(13)));
                check(exc_count == 1,           $sformatf("sign: one exception taken (%0d)", exc_count));
                check(gpr(11)[6:2] == 5'd15,    $sformatf("sign: ExcCode = FPE (%0d)", gpr(11)[6:2]));
                check(gpr(9)  == 32'hBFC0_0050, $sformatf("sign: EPC = the trapping ABS.S (%08h)", gpr(9)));
                check(f[7] == 32'h0,            $sformatf("sign: the trapping ABS.S leaves $f7 (%08h)", f[7]));
                check(u_dut.u_coprocessor_1.fcsr == 32'h0001_0800, $sformatf("sign: FCSR = Cause.V and Enable.V; Flags unchanged (%08h)", u_dut.u_coprocessor_1.fcsr));
                check(gpr(5)  == 32'h0,         $sformatf("sign: next instruction does not run (a1 = %08h)", gpr(5)));
            end
            32: begin
                check(gpr(19) == (FULL ? 32'h30 : 32'h20), $sformatf("vec int: Config3.VInt = 1 (%08h)", gpr(19)));
                check(gpr(21) == 32'h8000_0000, $sformatf("vec int: Config2.M = 1 (%08h)", gpr(21)));
                check(gpr(20) == 32'hFC00_0040, $sformatf("vec int: IntCtl IPTI = IPPCI = 7, VS = 2 (%08h)", gpr(20)));
                check(gpr(16) == 32'h241,       $sformatf("vec int: SW1 entered EBase + 0x240 (s0 = %08h)", gpr(16)));
                check(gpr(11)[9:8] == 2'b10 && gpr(11)[6:2] == 5'd0,
                                                $sformatf("vec int: first Cause has IP1, ExcCode Int (%08h)", gpr(11)));
                check(gpr(17) == 32'h282,       $sformatf("vec int: HW0 entered EBase + 0x280 (s1 = %08h)", gpr(17)));
                check(gpr(10)[10] && gpr(10)[23] && gpr(10)[6:2] == 5'd0,
                                                $sformatf("vec int: second Cause has IP2, IV, ExcCode Int (%08h)", gpr(10)));
                check(gpr(9) >= 32'hBFC0_0030 && gpr(9) <= 32'hBFC0_0050 && gpr(12) >= 32'hBFC0_0030 && gpr(12) <= 32'hBFC0_0050,
                                                $sformatf("vec int: both EPCs in the main program (%08h, %08h)", gpr(9), gpr(12)));
                check(gpr(18) == 32'h0,         $sformatf("vec int: 0x180 and 0x200 vectors did not run (s2 = %08h)", gpr(18)));
                check(exc_count == 2,           $sformatf("vec int: two exceptions taken (%0d)", exc_count));
            end
            33: begin
                check(gpr(21) == 32'd1,         $sformatf("nmi: one NMI for a line held high (%0d)", gpr(21)));
                check(gpr(17) == 32'h0048_0004, $sformatf("nmi: Status = BEV | NMI | ERL with IE = 0 (%08h)", gpr(17)));
                check(gpr(18) == 32'hBFC0_003C || gpr(18) == 32'hBFC0_0040,
                                                $sformatf("nmi: ErrorEPC in the loop (%08h)", gpr(18)));
                check(gpr(19)[6:2] == 5'd0 && !gpr(19)[31], $sformatf("nmi: Cause untouched (%08h)", gpr(19)));
                check(gpr(16) >= 32'd20,        $sformatf("nmi: ERET resumed the loop (s0 = %0d)", gpr(16)));
                check(gpr(13) == 32'h5A,        $sformatf("soft reset: handler ran (t5 = %08h)", gpr(13)));
                check(gpr(20) == 32'h0050_0004, $sformatf("soft reset: Status = BEV | SR | ERL (%08h)", gpr(20)));
                check(gpr(22) == 32'hBFC0_003C || gpr(22) == 32'hBFC0_0040,
                                                $sformatf("soft reset: ErrorEPC in the loop (%08h)", gpr(22)));
                check(gpr(11)[2:0] == 3'd3,     $sformatf("soft reset: Config.K0 back to 3 (Config %08h)", gpr(11)));
                check(gpr(12)[4] == 1'b0,       $sformatf("soft reset: PerfCtl0.IE cleared (%08h)", gpr(12)));
                check(gpr(23) == 32'd1,         $sformatf("boot path ran once (%0d)", gpr(23)));
                check(gpr(14) == 32'h0,         $sformatf("no other vector ran (t6 = %08h)", gpr(14)));
                check(exc_count == 2,           $sformatf("nmi + soft reset: two entries (%0d)", exc_count));
            end
            34: begin
                check(sleep_cycles >= 20,       $sformatf("nmi wait: WAIT slept with IE = 0 (%0d cycles)", sleep_cycles));
                check(gpr(21) == 32'd1,         $sformatf("nmi wait: NMI taken (%0d)", gpr(21)));
                check(gpr(18) == 32'hBFC0_0030, $sformatf("nmi wait: ErrorEPC = the instruction after WAIT (%08h)", gpr(18)));
                check(gpr(17) == 32'h0048_0004, $sformatf("nmi wait: Status = BEV | NMI | ERL (%08h)", gpr(17)));
                check(gpr(16) == 32'h77,        $sformatf("nmi wait: ERET resumed after WAIT (s0 = %08h)", gpr(16)));
                check(gpr(14) == 32'h0,         $sformatf("nmi wait: no other vector ran (t6 = %08h)", gpr(14)));
                check(exc_count == 1,           $sformatf("nmi wait: one entry (%0d)", exc_count));
            end
            35: begin
                check(exc_count == 2,           $sformatf("srs: two exceptions taken (%0d)", exc_count));
                check(sgpr(2, 9)  == 32'h100,   $sformatf("srs: RDPGPR in set 2 reads set 0 s0 (%08h)", sgpr(2, 9)));
                check(sgpr(2, 10) == 32'h101,   $sformatf("srs: the RDPGPR result forwards to the next instruction (%08h)", sgpr(2, 10)));
                check(sgpr(2, 16) == 32'h222,   $sformatf("srs: set 2 s0 written in the handler (%08h)", sgpr(2, 16)));
                check(srs_d1 >= 1 && srs_d2 >= 1, $sformatf("srs: a reader ran 1 and 2 behind a WRPGPR (%0d, %0d)", srs_d1, srs_d2));
                check(sgpr(2, 11) == 32'h0,     $sformatf("srs: WRPGPR to set 0 not forwarded into set 2 (%08h)", sgpr(2, 11)));
                check(sgpr(2, 25) == 32'h0,     $sformatf("srs: nor bypassed in the register file 2 behind (%08h)", sgpr(2, 25)));
                check(sgpr(2, 12) == 32'h222,   $sformatf("srs: RDPGPR reads what WRPGPR wrote in set 0 (%08h)", sgpr(2, 12)));
                check(sgpr(1, 18) == 32'h101,   $sformatf("srs: WRPGPR right after MTC0 SRSCtl writes set 1 (%08h)", sgpr(1, 18)));
                check(sgpr(2, 13) == 32'h101,   $sformatf("srs: RDPGPR reads set 1 back (%08h)", sgpr(2, 13)));
                check(sgpr(2, 14) == 32'h100,   $sformatf("srs: RDPGPR right after MTC0 SRSCtl reads set 0 (%08h)", sgpr(2, 14)));
                check(gpr(9) == 32'h0 && gpr(10) == 32'h0 && gpr(12) == 32'h0,
                                                $sformatf("srs: the handler wrote no set 0 temporaries (%08h %08h %08h)", gpr(9), gpr(10), gpr(12)));
                check(gpr(16) == 32'h100,       $sformatf("srs: set 0 s0 survives the handler (%08h)", gpr(16)));
                check(gpr(17) == 32'h222,       $sformatf("srs: set 0 s1 = the WRPGPR value (%08h)", gpr(17)));
                check(gpr(19) == 32'h222 && gpr(20) == 32'h100,
                                                $sformatf("srs: after ERET the code runs in set 0 (s3 %08h, s4 %08h)", gpr(19), gpr(20)));
                check(sgpr(3, 9) == 32'h222,    $sformatf("srs: vectored interrupt in set SSV0 = 3 reads set 0 (%08h)", sgpr(3, 9)));
                check(sgpr(3, 10) == 32'h0C00_2003, $sformatf("srs: SRSCtl in the interrupt: HSS 3, ESS 2, PSS 0, CSS 3 (%08h)", sgpr(3, 10)));
                check(gpr(21) == 32'h0C00_2000, $sformatf("srs: SRSCtl after ERET: CSS 0 (%08h)", gpr(21)));
                check(gpr(23) == 32'h100 && gpr(24) == 32'h100,
                                                $sformatf("srs: WRPGPR with PSS = CSS moves and forwards (%08h, %08h)", gpr(23), gpr(24)));
                check(gpr(22) == 32'd1,         $sformatf("srs: program finished (%0d)", gpr(22)));
            end
            36: begin
                check(exc_count == 2,           $sformatf("srs one set: two exceptions taken (%0d)", exc_count));
                check(gpr(10) == 32'h0,         $sformatf("srs one set: SRSCtl reads 0 in the interrupt (%08h)", gpr(10)));
                check(gpr(21) == 32'h0,         $sformatf("srs one set: SRSCtl reads 0 (%08h)", gpr(21)));
                check(gpr(11) == 32'h222,       $sformatf("srs one set: WRPGPR is a move that forwards (%08h)", gpr(11)));
                check(gpr(12) == 32'h222 && gpr(13) == 32'h101 && gpr(14) == 32'h222,
                                                $sformatf("srs one set: RDPGPR reads the one set (%08h %08h %08h)", gpr(12), gpr(13), gpr(14)));
                check(gpr(18) == 32'h101,       $sformatf("srs one set: WRPGPR wrote s2 (%08h)", gpr(18)));
                check(gpr(25) == 32'h222,       $sformatf("srs one set: WRPGPR reaches a reader 2 behind (%08h)", gpr(25)));
                check(gpr(16) == 32'h222 && gpr(17) == 32'h222 && gpr(19) == 32'h222 && gpr(20) == 32'h222,
                                                $sformatf("srs one set: handler and main share registers (%08h %08h %08h %08h)",
                                                          gpr(16), gpr(17), gpr(19), gpr(20)));
                check(gpr(9) == 32'h222,        $sformatf("srs one set: interrupt RDPGPR reads s3 (%08h)", gpr(9)));
                check(gpr(23) == 32'h222 && gpr(24) == 32'h222,
                                                $sformatf("srs one set: WRPGPR / forward at the end (%08h, %08h)", gpr(23), gpr(24)));
                check(gpr(22) == 32'd1,         $sformatf("srs one set: program finished (%0d)", gpr(22)));
            end
            38: begin
                check(gpr(4) != 32'h0,          $sformatf("hwr user: RDHWR CC with HWREna.CC reads Count (%08h)", gpr(4)));
                check(exc_count == 1 && gpr(11)[6:2] == 5'd10 && gpr(9) == 32'h0000_0104,
                                                $sformatf("hwr user: RDHWR CPUNum without HWREna.CPUNum is RI at 0x104 (%0d, Cause %08h, EPC %08h)", exc_count, gpr(11), gpr(9)));
                check(gpr(5) == 32'h0 && gpr(6) == 32'h0, $sformatf("hwr user: no write, no fall-through (%08h %08h)", gpr(5), gpr(6)));
            end
            39: begin
                check(gpr(16) == 32'd5,         $sformatf("hwr kernel: CPUNum = CORE_ID 5 (%08h)", gpr(16)));
                check(gpr(17) == 32'd16,        $sformatf("hwr kernel: SYNCI_Step = the smaller line, 16 (%08h)", gpr(17)));
                check(gpr(18) != 32'h0 && (gpr(20) - gpr(18)) inside {[32'd1:32'd4]},
                                                $sformatf("hwr kernel: CC reads Count, rising (%08h then %08h)", gpr(18), gpr(20)));
                check(gpr(19) == 32'd1,         $sformatf("hwr kernel: CCRes = 1 (%08h)", gpr(19)));
                check(gpr(21) == 32'hF,         $sformatf("hwr kernel: HWREna keeps bits 3:0 (%08h)", gpr(21)));
                check(exc_count == 1 && gpr(11)[6:2] == 5'd10 && gpr(9) == 32'hBFC0_0024 && gpr(12) == 32'h0,
                                                $sformatf("hwr kernel: RDHWR 4 is RI (%0d, Cause %08h, EPC %08h)", exc_count, gpr(11), gpr(9)));
            end
            40: begin
                check(exc_count == 0,           $sformatf("hwr cu0: no exception (%0d, Cause %08h)", exc_count, gpr(11)));
                check(gpr(5) == 32'd5 && gpr(4) != 32'h0 && gpr(6) == 32'h77,
                                                $sformatf("hwr cu0: user RDHWR with CU0 reads CPUNum 5 and CC (%08h %08h %08h)", gpr(5), gpr(4), gpr(6)));
            end
            45: begin
                check(gpr(16) == 32'h0201_0000, $sformatf("ejtag: Debug at reset: CountDM, Ver 2 (NoDCR = 0: the DCR is built) (%08h)", gpr(16)));
                check(gpr(17)[1],               $sformatf("ejtag: Config1.EP = 1 (%08h)", gpr(17)));
                check(gpr(18) == 32'h1234,      $sformatf("ejtag: DESAVE holds a write (%08h)", gpr(18)));
                check(dmem[32] == 32'h4201_0002 && dmem[33] == 32'hBFC0_0034,
                                                $sformatf("ejtag: SDBBP: DM, DBp, DEPC = the SDBBP (%08h %08h)", dmem[32], dmem[33]));
                check(gpr(21) == 32'h0040_0000 && gpr(22) == 32'h0,
                                                $sformatf("ejtag: in debug mode Status and EPC are untouched (%08h %08h)", gpr(21), gpr(22)));
                check(dmem[34] == 32'h4201_1002, $sformatf("ejtag: misaligned load in debug mode: DExcCode AdEL (%08h)", dmem[34]));
                check(dmem[35] == 32'h4201_2402, $sformatf("ejtag: SDBBP in debug mode: DExcCode Bp (%08h)", dmem[35]));
                check(gpr(3) == 32'h0,          $sformatf("ejtag: BadVAddr untouched by the debug mode AdEL (%08h)", gpr(3)));
                check(gpr(15) == gpr(24) && gpr(25) != gpr(28),
                                                $sformatf("ejtag: Count stops with CountDM = 0, runs with 1 (%0d %0d, %0d %0d)", gpr(15), gpr(24), gpr(25), gpr(28)));
                check(gpr(19) == 32'd1 && !u_dut.cp0_debug_dm,
                                                $sformatf("ejtag: DERET returns past the SDBBP and leaves debug mode (%0d)", gpr(19)));
                check(gpr(11)[6:2] == 5'd10 && gpr(9) == 32'hBFC0_0040 && gpr(20) == 32'd1,
                                                $sformatf("ejtag: DERET outside debug mode is RI (Cause %08h, EPC+4 %08h)", gpr(11), gpr(9)));
                check(exc_count == 4 && gpr(2) == 32'd1, $sformatf("ejtag: four exceptions, finished (%0d, %0d)", exc_count, gpr(2)));
            end
            46: begin : sstep_checks
                logic [31:0] depc [10];
                depc = '{32'hBFC0_0018, 32'hBFC0_0020, 32'hBFC0_002C, 32'hBFC0_0030, 32'hBFC0_0380,
                         32'hBFC0_0384, 32'hBFC0_0388, 32'hBFC0_038C, 32'hBFC0_0390, 32'hBFC0_0034};
                check(exc_count == 11 && gpr(2) == 32'd1, $sformatf("sstep: SDBBP, nine steps and a SYSCALL, finished (%0d, %0d)", exc_count, gpr(2)));
                for (int i = 0; i < 10; i++)
                    check(dmem[32 + 2*i] == ((i == 0) ? 32'h4201_0002 : 32'h4201_0101) && dmem[33 + 2*i] == depc[i],
                          $sformatf("sstep: entry %0d: Debug %08h, DEPC %08h (%08h %08h)", i,
                                    (i == 0) ? 32'h4201_0002 : 32'h4201_0101, depc[i], dmem[32 + 2*i], dmem[33 + 2*i]));
                check(gpr(16) == 32'd1 && gpr(17) == 32'd1 && gpr(18) == 32'd0,
                                                $sformatf("sstep: the branch ran its delay slot, skipped the next (%0d %0d %0d)", gpr(16), gpr(17), gpr(18)));
                check(gpr(19) == 32'h1122_3344 && (dbus_count - dwr_count) == 1,
                                                $sformatf("sstep: the load ran once, no read before its step (%08h, %0d reads)", gpr(19), dbus_count - dwr_count));
                check(gpr(20) == 32'd1,         $sformatf("sstep: ERET returned past the SYSCALL (%0d)", gpr(20)));
            end
            47: begin
                check(exc_count == 2 && dint_a && dint_b && dint_c,
                                                $sformatf("dint: two debug interrupts; the edge in debug mode is ignored (%0d)", exc_count));
                check(dmem[32] == 32'h4201_0020 && dmem[33] >= 32'hBFC0_000C && dmem[33] <= 32'hBFC0_0018,
                                                $sformatf("dint: in the loop: DM, DINT, DEPC in the loop (%08h %08h)", dmem[32], dmem[33]));
                check(dmem[34] == 32'h4201_0020 && dmem[35] == 32'hBFC0_0024 && dmem[36] == 32'h1122_3344,
                                                $sformatf("dint: WAIT ends, DEPC = the instruction after it (%08h %08h)", dmem[34], dmem[35]));
                check(gpr(16) == 32'd40 && gpr(17) == 32'd1 && gpr(18) == 32'd1 && gpr(2) == 32'd1,
                                                $sformatf("dint: the program ran on to the end (%0d %0d %0d %0d)", gpr(16), gpr(17), gpr(18), gpr(2)));
            end
            49: begin : m16_alu
                logic [31:0] want [32];
                want = '{32'd107, 32'd93, 32'd97, 32'hFFFF_FFF9, 32'h700, 32'hFFFF_FFFC, 32'h0FFF_FFFF, 32'hFFFF_FFF9,
                         32'hFFFF_FFF8, 32'd4, 32'h57, 32'h6B, 32'd1, 32'd0, 32'd1, 32'd0,
                         32'h63, 32'hFFFF_FFF0, 32'hF9, 32'hFFFF_8000, 32'hFFF9, 32'd700, 32'd14, 32'd2,
                         32'd32, 32'hFFFF_FFFC, 32'hFFFF_FFAA, 32'h88, 32'hFFFF_8899, 32'hAABB, 32'h8899_AABB, 32'hA000_01B8};
                foreach (want[i])
                    check(dmem[i] == want[i], $sformatf("mips16 alu: result %0d = %08h (%08h)", i, want[i], dmem[i]));
                check(dmem[32] == 32'h33 && dmem[34] == 32'h1122_3355 && dmem[35] == 32'h0077_3344 && dmem[36] == 32'd7,
                      $sformatf("mips16 alu: SWSP/LWSP, SB, SH, MOV32R/MOVR32 (%08h %08h %08h %08h)", dmem[32], dmem[34], dmem[35], dmem[36]));
                check(dmem[46] == 32'hBFC0_0028 && dmem[47] == 32'h33,
                      $sformatf("mips16 alu: ADJSP, SWRASP stores the JALX link (%08h %08h)", dmem[46], dmem[47]));
                check(exc_count == 0 && gpr(2) == 32'd1 && gpr(29) == 32'hA000_01C0,
                      $sformatf("mips16 alu: JR $31 returns to MIPS32, sp restored (%0d %0d %08h)", exc_count, gpr(2), gpr(29)));
                check(gpr(18)[2], $sformatf("mips16: Config1.CA = 1 (%08h)", gpr(18)));
            end
            50: begin : m16_branch
                logic [31:0] want [9];
                want = '{32'd115, 32'd115, 32'd9, 32'd9, 32'h11, 32'h114, 32'h23, 32'h43, 32'h43};
                foreach (want[i])
                    check(dmem[i] == want[i], $sformatf("mips16 branch: result %0d = %08h (%08h)", i, want[i], dmem[i]));
                check(dmem[15] == 32'h1122_3344, $sformatf("mips16 branch: no wrong branch (%08h)", dmem[15]));
                check(exc_count == 0 && gpr(2) == 32'd1 && gpr(29) == 32'hA000_01C0,
                      $sformatf("mips16 branch: JR $31 returns to MIPS32 (%0d %0d %08h)", exc_count, gpr(2), gpr(29)));
            end
            51: begin : m16_exc
                logic [31:0] epc [7];
                logic [4:0]  code [7];
                logic        bd [7];
                epc  = '{32'hBFC0_0603, 32'hBFC0_0607, 32'hBFC0_060B, 32'hBFC0_0611, 32'hBFC0_0615, 32'hBFC0_061F, 32'hBFC0_0802};
                code = '{5'd9, 5'd10, 5'd4, 5'd9, 5'd9, 5'd9, 5'd4};
                bd   = '{1'b0, 1'b0, 1'b0, 1'b0, 1'b1, 1'b1, 1'b0};
                check(exc_count == 7, $sformatf("mips16 exc: seven exceptions (%0d)", exc_count));
                for (int i = 0; i < 7; i++)
                    check(dmem[32 + 3*i][6:2] == code[i] && dmem[32 + 3*i][31] == bd[i] && dmem[33 + 3*i] == epc[i],
                          $sformatf("mips16 exc %0d: ExcCode %0d BD %0d EPC %08h (Cause %08h EPC %08h)",
                                    i + 1, code[i], bd[i], epc[i], dmem[32 + 3*i], dmem[33 + 3*i]));
                check(dmem[40] == 32'hA000_0102, $sformatf("mips16 exc: LW AdEL BadVAddr (%08h)", dmem[40]));
                check(dmem[52] == 32'hBFC0_0802, $sformatf("mips16 exc: MIPS32 fetch AdEL BadVAddr (%08h)", dmem[52]));
                check(dmem[0] == 32'h42 && dmem[1] == 32'd1 && dmem[2] == 32'd2 && dmem[15] == 32'h1122_3344,
                      $sformatf("mips16 exc: ERET resumes MIPS16e each time (%08h %08h %08h %08h)", dmem[0], dmem[1], dmem[2], dmem[15]));
                check(gpr(2) == 32'd1, $sformatf("mips16 exc: the program ran to the end (%0d)", gpr(2)));
            end
            52: begin : no_m16
                check(exc_count == 1 && dmem[32][6:2] == 5'd10 && dmem[33] == 32'hBFC0_0020,
                      $sformatf("no mips16: JALX is RI (%0d, %08h %08h)", exc_count, dmem[32], dmem[33]));
                check(!gpr(18)[2] && gpr(2) == 32'd1, $sformatf("no mips16: Config1.CA = 0 (%08h)", gpr(18)));
            end
            53: begin : m16_be
                logic [31:0] want [9];
                want = '{32'd115, 32'd115, 32'd9, 32'd9, 32'h11, 32'h114, 32'h23, 32'h43, 32'h43};
                foreach (want[i])
                    check(dmem[i] == want[i], $sformatf("mips16 be: result %0d = %08h (%08h)", i, want[i], dmem[i]));
                check(dmem[15] == 32'h1122_3344, $sformatf("mips16 be: no wrong branch (%08h)", dmem[15]));
                check(exc_count == 0 && gpr(2) == 32'd1 && gpr(29) == 32'hA000_01C0,
                      $sformatf("mips16 be: JR $31 returns to MIPS32 (%0d %0d %08h)", exc_count, gpr(2), gpr(29)));
            end
            54: begin : m16_ext
                logic [31:0] want [25];
                want = '{32'hBFC0_04E8, 32'h1234_5678, 32'hBFC0_0E18, 32'h9ABC_DEF0, 32'h0000_BEEF, 32'hEEF0_0000, 32'hFFFF_F778, 32'h0077_7800,
                         32'h0000_C2D7, 32'h0000_8457, 32'h0000_0001, 32'h0000_0001, 32'h0000_D0E3, 32'h8899_AABB, 32'hFFFF_FFAA, 32'h0000_8899,
                         32'h0000_0088, 32'hFFFF_8899, 32'h0000_C2D7, 32'hA000_01B4, 32'h0000_0011, 32'h0000_0022, 32'h0000_0033, 32'hBFC0_04BC,
                         32'hBFC0_04C8};
                foreach (want[i])
                    check(dmem[i] == want[i], $sformatf("mips16 extend: result %0d = %08h (%08h)", i, want[i], dmem[i]));
                check(dmem[35] == 32'h1122_5A44 && dmem[36] == 32'h005A_3344,
                      $sformatf("mips16 extend: extended SB, SH (%08h %08h)", dmem[35], dmem[36]));
                check(dmem[46] == 32'h0000_C2D7 && dmem[47] == 32'hBFC0_003C,
                      $sformatf("mips16 extend: extended SWSP, SWRASP (%08h %08h)", dmem[46], dmem[47]));
                check(exc_count == 2 && dmem[52][6:2] == 5'd10 && !dmem[52][31] && dmem[53] == 32'hBFC0_04D1,
                      $sformatf("mips16 extend: EXTEND + RR is RI, EPC = the EXTEND (%0d, %08h %08h)", exc_count, dmem[52], dmem[53]));
                check(dmem[55][6:2] == 5'd4 && dmem[56] == 32'hBFC0_04DD && dmem[57] == 32'hA000_022D,
                      $sformatf("mips16 extend: misaligned extended LW: AdEL, EPC = the EXTEND (%08h %08h %08h)", dmem[55], dmem[56], dmem[57]));
                check(gpr(2) == 32'd1 && gpr(29) == 32'hA000_01C0,
                      $sformatf("mips16 extend: the program ran to the end (%0d %08h)", gpr(2), gpr(29)));
            end
            55: begin : m16_save
                check(exc_count == 1 && dmem[32][6:2] == 5'd23 && dmem[33] == 32'hBFC0_0601,
                      $sformatf("mips16 save: Watch inside SAVE, EPC = the SAVE (%0d, %08h %08h)", exc_count, dmem[32], dmem[33]));
                check(dmem[48] == 32'hA0 && dmem[49] == 32'hA1 && dmem[47] == 32'hBFC0_0068 && dmem[46] == 32'h52
                      && dmem[45] == 32'h51 && dmem[44] == 32'hA000_0100 && dmem[43] == 32'hA3,
                      $sformatf("mips16 save: the frame (%08h %08h | %08h %08h %08h %08h %08h)",
                                dmem[48], dmem[49], dmem[47], dmem[46], dmem[45], dmem[44], dmem[43]));
                check(dmem[0] == 32'hA000_01A0, $sformatf("mips16 save: sp moved down once by 32 (%08h)", dmem[0]));
                check(dmem[1] == 32'h51 && dmem[2] == 32'h52 && dmem[3] == 32'hBFC0_0068 && dmem[4] == 32'hA3 && dmem[5] == 32'hA000_01C0,
                      $sformatf("mips16 restore: $17 $18 $31 $7 sp (%08h %08h %08h %08h %08h)", dmem[1], dmem[2], dmem[3], dmem[4], dmem[5]));
                check(gpr(2) == 32'd1, $sformatf("mips16 save: the program ran to the end (%0d)", gpr(2)));
            end
            56: begin : m16_svrs
                logic [31:0] want [19];
                want = '{32'h51, 32'h52, 32'h53, 32'h54, 32'h55, 32'h56, 32'h57, 32'h5E, 32'hBFC0_0068, 32'hA000_01C0,
                         32'h51, 32'hBFC0_0068, 32'hA0, 32'hA1, 32'hA2, 32'hA3, 32'hA000_01A0, 32'h1122_3344, 32'hA000_0140};
                foreach (want[i])
                    check(dmem[i] == want[i], $sformatf("mips16 save/restore: result %0d = %08h (%08h)", i, want[i], dmem[i]));
                check(dmem[48] == 32'hA0 && dmem[49] == 32'hA1 && dmem[50] == 32'hA2 && dmem[51] == 32'hA3,
                      $sformatf("mips16 save: four arguments at sp (%08h %08h %08h %08h)", dmem[48], dmem[49], dmem[50], dmem[51]));
                check(dmem[38] == 32'hA000_0100 && dmem[39] == 32'h51 && dmem[40] == 32'h52 && dmem[41] == 32'h53
                      && dmem[42] == 32'h54 && dmem[43] == 32'h55,
                      $sformatf("mips16 save: $16 $17 $18 $19 $20 $21 in order (%08h %08h %08h %08h %08h %08h)",
                                dmem[38], dmem[39], dmem[40], dmem[41], dmem[42], dmem[43]));
                check(dmem[44] == 32'hA0 && dmem[45] == 32'hA1 && dmem[46] == 32'hA2 && dmem[47] == 32'hA3,
                      $sformatf("mips16 save: static $7..$4 downward (%08h %08h %08h %08h)", dmem[47], dmem[46], dmem[45], dmem[44]));
                check(dmem[37] == 32'h1122_3344, $sformatf("mips16 save: wrong-path SAVEs store nothing (%08h)", dmem[37]));
                check(exc_count == 1 && dmem[28][6:2] == 5'd10 && dmem[28][31] && dmem[29] == 32'hBFC0_0695,
                      $sformatf("mips16 save: in a JR delay slot, RI with BD (%0d, %08h %08h)", exc_count, dmem[28], dmem[29]));
                check(gpr(2) == 32'd1, $sformatf("mips16 save: the program ran to the end (%0d)", gpr(2)));
            end
            57: begin : m16_sstep
                logic [31:0] depc [8];
                depc = '{32'hBFC0_0020, 32'hBFC0_0601, 32'hBFC0_0603, 32'hBFC0_0605,
                         32'hBFC0_0607, 32'hBFC0_0609, 32'hBFC0_060B, 32'hBFC0_002C};
                foreach (depc[i])
                    check(dmem[32 + i] == depc[i], $sformatf("mips16 sstep: entry %0d DEPC = %08h (%08h)", i, depc[i], dmem[32 + i]));
                check(dmem[40] == 32'h1122_3344, $sformatf("mips16 sstep: no ninth entry (%08h)", dmem[40]));
                check(dmem[0] == 32'h51 && gpr(2) == 32'd1 && gpr(29) == 32'hA000_01C0,
                      $sformatf("mips16 sstep: RESTORE reloaded $17, the program ran on (%08h %0d %08h)", dmem[0], gpr(2), gpr(29)));
            end
            58: begin : m16_gcc
                logic [31:0] want [14];
                want = '{32'h0000_0037, 32'h09c0_f789, 32'h01df_5e76, 32'hffff_ffc6, 32'h0000_001d, 32'h0000_005c, 32'h0000_0006, 32'h0000_0064, 32'h0000_000b, 32'h0000_005b, 32'hbeef_dead, 32'h04c2_9b94, 32'hffff_adad, 32'h0000_600d};
                foreach (want[i])
                    check(dmem[i] == want[i], $sformatf("mips16 gcc: OUT[%0d] = %08h (%08h)", i, want[i], dmem[i]));
                check(exc_count == 0 && gpr(2) == 32'd1 && gpr(23) == 32'd0,
                      $sformatf("mips16 gcc: test_main returned 0 to MIPS32 (%0d %0d %08h)", exc_count, gpr(2), gpr(23)));
            end
            59: begin : ej_ibrk
                check(dmem[32] == 32'h4201_0002 && dmem[33] == 32'hBFC0_002C,
                                                $sformatf("ibrk: SDBBP: Debug NoDCR = 0, DBp (%08h %08h)", dmem[32], dmem[33]));
                check(dmem[34] == 32'h0003_001A, $sformatf("ibrk: DCR: DB, IB, INTE, NMIE, SRE (%08h)", dmem[34]));
                check(dmem[35] == 32'h4400_0000, $sformatf("ibrk: IBS: ASIDsup, BCN = 4 (%08h)", dmem[35]));
                check(dmem[36] == 32'hBFC0_0038 && dmem[37] == 32'h4,
                                                $sformatf("ibrk: IBA0 and IBC1 read back (%08h %08h)", dmem[36], dmem[37]));
                check(dmem[38] == 32'h4201_0010 && dmem[39] == 32'hBFC0_0038,
                                                $sformatf("ibrk: DIB at the store, DEPC = it (%08h %08h)", dmem[38], dmem[39]));
                check(dmem[40] == 32'h0000_AAAA, $sformatf("ibrk: the store waited for DIB (%08h)", dmem[40]));
                check(dmem[41] == 32'h4400_0003 && dmem[42] == 32'h4400_0000,
                                                $sformatf("ibrk: IBS.BS = breakpoint and triggerpoint, then cleared (%08h %08h)", dmem[41], dmem[42]));
                check(dmem[43] == 32'hC201_0010 && dmem[44] == 32'hBFC0_0040,
                                                $sformatf("ibrk: DIB in a delay slot: DBD, DEPC = the branch (%08h %08h)", dmem[43], dmem[44]));
                check(dmem[45] == 32'h4201_0010 && dmem[46] == 32'hBFC0_0060 && dmem[47] == 32'h4400_0009,
                                                $sformatf("ibrk: masked address, ASID match at the SYSCALL; the wrong ASID took nothing: BS = 0 (the delay slot) and 3 (%08h %08h %08h)", dmem[45], dmem[46], dmem[47]));
                check(dmem[48] == 32'h0003_000A, $sformatf("ibrk: DCR.INTE written to 0 (%08h)", dmem[48]));
                check(dmem[16][6:2] == 5'd8 && dmem[17] == 32'hBFC0_0060,
                                                $sformatf("ibrk: the SYSCALL ran after DERET (%08h %08h)", dmem[16], dmem[17]));
                check(dmem[18][6:2] == 5'd2 && dmem[19] == 32'hBFC0_0064 && dmem[20] == 32'hFF30_0000,
                                                $sformatf("ibrk: outside debug mode 0xFF30_0000 is kseg3: TLB refill (%08h %08h %08h)", dmem[18], dmem[19], dmem[20]));
                check(dmem[49] == 32'h4201_0002 && dmem[50] == 32'hBFC0_0088,
                                                $sformatf("ibrk: SDBBP 1 (%08h %08h)", dmem[49], dmem[50]));
                check(dmem[51] == 32'h5201_0802 && dmem[52] == 32'hBFC0_0088,
                                                $sformatf("ibrk: LSNM = 1: the load went to kseg3, a debug mode TLBL (%08h %08h)", dmem[51], dmem[52]));
                check(dmem[21][6:2] == 5'd0 && dmem[21][8] && dmem[22] == 32'hBFC0_008C,
                                                $sformatf("ibrk: INTE = 0 held the interrupt until after SDBBP 1 (%08h %08h)", dmem[21], dmem[22]));
                check(gpr(16) == 32'd2 && dmem[0] == 32'd2 && gpr(17) == 32'd7 && gpr(18) == 32'd9 && gpr(19) == 32'd6,
                                                $sformatf("ibrk: the breakpointed instructions ran after DERET (%0d %0d %0d %0d %0d)", gpr(16), dmem[0], gpr(17), gpr(18), gpr(19)));
                check(gpr(20) == 32'd2 && gpr(21) == 32'd1 && gpr(3) == 32'd0 && gpr(2) == 32'd1,
                                                $sformatf("ibrk: finished (%0d %0d %08h %0d)", gpr(20), gpr(21), gpr(3), gpr(2)));
                check(exc_count == 9,           $sformatf("ibrk: six debug entries and three exceptions (%0d)", exc_count));
            end
            60: begin : ej_nmie
                check(dmem[32] == 32'h4201_0002 && dmem[34] == 32'h0003_001A,
                                                $sformatf("nmie: SDBBP; DCR at reset (%08h %08h)", dmem[32], dmem[34]));
                check(dmem[35] == 32'h4200_0000, $sformatf("nmie: IBS.BCN = 2 with EJTAG_IBRK = 2 (%08h)", dmem[35]));
                check(dmem[36] == 32'h1234 && dmem[37] == 32'h0,
                                                $sformatf("nmie: IBA1 is built, IBA2 is not (%08h %08h)", dmem[36], dmem[37]));
                check(gpr(16) == 32'd30,        $sformatf("nmie: NMIE = 0 held the NMI through the loop (s0 = %0d)", gpr(16)));
                check(dmem[40] == 32'h0003_0016, $sformatf("nmie: DCR.NMIP = 1 while NMIE = 0 (%08h)", dmem[40]));
                check(dmem[0] == 32'hBFC0_0050 && gpr(21) == 32'd1 && gpr(2) == 32'd1,
                                                $sformatf("nmie: the NMI was taken right after DERET (ErrorEPC %08h, %0d %0d)", dmem[0], gpr(21), gpr(2)));
                check(exc_count == 3,           $sformatf("nmie: two debug entries and one NMI (%0d)", exc_count));
            end
            61: begin : ej_m16
                check(dmem[32] == 32'h4201_0002 && dmem[33] == 32'hBFC0_0020,
                                                $sformatf("ib m16: SDBBP in MIPS32 code (%08h %08h)", dmem[32], dmem[33]));
                check(dmem[34] == 32'h4201_0010 && dmem[35] == 32'hBFC0_0605,
                                                $sformatf("ib m16: DIB at the MIPS16e instruction, DEPC bit 0 = 1 (%08h %08h)", dmem[34], dmem[35]));
                check(dmem[36] == 32'h4400_0001, $sformatf("ib m16: IBS: breakpoint 0 only; bit 0 = 0 did not match MIPS16e code (%08h)", dmem[36]));
                check(gpr(5) == 32'd5 && gpr(6) == 32'd7,
                                                $sformatf("ib m16: DERET resumed in MIPS16e mode (%0d %0d)", gpr(5), gpr(6)));
                check(dmem[37] == 32'h4201_0002 && dmem[38] == 32'hBFC0_002C,
                                                $sformatf("ib m16: SDBBP back in MIPS32 code (%08h %08h)", dmem[37], dmem[38]));
                check(dmem[41] == 32'h4201_0010 && dmem[42] == 32'hBFC0_0702,
                                                $sformatf("ib m16: DIB, not AdEL, at a misaligned fetch (%08h %08h)", dmem[41], dmem[42]));
                check(dmem[43] == dmem[39] && dmem[44] == dmem[40],
                                                $sformatf("ib m16: BadVAddr and Cause untouched (%08h %08h, %08h %08h)", dmem[39], dmem[43], dmem[40], dmem[44]));
                check(dmem[45] == 32'h4400_0001, $sformatf("ib m16: IBS.BS0 for the faulting fetch (%08h)", dmem[45]));
                check(gpr(2) == 32'd1 && exc_count == 4,
                                                $sformatf("ib m16: four debug entries, then done (%0d %0d)", gpr(2), exc_count));
            end
            62: begin : ej_dbrk
                check(dmem[32] == 32'h42010002 && dmem[33] == 32'h00344200,
                      $sformatf("db: E1 SDBBP, config A: Debug, {DEPC, DBS} (%08h %08h)", dmem[32], dmem[33]));
                check(dmem[34] == 32'h42010008 && dmem[35] == 32'h00384201,
                      $sformatf("db: E2 DDBS, store address only: Debug, {DEPC, DBS} (%08h %08h)", dmem[34], dmem[35]));
                check(dmem[36] == 32'h42010004 && dmem[37] == 32'h003C4201,
                      $sformatf("db: E3 DDBL, load address only: Debug, {DEPC, DBS} (%08h %08h)", dmem[36], dmem[37]));
                check(dmem[38] == 32'h42010008 && dmem[39] == 32'h004C4202,
                      $sformatf("db: E4 DDBS, store value: Debug, {DEPC, DBS} (%08h %08h)", dmem[38], dmem[39]));
                check(dmem[40] == 32'h42010002 && dmem[41] == 32'h00544200,
                      $sformatf("db: E5 SDBBP, config B (no BS from a mismatched value or NoLB): Debug, {DEPC, DBS} (%08h %08h)", dmem[40], dmem[41]));
                check(dmem[42] == 32'h42010008 && dmem[43] == 32'h005C4201,
                      $sformatf("db: E6 DDBS, byte lane 3 (BAI ignores 0-2): Debug, {DEPC, DBS} (%08h %08h)", dmem[42], dmem[43]));
                check(dmem[44] == 32'h42010004 && dmem[45] == 32'h00604202,
                      $sformatf("db: E7 DDBL, load value in lane 2: Debug, {DEPC, DBS} (%08h %08h)", dmem[44], dmem[45]));
                check(dmem[46] == 32'h42010004 && dmem[47] == 32'h00644202,
                      $sformatf("db: E8 DDBL, byte load value: Debug, {DEPC, DBS} (%08h %08h)", dmem[46], dmem[47]));
                check(dmem[48] == 32'h42010004 && dmem[49] == 32'h00684202,
                      $sformatf("db: E9 DDBL, no lane compared: address only: Debug, {DEPC, DBS} (%08h %08h)", dmem[48], dmem[49]));
                check(dmem[50] == 32'h42010008 && dmem[51] == 32'h00704202,
                      $sformatf("db: E10 DDBS, byte store value in lane 2: Debug, {DEPC, DBS} (%08h %08h)", dmem[50], dmem[51]));
                check(dmem[52] == 32'hC2010008 && dmem[53] == 32'h00744201,
                      $sformatf("db: E11 DDBS in a delay slot (DBD, DEPC = the branch): Debug, {DEPC, DBS} (%08h %08h)", dmem[52], dmem[53]));
                check(dmem[54] == 32'h42010002 && dmem[55] == 32'h00804200,
                      $sformatf("db: E12 SDBBP, config C: Debug, {DEPC, DBS} (%08h %08h)", dmem[54], dmem[55]));
                check(dmem[56] == 32'h42010008 && dmem[57] == 32'h00884202,
                      $sformatf("db: E13 DDBS, address under DBM: Debug, {DEPC, DBS} (%08h %08h)", dmem[56], dmem[57]));
                check(dmem[58] == 32'h42010002 && dmem[59] == 32'h00904200,
                      $sformatf("db: E14 SDBBP, config D (no BS from an ASID mismatch or NoLB): Debug, {DEPC, DBS} (%08h %08h)", dmem[58], dmem[59]));
                check(dmem[60] == 32'h42010004 && dmem[61] == 32'h00984201,
                      $sformatf("db: E15 DDBL, address only, after a NoSB store: Debug, {DEPC, DBS} (%08h %08h)", dmem[60], dmem[61]));
                check(dmem[62] == 32'h42010002 && dmem[63] == 32'h009C4200,
                      $sformatf("db: E16 SDBBP, done: Debug, {DEPC, DBS} (%08h %08h)", dmem[62], dmem[63]));
                check(dmem[24] == 32'h1111_2211, $sformatf("db: the broken stores were not written, the ignored byte was (%08h)", dmem[24]));
                check(dmem[16] == 32'h2222_2222 && dmem[17] == 32'h2222_2222 && dmem[18] == 32'h12AB_3456 && dmem[19] == 32'h4444_4444,
                      $sformatf("db: memory (%08h %08h %08h %08h)", dmem[16], dmem[17], dmem[18], dmem[19]));
                check(gpr(9) == 32'h4444_4444 && gpr(11) == 32'h2222_2222 && gpr(12) == 32'h3333_3333 && gpr(13) == 32'h7777 && gpr(14) == 32'h6666,
                      $sformatf("db: the broken loads wrote no register (%08h %08h %08h %08h %08h)", gpr(9), gpr(11), gpr(12), gpr(13), gpr(14)));
                check(drd14_count == 5, $sformatf("db: a load break that compares no value makes no bus read (%0d reads)", drd14_count));
                check(gpr(2) == 32'd1 && exc_count == 16, $sformatf("db: sixteen debug entries, then done (%0d %0d)", gpr(2), exc_count));
            end
            63: begin : ej_dbrk_be
                check(dmem[32] == 32'h4201_0002 && dmem[33] == 32'hBFC0_0028 && dmem[34] == 32'h4100_0000,
                      $sformatf("db be: SDBBP; DBS: BCN = 1 (%08h %08h %08h)", dmem[32], dmem[33], dmem[34]));
                check(dmem[35] == 32'h2003_001A, $sformatf("db be: DCR: ENM, DB, IB (%08h)", dmem[35]));
                check(dmem[36] == 32'h0000_0000, $sformatf("db be: DBA1 is not built (%08h)", dmem[36]));
                check(dmem[37] == 32'h4201_0004 && dmem[38] == 32'hBFC0_0030 && dmem[39] == 32'h4100_0001,
                      $sformatf("db be: DDBL, the byte at 0x143 is lane 0 (%08h %08h %08h)", dmem[37], dmem[38], dmem[39]));
                check(dmem[40] == 32'h4201_0004 && dmem[41] == 32'hBFC0_0034 && dmem[42] == 32'h4100_0001,
                      $sformatf("db be: DDBL, a word load's lane 0 (%08h %08h %08h)", dmem[40], dmem[41], dmem[42]));
                check(dmem[43] == 32'h4201_0008 && dmem[44] == 32'hBFC0_0048 && dmem[45] == 32'h4100_0001,
                      $sformatf("db be: DDBS, a byte store's lane 0 (%08h %08h %08h)", dmem[43], dmem[44], dmem[45]));
                check(dmem[46] == 32'h4201_0002 && dmem[47] == 32'hBFC0_004C && dmem[48] == 32'h4100_0000,
                      $sformatf("db be: SDBBP, no other match (%08h %08h %08h)", dmem[46], dmem[47], dmem[48]));
                check(gpr(11) == 32'hAB && gpr(12) == 32'hABCD_EF22 && gpr(13) == 32'h7777 && gpr(14) == 32'h6666,
                      $sformatf("db be: registers (%08h %08h %08h %08h)", gpr(11), gpr(12), gpr(13), gpr(14)));
                check(dmem[16] == 32'hABCD_EF22 && gpr(2) == 32'd1 && exc_count == 5,
                      $sformatf("db be: D0, five debug entries (%08h %0d %0d)", dmem[16], gpr(2), exc_count));
            end
            48: begin
                check(exc_count == 2 && dmem[32][6:2] == 5'd10 && dmem[33][6:2] == 5'd10,
                                                $sformatf("no ejtag: SDBBP and DERET are RI (%0d, %08h %08h)", exc_count, dmem[32], dmem[33]));
                check(gpr(16) == 32'h0 && !gpr(17)[1] && gpr(2) == 32'd1,
                                                $sformatf("no ejtag: Debug reads 0, Config1.EP = 0 (%08h %08h)", gpr(16), gpr(17)));
            end
            43, 44: begin : be_checks
                automatic string nm = (TEST == 43) ? "be" : "be strobes";
                logic [31:0] lwl [4], lwr [4], swl [4], swr [4];
                lwl = '{32'h8899_AABB, 32'h99AA_BB04, 32'hAABB_0304, 32'hBB02_0304};
                lwr = '{32'h0102_0388, 32'h0102_8899, 32'h0188_99AA, 32'h8899_AABB};
                swl = '{32'hCAFE_BABE, 32'h11CA_FEBA, 32'h1122_CAFE, 32'h1122_33CA};
                swr = '{32'hBE22_3344, 32'hBABE_3344, 32'hFEBA_BE44, 32'hCAFE_BABE};
                check(exc_count == 0 && gpr(2) == 32'd1, $sformatf("%s: no exception, finished (%0d, %0d)", nm, exc_count, gpr(2)));
                check(gpr(23)[15],              $sformatf("%s: Config.BE = 1 (%08h)", nm, gpr(23)));
                check(gpr(16) == 32'h11 && gpr(17) == 32'h44,
                                                $sformatf("%s: LBU of byte 0 and 3 reads the MSB and LSB (%08h %08h)", nm, gpr(16), gpr(17)));
                check(gpr(18) == 32'hFFFF_FF88 && gpr(19) == 32'hFFFF_AABB && gpr(20) == 32'h8899 && gpr(21) == 32'h8899_AABB,
                                                $sformatf("%s: LB, LH at 2, LHU at 0, LW (%08h %08h %08h %08h)", nm, gpr(18), gpr(19), gpr(20), gpr(21)));
                check(dmem[2] == 32'h5522_3344 && dmem[3] == 32'h1122_6677,
                                                $sformatf("%s: SB at 0, SH at 2 (%08h %08h)", nm, dmem[2], dmem[3]));
                check(gpr(22) == 32'h99AA_BB55, $sformatf("%s: LWL/LWR pair reads the word at 0x105 (%08h)", nm, gpr(22)));
                check(dmem[4] == 32'h11CA_FEBA && dmem[5] == 32'hBE22_3344,
                                                $sformatf("%s: SWL/SWR pair writes the word at 0x111 (%08h %08h)", nm, dmem[4], dmem[5]));
                for (int k = 0; k < 4; k++) begin
                    check(dmem[16 + k] == lwl[k], $sformatf("%s: LWL offset %0d: %08h (%08h)", nm, k, lwl[k], dmem[16 + k]));
                    check(dmem[20 + k] == lwr[k], $sformatf("%s: LWR offset %0d: %08h (%08h)", nm, k, lwr[k], dmem[20 + k]));
                    check(dmem[8 + k]  == swl[k], $sformatf("%s: SWL offset %0d: %08h (%08h)", nm, k, swl[k], dmem[8 + k]));
                    check(dmem[12 + k] == swr[k], $sformatf("%s: SWR offset %0d: %08h (%08h)", nm, k, swr[k], dmem[12 + k]));
                end
            end
            42: begin : watch_checks
                logic [31:0] whi [6];
                logic [31:0] epc [6];
                whi = '{32'h4000_0002, 32'h4000_0001, 32'h4000_0019, 32'h0005_0002, 32'h4000_0004, 32'h4000_0002};
                epc = '{32'hBFC0_002C, 32'hBFC0_0044, 32'hBFC0_0060, 32'hBFC0_0088, 32'hBFC0_00A8, 32'hBFC0_00EC};
                check(exc_count == 6 && gpr(2) == 32'd1, $sformatf("watch: six Watch exceptions, finished (%0d, %0d)", exc_count, gpr(2)));
                for (int i = 0; i < 6; i++)
                    check(dmem[32 + 3*i][6:2] == 5'd23 && (dmem[32 + 3*i][22] == (i == 5)) && !dmem[32 + 3*i][31]
                          && dmem[33 + 3*i] == whi[i] && dmem[34 + 3*i] == epc[i],
                          $sformatf("watch %0d: ExcCode 23, WP only when deferred, WatchHi %08h, EPC %08h (Cause %08h, WatchHi %08h, EPC %08h)",
                                    i + 1, whi[i], epc[i], dmem[32 + 3*i], dmem[33 + 3*i], dmem[34 + 3*i]));
                check(gpr(16) == 32'h0 && gpr(19) == 32'h0, $sformatf("watch: watched loads write nothing (%08h %08h)", gpr(16), gpr(19)));
                check(dmem[5] == 32'h1122_3344 && dmem[6] == 32'h1122_3344, $sformatf("watch: watched stores write nothing (%08h %08h)", dmem[5], dmem[6]));
                check(gpr(17) == 32'h1122_3344 && dmem[8] == 32'h77 && gpr(18) == 32'h1122_3344,
                                                $sformatf("watch: no match for a load with W only, outside the mask, or another ASID (%08h %08h %08h)", gpr(17), dmem[8], gpr(18)));
                check(gpr(20) == 32'h0,         $sformatf("watch: the watched fetch did not execute (%08h)", gpr(20)));
                check(dmem[9] == 32'h77 && gpr(12) == 32'h77 && gpr(21)[22],
                                                $sformatf("watch: with EXL the store and load happen and set Cause.WP (%08h %08h Cause %08h)", dmem[9], gpr(12), gpr(21)));
                check(gpr(22) == 32'h4000_0002, $sformatf("watch: writing 1 to W clears W only (%08h)", gpr(22)));
                check(gpr(23)[3],               $sformatf("watch: Config1.WR (%08h)", gpr(23)));
                check(gpr(13) == 32'h0 && !gpr(3)[22], $sformatf("watch: the deferred Watch was taken at the next instruction, WP clear (%08h, Cause %08h)", gpr(13), gpr(3)));
            end
            41: begin
                check(gpr(17) == 32'h10 && gpr(19) == 32'h12,
                                                $sformatf("lladdr: physical 0x104 and 0x120 (kseg1, kseg0) read 0x10, 0x12 (%08h %08h)", gpr(17), gpr(19)));
                check(gpr(9) == 32'd1 && dmem[8] == 32'h55, $sformatf("lladdr: LL then SC succeeds (%0d, mem %08h)", gpr(9), dmem[8]));
                check(gpr(10) == 32'd0 && gpr(21) == 32'h1122_3344 && dmem[2] == 32'h1122_3344,
                                                $sformatf("lladdr: ERET between LL and SC: the SC fails, no write (%0d, %08h, %08h)", gpr(10), gpr(21), dmem[2]));
                check(gpr(22) == 32'h10,        $sformatf("lladdr: MTC0 LLAddr ignored, last LL at 0x108 (%08h)", gpr(22)));
                check(exc_count == 1 && gpr(23) == 32'd1, $sformatf("lladdr: one SYSCALL, finished (%0d, %0d)", exc_count, gpr(23)));
            end
            37: begin
                check(exc_count == 3 && eic_acks == 3, $sformatf("eic: three interrupts taken and acknowledged (%0d, %0d)", exc_count, eic_acks));
                check(gpr(14) == 32'h0,         $sformatf("eic: the general vector did not run (%08h)", gpr(14)));
                check(sgpr(1, 13)[15:10] == 6'd9 && sgpr(1, 13)[6:2] == 5'd0,
                                                $sformatf("eic: A's Cause shows RIPL 9, ExcCode Int (%08h)", sgpr(1, 13)));
                check(sgpr(1, 27) == 32'h0C04_0001,
                                                $sformatf("eic: A runs in set 1: HSS 3, EICSS 1, PSS 0, CSS 1 (SRSCtl %08h)", sgpr(1, 27)));
                check(sgpr(2, 9) == 32'hB && sgpr(2, 10) == 32'h0C08_0042,
                                                $sformatf("eic: B nests in A: EICSS 2, PSS 1, CSS 2 (SRSCtl %08h)", sgpr(2, 10)));
                check(sgpr(1, 12) == 32'hB,     $sformatf("eic: B wrote A's set through WRPGPR before A went on (%08h)", sgpr(1, 12)));
                check(sgpr(1, 9) == 32'hA1 && sgpr(1, 10) == 32'hA2,
                                                $sformatf("eic: after B's ERET, A runs on in set 1 (%08h, %08h)", sgpr(1, 9), sgpr(1, 10)));
                check(eic_c_held > 0,           $sformatf("eic: C (RIPL 5) waited while A held IPL 9 (%0d cycles)", eic_c_held));
                check(sgpr(3, 10) == 32'hA1,    $sformatf("eic: C ran after A returned (read A's 0xA1 from set 0: %08h)", sgpr(3, 10)));
                check(sgpr(3, 11) == 32'h0C0C_0003 && sgpr(3, 12)[15:10] == 6'd5,
                                                $sformatf("eic: C: EICSS 3, PSS 0, CSS 3, RIPL 5 (SRSCtl %08h, Cause %08h)", sgpr(3, 11), sgpr(3, 12)));
                check(gpr(9) == 32'h0 && gpr(10) == 32'h0 && gpr(13) == 32'h0,
                                                $sformatf("eic: no handler wrote set 0 temporaries (%08h %08h %08h)", gpr(9), gpr(10), gpr(13)));
                check(gpr(18) == 32'hA1 && gpr(17) == 32'd1 && gpr(22) == 32'd1,
                                                $sformatf("eic: main finished in set 0 (s2 %08h, s1 %0d, s6 %0d)", gpr(18), gpr(17), gpr(22)));
            end
            29: begin
                check(exc_count == 0,           $sformatf("no FPU: no exception (%0d)", exc_count));
                check(gpr(18) == 32'h2040_0000, $sformatf("no FPU: Status.FR stays 0 (%08h)", gpr(18)));
            end
            23: begin
                check(gpr(17)[0] == 1'b1,       $sformatf("FPU: Config1.FP = 1 (Config1 %08h)", gpr(17)));
                check(exc_count == 0,           $sformatf("FPU: MTC1 with CU1 set, no exception (%0d)", exc_count));
                check(u_dut.u_coprocessor_1.fpr[1] == 32'h3F80_0000, $sformatf("FPU: $f1 = 1.0 (%08h)", u_dut.u_coprocessor_1.fpr[1]));
                check(gpr(5) == 32'h77,         $sformatf("FPU: next instruction runs (a1 = %08h)", gpr(5)));
            end
            7: begin
                check(exc_count == 1,           $sformatf("break: one exception taken (%0d)", exc_count));
                check(gpr(9)  == 32'hBFC0_0000, $sformatf("break: EPC = BREAK PC (%08h)", gpr(9)));
                check(gpr(11)[6:2] == 5'd9,     $sformatf("break: ExcCode = Bp (%0d)", gpr(11)[6:2]));
            end
            default: begin
                check(exc_count == 0,           $sformatf("pref: no exception (%0d taken, Cause %08h)", exc_count, gpr(11)));
                check(dbus_count == 0,          $sformatf("pref: no data-bus access (%0d)", dbus_count));
                check(gpr(6) == 32'h55,         $sformatf("pref: hint register a2 not written (%08h)", gpr(6)));
                check(gpr(5) == 32'h77,         $sformatf("pref: next instruction runs (a1 = %08h)", gpr(5)));
            end
        endcase
        done = 1;
    end
endmodule

module mips32_1_exception_tb #(parameter bit FULL = 1'b0,           // every 4KEc option built
                               parameter bit MULTIPLY_PIPE = 1'b0,  // multiplies take four clocks
                               parameter bit ADDRESS_PIPE = 1'b0);  // loads and stores register their translation
    localparam int N = 64;
    logic [N-1:0] done;
    int           pass [N];
    int           fail [N];
    int           total_pass, total_fail;
    mips32_1_exception_env #(.TEST(0), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_fetch_miss (done[0], pass[0], fail[0]);
    mips32_1_exception_env #(.TEST(1), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_syscall    (done[1], pass[1], fail[1]);
    mips32_1_exception_env #(.TEST(2), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_syscall_bd (done[2], pass[2], fail[2]);
    mips32_1_exception_env #(.TEST(3), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_int_madd   (done[3], pass[3], fail[3]);
    mips32_1_exception_env #(.TEST(4), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_int_msub   (done[4], pass[4], fail[4]);
    mips32_1_exception_env #(.TEST(5), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_pref       (done[5], pass[5], fail[5]);
    mips32_1_exception_env #(.TEST(6), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_moves      (done[6], pass[6], fail[6]);
    mips32_1_exception_env #(.TEST(7), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_break      (done[7], pass[7], fail[7]);
    mips32_1_exception_env #(.TEST(8), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_divide     (done[8], pass[8], fail[8]);
    mips32_1_exception_env #(.TEST(9), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_int_div    (done[9], pass[9], fail[9]);
    mips32_1_exception_env #(.TEST(10), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_fpu_stall (done[10], pass[10], fail[10]);
    mips32_1_exception_env #(.TEST(11), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_swl_swr   (done[11], pass[11], fail[11]);
    mips32_1_exception_env #(.TEST(12), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_erl_reset (done[12], pass[12], fail[12]);
    mips32_1_exception_env #(.TEST(13), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_ds_nottaken (done[13], pass[13], fail[13]);
    mips32_1_exception_env #(.TEST(14), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_likely      (done[14], pass[14], fail[14]);
    mips32_1_exception_env #(.TEST(15), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_tlbs_nobus  (done[15], pass[15], fail[15]);
    mips32_1_exception_env #(.TEST(16), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_cpu_lwc1    (done[16], pass[16], fail[16]);
    mips32_1_exception_env #(.TEST(17), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_cpu_cop2    (done[17], pass[17], fail[17]);
    mips32_1_exception_env #(.TEST(18), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_user_kaddr  (done[18], pass[18], fail[18]);
    mips32_1_exception_env #(.TEST(19), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_user_cp0    (done[19], pass[19], fail[19]);
    mips32_1_exception_env #(.TEST(20), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_fetch_align (done[20], pass[20], fail[20]);
    mips32_1_exception_env #(.TEST(21), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_cpu_mtc1    (done[21], pass[21], fail[21]);
    mips32_1_exception_env #(.TEST(22), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_no_fpu      (done[22], pass[22], fail[22]);
    mips32_1_exception_env #(.TEST(23), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_fpu_cu1     (done[23], pass[23], fail[23]);
    mips32_1_exception_env #(.TEST(24), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_fpu_cvt     (done[24], pass[24], fail[24]);
    mips32_1_exception_env #(.TEST(25), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_fpu_unimp   (done[25], pass[25], fail[25]);
    mips32_1_exception_env #(.TEST(26), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_fpu_trap    (done[26], pass[26], fail[26]);
    mips32_1_exception_env #(.TEST(27), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_fpu_ctxsw   (done[27], pass[27], fail[27]);
    mips32_1_exception_env #(.TEST(28), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_fpu_ops     (done[28], pass[28], fail[28]);
    mips32_1_exception_env #(.TEST(29), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_no_fpu_fr   (done[29], pass[29], fail[29]);
    mips32_1_exception_env #(.TEST(30), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_fpu_cmp_nan (done[30], pass[30], fail[30]);
    mips32_1_exception_env #(.TEST(31), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_fpu_sign_nan (done[31], pass[31], fail[31]);
    mips32_1_exception_env #(.TEST(32), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_vec_int      (done[32], pass[32], fail[32]);
    mips32_1_exception_env #(.TEST(33), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_nmi_srst     (done[33], pass[33], fail[33]);
    mips32_1_exception_env #(.TEST(34), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_nmi_wait     (done[34], pass[34], fail[34]);
    mips32_1_exception_env #(.TEST(35), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_srs          (done[35], pass[35], fail[35]);
    // T36, T48 and T52 check that an option is absent: always on the plain core
    mips32_1_exception_env #(.TEST(36), .FULL(1'b0), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_srs_one      (done[36], pass[36], fail[36]);
    mips32_1_exception_env #(.TEST(37), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_eic          (done[37], pass[37], fail[37]);
    mips32_1_exception_env #(.TEST(38), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_hwr_user     (done[38], pass[38], fail[38]);
    mips32_1_exception_env #(.TEST(39), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_hwr_kernel   (done[39], pass[39], fail[39]);
    mips32_1_exception_env #(.TEST(40), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_hwr_cu0      (done[40], pass[40], fail[40]);
    mips32_1_exception_env #(.TEST(41), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_lladdr       (done[41], pass[41], fail[41]);
    mips32_1_exception_env #(.TEST(42), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_watch        (done[42], pass[42], fail[42]);
    mips32_1_exception_env #(.TEST(43), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_be           (done[43], pass[43], fail[43]);
    mips32_1_exception_env #(.TEST(44), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_be_strobes   (done[44], pass[44], fail[44]);
    mips32_1_exception_env #(.TEST(45), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_ejtag        (done[45], pass[45], fail[45]);
    mips32_1_exception_env #(.TEST(46), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_sstep        (done[46], pass[46], fail[46]);
    mips32_1_exception_env #(.TEST(47), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_dint         (done[47], pass[47], fail[47]);
    mips32_1_exception_env #(.TEST(48), .FULL(1'b0), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_no_ejtag     (done[48], pass[48], fail[48]);
    mips32_1_exception_env #(.TEST(49), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_m16_alu      (done[49], pass[49], fail[49]);
    mips32_1_exception_env #(.TEST(50), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_m16_branch   (done[50], pass[50], fail[50]);
    mips32_1_exception_env #(.TEST(51), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_m16_exc      (done[51], pass[51], fail[51]);
    mips32_1_exception_env #(.TEST(52), .FULL(1'b0), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_no_m16       (done[52], pass[52], fail[52]);
    mips32_1_exception_env #(.TEST(53), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_m16_be       (done[53], pass[53], fail[53]);
    mips32_1_exception_env #(.TEST(54), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_m16_ext      (done[54], pass[54], fail[54]);
    mips32_1_exception_env #(.TEST(55), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_m16_save     (done[55], pass[55], fail[55]);
    mips32_1_exception_env #(.TEST(56), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_m16_svrs     (done[56], pass[56], fail[56]);
    mips32_1_exception_env #(.TEST(57), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_m16_sstep    (done[57], pass[57], fail[57]);
    mips32_1_exception_env #(.TEST(58), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_m16_gcc      (done[58], pass[58], fail[58]);
    mips32_1_exception_env #(.TEST(59), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_ej_ibrk      (done[59], pass[59], fail[59]);
    mips32_1_exception_env #(.TEST(60), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_ej_nmie      (done[60], pass[60], fail[60]);
    mips32_1_exception_env #(.TEST(61), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_ej_m16       (done[61], pass[61], fail[61]);
    mips32_1_exception_env #(.TEST(62), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_ej_dbrk      (done[62], pass[62], fail[62]);
    mips32_1_exception_env #(.TEST(63), .FULL(FULL), .MULTIPLY_PIPE(MULTIPLY_PIPE), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_ej_dbrk_be   (done[63], pass[63], fail[63]);

    initial begin
        wait (&done);
        total_pass = 0;
        total_fail = 0;
        for (int t = 0; t < N; t++) begin
            total_pass += pass[t];
            total_fail += fail[t];
        end
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", total_pass, total_fail);
        if (total_fail == 0) $display("[TEST] PASSED");
        else $fatal(1, "mips32_1_exception_tb: checks failed");
        $finish;
    end
endmodule
`default_nettype wire
