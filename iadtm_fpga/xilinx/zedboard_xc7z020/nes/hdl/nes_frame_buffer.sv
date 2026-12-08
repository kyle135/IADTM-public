//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        nes_frame_buffer.sv
//  Module:      nes_frame_buffer
//  Description:
//      Two NES frame buffers and a standard 640x480 60 Hz scanout, so the picture does
//      not tear. The core (built with NES_FRAME_BUFFER) renders each NES frame as it
//      happens and puts out one palette index per NES pixel (i_we, i_x, i_y, i_idx);
//      that frame goes into one buffer while the scanout shows the other.
//
//      Buffers: 2 x 256 x 256 x 6 bits (y < 240 used), one block RAM written by the
//      core and read by the scanout, on the same clock.
//
//      Swapping, without tearing although the NES (60.1 Hz) and the scanout (59.5 Hz)
//      run at different rates:
//        - A frame starts at pixel (0, 0). The core writes the buffer the scanout is
//          not showing, unless a finished frame is still waiting to be shown: then it
//          drops this frame (about one NES frame in a hundred).
//        - At pixel (255, 239) the frame is finished and waits.
//        - The scanout takes a waiting frame only at the start of its own frame.
//      So the scanout never shows a buffer that is being written.
//
//      Scanout: 800 x 525 at i_clk (25 MHz), syncs active low; the 256 x 240 picture
//      is doubled to 512 x 480 and centred (pixels 64-575), black elsewhere. The read
//      and the palette add two clocks, so the syncs and DE are delayed with them.
//
//  Date:        2026-11-28
//---------------------------------------------------------------------------------------
`default_nettype none
module nes_frame_buffer
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // 25 MHz (the core's system clock)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Core pixels                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_we,                 // One NES pixel this clock
    input  wire  [7:0]    i_x,                  // ... x (0-255)
    input  wire  [7:0]    i_y,                  // ... y (0-239)
    input  wire  [5:0]    i_idx,                // ... palette index
    //------------------------------------------//---------------------------------------
    // Scanout                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [17:0]   o_rgb,                // R, G, B (6 bits each)
    output wire           o_hsync,              // HSync (active low)
    output wire           o_vsync,              // VSync (active low)
    output wire           o_de                  // Active video
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int H_ACTIVE = 640, H_FP = 16, H_SYNC = 96, H_TOTAL = 800;
    localparam int V_ACTIVE = 480, V_FP = 10, V_SYNC = 2,  V_TOTAL = 525;
    localparam int X_OFF    = 64;               // Picture: pixels 64-575

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [5:0]    r_mem [0:131071];            // {buffer, y, x}
    logic          r_wbuf;                      // Buffer being written
    logic          r_writing;                   // This frame is being written
    logic          r_ready;                     // A finished frame waits to be shown
    logic          r_ready_buf;                 // ... in this buffer
    logic          r_dbuf;                      // Buffer being shown
    logic [9:0]    r_h;                         // Scanout pixel
    logic [9:0]    r_v;                         // Scanout line
    logic [5:0]    r_rd_idx;                    // Buffer read (one clock)
    logic [17:0]   r_rgb;                       // Pixel colour (two clocks)
    logic [1:0]    r_hs_d;                      // Syncs, DE and picture window, delayed
    logic [1:0]    r_vs_d;
    logic [1:0]    r_de_d;
    logic          r_pic_d;

    // Combinational signals
    logic          c_frame_start;               // The core's pixel (0, 0)
    logic          c_frame_end;                 // The core's pixel (255, 239)
    logic          c_wr;                        // Write this pixel
    logic          c_wr_buf;                    // ... into this buffer
    logic [9:0]    c_px;                        // Scanout pixel within the picture
    logic          c_pic;                       // Inside the picture
    logic [16:0]   c_rd_adr;                    // Buffer read address

    // Wire / connectivity signals
    wire  [23:0]   w_pal_rgb;                   // Palette colour of r_rd_idx

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_frame_start = i_we && (i_x == 8'd0)   && (i_y == 8'd0);
    assign c_frame_end   = i_we && (i_x == 8'd255) && (i_y == 8'd239);
    assign c_wr_buf      = c_frame_start ? ~r_dbuf : r_wbuf;
    assign c_wr          = i_we && (c_frame_start ? !r_ready : r_writing);
    assign c_px          = r_h - 10'(X_OFF);
    assign c_pic         = (r_h >= X_OFF) && (r_h < X_OFF + 512) && (r_v < V_ACTIVE);
    assign c_rd_adr      = {r_dbuf, r_v[8:1], c_px[8:1]};
    assign o_rgb         = r_rgb;
    assign o_hsync       = r_hs_d[1];
    assign o_vsync       = r_vs_d[1];
    assign o_de          = r_de_d[1];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // The buffers: written by the core, read by the scanout (two ports, one clock).
    always_ff @(posedge i_clk) begin : BUFFER_WRITE
        if (c_wr)
            r_mem[{c_wr_buf, i_y, i_x}] <= i_idx;
    end : BUFFER_WRITE

    always_ff @(posedge i_clk) begin : BUFFER_READ
        r_rd_idx <= r_mem[c_rd_adr];
    end : BUFFER_READ

    // Frame hand-over between the core's side and the scanout.
    always_ff @(posedge i_clk) begin : SWAP
        if (!i_rst_n) begin
            r_wbuf      <= 1'b1;
            r_writing   <= 1'b0;
            r_ready     <= 1'b0;
            r_ready_buf <= 1'b0;
            r_dbuf      <= 1'b0;
        end
        else begin
            if (c_frame_start) begin
                r_wbuf    <= ~r_dbuf;
                r_writing <= !r_ready;
            end
            if (c_frame_end && c_wr) begin
                r_writing   <= 1'b0;
                r_ready     <= 1'b1;
                r_ready_buf <= c_wr_buf;
            end
            else if ((r_h == 10'd0) && (r_v == 10'd0) && r_ready) begin
                r_dbuf  <= r_ready_buf;
                r_ready <= 1'b0;
            end
        end
    end : SWAP

    // Scanout timing, and the pixel two clocks later.
    always_ff @(posedge i_clk) begin : SCANOUT
        if (!i_rst_n) begin
            r_h     <= '0;
            r_v     <= '0;
            r_hs_d  <= 2'b11;
            r_vs_d  <= 2'b11;
            r_de_d  <= 2'b00;
            r_pic_d <= 1'b0;
            r_rgb   <= '0;
        end
        else begin
            r_h <= (r_h == H_TOTAL - 1) ? '0 : r_h + 1'b1;
            if (r_h == H_TOTAL - 1)
                r_v <= (r_v == V_TOTAL - 1) ? '0 : r_v + 1'b1;
            r_hs_d  <= {r_hs_d[0], !((r_h >= H_ACTIVE + H_FP) && (r_h < H_ACTIVE + H_FP + H_SYNC))};
            r_vs_d  <= {r_vs_d[0], !((r_v >= V_ACTIVE + V_FP) && (r_v < V_ACTIVE + V_FP + V_SYNC))};
            r_de_d  <= {r_de_d[0], (r_h < H_ACTIVE) && (r_v < V_ACTIVE)};
            r_pic_d <= c_pic;
            r_rgb   <= r_pic_d ? {w_pal_rgb[23:18], w_pal_rgb[15:10], w_pal_rgb[7:2]} : 18'd0;
        end
    end : SCANOUT

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    nes_palette u_palette
    (   .i_idx               ( r_rd_idx         ), // [I][6]
        .o_rgb               ( w_pal_rgb        )); // [O][24]
endmodule : nes_frame_buffer
`default_nettype wire
