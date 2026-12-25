//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// File:        dvi_tx_v5_top.sv
// Module:      dvi_tx_v5_top
// Description: Place-and-route top for `make virtex5_tx_par`: the whole dvi_tx with
//              TECHNOLOGY="VIRTEX5" (OSERDES serializers, OBUFDS pads) at its default
//              640x480 timing, built by XST, MAP, PAR and TRCE for the ML505's
//              xc5vlx50t-1-ff1136 with hvl/dvi_tx_v5_top.ucf (LVDS_25 pairs). The
//              colour comes from the pixel position, one register late
//              (PIXEL_LATENCY 1), so only the clocks, reset and the four TMDS pairs
//              are pins. A build check, not a board design: no pins are placed.
//              The colour is dvi_tx_tb's colour(x, y), so its receiver model checks
//              the post-route netlist (hvl/dvi_tx_v5_gate_tb.sv).
//---------------------------------------------------------------------------------------
`default_nettype none
module dvi_tx_v5_top (
    input  wire       clk_pixel,
    input  wire       clk_5x,
    input  wire       rst_n,
    output wire       tmds_clk_p,
    output wire       tmds_clk_n,
    output wire [2:0] tmds_data_p,
    output wire [2:0] tmds_data_n
);
    wire [10:0] w_x, w_y;
    reg  [23:0] r_rgb;

    always @(posedge clk_pixel) r_rgb <= {w_x[7:0], 8'(w_y * 16 + 3), w_x[7:0] ^ 8'(w_y << 4) ^ 8'hA5};

    dvi_tx #( .PIXEL_LATENCY ( 1 ), .TECHNOLOGY ( "VIRTEX5" ) ) u_tx (
        .clk_pixel   ( clk_pixel     ),
        .clk_5x      ( clk_5x        ),
        .rst_n       ( rst_n         ),
        .red_i       ( r_rgb[23:16]  ),
        .green_i     ( r_rgb[15:8]   ),
        .blue_i      ( r_rgb[7:0]    ),
        .pixel_x_o   ( w_x           ),
        .pixel_y_o   ( w_y           ),
        .pixel_de_o  (               ),
        .tmds_clk_p  ( tmds_clk_p    ),
        .tmds_clk_n  ( tmds_clk_n    ),
        .tmds_data_p ( tmds_data_p   ),
        .tmds_data_n ( tmds_data_n   )
    );
endmodule : dvi_tx_v5_top
`default_nettype wire
