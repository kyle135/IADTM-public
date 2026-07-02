//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sms_vdp_render.sv
//  Module:      sms_vdp_render
//  Description:
//      SMS VDP tile renderer (P2 bring-up).
//
//      Owns the 16 KB VRAM and 32-byte CRAM. Exposes CPU write ports (driven by
//      sms_vdp_regs) and a combinational CPU read port for VRAM reads. During
//      active video the background tile renderer produces one pixel per clock:
//
//        - Name table base:  reg2[3:1] * 0x800 (default 0x3800)
//        - Pattern base:     0x0000 (Mode 4, tiles 0-255)
//        - Tile format:      32 bytes per 8x8 tile (4 bit-planes, 4 bytes/row)
//        - CRAM format:      0bxxBBGGRR per entry (2 bits per channel)
//        - VGA output:       1-bit per channel (OR of 2-bit component)
//
//      Display geometry: SMS 256x192 rendered at 2x scale (512x384), centered
//      at (64, 48) within the 640x480 VGA active area.  Area outside SMS window
//      outputs black (0, 0, 0).
//
//  Date:        2026-07-02
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_vdp_render
(//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_clk,                  // Pixel clock (board 50 MHz)
    input  wire        i_rstn,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // CPU VRAM write port                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_vram_wr,              // VRAM write enable
    input  wire [13:0] i_vram_addr,            // VRAM write address
    input  wire [7:0]  i_vram_wdata,           // VRAM write data
    //------------------------------------------//---------------------------------------
    // CPU CRAM write port                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_cram_wr,              // CRAM write enable
    input  wire [4:0]  i_cram_addr,            // CRAM write address
    input  wire [7:0]  i_cram_wdata,           // CRAM write data
    //------------------------------------------//---------------------------------------
    // CPU VRAM read port (combinational)       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [13:0] i_vram_cpu_rd_addr,     // VRAM CPU read address
    output wire [7:0]  o_vram_cpu_rdata,       // VRAM CPU read data
    //------------------------------------------//---------------------------------------
    // VDP register inputs                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [7:0]  i_reg2,                 // Register 2 (name table base)
    //------------------------------------------//---------------------------------------
    // VGA timing inputs                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [10:0] i_h_count,              // Horizontal pixel counter
    input  wire [10:0] i_v_count,              // Vertical line counter
    input  wire        i_active_video,          // High during active display area
    //------------------------------------------//---------------------------------------
    // Pixel output (1-bit per channel)         // Descriptions
    //------------------------------------------//---------------------------------------
    output wire        o_r,                    // VGA red output
    output wire        o_g,                    // VGA green output
    output wire        o_b                     // VGA blue output
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    // SMS display mapped to VGA: 256x192 at 2x = 512x384, centered in 640x480
    localparam int SMS_XOFF = 64;   // (640 - 512) / 2
    localparam int SMS_YOFF = 48;   // (480 - 384) / 2
    localparam int SMS_XW   = 512;  // 256 * 2
    localparam int SMS_YH   = 384;  // 192 * 2

    //-----------------------------------------------------------------------------------
    // VRAM and CRAM storage
    //-----------------------------------------------------------------------------------
    logic [7:0] r_vram [0:16383];
    logic [7:0] r_cram [0:31];

    //-----------------------------------------------------------------------------------
    // CPU write ports (registered)
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : CPU_WRITES
        if (i_vram_wr) r_vram[i_vram_addr] <= i_vram_wdata;
        if (i_cram_wr) r_cram[i_cram_addr] <= i_cram_wdata;
    end : CPU_WRITES

    //-----------------------------------------------------------------------------------
    // CPU VRAM read (combinational)
    //-----------------------------------------------------------------------------------
    assign o_vram_cpu_rdata = r_vram[i_vram_cpu_rd_addr];

    //-----------------------------------------------------------------------------------
    // Combinational tile renderer
    //-----------------------------------------------------------------------------------

    // -- Window detection --
    wire w_in_sms_h = (i_h_count >= 11'(SMS_XOFF)) && (i_h_count < 11'(SMS_XOFF + SMS_XW));
    wire w_in_sms_v = (i_v_count >= 11'(SMS_YOFF)) && (i_v_count < 11'(SMS_YOFF + SMS_YH));
    wire w_in_sms   = w_in_sms_h && w_in_sms_v && i_active_video;

    // -- SMS pixel coordinates (2x scale) --
    wire [7:0] w_sms_x = 8'(i_h_count - 11'(SMS_XOFF)) >> 1;  // 0-255
    wire [7:0] w_sms_y = 8'(i_v_count - 11'(SMS_YOFF)) >> 1;  // 0-191

    // -- Tile and pixel-within-tile coordinates --
    wire [4:0] w_tile_col = w_sms_x[7:3];   // 0-31
    wire [4:0] w_tile_row = w_sms_y[7:3];   // 0-23
    wire [2:0] w_bit_x    = w_sms_x[2:0];   // pixel column within tile
    wire [2:0] w_bit_y    = w_sms_y[2:0];   // pixel row within tile

    // -- Name table base: reg2[3:1] * 0x800 --
    wire [13:0] w_name_base = {i_reg2[3:1], 11'b0};

    // -- Name table entry address (2 bytes per tile, 32 tiles per row = 64 bytes/row) --
    wire [13:0] w_name_addr = w_name_base
                            + {3'b0, w_tile_row, 6'b0}   // row * 64
                            + {8'b0, w_tile_col, 1'b0};  // col * 2

    // -- Name table entry --
    wire [7:0]  w_nt_lo    = r_vram[w_name_addr];
    wire [7:0]  w_nt_hi    = r_vram[w_name_addr + 14'd1];
    wire [8:0]  w_tile_num = {w_nt_hi[0], w_nt_lo};     // 9-bit tile number
    wire        w_h_flip   = w_nt_hi[1];                 // horizontal flip
    wire        w_v_flip   = w_nt_hi[2];                 // vertical flip
    wire        w_palette  = w_nt_hi[3];                 // palette select (0=BG, 1=sprite)

    // -- Apply flip --
    wire [2:0] w_px = w_h_flip ? (3'd7 - w_bit_x) : w_bit_x;
    wire [2:0] w_py = w_v_flip ? (3'd7 - w_bit_y) : w_bit_y;

    // -- Pattern data address: tile_num * 32 + row * 4 --
    wire [13:0] w_pat_base = {w_tile_num, 5'b0};                // tile_num << 5
    wire [13:0] w_pat_addr = w_pat_base + {9'b0, w_py, 2'b0};  // + row << 2

    // -- Bit position within plane byte (bit 7 = leftmost pixel) --
    wire [2:0] w_bit_pos = 3'd7 - w_px;

    // -- Read 4 bit-planes for this row --
    wire [7:0] w_plane0 = r_vram[w_pat_addr];
    wire [7:0] w_plane1 = r_vram[w_pat_addr + 14'd1];
    wire [7:0] w_plane2 = r_vram[w_pat_addr + 14'd2];
    wire [7:0] w_plane3 = r_vram[w_pat_addr + 14'd3];

    // -- 4-bit color index from interleaved bit planes --
    wire [3:0] w_color_idx = {w_plane3[w_bit_pos], w_plane2[w_bit_pos],
                              w_plane1[w_bit_pos], w_plane0[w_bit_pos]};

    // -- CRAM lookup: {palette_bit, color_index} = 5-bit CRAM address --
    wire [4:0] w_cram_idx = {w_palette, w_color_idx};
    wire [7:0] w_color    = r_cram[w_cram_idx];

    // -- SMS CRAM format: 0bxxBBGGRR (bits[5:4]=R, bits[3:2]=G, bits[1:0]=B) --
    wire w_r_px = w_color[5] | w_color[4];
    wire w_g_px = w_color[3] | w_color[2];
    wire w_b_px = w_color[1] | w_color[0];

    // -- Output: SMS pixel inside window, black elsewhere --
    assign o_r = w_in_sms ? w_r_px : 1'b0;
    assign o_g = w_in_sms ? w_g_px : 1'b0;
    assign o_b = w_in_sms ? w_b_px : 1'b0;

endmodule : sms_vdp_render
`default_nettype wire
