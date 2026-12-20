//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_fb.sv
//  Module:      s32x_fb
//  Description:
//      One of the 32X's two frame buffers: 65,536 words in block RAM, one port with byte
//      enables. o_dat is the word at i_adr two clocks later.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_fb
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire  [15:0]   i_adr,                // Word address
    input  wire  [ 1:0]   i_we,                 // Write {even, odd} byte
    input  wire  [15:0]   i_dat,                // Write data
    output logic [15:0]   o_dat                 // Read data
);
    (* ram_style = "block" *) logic [7:0] m_even [0:65535];
    (* ram_style = "block" *) logic [7:0] m_odd  [0:65535];
    logic [15:0]  r_q;

    always_ff @(posedge i_clk) begin : EVEN
        if (i_we[1]) m_even[i_adr] <= i_dat[15:8];
        r_q[15:8] <= m_even[i_adr];
    end : EVEN

    always_ff @(posedge i_clk) begin : ODD
        if (i_we[0]) m_odd[i_adr] <= i_dat[7:0];
        r_q[7:0] <= m_odd[i_adr];
    end : ODD

    always_ff @(posedge i_clk) o_dat <= r_q;

endmodule : s32x_fb
`default_nettype wire
