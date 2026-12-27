//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_dvi_out.sv
//  Module:      qk7_dvi_out
//  Description:
//      A picture with its own syncs on the Sipeed PMOD DVI in J11: three tmds_encoder and
//      four dvi_serializer (iadtm_ip display/dvi, SERIES7: ODDR outputs), as dvi_tx has
//      them, but with the timing from outside. Channel 0 (blue) carries the syncs.
//      i_clk_5x is five times i_clk from the same MMCM.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_dvi_out
(   //------------------------------------------//---------------------------------------
    // Clocks and reset                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] Pixel clock (25 MHz or a little more)
    input  wire           i_clk_5x,             // [CLK] Five times it
    input  wire           i_rst_n,              // Active low, on i_clk
    //------------------------------------------//---------------------------------------
    // Picture (i_clk)                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [23:0]   i_rgb,                // {R, G, B}
    input  wire           i_hsync,              // Active low
    input  wire           i_vsync,              // Active low
    input  wire           i_de,
    //------------------------------------------//---------------------------------------
    // TMDS: two LVCMOS33 wires a pair          // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_tmds_clk_p,
    output wire           o_tmds_clk_n,
    output wire  [2:0]    o_tmds_d_p,           // [2] red, [1] green, [0] blue
    output wire  [2:0]    o_tmds_d_n
);

    wire  [9:0]           w_word [3];
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_rst5_n = 2'b00;
    always_ff @(posedge i_clk_5x) r_rst5_n <= {r_rst5_n[0], i_rst_n};

    for (genvar c = 0; c < 3; c++) begin : g_ch
        tmds_encoder #( .PIPELINE ( 1'b1 ) ) u_enc
        (   .clk   ( i_clk ), .rst_n ( i_rst_n ), .data ( i_rgb[8*c +: 8] ),
            .c0    ( (c == 0) ? i_hsync : 1'b0 ), .c1 ( (c == 0) ? i_vsync : 1'b0 ),
            .de    ( i_de  ), .tmds  ( w_word[c] ));
        dvi_serializer #( .TECHNOLOGY ( "SERIES7" ) ) u_ser
        (   .clk_pixel    ( i_clk         ), .clk_5x       ( i_clk_5x      ),
            .rst_n        ( r_rst5_n[1]   ), .tmds_word    ( w_word[c]     ),
            .serial_out   ( o_tmds_d_p[c] ), .serial_out_n ( o_tmds_d_n[c] ));
    end

    dvi_serializer #( .TECHNOLOGY ( "SERIES7" ) ) u_ser_clk
    (   .clk_pixel    ( i_clk         ), .clk_5x       ( i_clk_5x      ),
        .rst_n        ( r_rst5_n[1]   ), .tmds_word    ( 10'b0000011111 ),
        .serial_out   ( o_tmds_clk_p  ), .serial_out_n ( o_tmds_clk_n  ));

endmodule : qk7_dvi_out
`default_nettype wire
