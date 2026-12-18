//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        bscan_virtex5_model.sv
//  Module:      BSCAN_VIRTEX5 (simulation only), package bscan_sim_pkg
//
//  Description:
//      Stand-in for the Virtex-5 BSCAN_VIRTEX5 primitive in Verilator benches. Its
//      outputs come from bscan_sim_pkg, which the bench drives as the FPGA's TAP would
//      with this user instruction selected: DRCK pulses with CAPTURE high in Capture-DR
//      and with SHIFT high in Shift-DR, then UPDATE. TDO is copied back for the bench to
//      read before each rising edge.
//
//      bscan_sim_pkg::chain picks the instance, as the USERn instruction does: with
//      chain = 0 (the default) every instance is selected, which suits a bench with one
//      instance; with chain = n only the instance with JTAG_CHAIN = n sees SEL and
//      DRCK and drives tdo (the ML505 fpga_top has USER1, USER2 and USER3 instances,
//      VER-068).
//
//  Date:        2026-12-17
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
package bscan_sim_pkg;
    logic drck = 1'b0, capture = 1'b0, shift = 1'b0, update = 1'b0, sel = 1'b0, tdi = 1'b0;
    logic tdo;
    int   chain = 0;                        // 0: every instance; n: JTAG_CHAIN n only
endpackage

module BSCAN_VIRTEX5 #(parameter integer JTAG_CHAIN = 1)
(   output wire CAPTURE, output wire DRCK, output wire RESET, output wire SEL,
    output wire SHIFT, output wire TDI, output wire UPDATE, input wire TDO);
    wire w_mine = (bscan_sim_pkg::chain == 0) || (bscan_sim_pkg::chain == JTAG_CHAIN);
    assign CAPTURE = bscan_sim_pkg::capture;
    assign DRCK    = bscan_sim_pkg::drck & w_mine;
    assign RESET   = 1'b0;
    assign SEL     = bscan_sim_pkg::sel & w_mine;
    assign SHIFT   = bscan_sim_pkg::shift;
    assign TDI     = bscan_sim_pkg::tdi;
    assign UPDATE  = bscan_sim_pkg::update;
    always @* if (w_mine) bscan_sim_pkg::tdo = TDO;
endmodule
