//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// File:        dvi_serializer_v5_top.sv
// Module:      dvi_serializer_v5_top
// Description: Synthesis top for `make virtex5_check` (VER-016): dvi_serializer with
//              TECHNOLOGY="VIRTEX5", built by XST, MAP and PAR for the ML505's
//              xc5vlx50t-1-ff1136, so that netgen's SIMPRIM netlist of the OSERDES
//              pair can be simulated against the same bench as the RTL. Only
//              serial_out leaves: OSERDES's OQ must drive its pad directly.
//---------------------------------------------------------------------------------------
`default_nettype none
module dvi_serializer_v5_top (
    input  wire       clk_pixel,
    input  wire       clk_5x,
    input  wire       rst_n,
    input  wire [9:0] tmds_word,
    output wire       serial_out
);
    wire w_unused_n;

    dvi_serializer #( .TECHNOLOGY ( "VIRTEX5" ) ) u_ser (
        .clk_pixel    ( clk_pixel  ),
        .clk_5x       ( clk_5x     ),
        .rst_n        ( rst_n      ),
        .tmds_word    ( tmds_word  ),
        .serial_out   ( serial_out ),
        .serial_out_n ( w_unused_n )
    );
endmodule : dvi_serializer_v5_top
`default_nettype wire
