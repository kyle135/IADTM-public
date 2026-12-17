//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        zedboard_ps7_hp0_model.sv
//  Module:      zedboard_ps7_hp0 (simulation stand-in)
//  Description:
//      For the board bench only: the same module name and ports as
//      ../../hdl/zedboard_ps7_hp0.sv, compiled in its place, with the PS1's AXI memory
//      model (iadtm_ip ps1 hvl/ps1_axi_mem_model.sv, random latency) answering as the
//      PS DDR would from 0100_0000h (8 MB). The bench preloads u_mem.mem.
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_ps7_hp0
(
    input  wire           i_aclk,
    input  wire  [31:0]   i_araddr,
    input  wire  [5:0]    i_arid,
    input  wire  [3:0]    i_arlen,
    input  wire  [1:0]    i_arsize,
    input  wire  [1:0]    i_arburst,
    input  wire           i_arvalid,
    output wire           o_arready,
    output wire  [63:0]   o_rdata,
    output wire  [5:0]    o_rid,
    output wire  [1:0]    o_rresp,
    output wire           o_rlast,
    output wire           o_rvalid,
    input  wire           i_rready,
    input  wire  [31:0]   i_awaddr,
    input  wire  [5:0]    i_awid,
    input  wire  [3:0]    i_awlen,
    input  wire  [1:0]    i_awsize,
    input  wire  [1:0]    i_awburst,
    input  wire           i_awvalid,
    output wire           o_awready,
    input  wire  [63:0]   i_wdata,
    input  wire  [5:0]    i_wid,
    input  wire  [7:0]    i_wstrb,
    input  wire           i_wlast,
    input  wire           i_wvalid,
    output wire           o_wready,
    output wire  [5:0]    o_bid,
    output wire  [1:0]    o_bresp,
    output wire           o_bvalid,
    input  wire           i_bready,
    output wire           o_fclk_resetn,        // the model has no PS reset: always released
    input  wire  [63:0]   i_gpio,               // EMIO GPIO in: the bench reads it
    output wire  [63:0]   o_gpio                // EMIO GPIO out: the bench sets r_gpio
);
    logic [63:0] r_gpio = '0;                   // the bench writes it, as xsdb writes DATA_2
    assign o_gpio = r_gpio;
    wire  _unused_gpio = &{1'b0, i_gpio};
    logic [3:0] r_por = 4'd0;                   // the PS is up before the PL
    always_ff @(posedge i_aclk) if (!(&r_por)) r_por <= r_por + 4'd1;

    ps1_axi_mem_model #(.BASE(32'h0100_0000), .WORDS(1 << 20)) u_mem (
        .i_clk     ( i_aclk    ), .i_rst_n   ( &r_por    ),
        .i_araddr  ( i_araddr  ), .i_arid    ( i_arid    ), .i_arlen   ( i_arlen   ),
        .i_arsize  ( i_arsize  ), .i_arburst ( i_arburst ), .i_arvalid ( i_arvalid ),
        .o_arready ( o_arready ), .o_rdata   ( o_rdata   ), .o_rid     ( o_rid     ),
        .o_rresp   ( o_rresp   ), .o_rlast   ( o_rlast   ), .o_rvalid  ( o_rvalid  ),
        .i_rready  ( i_rready  ),
        .i_awaddr  ( i_awaddr  ), .i_awid    ( i_awid    ), .i_awlen   ( i_awlen   ),
        .i_awsize  ( i_awsize  ), .i_awburst ( i_awburst ), .i_awvalid ( i_awvalid ),
        .o_awready ( o_awready ), .i_wdata   ( i_wdata   ), .i_wid     ( i_wid     ),
        .i_wstrb   ( i_wstrb   ), .i_wlast   ( i_wlast   ), .i_wvalid  ( i_wvalid  ),
        .o_wready  ( o_wready  ), .o_bid     ( o_bid     ), .o_bresp   ( o_bresp   ),
        .o_bvalid  ( o_bvalid  ), .i_bready  ( i_bready  ));
    assign o_fclk_resetn = 1'b1;
endmodule
`default_nettype wire
