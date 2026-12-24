//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hp_probe_tb.sv
//  Module:      hp_probe_tb
//  Description:
//      The latency image (hdl/hp_probe_top.sv) on the DDR3 controller's timed model, its
//      JTAG side driven by hvl/hp_probe_test.tcl, which runs tcl/hp_probe.tcl on it. The
//      bench measures each read's latency at the ports itself, in ns, for the script's
//      numbers to be held against. Its own commands, besides jtag_pipe.svh's:
//        C <port>   forget what was measured
//        L <port>   mean ns from a read's address handshake to its first beat, x 100
//        X          flip a bit of a byte that HP1's probe has written
//        S          press SW2
//        E          the LEDs D2, D3, D7 (1: lit)
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module hp_probe_tb;
    // qk7_clk_rst's behavioural model gives its input as the port's clock: so 57.14 MHz here,
    // not 50. The buttons and LEDs, which run on it too, do not mind.
    logic         clk_app = 1'b0, sw2_n = 1'b1;
    always #8.75 clk_app = ~clk_app;
    wire          d2_n, d3_n, d7_n;
    wire  [15:0]  dq;
    wire  [1:0]   dqs_p, dqs_n;

    hp_probe_top #(.DEBOUNCE_TICKS(20), .HEARTBEAT_TICKS(1000), .ERROR_TICKS(100), .N(64)) u_top
    (   .i_clk_50(clk_app), .i_sw2_n(sw2_n), .i_sw3_n(1'b1), .o_led_d2_n(d2_n),
        .o_led_d3_n(d3_n), .o_led_d7_n(d7_n), .ddr3_dq(dq), .ddr3_dqs_p(dqs_p),
        .ddr3_dqs_n(dqs_n), .ddr3_addr(), .ddr3_ba(), .ddr3_ras_n(), .ddr3_cas_n(),
        .ddr3_we_n(), .ddr3_reset_n(), .ddr3_ck_p(), .ddr3_ck_n(), .ddr3_cke(), .ddr3_dm(),
        .ddr3_odt());

    real    at [2], sum [2];
    int     cnt [2];
    bit     first [2];
    initial for (int p = 0; p < 2; p++) begin at[p] = 0.0; sum[p] = 0.0; cnt[p] = 0; first[p] = 1'b0; end
    always @(posedge clk_app) begin
        if (u_top.w_hp0_arvalid && u_top.w_hp0_arready) begin at[0] = $realtime; first[0] = 1'b1; end
        if (u_top.w_hp1_arvalid && u_top.w_hp1_arready) begin at[1] = $realtime; first[1] = 1'b1; end
        if (first[0] && u_top.w_hp0_rvalid) begin sum[0] += $realtime - at[0]; cnt[0]++; first[0] = 1'b0; end
        if (first[1] && u_top.w_hp1_rvalid) begin sum[1] += $realtime - at[1]; cnt[1]++; first[1] = 1'b0; end
    end

    `define JTAG_BSCAN u_top.u_port.u_jtag_mem.u_bscan
    `include "jtag_pipe.svh"
    int n;
    task automatic other(input string what, output logic [63:0] answer);
        automatic int p;
        answer = '0;
        case (what)
            "C": begin n = $fscanf(pipe_fd, "%d", p); sum[p] = 0.0; cnt[p] = 0; end
            "L": begin n = $fscanf(pipe_fd, "%d", p); answer = 64'(longint'(100.0 * sum[p] / cnt[p])); end
            "X": u_top.u_port.u_ddr3_mig.mem[24'h28_0000] ^= 128'd1;
            "S": begin sw2_n = 1'b0; #5us; sw2_n = 1'b1; #2us; end
            "E": answer = 64'({~d2_n, ~d3_n, ~d7_n});
            default: $display("FAIL: hp_probe_tb: what is %s?", what);
        endcase
    endtask

    initial begin
        jtag_pipe();
        $display("%s: hp_probe_tb: %0d faults at the controller", u_top.u_port.u_ddr3_mig.u_ui.errors == 0
                 ? "PASS" : "FAIL", u_top.u_port.u_ddr3_mig.u_ui.errors);
        $finish;
    end
endmodule : hp_probe_tb
`default_nettype wire
