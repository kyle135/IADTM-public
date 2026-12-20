//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vga_doubler.sv
//  Module:      ss_vga_doubler
//  Description:
//      VDP2's picture (15.7 kHz, 320 or 352 dots, 224 or 240 lines) on a VGA monitor:
//      each line is stored and shown twice in the time of the next one (Saturn Gate 5,
//      iadtm_ip/units/consoles/ss/doc/SS_GATE5.md). No frame buffer.
//
//      A line of the console is 3,640 or 3,641 fabric clocks in both dot clocks, so a
//      VGA line is 1,820 (31.45 kHz) and a frame 526 lines (59.8 Hz): the timing of
//      640 x 480 at 60 Hz. VDP2's horizontal sync starts each pair of lines. In fabric
//      clocks from the start of a VGA line (as 640 x 480's 96 + 48 + 640 + 16 at
//      25.175 MHz):
//        0    - 217    horizontal sync, low
//        327  - 1782   the 640 dots' time, the picture in its middle: four clocks a dot,
//                      1,408 for 352 dots and 1,280 for 320
//      The vertical sync, low, is VDP2's (three lines, so six here).
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vga_doubler
(   input  wire           i_clk,                // Fabric clock (57.2327 MHz)
    input  wire           i_rst_n,              // Active-low synchronous reset
    // From VDP2
    input  wire           i_pix_ce,
    input  wire  [11:0]   i_rgb,                // {R, G, B}, the top 4 bits of each
    input  wire           i_hs,                 // Active high
    input  wire           i_vs,
    input  wire           i_de,
    // To the VGA port
    output logic [3:0]    o_r,
    output logic [3:0]    o_g,
    output logic [3:0]    o_b,
    output logic          o_hs,                 // Active low
    output logic          o_vs
);
    localparam int LINE  = 1820;
    localparam int HSYNC = 218;
    localparam int MID   = 327 + 728;           // the middle of the 640 dots' time

    // Storing: one half of the memory, the other is shown
    (* ram_style = "block" *) logic [11:0] r_mem [1024];
    logic        r_half;
    logic [8:0]  r_wx;                          // dots stored in this line
    logic        r_hs;
    wire         w_start = i_pix_ce && i_hs && !r_hs;

    // Showing
    logic [8:0]  r_width;                       // dots in the line shown; 0: a blank line
    logic [11:0] r_c;                           // clock in the VGA line
    logic        r_vs;
    logic        r_second;                      // the second showing
    logic [11:0] r_q;
    wire  [11:0] w_first = 12'(MID) - {2'd0, r_width, 1'b0};    // MID - 2 * width
    wire  [11:0] w_at    = r_c - w_first;
    wire         w_on    = (r_c >= w_first) && (w_at[11:2] < {1'b0, r_width});

    always_ff @(posedge i_clk) begin
        if (i_pix_ce && i_de && r_wx < 9'd352)
            r_mem[{r_half, r_wx}] <= i_rgb;
        r_q <= r_mem[{!r_half, w_at[10:2]}];
    end

    logic        r_on, r_hs1;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_half <= 1'b0; r_wx <= '0; r_hs <= 1'b0; r_width <= '0; r_c <= '0;
            r_vs <= 1'b0; r_second <= 1'b0; r_on <= 1'b0; r_hs1 <= 1'b0;
            o_hs <= 1'b1; o_vs <= 1'b1; {o_r, o_g, o_b} <= '0;
        end else begin
            if (i_pix_ce) begin
                r_hs <= i_hs;
                if (i_de && r_wx < 9'd352) r_wx <= r_wx + 9'd1;
            end
            if (w_start) begin                  // the line is complete: show it
                r_half   <= !r_half;
                r_width  <= r_wx;
                r_wx     <= '0;
                r_c      <= '0;
                r_second <= 1'b0;
                r_vs     <= i_vs;
            end else if (r_c == 12'(LINE - 1) && !r_second) begin
                r_c      <= '0;
                r_second <= 1'b1;
            end else if (r_c != 12'hFFF)
                r_c <= r_c + 12'd1;
            // one clock for the memory, one for the output
            r_on  <= w_on;
            r_hs1 <= (r_c < 12'(HSYNC));
            o_hs  <= !r_hs1;
            o_vs  <= !r_vs;
            {o_r, o_g, o_b} <= r_on ? r_q : 12'd0;
        end
    end
endmodule
`default_nettype wire
