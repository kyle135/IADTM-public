//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_ahb_framebuffer.sv
//  Module:      ml505_ahb_framebuffer
//  Description:
//      320 x 240 framebuffer, 8 bits per pixel through a 256-entry RGB666 palette,
//      shown pixel-doubled on the 640 x 480 DVI/VGA output. The CPU writes it as an
//      AHB-Lite slave on its data port (no wait states). Only the control word reads
//      back; other reads return 0.
//
//      Offsets within the slave's window (fpga_top maps it at 0x1100_0000):
//        0x0_0000 - 0x1_2BFF  pixels, byte (x, y) at y * 320 + x; byte, halfword
//                             and word stores (little-endian)
//        0x2_0000 - 0x2_03FC  palette entry n at 0x2_0000 + 4n: [17:12] red,
//                             [11:6] green, [5:0] blue (word stores)
//        0x3_0000             control: [0] 1 = show the framebuffer instead of the
//                             board's colour-bar test pattern. Reads also return
//                             [1] in vertical blank (lines 480-524) and [31:16] a
//                             frame count; change the palette during blanking to
//                             avoid tearing.
//
//      Video side, in the pixel clock domain: give it the timing generator's
//      h_count/v_count; o_red/o_green/o_blue then carry the pixel for h_count - 1
//      (the same one-cycle alignment as the colour-bar register in fpga_top, which
//      registers these outputs). Pixel memory is four byte-wide simple dual-port
//      block RAMs, one per byte lane (CPU writes on i_clk, video reads on
//      i_clk_pixel): XST 14.7 never finished analyzing one 32-bit array written a
//      byte at a time. The palette is a block RAM too, read on the pixel clock
//      (since 2026-11-27; it was LUT RAM read asynchronously), so pixel words are
//      fetched two pixels ahead and the output timing is unchanged.
//
//  Date:        2026-11-25
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_ahb_framebuffer
(   //------------------------------------------//---------------------------------------
    // CPU side (i_clk)                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // System clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    input  wire            i_HSEL,              // Slave select
    input  wire            i_HWRITE,            // 1 = write
    input  wire [1:0]      i_HTRANS,            // Transfer type
    input  wire [2:0]      i_HSIZE,             // 0 byte, 1 halfword, 2 word
    input  wire [31:0]     i_HADDR,             // Byte address
    input  wire [31:0]     i_HWDATA,            // Write data (data phase)
    output wire [31:0]     o_HRDATA,            // Control/status word, else 0
    output wire            o_HREADY,            // Always 1 (HREADYOUT)
    //------------------------------------------//---------------------------------------
    // Video side (i_clk_pixel)                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk_pixel,         // Pixel clock
    input  wire [10:0]     i_h_count,           // Horizontal counter, 0-639 active, 800 total
    input  wire [10:0]     i_v_count,           // Vertical counter, 0-479 active
    output wire [5:0]      o_red,               // Pixel for i_h_count - 1
    output wire [5:0]      o_green,             //
    output wire [5:0]      o_blue,              //
    output wire            o_enable             // Control[0], synchronized to i_clk_pixel
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int         WORDS     = 19200;   // 320 x 240 bytes / 4
    localparam logic [2:0] SIZE_BYTE = 3'd0;    // HSIZE encodings
    localparam logic [2:0] SIZE_HALF = 3'd1;
    localparam logic [1:0] WIN_PAL   = 2'b10;   // Window offset [17:16]: palette
    localparam logic [1:0] WIN_CTRL  = 2'b11;   // ... control word

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg  [7:0]  r_fb0 [0:WORDS-1];              // Pixel memory, byte lane 0 (block RAM)
    reg  [7:0]  r_fb1 [0:WORDS-1];              // Pixel memory, byte lane 1
    reg  [7:0]  r_fb2 [0:WORDS-1];              // Pixel memory, byte lane 2
    reg  [7:0]  r_fb3 [0:WORDS-1];              // Pixel memory, byte lane 3
    reg  [17:0] r_palette [0:255];              // RGB666 palette (block RAM)
    reg  [17:0] r_rgb;                          // Video: the palette read (current pixel)
    reg         r_wr;                           // Data phase of a write
    reg  [17:0] r_adr;                          // Its address (window offset)
    reg  [2:0]  r_size;                         // Its size
    reg         r_ctrl_enable;                  // Control[0]
    reg  [1:0]  r_enable_sync;                  // Control[0] in the pixel domain
    reg  [31:0] r_word;                         // Video: word holding the next pixel
    reg  [1:0]  r_byte;                         // Video: its byte lane
    reg         r_vblank_pix;                   // Video: in vertical blank (pixel domain)
    reg  [2:0]  r_vblank_sync;                  // r_vblank_pix synchronized to i_clk
    reg  [15:0] r_frame_cnt;                    // Frames, counted in i_clk from r_vblank_sync
    reg         r_rd_ctrl;                      // Data phase of a control-word read
    logic [3:0]  c_be;                          // Byte enables of the write in its data phase
    logic        c_fb_wr;                       // Pixel memory write
    logic [14:0] c_widx;                        // Pixel memory write word
    logic [10:0] c_h_next;                      // Video: h two pixels ahead
    logic [10:0] c_v_next;                      // Video: its line
    logic [8:0]  c_fx;                          // Video: framebuffer x (0-319)
    logic [7:0]  c_fy;                          // Video: framebuffer y (0-239)
    logic [14:0] c_ridx;                        // Video: word index fy * 80 + fx / 4
    logic [7:0]  c_pixel;                       // Video: the pixel's palette index

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_HRDATA = r_rd_ctrl ? {r_frame_cnt, 14'd0, r_vblank_sync[1], r_ctrl_enable} : 32'd0;
    assign o_HREADY = 1'b1;

    assign c_be = (r_size == SIZE_BYTE) ? (4'b0001 << r_adr[1:0]) :
                  (r_size == SIZE_HALF) ? (r_adr[1] ? 4'b1100 : 4'b0011) : 4'b1111;
    assign c_fb_wr = r_wr && (r_adr[17] == 1'b0) && (r_adr[16:2] < WORDS);
    assign c_widx  = r_adr[16:2];

    // Fetch two pixels ahead: the word read on this edge selects the palette entry
    // read on the next, which is the colour shown on the one after. Reading the
    // palette on an edge lets XST put it in block RAM; an asynchronous read kept it
    // in LUTs.
    assign c_h_next = (i_h_count >= 11'd798) ? (i_h_count - 11'd798) : (i_h_count + 11'd2);
    assign c_v_next = (i_h_count >= 11'd798) ? ((i_v_count == 11'd524) ? 11'd0 : (i_v_count + 11'd1))
                                             : i_v_count;
    assign c_fx     = (c_h_next < 11'd640) ? c_h_next[9:1] : 9'd0;
    assign c_fy     = (c_v_next < 11'd480) ? c_v_next[8:1] : 8'd0;
    assign c_ridx   = {c_fy, 6'd0} + {2'd0, c_fy, 4'd0} + {8'd0, c_fx[8:2]};

    assign c_pixel  = (r_byte == 2'd0) ? r_word[7:0]   :
                      (r_byte == 2'd1) ? r_word[15:8]  :
                      (r_byte == 2'd2) ? r_word[23:16] : r_word[31:24];
    assign o_red    = r_rgb[17:12];
    assign o_green  = r_rgb[11:6];
    assign o_blue   = r_rgb[5:0];
    assign o_enable = r_enable_sync[1];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // AHB: every cycle is an address phase (HREADY is always 1); a write's data
    // arrives on HWDATA in the next cycle.
    always_ff @(posedge i_clk) begin : AHB_SIDE
        if (!i_rst_n) begin
            r_wr          <= 1'b0;
            r_adr         <= '0;
            r_size        <= '0;
            r_ctrl_enable <= 1'b0;
            r_rd_ctrl     <= 1'b0;
            r_vblank_sync <= '0;
            r_frame_cnt   <= '0;
        end
        else begin
            r_vblank_sync <= {r_vblank_sync[1:0], r_vblank_pix};
            if (r_vblank_sync[1] && !r_vblank_sync[2])
                r_frame_cnt <= r_frame_cnt + 16'd1;
            r_rd_ctrl <= i_HSEL && i_HTRANS[1] && !i_HWRITE && (i_HADDR[17:16] == WIN_CTRL);
            r_wr      <= i_HSEL && i_HTRANS[1] && i_HWRITE;
            r_adr     <= i_HADDR[17:0];
            r_size    <= i_HSIZE;
            if (r_wr && (r_adr[17:16] == WIN_CTRL))
                r_ctrl_enable <= i_HWDATA[0];
        end
    end : AHB_SIDE

    // Pixel memory and palette, CPU write ports (one per byte lane). No reset: they
    // are RAMs (block RAM), which a reset would prevent.
    always_ff @(posedge i_clk) begin : FB0_WRITE
        if (c_fb_wr && c_be[0]) r_fb0[c_widx] <= i_HWDATA[ 7: 0];
    end : FB0_WRITE
    always_ff @(posedge i_clk) begin : FB1_WRITE
        if (c_fb_wr && c_be[1]) r_fb1[c_widx] <= i_HWDATA[15: 8];
    end : FB1_WRITE
    always_ff @(posedge i_clk) begin : FB2_WRITE
        if (c_fb_wr && c_be[2]) r_fb2[c_widx] <= i_HWDATA[23:16];
    end : FB2_WRITE
    always_ff @(posedge i_clk) begin : FB3_WRITE
        if (c_fb_wr && c_be[3]) r_fb3[c_widx] <= i_HWDATA[31:24];
    end : FB3_WRITE
    always_ff @(posedge i_clk) begin : PALETTE_WRITE
        if (r_wr && (r_adr[17:16] == WIN_PAL))
            r_palette[r_adr[9:2]] <= i_HWDATA[17:0];
    end : PALETTE_WRITE

    // Video side. No reset: the pixel clock domain has none; the RAM reads and the
    // synchronizers settle within a frame of the clock starting.
    always_ff @(posedge i_clk_pixel) begin : VIDEO_READ
        r_word        <= {r_fb3[c_ridx], r_fb2[c_ridx], r_fb1[c_ridx], r_fb0[c_ridx]};
        r_rgb         <= r_palette[c_pixel];
        r_byte        <= c_fx[1:0];
        r_enable_sync <= {r_enable_sync[0], r_ctrl_enable};
        r_vblank_pix  <= (i_v_count >= 11'd480);
    end : VIDEO_READ

endmodule : ml505_ahb_framebuffer
`default_nettype wire
