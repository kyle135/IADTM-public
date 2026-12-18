//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ps1_zedboard_ps7_model.sv
//  Module:      ps1_zedboard_ps7 (simulation stand-in)
//  Description:
//      For the board bench only: the same module name and ports as
//      ../hdl/ps1_zedboard_ps7.sv, compiled in its place. Each HP port is the PS1's AXI
//      memory model (iadtm_ip ps1 hvl/ps1_axi_mem_model.sv, random latency): u_mem on HP0
//      answers from 0100_0000h (8 MB: main RAM, BIOS, sound RAM), u_vmem on HP1 from
//      0180_0000h (1 MB: VRAM). In the PS they are one DDR; here the two ranges do not
//      meet, so two memories behave as one. The bench preloads u_mem.mem.
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_zedboard_ps7
(   //------------------------------------------//---------------------------------------
    // Both ports' clock                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_aclk,
    //------------------------------------------//---------------------------------------
    // S_AXI_HP0: main RAM, BIOS, sound RAM     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_hp0_araddr,
    input  wire  [5:0]    i_hp0_arid,
    input  wire  [3:0]    i_hp0_arlen,
    input  wire  [1:0]    i_hp0_arsize,
    input  wire  [1:0]    i_hp0_arburst,
    input  wire           i_hp0_arvalid,
    output wire           o_hp0_arready,
    output wire  [63:0]   o_hp0_rdata,
    output wire  [5:0]    o_hp0_rid,
    output wire  [1:0]    o_hp0_rresp,
    output wire           o_hp0_rlast,
    output wire           o_hp0_rvalid,
    input  wire           i_hp0_rready,
    input  wire  [31:0]   i_hp0_awaddr,
    input  wire  [5:0]    i_hp0_awid,
    input  wire  [3:0]    i_hp0_awlen,
    input  wire  [1:0]    i_hp0_awsize,
    input  wire  [1:0]    i_hp0_awburst,
    input  wire           i_hp0_awvalid,
    output wire           o_hp0_awready,
    input  wire  [63:0]   i_hp0_wdata,
    input  wire  [5:0]    i_hp0_wid,
    input  wire  [7:0]    i_hp0_wstrb,
    input  wire           i_hp0_wlast,
    input  wire           i_hp0_wvalid,
    output wire           o_hp0_wready,
    output wire  [5:0]    o_hp0_bid,
    output wire  [1:0]    o_hp0_bresp,
    output wire           o_hp0_bvalid,
    input  wire           i_hp0_bready,
    //------------------------------------------//---------------------------------------
    // S_AXI_HP1: VRAM                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_hp1_araddr,
    input  wire  [5:0]    i_hp1_arid,
    input  wire  [3:0]    i_hp1_arlen,
    input  wire  [1:0]    i_hp1_arsize,
    input  wire  [1:0]    i_hp1_arburst,
    input  wire           i_hp1_arvalid,
    output wire           o_hp1_arready,
    output wire  [63:0]   o_hp1_rdata,
    output wire  [5:0]    o_hp1_rid,
    output wire  [1:0]    o_hp1_rresp,
    output wire           o_hp1_rlast,
    output wire           o_hp1_rvalid,
    input  wire           i_hp1_rready,
    input  wire  [31:0]   i_hp1_awaddr,
    input  wire  [5:0]    i_hp1_awid,
    input  wire  [3:0]    i_hp1_awlen,
    input  wire  [1:0]    i_hp1_awsize,
    input  wire  [1:0]    i_hp1_awburst,
    input  wire           i_hp1_awvalid,
    output wire           o_hp1_awready,
    input  wire  [63:0]   i_hp1_wdata,
    input  wire  [5:0]    i_hp1_wid,
    input  wire  [7:0]    i_hp1_wstrb,
    input  wire           i_hp1_wlast,
    input  wire           i_hp1_wvalid,
    output wire           o_hp1_wready,
    output wire  [5:0]    o_hp1_bid,
    output wire  [1:0]    o_hp1_bresp,
    output wire           o_hp1_bvalid,
    input  wire           i_hp1_bready,
    //------------------------------------------//---------------------------------------
    // PS to PL                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_fclk_resetn,
    //------------------------------------------//---------------------------------------

    //------------------------------------------//---------------------------------------
    input  wire  [63:0]   i_gpio,
    output wire  [63:0]   o_gpio
);

    logic [63:0] r_gpio = '0;                   // the bench writes it, as xsdb writes DATA_2
    assign o_gpio = r_gpio;
    wire  _unused_gpio = &{1'b0, i_gpio};
    logic [3:0] r_por = 4'd0;                   // the PS is up before the PL
    always_ff @(posedge i_aclk) if (!(&r_por)) r_por <= r_por + 4'd1;

    ps1_axi_mem_model #(.BASE(32'h0100_0000), .WORDS(1 << 20)) u_mem (
        .i_clk     ( i_aclk    ), .i_rst_n   ( &r_por    ),
        .i_araddr  ( i_hp0_araddr  ), .i_arid    ( i_hp0_arid    ), .i_arlen   ( i_hp0_arlen   ),
        .i_arsize  ( i_hp0_arsize  ), .i_arburst ( i_hp0_arburst ), .i_arvalid ( i_hp0_arvalid ),
        .o_arready ( o_hp0_arready ), .o_rdata   ( o_hp0_rdata   ), .o_rid     ( o_hp0_rid     ),
        .o_rresp   ( o_hp0_rresp   ), .o_rlast   ( o_hp0_rlast   ), .o_rvalid  ( o_hp0_rvalid  ),
        .i_rready  ( i_hp0_rready  ),
        .i_awaddr  ( i_hp0_awaddr  ), .i_awid    ( i_hp0_awid    ), .i_awlen   ( i_hp0_awlen   ),
        .i_awsize  ( i_hp0_awsize  ), .i_awburst ( i_hp0_awburst ), .i_awvalid ( i_hp0_awvalid ),
        .o_awready ( o_hp0_awready ), .i_wdata   ( i_hp0_wdata   ), .i_wid     ( i_hp0_wid     ),
        .i_wstrb   ( i_hp0_wstrb   ), .i_wlast   ( i_hp0_wlast   ), .i_wvalid  ( i_hp0_wvalid  ),
        .o_wready  ( o_hp0_wready  ), .o_bid     ( o_hp0_bid     ), .o_bresp   ( o_hp0_bresp   ),
        .o_bvalid  ( o_hp0_bvalid  ), .i_bready  ( i_hp0_bready  ));

    ps1_axi_mem_model #(.BASE(32'h0180_0000), .WORDS(1 << 17)) u_vmem (
        .i_clk     ( i_aclk    ), .i_rst_n   ( &r_por    ),
        .i_araddr  ( i_hp1_araddr  ), .i_arid    ( i_hp1_arid    ), .i_arlen   ( i_hp1_arlen   ),
        .i_arsize  ( i_hp1_arsize  ), .i_arburst ( i_hp1_arburst ), .i_arvalid ( i_hp1_arvalid ),
        .o_arready ( o_hp1_arready ), .o_rdata   ( o_hp1_rdata   ), .o_rid     ( o_hp1_rid     ),
        .o_rresp   ( o_hp1_rresp   ), .o_rlast   ( o_hp1_rlast   ), .o_rvalid  ( o_hp1_rvalid  ),
        .i_rready  ( i_hp1_rready  ),
        .i_awaddr  ( i_hp1_awaddr  ), .i_awid    ( i_hp1_awid    ), .i_awlen   ( i_hp1_awlen   ),
        .i_awsize  ( i_hp1_awsize  ), .i_awburst ( i_hp1_awburst ), .i_awvalid ( i_hp1_awvalid ),
        .o_awready ( o_hp1_awready ), .i_wdata   ( i_hp1_wdata   ), .i_wid     ( i_hp1_wid     ),
        .i_wstrb   ( i_hp1_wstrb   ), .i_wlast   ( i_hp1_wlast   ), .i_wvalid  ( i_hp1_wvalid  ),
        .o_wready  ( o_hp1_wready  ), .o_bid     ( o_hp1_bid     ), .o_bresp   ( o_hp1_bresp   ),
        .o_bvalid  ( o_hp1_bvalid  ), .i_bready  ( i_hp1_bready  ));

    assign o_fclk_resetn = 1'b1;
endmodule
`default_nettype wire
