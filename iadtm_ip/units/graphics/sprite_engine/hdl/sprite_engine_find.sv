//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_find.sv
//  Module:      sprite_engine_find
//  Description:
//      Holds the sprite table and finds the sprites on a line (specification, section 4):
//      one table entry a clock, in the list's order, by its box alone. The places of those
//      on the line and on the screen go into a line list. There are two lists, one for even
//      and one for odd lines, so the line being drawn reads one while the next line's is
//      filled.
//
//      A search takes the number of sprites in the table and four clocks more. If the next
//      one starts before it has ended, what was found stands and o_late says so.
//
//      The table's port A is the loader's in vertical blank and the search's afterwards;
//      port B is the drawing's. Drawing gives a line's lowest bit, a place in its list and a
//      beat; two clocks later o_rd_dat has these two words of that sprite's descriptor.
//
//      It has the line table too, a shift to the right for each line, in dots and signed. A
//      sprite with WAVE is looked for that much further to the right, and drawn there: the shift is
//      read when the search begins and kept with the line's list, so what is written later can't
//      come between the two.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_find
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          MAX_SPRITES  = 256,  // Sprites in the table
    parameter int          LINE_SPRITES = 128,  // Sprites kept for a line
    parameter int          SW = $clog2(MAX_SPRITES),    // Bits of a place in the table (derived)
    parameter int          LW = $clog2(LINE_SPRITES)    // Bits of a place in a list (derived)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Table, from the loader                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_tab_wr,            // Write
    input  wire  [SW+2:0]  i_tab_adr,           // {sprite, beat}
    input  wire  [63:0]    i_tab_dat,           // Two words
    input  wire  [SW:0]    i_count,             // Sprites in the table
    //------------------------------------------//---------------------------------------
    // Line table, sprite_engine_regs           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_wave_wr,           // Write
    input  wire  [9:0]     i_wave_adr,          // Line
    input  wire  [10:0]    i_wave_dat,          // Its shift, signed
    input  wire  [1:0]     i_wave_strb,         // Byte strobes
    //------------------------------------------//---------------------------------------
    // Search                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_frame_go,          // The frame is over: no search goes on
    input  wire            i_go,                // Find a line's sprites
    input  wire  [9:0]     i_line,              // The line
    input  wire  [10:0]    i_width,             // Dots a line
    output logic           o_done,              // Pulse: the search has ended
    output logic [LW:0]    o_kept,              // With o_done: sprites in the list
    output logic           o_over,              // With o_done: there are more on the line
    output logic           o_late,              // With o_done: it had not ended by itself
    //------------------------------------------//---------------------------------------
    // Reads, for the drawing                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_rd_odd,            // Bit 0 of the line
    input  wire  [LW-1:0]  i_rd_place,          // Place in its list
    input  wire  [2:0]     i_rd_beat,           // Two of the descriptor's words
    output logic [LW:0]    o_rd_kept,           // Sprites in that line's list, at once
    output logic [10:0]    o_rd_shift,          // The line's shift, at once
    output logic [63:0]    o_rd_dat             // The words, two clocks later
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] B_BOX = 3'd1;        // The beat with XY and BOX

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic               r_busy;                 // A search is under way
    logic               r_odd;                  // Its line's lowest bit
    logic [9:0]         r_line;                 // Its line
    logic [SW:0]        r_next;                 // The entry to read next
    logic [LW:0]        r_kept [0:1];           // Sprites in each list
    logic               r_new;                  // It has just begun: its shift is read
    logic [10:0]        r_shift [0:1];          // The lines' shifts, one for each list
    logic [16:0]        r_first;                // With WAVE: a box's last column is this or more,
    logic [16:0]        r_past;                 // and its first one less than this, signed
    logic               r1_valid;               // Clock 1: the entry's box is read
    logic [SW-1:0]      r1_sprite;
    logic               r2_valid;               // Clock 2: how far the line is into it
    logic [SW-1:0]      r2_sprite;
    logic [15:0]        r2_dy;                  // Above it: 33,792 or more, so past any height
    logic [9:0]         r2_height;              // Less one
    logic               r2_across;              // Some of it is on the screen from side to side
    logic [2:0]         r_rd_beat;              // i_rd_beat, while the list is read

    // Combinational signals
    logic               c_read;                 // An entry is read in this clock
    logic               c_hit;                  // Clock 2's sprite is on the line
    logic               c_full;                 // The list is
    logic               c_end;                  // The last entry has been tested
    logic [16:0]        c_left;                 // The box's first and last column, signed
    logic [16:0]        c_right;
    logic               c_wave;                 // The sprite has WAVE

    // Wire / connectivity signals
    wire  [63:0]        w_box;                  // Port A's data
    wire  [SW-1:0]      w_rd_sprite;            // The list's data
    wire  [15:0]        w_shift;                // The line table's data
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused  = &{1'b0, w_box[62:58], w_box[47:42], w_shift[15:11]};

    assign c_read    = r_busy && (r_next < i_count);
    assign c_left    = {w_box[15], w_box[15:0]};
    assign c_right   = c_left + 17'(w_box[41:32]);
    assign c_wave    = w_box[63];
    assign c_hit     = r2_valid && r2_across && (r2_dy <= 16'(r2_height));
    assign c_full    = (r_kept[r_odd] == (LW+1)'(LINE_SPRITES));
    assign c_end     = r_busy && !c_read && !r1_valid && !r2_valid;

    assign o_over    = c_hit && c_full;
    assign o_late    = i_go && r_busy && !c_end && !o_over;
    assign o_done    = c_end || o_over || o_late;
    assign o_kept    = r_kept[r_odd];
    assign o_rd_kept = r_kept[i_rd_odd];
    assign o_rd_shift = r_shift[i_rd_odd];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : SEARCH
        if (!i_rst_n) begin
            r_busy    <= 1'b0;
            r_odd     <= 1'b0;
            r_line    <= '0;
            r_next    <= '0;
            r_kept[0] <= '0;
            r_kept[1] <= '0;
            r1_valid  <= 1'b0;
            r2_valid  <= 1'b0;
        end
        else if (i_go) begin
            r_busy             <= 1'b1;
            r_odd              <= i_line[0];
            r_line             <= i_line;
            r_next             <= '0;
            r_kept[i_line[0]]  <= '0;
            r1_valid           <= 1'b0;
            r2_valid           <= 1'b0;
        end
        else begin
            r1_valid <= c_read;
            r2_valid <= r1_valid;
            if (c_read) r_next <= r_next + (SW+1)'(1);
            if (c_hit && !c_full) r_kept[r_odd] <= r_kept[r_odd] + (LW+1)'(1);
            if (o_done || i_frame_go) begin
                r_busy   <= 1'b0;
                r1_valid <= 1'b0;
                r2_valid <= 1'b0;
            end
        end
    end : SEARCH

    // Data beside the valid bits
    always_ff @(posedge i_clk) begin : PIPELINE
        // The shift goes to the screen's two sides, not to each box: that leaves one adder in front
        // of a comparison. It is there when the first box is
        r_new <= i_go;
        if (r_new) begin
            r_shift[r_odd] <= w_shift[10:0];
            r_first        <= 17'd0 - {{6{w_shift[10]}}, w_shift[10:0]};
            r_past         <= {6'd0, i_width} - {{6{w_shift[10]}}, w_shift[10:0]};
        end
        r1_sprite <= r_next[SW-1:0];
        r2_sprite <= r1_sprite;
        r2_dy     <= {6'd0, r_line} - w_box[31:16];
        r2_height <= w_box[57:48];
        r2_across <= ($signed(c_left) < $signed(c_wave ? r_past : {6'd0, i_width})) &&
                     ($signed(c_right) >= $signed(c_wave ? r_first : 17'd0));
        r_rd_beat <= i_rd_beat;
    end : PIPELINE

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    true_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 64                ), // Two words
        .N                  ( 8 * MAX_SPRITES   ), // Eight beats a sprite
        .A                  ( SW + 3            )) // Address bits
    u_table                                        //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Port A: loader, then search             // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_aclk             ( i_clk             ), // [I][1]    Clock
        .i_arst_n           ( i_rst_n           ), // [I][1]    Not used (RESET_RDAT 0)
        .i_aadr             ( i_tab_wr ? i_tab_adr : {r_next[SW-1:0], B_BOX} ), // [I][SW+3]
        .i_aena             ( 1'b1              ), // [I][1]    Enable
        .i_awena            ( i_tab_wr          ), // [I][1]    Write
        .i_awstrb           ( '1                ), // [I][8]    All bytes
        .i_awdat            ( i_tab_dat         ), // [I][64]   Write data
        .o_ardat            ( w_box             ), // [O][64]   Read data
        //-----------------------------------------//------------------------------------
        // Port B: drawing                         // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_bclk             ( i_clk             ), // [I][1]    Clock
        .i_brst_n           ( i_rst_n           ), // [I][1]    Not used (RESET_RDAT 0)
        .i_badr             ( {w_rd_sprite, r_rd_beat} ), // [I][SW+3]
        .i_bena             ( 1'b1              ), // [I][1]    Enable
        .i_bwena            ( 1'b0              ), // [I][1]    Reads only
        .i_bwstrb           ( '0                ), // [I][8]
        .i_bwdat            ( '0                ), // [I][64]
        .o_brdat            ( o_rd_dat          )); // [O][64]  Read data

    simple_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( SW                ), // A place in the table
        .B                  ( SW                ), // Written whole
        .N                  ( 2 ** (LW + 1)     ), // Two lists
        .A                  ( LW + 1            )) // Address bits
    u_lists                                        //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Not used (RESET_RDAT 0)
        .i_wadr             ( {r_odd, r_kept[r_odd][LW-1:0]} ), // [I][LW+1]
        .i_wena             ( c_hit && !c_full  ), // [I][1]    Write
        .i_wstrb            ( 1'b1              ), // [I][1]
        .i_wdat             ( r2_sprite         ), // [I][SW]
        .i_radr             ( {i_rd_odd, i_rd_place} ), // [I][LW+1]
        .i_rena             ( 1'b1              ), // [I][1]    Read
        .i_rstrb            ( 1'b1              ), // [I][1]    Not used (READ_STRB 0)
        .i_einj_mask        ( '0                ), // [I][SW]   Not used (INJECT_PORT 0)
        .o_rdat             ( w_rd_sprite       )); // [O][SW]  Read data

    simple_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 16                ), // A shift, in the lower 11 bits
        .B                  ( 8                 ), // Written by bytes
        .N                  ( 1024              ), // Lines
        .A                  ( 10                )) // Address bits
    u_shifts                                       //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Not used (RESET_RDAT 0)
        .i_wadr             ( i_wave_adr        ), // [I][10]
        .i_wena             ( i_wave_wr         ), // [I][1]    Write
        .i_wstrb            ( i_wave_strb       ), // [I][2]
        .i_wdat             ( {5'd0, i_wave_dat} ), // [I][16]
        .i_radr             ( i_line            ), // [I][10]
        .i_rena             ( 1'b1              ), // [I][1]    Read
        .i_rstrb            ( '1                ), // [I][2]    Not used (READ_STRB 0)
        .i_einj_mask        ( '0                ), // [I][16]   Not used (INJECT_PORT 0)
        .o_rdat             ( w_shift           )); // [O][16]  Read data

endmodule : sprite_engine_find
`default_nettype wire
