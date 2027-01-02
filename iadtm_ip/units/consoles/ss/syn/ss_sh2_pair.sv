//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_sh2_pair.sv
//  Module:      ss_sh2_pair
//  Description:
//      Saturn fit checkpoint 1 (doc/SS_GATES.md, after Gate 2): the master and slave
//      SH-2s, each a whole hit_sh2 with its cache and on-chip modules, for `make
//      sh2_pair_fit` only. Each core has its own ports, so synthesis can't merge the two
//      as equal logic; nothing joins them, since the bus between them is Gate 3's.
//      The ports are hit_sh2's, prefixed m_ (master, MASTER = 1) and s_ (slave).
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_sh2_pair
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_m_ce,               // Master clock enable
    input  wire           i_s_ce,               // Slave clock enable
    input  wire           i_m_rst_n,            // Master reset
    input  wire           i_s_rst_n,            // Slave reset
    //------------------------------------------//---------------------------------------
    // Master                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_m_bus_req,
    output logic [26:0]   o_m_bus_adr,
    output logic          o_m_bus_we,
    output logic [3:0]    o_m_bus_be,
    output logic [31:0]   o_m_bus_wdat,
    output logic          o_m_bus_burst,
    input  wire           i_m_bus_ready,
    input  wire  [31:0]   i_m_bus_rdat,
    input  wire  [3:0]    i_m_irl,
    output logic          o_m_iack,
    output logic [3:0]    o_m_iack_lvl,
    input  wire           i_m_ivec_ready,
    input  wire  [7:0]    i_m_ivec,
    input  wire           i_m_nmi,
    input  wire           i_m_fti,
    input  wire  [1:0]    i_m_dreq,
    output logic [31:0]   o_m_pc,
    output logic          o_m_retire,
    //------------------------------------------//---------------------------------------
    // Slave                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_s_bus_req,
    output logic [26:0]   o_s_bus_adr,
    output logic          o_s_bus_we,
    output logic [3:0]    o_s_bus_be,
    output logic [31:0]   o_s_bus_wdat,
    output logic          o_s_bus_burst,
    input  wire           i_s_bus_ready,
    input  wire  [31:0]   i_s_bus_rdat,
    input  wire  [3:0]    i_s_irl,
    output logic          o_s_iack,
    output logic [3:0]    o_s_iack_lvl,
    input  wire           i_s_ivec_ready,
    input  wire  [7:0]    i_s_ivec,
    input  wire           i_s_nmi,
    input  wire           i_s_fti,
    input  wire  [1:0]    i_s_dreq,
    output logic [31:0]   o_s_pc,
    output logic          o_s_retire
);

    hit_sh2 #(
        .MASTER       ( 1'b1           )
    ) u_master (
        .i_clk        ( i_clk          ),
        .i_ce         ( i_m_ce         ),
        .i_rst_n      ( i_m_rst_n      ),
        .o_bus_req    ( o_m_bus_req    ),
        .o_bus_adr    ( o_m_bus_adr    ),
        .o_bus_we     ( o_m_bus_we     ),
        .o_bus_be     ( o_m_bus_be     ),
        .o_bus_wdat   ( o_m_bus_wdat   ),
        .o_bus_burst  ( o_m_bus_burst  ),
        .i_bus_ready  ( i_m_bus_ready  ),
        .i_bus_rdat   ( i_m_bus_rdat   ), .i_bus_rdat_mate ( 32'd0 ),
        .i_irl        ( i_m_irl        ),
        .o_iack       ( o_m_iack       ),
        .o_iack_lvl   ( o_m_iack_lvl   ),
        .i_ivec_ready ( i_m_ivec_ready ),
        .i_ivec       ( i_m_ivec       ),
        .i_nmi        ( i_m_nmi        ),
        .i_fti        ( i_m_fti        ),
        .i_dreq       ( i_m_dreq       ),
        .i_rxd        ( 1'b1           ), .i_sck ( 1'b1 ),
        .o_txd        (                ), .o_sck ( ), .o_sck_oe ( ),
        .o_pc         ( o_m_pc         ),
        .o_retire     ( o_m_retire     ));

    hit_sh2 #(
        .MASTER       ( 1'b0           )
    ) u_slave (
        .i_clk        ( i_clk          ),
        .i_ce         ( i_s_ce         ),
        .i_rst_n      ( i_s_rst_n      ),
        .o_bus_req    ( o_s_bus_req    ),
        .o_bus_adr    ( o_s_bus_adr    ),
        .o_bus_we     ( o_s_bus_we     ),
        .o_bus_be     ( o_s_bus_be     ),
        .o_bus_wdat   ( o_s_bus_wdat   ),
        .o_bus_burst  ( o_s_bus_burst  ),
        .i_bus_ready  ( i_s_bus_ready  ),
        .i_bus_rdat   ( i_s_bus_rdat   ), .i_bus_rdat_mate ( 32'd0 ),
        .i_irl        ( i_s_irl        ),
        .o_iack       ( o_s_iack       ),
        .o_iack_lvl   ( o_s_iack_lvl   ),
        .i_ivec_ready ( i_s_ivec_ready ),
        .i_ivec       ( i_s_ivec       ),
        .i_nmi        ( i_s_nmi        ),
        .i_fti        ( i_s_fti        ),
        .i_dreq       ( i_s_dreq       ),
        .i_rxd        ( 1'b1           ), .i_sck ( 1'b1 ),
        .o_txd        (                ), .o_sck ( ), .o_sck_oe ( ),
        .o_pc         ( o_s_pc         ),
        .o_retire     ( o_s_retire     ));
endmodule
`default_nettype wire
