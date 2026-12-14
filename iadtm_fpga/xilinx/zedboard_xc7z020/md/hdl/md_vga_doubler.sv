//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_vga_doubler.sv
//  Module:      md_vga_doubler
//  Description:
//      Line doubler for md's 15.7 kHz picture: each line is stored as it is drawn and
//      shown twice during the next one, so a VGA monitor sees 31.4 kHz and 524 lines at
//      59.92 Hz (close to 640 x 480 at 60 Hz).
//
//      Input: md's video, on the master clock. A line is 3,420 clocks in both H32 and
//      H40. The pixels are taken at o_pix_ce while o_de (256 in H32, 320 in H40) into one
//      of two line buffers; at each horizontal sync's falling edge the buffers swap.
//
//      Output: two lines of OUT_LINE = 1,710 clocks per input line, the first starting at
//      the input's sync. Each has a sync of OUT_SYNC clocks, then the stored line over
//      1,280 clocks starting at OUT_ACT: a pixel every 4 clocks in H40 and every 5 in
//      H32, so both modes fill the same width. Lines that had no picture (blanking) are
//      black. Vertical sync is md's, taken at each output line's start (3 input lines:
//      6 output lines). Syncs are active low. Outputs are registered and line up.
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`default_nettype none
module md_vga_doubler
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int OUT_LINE = 1710,              // Clocks an output line (half an input line)
    parameter int OUT_SYNC = 204,               // Horizontal sync (3.8 us)
    parameter int OUT_ACT  = 306                // First picture clock (back porch 1.9 us)
)
(   //------------------------------------------//---------------------------------------
    // Input from md                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_pix_ce,             // Pixel clock enable
    input  wire           i_hsync_n,
    input  wire           i_vsync_n,
    input  wire           i_de,                 // Picture area
    input  wire           i_h40,                // 1: 320 pixels, 0: 256
    input  wire  [3:0]    i_r,
    input  wire  [3:0]    i_g,
    input  wire  [3:0]    i_b,
    //------------------------------------------//---------------------------------------
    // VGA                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_hsync_n,
    output logic          o_vsync_n,
    output logic          o_de,
    output logic [3:0]    o_r,
    output logic [3:0]    o_g,
    output logic [3:0]    o_b,
    output logic          o_frame               // Pulse: the output's vertical sync began
);

    localparam int CW = $clog2(OUT_LINE);

    //-----------------------------------------------------------------------------------
    // Line buffers: {buffer, x}
    //-----------------------------------------------------------------------------------
    logic [11:0]          r_buf [0:1023];
    logic                 r_wsel;               // Buffer being written
    logic [8:0]           r_wx;
    logic                 r_line_de;            // The line being written has a picture
    logic                 r_show_de;            // The line being shown has one
    logic                 r_show_h40;
    logic                 r_line_h40;
    logic                 r_hs_q;

    wire                  w_hs_fall = r_hs_q && !i_hsync_n;

    always_ff @(posedge i_clk) begin : WRITE
        r_hs_q <= i_hsync_n;
        if (i_pix_ce && i_de) begin
            r_buf[{r_wsel, r_wx}] <= {i_r, i_g, i_b};
            r_wx      <= r_wx + 9'd1;
            r_line_de <= 1'b1;
            r_line_h40 <= i_h40;
        end
        if (!i_rst_n) begin
            r_wsel    <= 1'b0;
            r_wx      <= '0;
            r_line_de <= 1'b0;
            r_show_de <= 1'b0;
            r_show_h40 <= 1'b1;
        end
        else if (w_hs_fall) begin
            r_wsel     <= !r_wsel;
            r_wx       <= '0;
            r_line_de  <= 1'b0;
            r_show_de  <= r_line_de;
            r_show_h40 <= r_line_h40;
        end
    end : WRITE

    //-----------------------------------------------------------------------------------
    // Output timing
    //-----------------------------------------------------------------------------------
    logic [CW-1:0]        r_ox;                 // Clock in the output line
    logic [2:0]           r_sub;                // Clocks into this pixel
    logic [8:0]           r_rx;                 // Pixel shown
    logic                 r_vs_line;            // Vertical sync for this output line
    logic                 r_vs_q;

    wire                  w_act = (r_ox >= CW'(OUT_ACT)) && (r_ox < CW'(OUT_ACT + 1280));
    wire  [2:0]           w_sub_last = r_show_h40 ? 3'd3 : 3'd4;

    always_ff @(posedge i_clk) begin : TIMING
        if (!i_rst_n || w_hs_fall || r_ox == CW'(OUT_LINE - 1)) begin
            r_ox      <= '0;
            r_vs_line <= i_vsync_n;
        end
        else
            r_ox <= r_ox + 1'b1;
        if (!w_act) begin
            r_sub <= '0;
            r_rx  <= '0;
        end
        else if (r_sub == w_sub_last) begin
            r_sub <= '0;
            r_rx  <= r_rx + 9'd1;
        end
        else
            r_sub <= r_sub + 3'd1;
    end : TIMING

    // Two stages: the buffer read, then the outputs
    logic [11:0]          r_pix;
    logic                 r_act_q, r_hs_n_q, r_vs_n_q;

    always_ff @(posedge i_clk) begin : OUTPUT
        r_pix    <= r_buf[{!r_wsel, r_rx}];
        r_act_q  <= w_act && r_show_de;
        r_hs_n_q <= !(r_ox < CW'(OUT_SYNC));
        r_vs_n_q <= r_vs_line;

        o_hsync_n <= r_hs_n_q;
        o_vsync_n <= r_vs_n_q;
        o_de      <= r_act_q;
        {o_r, o_g, o_b} <= r_act_q ? r_pix : 12'h000;
        r_vs_q    <= r_vs_n_q;
        o_frame   <= r_vs_q && !r_vs_n_q;
    end : OUTPUT

endmodule : md_vga_doubler
`default_nettype wire
