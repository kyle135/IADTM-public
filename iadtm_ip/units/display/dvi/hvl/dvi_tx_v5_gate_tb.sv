//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// File:        dvi_tx_v5_gate_tb.sv
// Module:      dvi_tx_v5_gate_tb
// Description: `make virtex5_tx_gate_check`: the post-route SIMPRIM netlist of
//              dvi_tx_v5_top (the whole dvi_tx with TECHNOLOGY="VIRTEX5" at 640x480,
//              as `make virtex5_tx_par` places and routes it for xc5vlx50t-1-ff1136),
//              with its SDF timing, checked by dvi_tx_tb_rx from hvl/dvi_tx_tb.sv:
//              every active pixel against colour(x, y), the sync widths, line and
//              frame sizes, the control tokens and each N wire against its P wire.
//
//              The receiver samples a fixed 2 ns after each edge of the clock it is
//              given. The netlist's lanes come out later than clk_5x's edges by their
//              clock, OSERDES and pad delays, so the bench first measures each lane's
//              delay (from the last clk_5x edge to its transitions) and hands the
//              receiver clk_5x delayed by the lanes' mean. Lanes more than 1 ns apart
//              fail the run, since one sample point would then not suit them all.
//              One whole frame (307,200 pixels) must pass.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module dvi_tx_v5_gate_tb;
    localparam int  H_ACTIVE = 640, H_FP = 16, H_SYNC = 96, H_BP = 48;   // dvi_tx defaults
    localparam int  V_ACTIVE = 480, V_FP = 10, V_SYNC = 2,  V_BP = 33;
    localparam int  H_TOTAL  = H_ACTIVE + H_FP + H_SYNC + H_BP;
    localparam int  V_TOTAL  = V_ACTIVE + V_FP + V_SYNC + V_BP;
    localparam int  FRAMES   = 1;
    localparam real T5       = 7.944;   // 125.875 MHz, as hvl/dvi_tx_v5_top.ucf
    localparam int  NMEAS    = 16;      // transitions measured per lane

    // Both clocks start together, so clk_pixel's rising edges sit on clk_5x's.
    reg clk_5x = 1'b0, clk_pixel = 1'b0, rst_n = 1'b0;
    always #(T5 / 2.0)       clk_5x    = ~clk_5x;
    always #(T5 * 5.0 / 2.0) clk_pixel = ~clk_pixel;

    wire       w_clk_p, w_clk_n;
    wire [2:0] w_d_p, w_d_n;

    dvi_tx_v5_top u_dut (
        .clk_pixel   ( clk_pixel ), .clk_5x ( clk_5x ), .rst_n ( rst_n ),
        .tmds_clk_p  ( w_clk_p   ), .tmds_clk_n  ( w_clk_n ),
        .tmds_data_p ( w_d_p     ), .tmds_data_n ( w_d_n   ));

    //-----------------------------------------------------------------------------------
    // Lane delay, from the last clk_5x edge to each transition of a P wire
    //-----------------------------------------------------------------------------------
    realtime t_edge;
    always @(clk_5x) t_edge = $realtime;

    bit  meas_on = 1'b0;
    real dly_sum [4];
    int  dly_n   [4];
    real dly_min [4], dly_max [4];
    wire [3:0] w_lanes = {w_clk_p, w_d_p};

    for (genvar gl = 0; gl < 4; gl++) begin : g_meas
        always @(w_lanes[gl]) if (meas_on && dly_n[gl] < NMEAS) begin
            real d;
            d = $realtime - t_edge;
            dly_sum[gl] += d; dly_n[gl]++;
            if (d < dly_min[gl]) dly_min[gl] = d;
            if (d > dly_max[gl]) dly_max[gl] = d;
        end
    end

    // The receiver's clock: clk_5x, delayed by the lanes' mean delay once it is known.
    reg  clk_rx = 1'b0;
    real rx_dly = -1.0;
    always @(clk_5x) if (rx_dly >= 0.0) clk_rx <= #(rx_dly) clk_5x;

    int e, f, p;
    dvi_tx_tb_rx #(
        .H_ACTIVE ( H_ACTIVE ), .H_FP ( H_FP ), .H_SYNC ( H_SYNC ), .H_BP ( H_BP ),
        .V_ACTIVE ( V_ACTIVE ), .V_FP ( V_FP ), .V_SYNC ( V_SYNC ), .V_BP ( V_BP ),
        .NAME     ( "VIRTEX5 netlist" )
    ) u_rx (
        .clk_5x ( clk_rx ), .clk_p ( w_clk_p ), .clk_n ( w_clk_n ),
        .data_p ( w_d_p  ), .data_n ( w_d_n  ),
        .errors ( e ), .frames ( f ), .pixels ( p ));

    initial begin
        static int  errors = 0;
        real        lo, hi, mean;
        for (int l = 0; l < 4; l++) begin dly_sum[l] = 0.0; dly_n[l] = 0; dly_min[l] = 1.0e9; dly_max[l] = -1.0; end
        $display("[dvi_tx_v5_gate_tb] GATE: post-PAR SIMPRIM netlist of dvi_tx_v5_top with SDF");
        // glbl's GSR is high for the first 100 ns.
        repeat (20) @(posedge clk_pixel);
        @(negedge clk_pixel) rst_n = 1'b1;
        repeat (8) @(posedge clk_pixel);
        meas_on = 1'b1;
        wait (dly_n[0] == NMEAS && dly_n[1] == NMEAS && dly_n[2] == NMEAS && dly_n[3] == NMEAS);
        meas_on = 1'b0;
        lo = 1.0e9; hi = -1.0; mean = 0.0;
        for (int l = 0; l < 4; l++) begin
            $display("[dvi_tx_v5_gate_tb] lane %0d: %.3f ns after a clk_5x edge (%.3f to %.3f)",
                     l, dly_sum[l] / NMEAS, dly_min[l], dly_max[l]);
            if (dly_min[l] < lo) lo = dly_min[l];
            if (dly_max[l] > hi) hi = dly_max[l];
            mean += dly_sum[l] / NMEAS / 4.0;
        end
        if (hi - lo > 1.0) begin
            errors++; $display("MISMATCH: lane delays spread over %.3f ns", hi - lo);
        end
        rx_dly = mean;
        $display("[dvi_tx_v5_gate_tb] receiver samples %.3f ns after each clk_5x edge", rx_dly + 2.0);

        fork
            wait (f >= FRAMES);
            #((FRAMES + 1.5) * H_TOTAL * V_TOTAL * T5 * 5.0);
        join_any
        $display("[dvi_tx_v5_gate_tb] VIRTEX5 netlist: %0d frames, %0d pixels, %0d errors", f, p, e);
        errors += e;
        if (f < FRAMES) begin errors++; $display("MISMATCH: timed out after %0d frames", f); end
        if (p != FRAMES * H_ACTIVE * V_ACTIVE) begin
            errors++; $display("MISMATCH: %0d pixels checked, expected %0d", p, FRAMES * H_ACTIVE * V_ACTIVE);
        end
        if (errors == 0) $display("[dvi_tx_v5_gate_tb] SIMULATION PASS");
        else             $display("[dvi_tx_v5_gate_tb] SIMULATION FAIL - %0d error(s)", errors);
        $finish;
    end
endmodule : dvi_tx_v5_gate_tb
`default_nettype wire
