
//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        vga_pixel_ram.sv
//  Module:      vga_pixel_ram
//  Description:
//      Dual-port pixel framebuffer. Port A (write): CPU-side write interface.
//      Port B (read): VGA controller read interface (read-only). Data width is 30 bits
//      (10R + 10G + 10B).
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
module vga_pixel_ram
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int MAX_W = 640,                  // Frame width in pixels
    parameter int MAX_H = 480,                  // Frame height in pixels
    parameter int MAX_WxH = MAX_W * MAX_H,      // Total pixels in frame
    // XST doesn't support $clog2; must equal ceil(log2(MAX_WxH)) (19 for the
    // 640x480 default). Update by hand if MAX_W/MAX_H ever change.
    parameter int ADR_W = 19,                   // Address width for full frame
    parameter int DAT_W = 30                    // Data width (10 bits per color channel)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_clk,             // Clock
    input  wire              i_rst_n,            // Active-low reset (blocks writes)
    //------------------------------------------//---------------------------------------
    // Write port (CPU / DMA side)              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_wr_en,           // Write enable
    input  wire [ADR_W-1:0]  i_wr_addr,         // Write address
    input  wire [DAT_W-1:0]  i_wr_data,         // {R[9:0], G[9:0], B[9:0]}
    //------------------------------------------//---------------------------------------
    // Read port (VGA controller side)          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [ADR_W-1:0]  i_rd_addr,         // Read address
    output logic [DAT_W-1:0] o_rd_data          // Registered read data
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int DEPTH = MAX_W * MAX_H;

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg [DAT_W-1:0] r_mem [0:DEPTH-1];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Neither the memory nor its read register is reset, so the array maps to
    // block RAM. Reset only qualifies the write enable: nothing is written
    // while it is asserted.
    always_ff @(posedge i_clk) begin : WRITE_PORT
        if (i_rst_n && i_wr_en) begin
            r_mem[i_wr_addr] <= i_wr_data;
        end
    end : WRITE_PORT

    always_ff @(posedge i_clk) begin : READ_PORT
        o_rd_data <= r_mem[i_rd_addr];
    end : READ_PORT

endmodule : vga_pixel_ram
`default_nettype wire
