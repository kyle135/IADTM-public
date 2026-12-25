// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// Real bus-backed integration regression for Gate 8's exception-entry (and, for RTE,
// return) mechanism, driven entirely by the CPU's own autonomous fetch/retire pipeline
// reading a single unified word-addressed memory image (same convention as
// mot_68000_gate7_tb.sv). Verifies the top-level's vector-select glue (mot_68000.sv's
// w_exc_vector mux), not just the mot_68000_stack_unit.sv EXCEPTION/RTR ops themselves
// (already directly unit-tested by mot_68000_stack_tb.sv): a real Line-A opcode ($A0xx)
// must trap through vector 10, a real Line-F opcode ($F0xx) through vector 11, a
// privileged MOVE USP attempted outside supervisor state through vector 8, a JMP to an
// odd (LSB=1) target through vector 3 (address error), a JMP to a real but unmapped/
// "poisoned" address through vector 2 (bus error, via a real address-decoded /BERR, not
// a forced signal), and a TRAP through vector 37 whose handler's real RTE pulls the
// pushed SR+PC back and returns exactly to the instruction after the trap -- each entry
// pushing the correct short-format frame and loading PC from the correct vector-table
// entry. As with mot_68000_gate7_tb.sv, only non-PC state (SSP, and SR's S bit for the
// privilege-violation phase) is ever poked directly.
module mot_68000_exception_tb;
    logic clk;
    logic rst_n;
    logic dtack_n;
    logic [2:0] ipl_n;
    logic berr_n;
    logic br_n;
    logic bgack_n;
    logic vpa_n;
    logic as_n;
    logic rd_wr_n;
    logic uds_n;
    logic lds_n;
    logic [23:1] adr;
    tri [15:0] dat;
    logic [2:0] fc;
    logic bg_n;
    logic e;
    logic vma_n;
    tri1 halt_n;                                   // /HALT pull-up
    logic [15:0] mem [0:32767];
    logic [31:0] line_f_saved_pc;                 // Address after the trapping Line-F opcode
    logic [31:0] priv_saved_pc;                   // Address after the trapping MOVE USP opcode

    localparam logic [31:0] STACK_BASE      = 32'h0000F000;
    localparam logic [31:0] LINE_A_PC       = 32'h00000400; // $A000: Line-A illegal opcode (reset PC)
    localparam logic [31:0] VECTOR10_TARGET = 32'h00001000; // Line-A's vector-10 handler
    localparam logic [31:0] VECTOR11_TARGET = 32'h00002000; // Line-F's vector-11 handler
    localparam logic [31:0] VECTOR8_TARGET  = 32'h00003000; // Privilege violation's vector-8 handler
    localparam logic [31:0] VECTOR35_TARGET = 32'h00004000; // TRAP #3's vector-35 handler
    localparam logic [31:0] VECTOR7_TARGET  = 32'h00005000; // TRAPV's vector-7 handler
    localparam logic [31:0] VECTOR3_TARGET  = 32'h00007000; // Address error's vector-3 handler
    localparam logic [31:0] VECTOR2_TARGET  = 32'h00009000; // Bus error's vector-2 handler
    localparam logic [31:0] POISON_ADR      = 32'h00008000; // Real address, deliberately unmapped
    localparam logic [31:0] VECTOR10_ADR    = 32'd10 * 4;   // Vector-table byte address
    localparam logic [31:0] VECTOR11_ADR    = 32'd11 * 4;
    localparam logic [31:0] VECTOR8_ADR      = 32'd8  * 4;
    localparam logic [31:0] VECTOR35_ADR     = 32'd35 * 4;
    localparam logic [31:0] VECTOR7_ADR      = 32'd7  * 4;
    localparam logic [31:0] VECTOR3_ADR      = 32'd3  * 4;
    localparam logic [31:0] VECTOR2_ADR      = 32'd2  * 4;
    localparam logic [31:0] VECTOR37_TARGET  = 32'h0000A000; // TRAP #5's vector-37 handler (RTE test)
    localparam logic [31:0] VECTOR37_ADR     = 32'd37 * 4;
    localparam logic [31:0] VECTOR6_TARGET   = 32'h0000B000; // CHK's vector-6 handler (just RTE)
    localparam logic [31:0] VECTOR6_ADR      = 32'd6  * 4;
    localparam logic [31:0] CHK_BASE         = VECTOR2_TARGET + 32'd6; // CHK phase, after the RTE landing NOP
    logic [31:0] chk_saved_pc;                     // Address after a trapping CHK
    logic [31:0] addr_err_saved_pc;                // Address after the trapping JMP opcode
    logic [31:0] rte_saved_pc;                     // Address after the trapping TRAP #5 opcode

    assign halt_n = 1'bz;
    assign dtack_n = as_n;
    // Real address-decoded /BERR: any active bus cycle addressing POISON_ADR gets no
    // response, exactly like a real memory-mapped peripheral at an unmapped address --
    // not a testbench-forced signal disconnected from what the DUT is actually doing.
    assign berr_n = (as_n || (adr != POISON_ADR[23:1])) ? 1'b1 : 1'b0;
    assign dat = (!as_n && rd_wr_n) ? mem[adr[15:1]] : 16'hzzzz;

    mot_68000 #(.READ_AHEAD (0)) dut (        // Writes each instruction just ahead of the fetch
        .i_clk        ( clk        ),
        .i_rst_n      ( rst_n      ),
        .i_ce       ( 1'b1          ),
        .o_as_n       ( as_n       ),
        .o_rd_wr_n    ( rd_wr_n    ),
        .o_uds_n      ( uds_n      ),
        .o_lds_n      ( lds_n      ),
        .i_dtack_n    ( dtack_n    ),
        .o_adr        ( adr        ),
        .t_dat        ( dat        ),
        .o_fc         ( fc         ),
        .i_ipl_n      ( ipl_n      ),
        .i_berr_n     ( berr_n     ),
        .t_halt_n     ( halt_n     ),
        .i_br_n       ( br_n       ),
        .o_bg_n       ( bg_n       ),
        .i_bgack_n    ( bgack_n    ),
        .o_e          ( e          ),
        .o_vma_n      ( vma_n      ),
        .i_vpa_n      ( vpa_n      )
    );

    always_ff @(posedge clk) begin
        if (!as_n && !rd_wr_n) mem[adr[15:1]] <= dat;
    end

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic tick;
        @(posedge clk);
        #1;
    endtask

    task automatic wait_pc(input logic [31:0] target);
        int timeout;
        timeout = 0;
        while (dut.u_program_counter.o_pc !== target) begin
            tick;
            timeout++;
            if (timeout > 500)
                $fatal(1, "wait_pc timeout: PC stuck at %h, expected %h",
                       dut.u_program_counter.o_pc, target);
        end
    endtask

    // Group-0 (bus/address error) frame, 14 bytes at SSP after entry:
    // status word, access address hi/lo, IR, SR, PC hi/lo.
    task automatic check_long_frame(input string name, input logic [15:0] status,
                                    input logic [31:0] access, input logic [15:0] ir,
                                    input logic [15:0] sr, input logic [31:0] pc);
        logic [31:0] b;
        b = STACK_BASE - 32'd14;
        if (dut.u_register_file.o_ssp !== b)
            $fatal(1, "%s stack pointer mismatch: %h", name, dut.u_register_file.o_ssp);
        if (mem[b>>1] !== status)
            $fatal(1, "%s status word mismatch: %h expected %h", name, mem[b>>1], status);
        if (mem[(b>>1)+1] !== access[31:16] || mem[(b>>1)+2] !== access[15:0])
            $fatal(1, "%s access address mismatch: %h%h expected %h", name,
                   mem[(b>>1)+1], mem[(b>>1)+2], access);
        if (mem[(b>>1)+3] !== ir)
            $fatal(1, "%s IR mismatch: %h expected %h", name, mem[(b>>1)+3], ir);
        if (mem[(b>>1)+4] !== sr)
            $fatal(1, "%s SR mismatch: %h expected %h", name, mem[(b>>1)+4], sr);
        if (mem[(b>>1)+5] !== pc[31:16] || mem[(b>>1)+6] !== pc[15:0])
            $fatal(1, "%s PC mismatch: %h%h expected %h", name,
                   mem[(b>>1)+5], mem[(b>>1)+6], pc);
    endtask

    initial begin
        rst_n = 1'b0;
        ipl_n = 3'b111;
        br_n = 1'b1;
        bgack_n = 1'b1;
        vpa_n = 1'b1;

        // Line-A illegal opcode at reset's boot PC; Line-F illegal opcode at vector 10's
        // handler, so the CPU's own autonomous pipeline chains straight into the second
        // exception with no manual bridging.
        mem[LINE_A_PC[15:1]]        = 16'hA000;
        mem[VECTOR10_TARGET[15:1]]  = 16'hF000;
        mem[VECTOR11_TARGET[15:1]]  = 16'h4E71; // NOP: safe landing, no further trap
        mem[VECTOR8_TARGET[15:1]]   = 16'h4E71; // NOP: safe landing, no further trap

        // At vector 35's handler: MOVEQ #127,D0; MOVEQ #1,D1; ADD.B D1,D0 (0x7F+1
        // overflows a signed byte, setting V=1); TRAPV -- must trap through vector 7
        // since V=1.
        mem[VECTOR35_TARGET[15:1]]      = 16'h707F; // MOVEQ #127,D0
        mem[VECTOR35_TARGET[15:1]+1]    = 16'h7201; // MOVEQ #1,D1
        mem[VECTOR35_TARGET[15:1]+2]    = 16'hD001; // ADD.B D1,D0 -> V=1
        mem[VECTOR35_TARGET[15:1]+3]    = 16'h4E76; // TRAPV

        // At vector 7's handler: MOVEQ #0,D0; ADD.B D1,D0 (0+1, no overflow, V=0);
        // TRAPV -- must NOT trap since V=0; NOP confirms fall-through.
        mem[VECTOR7_TARGET[15:1]]        = 16'h7000; // MOVEQ #0,D0
        mem[VECTOR7_TARGET[15:1]+1]      = 16'hD001; // ADD.B D1,D0 -> V=0
        mem[VECTOR7_TARGET[15:1]+2]      = 16'h4E76; // TRAPV (must not trap)
        mem[VECTOR7_TARGET[15:1]+3]      = 16'h4E71; // NOP: confirms fall-through

        // At vector 7's fall-through NOP+2: LEA (xxx).L,A0 loads an odd address into
        // A0, then JMP (A0) must NOT execute (odd target) and instead trap through
        // vector 3.
        mem[VECTOR7_TARGET[15:1]+4]      = 16'h41F9; // LEA ($00006001).L,A0
        mem[VECTOR7_TARGET[15:1]+5]      = 16'h0000; // address high word
        mem[VECTOR7_TARGET[15:1]+6]      = 16'h6001; // address low word (odd)
        mem[VECTOR7_TARGET[15:1]+7]      = 16'h4ED0; // JMP (A0)

        // At vector 3's handler: NOP confirms fall-through, then JMP to a real but
        // deliberately unmapped address (POISON_ADR, even -- so this JMP itself
        // executes normally) triggers a real address-decoded /BERR on the *fetch* at
        // that address, trapping through vector 2.
        mem[VECTOR3_TARGET[15:1]]        = 16'h4E71; // NOP: confirms fall-through
        mem[VECTOR3_TARGET[15:1]+1]      = 16'h4EF9; // JMP (POISON_ADR).L
        mem[VECTOR3_TARGET[15:1]+2]      = POISON_ADR[31:16];
        mem[VECTOR3_TARGET[15:1]+3]      = POISON_ADR[15:0];

        mem[VECTOR2_TARGET[15:1]]        = 16'h4E71; // NOP: confirms fall-through

        // At vector 2's fall-through NOP+2: TRAP #5 traps through vector 37, whose
        // handler is a real RTE -- pulling the pushed SR+PC back off exactly as
        // EXCEPTION entry pushed them, completing the round trip Gate 8's entry-only
        // mechanism has been missing until now.
        mem[VECTOR2_TARGET[15:1]+1]      = 16'h4E45; // TRAP #5
        mem[VECTOR2_TARGET[15:1]+2]      = 16'h4E71; // NOP: confirms RTE's restored landing
        mem[VECTOR37_TARGET[15:1]]       = 16'h4E73; // RTE

        // CHK D1,D0 ($4181) cases, straight-line after the RTE landing NOP. Vector 6's
        // handler is a bare RTE, so each trapping CHK returns to the next instruction.
        // Before each trapping CHK, N is deliberately set to the OPPOSITE of what CHK
        // should produce, so the pushed SR proves CHK itself updated N.
        mem[CHK_BASE[15:1]+0]            = 16'h70FF; // MOVEQ #-1,D0  (D0=-1, N=1)
        mem[CHK_BASE[15:1]+1]            = 16'h720A; // MOVEQ #10,D1  (bound=10, N=0)
        mem[CHK_BASE[15:1]+2]            = 16'h4181; // CHK D1,D0: -1<0 -> trap, N=1
        mem[CHK_BASE[15:1]+3]            = 16'h700B; // MOVEQ #11,D0  (D0=11, N=0)
        mem[CHK_BASE[15:1]+4]            = 16'h74FF; // MOVEQ #-1,D2  (N=1, D0/D1 untouched)
        mem[CHK_BASE[15:1]+5]            = 16'h4181; // CHK D1,D0: 11>10 -> trap, N=0
        mem[CHK_BASE[15:1]+6]            = 16'h700A; // MOVEQ #10,D0  (Dn == bound)
        mem[CHK_BASE[15:1]+7]            = 16'h4181; // CHK D1,D0: in bounds, no trap
        mem[CHK_BASE[15:1]+8]            = 16'h7000; // MOVEQ #0,D0   (Dn == 0)
        mem[CHK_BASE[15:1]+9]            = 16'h4181; // CHK D1,D0: in bounds, no trap
        mem[CHK_BASE[15:1]+10]           = 16'h4E71; // NOP
        mem[VECTOR6_TARGET[15:1]]        = 16'h4E73; // RTE

        // Vector table: vector 2 -> VECTOR2_TARGET, vector 3 -> VECTOR3_TARGET,
        // vector 7 -> VECTOR7_TARGET, vector 8 -> VECTOR8_TARGET,
        // vector 10 -> VECTOR10_TARGET, vector 11 -> VECTOR11_TARGET,
        // vector 35 -> VECTOR35_TARGET, vector 37 -> VECTOR37_TARGET.
        mem[VECTOR2_ADR[15:1]]      = VECTOR2_TARGET[31:16];
        mem[VECTOR2_ADR[15:1]+1]    = VECTOR2_TARGET[15:0];
        mem[VECTOR37_ADR[15:1]]     = VECTOR37_TARGET[31:16];
        mem[VECTOR37_ADR[15:1]+1]   = VECTOR37_TARGET[15:0];
        mem[VECTOR6_ADR[15:1]]      = VECTOR6_TARGET[31:16];
        mem[VECTOR6_ADR[15:1]+1]    = VECTOR6_TARGET[15:0];
        mem[VECTOR3_ADR[15:1]]      = VECTOR3_TARGET[31:16];
        mem[VECTOR3_ADR[15:1]+1]    = VECTOR3_TARGET[15:0];
        mem[VECTOR7_ADR[15:1]]      = VECTOR7_TARGET[31:16];
        mem[VECTOR7_ADR[15:1]+1]    = VECTOR7_TARGET[15:0];
        mem[VECTOR8_ADR[15:1]]      = VECTOR8_TARGET[31:16];
        mem[VECTOR8_ADR[15:1]+1]    = VECTOR8_TARGET[15:0];
        mem[VECTOR10_ADR[15:1]]     = VECTOR10_TARGET[31:16];
        mem[VECTOR10_ADR[15:1]+1]   = VECTOR10_TARGET[15:0];
        mem[VECTOR11_ADR[15:1]]     = VECTOR11_TARGET[31:16];
        mem[VECTOR11_ADR[15:1]+1]   = VECTOR11_TARGET[15:0];
        mem[VECTOR35_ADR[15:1]]     = VECTOR35_TARGET[31:16];
        mem[VECTOR35_ADR[15:1]+1]   = VECTOR35_TARGET[15:0];

        // Reset vectors: SSP (vector 0) and PC (vector 1).
        mem[0] = STACK_BASE[31:16];
        mem[1] = STACK_BASE[15:0];
        mem[2] = LINE_A_PC[31:16];
        mem[3] = LINE_A_PC[15:0];

        repeat (3) tick;
        rst_n = 1'b1;

        // --- Line-A ($A000) traps through vector 10 -----------------------------
        wait_pc(VECTOR10_TARGET);
        if (mem[(STACK_BASE-32'd6)>>1] !== 16'h2700)
            $fatal(1, "Line-A SR push mismatch: %h", mem[(STACK_BASE-32'd6)>>1]);
        // Group 1: the stacked PC is the Line-A opcode itself (what an emulation
        // handler reads to decode it), not the instruction after it.
        if (mem[(STACK_BASE-32'd4)>>1] !== LINE_A_PC[31:16] ||
            mem[(STACK_BASE-32'd2)>>1] !== LINE_A_PC[15:0])
            $fatal(1, "Line-A PC push mismatch: %h %h",
                   mem[(STACK_BASE-32'd4)>>1], mem[(STACK_BASE-32'd2)>>1]);
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd6)
            $fatal(1, "Line-A stack pointer mismatch: %h", dut.u_register_file.o_ssp);
        if (dut.u_status_register.o_s !== 1'b1 || dut.u_status_register.o_t !== 1'b0)
            $fatal(1, "Line-A did not force S=1/T=0: S=%b T=%b",
                   dut.u_status_register.o_s, dut.u_status_register.o_t);

        // --- Line-F ($F000), fetched at vector 10's handler, traps through vector 11 --
        dut.u_register_file.o_ssp = STACK_BASE;
        wait_pc(VECTOR11_TARGET);
        // Group 1: the stacked PC is the Line-F opcode itself, at VECTOR10_TARGET.
        line_f_saved_pc = VECTOR10_TARGET;
        if (mem[(STACK_BASE-32'd4)>>1] !== line_f_saved_pc[31:16] ||
            mem[(STACK_BASE-32'd2)>>1] !== line_f_saved_pc[15:0])
            $fatal(1, "Line-F PC push mismatch: %h %h",
                   mem[(STACK_BASE-32'd4)>>1], mem[(STACK_BASE-32'd2)>>1]);
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd6)
            $fatal(1, "Line-F stack pointer mismatch: %h", dut.u_register_file.o_ssp);

        wait_pc(VECTOR11_TARGET + 32'd2);   // NOP retired without a further trap

        // --- MOVE USP,A0 attempted in user mode traps through vector 8 -----------
        // MOVE USP is privileged; forcing S=0 here (ahead of Gate 9's still-unwired
        // RTE, the normal way back to user mode) is the same kind of non-PC-state
        // setup poke mot_68000_gate7_tb.sv already uses for SSP.
        mem[(VECTOR11_TARGET + 32'd2) >> 1] = 16'h4E60; // MOVE USP,A0 (d=0)
        dut.u_status_register.o_sr[13] = 1'b0;          // force user mode (S=0)
        dut.u_register_file.o_ssp = STACK_BASE;
        wait_pc(VECTOR8_TARGET);
        // Exception entry always pushes the SUPERVISOR stack, but the pushed SR is
        // the OLD (user-mode, S=0) value -- RESET_SR (0x2700) with bit 13 cleared.
        if (mem[(STACK_BASE-32'd6)>>1] !== 16'h0700)
            $fatal(1, "Privilege-violation SR push mismatch: %h", mem[(STACK_BASE-32'd6)>>1]);
        priv_saved_pc = VECTOR11_TARGET + 32'd2; // the MOVE USP itself (group 1)
        if (mem[(STACK_BASE-32'd4)>>1] !== priv_saved_pc[31:16] ||
            mem[(STACK_BASE-32'd2)>>1] !== priv_saved_pc[15:0])
            $fatal(1, "Privilege-violation PC push mismatch: %h %h",
                   mem[(STACK_BASE-32'd4)>>1], mem[(STACK_BASE-32'd2)>>1]);
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd6)
            $fatal(1, "Privilege-violation stack pointer mismatch: %h", dut.u_register_file.o_ssp);
        if (dut.u_status_register.o_s !== 1'b1)
            $fatal(1, "Privilege violation did not re-enter supervisor mode: S=%b",
                   dut.u_status_register.o_s);
        // MOVE USP,A0 must not have actually executed: A0 stays zero.
        if (dut.u_register_file.o_a[0] !== 32'h0000_0000)
            $fatal(1, "Privileged MOVE USP executed despite user mode: A0=%h",
                   dut.u_register_file.o_a[0]);

        // --- TRAP #3 (fetched at vector 8's landing pad) traps through vector 35 --
        mem[(VECTOR8_TARGET + 32'd2) >> 1] = 16'h4E43; // TRAP #3
        dut.u_register_file.o_ssp = STACK_BASE;
        wait_pc(VECTOR35_TARGET);
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd6)
            $fatal(1, "TRAP #3 stack pointer mismatch: %h", dut.u_register_file.o_ssp);

        // --- TRAPV traps through vector 7 when V=1 (set by the preceding ADD.B) --
        dut.u_register_file.o_ssp = STACK_BASE;
        wait_pc(VECTOR7_TARGET);
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd6)
            $fatal(1, "TRAPV (V=1) stack pointer mismatch: %h", dut.u_register_file.o_ssp);

        // --- TRAPV does NOT trap when V=0: falls through to the NOP that follows --
        wait_pc(VECTOR7_TARGET + 32'd6);
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd6)
            $fatal(1, "TRAPV (V=0) unexpectedly trapped: SP=%h", dut.u_register_file.o_ssp);

        // --- JMP (A0) with A0 odd traps through vector 3 (address error) ---------
        dut.u_register_file.o_ssp = STACK_BASE;
        wait_pc(VECTOR3_TARGET);
        // Group 0 long frame: a program-space read (status 0x4ED6: R/W=1, I/N=0,
        // FC=110 supervisor program, and bits 15-5 from the IR as the 68000 leaves
        // them) of the odd target, with the JMP in the IR.
        addr_err_saved_pc = VECTOR7_TARGET + 32'd16; // address after the trapping JMP
        check_long_frame("Address error", 16'h4ED6, 32'h0000_6001, 16'h4ED0, 16'h2700,
                         addr_err_saved_pc);
        // JMP (A0) must not have actually executed: PC did not redirect to A0's odd
        // value on its way to the trap (it landed on the vector target instead).
        if (dut.u_register_file.o_a[0] !== 32'h0000_6001)
            $fatal(1, "LEA itself should still have executed: A0=%h",
                   dut.u_register_file.o_a[0]);

        wait_pc(VECTOR3_TARGET + 32'd2); // NOP retired without a further trap

        // --- JMP to a real, unmapped ("poisoned") address executes normally, then --
        // --- the fetch AT that address bus-errors, trapping through vector 2 ------
        dut.u_register_file.o_ssp = STACK_BASE;
        wait_pc(VECTOR2_TARGET);
        // Group 0 long frame, built from the faulting cycle the arbiter latched: the
        // opcode fetch at POISON_ADR (supervisor program read, status 0x4EF6 with the
        // IR's bits 15-5). The IR
        // still holds the JMP abs.L that got there; the stacked PC is that JMP's address + 2,
        // as MAME's 68000 has it (sw/golden/golden.trc, be_jmpl).
        check_long_frame("Bus error", 16'h4EF6, POISON_ADR, 16'h4EF9, 16'h2700, VECTOR3_TARGET + 32'd4);

        wait_pc(VECTOR2_TARGET + 32'd2); // NOP retired without a further trap

        // --- TRAP #5 traps through vector 37; RTE there pulls the pushed SR+PC ----
        // --- back and returns exactly to the instruction after the trap ----------
        dut.u_register_file.o_ssp = STACK_BASE;
        wait_pc(VECTOR37_TARGET);
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd6)
            $fatal(1, "TRAP #5 stack pointer mismatch: %h", dut.u_register_file.o_ssp);

        rte_saved_pc = VECTOR2_TARGET + 32'd4; // address after the trapping TRAP #5
        wait_pc(rte_saved_pc);
        if (dut.u_register_file.o_ssp !== STACK_BASE)
            $fatal(1, "RTE did not restore SP: %h", dut.u_register_file.o_ssp);
        if (dut.u_status_register.o_sr !== 16'h2700)
            $fatal(1, "RTE did not restore SR: %h", dut.u_status_register.o_sr);

        wait_pc(rte_saved_pc + 32'd2); // NOP retired without a further trap

        // --- CHK D1,D0 with D0=-1 (<0) traps through vector 6, pushing N=1 --------
        dut.u_register_file.o_ssp = STACK_BASE;
        wait_pc(VECTOR6_TARGET);
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd6)
            $fatal(1, "CHK (Dn<0) stack pointer mismatch: %h", dut.u_register_file.o_ssp);
        // N was 0 going in (MOVEQ #10,D1); CHK itself must have set it.
        if (mem[(STACK_BASE-32'd6)>>1] !== 16'h2708)
            $fatal(1, "CHK (Dn<0) pushed SR mismatch (expected N=1): %h",
                   mem[(STACK_BASE-32'd6)>>1]);
        chk_saved_pc = CHK_BASE + 32'd6; // address after the CHK at CHK_BASE+4
        if (mem[(STACK_BASE-32'd4)>>1] !== chk_saved_pc[31:16] ||
            mem[(STACK_BASE-32'd2)>>1] !== chk_saved_pc[15:0])
            $fatal(1, "CHK (Dn<0) PC push mismatch: %h %h",
                   mem[(STACK_BASE-32'd4)>>1], mem[(STACK_BASE-32'd2)>>1]);
        wait_pc(chk_saved_pc); // vector 6's RTE returned
        if (dut.u_register_file.o_ssp !== STACK_BASE)
            $fatal(1, "CHK (Dn<0) RTE did not restore SP: %h", dut.u_register_file.o_ssp);

        // --- CHK D1,D0 with D0=11 (>10) traps through vector 6, pushing N=0 -------
        wait_pc(VECTOR6_TARGET);
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd6)
            $fatal(1, "CHK (Dn>bound) stack pointer mismatch: %h", dut.u_register_file.o_ssp);
        // N was 1 going in (MOVEQ #-1,D2); CHK itself must have cleared it.
        if (mem[(STACK_BASE-32'd6)>>1] !== 16'h2700)
            $fatal(1, "CHK (Dn>bound) pushed SR mismatch (expected N=0): %h",
                   mem[(STACK_BASE-32'd6)>>1]);
        chk_saved_pc = CHK_BASE + 32'd12; // address after the CHK at CHK_BASE+10
        if (mem[(STACK_BASE-32'd4)>>1] !== chk_saved_pc[31:16] ||
            mem[(STACK_BASE-32'd2)>>1] !== chk_saved_pc[15:0])
            $fatal(1, "CHK (Dn>bound) PC push mismatch: %h %h",
                   mem[(STACK_BASE-32'd4)>>1], mem[(STACK_BASE-32'd2)>>1]);
        wait_pc(chk_saved_pc);

        // --- CHK with Dn == bound and Dn == 0 is in bounds: must NOT trap ---------
        // With an RTE handler a spurious trap would return to the same next
        // instruction, so PC alone can't prove no trap happened. Sentinel the frame
        // slots instead: any exception entry would overwrite them.
        mem[(STACK_BASE-32'd6)>>1] = 16'hDEAD;
        mem[(STACK_BASE-32'd4)>>1] = 16'hBEEF;
        mem[(STACK_BASE-32'd2)>>1] = 16'hCAFE;
        wait_pc(CHK_BASE + 32'd22); // NOP at CHK_BASE+20 retired
        if (mem[(STACK_BASE-32'd6)>>1] !== 16'hDEAD ||
            mem[(STACK_BASE-32'd4)>>1] !== 16'hBEEF ||
            mem[(STACK_BASE-32'd2)>>1] !== 16'hCAFE)
            $fatal(1, "In-bounds CHK trapped anyway: frame slots %h %h %h",
                   mem[(STACK_BASE-32'd6)>>1], mem[(STACK_BASE-32'd4)>>1],
                   mem[(STACK_BASE-32'd2)>>1]);
        if (dut.u_register_file.o_ssp !== STACK_BASE)
            $fatal(1, "In-bounds CHK disturbed SP: %h", dut.u_register_file.o_ssp);

        $display("[mot_68000_exception_tb] PASS: Line-A/vector-10, Line-F/vector-11, privilege-violation/vector-8, TRAP/vector-35, TRAPV/vector-7, address-error/vector-3, bus-error/vector-2, TRAP+RTE/vector-37, and CHK/vector-6 (both bounds, N flag, in-bounds no-trap) exception entry+return, top-level vector-select glue verified");
        $finish;
    end
endmodule : mot_68000_exception_tb
`default_nettype wire
