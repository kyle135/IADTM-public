//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_line.sv
//  Module:      s32x_line
//  Description:
//      The 32X VDP's picture, a dot of 8 master clocks at a time, straight from the frame
//      buffer on show. Sega's 32X Hardware Manual, 3.3.
//
//      Word i of the buffer is the address of line i's data, in words. From there:
//
//        i_mode 1  packed pixel: two palette codes a word, the high byte first
//               2  direct colour: a colour a word
//               3  run length: dots less 1 in the high byte, a palette code in the low
//               0  blank: o_on = 0
//
//      A colour is {through, blue, green, red}, 5 bits each. The mode, the shift and the
//      priority bit are taken 668 clocks into H blank and hold for the next line. The
//      shift drops a packed pixel line's first dot, but not if the line's address ends in
//      H'FF (Sega's 32X Technical Bulletin 14). Addresses wrap at the buffer's end.
//
//      Buffer: o_fb_adr is a register and i_fb_dat may follow it up to 7 clocks later.
//      Palette: o_pal_adr, and i_pal_dat up to 5 clocks later, wanted from o_h = 3412 to
//      the line's end, while o_pal_use is high.
//
//      Dot x is out while i_h is 8x + 1 to 8x + 8.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_line
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Raster (s32x_raster)                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [11:0]   i_h,                  // Master clock in the line, 0-3419
    input  wire  [ 8:0]   i_v,                  // Line, 0-261
    //------------------------------------------//---------------------------------------
    // Registers                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 1:0]   i_mode,               // M1, M0
    input  wire           i_pri,                // PRI
    input  wire           i_sft,                // SFT
    //------------------------------------------//---------------------------------------
    // Memories                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [15:0]   o_fb_adr,             // Word address in the buffer on show
    input  wire  [15:0]   i_fb_dat,
    output logic          o_pal_use,            // This line's mode needs the palette
    output logic [ 7:0]   o_pal_adr,            // Palette code
    input  wire  [15:0]   i_pal_dat,
    //------------------------------------------//---------------------------------------
    // Picture                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_on,                 // A dot of the 32X's picture
    output logic          o_pri,                // PRI for it
    output logic [15:0]   o_dot                 // {through, B, G, R}
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [ 1:0] BLANK   = 2'd0, PACKED = 2'd1, DIRECT = 2'd2;
    localparam logic [11:0] H_SHOWN = 12'd2560;
    localparam logic [11:0] H_LATCH = H_SHOWN + 12'd668;
    localparam logic [11:0] H_BASE  = H_LATCH + 12'd12; // The line's address is there
    localparam logic [11:0] H_FIRST = H_BASE  + 12'd12; // Its first word
    localparam logic [11:0] H_SHIFT = H_FIRST + 12'd12; // Its second
    localparam logic [ 8:0] V_LAST  = 9'd261;
    localparam logic [ 8:0] V_SHOWN = 9'd224;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 1:0]  r_mode;                       // For this line, from the latch on
    logic         r_pri;
    logic         r_sft;
    logic         r_shown;                      // It is one of the picture's lines
    logic [15:0]  r_word;                       // The word that holds the next dot
    logic [ 7:0]  r_run;                        // Dots of a run after the next one
    logic         r_low;                        // Packed pixel: the next dot is the low byte

    // Combinational signals
    logic [ 8:0]  c_next_v;
    logic         c_dot;                        // A dot goes out
    logic         c_step;                       // Go to the dot after it
    logic         c_load;                       // ... which is in the next word

    assign c_next_v  = (i_v == V_LAST) ? 9'd0 : i_v + 9'd1;
    assign c_dot     = (i_h < H_SHOWN) && (i_h[2:0] == 3'd0);
    assign c_step    = c_dot || ((i_h == H_SHIFT) && r_sft);

    always_comb begin : LOAD
        case (r_mode)
            PACKED:  c_load = r_low;
            DIRECT:  c_load = 1'b1;
            default: c_load = (r_run == 8'd0);
        endcase
    end : LOAD

    //-----------------------------------------------------------------------------------
    // Settings, held for a line
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : LATCH
        if (!i_rst_n) begin
            r_mode  <= BLANK;
            r_pri   <= 1'b0;
            r_sft   <= 1'b0;
            r_shown <= 1'b0;
        end
        else if (i_h == H_LATCH) begin
            r_mode  <= i_mode;
            r_pri   <= i_pri;
            r_sft   <= i_sft && (i_mode == PACKED);
            r_shown <= (c_next_v < V_SHOWN);
        end
        else if ((i_h == H_BASE) && (i_fb_dat[7:0] == 8'hFF))
            r_sft   <= 1'b0;
    end : LATCH

    //-----------------------------------------------------------------------------------
    // The line's words
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : WORDS
        if (i_h == H_LATCH)
            o_fb_adr <= {8'd0, c_next_v[7:0]};
        else if (i_h == H_BASE)
            o_fb_adr <= i_fb_dat;
        else if ((i_h == H_FIRST) || (c_step && c_load)) begin
            o_fb_adr <= o_fb_adr + 16'd1;
            r_word   <= i_fb_dat;
            r_run    <= i_fb_dat[15:8];
            r_low    <= 1'b0;
        end
        else if (c_step) begin
            r_run    <= r_run - 8'd1;
            r_low    <= 1'b1;
        end
    end : WORDS

    //-----------------------------------------------------------------------------------
    // Dots
    //-----------------------------------------------------------------------------------
    assign o_pal_use = r_shown && r_mode[0];    // Modes 1 and 3
    assign o_pal_adr = ((r_mode == PACKED) && !r_low) ? r_word[15:8] : r_word[7:0];

    always_ff @(posedge i_clk) begin : DOTS
        if (!i_rst_n) begin
            o_on  <= 1'b0;
            o_pri <= 1'b0;
            o_dot <= 16'd0;
        end
        else if (c_dot) begin
            o_on  <= r_shown && (r_mode != BLANK);
            o_pri <= r_pri;
            o_dot <= (r_mode == DIRECT) ? r_word : i_pal_dat;
        end
        else if (i_h == H_SHOWN)
            o_on  <= 1'b0;
    end : DOTS

endmodule : s32x_line
`default_nettype wire
