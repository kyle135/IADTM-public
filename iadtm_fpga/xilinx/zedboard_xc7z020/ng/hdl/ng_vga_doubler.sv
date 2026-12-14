//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_vga_doubler.sv
//  Module:      ng_vga_doubler
//  Description:
//      Line doubler for ng's 15.7 kHz picture (384 pixels a line, a pixel every 4 master
//      clocks: 1,536 clocks; 264 lines). Each line is stored as it is drawn (on the
//      master clock) and shown twice during the next on i_fclk (4 x the master clock):
//      VGA at 31.47 kHz, 528 lines, 59.6 Hz.
//
//      An output line is OUT_LINE = 3,072 fast clocks: sync for OUT_SYNC, then the 320
//      stored pixels from OUT_ACT, OUT_PIX clocks each (7: 2,240 clocks). The line buffer
//      swaps at each input horizontal sync's rising edge, which also restarts the output
//      line count. Vertical sync is ng's, taken at each output line's start. Lines
//      without picture are black. Syncs out are active low; colours are the top 4 bits.
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_vga_doubler
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int OUT_LINE = 3072,              // Fast clocks an output line
    parameter int OUT_SYNC = 368,               // Horizontal sync (3.8 us)
    parameter int OUT_ACT  = 552,               // First picture clock (back porch 1.9 us)
    parameter int OUT_PIX  = 7                  // Fast clocks a pixel
)
(   //------------------------------------------//---------------------------------------
    // Input from ng (master clock)             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_sclk,               // [CLK] Master clock
    input  wire           i_ce,                 // A new pixel
    input  wire           i_de,
    input  wire           i_hs,                 // Active high
    input  wire           i_vs,                 // Active high
    input  wire  [7:0]    i_r,
    input  wire  [7:0]    i_g,
    input  wire  [7:0]    i_b,
    //------------------------------------------//---------------------------------------
    // VGA (fast clock)                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_fclk,               // [CLK] 4 x the master clock
    output logic          o_hsync_n,
    output logic          o_vsync_n,
    output logic          o_de,
    output logic [3:0]    o_r,
    output logic [3:0]    o_g,
    output logic [3:0]    o_b,
    output logic          o_frame               // Pulse (fast clock): vertical sync began
);

    localparam int CW = $clog2(OUT_LINE);

    //-----------------------------------------------------------------------------------
    // Write side (master clock)
    //-----------------------------------------------------------------------------------
    logic [11:0]          r_buf [0:1023];
    logic                 r_wsel = 1'b0;
    logic [8:0]           r_wx;
    logic                 r_line_de, r_show_de;
    logic                 r_hs_q;

    always_ff @(posedge i_sclk) begin : WRITE
        r_hs_q <= i_hs;
        if (i_ce && i_de) begin
            r_buf[{r_wsel, r_wx}] <= {i_r[7:4], i_g[7:4], i_b[7:4]};
            r_wx      <= r_wx + 9'd1;
            r_line_de <= 1'b1;
        end
        if (i_hs && !r_hs_q) begin
            r_wsel    <= !r_wsel;
            r_wx      <= '0;
            r_line_de <= 1'b0;
            r_show_de <= r_line_de;
        end
    end : WRITE

    //-----------------------------------------------------------------------------------
    // Read side (fast clock)
    //-----------------------------------------------------------------------------------
    logic                 f_sel_q;              // r_wsel as seen here
    logic [CW-1:0]        f_ox;
    logic [2:0]           f_sub;
    logic [8:0]           f_rx;
    logic                 f_vs_line;
    wire                  w_swap = (f_sel_q != r_wsel);
    wire                  w_act  = (f_ox >= CW'(OUT_ACT)) && (f_ox < CW'(OUT_ACT + 320 * OUT_PIX));

    always_ff @(posedge i_fclk) begin : TIMING
        f_sel_q <= r_wsel;
        if (w_swap || f_ox == CW'(OUT_LINE - 1)) begin
            f_ox      <= '0;
            f_vs_line <= !i_vs;
        end
        else
            f_ox <= f_ox + 1'b1;
        if (!w_act) begin
            f_sub <= '0; f_rx <= '0;
        end
        else if (f_sub == 3'(OUT_PIX - 1)) begin
            f_sub <= '0; f_rx <= f_rx + 9'd1;
        end
        else
            f_sub <= f_sub + 3'd1;
    end : TIMING

    logic [11:0]          f_pix;
    logic                 f_act_q, f_hs_n_q, f_vs_n_q, f_vs_qq;
    always_ff @(posedge i_fclk) begin : OUTPUT
        f_pix    <= r_buf[{!f_sel_q, f_rx}];
        f_act_q  <= w_act && r_show_de;
        f_hs_n_q <= !(f_ox < CW'(OUT_SYNC));
        f_vs_n_q <= f_vs_line;

        o_hsync_n <= f_hs_n_q;
        o_vsync_n <= f_vs_n_q;
        o_de      <= f_act_q;
        {o_r, o_g, o_b} <= f_act_q ? f_pix : 12'h000;
        f_vs_qq   <= f_vs_n_q;
        o_frame   <= f_vs_qq && !f_vs_n_q;
    end : OUTPUT

endmodule : ng_vga_doubler
`default_nettype wire
