//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        i8254.sv
//  Module:      i8254
//  Description:
//      Intel 8254 programmable interval timer: three i8254_counter blocks behind the
//      chip's four byte registers, with the counter-latch and read-back commands. The
//      counters' CLK pins are clock enables on i_clk, so a slow or cascaded CLK needs no
//      clock domain of its own.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module i8254
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Register bus                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Write strobe, one clock an access
    input  wire           i_rd,                 // Read strobe, one clock an access
    input  wire  [1:0]    i_adr,                // 0-2: counter, 3: control word
    input  wire  [7:0]    i_wdat,               // Write data
    output logic [7:0]    o_rdat,               // Read data, combinational from i_adr
    //------------------------------------------//---------------------------------------
    // Counter pins                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [2:0]    i_clk_en,             // CLK 0-2: one pulse per falling edge
    input  wire  [2:0]    i_gate,               // GATE 0-2
    output wire  [2:0]    o_out                 // OUT 0-2
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire         w_ctrl_wr;                     // Write to the control word register
    wire         w_read_back;                   // ... of a read-back command
    wire         w_count_latch;                 // ... of a counter-latch command
    wire  [7:0]  w_rdat [3];                    // Each counter's read data

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_ctrl_wr     = i_wr && (i_adr == 2'd3);
    assign w_read_back   = w_ctrl_wr && (i_wdat[7:6] == 2'b11);
    assign w_count_latch = w_ctrl_wr && !w_read_back && (i_wdat[5:4] == 2'b00);

    // The control word register cannot be read; the bus reads 0 there.
    assign o_rdat        = (i_adr == 2'd3) ? 8'h00 : w_rdat[i_adr];

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    genvar gi;
    generate
        for (gi = 0; gi < 3; gi = gi + 1) begin : GEN_COUNTER
            wire w_sel = (i_adr == gi);         // Access to this counter's register
            wire w_sc  = (i_wdat[7:6] == gi);   // Control word for this counter
            wire w_rb  = w_read_back && i_wdat[gi + 1];

            i8254_counter
            u_counter                                      //----------------------------
            (   //-----------------------------------------//----------------------------
                // Port Group                              // Direction, width, description
                //-----------------------------------------//----------------------------
                .i_clk          ( i_clk                 ), // [I][1]   Clock
                .i_rst_n        ( i_rst_n               ), // [I][1]   Reset active-low
                .i_clk_en       ( i_clk_en[gi]          ), // [I][1]   CLK pulse
                .i_gate         ( i_gate[gi]            ), // [I][1]   GATE
                .o_out          ( o_out[gi]             ), // [O][1]   OUT
                .i_ctrl_wr      ( w_ctrl_wr && w_sc && !w_count_latch  ), // [I][1] Mode
                .i_latch_count  ( (w_count_latch && w_sc) || (w_rb && !i_wdat[5]) ), // [I][1]
                .i_latch_status ( w_rb && !i_wdat[4]    ), // [I][1]   Latch the status
                .i_count_wr     ( i_wr && w_sel         ), // [I][1]   Count write
                .i_count_rd     ( i_rd && w_sel         ), // [I][1]   Count read
                .i_wdat         ( i_wdat                ), // [I][8]   Write data
                .o_rdat         ( w_rdat[gi]            )); // [O][8]  Read data
        end : GEN_COUNTER
    endgenerate

endmodule : i8254
`default_nettype wire
