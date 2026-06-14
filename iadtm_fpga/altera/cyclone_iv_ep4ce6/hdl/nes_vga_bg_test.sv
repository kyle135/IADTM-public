//---------------------------------------------------------------------------------------
//  File:        nes_vga_bg_test.sv
//  Module:      nes_vga_bg_test
//  Description:
//      Phase-1 visual bring-up VGA generator (640x480@60Hz @ 25 MHz pixel clock)
//      used to verify raster output plumbing before full PPU pixel pipeline.
//---------------------------------------------------------------------------------------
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
    output wire o_hsync,
    output wire o_vsync,
    output wire o_r,
    output wire o_g,
    output wire o_b,
    output wire o_ppu_vblank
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

    reg [9:0] r_h = 10'd0;
    reg [9:0] r_v = 10'd0;

    // Phase-2 stepping stone: tiny nametable-style VRAM updated by CPU writes.
    // 32x30 tiles = 960 bytes; we allocate 1 KB and wrap naturally.
    reg [7:0] r_nt_vram [0:1023];

    wire w_visible;
    wire w_vblank;
    wire w_sync_h;
    wire w_sync_v;
    wire [9:0] w_px_x;
    wire [9:0] w_px_y;
    wire [2:0] w_bar;
    wire [2:0] w_rgb;
    wire [2:0] w_base_rgb;
    wire [2:0] w_tile_rgb;
    wire       w_show_bg;
    wire [2:0] w_ctrl_mix;
    wire [13:0] w_ppu_addr;
    wire [5:0]  w_tile_x;
    wire [5:0]  w_tile_y;
    wire [9:0]  w_tile_index;
    wire [7:0]  w_tile_byte;

    assign w_visible = (r_h < H_VISIBLE) && (r_v < V_VISIBLE);
    assign w_vblank  = (r_v >= V_VISIBLE);

    // Active-low VGA sync pulses.
    assign w_sync_h = ~((r_h >= (H_VISIBLE + H_FRONT)) && (r_h < (H_VISIBLE + H_FRONT + H_SYNC)));
    assign w_sync_v = ~((r_v >= (V_VISIBLE + V_FRONT)) && (r_v < (V_VISIBLE + V_FRONT + V_SYNC)));

    // Use coarse scroll values so CPU writes to $2005 are visible on screen.
    assign w_px_x = r_h + {2'b00, i_ppu_scroll_x};
    assign w_px_y = r_v + {2'b00, i_ppu_scroll_y};
    assign w_tile_x = w_px_x[9:3];
    assign w_tile_y = w_px_y[9:3];
    assign w_tile_index = ({4'b0000, w_tile_y} * 10'd32) + {4'b0000, w_tile_x};
    assign w_tile_byte  = r_nt_vram[w_tile_index[9:0]];
    assign w_ppu_addr   = {i_ppu_addr_hi[5:0], i_ppu_addr_lo};

    // 8 vertical bars shifted by scroll; flip by row for easy motion cue.
    assign w_bar      = w_px_x[9:7];
    assign w_base_rgb = w_bar ^ {3{w_px_y[6]}};
    assign w_tile_rgb = {w_tile_byte[0], w_tile_byte[1], w_tile_byte[2]} ^ {3{w_tile_byte[7]}};

    // Mix in PPU register state so software-visible writes affect video output.
    assign w_ctrl_mix = i_ppu_ctrl[2:0] ^ i_ppu_addr_hi[2:0] ^ i_ppu_addr_lo[2:0]
                      ^ i_ppu_data_out[2:0];
    assign w_show_bg  = i_ppu_mask[3] | i_ppu_mask[4];
    assign w_rgb      = w_show_bg ? (w_tile_rgb ^ w_base_rgb ^ w_ctrl_mix) : 3'b000;

    assign o_hsync = w_sync_h;
    assign o_vsync = w_sync_v;
    assign o_r     = w_visible ? w_rgb[2] : 1'b0;
    assign o_g     = w_visible ? w_rgb[1] : 1'b0;
    assign o_b     = w_visible ? w_rgb[0] : 1'b0;
    assign o_ppu_vblank = w_vblank;

    always_ff @(posedge i_pix_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            r_h <= 10'd0;
            r_v <= 10'd0;
        end else begin
            // Capture CPU PPUDATA writes into a nametable-like region.
            // Accept $2000-$23FF and mirror lower 10 bits for simplicity.
            if (i_ppu_data_wr && (w_ppu_addr[13:10] == 4'b1000)) begin
                r_nt_vram[w_ppu_addr[9:0]] <= i_ppu_data_out;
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
