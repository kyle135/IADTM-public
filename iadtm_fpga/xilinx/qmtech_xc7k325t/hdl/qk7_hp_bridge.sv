//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_hp_bridge.sv
//  Module:      qk7_hp_bridge
//  Description:
//      The memory port without its controller: two AXI3 slaves of 64 bits on the console's
//      clock (qk7_hp_port, the stand-ins for the Zynq's S_AXI_HP0 and HP1; with HP2 = 1 a
//      third, whose signals are otherwise not used) and the JTAG
//      loader's word port, onto the user port of Vivado's 7-series DDR3 controller at
//      4:1 (UG586: 128 bits, one burst of eight a command).
//
//      Two stages, a register each:
//        Write data   whole AXI writes, round robin between the sources, go to the
//                     controller's data queue. Only when it has taken a word does the
//                     word's command join the second stage, so the data are always first.
//        Commands     round robin between the sources' reads and the writes above,
//                     changing after an AXI burst (nine commands at most), or at once if
//                     the source has nothing to give, so a console that does not take its
//                     data never blocks the others. A read waits for one burst of each
//                     other source at worst, and for the controller.
//      Read data come back in command order; a queue of who asked sends them on.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_hp_bridge
#(  parameter bit HP2 = 1'b0                    // 1: the third port is there (the Saturn's)
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_aclk,               // [CLK] Both ports' clock, the console's
    input  wire           i_arst_n,             // Active-low reset, synchronous to i_aclk
    input  wire           i_clk,                // [CLK] The controller's user clock, ui_clk
    input  wire           i_rst_n,              // Active-low synchronous reset, up only once
                                                // the controller has calibrated
    output wire           o_err,                // A port was asked for what it can't do (sticky)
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
    // The JTAG loader's port (i_clk)           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_jt_valid,           // One 16-byte word
    input  wire           i_jt_we,
    input  wire  [23:0]   i_jt_adr,
    input  wire  [127:0]  i_jt_wdat,
    output wire           o_jt_ready,
    output wire           o_jt_rvalid,          // A read's data
    output wire  [127:0]  o_jt_rdat,
    //------------------------------------------//---------------------------------------
    // The controller's user port (i_clk)       // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [27:0]   o_app_addr,
    output wire  [2:0]    o_app_cmd,            // 0 write, 1 read
    output wire           o_app_en,
    input  wire           i_app_rdy,
    output wire  [127:0]  o_app_wdf_data,
    output wire  [15:0]   o_app_wdf_mask,
    output wire           o_app_wdf_wren,
    output wire           o_app_wdf_end,
    input  wire           i_app_wdf_rdy,
    input  wire  [127:0]  i_app_rd_data,
    input  wire           i_app_rd_data_valid
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int QA = 4;                      // Write commands waiting: 16
    localparam int OA = 6;                      // Reads in the controller: 64
    localparam logic [2:0] SRC_JT = 3'd3;       // Sources: 0 HP0, 1 HP1, 2 HP2, 3 JTAG
    localparam logic [2:0] SRC_WR = 3'd4;       // In the command stage: the write queue

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic                 r_wdf_valid;          // Write data stage
    logic [127:0]         r_wdf_data;
    logic [15:0]          r_wdf_mask;
    logic [23:0]          r_wdf_adr;
    logic [2:0]           r_wdf_src;
    logic                 r_wdf_last;
    logic [2:0]           r_wr_last_src;        // Source served last
    logic                 r_wr_hold;            // ... and its burst has more
    logic                 r_cmd_valid;          // Command stage
    logic                 r_cmd_rd;
    logic [23:0]          r_cmd_adr;
    logic [2:0]           r_cmd_src;
    logic                 r_cmd_last;
    logic [2:0]           r_cmd_last_src;
    logic                 r_cmd_hold;
    logic [QA:0]          r_jt_writes;          // JTAG words taken and not yet commanded

    // Combinational signals
    logic [3:0]           c_wr_valid;           // Per source
    logic [2:0]           c_wr_pick;
    logic                 c_wr_any;
    logic                 c_wr_load;
    logic                 c_wdf_take;           // The controller takes the data word
    logic [4:0]           c_cmd_req;
    logic [2:0]           c_cmd_pick;
    logic                 c_cmd_any;
    logic                 c_cmd_load;
    logic                 c_cmd_take;

    // Wire / connectivity signals
    wire  [3:0]           w_rd_valid;
    wire  [23:0]          w_rd_adr   [0:3];
    wire  [3:0]           w_rd_last;
    wire  [3:0]           w_rd_ready;
    wire  [3:0]           w_rsp_valid;
    wire  [23:0]          w_wr_adr   [0:3];
    wire  [127:0]         w_wr_data  [0:3];
    wire  [15:0]          w_wr_mask  [0:3];
    wire  [3:0]           w_wr_last;
    wire  [3:0]           w_wr_ready;
    wire  [3:0]           w_wr_done;
    wire  [2:0]           w_port_err;
    wire  [23:0]          w_q_adr;              // Head of the write commands
    wire  [2:0]           w_q_src;
    wire                  w_q_last;
    wire                  w_q_valid;
    wire  [QA:0]          w_q_used;
    wire  [2:0]           w_tag;                // Who the next read data are for
    wire  [OA:0]          w_tag_used;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // The next of n requesters after the last one served
    function automatic logic [2:0] next_of(input logic [4:0] req, input logic [2:0] last,
                                           input int n);
        next_of = last;
        for (int i = n; i >= 1; i--)
            if (req[(int'(last) + i) % n]) next_of = 3'((int'(last) + i) % n);
    endfunction

    // JTAG: single words. It is not told when a word is written, so its read waits for them
    assign w_rd_valid[SRC_JT] = i_jt_valid & ~i_jt_we & (r_jt_writes == '0);
    assign w_rd_adr[SRC_JT]   = i_jt_adr;
    assign w_rd_last[SRC_JT]  = 1'b1;
    assign c_wr_valid[SRC_JT] = i_jt_valid & i_jt_we;
    assign w_wr_adr[SRC_JT]   = i_jt_adr;
    assign w_wr_data[SRC_JT]  = i_jt_wdat;
    assign w_wr_mask[SRC_JT]  = '0;
    assign w_wr_last[SRC_JT]  = 1'b1;
    assign o_jt_ready    = i_jt_we ? w_wr_ready[SRC_JT] : w_rd_ready[SRC_JT];
    assign o_jt_rvalid   = w_rsp_valid[SRC_JT];
    assign o_jt_rdat     = i_app_rd_data;

    // Write data
    assign c_wdf_take = r_wdf_valid & i_app_wdf_rdy;
    assign c_wr_any   = (c_wr_valid != '0);
    assign c_wr_pick  = (r_wr_hold && c_wr_valid[r_wr_last_src]) ? r_wr_last_src
                      : next_of({1'b0, c_wr_valid}, r_wr_last_src, 4);
    assign c_wr_load  = c_wr_any & (~r_wdf_valid | i_app_wdf_rdy)
                      & (w_q_used < (QA+1)'((1 << QA) - 1));
    assign o_app_wdf_data = r_wdf_data;
    assign o_app_wdf_mask = r_wdf_mask;
    assign o_app_wdf_wren = r_wdf_valid;
    assign o_app_wdf_end  = r_wdf_valid;

    // Commands
    assign c_cmd_req  = { w_q_valid, w_rd_valid & {4{~w_tag_used[OA]}} };
    assign c_cmd_any  = (c_cmd_req != '0);
    assign c_cmd_pick = (r_cmd_hold && c_cmd_req[r_cmd_last_src]) ? r_cmd_last_src
                      : next_of(c_cmd_req, r_cmd_last_src, 5);
    assign c_cmd_take = r_cmd_valid & i_app_rdy;
    assign c_cmd_load = c_cmd_any & (~r_cmd_valid | i_app_rdy);
    assign o_app_addr = {1'b0, r_cmd_adr, 3'b000};
    assign o_app_cmd  = {2'b00, r_cmd_rd};
    assign o_app_en   = r_cmd_valid;
    assign o_err      = (w_port_err != '0);

    genvar gi;
    generate
        for (gi = 0; gi < 4; gi = gi + 1) begin : GEN_SOURCE
            assign w_wr_ready[gi]  = c_wr_load & (c_wr_pick == 3'(gi));
            assign w_rd_ready[gi]  = c_cmd_load & (c_cmd_pick == 3'(gi));
            assign w_rsp_valid[gi] = i_app_rd_data_valid & (w_tag == 3'(gi));
            assign w_wr_done[gi]   = c_cmd_take & ~r_cmd_rd & r_cmd_last & (r_cmd_src == 3'(gi));
        end : GEN_SOURCE
    endgenerate

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : WRITE_DATA
        if (!i_rst_n) begin
            r_wdf_valid   <= 1'b0;
            r_wdf_data    <= '0;
            r_wdf_mask    <= '1;
            r_wdf_adr     <= '0;
            r_wdf_src     <= '0;
            r_wdf_last    <= 1'b0;
            r_wr_last_src <= '0;
            r_wr_hold     <= 1'b0;
        end
        else begin
            if (c_wdf_take) r_wdf_valid <= 1'b0;
            if (c_wr_load) begin
                r_wdf_valid   <= 1'b1;
                r_wdf_data    <= w_wr_data[c_wr_pick];
                r_wdf_mask    <= w_wr_mask[c_wr_pick];
                r_wdf_adr     <= w_wr_adr[c_wr_pick];
                r_wdf_src     <= c_wr_pick;
                r_wdf_last    <= w_wr_last[c_wr_pick];
                r_wr_last_src <= c_wr_pick;
                r_wr_hold     <= ~w_wr_last[c_wr_pick];
            end
        end
    end : WRITE_DATA

    always_ff @(posedge i_clk) begin : COMMANDS
        if (!i_rst_n) begin
            r_cmd_valid    <= 1'b0;
            r_cmd_rd       <= 1'b0;
            r_cmd_adr      <= '0;
            r_cmd_src      <= '0;
            r_cmd_last     <= 1'b0;
            r_cmd_last_src <= '0;
            r_cmd_hold     <= 1'b0;
        end
        else begin
            if (c_cmd_take) r_cmd_valid <= 1'b0;
            if (c_cmd_load) begin
                r_cmd_valid    <= 1'b1;
                r_cmd_last_src <= c_cmd_pick;
                if (c_cmd_pick == SRC_WR) begin
                    r_cmd_rd   <= 1'b0;
                    r_cmd_adr  <= w_q_adr;
                    r_cmd_src  <= w_q_src;
                    r_cmd_last <= w_q_last;
                    r_cmd_hold <= ~w_q_last;
                end
                else begin
                    r_cmd_rd   <= 1'b1;
                    r_cmd_adr  <= w_rd_adr[c_cmd_pick];
                    r_cmd_src  <= c_cmd_pick;
                    r_cmd_last <= w_rd_last[c_cmd_pick];
                    r_cmd_hold <= ~w_rd_last[c_cmd_pick];
                end
            end
        end
    end : COMMANDS

    always_ff @(posedge i_clk) begin : JTAG_WRITES
        if (!i_rst_n) r_jt_writes <= '0;
        else          r_jt_writes <= r_jt_writes + (QA+1)'(w_wr_ready[SRC_JT])
                                                 - (QA+1)'(w_wr_done[SRC_JT]);
    end : JTAG_WRITES

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    qk7_hp_port u_hp0
    (   .i_aclk(i_aclk), .i_arst_n(i_arst_n),
        .i_araddr(i_hp0_araddr), .i_arid(i_hp0_arid), .i_arlen(i_hp0_arlen),
        .i_arsize(i_hp0_arsize), .i_arburst(i_hp0_arburst), .i_arvalid(i_hp0_arvalid),
        .o_arready(o_hp0_arready), .o_rdata(o_hp0_rdata), .o_rid(o_hp0_rid),
        .o_rresp(o_hp0_rresp), .o_rlast(o_hp0_rlast), .o_rvalid(o_hp0_rvalid),
        .i_rready(i_hp0_rready), .i_awaddr(i_hp0_awaddr), .i_awid(i_hp0_awid),
        .i_awlen(i_hp0_awlen), .i_awsize(i_hp0_awsize), .i_awburst(i_hp0_awburst),
        .i_awvalid(i_hp0_awvalid), .o_awready(o_hp0_awready), .i_wdata(i_hp0_wdata),
        .i_wstrb(i_hp0_wstrb), .i_wlast(i_hp0_wlast), .i_wvalid(i_hp0_wvalid),
        .o_wready(o_hp0_wready), .o_bid(o_hp0_bid), .o_bresp(o_hp0_bresp),
        .o_bvalid(o_hp0_bvalid), .i_bready(i_hp0_bready),
        .i_clk(i_clk), .i_rst_n(i_rst_n), .o_err(w_port_err[0]),
        .o_rd_valid(w_rd_valid[0]), .o_rd_adr(w_rd_adr[0]), .o_rd_last(w_rd_last[0]),
        .i_rd_ready(w_rd_ready[0]), .i_rsp_valid(w_rsp_valid[0]), .i_rsp_data(i_app_rd_data),
        .o_wr_valid(c_wr_valid[0]), .o_wr_adr(w_wr_adr[0]), .o_wr_data(w_wr_data[0]),
        .o_wr_mask(w_wr_mask[0]), .o_wr_last(w_wr_last[0]), .i_wr_ready(w_wr_ready[0]),
        .i_wr_done(w_wr_done[0]));

    qk7_hp_port u_hp1
    (   .i_aclk(i_aclk), .i_arst_n(i_arst_n),
        .i_araddr(i_hp1_araddr), .i_arid(i_hp1_arid), .i_arlen(i_hp1_arlen),
        .i_arsize(i_hp1_arsize), .i_arburst(i_hp1_arburst), .i_arvalid(i_hp1_arvalid),
        .o_arready(o_hp1_arready), .o_rdata(o_hp1_rdata), .o_rid(o_hp1_rid),
        .o_rresp(o_hp1_rresp), .o_rlast(o_hp1_rlast), .o_rvalid(o_hp1_rvalid),
        .i_rready(i_hp1_rready), .i_awaddr(i_hp1_awaddr), .i_awid(i_hp1_awid),
        .i_awlen(i_hp1_awlen), .i_awsize(i_hp1_awsize), .i_awburst(i_hp1_awburst),
        .i_awvalid(i_hp1_awvalid), .o_awready(o_hp1_awready), .i_wdata(i_hp1_wdata),
        .i_wstrb(i_hp1_wstrb), .i_wlast(i_hp1_wlast), .i_wvalid(i_hp1_wvalid),
        .o_wready(o_hp1_wready), .o_bid(o_hp1_bid), .o_bresp(o_hp1_bresp),
        .o_bvalid(o_hp1_bvalid), .i_bready(i_hp1_bready),
        .i_clk(i_clk), .i_rst_n(i_rst_n), .o_err(w_port_err[1]),
        .o_rd_valid(w_rd_valid[1]), .o_rd_adr(w_rd_adr[1]), .o_rd_last(w_rd_last[1]),
        .i_rd_ready(w_rd_ready[1]), .i_rsp_valid(w_rsp_valid[1]), .i_rsp_data(i_app_rd_data),
        .o_wr_valid(c_wr_valid[1]), .o_wr_adr(w_wr_adr[1]), .o_wr_data(w_wr_data[1]),
        .o_wr_mask(w_wr_mask[1]), .o_wr_last(w_wr_last[1]), .i_wr_ready(w_wr_ready[1]),
        .i_wr_done(w_wr_done[1]));

    generate
        if (HP2) begin : GEN_HP2
            qk7_hp_port u_hp2
            (   .i_aclk(i_aclk), .i_arst_n(i_arst_n),
                .i_araddr(i_hp2_araddr), .i_arid(i_hp2_arid), .i_arlen(i_hp2_arlen),
                .i_arsize(i_hp2_arsize), .i_arburst(i_hp2_arburst), .i_arvalid(i_hp2_arvalid),
                .o_arready(o_hp2_arready), .o_rdata(o_hp2_rdata), .o_rid(o_hp2_rid),
                .o_rresp(o_hp2_rresp), .o_rlast(o_hp2_rlast), .o_rvalid(o_hp2_rvalid),
                .i_rready(i_hp2_rready), .i_awaddr(i_hp2_awaddr), .i_awid(i_hp2_awid),
                .i_awlen(i_hp2_awlen), .i_awsize(i_hp2_awsize), .i_awburst(i_hp2_awburst),
                .i_awvalid(i_hp2_awvalid), .o_awready(o_hp2_awready), .i_wdata(i_hp2_wdata),
                .i_wstrb(i_hp2_wstrb), .i_wlast(i_hp2_wlast), .i_wvalid(i_hp2_wvalid),
                .o_wready(o_hp2_wready), .o_bid(o_hp2_bid), .o_bresp(o_hp2_bresp),
                .o_bvalid(o_hp2_bvalid), .i_bready(i_hp2_bready),
                .i_clk(i_clk), .i_rst_n(i_rst_n), .o_err(w_port_err[2]),
                .o_rd_valid(w_rd_valid[2]), .o_rd_adr(w_rd_adr[2]), .o_rd_last(w_rd_last[2]),
                .i_rd_ready(w_rd_ready[2]), .i_rsp_valid(w_rsp_valid[2]), .i_rsp_data(i_app_rd_data),
                .o_wr_valid(c_wr_valid[2]), .o_wr_adr(w_wr_adr[2]), .o_wr_data(w_wr_data[2]),
                .o_wr_mask(w_wr_mask[2]), .o_wr_last(w_wr_last[2]), .i_wr_ready(w_wr_ready[2]),
                .i_wr_done(w_wr_done[2]));
        end : GEN_HP2
        else begin : GEN_NO_HP2
            assign {o_hp2_arready, o_hp2_rdata, o_hp2_rid, o_hp2_rresp, o_hp2_rlast,
                    o_hp2_rvalid, o_hp2_awready, o_hp2_wready, o_hp2_bid, o_hp2_bresp,
                    o_hp2_bvalid} = '0;
            assign w_port_err[2] = 1'b0;
            assign w_rd_valid[2] = 1'b0;
            assign w_rd_adr[2]   = '0;
            assign w_rd_last[2]  = 1'b1;
            assign c_wr_valid[2] = 1'b0;
            assign w_wr_adr[2]   = '0;
            assign w_wr_data[2]  = '0;
            assign w_wr_mask[2]  = '0;
            assign w_wr_last[2]  = 1'b1;
            wire w_unused_hp2 = &{1'b0, i_hp2_araddr, i_hp2_arid, i_hp2_arlen, i_hp2_arsize,
                                  i_hp2_arburst, i_hp2_arvalid, i_hp2_rready, i_hp2_awaddr,
                                  i_hp2_awid, i_hp2_awlen, i_hp2_awsize, i_hp2_awburst,
                                  i_hp2_awvalid, i_hp2_wdata, i_hp2_wstrb, i_hp2_wlast,
                                  i_hp2_wvalid, i_hp2_bready};
        end : GEN_NO_HP2
    endgenerate

    // Commands of the write words that the controller has
    qk7_sync_fifo #(.D(28), .A(QA)) u_wr_cmd_fifo
    (   .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wr(c_wdf_take),
        .i_wdat({r_wdf_adr, r_wdf_src, r_wdf_last}),
        .i_rd(c_cmd_load & (c_cmd_pick == SRC_WR)),
        .o_rdat({w_q_adr, w_q_src, w_q_last}), .o_valid(w_q_valid), .o_used(w_q_used));

    // Who asked, for the reads in the controller
    qk7_sync_fifo #(.D(3), .A(OA)) u_rd_src_fifo
    (   .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wr(c_cmd_load & (c_cmd_pick != SRC_WR)),
        .i_wdat(c_cmd_pick), .i_rd(i_app_rd_data_valid), .o_rdat(w_tag), .o_valid(),
        .o_used(w_tag_used));

    wire w_unused = &{1'b0, i_hp0_wid, i_hp1_wid, i_hp2_wid};

endmodule : qk7_hp_bridge
`default_nettype wire
