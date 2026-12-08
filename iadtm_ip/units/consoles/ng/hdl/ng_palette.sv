//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_palette.sv
//  Module:      ng_palette
//  Description:
//      Neo Geo palette RAM: two banks of 256 palettes of 16 colors, 16 KiB of 16-bit
//      words. The 68000 sees one bank at $400000-$401FFF (mirrored through
//      $7FFFFF by ng_cpu_map), the bank the system latch selects: REG_PALBANK1 (latch
//      bit 7 = 0, the reset state) gives bank 1, REG_PALBANK0 bank 0. Writes honor the
//      byte lanes; reads return the whole word.
//
//      The video port reads a color of the same bank by its 12-bit index
//      ({palette, color}), one clock after the index, for the fix and sprite pixels of
//      Gates 5 and 6. The backdrop is index $FFF, the last color of the bank. The
//      shadow latch bit and the conversion to RGB belong to the video output (Gate 5).
//
//      The bank latch is read at each access, so a bank switch takes effect from the
//      next 68000 cycle and the next video read.
//
//  Date:        2026-11-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_palette
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // 68000 port (ng_cpu_map)                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_sel,                // The cycle is in $400000-$7FFFFF
    input  wire           i_wr,                 // Write pulse
    input  wire  [12:1]   i_adr,                // Word offset in the bank (A12-A1)
    input  wire  [ 1:0]   i_be,                 // Byte enables {even, odd}
    input  wire  [15:0]   i_dat,                // Write data
    output logic [15:0]   o_dat,                // Read data, one clock after the offset
    //------------------------------------------//---------------------------------------
    // Bank and video port                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_bank,               // Selected bank (1 = bank 1)
    input  wire  [11:0]   i_vid_idx,            // Color index {palette, color}
    output logic [15:0]   o_vid_color           // Color, one clock after the index
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Combinational signals
    logic         c_wr;                         // A 68000 write with a data strobe

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_wr = i_sel && i_wr && (i_be != 2'b00);

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // Port A: the 68000, byte lanes. Port B: the video read port. 8192 words.
    true_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 16                ), // 16-bit colors
        .N                  ( 8192              ), // Two banks of 4096
        .A                  ( 13                ), // {bank, index}
        .REGISTERED         ( 1'b1              )) // Block-RAM reads
    u_pal_ram                                      //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_aclk             ( i_clk             ), // [I][1]  Master clock
        .i_arst_n           ( i_rst_n           ), // [I][1]  Unused (RESET_RDAT = 0)
        .i_aadr             ( {i_bank, i_adr}   ), // [I][13] 68000 address
        .i_aena             ( 1'b1              ), // [I][1]  Always enabled
        .i_awena            ( c_wr              ), // [I][1]  Write pulse
        .i_awstrb           ( i_be              ), // [I][2]  {D15-D8, D7-D0}
        .i_awdat            ( i_dat             ), // [I][16] Write data
        .o_ardat            ( o_dat             ), // [O][16] Read data
        .i_bclk             ( i_clk             ), // [I][1]  Master clock
        .i_brst_n           ( i_rst_n           ), // [I][1]  Unused (RESET_RDAT = 0)
        .i_badr             ( {i_bank, i_vid_idx} ), // [I][13] Video address
        .i_bena             ( 1'b1              ), // [I][1]  Always enabled
        .i_bwena            ( 1'b0              ), // [I][1]  Read only
        .i_bwstrb           ( 2'b00             ), // [I][2]  Read only
        .i_bwdat            ( 16'h0000          ), // [I][16] Read only
        .o_brdat            ( o_vid_color       )); // [O][16] Video color

endmodule : ng_palette
`default_nettype wire
