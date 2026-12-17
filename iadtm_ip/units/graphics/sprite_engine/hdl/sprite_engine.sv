// Author: Kyle D. Gilsdorf



module sprite_engine
#(  //-----------------------------------------//----------------------------------------
    // Parameter(s)                            // Description(s)
    //-----------------------------------------//----------------------------------------
    parameter int SPRITE_COUNT = 16           // Number of sprites
)  (//-----------------------------------------//----------------------------------------
    // Clocks and resets                       // Description(s)
    //-----------------------------------------//----------------------------------------
    input  wire             i_clk,             // Core clock
    input  wire             i_rst,             // Synchronous reset (active-high)
    //-----------------------------------------//----------------------------------------
    // Control                                 // Description(s)
    //-----------------------------------------//----------------------------------------
    input  wire             i_enable,          // Enable sprite engine
    input  wire [3:0]       i_sprite_id,       // Sprite ID (0 to SPRITE_COUNT-1)
    input  wire [7:0]       i_x_pos,           // Sprite X position
    input  wire [7:0]       i_y_pos,           // Sprite Y position
    input  wire [2:0]       i_size,            // Sprite size (0=8x8, 1=16x16, etc.)
    input  wire [7:0]       i_color_index,     // Sprite color index (palette lookup)
    //-----------------------------------------//----------------------------------------
    // Output                                  // Description(s)
    //-----------------------------------------//----------------------------------------
    output reg              o_pixel_on          // Output pixel on/off for current scanline
);


endmodule : sprite_engine