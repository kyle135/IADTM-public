//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_ppu_linebuf.sv
//  Module:      snes_ppu_linebuf
//  Description:
//      One-write, one-read block RAM for the PPU's line buffers. Read data follows the read
//      address by one clock. Contents have no reset.
//
//  Date:        2026-11-07
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_ppu_linebuf
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          WIDTH = 96,          // Data width in bits
    parameter int          ADR   = 7            // Address width in bits
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // [CLK] Master clock
    //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_wr,                // Write enable
    input  wire [ADR-1:0]  i_wadr,              // Write address
    input  wire [WIDTH-1:0] i_wdat,             // Write data
    input  wire [ADR-1:0]  i_radr,              // Read address
    output logic [WIDTH-1:0] o_rdat             // Read data
);

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    (* ramstyle = "M9K, no_rw_check" *) logic [WIDTH-1:0] r_mem [0:(1<<ADR)-1];

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : MEMORY
        o_rdat <= r_mem[i_radr];
        if (i_wr) r_mem[i_wadr] <= i_wdat;
    end : MEMORY

endmodule : snes_ppu_linebuf
`default_nettype wire
