//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_line.sv
//  Module:      sprite_engine_line
//  Description:
//      The two line buffers (specification, section 4). While one takes the dots of the
//      line being drawn, the line before is shown from the other and cleared behind the
//      last dot read. They change places at every line. Sprites come front to back, so the
//      first dot drawn at a place stays and later ones change nothing.
//
//      DRAW: a dot is looked up in one clock and written in the next. The line has been
//      drawn when no more dots are to come, or it is late when the next line begins first:
//      a dot that is written in that clock still counts, the others are dropped.
//
//      SHOW: one dot a clock while the display takes them, over the backdrop where nothing
//      was drawn; every line twice with i_double. What the display hasn't taken when the
//      next line begins is lost. Then the buffer still holds that line, so it is wiped first
//      and the drawing waits for that, one clock a dot. A new frame wipes both.
//
//      Built so far is step 4: opaque dots only, no collision and no incoming background.
//
//  Date:        2026-12-29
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
    input  wire            i_dot_draw,          // It isn't clear
    input  wire  [9:0]     i_dot_x,             // Its column
    input  wire  [23:0]    i_dot_rgb,           // Its colour, {R, G, B}
    //------------------------------------------//---------------------------------------
    // What happened (one-clock pulses)         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_drawn,             // The line has been drawn, or is late
    output logic           o_late,              // With o_drawn: it is late
    output logic [15:0]    o_clocks,            // With o_drawn: clocks it took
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
    localparam int DW = 25;                     // A dot of a line buffer: {drawn, R, G, B}

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic               r_drawing;              // A line is being drawn
    logic               r_side;                 // Into this buffer; the other is shown
    logic [15:0]        r_clocks;               // For so long
    logic [23:0]        r_draw_back;            // Its backdrop
    logic               r1_dot;                 // A dot that isn't clear has been looked up
    logic [XW-1:0]      r1_dot_x;
    logic [23:0]        r1_dot_rgb;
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

    // Combinational signals
    logic [XW-1:0]      c_end;                  // The last column
    logic               c_move;                 // The dots shown move on
    logic               c_put;                  // The dot looked up is written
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
    assign w_unused  = &{1'b0, i_dot_x};        // A narrow engine has no use for all of it
    assign c_end     = XW'(i_width - 11'd1);

    // Drawing
    assign w_under   = w_dat[r_side];
    assign c_put     = r1_dot && !w_under[DW-1];
    assign o_hold    = (r_wipe != 2'b00);
    assign o_drawn   = r_drawing && (i_line_go || !i_left);
    assign o_late    = o_drawn && i_left;
    assign o_clocks  = r_clocks;

    // Showing
    assign w_shown   = w_dat[!r_side];
    assign c_move    = !o_pix_valid || i_pix_ready;

    always_comb begin : PORTS
        for (int b = 0; b < 2; b++) begin
            if (r_side == b[0]) begin
                c_rd_ena[b] = 1'b1;
                c_rd_adr[b] = i_dot_x[XW-1:0];
                c_wr_ena[b] = c_put;
                c_wr_adr[b] = r1_dot_x;
                c_wr_dat[b] = {1'b1, r1_dot_rgb};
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
            r1_dot      <= 1'b0;
        end
        else if (i_frame_go || i_line_go) begin
            r_drawing  <= i_line_go && i_draw_go;
            r_clocks   <= 16'd1;
            r1_dot     <= 1'b0;
            if (i_line_go) begin
                r_side      <= !r_side;
                r_draw_back <= i_backdrop;
            end
        end
        else begin
            if (o_drawn) r_drawing <= 1'b0;
            if (r_drawing && (r_clocks != '1)) r_clocks <= r_clocks + 16'd1;
            r1_dot <= i_dot_valid && i_dot_draw;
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

    // Read, then onto the output register; both stand still while the display doesn't take
    always_ff @(posedge i_clk) begin : SHOW
        if (!i_rst_n) begin
            r_showing   <= 1'b0;
            r_again     <= 1'b0;
            r_show_x    <= '0;
            r_show_back <= '0;
            r1_show     <= 1'b0;
            o_pix_valid <= 1'b0;
        end
        else if (i_frame_go || i_line_go) begin
            r_showing   <= i_line_go && i_show_go;
            r_again     <= i_double;
            r_show_x    <= '0;
            r_show_back <= r_draw_back;
            r1_show     <= 1'b0;
            o_pix_valid <= 1'b0;
        end
        else if (c_move) begin
            r1_show     <= r_showing;
            o_pix_valid <= r1_show;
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
        r1_dot_x   <= i_dot_x[XW-1:0];
        r1_dot_rgb <= i_dot_rgb;
        if (c_move) begin
            r1_last    <= (r_show_x == c_end);
            r1_clear   <= !r_again;
            r1_show_x  <= r_show_x;
            o_pix_last <= r1_last;
            o_pix_rgb  <= w_shown[DW-1] ? w_shown[23:0] : r_show_back;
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
