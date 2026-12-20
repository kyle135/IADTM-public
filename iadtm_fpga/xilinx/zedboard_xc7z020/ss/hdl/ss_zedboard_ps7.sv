//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_zedboard_ps7.sv
//  Module:      ss_zedboard_ps7
//  Description:
//      The Zynq PS for the Saturn (Gate 6 step 2, iadtm_ip/units/consoles/ss/doc/
//      SS_GATE6.md): as ../../hdl/zedboard_ps7_hp0.sv, which describes it, with a second
//      AXI3 slave onto the same DDR. HP0 has the C-bus memories and sound RAM, HP1 has
//      VDP1's. Nothing orders one port against the other.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_zedboard_ps7
(   input  wire           i_aclk,               // [CLK] Both ports' clock (from the PL)
    //------------------------------------------//---------------------------------------
    // S_AXI_HP0: AXI3 slave, 64 bits           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_h0_araddr,
    input  wire  [5:0]    i_h0_arid,
    input  wire  [3:0]    i_h0_arlen,
    input  wire  [1:0]    i_h0_arsize,
    input  wire  [1:0]    i_h0_arburst,
    input  wire           i_h0_arvalid,
    output wire           o_h0_arready,
    output wire  [63:0]   o_h0_rdata,
    output wire  [5:0]    o_h0_rid,
    output wire  [1:0]    o_h0_rresp,
    output wire           o_h0_rlast,
    output wire           o_h0_rvalid,
    input  wire           i_h0_rready,
    input  wire  [31:0]   i_h0_awaddr,
    input  wire  [5:0]    i_h0_awid,
    input  wire  [3:0]    i_h0_awlen,
    input  wire  [1:0]    i_h0_awsize,
    input  wire  [1:0]    i_h0_awburst,
    input  wire           i_h0_awvalid,
    output wire           o_h0_awready,
    input  wire  [63:0]   i_h0_wdata,
    input  wire  [5:0]    i_h0_wid,
    input  wire  [7:0]    i_h0_wstrb,
    input  wire           i_h0_wlast,
    input  wire           i_h0_wvalid,
    output wire           o_h0_wready,
    output wire  [5:0]    o_h0_bid,
    output wire  [1:0]    o_h0_bresp,
    output wire           o_h0_bvalid,
    input  wire           i_h0_bready,
    //------------------------------------------//---------------------------------------
    // S_AXI_HP1: AXI3 slave, 64 bits           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_h1_araddr,
    input  wire  [5:0]    i_h1_arid,
    input  wire  [3:0]    i_h1_arlen,
    input  wire  [1:0]    i_h1_arsize,
    input  wire  [1:0]    i_h1_arburst,
    input  wire           i_h1_arvalid,
    output wire           o_h1_arready,
    output wire  [63:0]   o_h1_rdata,
    output wire  [5:0]    o_h1_rid,
    output wire  [1:0]    o_h1_rresp,
    output wire           o_h1_rlast,
    output wire           o_h1_rvalid,
    input  wire           i_h1_rready,
    input  wire  [31:0]   i_h1_awaddr,
    input  wire  [5:0]    i_h1_awid,
    input  wire  [3:0]    i_h1_awlen,
    input  wire  [1:0]    i_h1_awsize,
    input  wire  [1:0]    i_h1_awburst,
    input  wire           i_h1_awvalid,
    output wire           o_h1_awready,
    input  wire  [63:0]   i_h1_wdata,
    input  wire  [5:0]    i_h1_wid,
    input  wire  [7:0]    i_h1_wstrb,
    input  wire           i_h1_wlast,
    input  wire           i_h1_wvalid,
    output wire           o_h1_wready,
    output wire  [5:0]    o_h1_bid,
    output wire  [1:0]    o_h1_bresp,
    output wire           o_h1_bvalid,
    input  wire           i_h1_bready,
    //------------------------------------------//---------------------------------------
    // PS to PL                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_fclk_resetn,        // FCLK_RESET0_N: low until ps7_post_config
    input  wire  [63:0]   i_gpio,               // EMIO, to DATA_2_RO, DATA_3_RO
    output wire  [63:0]   o_gpio                // DATA_2, DATA_3 where DIRM and OEN are set
);

