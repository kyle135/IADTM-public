//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_trace_monitor.sv
//  Module:      ip4_trace_monitor
//  Description:
//      Instruction trace of the IP4 board's CPU for tools/ip4_trace.py, which steps the
//      reference model along it. Idle without +TRACE=<file>. The records, hex but for the
//      codes and Random:
//        I <pc> <instr>        an instruction left EX, or raised an exception there
//        R <reg> <value>       a register write, in program order (not $0)
//        S <adr> <be> <data>   a store on the board's bus (after the caches): word address,
//                              lanes (bit 3 is the byte at offset 0), other lanes zeroed
//        X <code> <cause> <epc> <badvaddr>   an exception was taken: CP0 after entry
//        W <random>            before the I of a TLBWR or an MFC0 of Random
//        Z                     the CPU was reset
//      +TRACE_LOOP=<n> ends the simulation once a branch to itself has run n times.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ip4_trace_monitor (
    input wire         i_clk,
    input wire         i_rst_n,                 // The CPU's reset
    input wire         i_retire,                // mips32_1's trace taps
    input wire  [31:0] i_pc,
    input wire  [31:0] i_instr,
    input wire  [4:0]  i_wb_index,
    input wire  [31:0] i_wb_value,
    input wire         i_exception,
    input wire  [31:0] i_cause,                 // CP0 registers
    input wire  [31:0] i_epc,
    input wire  [31:0] i_badvaddr,
    input wire  [5:0]  i_random,
    input wire         i_sel,                   // The caches' data port to the board
    input wire         i_write,
    input wire  [31:0] i_adr,
    input wire  [31:0] i_wdat,
    input wire  [3:0]  i_strb,
    input wire         i_ready
);
    int          fd = 0, loop_max = 0, loops = 0;
    logic        r_exc = 1'b0, r_store = 1'b0, r_run = 1'b0;
    logic [31:0] r_adr = '0, r_pc1 = '1, r_pc2 = '1;

    initial begin : p_open
        string s;
        if ($value$plusargs("TRACE=%s", s)) begin
            fd = $fopen(s, "w");
            if (fd == 0) $fatal(1, "cannot open %s", s);
        end
        void'($value$plusargs("TRACE_LOOP=%d", loop_max));
    end

    always @(posedge i_clk) if (fd != 0) begin : p_trace
        r_run <= i_rst_n;
        if (!i_rst_n) begin
            if (r_run) $fdisplay(fd, "Z");
            r_exc   <= 1'b0;
            r_store <= 1'b0;
        end else begin
            // CP0 holds the entry's values the clock after
            r_exc <= i_exception;
            if (r_exc) $fdisplay(fd, "X %0d %h %h %h", i_cause[6:2], i_cause, i_epc, i_badvaddr);
            if (i_retire) begin
                if (!i_exception && i_instr[31:26] == 6'h10
                    && ((i_instr[25] && i_instr[5:0] == 6'h06)
                        || (i_instr[25:21] == 5'd0 && i_instr[15:11] == 5'd1)))
                    $fdisplay(fd, "W %0d", i_random);
                $fdisplay(fd, "I %h %h", i_pc, i_instr);
                r_pc1 <= i_pc;
                r_pc2 <= r_pc1;
                loops <= (i_pc == r_pc2) ? loops + 1 : 0;
                if (loop_max != 0 && loops > 2 * loop_max) begin
                    $fclose(fd);
                    $display("[ip4_trace_monitor] TRACE_LOOP at %h", i_pc);
                    $finish;
                end
            end
            if (i_wb_index != 5'd0) $fdisplay(fd, "R %0d %h", i_wb_index, i_wb_value);
            if (i_ready) begin
                if (r_store)
                    $fdisplay(fd, "S %h %h %h", {r_adr[31:2], 2'b00}, i_strb,
                              i_wdat & {{8{i_strb[3]}}, {8{i_strb[2]}}, {8{i_strb[1]}}, {8{i_strb[0]}}});
                r_store <= i_sel && i_write;
                r_adr   <= i_adr;
            end
        end
    end
endmodule
`default_nettype wire
