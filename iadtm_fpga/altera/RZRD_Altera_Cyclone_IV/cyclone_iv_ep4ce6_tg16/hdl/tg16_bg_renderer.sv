`timescale 1ns/1ps
`default_nettype none
module tg16_bg_renderer (
    input  wire         i_clk,
    input  wire         i_rstn,
    input  wire         i_enable,
    input  wire [9:0]   i_x,
    input  wire [9:0]   i_y,
    input  wire [9:0]   i_scroll_x,
    input  wire [9:0]   i_scroll_y,
    input  wire [1:0]   i_bat_size,
    input  wire         i_cfg_we,
    input  wire [1:0]   i_cfg_type,
    input  wire [15:0]  i_cfg_addr,
    input  wire [15:0]  i_cfg_wdata,
    output logic [3:0]  o_palette,
    output logic [3:0]  o_pixel,
    output logic        o_opaque
);
    localparam [1:0] CFG_BAT = 2'd0;
    localparam [1:0] CFG_PAT = 2'd1;

    logic [15:0] bat [0:4095];
    logic [15:0] pattern [0:32767];

    logic [6:0] map_w_tiles;
    logic [6:0] map_h_tiles;

    logic [9:0] world_x;
    logic [9:0] world_y;
    logic [6:0] tile_x;
    logic [6:0] tile_y;
    logic [11:0] bat_addr;
    logic [15:0] bat_entry;
    logic [10:0] pat_base;
    logic [2:0] sub_x;
    logic [2:0] sub_y;
    logic [5:0] row_base;
    logic [6:0] map_w_mask;
    logic [6:0] map_h_mask;
    logic [14:0] pat_addr;
    logic [15:0] row_word;

    integer i;
    initial begin
        for (i = 0; i < 4096; i = i + 1)
            bat[i] = 16'h0000;
        for (i = 0; i < 32768; i = i + 1)
            pattern[i] = 16'h0000;
    end

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            // No runtime state to reset yet.
        end
        else if (i_cfg_we) begin
            case (i_cfg_type)
                CFG_BAT: bat[i_cfg_addr[11:0]] <= i_cfg_wdata;
                CFG_PAT: pattern[i_cfg_addr[14:0]] <= i_cfg_wdata;
                default: begin
                end
            endcase
        end
    end

    always_comb begin
        case (i_bat_size)
            2'd0: begin
                map_w_tiles = 7'd32;
                map_h_tiles = 7'd32;
            end
            2'd1: begin
                map_w_tiles = 7'd64;
                map_h_tiles = 7'd32;
            end
            2'd2: begin
                map_w_tiles = 7'd32;
                map_h_tiles = 7'd64;
            end
            default: begin
                map_w_tiles = 7'd64;
                map_h_tiles = 7'd64;
            end
        endcase

        map_w_mask = map_w_tiles - 7'd1;
        map_h_mask = map_h_tiles - 7'd1;

        world_x = i_x + i_scroll_x;
        world_y = i_y + i_scroll_y;

        tile_x = world_x[9:3] & map_w_mask;
        tile_y = world_y[9:3] & map_h_mask;
        bat_addr = tile_y * map_w_tiles + tile_x;
        bat_entry = bat[bat_addr];

        // BAT entry format used in this gate model:
        // [10:0] tile index, [15:12] palette select.
        pat_base = bat_entry[10:0];
        sub_x = world_x[2:0];
        sub_y = world_y[2:0];
        row_base = sub_y * 6'd2;
        pat_addr = {pat_base, 4'b0000} + {9'd0, row_base} + (sub_x[2] ? 15'd1 : 15'd0);
        row_word = pattern[pat_addr];

        o_palette = bat_entry[15:12];
        o_pixel = sub_x[2] ? row_word[3:0] : row_word[11:8];

        if (!i_enable) begin
            o_palette = 4'h0;
            o_pixel = 4'h0;
            o_opaque = 1'b0;
        end
        else begin
            o_opaque = (o_pixel != 4'h0);
        end
    end
endmodule : tg16_bg_renderer
`default_nettype wire
