//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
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
//      clk_pixel): XST 14.7 never finished analyzing one 32-bit array written a
//      byte at a time. The palette is distributed RAM read asynchronously.
//
//  Date:        2026-11-25
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_ahb_framebuffer
(   //------------------------------------------//---------------------------------------
    // CPU side (i_clk)                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // System clock
    input  wire            i_rst_n,             // Active-low reset
    input  wire            HSEL,                // Slave select
    input  wire            HWRITE,              // 1 = write
    input  wire [1:0]      HTRANS,              // Transfer type
    input  wire [2:0]      HSIZE,               // 0 byte, 1 halfword, 2 word
    input  wire [31:0]     HADDR,               // Byte address
    input  wire [31:0]     HWDATA,              // Write data (data phase)
    output wire [31:0]     HRDATA,              // Control/status word, else 0
    output wire            HREADY,              // Always 1
    //------------------------------------------//---------------------------------------
    // Video side (clk_pixel)                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            clk_pixel,           // Pixel clock
    input  wire [10:0]     h_count,             // Horizontal counter, 0-639 active, 800 total
    input  wire [10:0]     v_count,             // Vertical counter, 0-479 active
    output wire [5:0]      o_red,               // Pixel for h_count - 1
    output wire [5:0]      o_green,             //
    output wire [5:0]      o_blue,              //
    output wire            o_enable             // Control[0], synchronized to clk_pixel
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer WORDS = 19200;           // 320 x 240 bytes / 4

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg  [7:0]  r_fb0 [0:WORDS-1];              // Pixel memory, byte lane 0 (block RAM)
    reg  [7:0]  r_fb1 [0:WORDS-1];              // Pixel memory, byte lane 1
    reg  [7:0]  r_fb2 [0:WORDS-1];              // Pixel memory, byte lane 2
    reg  [7:0]  r_fb3 [0:WORDS-1];              // Pixel memory, byte lane 3
    reg  [17:0] r_palette [0:255];              // RGB666 palette (distributed RAM)
    reg         r_wr;                           // Data phase of a write
    reg  [17:0] r_addr;                         // Its address (window offset)
    reg  [2:0]  r_size;                         // Its size
    reg         r_ctrl_enable;                  // Control[0]
    reg  [1:0]  r_enable_sync;                  // Control[0] in the pixel domain
    reg  [31:0] r_word;                         // Video: word holding the next pixel
    reg  [1:0]  r_byte;                         // Video: its byte lane
    reg         r_vblank_pix;                   // Video: in vertical blank (pixel domain)
    reg  [2:0]  r_vblank_sync;                  // r_vblank_pix synchronized to i_clk
    reg  [15:0] r_frame_cnt;                    // Frames, counted in i_clk from r_vblank_sync
    reg         r_rd_ctrl;                      // Data phase of a control-word read
    wire [3:0]  w_be;                           // Byte enables of the write in its data phase
    wire        w_fb_we;                        // Pixel memory write
    wire [14:0] w_widx;                         // Pixel memory write word
    wire [10:0] w_h_next;                       // Video: next pixel's h
    wire [10:0] w_v_next;                       // Video: next pixel's line
    wire [8:0]  w_fx;                           // Video: framebuffer x (0-319)
    wire [7:0]  w_fy;                           // Video: framebuffer y (0-239)
    wire [14:0] w_ridx;                         // Video: word index fy * 80 + fx / 4
    wire [7:0]  w_pixel;                        // Video: the pixel's palette index
    wire [17:0] w_rgb;                          // Video: its colour

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign HRDATA = r_rd_ctrl ? {r_frame_cnt, 14'd0, r_vblank_sync[1], r_ctrl_enable} : 32'd0;
    assign HREADY = 1'b1;

    assign w_be = (r_size == 3'd0) ? (4'b0001 << r_addr[1:0]) :
                  (r_size == 3'd1) ? (r_addr[1] ? 4'b1100 : 4'b0011) : 4'b1111;
    assign w_fb_we = r_wr && (r_addr[17] == 1'b0) && (r_addr[16:2] < WORDS);
    assign w_widx  = r_addr[16:2];

    // Fetch one pixel ahead: the word read on this edge is used on the next.
    assign w_h_next = (h_count == 11'd799) ? 11'd0 : (h_count + 11'd1);
    assign w_v_next = (h_count == 11'd799) ? ((v_count == 11'd524) ? 11'd0 : (v_count + 11'd1)) : v_count;
    assign w_fx     = (w_h_next < 11'd640) ? w_h_next[9:1] : 9'd0;
    assign w_fy     = (w_v_next < 11'd480) ? w_v_next[8:1] : 8'd0;
    assign w_ridx   = {w_fy, 6'd0} + {2'd0, w_fy, 4'd0} + {8'd0, w_fx[8:2]};

    assign w_pixel  = (r_byte == 2'd0) ? r_word[7:0]   :
                      (r_byte == 2'd1) ? r_word[15:8]  :
                      (r_byte == 2'd2) ? r_word[23:16] : r_word[31:24];
    assign w_rgb    = r_palette[w_pixel];
    assign o_red    = w_rgb[17:12];
    assign o_green  = w_rgb[11:6];
    assign o_blue   = w_rgb[5:0];
    assign o_enable = r_enable_sync[1];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // AHB: every cycle is an address phase (HREADY is always 1); a write's data
    // arrives on HWDATA in the next cycle.
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_wr          <= 1'b0;
            r_addr        <= 18'd0;
            r_size        <= 3'd0;
            r_ctrl_enable <= 1'b0;
            r_rd_ctrl     <= 1'b0;
            r_vblank_sync <= 3'd0;
            r_frame_cnt   <= 16'd0;
        end
        else begin
            r_vblank_sync <= {r_vblank_sync[1:0], r_vblank_pix};
            if (r_vblank_sync[1] && !r_vblank_sync[2])
                r_frame_cnt <= r_frame_cnt + 16'd1;
            r_rd_ctrl <= HSEL && HTRANS[1] && !HWRITE && (HADDR[17:16] == 2'b11);
            r_wr   <= HSEL && HTRANS[1] && HWRITE;
            r_addr <= HADDR[17:0];
            r_size <= HSIZE;
            if (r_wr && (r_addr[17:16] == 2'b11))
                r_ctrl_enable <= HWDATA[0];
        end
    end

    // Pixel memory, CPU write ports (one per byte lane).
    always @(posedge i_clk) if (w_fb_we && w_be[0]) r_fb0[w_widx] <= HWDATA[ 7: 0];
    always @(posedge i_clk) if (w_fb_we && w_be[1]) r_fb1[w_widx] <= HWDATA[15: 8];
    always @(posedge i_clk) if (w_fb_we && w_be[2]) r_fb2[w_widx] <= HWDATA[23:16];
    always @(posedge i_clk) if (w_fb_we && w_be[3]) r_fb3[w_widx] <= HWDATA[31:24];

    // Palette, CPU write port.
    always @(posedge i_clk) begin
        if (r_wr && (r_addr[17:16] == 2'b10))
            r_palette[r_addr[9:2]] <= HWDATA[17:0];
    end

    // Pixel memory, video read port.
    always @(posedge clk_pixel) begin
        r_word        <= {r_fb3[w_ridx], r_fb2[w_ridx], r_fb1[w_ridx], r_fb0[w_ridx]};
        r_byte        <= w_fx[1:0];
        r_enable_sync <= {r_enable_sync[0], r_ctrl_enable};
        r_vblank_pix  <= (v_count >= 11'd480);
    end

endmodule : ml505_ahb_framebuffer
`default_nettype wire