`ifdef XILINX_VIVADO
    wire  [3:0]           w_fclk_resetn;
    wire  [63:0]          w_gpio_o, w_gpio_tn;        // TN: 1 where DIRM and OEN drive
    assign o_gpio = w_gpio_o & w_gpio_tn;
    PS7 u_ps7 (
        .SAXIHP0ACLK          ( i_aclk      ),
        .SAXIHP0ARADDR        ( i_h0_araddr    ), .SAXIHP0ARBURST ( i_h0_arburst ), .SAXIHP0ARCACHE ( 4'b0011 ),
        .SAXIHP0ARID          ( i_h0_arid      ), .SAXIHP0ARLEN   ( i_h0_arlen   ), .SAXIHP0ARLOCK  ( 2'b00   ),
        .SAXIHP0ARPROT        ( 3'b000      ), .SAXIHP0ARQOS   ( 4'd0      ), .SAXIHP0ARSIZE  ( i_h0_arsize ),
        .SAXIHP0ARVALID       ( i_h0_arvalid   ), .SAXIHP0ARREADY ( o_h0_arready ),
        .SAXIHP0RDATA         ( o_h0_rdata     ), .SAXIHP0RID     ( o_h0_rid     ), .SAXIHP0RLAST   ( o_h0_rlast ),
        .SAXIHP0RRESP         ( o_h0_rresp     ), .SAXIHP0RVALID  ( o_h0_rvalid  ), .SAXIHP0RREADY  ( i_h0_rready ),
        .SAXIHP0AWADDR        ( i_h0_awaddr    ), .SAXIHP0AWBURST ( i_h0_awburst ), .SAXIHP0AWCACHE ( 4'b0011 ),
        .SAXIHP0AWID          ( i_h0_awid      ), .SAXIHP0AWLEN   ( i_h0_awlen   ), .SAXIHP0AWLOCK  ( 2'b00   ),
        .SAXIHP0AWPROT        ( 3'b000      ), .SAXIHP0AWQOS   ( 4'd0      ), .SAXIHP0AWSIZE  ( i_h0_awsize ),
        .SAXIHP0AWVALID       ( i_h0_awvalid   ), .SAXIHP0AWREADY ( o_h0_awready ),
        .SAXIHP0WDATA         ( i_h0_wdata     ), .SAXIHP0WID     ( i_h0_wid     ), .SAXIHP0WLAST   ( i_h0_wlast ),
        .SAXIHP0WSTRB         ( i_h0_wstrb     ), .SAXIHP0WVALID  ( i_h0_wvalid  ), .SAXIHP0WREADY  ( o_h0_wready ),
        .SAXIHP0BID           ( o_h0_bid       ), .SAXIHP0BRESP   ( o_h0_bresp   ), .SAXIHP0BVALID  ( o_h0_bvalid ),
        .SAXIHP0BREADY        ( i_h0_bready    ),
        .SAXIHP0RDISSUECAP1EN ( 1'b0        ), .SAXIHP0WRISSUECAP1EN ( 1'b0 ),
        .SAXIHP0ARESETN       (             ), .SAXIHP0RACOUNT ( ), .SAXIHP0RCOUNT ( ),
        .SAXIHP0WACOUNT       (             ), .SAXIHP0WCOUNT  ( ),
        .SAXIHP1ACLK          ( i_aclk      ),
        .SAXIHP1ARADDR        ( i_h1_araddr    ), .SAXIHP1ARBURST ( i_h1_arburst ), .SAXIHP1ARCACHE ( 4'b0011 ),
        .SAXIHP1ARID          ( i_h1_arid      ), .SAXIHP1ARLEN   ( i_h1_arlen   ), .SAXIHP1ARLOCK  ( 2'b00   ),
        .SAXIHP1ARPROT        ( 3'b000      ), .SAXIHP1ARQOS   ( 4'd0      ), .SAXIHP1ARSIZE  ( i_h1_arsize ),
        .SAXIHP1ARVALID       ( i_h1_arvalid   ), .SAXIHP1ARREADY ( o_h1_arready ),
        .SAXIHP1RDATA         ( o_h1_rdata     ), .SAXIHP1RID     ( o_h1_rid     ), .SAXIHP1RLAST   ( o_h1_rlast ),
        .SAXIHP1RRESP         ( o_h1_rresp     ), .SAXIHP1RVALID  ( o_h1_rvalid  ), .SAXIHP1RREADY  ( i_h1_rready ),
        .SAXIHP1AWADDR        ( i_h1_awaddr    ), .SAXIHP1AWBURST ( i_h1_awburst ), .SAXIHP1AWCACHE ( 4'b0011 ),
        .SAXIHP1AWID          ( i_h1_awid      ), .SAXIHP1AWLEN   ( i_h1_awlen   ), .SAXIHP1AWLOCK  ( 2'b00   ),
        .SAXIHP1AWPROT        ( 3'b000      ), .SAXIHP1AWQOS   ( 4'd0      ), .SAXIHP1AWSIZE  ( i_h1_awsize ),
        .SAXIHP1AWVALID       ( i_h1_awvalid   ), .SAXIHP1AWREADY ( o_h1_awready ),
        .SAXIHP1WDATA         ( i_h1_wdata     ), .SAXIHP1WID     ( i_h1_wid     ), .SAXIHP1WLAST   ( i_h1_wlast ),
        .SAXIHP1WSTRB         ( i_h1_wstrb     ), .SAXIHP1WVALID  ( i_h1_wvalid  ), .SAXIHP1WREADY  ( o_h1_wready ),
        .SAXIHP1BID           ( o_h1_bid       ), .SAXIHP1BRESP   ( o_h1_bresp   ), .SAXIHP1BVALID  ( o_h1_bvalid ),
        .SAXIHP1BREADY        ( i_h1_bready    ),
        .SAXIHP1RDISSUECAP1EN ( 1'b0        ), .SAXIHP1WRISSUECAP1EN ( 1'b0 ),
        .SAXIHP1ARESETN       (             ), .SAXIHP1RACOUNT ( ), .SAXIHP1RCOUNT ( ),
        .SAXIHP1WACOUNT       (             ), .SAXIHP1WCOUNT  ( ),
        .EMIOGPIOI            ( i_gpio      ), .EMIOGPIOO ( w_gpio_o ), .EMIOGPIOTN ( w_gpio_tn ),
        .FCLKRESETN           ( w_fclk_resetn ));
    assign o_fclk_resetn = w_fclk_resetn[0];
`else
    assign o_h0_arready = 1'b0;
    assign o_h0_rdata = '0;
    assign o_h0_rid = '0;
    assign o_h0_rresp = 2'b00;
    assign o_h0_rlast = 1'b0;
    assign o_h0_rvalid = 1'b0;
    assign o_h0_awready = 1'b0;
    assign o_h0_wready = 1'b0;
    assign o_h0_bid = '0;
    assign o_h0_bresp = 2'b00;
    assign o_h0_bvalid = 1'b0;
    assign o_h1_arready = 1'b0;
    assign o_h1_rdata = '0;
    assign o_h1_rid = '0;
    assign o_h1_rresp = 2'b00;
    assign o_h1_rlast = 1'b0;
    assign o_h1_rvalid = 1'b0;
    assign o_h1_awready = 1'b0;
    assign o_h1_wready = 1'b0;
    assign o_h1_bid = '0;
    assign o_h1_bresp = 2'b00;
    assign o_h1_bvalid = 1'b0;
    assign o_fclk_resetn = 1'b1;
    assign o_gpio = '0;
`endif

endmodule
`default_nettype wire
