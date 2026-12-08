//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_vga_out.sv
//  Module:      snes_vga_out
//  Description:
//      Line doubler from the PPU's pixel port to a VGA monitor, on the master clock: every SNES
//      line (1,364 clocks) becomes two VGA lines of 682 clocks, 31.49 kHz, so no second clock
//      domain or frame buffer is needed and the frame rate is the SNES's own. Each column
//      gives two VGA pixels, the half-pixel and the pixel: 512 wide, native in 512-wide modes.
//      A PPU line arrives during the SNES line after it is drawn and shows during the next.
//      Lines 1-239 occupy VGA lines from ACTIVE_FIRST; lines the PPU doesn't send are black.
//
//  Date:        2026-11-07
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_vga_out
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] 21.477 MHz master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // SNES timing and picture                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [8:0]    i_v,                  // SNES line counter
    input  wire           i_pix_valid,          // One pulse per visible dot
    input  wire  [7:0]    i_x,                  // Column
    input  wire  [14:0]   i_main,               // Pixel {B,G,R}
    input  wire  [14:0]   i_sub,                // Earlier half-pixel
    //------------------------------------------//---------------------------------------
    // VGA                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_hsync,              // Active-low horizontal sync
    output logic          o_vsync,              // Active-low vertical sync
    output logic          o_active,             // Picture area
    output logic [4:0]    o_r,                  // Red
    output logic [4:0]    o_g,                  // Green
    output logic [4:0]    o_b                   // Blue
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [9:0] LINE_LAST   = 10'd681;   // Clocks per VGA line, less one
    localparam logic [9:0] HSYNC_END   = 10'd82;    // 3.8 us of sync, as at 640 x 480
    localparam logic [9:0] H_ACTIVE    = 10'd123;   // Then 1.9 us of back porch
    localparam logic [9:0] H_END       = H_ACTIVE + 10'd512;
    localparam logic [8:0] V_FIRST     = 9'd3;      // SNES line showing display line 1
    localparam logic [8:0] V_LAST      = 9'd241;    // SNES line showing display line 239
    localparam logic [8:0] V_SYNC      = 9'd245;    // SNES line holding the vertical sync

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [8:0]  r_v_q;                         // i_v delayed, for the line start
    logic [9:0]  r_h;                           // Clock within the VGA line
    logic        r_bank;                        // Line buffer being written
    logic        r_active;                      // Active, delayed with the buffer read
    logic        r_half;                        // Which half-pixel, delayed likewise

    // Wire / connectivity signals
    wire         w_line_start;                  // A SNES line starts
    wire  [29:0] w_out_q [0:1];                 // Line buffers
    wire  [8:0]  w_col;                         // Position in the 512-wide picture
    wire         w_h_active;                    // Inside the picture, along the line
    wire         w_v_active;                    // Inside the picture, down the frame
    wire  [14:0] w_pixel;                       // Color shown

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_line_start = (i_v != r_v_q);
    assign w_col        = 9'(r_h - H_ACTIVE);
    assign w_h_active   = (r_h >= H_ACTIVE) && (r_h < H_END);
    assign w_v_active   = (i_v >= V_FIRST) && (i_v <= V_LAST);
    assign w_pixel      = r_half ? w_out_q[!r_bank][14:0] : w_out_q[!r_bank][29:15];
    assign o_active     = r_active;
    assign o_r          = r_active ? w_pixel[4:0]   : 5'd0;
    assign o_g          = r_active ? w_pixel[9:5]   : 5'd0;
    assign o_b          = r_active ? w_pixel[14:10] : 5'd0;

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : TIMING
        if (!i_rst_n) begin
            r_v_q          <= '0;
            r_h            <= '0;
            r_bank         <= 1'b0;
            r_active       <= 1'b0;
            r_half         <= 1'b0;
            o_hsync        <= 1'b1;
            o_vsync        <= 1'b1;
        end
        else begin
            r_v_q <= i_v;
            // The SNES line start keeps the two in step, whatever the line's exact length.
            if (w_line_start) begin
                r_h      <= 10'd0;
                r_bank   <= !r_bank;
            end
            else if (r_h == LINE_LAST) begin
                r_h <= 10'd0;
            end
            else begin
                r_h <= r_h + 10'd1;
            end
            r_active       <= w_h_active && w_v_active;
            r_half         <= w_col[0];
            o_hsync        <= (r_h >= HSYNC_END);
            o_vsync        <= (i_v != V_SYNC);
        end
    end : TIMING

    //-----------------------------------------------------------------------------------
    //  Module instances
    //-----------------------------------------------------------------------------------
    genvar gi;
    generate
        for (gi = 0; gi < 2; gi++) begin : GEN_LINE
            snes_ppu_linebuf
            #(  //-----------------------------------------//------------------------------------
                // Parameters                              // Descriptions
                //-----------------------------------------//------------------------------------
                .WIDTH              ( 30                ), // {sub, main}
                .ADR                ( 8                 )) // 256 columns
            u_line                                         //------------------------------------
            (   //-----------------------------------------//------------------------------------
                // Ports                                   // Direction, width, description
                //-----------------------------------------//------------------------------------
                .i_clk              ( i_clk             ), // [I][1]   Clock
                .i_wr               ( i_pix_valid && (r_bank == 1'(gi)) ), // [I][1] Write enable
                .i_wadr             ( i_x               ), // [I][8]   Write address
                .i_wdat             ( {i_sub, i_main}   ), // [I][30]  Write data
                .i_radr             ( w_col[8:1]        ), // [I][8]   Read address
                .o_rdat             ( w_out_q[gi]       )); // [O][30]  Read data
        end : GEN_LINE
    endgenerate

endmodule : snes_vga_out
`default_nettype wire
