//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_sh2_board_tb.sv
//  Module:      ss_sh2_board_tb
//  Description:
//      Bench for the ZedBoard SH-2 smoke test's system (syn/ss_sh2_board_sys.sv) before
//      it goes on the board: i_ce every other clock, as the board makes it, one round
//      of the eight programs in turn mode (+SWEEPS=<n> rounds); each result is printed,
//      and the run fails unless all pass. +SINGLE=<k> runs program k alone instead
//      (single mode, +SWEEPS=<n> runs). -GROM_HEX names the ROM
//      (sw/tools/mk_sh2_board_rom.py).
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_sh2_board_tb #(parameter string ROM_HEX = "ss_sh2_board_rom.hex");
    function automatic string name(input logic [2:0] k);
        case (k)
            3'd0: return "branch";        3'd1: return "exceptions";
            3'd2: return "muldiv";        3'd3: return "onchip_access";
            3'd4: return "divu";          3'd5: return "wdt";
            3'd6: return "bsc";           default: return "cache";
        endcase
    endfunction
    logic        clk = 1'b0, ce = 1'b0, rst_n = 1'b0;
    logic [7:0]  led, passed;
    logic [31:0] sweeps;
    logic        single = 1'b0;                 // +SINGLE=<k>: run program k only
    logic [2:0]  sel    = 3'd0;
    always #5 clk = ~clk;
    always @(posedge clk) ce <= !ce;

    ss_sh2_board_sys #(.ROM_HEX(ROM_HEX), .SETTLE(256), .TIMEOUT(1 << 20)) u_sys (
        .i_clk    ( clk    ),
        .i_ce     ( ce     ),
        .i_rst_n  ( rst_n  ),
        .i_single ( single ),
        .i_sel    ( sel    ),
        .o_led    ( led    ),
        .o_passed ( passed ),
        .o_sweeps ( sweeps ));

    // each program's result as it ends
    always @(posedge clk) begin
        if (ce && rst_n && u_sys.r_st == 3'd3)     // S_DONE
            $display("ss_sh2_board_tb: %-14s %s (status %0h)", name(u_sys.r_prog),
                     u_sys.w_pass ? "PASS" : "FAIL", u_sys.r_status);
    end

    int nsweeps, k;
    initial begin
        repeat (20) @(posedge clk);
        if (!$value$plusargs("SWEEPS=%d", nsweeps)) nsweeps = 1;
        if ($value$plusargs("SINGLE=%d", k)) begin single = 1'b1; sel = 3'(k); end
        rst_n = 1'b1;
        for (int c = 0; c < 40_000_000 * nsweeps && sweeps < 32'(nsweeps); c++) @(posedge clk);
        if (sweeps < 32'(nsweeps)) begin
            $fatal(1, "ss_sh2_board_tb: FAIL: the round did not finish");
        end
        // turn mode: every program passed; single mode: LD7 alone (no run failed)
        if (single) begin
            $display("ss_sh2_board_tb: %0d runs of %s, LEDs %08b: %s", sweeps, name(sel),
                     led, led == 8'h80 ? "PASS" : "FAIL");
            if (led != 8'h80) $fatal(1, "ss_sh2_board_tb: FAIL");
        end else begin
            $display("ss_sh2_board_tb: passed %08b, LEDs %08b: %s", passed, led,
                     passed == 8'hFF && led == 8'hFF ? "PASS" : "FAIL");
            if (passed != 8'hFF || led != 8'hFF) $fatal(1, "ss_sh2_board_tb: FAIL");
        end
        $finish;
    end
endmodule
`default_nettype wire
