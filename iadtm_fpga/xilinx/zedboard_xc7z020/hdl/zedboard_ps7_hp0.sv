//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        zedboard_ps7_hp0.sv
//  Module:      zedboard_ps7_hp0
//  Description:
//      The Zynq PS on a ZedBoard top, only for its S_AXI_HP0 port: an AXI3 slave, 64 bits,
//      onto the PS DDR (512 MB at 0x0000_0000; keep PL buffers well above the low 1 MB).
//      The PS7 primitive is instantiated directly (no block design), so the non-project
//      flow needs nothing but this file. Its DDR and MIO pins are the PS's own and are set
//      up by ps7_init, not by the bitstream: run tcl/ps7_program.tcl (xsdb) to load a
//      bitstream that uses this, or the HP port never answers.
//      i_aclk is any PL clock (the port has its own clock crossing inside the PS).
//      o_fclk_resetn is the PS's FCLK_RESET0_N, low until ps7_post_config has turned the
//      PS-PL level shifters on: an AXI master that starts at once after configuration
//      should stay in reset until it is high, or its first requests go to a port that
//      cannot see them (seen with the PS1, 2026-12-06).
//      Outside Vivado (simulation, lint) nothing answers: valid/ready outputs stay low.
//
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_ps7_hp0
(   //------------------------------------------//---------------------------------------
    // AXI3 slave, 64 bits                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_aclk,               // [CLK] HP0 clock (from the PL)
    input  wire  [31:0]   i_araddr,
    input  wire  [5:0]    i_arid,
    input  wire  [3:0]    i_arlen,              // Beats - 1 (AXI3: up to 16)
    input  wire  [1:0]    i_arsize,             // 2'b11: 8 bytes a beat
    input  wire  [1:0]    i_arburst,            // 2'b01 INCR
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
    //------------------------------------------//---------------------------------------
    // PS to PL                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_fclk_resetn,        // FCLK_RESET0_N: low until ps7_post_config
    //------------------------------------------//---------------------------------------
    // PS GPIO banks 2 and 3 (EMIO), which xsdb reaches with mrd and mwr and no PS software
    //------------------------------------------//---------------------------------------
    input  wire  [63:0]   i_gpio,               // To DATA_2_RO, DATA_3_RO (0xE000A068, 6C)
    output wire  [63:0]   o_gpio                // DATA_2, DATA_3 where DIRM and OEN are set, else 0
);

`ifdef XILINX_VIVADO
    wire  [3:0]           w_fclk_resetn;
    wire  [63:0]          w_gpio_o, w_gpio_tn;        // TN: 1 where DIRM and OEN drive
    assign o_gpio = w_gpio_o & w_gpio_tn;
    PS7 u_ps7 (
        .SAXIHP0ACLK          ( i_aclk      ),
        .SAXIHP0ARADDR        ( i_araddr    ), .SAXIHP0ARBURST ( i_arburst ), .SAXIHP0ARCACHE ( 4'b0011 ),
        .SAXIHP0ARID          ( i_arid      ), .SAXIHP0ARLEN   ( i_arlen   ), .SAXIHP0ARLOCK  ( 2'b00   ),
        .SAXIHP0ARPROT        ( 3'b000      ), .SAXIHP0ARQOS   ( 4'd0      ), .SAXIHP0ARSIZE  ( i_arsize ),
        .SAXIHP0ARVALID       ( i_arvalid   ), .SAXIHP0ARREADY ( o_arready ),
        .SAXIHP0RDATA         ( o_rdata     ), .SAXIHP0RID     ( o_rid     ), .SAXIHP0RLAST   ( o_rlast ),
        .SAXIHP0RRESP         ( o_rresp     ), .SAXIHP0RVALID  ( o_rvalid  ), .SAXIHP0RREADY  ( i_rready ),
        .SAXIHP0AWADDR        ( i_awaddr    ), .SAXIHP0AWBURST ( i_awburst ), .SAXIHP0AWCACHE ( 4'b0011 ),
        .SAXIHP0AWID          ( i_awid      ), .SAXIHP0AWLEN   ( i_awlen   ), .SAXIHP0AWLOCK  ( 2'b00   ),
        .SAXIHP0AWPROT        ( 3'b000      ), .SAXIHP0AWQOS   ( 4'd0      ), .SAXIHP0AWSIZE  ( i_awsize ),
        .SAXIHP0AWVALID       ( i_awvalid   ), .SAXIHP0AWREADY ( o_awready ),
        .SAXIHP0WDATA         ( i_wdata     ), .SAXIHP0WID     ( i_wid     ), .SAXIHP0WLAST   ( i_wlast ),
        .SAXIHP0WSTRB         ( i_wstrb     ), .SAXIHP0WVALID  ( i_wvalid  ), .SAXIHP0WREADY  ( o_wready ),
        .SAXIHP0BID           ( o_bid       ), .SAXIHP0BRESP   ( o_bresp   ), .SAXIHP0BVALID  ( o_bvalid ),
        .SAXIHP0BREADY        ( i_bready    ),
        .SAXIHP0RDISSUECAP1EN ( 1'b0        ), .SAXIHP0WRISSUECAP1EN ( 1'b0 ),
        .SAXIHP0ARESETN       (             ), .SAXIHP0RACOUNT ( ), .SAXIHP0RCOUNT ( ),
        .SAXIHP0WACOUNT       (             ), .SAXIHP0WCOUNT  ( ),
        .EMIOGPIOI            ( i_gpio      ), .EMIOGPIOO ( w_gpio_o ), .EMIOGPIOTN ( w_gpio_tn ),
        .FCLKRESETN           ( w_fclk_resetn ));
    assign o_fclk_resetn = w_fclk_resetn[0];
`else
    assign o_arready = 1'b0;  assign o_rdata  = '0;   assign o_rid   = '0;
    assign o_rresp   = 2'b00; assign o_rlast  = 1'b0; assign o_rvalid = 1'b0;
    assign o_awready = 1'b0;  assign o_wready = 1'b0;
    assign o_bid     = '0;    assign o_bresp  = 2'b00; assign o_bvalid = 1'b0;
    assign o_fclk_resetn = 1'b1;
    assign o_gpio    = '0;
`endif

endmodule
`default_nettype wire
