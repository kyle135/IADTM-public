// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// Gate 13 cycle-accurate-timing probe (first slice): runs sw/system/timing.s -- a fixed,
// known sequence of register-direct/immediate instructions with no effective-address
// variability -- on a flat, always-zero-wait-state memory, and measures the real
// retire-to-retire bus-state count for every instruction. That count is halved (this
// core's i_clk is twice the modeled CPU clock; see doc/mc68000_timing_tables.md) and
// compared against the MC68000 User's Manual Table 8-2..8-12 values recorded in
// expected[] below, which must stay in the same order as sw/system/timing.s.
//
// This is a measurement/diagnosis tool, not a pass/fail regression gate: Gate 13 is
// "replace eventually-finishes execution with datasheet-exact bus-cycle counts," and the
// RTL is not expected to match the datasheet yet. Every mismatch is reported by name so
// future RTL work has a concrete, numbered punch list; the run always finishes (exit 0)
// once every expected[] entry has been consumed, whether or not every value matched.
// `make timing_probe` runs it. It is intentionally not part of `regression`.
//
// Plusargs:
//   +MAX_CYCLES=<n>    bus-state budget (default 20000)
//   +CLK_HALF=<ns>     half-period of i_clk (default 5, i.e. 10 ns)
module mot_68000_timing_tb;
    localparam int N_CHECKS = 43;

    // Expected CPU-clock-period counts, in sw/system/timing.s's instruction order.
    // See doc/mc68000_timing_tables.md for the datasheet table/footnote each came from.
    int expected [0:N_CHECKS-1];
    string name [0:N_CHECKS-1];

    logic        clk;
    logic        rst_n;
    logic        dtack_n;
    logic [ 2:0] ipl_n;
    logic        berr_n;
    logic        br_n;
    logic        bgack_n;
    logic        vpa_n;
    logic        as_n;
    logic        rd_wr_n;
    logic        uds_n;
    logic        lds_n;
    logic [23:1] adr;
    tri   [15:0] dat;
    logic [ 2:0] fc;
    logic        bg_n;
    logic        e;
    logic        vma_n;
    tri1         halt_n;                        // /HALT pull-up

    localparam int MEM_WORDS = 32768;           // 64 KB, plenty for this probe
    logic [15:0] mem [0:MEM_WORDS-1];

    string       hex_file;
    int          max_cycles;
    int          cycles;
    int          last_retire_cycles;
    int          check_idx;
    logic        r_retire_prev;
    logic        seen_first_retire;
    int          n_fail;
    int          delta_bus_states;
    int          actual_clocks;

    assign br_n    = 1'b1;
    assign bgack_n = 1'b1;
    assign vpa_n   = 1'b1;
    assign ipl_n   = 3'b111;
    assign berr_n  = 1'b1;
    assign halt_n  = 1'bz;
    assign dtack_n = as_n;                       // always zero wait states
    assign dat = (!as_n && rd_wr_n) ? mem[adr[15:1]] : 16'hzzzz;

    always_ff @(posedge clk) begin
        if (!as_n && !rd_wr_n) begin
            if (!uds_n) mem[adr[15:1]][15:8] <= dat[15:8];
            if (!lds_n) mem[adr[15:1]][ 7:0] <= dat[ 7:0];
        end
    end

    mot_68000 dut (
        .i_clk      ( clk      ), .i_rst_n    ( rst_n    ),
        .i_ce       ( 1'b1          ),
        .o_as_n     ( as_n     ), .o_rd_wr_n  ( rd_wr_n  ),
        .o_uds_n    ( uds_n    ), .o_lds_n    ( lds_n    ),
        .i_dtack_n  ( dtack_n  ), .o_adr      ( adr      ), .t_dat ( dat ),
        .o_fc       ( fc       ), .i_ipl_n    ( ipl_n    ),
        .i_berr_n   ( berr_n   ), .t_halt_n   ( halt_n   ),
        .i_br_n     ( br_n     ), .o_bg_n     ( bg_n     ), .i_bgack_n ( bgack_n ),
        .o_e        ( e        ), .o_vma_n    ( vma_n    ), .i_vpa_n   ( vpa_n   )
    );

    int clk_half;
    initial begin
        if (!$value$plusargs("CLK_HALF=%d", clk_half)) clk_half = 5;
        clk = 1'b0;
        forever #(clk_half) clk = ~clk;
    end

    task automatic finish_summary;
        $display();
        if (n_fail == 0)
            $display("[gate13_timing] all %0d checked instructions matched the datasheet",
                      N_CHECKS);
        else
            $display("[gate13_timing] %0d of %0d checked instructions did NOT match the datasheet",
                      n_fail, N_CHECKS);
        $finish;
    endtask

    task automatic finish_fail(input string why);
        $display("[gate13_timing] ABORT: %s (after %0d bus states; PC=%h)",
                 why, cycles, dut.u_program_counter.o_pc);
        $fatal(1, "[gate13_timing] ABORT");
    endtask

    always @(posedge clk) begin
        if (rst_n) begin
            cycles <= cycles + 1;
            if (cycles >= max_cycles) finish_fail("cycle budget exhausted");
            if (halt_n === 1'b0) finish_fail("CPU halted (double bus fault)");
        end
    end

`ifdef DEBUG_TRACE
    always @(posedge clk) if (rst_n)
        $display("t=%0d bus_state=%0d fs_state=%0d opc_v=%b fetch_v=%b fc_busy=%b fc_valid=%b bus_req=%b bus_done=%b retire=%b as_n=%b",
                  cycles, dut.u_bus_arbiter.u_bus_cycle.r_state,
                  dut.u_fetch_controller.u_fetch.r_state,
                  dut.u_fetch_controller.o_opcode_valid,
                  dut.u_fetch_controller.w_fetch_valid,
                  dut.w_fc_busy, dut.w_fc_valid,
                  dut.u_fetch_controller.o_bus_req, dut.w_fetch_bus_done,
                  dut.r_retire, as_n);
`endif

    // A retire edge marks the start of an instruction, so the gap from one edge to the next
    // is the earlier instruction's time. The first edge (reset and vector fetch before it)
    // only starts the count; the stop after the last check gives the closing edge.
    always @(posedge clk) begin
        r_retire_prev <= rst_n && dut.r_retire;
        if (rst_n && dut.r_retire && !r_retire_prev) begin
            delta_bus_states = cycles - last_retire_cycles;
            last_retire_cycles = cycles;
            if (!seen_first_retire) begin
                seen_first_retire = 1'b1;
            end else if (check_idx < N_CHECKS) begin
                actual_clocks = delta_bus_states / 2;
                if (actual_clocks == expected[check_idx]) begin
                    $display("[%20d] %-24s expected=%0d actual=%0d  PASS",
                              check_idx, name[check_idx], expected[check_idx], actual_clocks);
                end else begin
                    n_fail++;
                    $display("[%20d] %-24s expected=%0d actual=%0d  FAIL",
                              check_idx, name[check_idx], expected[check_idx], actual_clocks);
                end
                check_idx++;
                if (check_idx == N_CHECKS) finish_summary;
            end
        end
    end

    initial begin
        check_idx = 0;
        n_fail = 0;
        seen_first_retire = 1'b0;

        name[ 0] = "nop";                 expected[ 0] = 4;
        name[ 1] = "move.w d0,d1";        expected[ 1] = 4;
        name[ 2] = "move.l d0,d1";        expected[ 2] = 4;
        name[ 3] = "exg d0,d1";           expected[ 3] = 6;
        name[ 4] = "swap d0";             expected[ 4] = 4;
        name[ 5] = "ext.w d0";            expected[ 5] = 4;
        name[ 6] = "ext.l d0";            expected[ 6] = 4;
        name[ 7] = "clr.w d0";            expected[ 7] = 4;
        name[ 8] = "clr.l d0";            expected[ 8] = 6;
        name[ 9] = "neg.w d0";            expected[ 9] = 4;
        name[10] = "not.w d0";            expected[10] = 4;
        name[11] = "tst.w d0";            expected[11] = 4;
        name[12] = "tst.l d0";            expected[12] = 4;
        name[13] = "nbcd d0";             expected[13] = 6;
        name[14] = "moveq #5,d0";         expected[14] = 4;
        name[15] = "addq.w #1,d0";        expected[15] = 4;
        name[16] = "addq.l #1,d0";        expected[16] = 8;
        name[17] = "subq.w #1,d0";        expected[17] = 4;
        name[18] = "addi.w #10,d0";       expected[18] = 8;
        name[19] = "addi.l #10,d0";       expected[19] = 16;
        name[20] = "add.w d1,d0";         expected[20] = 4;
        name[21] = "add.l d1,d0";         expected[21] = 8;
        name[22] = "and.w d1,d0";         expected[22] = 4;
        name[23] = "or.w d1,d0";          expected[23] = 4;
        name[24] = "sub.w d1,d0";         expected[24] = 4;
        name[25] = "cmp.w d1,d0";         expected[25] = 4;
        name[26] = "cmp.l d1,d0";         expected[26] = 6;
        name[27] = "asl.w #3,d0";         expected[27] = 12;
        name[28] = "abcd d0,d1";          expected[28] = 6;
        name[29] = "sbcd d0,d1";          expected[29] = 6;
        name[30] = "trapv (not taken)";   expected[30] = 4;
        name[31] = "moveq #0,d2";         expected[31] = 4;
        name[32] = "moveq #1,d3";         expected[32] = 4;
        name[33] = "cmp.w d3,d2";         expected[33] = 4;
        name[34] = "beq.s (not taken)";   expected[34] = 8;
        name[35] = "nop (fallthrough)";   expected[35] = 4;
        name[36] = "moveq #7,d2";         expected[36] = 4;
        name[37] = "cmp.w d2,d2";         expected[37] = 4;
        name[38] = "beq.s (taken)";       expected[38] = 10;
        name[39] = "bra.s";               expected[39] = 10;
        name[40] = "moveq #1,d4";         expected[40] = 4;
        name[41] = "dbf d4,.dbloop (1st)"; expected[41] = 10;
        name[42] = "dbf d4,.dbloop (2nd)"; expected[42] = 14;

        if (!$value$plusargs("HEX=%s", hex_file)) hex_file = "sw/system/out/timing.hex";
        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles)) max_cycles = 20000;
        for (int i = 0; i < MEM_WORDS; i++) mem[i] = 16'h4AFC;  // ILLEGAL
        $readmemh(hex_file, mem);
        rst_n    = 1'b0;
        cycles   = 0;
        last_retire_cycles = 0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
    end
endmodule : mot_68000_timing_tb
`default_nettype wire
