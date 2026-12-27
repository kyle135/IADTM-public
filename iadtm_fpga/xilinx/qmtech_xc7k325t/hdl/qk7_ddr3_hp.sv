//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_ddr3_hp.sv
//  Module:      qk7_ddr3_hp
//  Description:
//      The board's memory port for the consoles, in place of the ZedBoard's ARM side: the
//      ports of zedboard_xc7z020/hdl/ps1_zedboard_ps7.sv, name for name (two AXI3
//      slaves of 64 bits on the console's clock, o_fclk_resetn, 64 GPIO bits each way),
//      then what the Zynq had inside and this board does not: a 200 MHz clock and the
//      DDR3's pins. In it Vivado's DDR3 controller (ddr3_mig, from mig/ddr3_mig.prj), the
//      bridge (qk7_hp_bridge) and the JTAG loader (qk7_jtag_mem), which also carries the
//      GPIO that xsdb reached through the ARM.
//
//      A console with one port ties the other's VALIDs low and its READYs high. The Saturn
//      has a third, HP2 = 1; without it that port does nothing and is not built.
//      o_fclk_resetn is low until the DDR3 has calibrated (under a second after
//      configuration) and rises on i_aclk: hold the console in reset with it, as on the
//      ZedBoard. Until then no READY is given either.
//      The DDR3 is 256 MB at 0; address bits 31 to 28 are dropped.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_ddr3_hp
#(  parameter bit HP2 = 1'b0                    // 1: the third port is there (the Saturn's)
)
(   //------------------------------------------//---------------------------------------
    // Both ports' clock                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_aclk,               // [CLK] The console's clock, any frequency
                                                // up to the controller's 100 MHz
    //------------------------------------------//---------------------------------------
    // S_AXI_HP0's stand-in (i_aclk)            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_hp0_araddr,         // Byte address (bits 27:0 used)
    input  wire  [5:0]    i_hp0_arid,
    input  wire  [3:0]    i_hp0_arlen,          // Beats - 1 (AXI3: up to 16)
    input  wire  [1:0]    i_hp0_arsize,         // 2'b11: 8 bytes a beat
    input  wire  [1:0]    i_hp0_arburst,        // 2'b01 INCR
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
    input  wire  [5:0]    i_hp0_wid,            // Not used: data comes in address order
    input  wire  [7:0]    i_hp0_wstrb,
    input  wire           i_hp0_wlast,
    input  wire           i_hp0_wvalid,
    output wire           o_hp0_wready,
    output wire  [5:0]    o_hp0_bid,
    output wire  [1:0]    o_hp0_bresp,
    output wire           o_hp0_bvalid,
    input  wire           i_hp0_bready,
    //------------------------------------------//---------------------------------------
    // S_AXI_HP1's stand-in (i_aclk)            // Descriptions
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
    // S_AXI_HP2's stand-in (i_aclk)            // Only with HP2 = 1
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_hp2_araddr,
    input  wire  [5:0]    i_hp2_arid,
    input  wire  [3:0]    i_hp2_arlen,
    input  wire  [1:0]    i_hp2_arsize,
    input  wire  [1:0]    i_hp2_arburst,
    input  wire           i_hp2_arvalid,
    output wire           o_hp2_arready,
    output wire  [63:0]   o_hp2_rdata,
    output wire  [5:0]    o_hp2_rid,
    output wire  [1:0]    o_hp2_rresp,
    output wire           o_hp2_rlast,
    output wire           o_hp2_rvalid,
    input  wire           i_hp2_rready,
    input  wire  [31:0]   i_hp2_awaddr,
    input  wire  [5:0]    i_hp2_awid,
    input  wire  [3:0]    i_hp2_awlen,
    input  wire  [1:0]    i_hp2_awsize,
    input  wire  [1:0]    i_hp2_awburst,
    input  wire           i_hp2_awvalid,
    output wire           o_hp2_awready,
    input  wire  [63:0]   i_hp2_wdata,
    input  wire  [5:0]    i_hp2_wid,
    input  wire  [7:0]    i_hp2_wstrb,
    input  wire           i_hp2_wlast,
    input  wire           i_hp2_wvalid,
    output wire           o_hp2_wready,
    output wire  [5:0]    o_hp2_bid,
    output wire  [1:0]    o_hp2_bresp,
    output wire           o_hp2_bvalid,
    input  wire           i_hp2_bready,
    //------------------------------------------//---------------------------------------
    // As from the PS                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_fclk_resetn,        // Low until the DDR3 is ready (i_aclk)
    input  wire  [63:0]   i_gpio,               // Read over JTAG (tcl/jtag_mem.tcl, gpio_in)
    output wire  [63:0]   o_gpio,               // Written over JTAG (gpio_out); 0 at first
    //------------------------------------------//---------------------------------------
    // What this board needs besides            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_200,            // [CLK] 200 MHz (qk7_clk_rst)
    input  wire           i_mig_rst_n,          // The controller's reset, asynchronous there:
                                                // it calibrates again after it
    output wire           o_err,                // A port was asked for what it can't do (sticky,
                                                // on the controller's clock)
    inout  wire  [15:0]   ddr3_dq,              // DDR3: pins from the controller's constraints
    inout  wire  [1:0]    ddr3_dqs_p,
    inout  wire  [1:0]    ddr3_dqs_n,
    output wire  [13:0]   ddr3_addr,
    output wire  [2:0]    ddr3_ba,
    output wire           ddr3_ras_n,
    output wire           ddr3_cas_n,
    output wire           ddr3_we_n,
    output wire           ddr3_reset_n,
    output wire  [0:0]    ddr3_ck_p,
    output wire  [0:0]    ddr3_ck_n,
    output wire  [0:0]    ddr3_cke,
    output wire  [1:0]    ddr3_dm,
    output wire  [0:0]    ddr3_odt
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int RST_STAGES = 3;              // Reset-release synchroniser depth

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic                 r_ui_rst_n;           // The bridge's reset, on ui_clk
    (* ASYNC_REG = "TRUE" *)
    logic [RST_STAGES-1:0] r_arst_sync;         // The same on i_aclk

    // Wire / connectivity signals
    wire                  w_ui_clk;             // 100 MHz
    wire                  w_ui_rst;
    wire                  w_calib;
    wire                  w_arst_n;
    wire  [27:0]          w_app_addr;
    wire  [2:0]           w_app_cmd;
    wire                  w_app_en;
    wire                  w_app_rdy;
    wire  [127:0]         w_app_wdf_data;
    wire  [15:0]          w_app_wdf_mask;
    wire                  w_app_wdf_wren;
    wire                  w_app_wdf_end;
    wire                  w_app_wdf_rdy;
    wire  [127:0]         w_app_rd_data;
    wire                  w_app_rd_data_valid;
    wire                  w_jt_valid;
    wire                  w_jt_we;
    wire  [23:0]          w_jt_adr;
    wire  [127:0]         w_jt_wdat;
    wire                  w_jt_ready;
    wire                  w_jt_rvalid;
    wire  [127:0]         w_jt_rdat;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_arst_n      = r_arst_sync[RST_STAGES-1];
    assign o_fclk_resetn = w_arst_n;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge w_ui_clk) r_ui_rst_n <= ~w_ui_rst & w_calib;

    // async reset: reset synchroniser (CODING_STANDARDS.md section 11). i_aclk's side
    // leaves its reset after ui_clk's, never before.
    always_ff @(posedge i_aclk, negedge r_ui_rst_n) begin : ARST_SYNC
        if (!r_ui_rst_n) r_arst_sync <= '0;
        else             r_arst_sync <= {r_arst_sync[RST_STAGES-2:0], 1'b1};
    end : ARST_SYNC

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    qk7_hp_bridge #(.HP2(HP2)) u_bridge
    (   .i_aclk(i_aclk), .i_arst_n(w_arst_n), .i_clk(w_ui_clk), .i_rst_n(r_ui_rst_n),
        .o_err(o_err),
        .i_hp0_araddr(i_hp0_araddr), .i_hp0_arid(i_hp0_arid), .i_hp0_arlen(i_hp0_arlen),
        .i_hp0_arsize(i_hp0_arsize), .i_hp0_arburst(i_hp0_arburst), .i_hp0_arvalid(i_hp0_arvalid),
        .o_hp0_arready(o_hp0_arready), .o_hp0_rdata(o_hp0_rdata), .o_hp0_rid(o_hp0_rid),
        .o_hp0_rresp(o_hp0_rresp), .o_hp0_rlast(o_hp0_rlast), .o_hp0_rvalid(o_hp0_rvalid),
        .i_hp0_rready(i_hp0_rready), .i_hp0_awaddr(i_hp0_awaddr), .i_hp0_awid(i_hp0_awid),
        .i_hp0_awlen(i_hp0_awlen), .i_hp0_awsize(i_hp0_awsize), .i_hp0_awburst(i_hp0_awburst),
        .i_hp0_awvalid(i_hp0_awvalid), .o_hp0_awready(o_hp0_awready), .i_hp0_wdata(i_hp0_wdata),
        .i_hp0_wid(i_hp0_wid), .i_hp0_wstrb(i_hp0_wstrb), .i_hp0_wlast(i_hp0_wlast),
        .i_hp0_wvalid(i_hp0_wvalid), .o_hp0_wready(o_hp0_wready), .o_hp0_bid(o_hp0_bid),
        .o_hp0_bresp(o_hp0_bresp), .o_hp0_bvalid(o_hp0_bvalid), .i_hp0_bready(i_hp0_bready),
        .i_hp1_araddr(i_hp1_araddr), .i_hp1_arid(i_hp1_arid), .i_hp1_arlen(i_hp1_arlen),
        .i_hp1_arsize(i_hp1_arsize), .i_hp1_arburst(i_hp1_arburst), .i_hp1_arvalid(i_hp1_arvalid),
        .o_hp1_arready(o_hp1_arready), .o_hp1_rdata(o_hp1_rdata), .o_hp1_rid(o_hp1_rid),
        .o_hp1_rresp(o_hp1_rresp), .o_hp1_rlast(o_hp1_rlast), .o_hp1_rvalid(o_hp1_rvalid),
        .i_hp1_rready(i_hp1_rready), .i_hp1_awaddr(i_hp1_awaddr), .i_hp1_awid(i_hp1_awid),
        .i_hp1_awlen(i_hp1_awlen), .i_hp1_awsize(i_hp1_awsize), .i_hp1_awburst(i_hp1_awburst),
        .i_hp1_awvalid(i_hp1_awvalid), .o_hp1_awready(o_hp1_awready), .i_hp1_wdata(i_hp1_wdata),
        .i_hp1_wid(i_hp1_wid), .i_hp1_wstrb(i_hp1_wstrb), .i_hp1_wlast(i_hp1_wlast),
        .i_hp1_wvalid(i_hp1_wvalid), .o_hp1_wready(o_hp1_wready), .o_hp1_bid(o_hp1_bid),
        .o_hp1_bresp(o_hp1_bresp), .o_hp1_bvalid(o_hp1_bvalid), .i_hp1_bready(i_hp1_bready),
        .i_hp2_araddr(i_hp2_araddr), .i_hp2_arid(i_hp2_arid), .i_hp2_arlen(i_hp2_arlen),
        .i_hp2_arsize(i_hp2_arsize), .i_hp2_arburst(i_hp2_arburst), .i_hp2_arvalid(i_hp2_arvalid),
        .o_hp2_arready(o_hp2_arready), .o_hp2_rdata(o_hp2_rdata), .o_hp2_rid(o_hp2_rid),
        .o_hp2_rresp(o_hp2_rresp), .o_hp2_rlast(o_hp2_rlast), .o_hp2_rvalid(o_hp2_rvalid),
        .i_hp2_rready(i_hp2_rready), .i_hp2_awaddr(i_hp2_awaddr), .i_hp2_awid(i_hp2_awid),
        .i_hp2_awlen(i_hp2_awlen), .i_hp2_awsize(i_hp2_awsize), .i_hp2_awburst(i_hp2_awburst),
        .i_hp2_awvalid(i_hp2_awvalid), .o_hp2_awready(o_hp2_awready), .i_hp2_wdata(i_hp2_wdata),
        .i_hp2_wid(i_hp2_wid), .i_hp2_wstrb(i_hp2_wstrb), .i_hp2_wlast(i_hp2_wlast),
        .i_hp2_wvalid(i_hp2_wvalid), .o_hp2_wready(o_hp2_wready), .o_hp2_bid(o_hp2_bid),
        .o_hp2_bresp(o_hp2_bresp), .o_hp2_bvalid(o_hp2_bvalid), .i_hp2_bready(i_hp2_bready),
        .i_jt_valid(w_jt_valid), .i_jt_we(w_jt_we), .i_jt_adr(w_jt_adr),
        .i_jt_wdat(w_jt_wdat), .o_jt_ready(w_jt_ready), .o_jt_rvalid(w_jt_rvalid),
        .o_jt_rdat(w_jt_rdat),
        .o_app_addr(w_app_addr), .o_app_cmd(w_app_cmd), .o_app_en(w_app_en),
        .i_app_rdy(w_app_rdy), .o_app_wdf_data(w_app_wdf_data),
        .o_app_wdf_mask(w_app_wdf_mask), .o_app_wdf_wren(w_app_wdf_wren),
        .o_app_wdf_end(w_app_wdf_end), .i_app_wdf_rdy(w_app_wdf_rdy),
        .i_app_rd_data(w_app_rd_data), .i_app_rd_data_valid(w_app_rd_data_valid));

    qk7_jtag_mem u_jtag_mem
    (   .i_clk(w_ui_clk), .i_rst_n(r_ui_rst_n), .i_port_err(o_err),
        .o_valid(w_jt_valid), .o_we(w_jt_we), .o_adr(w_jt_adr), .o_wdat(w_jt_wdat),
        .i_ready(w_jt_ready), .i_rvalid(w_jt_rvalid), .i_rdat(w_jt_rdat),
        .i_aclk(i_aclk), .i_gpio(i_gpio), .o_gpio(o_gpio));

    // Generated by tcl/ddr3_mig.tcl; the benches use a model (hvl/).
    ddr3_mig u_ddr3_mig                            //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // DDR3 pins                               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .ddr3_dq            ( ddr3_dq           ), // [IO][16]
        .ddr3_dqs_n         ( ddr3_dqs_n        ), // [IO][2]
        .ddr3_dqs_p         ( ddr3_dqs_p        ), // [IO][2]
        .ddr3_addr          ( ddr3_addr         ), // [O][14]
        .ddr3_ba            ( ddr3_ba           ), // [O][3]
        .ddr3_ras_n         ( ddr3_ras_n        ), // [O][1]
        .ddr3_cas_n         ( ddr3_cas_n        ), // [O][1]
        .ddr3_we_n          ( ddr3_we_n         ), // [O][1]
        .ddr3_reset_n       ( ddr3_reset_n      ), // [O][1]
        .ddr3_ck_p          ( ddr3_ck_p         ), // [O][1]
        .ddr3_ck_n          ( ddr3_ck_n         ), // [O][1]
        .ddr3_cke           ( ddr3_cke          ), // [O][1]
        .ddr3_dm            ( ddr3_dm           ), // [O][2]
        .ddr3_odt           ( ddr3_odt          ), // [O][1]
        //-----------------------------------------//------------------------------------
        // Clocks, resets and status               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .sys_clk_i          ( i_clk_200         ), // [I][1] 200 MHz, also the IDELAY reference
        .sys_rst            ( i_mig_rst_n       ), // [I][1] Active low (mig/ddr3_mig.prj)
        .ui_clk             ( w_ui_clk          ), // [O][1] 100 MHz
        .ui_clk_sync_rst    ( w_ui_rst          ), // [O][1] Active high
        .init_calib_complete( w_calib           ), // [O][1]
        .device_temp        (                   ), // [O][12] XADC code, unused
        //-----------------------------------------//------------------------------------
        // User port                               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .app_addr           ( w_app_addr        ), // [I][28]
        .app_cmd            ( w_app_cmd         ), // [I][3]
        .app_en             ( w_app_en          ), // [I][1]
        .app_rdy            ( w_app_rdy         ), // [O][1]
        .app_wdf_data       ( w_app_wdf_data    ), // [I][128]
        .app_wdf_mask       ( w_app_wdf_mask    ), // [I][16]
        .app_wdf_wren       ( w_app_wdf_wren    ), // [I][1]
        .app_wdf_end        ( w_app_wdf_end     ), // [I][1]
        .app_wdf_rdy        ( w_app_wdf_rdy     ), // [O][1]
        .app_rd_data        ( w_app_rd_data     ), // [O][128]
        .app_rd_data_end    (                   ), // [O][1] Always with valid, at 4:1
        .app_rd_data_valid  ( w_app_rd_data_valid ), // [O][1]
        .app_sr_req         ( 1'b0              ), // [I][1] Reserved, 0
        .app_ref_req        ( 1'b0              ), // [I][1] The controller refreshes by itself
        .app_zq_req         ( 1'b0              ), // [I][1] and calibrates ZQ by itself
        .app_sr_active      (                   ), // [O][1]
        .app_ref_ack        (                   ), // [O][1]
        .app_zq_ack         (                   )); // [O][1]

endmodule : qk7_ddr3_hp
`default_nettype wire
