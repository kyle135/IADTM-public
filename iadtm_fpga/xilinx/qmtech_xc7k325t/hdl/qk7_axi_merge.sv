//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_axi_merge.sv
//  Module:      qk7_axi_merge
//  Description:
//      Two AXI3 masters on one of the memory port's slaves: A, a console's own, goes first;
//      B, one that asks seldom and can wait (the Saturn's sector buffer), has what is left.
//        * Reads: B's address goes in a clock in which A has none. The answers find their
//          way by ID bit 5, which is 0 for A and 1 for B on the memory port (the port gives
//          IDs back as given, qk7_hp_port): A must leave it 0; B's is set here.
//        * Writes: the data have to come in the order of the addresses, so B's writes go one
//          at a time and alone. When B has one, A finishes the bursts it has begun and
//          starts none until B's address and data are in. B must have its data ready.
//      An address of A's that waits while B's turn comes is withdrawn and shown again
//      later (qk7_hp_port allows it). Nothing is delayed by a clock: with B quiet, A's
//      handshakes pass as if this were not here.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_axi_merge
(   input  wire           i_clk,
    input  wire           i_rst_n,              // The memory port's (o_fclk_resetn)
    //------------------------------------------//---------------------------------------
    // A                                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_a_araddr,
    input  wire  [5:0]    i_a_arid,             // Bit 5: 0
    input  wire  [3:0]    i_a_arlen,
    input  wire  [1:0]    i_a_arsize,
    input  wire  [1:0]    i_a_arburst,
    input  wire           i_a_arvalid,
    output wire           o_a_arready,
    output wire           o_a_rvalid,           // R and B data: the port's own
    input  wire           i_a_rready,
    input  wire  [31:0]   i_a_awaddr,
    input  wire  [5:0]    i_a_awid,             // Bit 5: 0
    input  wire  [3:0]    i_a_awlen,
    input  wire  [1:0]    i_a_awsize,
    input  wire  [1:0]    i_a_awburst,
    input  wire           i_a_awvalid,
    output wire           o_a_awready,
    input  wire  [63:0]   i_a_wdata,
    input  wire  [7:0]    i_a_wstrb,
    input  wire           i_a_wlast,
    input  wire           i_a_wvalid,
    output wire           o_a_wready,
    output wire           o_a_bvalid,
    input  wire           i_a_bready,
    //------------------------------------------//---------------------------------------
    // B: 8-byte beats, INCR, all strobes       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_b_araddr,
    input  wire  [4:0]    i_b_arid,
    input  wire  [3:0]    i_b_arlen,
    input  wire           i_b_arvalid,
    output wire           o_b_arready,
    output wire           o_b_rvalid,
    input  wire           i_b_rready,
    input  wire  [31:0]   i_b_awaddr,
    input  wire  [3:0]    i_b_awlen,
    input  wire           i_b_awvalid,
    output wire           o_b_awready,
    input  wire  [63:0]   i_b_wdata,
    input  wire           i_b_wlast,
    input  wire           i_b_wvalid,
    output wire           o_b_wready,
    output wire           o_b_bvalid,
    input  wire           i_b_bready,
    //------------------------------------------//---------------------------------------
    // The memory port                          // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [31:0]   o_araddr,
    output wire  [5:0]    o_arid,
    output wire  [3:0]    o_arlen,
    output wire  [1:0]    o_arsize,
    output wire  [1:0]    o_arburst,
    output wire           o_arvalid,
    input  wire           i_arready,
    input  wire  [5:0]    i_rid,
    input  wire           i_rvalid,
    output wire           o_rready,
    output wire  [31:0]   o_awaddr,
    output wire  [5:0]    o_awid,
    output wire  [3:0]    o_awlen,
    output wire  [1:0]    o_awsize,
    output wire  [1:0]    o_awburst,
    output wire           o_awvalid,
    input  wire           i_awready,
    output wire  [63:0]   o_wdata,
    output wire  [7:0]    o_wstrb,
    output wire           o_wlast,
    output wire           o_wvalid,
    input  wire           i_wready,
    input  wire  [5:0]    i_bid,
    input  wire           i_bvalid,
    output wire           o_bready
);
    // Read addresses
    wire   w_rb = !i_a_arvalid;
    assign o_araddr    = w_rb ? i_b_araddr : i_a_araddr;
    assign o_arid      = w_rb ? {1'b1, i_b_arid} : i_a_arid;
    assign o_arlen     = w_rb ? i_b_arlen : i_a_arlen;
    assign o_arsize    = w_rb ? 2'b11 : i_a_arsize;
    assign o_arburst   = w_rb ? 2'b01 : i_a_arburst;
    assign o_arvalid   = i_a_arvalid || i_b_arvalid;
    assign o_a_arready = i_arready;
    assign o_b_arready = i_arready && w_rb;

    // Answers
    assign o_a_rvalid = i_rvalid && !i_rid[5];
    assign o_b_rvalid = i_rvalid &&  i_rid[5];
    assign o_rready   = i_rid[5] ? i_b_rready : i_a_rready;
    assign o_a_bvalid = i_bvalid && !i_bid[5];
    assign o_b_bvalid = i_bvalid &&  i_bid[5];
    assign o_bready   = i_bid[5] ? i_b_bready : i_a_bready;

    // Writes
    logic signed [7:0]    r_owed;               // A's addresses less its last data beats
    logic                 r_mid;                // Inside A's data
    logic                 r_b;                  // B's turn
    logic                 r_b_aw, r_b_w;        // Its address and its data are still to go
    wire                  w_hold  = i_b_awvalid && !r_b;    // A may only finish
    wire                  w_aw_ok = !r_b && (!w_hold || r_owed < 0 || (r_owed == 0 && r_mid));
    wire                  w_w_ok  = !r_b && (!w_hold || r_mid || r_owed > 0);

    assign o_awaddr    = r_b ? i_b_awaddr : i_a_awaddr;
    assign o_awid      = r_b ? 6'h20 : i_a_awid;
    assign o_awlen     = r_b ? i_b_awlen : i_a_awlen;
    assign o_awsize    = r_b ? 2'b11 : i_a_awsize;
    assign o_awburst   = r_b ? 2'b01 : i_a_awburst;
    assign o_awvalid   = r_b ? (i_b_awvalid && r_b_aw) : (i_a_awvalid && w_aw_ok);
    assign o_a_awready = i_awready && w_aw_ok;
    assign o_b_awready = i_awready && r_b && r_b_aw;
    assign o_wdata     = r_b ? i_b_wdata : i_a_wdata;
    assign o_wstrb     = r_b ? 8'hFF : i_a_wstrb;
    assign o_wlast     = r_b ? i_b_wlast : i_a_wlast;
    assign o_wvalid    = r_b ? (i_b_wvalid && r_b_w) : (i_a_wvalid && w_w_ok);
    assign o_a_wready  = i_wready && w_w_ok;
    assign o_b_wready  = i_wready && r_b && r_b_w;

    wire                  w_a_aw = i_a_awvalid && o_a_awready;
    wire                  w_a_w  = i_a_wvalid && o_a_wready;
    wire                  w_aw_left = r_b_aw && !(i_b_awvalid && i_awready);
    wire                  w_w_left  = r_b_w  && !(i_b_wvalid && i_wready && i_b_wlast);

    always_ff @(posedge i_clk) begin : TURNS
        if (!i_rst_n) begin
            r_owed <= '0; r_mid <= 1'b0; r_b <= 1'b0; r_b_aw <= 1'b0; r_b_w <= 1'b0;
        end
        else begin
            r_owed <= r_owed + 8'(w_a_aw) - 8'(w_a_w && i_a_wlast);
            if (w_a_w) r_mid <= !i_a_wlast;
            if (r_b) begin
                r_b_aw <= w_aw_left; r_b_w <= w_w_left;
                r_b    <= w_aw_left || w_w_left;
            end
            else if (w_hold && r_owed == 0 && !r_mid) begin     // (so nothing of A's passes now)
                r_b <= 1'b1; r_b_aw <= 1'b1; r_b_w <= 1'b1;
            end
        end
    end : TURNS
endmodule : qk7_axi_merge
`default_nettype wire
