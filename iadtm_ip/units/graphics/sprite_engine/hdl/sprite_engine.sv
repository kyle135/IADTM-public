//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine.sv
//  Module:      sprite_engine
//  Description:
//      Top of the sprite engine: ports and wiring. doc/SPRITE_ENGINE_SPEC.md describes the
//      design, section 9 these ports and section 15 the steps it is built in.
//
//      Built so far are steps 1 to 7: sprites of any size, turn or slant, sharp or smooth,
//      opaque, see-through or added to what is behind them, cut off by a window or with every
//      second dot left out, with textures of every format or of one colour, which may repeat;
//      which of four groups of them touch; and behind them or in front of them, by priority, a
//      picture from another unit, if BG_IN is 1.
//
//      The list loader and the texture cache share the AXI port. Neither asks for a read while
//      the other has one on its way, so the data that comes needs no mark.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          MAX_SPRITES  = 256,  // Sprites a frame, a multiple of 8 up to 2,040
    parameter int          LINE_SPRITES = 128,  // Sprites a line, a multiple of 8 up to 2,040
    parameter int          LINE_WIDTH   = 640,  // Dots a line, a multiple of 8 up to 1,024
    parameter int          CACHE_KB     = 16,   // Texture cache in KB, a power of two up to 128
    parameter int          DOT_FIFO     = 64,   // Dots that wait for their texels, a power of two
    parameter bit          BG_IN        = 1'b0  // A background comes in; 0: BACKDROP is behind all
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock, for everything here
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // APB4 slave: registers                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_psel,              // Select
    input  wire            i_penable,           // Access phase
    input  wire            i_pwrite,            // Write
    input  wire  [11:0]    i_paddr,             // Byte address
    input  wire  [31:0]    i_pwdata,            // Write data
    input  wire  [3:0]     i_pstrb,             // Write byte strobes
    output logic           o_pready,            // Always ready
    output logic [31:0]    o_prdata,            // Read data
    output logic           o_pslverr,           // No register there
    output logic           o_irq,               // An enabled interrupt is pending
    //------------------------------------------//---------------------------------------
    // AXI read master: list and textures       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]    o_araddr,            // Aligned to the burst
    output logic [3:0]     o_arlen,             // Beats less one
    output logic [2:0]     o_arsize,            // 3: 8 bytes
    output logic [1:0]     o_arburst,           // 1: INCR
    output logic           o_arvalid,           // An address is there
    input  wire            i_arready,           // It is taken
    input  wire  [63:0]    i_rdata,             // Read data
    input  wire  [1:0]     i_rresp,             // Bit 1: an error
    input  wire            i_rlast,             // Not needed: beats are counted
    input  wire            i_rvalid,            // A beat is there
    output logic           o_rready,            // It is taken
    //------------------------------------------//---------------------------------------
    // Raster, in i_clk's domain                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_frame_go,          // Pulse: the picture has ended
    input  wire            i_line_go,           // Pulse: show i_line, draw the next, find the one after
    input  wire  signed [10:0] i_line,          // From -2
    //------------------------------------------//---------------------------------------
    // Incoming background, with BG_IN          // From the line's first dot after i_line_go on
    //------------------------------------------//---------------------------------------
    input  wire            i_bg_on,             // There is one; 0: BACKDROP. It changes with i_frame_go only
    input  wire            i_bg_valid,          // A dot is there
    output logic           o_bg_ready,          // It is taken; 0 while none can be
    input  wire  [23:0]    i_bg_rgb,            // {R, G, B}
    input  wire  [2:0]     i_bg_pri,            // Its priority
    //------------------------------------------//---------------------------------------
    // Picture                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_pix_valid,         // A dot is there
    input  wire            i_pix_ready,         // It is taken
    output logic [23:0]    o_pix_rgb,           // {R, G, B}
    output logic           o_pix_last           // The line's last dot
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int SW = $clog2(MAX_SPRITES);    // Bits of a place in the table
    localparam int LW = $clog2(LINE_SPRITES);   // Bits of a place in a line's list
    localparam int NW = 79;                     // Bits that a dot carries past the cache

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Wire / connectivity signals
    wire                w_enable;               // CTRL bit 0
    wire  [31:6]        w_list_adr;             // LIST_ADR
    wire  [31:0]        w_frame;                // FRAME
    wire  [10:0]        w_width;                // This frame's dots a line
    wire                w_double;               // It shows each line twice
    wire  [23:0]        w_backdrop;             // BACKDROP
    wire  [159:0]       w_windows;              // The clip windows
    wire                w_show_go;              // A line is to be shown
    wire                w_draw_go;              // A line is to be drawn
    wire  [9:0]         w_draw_line;            // Its number
    wire                w_find_go;              // A line's sprites are to be found
    wire  [9:0]         w_find_line;            // Its number
    wire                w_pal_wr;               // Palette write
    wire  [9:0]         w_pal_adr;
    wire  [29:0]        w_pal_dat;
    wire  [3:0]         w_pal_strb;
    wire                w_wave_wr;              // Line table write
    wire  [9:0]         w_wave_adr;
    wire  [10:0]        w_wave_dat;
    wire  [1:0]         w_wave_strb;
    wire                w_list_done;            // Loading has ended
    wire                w_list_err;
    wire                w_list_bus_err;
    wire                w_tab_wr;               // Table write
    wire  [SW+2:0]      w_tab_adr;
    wire  [63:0]        w_tab_dat;
    wire  [SW:0]        w_count;                // Sprites in the table
    wire                w_found;                // A search has ended
    wire  [LW:0]        w_kept;
    wire                w_over;
    wire                w_find_late;
    wire                w_rd_odd;               // The drawing's reads of list and table
    wire  [LW-1:0]      w_rd_place;
    wire  [2:0]         w_rd_beat;
    wire  [LW:0]        w_rd_kept;
    wire  [10:0]        w_rd_shift;
    wire  [63:0]        w_rd_dat;
    wire                w_hold;                 // No dots yet
    wire                w_clearing;             // Nor walked, for the cache is being cleared
    wire                w_walk_left;            // There are dots still to come
    wire                w_cache_left;
    wire                w_color_left;
    wire                w_ready;                // Dots from the walk move on
    wire                w_walk_valid;           // A dot, with its texels' places
    wire                w_walk_last;
    wire  [3:0]         w_walk_has;
    wire                w_walk_read;
    wire  [131:0]       w_walk_place;
    wire  [1:0]         w_walk_low;
    wire                w_walk_apart;
    wire  [7:0]         w_walk_fx;
    wire  [7:0]         w_walk_fy;
    wire  [2:0]         w_walk_format;
    wire                w_walk_key_off;
    wire  [5:0]         w_walk_bank;
    wire  [23:0]        w_walk_tint;
    wire  [2:0]         w_walk_mix;
    wire  [4:0]         w_walk_level;
    wire                w_walk_add;
    wire  [2:0]         w_walk_pri;
    wire  [2:0]         w_walk_coll;
    wire  [9:0]         w_walk_x;
    wire                w_tex_valid;            // The same dot, with the 32 bits each texel is in
    wire  [3:0]         w_tex_bad;
    wire  [127:0]       w_tex_dat;
    wire  [11:0]        w_tex_at;
    wire  [3:0]         w_tex_has;
    wire  [7:0]         w_tex_fx;
    wire  [7:0]         w_tex_fy;
    wire  [2:0]         w_tex_format;
    wire                w_tex_key_off;
    wire  [5:0]         w_tex_bank;
    wire  [23:0]        w_tex_tint;
    wire  [2:0]         w_tex_mix;
    wire  [4:0]         w_tex_level;
    wire                w_tex_add;
    wire  [2:0]         w_tex_pri;
    wire  [2:0]         w_tex_coll;
    wire  [9:0]         w_tex_x;
    wire                w_dot_valid;            // And with its colour and alpha
    wire                w_dot_draw;
    wire                w_dot_bad;
    wire  [4:0]         w_dot_level;
    wire  [2:0]         w_dot_pri;
    wire  [3:0]         w_dot_group;
    wire  [9:0]         w_dot_x;
    wire  [47:0]        w_dot_rgb;
    wire  [8:0]         w_dot_cover;
    wire                w_tex_bus_err;
    wire  [9:0]         w_pairs;                // Groups that meet in a dot
    wire                w_drawn;                // The drawing of a line has ended
    wire                w_draw_late;
    wire  [15:0]        w_clocks;
    wire                w_show_valid;           // A dot to be shown, as the sprites made it
    wire                w_show_ready;
    wire                w_show_last;
    wire  [23:0]        w_show_rgb;
    wire  [8:0]         w_show_cover;
    wire  [2:0]         w_show_pri;
    wire  [23:0]        w_show_back;
    wire                w_list_reading;         // Who has the AXI port
    wire  [31:0]        w_list_araddr;
    wire                w_list_arvalid;
    wire                w_list_rready;
    wire                w_tex_reading;
    wire  [31:5]        w_tex_araddr;
    wire                w_tex_arvalid;
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // The AXI port. When the loader wants it, reads for textures are first waited for
    assign o_arvalid   = w_tex_reading ? w_tex_arvalid : w_list_arvalid;
    assign o_araddr    = w_tex_reading ? {w_tex_araddr, 5'd0} : w_list_araddr;
    assign o_arlen     = w_tex_reading ? 4'd3 : 4'd7;   // A line of the cache, or a descriptor
    assign o_rready    = w_tex_reading || w_list_rready;
    assign o_arsize    = 3'd3;
    assign o_arburst   = 2'b01;

    assign w_unused    = &{1'b0, i_rlast, w_frame[31:19]};

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    sprite_engine_regs
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .MAX_SPRITES        ( MAX_SPRITES       ), // For CAP
        .LINE_SPRITES       ( LINE_SPRITES      ), // For CAP
        .LINE_WIDTH         ( LINE_WIDTH        ), // For CAP, and SCREEN's limit
        .CACHE_KB           ( CACHE_KB          )) // For CAP
    u_sprite_engine_regs                           //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Reset active-low
        .i_psel             ( i_psel            ), // [I][1]    APB
        .i_penable          ( i_penable         ), // [I][1]
        .i_pwrite           ( i_pwrite          ), // [I][1]
        .i_paddr            ( i_paddr           ), // [I][12]
        .i_pwdata           ( i_pwdata          ), // [I][32]
        .i_pstrb            ( i_pstrb           ), // [I][4]
        .o_pready           ( o_pready          ), // [O][1]
        .o_prdata           ( o_prdata          ), // [O][32]
        .o_pslverr          ( o_pslverr         ), // [O][1]
        .o_irq              ( o_irq             ), // [O][1]    Interrupt
        .i_frame_go         ( i_frame_go        ), // [I][1]    Raster
        .i_line_go          ( i_line_go         ), // [I][1]
        .i_line             ( i_line            ), // [I][11]
        .o_draw_go          ( w_draw_go         ), // [O][1]    Line to draw
        .o_draw_line        ( w_draw_line       ), // [O][10]
        .o_find_go          ( w_find_go         ), // [O][1]    Line to find
        .o_find_line        ( w_find_line       ), // [O][10]
        .o_show_go          ( w_show_go         ), // [O][1]    Line to show
        .o_enable           ( w_enable          ), // [O][1]    Settings
        .o_list_adr         ( w_list_adr        ), // [O][26]
        .o_frame            ( w_frame           ), // [O][32]
        .o_width            ( w_width           ), // [O][11]
        .o_double           ( w_double          ), // [O][1]
        .o_backdrop         ( w_backdrop        ), // [O][24]
        .o_windows          ( w_windows         ), // [O][160]
        .o_pal_wr           ( w_pal_wr          ), // [O][1]    Palette
        .o_pal_adr          ( w_pal_adr         ), // [O][10]
        .o_pal_dat          ( w_pal_dat         ), // [O][30]
        .o_pal_strb         ( w_pal_strb        ), // [O][4]
        .o_wave_wr          ( w_wave_wr         ), // [O][1]    Line table
        .o_wave_adr         ( w_wave_adr        ), // [O][10]
        .o_wave_dat         ( w_wave_dat        ), // [O][11]
        .o_wave_strb        ( w_wave_strb       ), // [O][2]
        .i_list_done        ( w_list_done       ), // [I][1]    What happened
        .i_list_err         ( w_list_err        ), // [I][1]
        .i_bus_err          ( w_list_bus_err || w_tex_bus_err ), // [I][1]
        .i_loaded           ( 16'(w_count)      ), // [I][16]
        .i_found            ( w_found           ), // [I][1]
        .i_kept             ( 16'(w_kept)       ), // [I][16]
        .i_over             ( w_over            ), // [I][1]
        .i_find_late        ( w_find_late       ), // [I][1]
        .i_drawn            ( w_drawn           ), // [I][1]
        .i_draw_late        ( w_draw_late       ), // [I][1]
        .i_clocks           ( w_clocks          ), // [I][16]
        .i_pairs            ( w_pairs           )); // [I][10]

    sprite_engine_list
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .MAX_SPRITES        ( MAX_SPRITES       )) // Sprites in the table
    u_sprite_engine_list                           //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Reset active-low
        .i_frame_go         ( i_frame_go        ), // [I][1]    Load a list
        .i_line_go          ( i_line_go         ), // [I][1]    Stop loading
        .i_enable           ( w_enable          ), // [I][1]
        .i_list_adr         ( w_list_adr        ), // [I][26]
        .i_frame            ( w_frame[18:0]     ), // [I][19]
        .o_done             ( w_list_done       ), // [O][1]    Loading has ended
        .o_list_err         ( w_list_err        ), // [O][1]
        .o_bus_err          ( w_list_bus_err    ), // [O][1]
        .o_tab_wr           ( w_tab_wr          ), // [O][1]    Table
        .o_tab_adr          ( w_tab_adr         ), // [O][SW+3]
        .o_tab_dat          ( w_tab_dat         ), // [O][64]
        .o_count            ( w_count           ), // [O][SW+1]
        .o_reading          ( w_list_reading    ), // [O][1]    AXI
        .o_araddr           ( w_list_araddr     ), // [O][32]
        .o_arvalid          ( w_list_arvalid    ), // [O][1]
        .i_arready          ( i_arready && !w_tex_reading ), // [I][1]
        .i_rdata            ( i_rdata           ), // [I][64]
        .i_rresp            ( i_rresp           ), // [I][2]
        .i_rvalid           ( i_rvalid          ), // [I][1]    Looked at only during its own read
        .o_rready           ( w_list_rready     )); // [O][1]

    sprite_engine_find
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .MAX_SPRITES        ( MAX_SPRITES       ), // Sprites in the table
        .LINE_SPRITES       ( LINE_SPRITES      )) // Sprites kept for a line
    u_sprite_engine_find                           //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Reset active-low
        .i_tab_wr           ( w_tab_wr          ), // [I][1]    Table
        .i_tab_adr          ( w_tab_adr         ), // [I][SW+3]
        .i_tab_dat          ( w_tab_dat         ), // [I][64]
        .i_count            ( w_count           ), // [I][SW+1]
        .i_wave_wr          ( w_wave_wr         ), // [I][1]    Line table
        .i_wave_adr         ( w_wave_adr        ), // [I][10]
        .i_wave_dat         ( w_wave_dat        ), // [I][11]
        .i_wave_strb        ( w_wave_strb       ), // [I][2]
        .i_frame_go         ( i_frame_go        ), // [I][1]    Search
        .i_go               ( w_find_go         ), // [I][1]
        .i_line             ( w_find_line       ), // [I][10]
        .i_width            ( w_width           ), // [I][11]
        .o_done             ( w_found           ), // [O][1]
        .o_kept             ( w_kept            ), // [O][LW+1]
        .o_over             ( w_over            ), // [O][1]
        .o_late             ( w_find_late       ), // [O][1]
        .i_rd_odd           ( w_rd_odd          ), // [I][1]    Reads for the drawing
        .i_rd_place         ( w_rd_place        ), // [I][LW]
        .i_rd_beat          ( w_rd_beat         ), // [I][3]
        .o_rd_kept          ( w_rd_kept         ), // [O][LW+1]
        .o_rd_shift         ( w_rd_shift        ), // [O][11]
        .o_rd_dat           ( w_rd_dat          )); // [O][64]

    sprite_engine_walk
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .LINE_SPRITES       ( LINE_SPRITES      )) // Sprites kept for a line
    u_sprite_engine_walk                           //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Reset active-low
        .i_stop             ( i_frame_go || i_line_go ), // [I][1] Control
        .i_go               ( w_draw_go         ), // [I][1]
        .i_line             ( w_draw_line       ), // [I][10]
        .i_width            ( w_width           ), // [I][11]
        .i_windows          ( w_windows         ), // [I][160]
        .i_hold             ( w_clearing        ), // [I][1]
        .i_ready            ( w_ready           ), // [I][1]
        .o_left             ( w_walk_left       ), // [O][1]
        .o_rd_odd           ( w_rd_odd          ), // [O][1]    The line's sprites
        .o_rd_place         ( w_rd_place        ), // [O][LW]
        .o_rd_beat          ( w_rd_beat         ), // [O][3]
        .i_rd_kept          ( w_rd_kept         ), // [I][LW+1]
        .i_rd_shift         ( w_rd_shift        ), // [I][11]
        .i_rd_dat           ( w_rd_dat          ), // [I][64]
        .o_dot_valid        ( w_walk_valid      ), // [O][1]    Dots
        .o_dot_last         ( w_walk_last       ), // [O][1]
        .o_dot_has          ( w_walk_has        ), // [O][4]
        .o_dot_read         ( w_walk_read       ), // [O][1]
        .o_dot_place        ( w_walk_place      ), // [O][132]
        .o_dot_low          ( w_walk_low        ), // [O][2]
        .o_dot_apart        ( w_walk_apart      ), // [O][1]
        .o_dot_fx           ( w_walk_fx         ), // [O][8]
        .o_dot_fy           ( w_walk_fy         ), // [O][8]
        .o_dot_format       ( w_walk_format     ), // [O][3]
        .o_dot_key_off      ( w_walk_key_off    ), // [O][1]
        .o_dot_bank         ( w_walk_bank       ), // [O][6]
        .o_dot_tint         ( w_walk_tint       ), // [O][24]
        .o_dot_mix          ( w_walk_mix        ), // [O][3]
        .o_dot_level        ( w_walk_level      ), // [O][5]
        .o_dot_add          ( w_walk_add        ), // [O][1]
        .o_dot_pri          ( w_walk_pri        ), // [O][3]
        .o_dot_coll         ( w_walk_coll       ), // [O][3]
        .o_dot_x            ( w_walk_x          )); // [O][10]

    sprite_engine_cache
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CACHE_KB           ( CACHE_KB          ), // Size
        .DOT_FIFO           ( DOT_FIFO          ), // Dots that wait
        .NW                 ( NW                )) // Bits that a dot carries through
    u_sprite_engine_cache                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Reset active-low
        .i_frame_go         ( i_frame_go        ), // [I][1]    Control
        .i_stop             ( i_frame_go || i_line_go ), // [I][1]
        .i_wait             ( w_hold            ), // [I][1]
        .o_hold             ( w_clearing        ), // [O][1]
        .o_left             ( w_cache_left      ), // [O][1]
        .o_ready            ( w_ready           ), // [O][1]    Dots in
        .i_dot_valid        ( w_walk_valid      ), // [I][1]
        .i_dot_last         ( w_walk_last       ), // [I][1]
        .i_dot_need         ( w_walk_has & {4{w_walk_read}} ), // [I][4]
        .i_dot_place        ( w_walk_place      ), // [I][132]
        .i_dot_low          ( w_walk_low        ), // [I][2]
        .i_dot_apart        ( w_walk_apart      ), // [I][1]
        .i_dot_with         ( {w_walk_has, w_walk_fx, w_walk_fy, w_walk_format, w_walk_key_off, w_walk_bank,
                               w_walk_tint, w_walk_mix, w_walk_level, w_walk_add, w_walk_pri, w_walk_coll, w_walk_x} ), // [I][NW]
        .o_dot_valid        ( w_tex_valid       ), // [O][1]    Dots out
        .o_dot_bad          ( w_tex_bad         ), // [O][4]
        .o_dot_dat          ( w_tex_dat         ), // [O][128]
        .o_dot_at           ( w_tex_at          ), // [O][12]
        .o_dot_with         ( {w_tex_has, w_tex_fx, w_tex_fy, w_tex_format, w_tex_key_off, w_tex_bank,
                               w_tex_tint, w_tex_mix, w_tex_level, w_tex_add, w_tex_pri, w_tex_coll, w_tex_x} ), // [O][NW]
        .i_turn             ( !w_list_reading   ), // [I][1]    AXI
        .o_reading          ( w_tex_reading     ), // [O][1]
        .o_araddr           ( w_tex_araddr      ), // [O][27]
        .o_arvalid          ( w_tex_arvalid     ), // [O][1]
        .i_arready          ( i_arready && w_tex_reading ), // [I][1]
        .i_rdata            ( i_rdata           ), // [I][64]
        .i_rerror           ( i_rresp[1]        ), // [I][1]
        .i_rvalid           ( i_rvalid && w_tex_reading )); // [I][1]

    sprite_engine_color
    u_sprite_engine_color                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Reset active-low
        .i_pal_wr           ( w_pal_wr          ), // [I][1]    Palette
        .i_pal_adr          ( w_pal_adr         ), // [I][10]
        .i_pal_dat          ( w_pal_dat         ), // [I][30]
        .i_pal_strb         ( w_pal_strb        ), // [I][4]
        .i_stop             ( i_frame_go || i_line_go ), // [I][1] Dots in
        .o_left             ( w_color_left      ), // [O][1]
        .i_dot_valid        ( w_tex_valid       ), // [I][1]
        .i_dot_has          ( w_tex_has         ), // [I][4]
        .i_dot_bad          ( w_tex_bad         ), // [I][4]
        .i_dot_dat          ( w_tex_dat         ), // [I][128]
        .i_dot_at           ( w_tex_at          ), // [I][12]
        .i_dot_fx           ( w_tex_fx          ), // [I][8]
        .i_dot_fy           ( w_tex_fy          ), // [I][8]
        .i_dot_format       ( w_tex_format      ), // [I][3]
        .i_dot_key_off      ( w_tex_key_off     ), // [I][1]
        .i_dot_bank         ( w_tex_bank        ), // [I][6]
        .i_dot_tint         ( w_tex_tint        ), // [I][24]
        .i_dot_mix          ( w_tex_mix         ), // [I][3]
        .i_dot_level        ( w_tex_level       ), // [I][5]
        .i_dot_add          ( w_tex_add         ), // [I][1]
        .i_dot_pri          ( w_tex_pri         ), // [I][3]
        .i_dot_coll         ( w_tex_coll        ), // [I][3]
        .i_dot_x            ( w_tex_x           ), // [I][10]
        .o_dot_valid        ( w_dot_valid       ), // [O][1]    Dots out
        .o_dot_draw         ( w_dot_draw        ), // [O][1]
        .o_dot_bad          ( w_dot_bad         ), // [O][1]
        .o_dot_pri          ( w_dot_pri         ), // [O][3]
        .o_dot_group        ( w_dot_group       ), // [O][4]
        .o_dot_x            ( w_dot_x           ), // [O][10]
        .o_dot_level        ( w_dot_level       ), // [O][5]
        .o_dot_rgb          ( w_dot_rgb         ), // [O][48]
        .o_dot_cover        ( w_dot_cover       )); // [O][9]

    sprite_engine_line
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .LINE_WIDTH         ( LINE_WIDTH        )) // Dots a line, at most
    u_sprite_engine_line                           //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Reset active-low
        .i_frame_go         ( i_frame_go        ), // [I][1]    Raster and settings
        .i_line_go          ( i_line_go         ), // [I][1]
        .i_draw_go          ( w_draw_go         ), // [I][1]
        .i_show_go          ( w_show_go         ), // [I][1]
        .i_width            ( w_width           ), // [I][11]
        .i_double           ( w_double          ), // [I][1]
        .i_backdrop         ( w_backdrop        ), // [I][24]
        .o_hold             ( w_hold            ), // [O][1]    Dots to draw
        .i_left             ( w_walk_left || w_cache_left || w_color_left ), // [I][1]
        .i_dot_valid        ( w_dot_valid       ), // [I][1]
        .i_dot_draw         ( w_dot_draw        ), // [I][1]
        .i_dot_bad          ( w_dot_bad         ), // [I][1]
        .i_dot_pri          ( w_dot_pri         ), // [I][3]
        .i_dot_group        ( w_dot_group       ), // [I][4]
        .i_dot_x            ( w_dot_x           ), // [I][10]
        .i_dot_level        ( w_dot_level       ), // [I][5]
        .i_dot_rgb          ( w_dot_rgb         ), // [I][48]
        .i_dot_cover        ( w_dot_cover       ), // [I][9]
        .o_drawn            ( w_drawn           ), // [O][1]    What happened
        .o_late             ( w_draw_late       ), // [O][1]
        .o_clocks           ( w_clocks          ), // [O][16]
        .o_bus_err          ( w_tex_bus_err     ), // [O][1]
        .o_pairs            ( w_pairs           ), // [O][10]
        .o_show_valid       ( w_show_valid      ), // [O][1]    Dots to show
        .i_show_ready       ( w_show_ready      ), // [I][1]
        .o_show_last        ( w_show_last       ), // [O][1]
        .o_show_rgb         ( w_show_rgb        ), // [O][24]
        .o_show_cover       ( w_show_cover      ), // [O][9]
        .o_show_pri         ( w_show_pri        ), // [O][3]
        .o_show_back        ( w_show_back       )); // [O][24]

    sprite_engine_mix
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .BG_IN              ( BG_IN             )) // A background comes in
    u_sprite_engine_mix                            //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Reset active-low
        .i_stop             ( i_frame_go || i_line_go ), // [I][1]
        .i_dot_valid        ( w_show_valid      ), // [I][1]    Dots of the line buffer
        .o_dot_ready        ( w_show_ready      ), // [O][1]
        .i_dot_last         ( w_show_last       ), // [I][1]
        .i_dot_rgb          ( w_show_rgb        ), // [I][24]
        .i_dot_cover        ( w_show_cover      ), // [I][9]
        .i_dot_pri          ( w_show_pri        ), // [I][3]
        .i_backdrop         ( w_show_back       ), // [I][24]
        .i_bg_on            ( i_bg_on           ), // [I][1]    Background
        .i_bg_valid         ( i_bg_valid        ), // [I][1]
        .o_bg_ready         ( o_bg_ready        ), // [O][1]
        .i_bg_rgb           ( i_bg_rgb          ), // [I][24]
        .i_bg_pri           ( i_bg_pri          ), // [I][3]
        .o_pix_valid        ( o_pix_valid       ), // [O][1]    Picture
        .i_pix_ready        ( i_pix_ready       ), // [I][1]
        .o_pix_rgb          ( o_pix_rgb         ), // [O][24]
        .o_pix_last         ( o_pix_last        )); // [O][1]

endmodule : sprite_engine
`default_nettype wire
