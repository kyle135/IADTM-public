//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_axi_guard.sv
//  Module:      qk7_axi_guard
//  Description:
//      Lets a console be reset while the memory port runs on. The port (qk7_ddr3_hp) does not
//      see the console's reset, so a burst cut short would leave beats that the restarted
//      console takes for its own. This sits in the handshakes of one AXI3 port, between the
//      console and the memory port (the rest of the channels goes past it):
//        i_stop low   everything passes, at once
//        i_stop high  no new transaction starts; the ones that have started, with an address
//                     or a data beat, go on to their last beat and answer. o_quiet is high
//                     once there are none: reset the console then, and drop i_stop only as
//                     its reset ends.
//      The console must run, and take its data and answers, until o_quiet. An address that the
//      memory port has not taken when i_stop rises is withdrawn (qk7_hp_port allows it).
//      Its data may come before a write's address. Up to 63 transactions a direction.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_axi_guard
(   //------------------------------------------//---------------------------------------
    // Clock, reset and control                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] The port's i_aclk
    input  wire           i_rst_n,              // The memory port's (o_fclk_resetn), not the
                                                // console's
    input  wire           i_stop,
    output wire           o_quiet,
    //------------------------------------------//---------------------------------------
    // From the console                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_arvalid,
    output wire           o_arready,
    input  wire           i_awvalid,
    output wire           o_awready,
    input  wire           i_wvalid,
    input  wire           i_wlast,
    output wire           o_wready,
    //------------------------------------------//---------------------------------------
    // To the memory port                       // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_arvalid,
    input  wire           i_arready,
    output wire           o_awvalid,
    input  wire           i_awready,
    output wire           o_wvalid,
    input  wire           i_wready,
    //------------------------------------------//---------------------------------------
    // Watched only                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rvalid,
    input  wire           i_rready,
    input  wire           i_rlast,
    input  wire           i_bvalid,
    input  wire           i_bready
);

    logic [6:0]           r_rd;                 // Reads without their last beat
    logic [6:0]           r_b;                  // Write addresses without their answer
    logic signed [7:0]    r_owed;               // Write addresses less last data beats
    logic                 r_mid;                // Inside a write's data

    wire                  w_ar = o_arvalid && i_arready;
    wire                  w_aw = o_awvalid && i_awready;
    wire                  w_w  = o_wvalid  && i_wready;
    wire                  w_r  = i_rvalid  && i_rready && i_rlast;
    wire                  w_b  = i_bvalid  && i_bready;

    // While stopping: an address only for data that has gone ahead of it, data only for an
    // address that has, or for the burst it is in
    wire                  w_aw_ok = !i_stop || (r_owed < 0) || (r_owed == 0 && r_mid);
    wire                  w_w_ok  = !i_stop || r_mid || (r_owed > 0);

    assign o_arvalid = i_arvalid && !i_stop;
    assign o_arready = i_arready && !i_stop;
    assign o_awvalid = i_awvalid && w_aw_ok;
    assign o_awready = i_awready && w_aw_ok;
    assign o_wvalid  = i_wvalid  && w_w_ok;
    assign o_wready  = i_wready  && w_w_ok;
    assign o_quiet   = i_stop && (r_rd == '0) && (r_b == '0) && (r_owed == 0) && !r_mid;

    always_ff @(posedge i_clk) begin : COUNT
        if (!i_rst_n) begin
            r_rd <= '0; r_b <= '0; r_owed <= '0; r_mid <= 1'b0;
        end
        else begin
            r_rd   <= r_rd + 7'(w_ar) - 7'(w_r);
            r_b    <= r_b  + 7'(w_aw) - 7'(w_b);
            r_owed <= r_owed + $signed({7'd0, w_aw}) - $signed({7'd0, w_w && i_wlast});
            if (w_w) r_mid <= !i_wlast;
        end
    end : COUNT

endmodule : qk7_axi_guard
`default_nettype wire
