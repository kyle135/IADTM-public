
//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        vga_pixel_ram.sv
// Module:      vga_pixel_ram
// Description: Dual-port pixel framebuffer.
//              Port A (write): CPU-side write interface.
//              Port B (read):  VGA controller read interface (read-only).
//              Data width is 30 bits (10R + 10G + 10B).
//---------------------------------------------------------------------------------------
`default_nettype none
module vga_pixel_ram
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Description(s)
    //--------------------------------------//---------------------------------
    parameter integer MAX_WIDTH  = 640,     // Frame width  in pixels
    parameter integer MAX_HEIGHT = 480      // Frame height in pixels
)  (//--------------------------------------//
    // Global Signals
    //--------------------------------------//---------------------------------
    input  wire clk,                        // Clock
    input  wire rstn,                       // Reset (active-low)
    //--------------------------------------//---------------------------------
    // Write port (CPU / DMA side)          // Description(s)
    //--------------------------------------//---------------------------------
    input  wire                          wr_en,    // Write enable
    input  wire [$clog2(MAX_WIDTH*MAX_HEIGHT)-1:0] wr_addr, // Write address
    input  wire [29:0]                   wr_data,  // {R[9:0], G[9:0], B[9:0]}
    //--------------------------------------//---------------------------------
    // Read port (VGA controller side)      // Description(s)
    //--------------------------------------//---------------------------------
    input  wire [$clog2(MAX_WIDTH*MAX_HEIGHT)-1:0] rd_addr, // Read address
    output reg  [29:0]                   rd_data   // Registered read data
);

    //-----------------------------------------------------------------------------------
    // Framebuffer memory
    //-----------------------------------------------------------------------------------
    localparam int DEPTH = MAX_WIDTH * MAX_HEIGHT;

    reg [29:0] mem [0:DEPTH-1];

    // Write port
    always_ff @(posedge clk) begin : WRITE_PORT
        if (wr_en) mem[wr_addr] <= wr_data;
    end : WRITE_PORT

    // Read port — registered (1-cycle latency, safe for BRAM inference)
    always_ff @(posedge clk, negedge rstn) begin : READ_PORT
        if (!rstn) rd_data <= '0;
        else       rd_data <= mem[rd_addr];
    end : READ_PORT

endmodule : vga_pixel_ram
`default_nettype wire
