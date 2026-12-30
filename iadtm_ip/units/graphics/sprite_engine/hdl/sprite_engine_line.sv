//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_line.sv
//  Module:      sprite_engine_line
//  Description:
//      The two line buffers (specification, sections 4 and 7). While one takes the dots of
//      the line being drawn, the line before is shown from the other and cleared behind the
//      last dot read. They change places at every line. Each place holds a colour C and how
//      much of it is covered, K, from 0 to 256; both start at 0. Sprites come front to back,
//      so a dot gets what its place has left, 256 - K, times its sprite's ALPHA. An opaque one
//      leaves nothing, and one that is added covers nothing. The place also holds whether a dot
//      has been drawn there and the PRI of the first; a dot of another PRI beneath isn't drawn.
//
//      DRAW: what is there is read, then come what is left and the colour times ALPHA, then the
//      products of the two, the sums, and in the fourth clock after the read it is written. The next dot of the same place is a
//      sprite further, and so five clocks behind at least. The line has been
//      drawn when no more dots are to come, or it is late when the next line begins first:
//      a dot that is written in that clock still counts, the others are dropped.
//
//      COLLISIONS: a place also has a flag for each of the four groups. A dot of a group gives
//      out the pairs that it makes with the groups flagged there, its own included, in the
//      clock in which it is written, and sets its own flag. That it isn't drawn, for its sprite's
//      ALPHA is 0 or another PRI is in front, or isn't seen, being covered, changes nothing of
//      that; then the rest of its place is written back as it was.
//
//      SHOW: one dot a clock while the display takes them, over as much of the backdrop as
//      isn't covered; every line twice with i_double. What the display hasn't taken when the
//      next line begins is lost. Then the buffer still holds that line, so it is wiped first
//      and the drawing waits for that, one clock a dot. A new frame wipes both.
//
//      Of step 7 an incoming background is still to come.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_line
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          LINE_WIDTH = 640,    // Dots a line, at most
    parameter int          XW = $clog2(LINE_WIDTH)  // Bits of a column (derived)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Raster and settings                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_frame_go,          // A frame begins: drop everything
    input  wire            i_line_go,           // A line begins
    input  wire            i_draw_go,           // With i_line_go: there is a line to draw
    input  wire            i_show_go,           // With i_line_go: there is one to show
    input  wire  [10:0]    i_width,             // Dots a line
    input  wire            i_double,            // Show each line twice
    input  wire  [23:0]    i_backdrop,          // With i_draw_go: that line's backdrop
    //------------------------------------------//---------------------------------------
    // Dots to draw                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_hold,              // The buffer is being wiped: no dots yet
    input  wire            i_left,              // There are dots still to come
    input  wire            i_dot_valid,         // A dot
    input  wire            i_dot_draw,          // It is drawn, if PRI lets it
    input  wire            i_dot_bad,           // One of its texels couldn't be read
    input  wire  [2:0]     i_dot_pri,           // Its sprite's PRI
    input  wire  [3:0]     i_dot_group,         // The group it collides in, a bit each, if any
    input  wire  [9:0]     i_dot_x,             // Its column
    input  wire  [4:0]     i_dot_level,         // and ALPHA, 0 to 16
    input  wire  [47:0]    i_dot_rgb,           // Colour times alpha {R, G, B}, each up to 65,280
    input  wire  [8:0]     i_dot_cover,         // How much it covers, 0 to 256
    //------------------------------------------//---------------------------------------
    // What happened (one-clock pulses)         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_drawn,             // The line has been drawn, or is late
    output logic           o_late,              // With o_drawn: it is late
    output logic [15:0]    o_clocks,            // With o_drawn: clocks it took
    output logic           o_bus_err,           // A dot that couldn't be read is to be drawn
    output logic [9:0]     o_pairs,             // Groups that meet in the dot written, COLLISION's bits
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
    localparam int DW = 41;                     // A dot of a line buffer: {flags, drawn, PRI, K, R, G, B}
    localparam logic [15:0] FIRST = 16'h9740;   // COLLISION's bits for 44, 33, 22 and 11

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic               r_drawing;              // A line is being drawn
    logic               r_side;                 // Into this buffer; the other is shown
    logic [15:0]        r_clocks;               // For so long
    logic [23:0]        r_draw_back;            // Its backdrop
    logic [4:1]         r_dot_valid;            // Dots on their way: 1 what is there has been
    logic [2:1]         r_dot_draw;             // read, 4 is written
    logic [3:1]         r_dot_bad;
    logic [2:0]         r_dot_pri [1:3];
    logic [3:0]         r_dot_group [1:3];
    logic [XW-1:0]      r_dot_x [1:4];
    logic [47:0]        r1_rgb;                 // The dot
    logic [8:0]         r1_cover;
    logic [4:0]         r1_level;
    logic [DW-1:0]      r2_under;               // What is there,
    logic [8:0]         r2_free;                // and what isn't covered yet
    logic [19:0]        r2_rgb [0:2];           // B, G, R times ALPHA
    logic [12:0]        r2_cover;
    logic [DW-1:0]      r3_under;
    logic               r3_draw;
    logic [27:0]        r3_rgb [0:2];           // And times what isn't covered, or 0
    logic [20:0]        r3_cover;
    logic [DW-1:0]      r4_dot;                 // And added
    logic [9:0]         r4_pairs;
    logic [1:0]         r_wipe;                 // Buffers being wiped
    logic [XW-1:0]      r_wipe_x;               // The column
    logic               r_showing;              // Dots of the line shown are still to be read
    logic               r_again;                // It is shown once more after this
    logic [XW-1:0]      r_show_x;               // The next one
    logic [23:0]        r_show_back;            // Its backdrop
    logic               r1_show;                // A dot has been read
    logic               r1_last;                // It is the line's last
    logic               r1_clear;               // It isn't needed again
    logic [XW-1:0]      r1_show_x;
    logic               r2_show;                // The backdrop has been multiplied
    logic               r2_last;
    logic [23:0]        r2_show_rgb;
    logic [47:0]        r2_back;                // {R, G, B}

    // Combinational signals
    logic [XW-1:0]      c_end;                  // The last column
    logic               c_move;                 // The dots shown move on
    logic               c_left;                 // There are dots still to come or to be written
    logic [DW-1:0]      c_sum;                  // What is there with the dot
    logic [9:0]         c_pairs;                // The groups that meet there
    logic [23:0]        c_show_rgb;             // The dot shown with its backdrop
    logic [8:0]         c_show_free;            // How much of that is seen
    logic [XW-1:0]      c_rd_adr [0:1];         // Each buffer's ports
    logic               c_rd_ena [0:1];
    logic               c_wr_ena [0:1];
    logic [XW-1:0]      c_wr_adr [0:1];
    logic [DW-1:0]      c_wr_dat [0:1];

    // Wire / connectivity signals
    wire  [DW-1:0]      w_dat [0:1];
    wire  [DW-1:0]      w_under;                // What is there already
    wire  [DW-1:0]      w_shown;                // The dot read to be shown
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused  = &{1'b0, i_dot_x, r3_rgb[0], r3_rgb[1], r3_rgb[2], r3_cover, w_shown,
                         r2_back};
    assign c_end     = XW'(i_width - 11'd1);

    // Drawing
    assign w_under   = w_dat[r_side];
    assign c_left    = i_left || (r_dot_valid[3:1] != 3'd0);
    assign o_hold    = (r_wipe != 2'b00);
    assign o_drawn   = r_drawing && (i_line_go || !c_left);
    assign o_late    = o_drawn && c_left;
    assign o_clocks  = r_clocks;
    assign o_bus_err = r_dot_valid[3] && r_dot_bad[3] && !i_line_go && !i_frame_go;
    assign o_pairs   = r_dot_valid[4] ? r4_pairs : 10'd0;

    // Section 7's step 4. The halves for rounding are in the products
    function automatic logic [7:0] added(input logic [7:0] a, input logic [8:0] b);
        logic [9:0] sum;
        sum   = {2'b00, a} + {1'b0, b};
        added = (sum > 10'd255) ? 8'hFF : sum[7:0];
    endfunction
    always_comb begin : COMPOSE
        for (int c = 0; c < 3; c++) c_sum[8*c +: 8] = added(r3_under[8*c +: 8], {1'b0, r3_rgb[c][27:20]});
        c_sum[32:24] = r3_under[32:24] + r3_cover[20:12];
        c_sum[35:33] = r3_under[36] ? r3_under[35:33] : r_dot_pri[3];
        c_sum[36]    = r3_under[36] || r3_draw;
        c_sum[40:37] = r3_under[40:37] | r_dot_group[3];
    end : COMPOSE

    always_comb begin : COLLIDE                 // The first of a pair is the lower group
        c_pairs = '0;
        for (int a = 0; a < 4; a++)
            for (int b = a; b < 4; b++)
                c_pairs[FIRST[4*a +: 4] + 4'(b - a)] = (r3_under[37+a] && r_dot_group[3][b]) ||
                                                       (r3_under[37+b] && r_dot_group[3][a]);
    end : COLLIDE

    // Showing
    assign w_shown   = w_dat[!r_side];
    assign c_move    = !o_pix_valid || i_pix_ready;
    assign c_show_free = 9'd256 - w_shown[32:24];
    always_comb begin : MIX                     // Section 7's step 5
        for (int c = 0; c < 3; c++) c_show_rgb[8*c +: 8] = added(r2_show_rgb[8*c +: 8], {1'b0, r2_back[16*c+8 +: 8]});
    end : MIX

    always_comb begin : PORTS
        for (int b = 0; b < 2; b++) begin
            if (r_side == b[0]) begin
                c_rd_ena[b] = 1'b1;
                c_rd_adr[b] = i_dot_x[XW-1:0];
                c_wr_ena[b] = r_dot_valid[4];
                c_wr_adr[b] = r_dot_x[4];
                c_wr_dat[b] = r4_dot;
            end
            else begin
                c_rd_ena[b] = c_move;
                c_rd_adr[b] = r_show_x;
                c_wr_ena[b] = r1_show && r1_clear;
                c_wr_adr[b] = r1_show_x;
                c_wr_dat[b] = '0;
            end
            if (r_wipe[b]) begin
                c_wr_ena[b] = 1'b1;
                c_wr_adr[b] = r_wipe_x;
                c_wr_dat[b] = '0;
            end
        end
    end : PORTS

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : DRAW
        if (!i_rst_n) begin
            r_drawing   <= 1'b0;
            r_side      <= 1'b0;
            r_clocks    <= '0;
            r_draw_back <= '0;
            r_dot_valid <= '0;
        end
        else if (i_frame_go || i_line_go) begin
            r_drawing   <= i_line_go && i_draw_go;
            r_clocks    <= 16'd1;
            r_dot_valid <= '0;
            if (i_line_go) begin
                r_side      <= !r_side;
                r_draw_back <= i_backdrop;
            end
        end
        else begin
            if (o_drawn) r_drawing <= 1'b0;
            if (r_drawing && (r_clocks != '1)) r_clocks <= r_clocks + 16'd1;
            r_dot_valid <= {r_dot_valid[3:1], i_dot_valid};
        end
    end : DRAW

    // A line that wasn't all read has to be wiped from the buffer that is drawn into next
    always_ff @(posedge i_clk) begin : WIPE
        if (!i_rst_n) begin
            r_wipe   <= 2'b11;
            r_wipe_x <= '0;
        end
        else if (i_frame_go || (i_line_go && r_showing)) begin
            r_wipe   <= i_frame_go ? 2'b11 : (r_wipe | {!r_side, r_side});
            r_wipe_x <= '0;
        end
        else if (r_wipe != 2'b00) begin
            r_wipe_x <= r_wipe_x + XW'(1);
            if (r_wipe_x == c_end) r_wipe <= 2'b00;
        end
    end : WIPE

    // Read, multiply, then onto the output register; all stand still while the display doesn't take
    always_ff @(posedge i_clk) begin : SHOW
        if (!i_rst_n) begin
            r_showing   <= 1'b0;
            r_again     <= 1'b0;
            r_show_x    <= '0;
            r_show_back <= '0;
            r1_show     <= 1'b0;
            r2_show     <= 1'b0;
            o_pix_valid <= 1'b0;
        end
        else if (i_frame_go || i_line_go) begin
            r_showing   <= i_line_go && i_show_go;
            r_again     <= i_double;
            r_show_x    <= '0;
            r_show_back <= r_draw_back;
            r1_show     <= 1'b0;
            r2_show     <= 1'b0;
            o_pix_valid <= 1'b0;
        end
        else if (c_move) begin
            r1_show     <= r_showing;
            r2_show     <= r1_show;
            o_pix_valid <= r2_show;
            if (r_showing) begin
                r_show_x <= r_show_x + XW'(1);
                if (r_show_x == c_end) begin
                    r_show_x  <= '0;
                    r_again   <= 1'b0;
                    r_showing <= r_again;
                end
            end
        end
    end : SHOW

    // Data beside the valid bits. A dot that is read is cleared in the clock after, whether or
    // not the display takes it then
    always_ff @(posedge i_clk) begin : DATA
        r_dot_draw <= {r_dot_draw[1] && (!w_under[36] || (w_under[35:33] == r_dot_pri[1])), i_dot_draw};
        r_dot_pri[1]   <= i_dot_pri;
        r_dot_group[1] <= i_dot_group;
        for (int n = 2; n <= 3; n++) r_dot_pri[n]   <= r_dot_pri[n-1];
        for (int n = 2; n <= 3; n++) r_dot_group[n] <= r_dot_group[n-1];
        r_dot_bad  <= {r_dot_bad[2:1], i_dot_bad};
        r_dot_x[1] <= i_dot_x[XW-1:0];
        for (int n = 2; n <= 4; n++) r_dot_x[n] <= r_dot_x[n-1];
        r1_rgb     <= i_dot_rgb;
        r1_cover   <= i_dot_cover;
        r1_level   <= i_dot_level;
        r2_under   <= w_under;
        r2_free    <= 9'd256 - w_under[32:24];
        for (int c = 0; c < 3; c++) r2_rgb[c] <= 20'(r1_rgb[16*c +: 16]) * 20'(r1_level);
        r2_cover   <= 13'(r1_cover) * 13'(r1_level);
        r3_under   <= r2_under;
        r3_draw    <= r_dot_draw[2];
        if (!r_dot_draw[2]) begin               // Nothing is added to what is there
            for (int c = 0; c < 3; c++) r3_rgb[c] <= '0;
            r3_cover <= '0;
        end
        else begin
            for (int c = 0; c < 3; c++) r3_rgb[c] <= 28'(r2_rgb[c]) * 28'(r2_free) + 28'd524288;
            r3_cover <= 21'(r2_cover) * 21'(r2_free) + 21'd2048;
        end
        r4_dot     <= c_sum;
        r4_pairs   <= c_pairs;
        if (c_move) begin
            r1_last    <= (r_show_x == c_end);
            r1_clear   <= !r_again;
            r1_show_x  <= r_show_x;
            r2_last    <= r1_last;
            r2_show_rgb <= w_shown[23:0];
            // R and B share a multiplier: with its half each stays within 16 bits
            {r2_back[47:32], r2_back[15:0]} <= 32'({r_show_back[23:16], 8'd0, r_show_back[7:0]} * 33'(c_show_free) +
                                                   33'h0080_0080);
            r2_back[31:16] <= 16'(r_show_back[15:8]) * 16'(c_show_free) + 16'd128;
            o_pix_last <= r2_last;
            o_pix_rgb  <= c_show_rgb;
        end
    end : DATA

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    genvar gb;
    generate
        for (gb = 0; gb < 2; gb = gb + 1) begin : gen_buffer
            simple_dual_port_memory
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .D          ( DW                ), // A dot
                .B          ( DW                ), // Written whole
                .N          ( LINE_WIDTH        ), // A line
                .A          ( XW                )) // Address bits
            u_buffer                               //------------------------------------
            (   //---------------------------------//------------------------------------
                // Ports                           // Direction, width, description
                //---------------------------------//------------------------------------
                .i_clk      ( i_clk             ), // [I][1]    Clock
                .i_rst_n    ( i_rst_n           ), // [I][1]    Not used (RESET_RDAT 0)
                .i_wadr     ( c_wr_adr[gb]      ), // [I][XW]
                .i_wena     ( c_wr_ena[gb]      ), // [I][1]    Write
                .i_wstrb    ( 1'b1              ), // [I][1]
                .i_wdat     ( c_wr_dat[gb]      ), // [I][DW]
                .i_radr     ( c_rd_adr[gb]      ), // [I][XW]
                .i_rena     ( c_rd_ena[gb]      ), // [I][1]    Read
                .i_rstrb    ( 1'b1              ), // [I][1]    Not used (READ_STRB 0)
                .i_einj_mask( '0                ), // [I][DW]   Not used (INJECT_PORT 0)
                .o_rdat     ( w_dat[gb]         )); // [O][DW]  Read data
        end : gen_buffer
    endgenerate

endmodule : sprite_engine_line
`default_nettype wire
