//---------------------------------------------------------------------------------------
// File Name: tg16_bg_renderer.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Background Renderer
//
// This module owns no storage. It is a pure combinational decoder: given a
// pixel position, it first generates the BAT (tilemap) address to fetch from
// the shared VDC VRAM; once the caller supplies the fetched BAT entry back on
// i_bat_entry, it generates the pattern-table address to fetch next; once the
// caller supplies that fetched word on i_pattern_word, the final palette/
// pixel/opaque outputs are valid. This two-step address/data handshake lets a
// central raster sequencer time-multiplex BAT and pattern fetches for both
// the background and sprite renderers onto one shared VRAM read port, and
// keeps this module itself free of any memory-technology assumptions.
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_bg_renderer
(   //--------------------------------------//-------------------------------------------
    // Background Renderer Signals          // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         i_enable,           // Background Renderer Enable
    input  wire [9:0]   i_x,                // Horizontal Pixel Position
    input  wire [9:0]   i_y,                // Vertical Pixel Position
    input  wire [9:0]   i_scroll_x,         // Horizontal Scroll Offset
    input  wire [9:0]   i_scroll_y,         // Vertical Scroll Offset
    input  wire [1:0]   i_bat_size,         // Background Tilemap Size (0=32x32, 1=64x32, 2=32x64, 3=64x64)
    //--------------------------------------//-------------------------------------------
    // BAT Fetch (Stage 1)                  // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic [11:0] o_bat_addr,         // BAT Address to Fetch (Offset within BAT Region)
    input  wire [15:0]  i_bat_entry,        // BAT Entry Fetched at o_bat_addr
    //--------------------------------------//-------------------------------------------
    // Pattern Fetch (Stage 2)               // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic [14:0] o_pat_addr,         // Pattern Address to Fetch (Offset within Pattern Region)
    input  wire [15:0]  i_pattern_word,     // Pattern Word Fetched at o_pat_addr
    //--------------------------------------//-------------------------------------------
    // Decoded Pixel                        // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic [3:0]  o_palette,          // Palette Index
    output logic [3:0]  o_pixel,            // Pixel Index
    output logic        o_opaque            // Opaque Pixel Indicator
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic [10:0] pat_base;                  // Background Pattern Base Address (from BAT entry)
    // Map Logic                            //---------------------------------------
    logic [6:0] map_w_tiles;                // Background Tilemap Width in Tiles
    logic [6:0] map_h_tiles;                // Background Tilemap Height in Tiles
    // Tile Logic                           //---------------------------------------
    logic [9:0] world_x;                    // World X Coordinate
    logic [9:0] world_y;                    // World Y Coordinate
    logic [6:0] tile_x;                     // Tile X Coordinate
    logic [6:0] tile_y;                     // Tile Y Coordinate
    logic [2:0] sub_x;                      // Sub-Tile X Coordinate
    logic [2:0] sub_y;                      // Sub-Tile Y Coordinate
    logic [5:0] row_base;                   // Row Base Address within the Pattern Table
    logic [6:0] map_w_mask;                 // Background Tilemap Width Mask
    logic [6:0] map_h_mask;                 // Background Tilemap Height Mask

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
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
        o_bat_addr = tile_y * map_w_tiles + tile_x;

        // BAT entry format used in this gate model:
        // [10:0] tile index, [15:12] palette select.
        pat_base = i_bat_entry[10:0];
        sub_x = world_x[2:0];
        sub_y = world_y[2:0];
        row_base = sub_y * 6'd2;
        o_pat_addr = {pat_base, 4'b0000} + {9'd0, row_base} + (sub_x[2] ? 15'd1 : 15'd0);

        o_palette = i_bat_entry[15:12];
        o_pixel = sub_x[2] ? i_pattern_word[3:0] : i_pattern_word[11:8];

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
