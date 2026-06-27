//---------------------------------------------------------------------------------------
//  File:        nes_vga_bg_test.sv
//  Module:      nes_vga_bg_test
//  Description:
//      Phase-2 background renderer bridge for NES bring-up.
//      This block keeps VGA timing generation local, while sourcing visible pixel
//      data from PPU-like structures:
//        - pattern memory (CHR-style)
//        - nametable memory
//        - attribute lookup
//        - palette RAM lookup
//
//      It is not cycle-accurate NES PPU fetch timing, but it follows the same
//      address decomposition and data path shape so software writes to PPU
//      registers and PPUDATA produce coherent tile-map output.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module nes_vga_bg_test (
    input  wire i_pix_clk,
    input  wire i_rstn,
    input  wire [7:0] i_ppu_ctrl,
    input  wire [7:0] i_ppu_mask,
    input  wire [7:0] i_ppu_scroll_x,
    input  wire [7:0] i_ppu_scroll_y,
    input  wire [7:0] i_ppu_addr_hi,
    input  wire [7:0] i_ppu_addr_lo,
    input  wire [7:0] i_ppu_data_out,
    input  wire       i_ppu_data_wr,
    output logic [7:0] o_ppu_data_in,
    output logic [7:0] o_ppu_data_underlay,
    output wire o_hsync,
    output wire o_vsync,
    output wire o_r,
    output wire o_g,
    output wire o_b,
    output wire o_ppu_vblank
);

    // -------------------------------------------------------------------------
    // Teaching Note:
    // This module has two conceptually separate responsibilities:
    //   (A) Generate VGA raster timing (hsync/vsync/x/y counters)
    //   (B) Convert NES-like background memory contents into RGB pixels
    //
    // It is intentionally an educational bridge to a full PPU:
    //   - timing is VGA-friendly and local
    //   - fetch/decode path mirrors NES background concepts
    // -------------------------------------------------------------------------

    localparam integer H_VISIBLE = 640;
    localparam integer H_FRONT   = 16;
    localparam integer H_SYNC    = 96;
    localparam integer H_BACK    = 48;
    localparam integer H_TOTAL   = H_VISIBLE + H_FRONT + H_SYNC + H_BACK;

    localparam integer V_VISIBLE = 480;
    localparam integer V_FRONT   = 10;
    localparam integer V_SYNC    = 2;
    localparam integer V_BACK    = 33;
    localparam integer V_TOTAL   = V_VISIBLE + V_FRONT + V_SYNC + V_BACK;

    localparam integer NES_W      = 256;
    localparam integer NES_H      = 240;
    localparam integer NES_SCALE  = 2;
    localparam integer NES_WIN_W  = NES_W * NES_SCALE; // 512
    localparam integer NES_WIN_H  = NES_H * NES_SCALE; // 480
    localparam integer NES_X_OFF  = (H_VISIBLE - NES_WIN_W) / 2; // center horizontally
    localparam integer NES_X_END  = NES_X_OFF + NES_WIN_W;

    reg [9:0] r_h = 10'd0;
    reg [9:0] r_v = 10'd0;

    // CHR RAM-style backing store ($0000-$1FFF).
    // Stores 8x8 tile pattern bytes in two bitplanes per tile row.
    reg [7:0] r_chr [0:8191];

    // 4 nametables x 1KB each ($2000-$2FFF region shape).
    // Includes both tile ID area and attribute area at +$3C0 per table.
    reg [7:0] r_nt [0:4095];

    // Palette RAM ($3F00-$3F1F).
    // In this bridge implementation, low 3 bits map directly to RGB outputs.
    reg [7:0] r_pal [0:31];

    integer idx;

    wire w_visible;
    wire w_vblank;
    wire w_sync_h;
    wire w_sync_v;
    wire w_in_nes_view;
    wire w_bg_enable;
    wire [13:0] w_ppu_addr;
    wire [13:0] w_ppu_underlay_addr;

    wire [9:0] w_src_x;
    wire [9:0] w_src_y;
    wire [7:0] w_nes_x;
    wire [7:0] w_nes_y;
    wire [8:0] w_scroll_x;
    wire [8:0] w_scroll_y;

    wire [5:0] w_coarse_x;
    wire [5:0] w_coarse_y;
    wire [2:0] w_fine_x;
    wire [2:0] w_fine_y;

    wire [4:0] w_nt_x;
    wire [4:0] w_nt_y;
    wire [1:0] w_nt_sel;
    wire [11:0] w_nt_base;
    wire [11:0] w_nt_addr;
    wire [11:0] w_at_addr;

    wire [9:0] w_nt_row_off;
    wire [9:0] w_at_row_off;
    wire [7:0] w_tile_id;
    wire [7:0] w_attr;
    wire [1:0] w_attr_quad;
    wire [1:0] w_attr_hi;

    wire [12:0] w_chr_lo_addr;
    wire [12:0] w_chr_hi_addr;
    wire [7:0] w_pat_lo;
    wire [7:0] w_pat_hi;
    wire       w_bit_lo;
    wire       w_bit_hi;
    wire [1:0] w_pix_lohi;

    wire [4:0] w_pal_addr;
    wire [7:0] w_pal_data;
    wire [2:0] w_rgb;

    function automatic [4:0] f_pal_addr;
        input [4:0] i_raw;
        begin
            unique case (i_raw)
                5'h10: f_pal_addr = 5'h00;
                5'h14: f_pal_addr = 5'h04;
                5'h18: f_pal_addr = 5'h08;
                5'h1C: f_pal_addr = 5'h0C;
                default: f_pal_addr = i_raw;
            endcase
        end
    endfunction

    function automatic [7:0] f_ppu_read_byte;
        input [13:0] i_addr;
        begin
            if (i_addr <= 14'h1FFF) begin
                f_ppu_read_byte = r_chr[i_addr[12:0]];
            end else if ((i_addr >= 14'h2000) && (i_addr <= 14'h3EFF)) begin
                f_ppu_read_byte = r_nt[i_addr[11:0]];
            end else if ((i_addr >= 14'h3F00) && (i_addr <= 14'h3FFF)) begin
                f_ppu_read_byte = r_pal[f_pal_addr(i_addr[4:0])];
            end else begin
                f_ppu_read_byte = 8'h00;
            end
        end
    endfunction

    assign w_visible = (r_h < H_VISIBLE) && (r_v < V_VISIBLE);
    assign w_vblank  = (r_v >= V_VISIBLE);
    assign w_bg_enable = i_ppu_mask[3] | i_ppu_mask[4];
    assign w_ppu_addr = {i_ppu_addr_hi[5:0], i_ppu_addr_lo};
    assign w_ppu_underlay_addr = {2'b10, w_ppu_addr[11:0]};

    // Active-low VGA sync pulses.
    assign w_sync_h = ~((r_h >= (H_VISIBLE + H_FRONT)) && (r_h < (H_VISIBLE + H_FRONT + H_SYNC)));
    assign w_sync_v = ~((r_v >= (V_VISIBLE + V_FRONT)) && (r_v < (V_VISIBLE + V_FRONT + V_SYNC)));

    // Render NES at 2x scale centered in 640x480.
    // Each NES pixel becomes a 2x2 VGA block.
    assign w_in_nes_view = (r_h >= NES_X_OFF) && (r_h < NES_X_END) && (r_v < NES_WIN_H);
    assign w_src_x = r_h - NES_X_OFF;
    assign w_src_y = r_v;
    assign w_nes_x = w_src_x[8:1];
    assign w_nes_y = w_src_y[8:1];

    // Add PPUSCROLL to viewport pixel coordinate (wrap naturally via truncation).
    assign w_scroll_x = {1'b0, w_nes_x} + {1'b0, i_ppu_scroll_x};
    assign w_scroll_y = {1'b0, w_nes_y} + {1'b0, i_ppu_scroll_y};

    assign w_coarse_x = w_scroll_x[8:3];
    assign w_coarse_y = w_scroll_y[8:3];
    assign w_fine_x   = w_scroll_x[2:0];
    assign w_fine_y   = w_scroll_y[2:0];

    // Coarse/fine decomposition is a core PPU concept:
    //   coarse -> tile index within nametable
    //   fine   -> pixel row/column within an 8x8 tile
    assign w_nt_x = w_coarse_x[4:0];
    assign w_nt_y = w_coarse_y[4:0];

    // 2x2 nametable selection, XOR-shifted by PPUCTRL[1:0] base nametable bits.
    assign w_nt_sel = {w_coarse_y[5], w_coarse_x[5]} ^ i_ppu_ctrl[1:0];
    assign w_nt_base = {w_nt_sel, 10'b0};

    // Name/attribute addresses follow NES layout inside each 1KB nametable.
    // Name table:   base + (tile_y * 32) + tile_x
    // Attribute:    base + 0x3C0 + ((tile_y/4) * 8) + (tile_x/4)
    assign w_nt_row_off = ({5'b0, w_nt_y} << 5);
    assign w_nt_addr = w_nt_base + {2'b00, w_nt_row_off} + {7'b0, w_nt_x};
    assign w_at_row_off = ({7'b0, w_nt_y[4:2]} << 3);
    assign w_at_addr = w_nt_base + 12'h3C0 + {2'b00, w_at_row_off} + {9'b0, w_nt_x[4:2]};

    assign w_tile_id = r_nt[w_nt_addr];
    assign w_attr = r_nt[w_at_addr];

    // Attribute quadrant selection within 4x4 tile block.
    assign w_attr_quad = {w_nt_y[1], w_nt_x[1]};
    assign w_attr_hi = (w_attr_quad == 2'b00) ? w_attr[1:0] :
                       (w_attr_quad == 2'b01) ? w_attr[3:2] :
                       (w_attr_quad == 2'b10) ? w_attr[5:4] :
                                                 w_attr[7:6];

    // Pattern fetch from selected background pattern table (PPUCTRL bit 4).
    // Each tile contributes 16 bytes: 8 low-plane + 8 high-plane rows.
    assign w_chr_lo_addr = {i_ppu_ctrl[4], w_tile_id, w_fine_y};
    assign w_chr_hi_addr = {i_ppu_ctrl[4], w_tile_id, 1'b1, w_fine_y};
    assign w_pat_lo = r_chr[w_chr_lo_addr];
    assign w_pat_hi = r_chr[w_chr_hi_addr];

    assign w_bit_lo = w_pat_lo[3'd7 - w_fine_x];
    assign w_bit_hi = w_pat_hi[3'd7 - w_fine_x];
    assign w_pix_lohi = {w_bit_hi, w_bit_lo};

    // Palette lookup. Pixel=0 uses universal background color at palette[0].
    // Non-zero pixel combines attribute high bits with pattern low bits.
    assign w_pal_addr = (w_pix_lohi == 2'b00) ? 5'h00 : {1'b0, w_attr_hi, w_pix_lohi};
    assign w_pal_data = r_pal[w_pal_addr];

    assign w_rgb = (w_in_nes_view && w_bg_enable) ? w_pal_data[2:0] : 3'b000;

    assign o_hsync = w_sync_h;
    assign o_vsync = w_sync_v;
    assign o_r     = w_visible ? w_rgb[2] : 1'b0;
    assign o_g     = w_visible ? w_rgb[1] : 1'b0;
    assign o_b     = w_visible ? w_rgb[0] : 1'b0;
    assign o_ppu_vblank = w_vblank;

    always_comb begin
        o_ppu_data_in = f_ppu_read_byte(w_ppu_addr);
        o_ppu_data_underlay = f_ppu_read_byte(w_ppu_underlay_addr);
    end

    always_ff @(posedge i_pix_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            r_h <= 10'd0;
            r_v <= 10'd0;
            // Quartus requires compile-time loop termination under 5000 iterations.
            for (idx = 0; idx < 4096; idx = idx + 1)
                r_chr[idx] <= 8'h00;
            for (idx = 4096; idx < 8192; idx = idx + 1)
                r_chr[idx] <= 8'h00;
            for (idx = 0; idx < 2048; idx = idx + 1)
                r_nt[idx] <= 8'h00;
            for (idx = 2048; idx < 4096; idx = idx + 1)
                r_nt[idx] <= 8'h00;
            for (idx = 0; idx < 32; idx = idx + 1)
                r_pal[idx] <= idx[7:0];
        end else begin
            // CPU-visible PPUDATA write path into local PPU memories.
            // Address decode mirrors canonical PPU map segments used in this phase.
            if (i_ppu_data_wr) begin
                if (w_ppu_addr <= 14'h1FFF) begin
                    r_chr[w_ppu_addr[12:0]] <= i_ppu_data_out;
                end else if ((w_ppu_addr >= 14'h2000) && (w_ppu_addr <= 14'h2FFF)) begin
                    r_nt[w_ppu_addr[11:0]] <= i_ppu_data_out;
                end else if ((w_ppu_addr >= 14'h3F00) && (w_ppu_addr <= 14'h3FFF)) begin
                    r_pal[f_pal_addr(w_ppu_addr[4:0])] <= i_ppu_data_out;
                end
            end

            if (r_h == (H_TOTAL - 1)) begin
                r_h <= 10'd0;
                if (r_v == (V_TOTAL - 1)) begin
                    r_v <= 10'd0;
                end else begin
                    r_v <= r_v + 10'd1;
                end
            end else begin
                r_h <= r_h + 10'd1;
            end
        end
    end

endmodule
