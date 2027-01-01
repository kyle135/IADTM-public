//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine.sv
//  Module:      triangle_engine
//  Description:
//      Draws triangles in space, line by line and without a frame buffer, as the picture behind the sprites
//      of sprite_engine (specification: doc/TRIANGLE_ENGINE_SPEC.md). A program writes corners and
//      triangles into one of two sets while the other is shown.
//
//        registers --> setup --> find --> edges --> walk --> texture --> line --> picture
//
//      setup works each triangle out once, find goes through the set for each line, edges and walk give the
//      dots, texture their texels, which it reads through the AXI port, and line keeps the nearest.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // APB4 slave: registers, corners, triangles// Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_psel,              // Select
    input  wire            i_penable,           // Access phase
    input  wire            i_pwrite,            // Write
    input  wire  [15:0]    i_paddr,             // Byte address
    input  wire  [31:0]    i_pwdata,            // Write data
    input  wire  [3:0]     i_pstrb,             // Write byte strobes; only corners look at them
    output logic           o_pready,            // 0 while a triangle has to wait
    output logic [31:0]    o_prdata,            // Read data
    output logic           o_pslverr,           // No register there
    output logic           o_irq,               // An enabled interrupt is pending
    //------------------------------------------//---------------------------------------
    // AXI read master, for textures            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]    o_araddr,            // Aligned to 64 bytes. One ID, up to 8 on their way
    output logic [3:0]     o_arlen,             // Always 7: 8 beats
    output logic [2:0]     o_arsize,            // Always 3: 8 bytes
    output logic [1:0]     o_arburst,           // Always INCR
    output logic           o_arvalid,
    input  wire            i_arready,
    input  wire  [63:0]    i_rdata,
    input  wire  [1:0]     i_rresp,
    input  wire            i_rlast,
    input  wire            i_rvalid,
    output logic           o_rready,            // Always 1
    //------------------------------------------//---------------------------------------
    // Raster, in i_clk's domain                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_frame_go,          // Pulse: the picture has ended
    input  wire            i_line_go,           // Pulse: show i_line, draw the next
    input  wire  signed [10:0] i_line,          // From -2
    //------------------------------------------//---------------------------------------
    // Picture, to sprite_engine's background   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_bg_on,             // The engine is on in this picture, so there is one
    output logic           o_bg_valid,          // A dot is there
    input  wire            i_bg_ready,          // It is taken
    output logic [23:0]    o_bg_rgb,            // {R, G, B}
    output logic [2:0]     o_bg_pri             // Its priority
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Combinational signals
    logic               c_stop;                 // What is being drawn is over
    logic [10:0]        c_count;                // Triangles in the set shown

    // Registered signals (flip-flop outputs)
    logic [10:0]        r_count;                // The same, if the engine is on or not

    // Wire / connectivity signals
    wire                w_new;                  // The engine's next line: the buffers change places
    wire                w_draw_go;              // With o_new: there is a line to draw
    wire  [8:0]         w_draw_line;            // Its number
    wire                w_show_go;              // A line is to be shown, from its first dot
    wire                w_double;               // Each dot twice, each line twice
    wire  [9:0]         w_last;                 // The last dot of a line
    wire                w_corner_wr;            // The program writes a corner
    wire                w_space_wr;             // or one in space
    wire                w_matrix_wr;            // or a matrix
    wire  [12:0]        w_corner_adr;           // {corner, word}
    wire  [31:0]        w_corner_dat;           // Data
    wire  [3:0]         w_corner_strb;          // Byte strobes
    wire                w_ask_valid;            // A triangle or corners to be turned wait
    wire                w_ask_ready;            // They are taken
    wire                w_ask_run;              // They are corners
    wire  [31:0]        w_ask_a;                // TRI_A
    wire  [31:0]        w_ask_b;                // TRI_B or RUN
    wire                w_run_valid;            // Corners to be turned
    wire                w_run_ready;            // are taken
    wire  [31:0]        w_run;                  // RUN
    wire                w_run_busy;             // Some aren't done
    wire                w_geo_busy;             // or a triangle isn't looked at
    wire                w_queued;               // Triangles wait for setup
    wire                w_geo_flags_wr;         // A corner has been turned: its six bits
    wire  [5:0]         w_geo_flags;            // {CUT, below, above, right, left, too near}
    wire                w_geo_wr;               // and its place
    wire  [12:0]        w_geo_adr;              // {corner, word}
    wire  [31:0]        w_geo_dat;              // Data
    wire  [31:0]        w_focal;                // FOCAL
    wire  [31:0]        w_middle;               // MIDDLE
    wire  [15:0]        w_nearest;              // NEAREST
    wire                w_double_set;           // CTRL bit 1 as it was written last
    wire                w_cut_take;             // CUT_B has been read
    wire  [6:0]         w_cuts;                 // Triangles on the list
    wire  [31:0]        w_cut_a;                // The first one
    wire  [31:0]        w_cut_b;
    wire                w_cut_over;             // Pulse: the list was full
    wire  [10:0]        w_outside;              // Triangles that can't be seen
    wire  [10:0]        w_cut;                  // Triangles that had to be cut
    wire                w_tri_valid;            // A triangle waits
    wire  [31:0]        w_tri_a;                // TRI_A
    wire  [31:0]        w_tri_b;                // TRI_B
    wire                w_swap;                 // With i_frame_go: the other set is shown now
    wire                w_front;                // The set that is shown
    wire                w_enable;               // CTRL bit 0 in this picture
    wire                w_back_wr;              // Write
    wire  [8:0]         w_back_adr;             // Line
    wire  [23:0]        w_back_dat;             // {R, G, B}
    wire                w_tri_ready;            // It is taken
    wire                w_setup_busy;           // One is being worked out
    wire                w_over;                 // Pulse: it was one too many
    wire  [10:0]        w_kept;                 // So many are kept
    wire  [9:0]         w_setup_num;            // Its place in the set
    wire                w_edge_wr;              // Pulse: the next five are there
    wire  [95:0]        w_edge;                 // Corners {ry, rx, qy, qx, py, px}
    wire  [15:0]        w_flags;                // {THROUGH, CLEAR, TEX, PRI, HOLES, ADD, TEXTURE}
    wire  [8:0]         w_y0;                   // First line
    wire  [8:0]         w_y1;                   // Last line
    wire                w_plane_wr;             // Pulse: the next four are there
    wire  [2:0]         w_plane;                // 0 depth, 1 red, 2 green, 3 blue, 4 U x W, 5 V x W
    wire  [36:0]        w_at;                   // At the middle of dot (0, 0)
    wire  [36:0]        w_dx;                   // More to the right
    wire  [36:0]        w_dy;                   // More below
    wire                w_find_busy;            // There are more to look at
    wire                w_find_valid;           // One is there
    wire  [9:0]         w_find_num;             // Its number
    wire                w_find_ready;           // It is taken
    wire                w_edges_busy;           // There are more to come
    wire                w_span_valid;           // One with dots is there
    wire  [9:0]         w_span_num;             // Its number
    wire  [9:0]         w_span_left;            // Its first dot
    wire  [9:0]         w_span_right;           // Its last dot
    wire                w_span_ready;           // It is taken
    wire                w_walk_busy;            // There are more to come
    wire                w_dot_valid;            // A dot
    wire  [9:0]         w_dot_x;                // Its column
    wire  [19:0]        w_dot_w;                // Its depth, larger is nearer
    wire  [23:0]        w_dot_rgb;              // {R, G, B}
    wire                w_dot_add;              // It is light
    wire  [2:0]         w_dot_clear;            // Eighths of what is behind it that are seen
    wire  [2:0]         w_dot_pri;              // PRI
    wire                w_dot_texture;          // It has a texture
    wire                w_dot_holes;            // whose texel 0 isn't drawn
    wire                w_dot_through;          // Fog doesn't cover it
    wire  [5:0]         w_dot_tex;              // Which
    wire  [31:0]        w_dot_uw;               // U x W without its 4 lowest bits
    wire  [31:0]        w_dot_vw;               // V x W, the same
    wire  [7:0]         w_look;                 // Four dots that will come
    wire  [79:0]        w_there;                // The depths there, a clock later
    wire  [19:0]        w_first;                // The depth at w_dot_x, a clock later
    wire  [2:0]         w_passed;               // So many dots were passed over
    wire                w_table_wr;             // Write a texture
    wire  [5:0]         w_table_num;            // Which
    wire  [31:0]        w_table_dat;            // TEX_DAT
    wire                w_color_wr;             // Write a colour of the palette
    wire  [7:0]         w_color_adr;            // Which
    wire  [23:0]        w_color_dat;            // {R, G, B}
    wire                w_fetch;                // Pulse: a row is fetched
    wire                w_bus_error;            // Pulse: with an error
    wire                w_tex_ready;            // The walk may go on
    wire                w_tex_busy;             // There are dots still to come
    wire                w_tex_valid;            // The dots again, in their texels' colours
    wire  [9:0]         w_tex_x;
    wire  [19:0]        w_tex_w;
    wire  [23:0]        w_tex_rgb;
    wire                w_tex_add;
    wire  [2:0]         w_tex_clear;
    wire  [2:0]         w_tex_pri;
    wire  [19:0]        w_early_w;              // The depth of a dot that comes so five clocks later
    wire                w_early_through;
    wire  [31:0]        w_fog_color;            // The fog of the set that is shown
    wire  [15:0]        w_fog_from;
    wire  [15:0]        w_fog_step;
    wire                w_fog_busy;             // There are dots still to come
    wire                w_fog_valid;            // The dots again, with the fog in front of them
    wire  [9:0]         w_fog_x;
    wire  [19:0]        w_fog_w;
    wire  [23:0]        w_fog_rgb;
    wire                w_fog_add;
    wire  [2:0]         w_fog_clear;
    wire  [2:0]         w_fog_pri;
    wire                w_hold;                 // The line's flags are being cleared
    wire                w_drawn;                // Pulse: the line has been drawn, or is late
    wire                w_late;                 // With o_drawn: it is late
    wire  [15:0]        w_clocks;               // With o_drawn: clocks it took
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused = &{1'b0, i_rlast};
    assign o_arlen   = 4'd7;
    assign o_arsize  = 3'b011;
    assign o_arburst = 2'b01;
    assign o_rready  = 1'b1;
    assign o_bg_on  = w_enable;
    assign c_stop   = w_new || i_frame_go;
    assign c_count  = w_enable ? r_count : 11'd0;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : COUNT
        if (!i_rst_n)    r_count <= '0;
        else if (w_swap) r_count <= w_kept;
    end : COUNT

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    triangle_engine_regs
    u_regs                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1] Clock
        .i_rst_n            ( i_rst_n           ), // [I][1] Active-low synchronous reset
        .i_psel             ( i_psel            ), // [I][1] Select
        .i_penable          ( i_penable         ), // [I][1] Access phase
        .i_pwrite           ( i_pwrite          ), // [I][1] Write
        .i_paddr            ( i_paddr           ), // [I][16] Byte address
        .i_pwdata           ( i_pwdata          ), // [I][32] Write data
        .i_pstrb            ( i_pstrb           ), // [I][4] Write byte strobes; only corners look at them
        .o_pready           ( o_pready          ), // [O][1] 0 while TRI_B waits
        .o_prdata           ( o_prdata          ), // [O][32] Read data
        .o_pslverr          ( o_pslverr         ), // [O][1] No register there
        .o_irq              ( o_irq             ), // [O][1] An enabled interrupt is pending
        .i_frame_go         ( i_frame_go        ), // [I][1] The picture has ended
        .i_line_go          ( i_line_go         ), // [I][1] Show i_line, draw the next
        .i_line             ( i_line            ), // [I][11] From -2
        .o_new              ( w_new             ), // [O][1] The engine's next line: the buffers change places
        .o_draw_go          ( w_draw_go         ), // [O][1] With o_new: there is a line to draw
        .o_draw_line        ( w_draw_line       ), // [O][9] Its number
        .o_show_go          ( w_show_go         ), // [O][1] A line is to be shown, from its first dot
        .o_double           ( w_double          ), // [O][1] Each dot twice, each line twice
        .o_last             ( w_last            ), // [O][10] The last dot of a line
        .o_corner_wr        ( w_corner_wr       ), // [O][1] Write
        .o_space_wr         ( w_space_wr        ), // [O][1] or one in space
        .o_matrix_wr        ( w_matrix_wr       ), // [O][1] or a matrix
        .o_corner_adr       ( w_corner_adr      ), // [O][13] {corner, word}
        .o_corner_dat       ( w_corner_dat      ), // [O][32] Data
        .o_corner_strb      ( w_corner_strb     ), // [O][4] Byte strobes
        .o_tri_valid        ( w_ask_valid       ), // [O][1] A triangle waits, or corners to be turned
        .o_tri_run          ( w_ask_run         ), // [O][1] It is the latter
        .i_tri_ready        ( w_ask_ready       ), // [I][1] It is taken
        .o_tri_a            ( w_ask_a           ), // [O][32] TRI_A
        .o_tri_b            ( w_ask_b           ), // [O][32] TRI_B, or RUN
        .i_geo_busy         ( w_geo_busy        ), // [I][1] Corners or a triangle are in the geometry unit
        .i_queued           ( w_queued          ), // [I][1] Triangles wait for setup
        .i_setup_busy       ( w_setup_busy      ), // [I][1] One is being worked out
        .i_kept             ( w_kept            ), // [I][11] So many of this set are kept
        .i_over             ( w_over            ), // [I][1] Pulse: one too many
        .o_focal            ( w_focal           ), // [O][32] FOCAL
        .o_middle           ( w_middle          ), // [O][32] MIDDLE
        .o_nearest          ( w_nearest         ), // [O][16] NEAREST
        .o_double_set       ( w_double_set      ), // [O][1] CTRL bit 1 as it was written last
        .o_cut_take         ( w_cut_take        ), // [O][1] Pulse: CUT_B has been read
        .i_cuts             ( w_cuts            ), // [I][7] Triangles on the list
        .i_cut_a            ( w_cut_a           ), // [I][32] The first one's TRI_A
        .i_cut_b            ( w_cut_b           ), // [I][32] and TRI_B
        .i_cut_over         ( w_cut_over        ), // [I][1] Pulse: the list was full
        .i_outside          ( w_outside         ), // [I][11] Triangles that can't be seen
        .i_cut              ( w_cut             ), // [I][11] Triangles that had to be cut
        .o_swap             ( w_swap            ), // [O][1] With i_frame_go: the other set is shown now
        .o_front            ( w_front           ), // [O][1] The set that is shown
        .o_enable           ( w_enable          ), // [O][1] CTRL bit 0 in this picture
        .o_fog_color        ( w_fog_color       ), // [O][32] FOG_COLOR: {the most, R, G, B}
        .o_fog_from         ( w_fog_from        ), // [O][16] FOG_FROM
        .o_fog_step         ( w_fog_step        ), // [O][16] FOG_STEP
        .o_back_wr          ( w_back_wr         ), // [O][1] Write
        .o_back_adr         ( w_back_adr        ), // [O][9] Line
        .o_back_dat         ( w_back_dat        ), // [O][24] {R, G, B}
        .i_drawn            ( w_drawn           ), // [I][1] Pulse: the drawing of a line has ended
        .i_late             ( w_late            ), // [I][1] With i_drawn: it wasn't finished
        .i_clocks           ( w_clocks          ), // [I][16] With i_drawn: clocks it took
        .o_table_wr         ( w_table_wr        ), // [O][1] Write a texture
        .o_table_num        ( w_table_num       ), // [O][6] Which
        .o_table_dat        ( w_table_dat       ), // [O][32] TEX_DAT
        .o_color_wr         ( w_color_wr        ), // [O][1] Write a colour of the palette
        .o_color_adr        ( w_color_adr       ), // [O][8] Which
        .o_color_dat        ( w_color_dat       ), // [O][24] {R, G, B}
        .i_fetch            ( w_fetch           ), // [I][1] Pulse: a row is fetched for a texture
        .i_passed           ( w_passed          ), // [I][3] Hidden dots that were passed over
        .i_bus_error        ( w_bus_error       )); // [I][1] Pulse: a read was answered with an error

    triangle_engine_geometry
    u_geometry                                 //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1] Clock
        .i_rst_n            ( i_rst_n           ), // [I][1] Active-low synchronous reset
        .i_space_wr         ( w_space_wr        ), // [I][1] Write a corner in space
        .i_matrix_wr        ( w_matrix_wr       ), // [I][1] Write a matrix
        .i_adr              ( w_corner_adr[11:0]), // [I][12] {corner, word}, or {matrix, word} in 7:0
        .i_dat              ( w_corner_dat      ), // [I][32] Data
        .i_strb             ( w_corner_strb     ), // [I][4] Byte strobes
        .i_focal            ( w_focal           ), // [I][32] FOCAL
        .i_middle           ( w_middle          ), // [I][32] MIDDLE
        .i_nearest          ( w_nearest         ), // [I][16] NEAREST
        .i_double           ( w_double_set      ), // [I][1] The picture is 320 x 240
        .i_run_valid        ( w_run_valid       ), // [I][1] Corners wait
        .o_run_ready        ( w_run_ready       ), // [O][1] They are taken
        .i_run              ( w_run             ), // [I][32] RUN
        .o_busy             ( w_run_busy        ), // [O][1] Some aren't done
        .i_hold             ( w_corner_wr       ), // [I][1] The corners' memory is in use: wait
        .o_flags_wr         ( w_geo_flags_wr    ), // [O][1] Write the six bits
        .o_corner_wr        ( w_geo_wr          ), // [O][1] Write a word of the corner
        .o_corner_adr       ( w_geo_adr         ), // [O][13] {corner, word}
        .o_corner_dat       ( w_geo_dat         ), // [O][32] Data
        .o_flags            ( w_geo_flags       )); // [O][6] {CUT, below, above, right, left, too near}

    // A corner that the program writes by its place on the screen has nothing against it
    triangle_engine_gate
    u_gate                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1] Clock
        .i_rst_n            ( i_rst_n           ), // [I][1] Active-low synchronous reset
        .i_swap             ( w_swap            ), // [I][1] The set is shown from now on: begin the other
        .i_valid            ( w_ask_valid       ), // [I][1] Something waits
        .o_ready            ( w_ask_ready       ), // [O][1] It is taken
        .i_run              ( w_ask_run         ), // [I][1] Corners to be turned, not a triangle
        .i_tri_a            ( w_ask_a           ), // [I][32] TRI_A
        .i_tri_b            ( w_ask_b           ), // [I][32] TRI_B, or RUN
        .o_run_valid        ( w_run_valid       ), // [O][1] Corners wait
        .i_run_ready        ( w_run_ready       ), // [I][1] They are taken
        .o_run              ( w_run             ), // [O][32] RUN
        .i_run_busy         ( w_run_busy        ), // [I][1] Some aren't done
        .i_flags_wr         ( (w_corner_wr && !w_corner_adr[1]) || w_geo_flags_wr ), // [I][1] Write
        .i_flags_adr        ( w_corner_wr ? w_corner_adr[12:2] : w_geo_adr[12:2] ), // [I][11] The corner
        .i_flags            ( w_corner_wr ? 6'd0 : w_geo_flags ), // [I][6] {CUT, below, above, right, left, too near}
        .o_tri_valid        ( w_tri_valid       ), // [O][1] A triangle waits
        .i_tri_ready        ( w_tri_ready       ), // [I][1] It is taken
        .o_tri_a            ( w_tri_a           ), // [O][32] TRI_A
        .o_tri_b            ( w_tri_b           ), // [O][32] TRI_B
        .o_busy             ( w_geo_busy        ), // [O][1] Corners or a triangle are at work here
        .o_queued           ( w_queued          ), // [O][1] Triangles wait for setup
        .i_cut_take         ( w_cut_take        ), // [I][1] The first on the list has been read
        .o_cuts             ( w_cuts            ), // [O][7] Triangles on the list
        .o_cut_a            ( w_cut_a           ), // [O][32] TRI_A of the first
        .o_cut_b            ( w_cut_b           ), // [O][32] Its TRI_B
        .o_cut_over         ( w_cut_over        ), // [O][1] Pulse: the list was full
        .o_outside          ( w_outside         ), // [O][11] Triangles of this set that can't be seen
        .o_cut              ( w_cut             )); // [O][11] that had to be cut

    triangle_engine_setup
    u_setup                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1] Clock
        .i_rst_n            ( i_rst_n           ), // [I][1] Active-low synchronous reset
        .i_corner_wr        ( w_corner_wr || w_geo_wr ), // [I][1] Write: the program first, the geometry unit waits
        .i_corner_adr       ( w_corner_wr ? w_corner_adr : w_geo_adr ), // [I][13] {corner, word}
        .i_corner_dat       ( w_corner_wr ? w_corner_dat : w_geo_dat ), // [I][32] Data
        .i_corner_strb      ( w_corner_wr ? w_corner_strb : 4'hF ), // [I][4] Byte strobes
        .i_swap             ( w_swap            ), // [I][1] The set is shown from now on: begin the other
        .i_tri_valid        ( w_tri_valid       ), // [I][1] A triangle waits
        .o_tri_ready        ( w_tri_ready       ), // [O][1] It is taken
        .i_tri_a            ( w_tri_a           ), // [I][32] TRI_A
        .i_tri_b            ( w_tri_b           ), // [I][32] TRI_B
        .o_busy             ( w_setup_busy      ), // [O][1] One is being worked out
        .o_over             ( w_over            ), // [O][1] Pulse: it was one too many
        .o_kept             ( w_kept            ), // [O][11] So many are kept
        .o_num              ( w_setup_num       ), // [O][10] Its place in the set
        .o_edge_wr          ( w_edge_wr         ), // [O][1] Pulse: the next five are there
        .o_edge             ( w_edge            ), // [O][96] Corners {ry, rx, qy, qx, py, px}
        .o_flags            ( w_flags           ), // [O][16] {THROUGH, CLEAR, TEX, PRI, HOLES, ADD, TEXTURE}
        .o_y0               ( w_y0              ), // [O][9] First line
        .o_y1               ( w_y1              ), // [O][9] Last line
        .o_plane_wr         ( w_plane_wr        ), // [O][1] Pulse: the next four are there
        .o_plane            ( w_plane           ), // [O][3] 0 depth, 1 red, 2 green, 3 blue, 4 U x W, 5 V x W
        .o_at               ( w_at              ), // [O][37] At the middle of dot (0, 0)
        .o_dx               ( w_dx              ), // [O][37] More to the right
        .o_dy               ( w_dy              )); // [O][37] More below

    triangle_engine_find
    u_find                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1] Clock
        .i_rst_n            ( i_rst_n           ), // [I][1] Active-low synchronous reset
        .i_stop             ( c_stop            ), // [I][1] The line is over, finished or not
        .i_draw_go          ( w_draw_go         ), // [I][1] With i_stop: the next one begins
        .i_draw_line        ( w_draw_line       ), // [I][9] Its number
        .i_front            ( w_front           ), // [I][1] The set shown
        .i_count            ( c_count           ), // [I][11] Triangles in it
        .i_edge_wr          ( w_edge_wr         ), // [I][1] Write
        .i_num              ( w_setup_num       ), // [I][10] The triangle
        .i_y0               ( w_y0              ), // [I][9] Its first line
        .i_y1               ( w_y1              ), // [I][9] Its last line
        .o_busy             ( w_find_busy       ), // [O][1] There are more to look at
        .o_valid            ( w_find_valid      ), // [O][1] One is there
        .i_ready            ( w_find_ready      ), // [I][1] It is taken
        .o_num              ( w_find_num        )); // [O][10] Its number

    triangle_engine_edges
    u_edges                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1] Clock
        .i_rst_n            ( i_rst_n           ), // [I][1] Active-low synchronous reset
        .i_stop             ( c_stop            ), // [I][1] The line is over, finished or not
        .i_draw_go          ( w_draw_go         ), // [I][1] With i_stop: the next one begins
        .i_draw_line        ( w_draw_line       ), // [I][9] Its number
        .i_last             ( w_last            ), // [I][10] The last dot of a line
        .i_front            ( w_front           ), // [I][1] The set shown
        .i_edge_wr          ( w_edge_wr         ), // [I][1] Write
        .i_edge_num         ( w_setup_num       ), // [I][10] The triangle
        .i_edge             ( w_edge            ), // [I][96] Corners {ry, rx, qy, qx, py, px}
        .i_valid            ( w_find_valid      ), // [I][1] One is there
        .o_ready            ( w_find_ready      ), // [O][1] It is taken
        .i_num              ( w_find_num        ), // [I][10] Its number
        .o_busy             ( w_edges_busy      ), // [O][1] There are more to come
        .o_valid            ( w_span_valid      ), // [O][1] One with dots is there
        .i_ready            ( w_span_ready      ), // [I][1] It is taken
        .o_num              ( w_span_num        ), // [O][10] Its number
        .o_left             ( w_span_left       ), // [O][10] Its first dot
        .o_right            ( w_span_right      )); // [O][10] Its last dot

    triangle_engine_walk
    u_walk                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1] Clock
        .i_rst_n            ( i_rst_n           ), // [I][1] Active-low synchronous reset
        .i_stop             ( c_stop            ), // [I][1] The line is over, finished or not
        .i_draw_go          ( w_draw_go         ), // [I][1] With i_stop: the next one begins
        .i_draw_line        ( w_draw_line       ), // [I][9] Its number
        .i_front            ( w_front           ), // [I][1] The set shown
        .i_hold             ( w_hold            ), // [I][1] Nothing may be looked at yet
        .i_edge_wr          ( w_edge_wr         ), // [I][1] Write what follows
        .i_pri              ( w_flags[5:3]      ), // [I][3] PRI
        .i_add              ( w_flags[1]        ), // [I][1] ADD
        .i_clear            ( w_flags[14:12]    ), // [I][3] CLEAR
        .i_through          ( w_flags[15]       ), // [I][1] THROUGH
        .i_texture          ( w_flags[0]        ), // [I][1] TEXTURE
        .i_holes            ( w_flags[2]        ), // [I][1] HOLES
        .i_tex              ( w_flags[11:6]     ), // [I][6] TEX
        .i_plane_wr         ( w_plane_wr        ), // [I][1] Write a plane
        .i_plane            ( w_plane           ), // [I][3] Which
        .i_plane_num        ( w_setup_num       ), // [I][10] Of which triangle
        .i_at               ( w_at              ), // [I][37] Its value at dot (0, 0)
        .i_dx               ( w_dx              ), // [I][37] and steps
        .i_dy               ( w_dy              ), // [I][37]
        .i_valid            ( w_span_valid      ), // [I][1] One is there
        .o_ready            ( w_span_ready      ), // [O][1] It is taken
        .i_num              ( w_span_num        ), // [I][10] Its number
        .i_left             ( w_span_left       ), // [I][10] Its first dot
        .i_right            ( w_span_right      ), // [I][10] Its last dot
        .o_look             ( w_look            ), // [O][8] Four dots that will come: their columns over 4,
        .i_there            ( w_there           ), // [I][80] and a clock later the depths that are there
        .o_passed           ( w_passed          ), // [O][3] So many dots were passed over
        .i_ready            ( w_tex_ready       ), // [I][1] They may go on
        .o_busy             ( w_walk_busy       ), // [O][1] There are more to come
        .o_valid            ( w_dot_valid       ), // [O][1] A dot
        .o_x                ( w_dot_x           ), // [O][10] Its column
        .o_w                ( w_dot_w           ), // [O][20] Its depth, larger is nearer
        .o_rgb              ( w_dot_rgb         ), // [O][24] {R, G, B}
        .o_add              ( w_dot_add         ), // [O][1] It is light
        .o_clear            ( w_dot_clear       ), // [O][3] Eighths of what is behind it that are seen
        .o_pri              ( w_dot_pri         ), // [O][3] PRI
        .o_texture          ( w_dot_texture     ), // [O][1] It has a texture
        .o_holes            ( w_dot_holes       ), // [O][1] whose texel 0 isn't drawn
        .o_through          ( w_dot_through     ), // [O][1] Fog doesn't cover it
        .o_tex              ( w_dot_tex         ), // [O][6] Which
        .o_uw               ( w_dot_uw          ), // [O][32] U x W without its 4 lowest bits
        .o_vw               ( w_dot_vw          )); // [O][32] V x W, the same

    triangle_engine_texture
    u_texture                                  //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1] Clock
        .i_rst_n            ( i_rst_n           ), // [I][1] Active-low synchronous reset
        .i_stop             ( c_stop            ), // [I][1] The line is over, finished or not
        .i_frame_go         ( i_frame_go        ), // [I][1] With i_stop: textures may change now
        .o_busy             ( w_tex_busy        ), // [O][1] There are dots still to come
        .i_table_wr         ( w_table_wr        ), // [I][1] Write a texture
        .i_table_num        ( w_table_num       ), // [I][6] Which
        .i_table_dat        ( w_table_dat       ), // [I][32] {address, log2 of the width less 3, of the height less 3}
        .i_color_wr         ( w_color_wr        ), // [I][1] Write a colour
        .i_color_adr        ( w_color_adr       ), // [I][8] Which
        .i_color_dat        ( w_color_dat       ), // [I][24] {R, G, B}
        .o_ready            ( w_tex_ready       ), // [O][1] The walk may go on
        .i_valid            ( w_dot_valid       ), // [I][1] A dot
        .i_x                ( w_dot_x           ), // [I][10] Its column
        .i_w                ( w_dot_w           ), // [I][20] Its depth, larger is nearer
        .i_uw               ( w_dot_uw          ), // [I][32] U x W without its 4 lowest bits, not below 0
        .i_vw               ( w_dot_vw          ), // [I][32] V x W, the same
        .i_rgb              ( w_dot_rgb         ), // [I][24] {R, G, B}
        .i_add              ( w_dot_add         ), // [I][1] ADD
        .i_clear            ( w_dot_clear       ), // [I][3] CLEAR
        .i_pri              ( w_dot_pri         ), // [I][3] PRI
        .i_texture          ( w_dot_texture     ), // [I][1] TEXTURE
        .i_holes            ( w_dot_holes       ), // [I][1] HOLES
        .i_through          ( w_dot_through     ), // [I][1] THROUGH
        .i_tex              ( w_dot_tex         ), // [I][6] TEX
        .i_there            ( w_first           ), // [I][20] A clock later: the depth in its column
        .o_early_w          ( w_early_w         ), // [O][20] Five clocks before o_valid: the dot's depth,
        .o_early_through    ( w_early_through   ), // [O][1] and THROUGH, for the fog
        .o_valid            ( w_tex_valid       ), // [O][1] A dot
        .o_x                ( w_tex_x           ), // [O][10] As they came,
        .o_w                ( w_tex_w           ), // [O][20]
        .o_rgb              ( w_tex_rgb         ), // [O][24] but this times the texel's colour
        .o_add              ( w_tex_add         ), // [O][1]
        .o_clear            ( w_tex_clear       ), // [O][3]
        .o_pri              ( w_tex_pri         ), // [O][3]
        .o_fetch            ( w_fetch           ), // [O][1] Pulse: a row is asked for
        .o_error            ( w_bus_error       ), // [O][1] Pulse: a read was answered with an error
        .o_araddr           ( o_araddr          ), // [O][32] Aligned to 64 bytes: 8 beats of 8, INCR, one ID
        .o_arvalid          ( o_arvalid         ), // [O][1]
        .i_arready          ( i_arready         ), // [I][1]
        .i_rdata            ( i_rdata           ), // [I][64] Always taken
        .i_rresp            ( i_rresp           ), // [I][2]
        .i_rvalid           ( i_rvalid          )); // [I][1]

    triangle_engine_fog
    u_fog                                      //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1] Clock
        .i_rst_n            ( i_rst_n           ), // [I][1] Active-low synchronous reset
        .i_stop             ( c_stop            ), // [I][1] The line is over, finished or not
        .o_busy             ( w_fog_busy        ), // [O][1] There are dots still to come
        .i_color            ( w_fog_color[23:0] ), // [I][24] {R, G, B}
        .i_most             ( w_fog_color[31:24] ), // [I][8] The most it may hide, of 255
        .i_from             ( w_fog_from        ), // [I][16] W at which it begins, 0: nowhere
        .i_step             ( w_fog_step        ), // [I][16] How fast it grows
        .i_early_w          ( w_early_w         ), // [I][20] Five clocks before i_valid: the dot's depth,
        .i_early_through    ( w_early_through   ), // [I][1] and whether fog doesn't cover it
        .i_valid            ( w_tex_valid       ), // [I][1] A dot
        .i_x                ( w_tex_x           ), // [I][10] Its column
        .i_w                ( w_tex_w           ), // [I][20] Its depth, larger is nearer
        .i_rgb              ( w_tex_rgb         ), // [I][24] {R, G, B}
        .i_add              ( w_tex_add         ), // [I][1] It is light
        .i_clear            ( w_tex_clear       ), // [I][3] Eighths of what is behind it that are seen
        .i_pri              ( w_tex_pri         ), // [I][3] PRI
        .o_valid            ( w_fog_valid       ), // [O][1] A dot
        .o_x                ( w_fog_x           ), // [O][10] As they came,
        .o_w                ( w_fog_w           ), // [O][20]
        .o_rgb              ( w_fog_rgb         ), // [O][24] but with the fog in front of it
        .o_add              ( w_fog_add         ), // [O][1]
        .o_clear            ( w_fog_clear       ), // [O][3]
        .o_pri              ( w_fog_pri         )); // [O][3]

    triangle_engine_line
    u_line                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1] Clock
        .i_rst_n            ( i_rst_n           ), // [I][1] Active-low synchronous reset
        .i_stop             ( c_stop            ), // [I][1] The line is over, finished or not
        .i_new              ( w_new             ), // [I][1] With i_stop: the buffers change places
        .i_draw_go          ( w_draw_go         ), // [I][1] With i_new: a line is to be drawn
        .i_draw_line        ( w_draw_line       ), // [I][9] Its number
        .i_show_go          ( w_show_go         ), // [I][1] A line is to be shown, from its first dot
        .i_last             ( w_last            ), // [I][10] The last dot of a line
        .i_double           ( w_double          ), // [I][1] Each dot twice
        .i_back_wr          ( w_back_wr         ), // [I][1] Write
        .i_back_adr         ( w_back_adr        ), // [I][9] Line
        .i_back_dat         ( w_back_dat        ), // [I][24] {R, G, B}
        .o_hold             ( w_hold            ), // [O][1] The line's flags are being cleared: look at nothing yet
        .i_left             ( w_find_busy || w_edges_busy || w_walk_busy || w_tex_busy || w_fog_busy ), // [I][1] There are more to come
        .i_look             ( w_look            ), // [I][8] Four dots that will come: their columns over 4,
        .o_there            ( w_there           ), // [O][80] and the depths that are there so far
        .i_first_x          ( w_dot_x           ), // [I][10] A dot that comes,
        .o_first            ( w_first           ), // [O][20] and the depth that is there so far
        .i_valid            ( w_fog_valid       ), // [I][1] A dot
        .i_x                ( w_fog_x           ), // [I][10] Its column
        .i_w                ( w_fog_w           ), // [I][20] Its depth, larger is nearer
        .i_rgb              ( w_fog_rgb         ), // [I][24] {R, G, B}
        .i_add              ( w_fog_add         ), // [I][1] It is light
        .i_clear            ( w_fog_clear       ), // [I][3] Eighths of what is behind it that are seen
        .i_pri              ( w_fog_pri         ), // [I][3] PRI
        .o_drawn            ( w_drawn           ), // [O][1] Pulse: the line has been drawn, or is late
        .o_late             ( w_late            ), // [O][1] With o_drawn: it is late
        .o_clocks           ( w_clocks          ), // [O][16] With o_drawn: clocks it took
        .o_bg_valid         ( o_bg_valid        ), // [O][1] A dot is there
        .i_bg_ready         ( i_bg_ready        ), // [I][1] It is taken
        .o_bg_rgb           ( o_bg_rgb          ), // [O][24] {R, G, B}
        .o_bg_pri           ( o_bg_pri          )); // [O][3] PRI

endmodule : triangle_engine
`default_nettype wire
