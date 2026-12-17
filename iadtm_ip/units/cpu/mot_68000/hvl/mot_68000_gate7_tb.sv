// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// Real bus-backed regression for the Gate 7 program-control path: BSR/RTS, RTR, JSR,
// JMP, and BSR/BRA with a $FF displacement byte (-1 on the 68000: an odd target and an
// address error, where the 68020 would read a 32-bit displacement), all driven by the CPU's own
// autonomous fetch/retire pipeline (mot_68000_fetch_controller) reading a single
// unified word-addressed memory image, rather than an injected fetch interface. Each
// phase either falls through naturally into the next or is bridged by a real JMP;
// only non-PC state (mid-run SSP resets, and the stack words RTR pulls) is ever poked
// directly; the initial SSP and PC come from the real reset vectors 0/1.
module mot_68000_gate7_tb;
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
    logic [31:0] jsr_expected_return;

    localparam logic [31:0] STACK_BASE     = 32'h0000F000;
    localparam logic [31:0] PHASE1_ADDR    = 32'h00000200; // BSR +6 -> target 0x00000208
    localparam logic [31:0] PHASE1_BRIDGE  = 32'h00000202; // JMP to PHASE2 (BSR's return adr)
    localparam logic [31:0] PHASE1_RTS     = 32'h00000208; // BSR's target: RTS
    localparam logic [31:0] PHASE2_ADDR    = 32'h00000040; // RTR
    localparam logic [31:0] PHASE3_ADDR    = 32'h00002000; // JSR test, reached via RTR's pulled PC
    localparam logic [31:0] JSR_TARGET     = 32'h00000120; // JSR's target; also launches the JMP test
    localparam logic [31:0] JMP_TARGET     = 32'h00000240; // JMP's target: BSR with a $FF byte
    localparam logic [31:0] AE_HANDLER5    = 32'h00000300; // Vector 3 for it: JMP to phase 6
    localparam logic [31:0] PHASE6_ADDR    = 32'h00000280; // BRA with a $FF byte
    localparam logic [31:0] AE_HANDLER6    = 32'h00000320; // Vector 3 for that one

    assign halt_n = 1'bz;
    assign dtack_n = as_n;
    assign berr_n = 1'b1;
    assign dat = (!as_n && rd_wr_n) ? mem[adr[15:1]] : 16'hzzzz;

    mot_68000 dut (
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

    initial begin
        rst_n = 1'b0;
        ipl_n = 3'b111;
        br_n = 1'b1;
        bgack_n = 1'b1;
        vpa_n = 1'b1;

        // PHASE 1: BSR +6, RTS.
        mem[PHASE1_ADDR[15:1]]      = 16'h6106; // BSR +6 -> target 0x0008
        mem[PHASE1_BRIDGE[15:1]]    = 16'h4EF9; // JMP $00000040 (BSR's own return address)
        mem[PHASE1_BRIDGE[15:1]+1]  = PHASE2_ADDR[31:16];
        mem[PHASE1_BRIDGE[15:1]+2]  = PHASE2_ADDR[15:0];
        mem[PHASE1_RTS[15:1]]       = 16'h4E75; // RTS

        // PHASE 2: RTR, pulling a CCR/PC pair that is emphatically not the next
        // sequential address, proving the pull (not just fall-through) drives PC.
        mem[PHASE2_ADDR[15:1]]      = 16'h4E77; // RTR

        // PHASE 3 (landed via RTR's pulled PC): JSR ($00000120).L.
        mem[PHASE3_ADDR[15:1]]      = 16'h4EB9; // JSR abs.long
        mem[PHASE3_ADDR[15:1]+1]    = JSR_TARGET[31:16];
        mem[PHASE3_ADDR[15:1]+2]    = JSR_TARGET[15:0];

        // At JSR's target: JMP ($00000240).L (also serves as the JMP-absolute-long check).
        mem[JSR_TARGET[15:1]]       = 16'h4EF9; // JMP abs.long
        mem[JSR_TARGET[15:1]+1]     = JMP_TARGET[31:16];
        mem[JSR_TARGET[15:1]+2]     = JMP_TARGET[15:0];

        // At JMP's target: BSR with a $FF byte, a displacement of -1 on the 68000, so its
        // target ($241) is odd and it takes an address error (vector 3).
        mem[JMP_TARGET[15:1]]       = 16'h61FF;
        mem[16'h0006]               = AE_HANDLER5[31:16];      // vector 3 ($0C)
        mem[16'h0007]               = AE_HANDLER5[15:0];
        mem[AE_HANDLER5[15:1]]      = 16'h4EF9; // JMP $00000280
        mem[AE_HANDLER5[15:1]+1]    = PHASE6_ADDR[31:16];
        mem[AE_HANDLER5[15:1]+2]    = PHASE6_ADDR[15:0];

        // PHASE 6: BRA with a $FF byte, the same odd target ($281) and address error.
        mem[PHASE6_ADDR[15:1]]      = 16'h60FF;

        // The CCR/PC pair RTR (phase 2) will pull, at whatever SSP is in effect there.
        mem[STACK_BASE[15:1]]       = 16'h001F;                // CCR
        mem[STACK_BASE[15:1]+1]     = PHASE3_ADDR[31:16];      // PC high
        mem[STACK_BASE[15:1]+2]     = PHASE3_ADDR[15:0];       // PC low

        // Reset vectors: SSP (vector 0) and PC (vector 1).
        mem[0] = STACK_BASE[31:16];
        mem[1] = STACK_BASE[15:0];
        mem[2] = PHASE1_ADDR[31:16];
        mem[3] = PHASE1_ADDR[15:0];

        repeat (3) tick;
        rst_n = 1'b1;

        // --- PHASE 1: BSR/RTS ---------------------------------------------------
        wait_pc(PHASE1_RTS);
        if (mem[(STACK_BASE-32'd4)>>1] !== PHASE1_BRIDGE[31:16] ||
            mem[(STACK_BASE-32'd2)>>1] !== PHASE1_BRIDGE[15:0])
            $fatal(1, "BSR return-PC push mismatch: %h %h",
                   mem[(STACK_BASE-32'd4)>>1], mem[(STACK_BASE-32'd2)>>1]);
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd4)
            $fatal(1, "BSR stack pointer mismatch: %h", dut.u_register_file.o_ssp);

        wait_pc(PHASE1_BRIDGE);
        if (dut.u_register_file.o_ssp !== STACK_BASE)
            $fatal(1, "RTS result mismatch: SP=%h", dut.u_register_file.o_ssp);

        // --- PHASE 2/3: RTR then JSR --------------------------------------------
        wait_pc(PHASE3_ADDR);
        if (dut.u_status_register.o_ccr !== 8'h1F || dut.u_register_file.o_ssp !== STACK_BASE + 32'd6)
            $fatal(1, "RTR result mismatch: CCR=%h SP=%h",
                   dut.u_status_register.o_ccr, dut.u_register_file.o_ssp);

        dut.u_register_file.o_ssp = STACK_BASE;
        jsr_expected_return = PHASE3_ADDR + 32'd6;
        wait_pc(JSR_TARGET);
        if (mem[(STACK_BASE-32'd4)>>1] !== jsr_expected_return[31:16] ||
            mem[(STACK_BASE-32'd2)>>1] !== jsr_expected_return[15:0])
            $fatal(1, "JSR return-PC push mismatch: %h %h",
                   mem[(STACK_BASE-32'd4)>>1], mem[(STACK_BASE-32'd2)>>1]);
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd4)
            $fatal(1, "JSR result mismatch: SP=%h", dut.u_register_file.o_ssp);

        // --- PHASE 4: JMP absolute-long ------------------------------------------
        wait_pc(JMP_TARGET);

        // --- PHASE 5: BSR $FF goes to $241 and takes an address error, stacking ---
        // the odd target as the frame PC (as the 68000 does).
        wait_pc(AE_HANDLER5);
        if ({mem[(dut.u_register_file.o_ssp + 32'd10) >> 1], mem[(dut.u_register_file.o_ssp + 32'd12) >> 1]}
            !== (JMP_TARGET + 32'd1))
            $fatal(1, "BSR $FF: frame PC %h%h, expected %h",
                   mem[(dut.u_register_file.o_ssp + 32'd10) >> 1],
                   mem[(dut.u_register_file.o_ssp + 32'd12) >> 1], JMP_TARGET + 32'd1);

        // --- PHASE 6: BRA $FF goes to $281 and takes an address error too ---------
        wait_pc(PHASE6_ADDR);
        mem[16'h0006] = AE_HANDLER6[31:16];
        mem[16'h0007] = AE_HANDLER6[15:0];
        wait_pc(AE_HANDLER6);

        $display("[mot_68000_gate7_tb] PASS: integrated BSR, JSR, RTS, RTR, JMP, and $FF-displacement branch checks");
        $finish;
    end
endmodule : mot_68000_gate7_tb
`default_nettype wire
