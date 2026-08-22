//---------------------------------------------------------------------------------------
// File Name: tg16_bg_renderer.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Background Renderer
// 
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_bg_renderer
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         i_clk,              // Clock
    input  wire         i_rst_n,             // Asynchronous Reset (Active Low)
    //--------------------------------------//-------------------------------------------
    // Background Renderer Signals          // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         i_enable,           // Background Renderer Enable
    input  wire [9:0]   i_x,                // Horizontal Pixel Position
    input  wire [9:0]   i_y,                // Vertical Pixel Position
    input  wire [9:0]   i_scroll_x,         // Horizontal Scroll Offset
    input  wire [9:0]   i_scroll_y,         // Vertical Scroll Offset
    input  wire [1:0]   i_bat_size,         // Background Tilemap Size (0=32x32, 1=64x32, 2=32x64, 3=64x64)
    input  wire         i_cfg_we,           // Configuration Write Enable
    input  wire [1:0]   i_cfg_type,         // Configuration Type (0=BAT, 1=Pattern)
    input  wire [15:0]  i_cfg_addr,         // Configuration Address
    input  wire [15:0]  i_cfg_wdata,        // Configuration Write Data
    output logic [3:0]  o_palette,          // Palette Index
    output logic [3:0]  o_pixel,            // Pixel Index
    output logic        o_opaque
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam [1:0] CFG_BAT = 2'd0;        // Configuration Type: Background Attribute Table (BAT)
    localparam [1:0] CFG_PAT = 2'd1;        // Configuration Type: Pattern Table (PAT)

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    // Background Logic                     //---------------------------------------
    logic [15:0] bat [0:4095];              // Background Attribute Table (BAT)
    logic [15:0] pattern [0:32767];         // Background Pattern Table (PAT)
    logic [11:0] bat_addr;                  // Background Attribute Table Address
    logic [15:0] bat_entry;                 // Background Attribute Table Entry
    logic [10:0] pat_base;                  // Background Pattern Base Address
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
    logic [14:0] pat_addr;                  // Background Pattern Address
    logic [15:0] row_word;                  // Background Pattern Row Word

    integer i;
    initial begin
        for (i = 0; i < 4096; i = i + 1)
            bat[i] = 16'h0000;
        for (i = 0; i < 32768; i = i + 1)
            pattern[i] = 16'h0000;
    end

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

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    // Configuration Write Logic
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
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

endmodule : tg16_bg_renderer
`default_nettype wire
