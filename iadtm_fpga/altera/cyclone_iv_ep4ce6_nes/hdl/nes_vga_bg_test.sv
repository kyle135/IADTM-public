//---------------------------------------------------------------------------------------
//  File:        nes_vga_bg_test.sv
//  Module:      nes_vga_bg_test
//  Description:
//      Resource-light VGA bridge for NES bring-up on EP4CE6.
//      Keeps timing and CPU-visible PPU register interfaces stable, while using
//      a compact test-pattern renderer to avoid fitter overflow.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module nes_vga_bg_test (
    input  wire        i_pix_clk,
    input  wire        i_rstn,
    input  wire [7:0]  i_ppu_ctrl,
    input  wire [7:0]  i_ppu_mask,
    input  wire [7:0]  i_ppu_scroll_x,
    input  wire [7:0]  i_ppu_scroll_y,
    input  wire [7:0]  i_ppu_addr_hi,
    input  wire [7:0]  i_ppu_addr_lo,
    input  wire [7:0]  i_ppu_data_out,
    input  wire        i_ppu_data_wr,
    output logic [7:0] o_ppu_data_in,
    output logic [7:0] o_ppu_data_underlay,
    output wire        o_hsync,
    output wire        o_vsync,
    output wire        o_r,
    output wire        o_g,
    output wire        o_b,
    output wire        o_ppu_vblank
);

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
    localparam integer NES_WIN_W  = NES_W * NES_SCALE;
    localparam integer NES_WIN_H  = NES_H * NES_SCALE;
    localparam integer NES_X_OFF  = (H_VISIBLE - NES_WIN_W) / 2;
    localparam integer NES_X_END  = NES_X_OFF + NES_WIN_W;

    reg [9:0] r_h = 10'd0;
    reg [9:0] r_v = 10'd0;

    // Keep only palette storage for compact CPU-visible color control.
    reg [7:0] r_pal [0:31];

    wire       w_visible;
    wire       w_vblank;
    wire       w_sync_h;
    wire       w_sync_v;
    wire       w_in_nes_view;
    wire [13:0] w_ppu_addr;

    wire [9:0] w_src_x;
    wire [9:0] w_src_y;
    wire [7:0] w_nes_x;
    wire [7:0] w_nes_y;
    wire [8:0] w_scroll_x;
    wire [8:0] w_scroll_y;

    wire [2:0] w_band_sel;
    wire [2:0] w_tile_mix;
    wire [4:0] w_pal_addr;
    wire [7:0] w_pal_data;
    wire [2:0] w_rgb;

    function automatic [4:0] f_pal_addr;
        input [4:0] i_raw;
        begin
            case (i_raw)
                5'h10: f_pal_addr = 5'h00;
                5'h14: f_pal_addr = 5'h04;
                5'h18: f_pal_addr = 5'h08;
                5'h1C: f_pal_addr = 5'h0C;
                default: f_pal_addr = i_raw;
            endcase
        end
    endfunction

    assign w_visible = (r_h < H_VISIBLE) && (r_v < V_VISIBLE);
    assign w_vblank  = (r_v >= V_VISIBLE);
    assign w_ppu_addr = {i_ppu_addr_hi[5:0], i_ppu_addr_lo};

    assign w_sync_h = ~((r_h >= (H_VISIBLE + H_FRONT)) && (r_h < (H_VISIBLE + H_FRONT + H_SYNC)));
    assign w_sync_v = ~((r_v >= (V_VISIBLE + V_FRONT)) && (r_v < (V_VISIBLE + V_FRONT + V_SYNC)));

    assign w_in_nes_view = (r_h >= NES_X_OFF) && (r_h < NES_X_END) && (r_v < NES_WIN_H);
    assign w_src_x = r_h - NES_X_OFF;
    assign w_src_y = r_v;
    assign w_nes_x = w_src_x[8:1];
    assign w_nes_y = w_src_y[8:1];

    assign w_scroll_x = {1'b0, w_nes_x} + {1'b0, i_ppu_scroll_x};
    assign w_scroll_y = {1'b0, w_nes_y} + {1'b0, i_ppu_scroll_y};

    // Low-cost visual pattern: scrolling tile/checker bands using palette entries.
    assign w_band_sel = w_scroll_y[7:5] ^ w_scroll_x[7:5];
    assign w_tile_mix = {w_scroll_y[4], w_scroll_x[4], w_scroll_y[3] ^ w_scroll_x[3]};
    assign w_pal_addr = (w_tile_mix == 3'b000) ? {2'b00, w_band_sel} : {2'b00, w_tile_mix};
    assign w_pal_data = r_pal[w_pal_addr];
    assign w_rgb = (w_in_nes_view && (i_ppu_mask[3] | i_ppu_mask[4])) ? w_pal_data[2:0] : 3'b000;

    assign o_hsync = w_sync_h;
    assign o_vsync = w_sync_v;
    assign o_r     = w_visible ? w_rgb[2] : 1'b0;
    assign o_g     = w_visible ? w_rgb[1] : 1'b0;
    assign o_b     = w_visible ? w_rgb[0] : 1'b0;
    assign o_ppu_vblank = w_vblank;

    always_comb begin
        // Maintain a minimal PPUDATA read contract for palette region only.
        if ((w_ppu_addr >= 14'h3F00) && (w_ppu_addr <= 14'h3FFF)) begin
            o_ppu_data_in = r_pal[f_pal_addr(w_ppu_addr[4:0])];
            o_ppu_data_underlay = r_pal[f_pal_addr(w_ppu_addr[4:0])];
        end else begin
            o_ppu_data_in = 8'h00;
            o_ppu_data_underlay = 8'h00;
        end
    end

    always_ff @(posedge i_pix_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            r_h <= 10'd0;
            r_v <= 10'd0;
            for (int idx = 0; idx < 32; idx = idx + 1)
                r_pal[idx] <= idx[7:0];
        end else begin
            if (i_ppu_data_wr && (w_ppu_addr >= 14'h3F00) && (w_ppu_addr <= 14'h3FFF)) begin
                r_pal[f_pal_addr(w_ppu_addr[4:0])] <= i_ppu_data_out;
            end

            if (r_h == (H_TOTAL - 1)) begin
                r_h <= 10'd0;
                if (r_v == (V_TOTAL - 1))
                    r_v <= 10'd0;
                else
                    r_v <= r_v + 10'd1;
            end else begin
                r_h <= r_h + 10'd1;
            end
        end
    end

endmodule
