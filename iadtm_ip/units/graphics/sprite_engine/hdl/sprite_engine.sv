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
//      Built so far is step 3: the registers, the list loader, the search for each line's
//      sprites, and the line buffers with opaque SOLID sprites, boxes of one colour. NOTHING
//      WITH A TEXTURE IS DRAWN YET, and no background is taken; sprite_engine_walk says what
//      else is still left out.
//
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          MAX_SPRITES  = 256,  // Sprites a frame, a multiple of 8 up to 2,040
    parameter int          LINE_SPRITES = 128,  // Sprites a line, a multiple of 8 up to 2,040
    parameter int          LINE_WIDTH   = 640,  // Dots a line, a multiple of 8 up to 1,024
    parameter int          CACHE_KB     = 16    // Texture cache in KB; only in CAP so far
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
    // Incoming background                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_bg_valid,          // A dot is there
    output logic           o_bg_ready,          // It is taken; 0 until step 7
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
    wire                w_show_go;              // A line is to be shown
    wire                w_draw_go;              // A line is to be drawn
    wire  [9:0]         w_draw_line;            // Its number
    wire                w_find_go;              // A line's sprites are to be found
    wire  [9:0]         w_find_line;            // Its number
    wire                w_pal_wr;               // Palette write
    wire  [9:0]         w_pal_adr;
    wire  [29:0]        w_pal_dat;
    wire  [3:0]         w_pal_strb;
    wire                w_list_done;            // Loading has ended
    wire                w_list_err;
    wire                w_bus_err;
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
    wire  [63:0]        w_rd_dat;
    wire                w_hold;                 // No dots yet
    wire                w_left;                 // There are dots still to come
    wire                w_dot_valid;            // A dot of a sprite
    wire                w_dot_draw;
    wire  [9:0]         w_dot_x;
    wire  [23:0]        w_dot_rgb;
    wire                w_drawn;                // The drawing of a line has ended
    wire                w_draw_late;
    wire  [15:0]        w_clocks;
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_arlen     = 4'd7;                  // Eight beats: a descriptor
    assign o_arsize    = 3'd3;
    assign o_arburst   = 2'b01;

    // For the build steps to come
    assign o_bg_ready  = 1'b0;
    assign w_unused    = &{1'b0, i_rlast, i_bg_valid, i_bg_rgb, i_bg_pri,
                           w_pal_wr, w_pal_adr, w_pal_dat, w_pal_strb, w_frame[31:19]};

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
        .o_pal_wr           ( w_pal_wr          ), // [O][1]    Palette
        .o_pal_adr          ( w_pal_adr         ), // [O][10]
        .o_pal_dat          ( w_pal_dat         ), // [O][30]
        .o_pal_strb         ( w_pal_strb        ), // [O][4]
        .i_list_done        ( w_list_done       ), // [I][1]    What happened
        .i_list_err         ( w_list_err        ), // [I][1]
        .i_bus_err          ( w_bus_err         ), // [I][1]
        .i_loaded           ( 16'(w_count)      ), // [I][16]
        .i_found            ( w_found           ), // [I][1]
        .i_kept             ( 16'(w_kept)       ), // [I][16]
        .i_over             ( w_over            ), // [I][1]
        .i_find_late        ( w_find_late       ), // [I][1]
        .i_drawn            ( w_drawn           ), // [I][1]
        .i_draw_late        ( w_draw_late       ), // [I][1]
        .i_clocks           ( w_clocks          )); // [I][16]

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
        .o_bus_err          ( w_bus_err         ), // [O][1]
        .o_tab_wr           ( w_tab_wr          ), // [O][1]    Table
        .o_tab_adr          ( w_tab_adr         ), // [O][SW+3]
        .o_tab_dat          ( w_tab_dat         ), // [O][64]
        .o_count            ( w_count           ), // [O][SW+1]
        .o_araddr           ( o_araddr          ), // [O][32]   AXI
        .o_arvalid          ( o_arvalid         ), // [O][1]
        .i_arready          ( i_arready         ), // [I][1]
        .i_rdata            ( i_rdata           ), // [I][64]
        .i_rresp            ( i_rresp           ), // [I][2]
        .i_rvalid           ( i_rvalid          ), // [I][1]
        .o_rready           ( o_rready          )); // [O][1]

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
        .i_hold             ( w_hold            ), // [I][1]
        .o_left             ( w_left            ), // [O][1]
        .o_rd_odd           ( w_rd_odd          ), // [O][1]    The line's sprites
        .o_rd_place         ( w_rd_place        ), // [O][LW]
        .o_rd_beat          ( w_rd_beat         ), // [O][3]
        .i_rd_kept          ( w_rd_kept         ), // [I][LW+1]
        .i_rd_dat           ( w_rd_dat          ), // [I][64]
        .o_dot_valid        ( w_dot_valid       ), // [O][1]    Dots
        .o_dot_draw         ( w_dot_draw        ), // [O][1]
        .o_dot_x            ( w_dot_x           ), // [O][10]
        .o_dot_rgb          ( w_dot_rgb         )); // [O][24]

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
        .i_left             ( w_left            ), // [I][1]
        .i_dot_valid        ( w_dot_valid       ), // [I][1]
        .i_dot_draw         ( w_dot_draw        ), // [I][1]
        .i_dot_x            ( w_dot_x           ), // [I][10]
        .i_dot_rgb          ( w_dot_rgb         ), // [I][24]
        .o_drawn            ( w_drawn           ), // [O][1]    What happened
        .o_late             ( w_draw_late       ), // [O][1]
        .o_clocks           ( w_clocks          ), // [O][16]
        .o_pix_valid        ( o_pix_valid       ), // [O][1]    Picture
        .i_pix_ready        ( i_pix_ready       ), // [I][1]
        .o_pix_rgb          ( o_pix_rgb         ), // [O][24]
        .o_pix_last         ( o_pix_last        )); // [O][1]

endmodule : sprite_engine
`default_nettype wire
