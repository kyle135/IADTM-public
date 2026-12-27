//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ps1_zedboard_ps7.sv
//  Module:      ps1_zedboard_ps7
//  Description:
//      The Zynq PS for the PS1 on the ZedBoard (FEAT-091, decision D1 of
//      iadtm_ip/units/consoles/ps1/doc/PS1_VRAM_512_PLAN.md): ../../hdl/zedboard_ps7_hp0.sv
//      with a second port, S_AXI_HP1, so VRAM (ps1_vram_ddr) has its own way into the PS DDR
//      beside main RAM, BIOS and sound RAM (ps1_ddr) on HP0; the DDR controller
//      interleaves them. Both are AXI3 slaves, 64 bits, onto the PS DDR (512 MB at
//      0000_0000h), on one PL clock, i_aclk. As the HP0 wrapper: the PS7 primitive is
//      instantiated directly, ps7_init (tcl/ps7_program.tcl) sets up the DDR, and
//      o_fclk_resetn (FCLK_RESET0_N) is low until ps7_post_config has turned the PS-PL
//      level shifters on. The SNES, Neo Geo and Saturn tops keep zedboard_ps7_hp0.
//      Outside Vivado nothing answers: valid/ready outputs stay low.
//
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_zedboard_ps7
(   //------------------------------------------//---------------------------------------
    // Both ports' clock                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_aclk,               // [CLK] HP0 and HP1 clock (from the PL)
    //------------------------------------------//---------------------------------------
    // S_AXI_HP0: main RAM, BIOS, sound RAM     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_hp0_araddr,
    input  wire  [5:0]    i_hp0_arid,
    input  wire  [3:0]    i_hp0_arlen,              // Beats - 1 (AXI3: up to 16)
    input  wire  [1:0]    i_hp0_arsize,             // 2'b11: 8 bytes a beat
    input  wire  [1:0]    i_hp0_arburst,            // 2'b01 INCR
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
    input  wire  [3:0]    i_hp1_arlen,              // Beats - 1 (AXI3: up to 16)
    input  wire  [1:0]    i_hp1_arsize,             // 2'b11: 8 bytes a beat
    input  wire  [1:0]    i_hp1_arburst,            // 2'b01 INCR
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
        .SAXIHP0ARADDR        ( i_hp0_araddr    ), .SAXIHP0ARBURST ( i_hp0_arburst ), .SAXIHP0ARCACHE ( 4'b0011 ),
        .SAXIHP0ARID          ( i_hp0_arid      ), .SAXIHP0ARLEN   ( i_hp0_arlen   ), .SAXIHP0ARLOCK  ( 2'b00   ),
        .SAXIHP0ARPROT        ( 3'b000      ), .SAXIHP0ARQOS   ( 4'd0      ), .SAXIHP0ARSIZE  ( i_hp0_arsize ),
        .SAXIHP0ARVALID       ( i_hp0_arvalid   ), .SAXIHP0ARREADY ( o_hp0_arready ),
        .SAXIHP0RDATA         ( o_hp0_rdata     ), .SAXIHP0RID     ( o_hp0_rid     ), .SAXIHP0RLAST   ( o_hp0_rlast ),
        .SAXIHP0RRESP         ( o_hp0_rresp     ), .SAXIHP0RVALID  ( o_hp0_rvalid  ), .SAXIHP0RREADY  ( i_hp0_rready ),
        .SAXIHP0AWADDR        ( i_hp0_awaddr    ), .SAXIHP0AWBURST ( i_hp0_awburst ), .SAXIHP0AWCACHE ( 4'b0011 ),
        .SAXIHP0AWID          ( i_hp0_awid      ), .SAXIHP0AWLEN   ( i_hp0_awlen   ), .SAXIHP0AWLOCK  ( 2'b00   ),
        .SAXIHP0AWPROT        ( 3'b000      ), .SAXIHP0AWQOS   ( 4'd0      ), .SAXIHP0AWSIZE  ( i_hp0_awsize ),
        .SAXIHP0AWVALID       ( i_hp0_awvalid   ), .SAXIHP0AWREADY ( o_hp0_awready ),
        .SAXIHP0WDATA         ( i_hp0_wdata     ), .SAXIHP0WID     ( i_hp0_wid     ), .SAXIHP0WLAST   ( i_hp0_wlast ),
        .SAXIHP0WSTRB         ( i_hp0_wstrb     ), .SAXIHP0WVALID  ( i_hp0_wvalid  ), .SAXIHP0WREADY  ( o_hp0_wready ),
        .SAXIHP0BID           ( o_hp0_bid       ), .SAXIHP0BRESP   ( o_hp0_bresp   ), .SAXIHP0BVALID  ( o_hp0_bvalid ),
        .SAXIHP0BREADY        ( i_hp0_bready    ),
        .SAXIHP0RDISSUECAP1EN ( 1'b0        ), .SAXIHP0WRISSUECAP1EN ( 1'b0 ),
        .SAXIHP0ARESETN       (             ), .SAXIHP0RACOUNT ( ), .SAXIHP0RCOUNT ( ),
        .SAXIHP0WACOUNT       (             ), .SAXIHP0WCOUNT  ( ),
        .SAXIHP1ACLK          ( i_aclk      ),
        .SAXIHP1ARADDR        ( i_hp1_araddr    ), .SAXIHP1ARBURST ( i_hp1_arburst ), .SAXIHP1ARCACHE ( 4'b0011 ),
        .SAXIHP1ARID          ( i_hp1_arid      ), .SAXIHP1ARLEN   ( i_hp1_arlen   ), .SAXIHP1ARLOCK  ( 2'b00   ),
        .SAXIHP1ARPROT        ( 3'b000      ), .SAXIHP1ARQOS   ( 4'd0      ), .SAXIHP1ARSIZE  ( i_hp1_arsize ),
        .SAXIHP1ARVALID       ( i_hp1_arvalid   ), .SAXIHP1ARREADY ( o_hp1_arready ),
        .SAXIHP1RDATA         ( o_hp1_rdata     ), .SAXIHP1RID     ( o_hp1_rid     ), .SAXIHP1RLAST   ( o_hp1_rlast ),
        .SAXIHP1RRESP         ( o_hp1_rresp     ), .SAXIHP1RVALID  ( o_hp1_rvalid  ), .SAXIHP1RREADY  ( i_hp1_rready ),
        .SAXIHP1AWADDR        ( i_hp1_awaddr    ), .SAXIHP1AWBURST ( i_hp1_awburst ), .SAXIHP1AWCACHE ( 4'b0011 ),
        .SAXIHP1AWID          ( i_hp1_awid      ), .SAXIHP1AWLEN   ( i_hp1_awlen   ), .SAXIHP1AWLOCK  ( 2'b00   ),
        .SAXIHP1AWPROT        ( 3'b000      ), .SAXIHP1AWQOS   ( 4'd0      ), .SAXIHP1AWSIZE  ( i_hp1_awsize ),
        .SAXIHP1AWVALID       ( i_hp1_awvalid   ), .SAXIHP1AWREADY ( o_hp1_awready ),
        .SAXIHP1WDATA         ( i_hp1_wdata     ), .SAXIHP1WID     ( i_hp1_wid     ), .SAXIHP1WLAST   ( i_hp1_wlast ),
        .SAXIHP1WSTRB         ( i_hp1_wstrb     ), .SAXIHP1WVALID  ( i_hp1_wvalid  ), .SAXIHP1WREADY  ( o_hp1_wready ),
        .SAXIHP1BID           ( o_hp1_bid       ), .SAXIHP1BRESP   ( o_hp1_bresp   ), .SAXIHP1BVALID  ( o_hp1_bvalid ),
        .SAXIHP1BREADY        ( i_hp1_bready    ),
        .SAXIHP1RDISSUECAP1EN ( 1'b0        ), .SAXIHP1WRISSUECAP1EN ( 1'b0 ),
        .SAXIHP1ARESETN       (             ), .SAXIHP1RACOUNT ( ), .SAXIHP1RCOUNT ( ),
        .SAXIHP1WACOUNT       (             ), .SAXIHP1WCOUNT  ( ),
        .EMIOGPIOI            ( i_gpio      ), .EMIOGPIOO ( w_gpio_o ), .EMIOGPIOTN ( w_gpio_tn ),
        .FCLKRESETN           ( w_fclk_resetn ));
    assign o_fclk_resetn = w_fclk_resetn[0];
`else
    assign o_hp0_arready = 1'b0;  assign o_hp0_rdata  = '0;   assign o_hp0_rid   = '0;
    assign o_hp0_rresp   = 2'b00; assign o_hp0_rlast  = 1'b0; assign o_hp0_rvalid = 1'b0;
    assign o_hp0_awready = 1'b0;  assign o_hp0_wready = 1'b0;
    assign o_hp0_bid     = '0;    assign o_hp0_bresp  = 2'b00; assign o_hp0_bvalid = 1'b0;
    assign o_hp1_arready = 1'b0;  assign o_hp1_rdata  = '0;   assign o_hp1_rid   = '0;
    assign o_hp1_rresp   = 2'b00; assign o_hp1_rlast  = 1'b0; assign o_hp1_rvalid = 1'b0;
    assign o_hp1_awready = 1'b0;  assign o_hp1_wready = 1'b0;
    assign o_hp1_bid     = '0;    assign o_hp1_bresp  = 2'b00; assign o_hp1_bvalid = 1'b0;
    assign o_fclk_resetn = 1'b1;
    assign o_gpio    = '0;
`endif

endmodule
`default_nettype wire
