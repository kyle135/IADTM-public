//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        scn2681_clock_select.sv
//  Module:      scn2681_clock_select
//  Description:
//      Clock for one direction of one SCN2681 channel: the baud rate generator's 18
//      rates from the 3.6864 MHz crystal, the counter/timer, or an input pin, as the
//      clock select register's four bits say. The clock is a wave in the i_clk domain,
//      16 times the baud rate except for an input pin used at 1x.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module scn2681_clock_select
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Clock sources and select                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_x1_en,              // One pulse per 3.6864 MHz crystal cycle
    input  wire           i_timer,              // Counter/timer output wave
    input  wire           i_ip,                 // Clock input pin, synchronized
    input  wire           i_set,                // Baud rate set, ACR[7]
    input  wire  [3:0]    i_sel,                // Clock select, CSR[7:4] or CSR[3:0]
    //------------------------------------------//---------------------------------------
    // Selected clock                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_wave,               // The clock
    output logic          o_x1_mode             // 1: o_wave is 1x the baud rate, 0: 16x
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [12:0] c_div;                         // Crystal cycles in a 16x clock cycle
    logic [12:0] r_cnt;                         // Position in the 16x clock cycle
    logic        r_brg;                         // Baud rate generator wave

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // 3,686,400 / (16 x baud), rounded as the datasheet's table of actual rates has it.
    always_comb begin : DIVISOR
        case (i_sel)
            4'h0:    c_div = i_set ? 13'd3072 : 13'd4608;       // 75    / 50
            4'h1:    c_div = 13'd2096;                          // 110
            4'h2:    c_div = 13'd1712;                          // 134.5
            4'h3:    c_div = i_set ? 13'd1536 : 13'd1152;       // 150   / 200
            4'h4:    c_div = 13'd768;                           // 300
            4'h5:    c_div = 13'd384;                           // 600
            4'h6:    c_div = 13'd192;                           // 1200
            4'h7:    c_div = i_set ? 13'd115  : 13'd220;        // 2000  / 1050
            4'h8:    c_div = 13'd96;                            // 2400
            4'h9:    c_div = 13'd48;                            // 4800
            4'hA:    c_div = i_set ? 13'd128  : 13'd32;         // 1800  / 7200
            4'hB:    c_div = 13'd24;                            // 9600
            default: c_div = i_set ? 13'd12   : 13'd6;          // 19200 / 38400
        endcase
    end : DIVISOR

    assign o_wave    = (i_sel == 4'hD) ? i_timer :
                       (i_sel >= 4'hE) ? i_ip    : r_brg;
    assign o_x1_mode = (i_sel == 4'hF);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : BAUD_RATE
        if (!i_rst_n) begin
            r_cnt <= '0;
            r_brg <= 1'b0;
        end
        else if (i_x1_en) begin
            r_cnt <= (r_cnt >= c_div - 13'd1) ? '0 : r_cnt + 13'd1;
            r_brg <= (r_cnt < {1'b0, c_div[12:1]});
        end
    end : BAUD_RATE

endmodule : scn2681_clock_select
`default_nettype wire
