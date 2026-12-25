//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// File:        hdmi.sv
// Module:      hdmi
// Description: HDMI/DVI transmitter — three TMDS channel encoders + 10:1 serialiser stub.
//              Each channel uses tmds_encoder from display/dvi (DVI 1.0 section 3.2.2,
//              transition minimisation plus a persistent running-disparity DC-balance
//              count; the unit's filelist pulls that single file in).
//              Blue carries {VSYNC, HSYNC} in the control tokens; green and red send the
//              CTL0-CTL3 = 0 control token (DVI mode: no data islands or guard bands).
//              The 10:1 serialiser is a technology stub — replace with
//              vendor OSERDESE2 / ALTLVDS_TX primitives for real hardware.
//
//              Supports: 640x480@60 Hz, 1280x720@60 Hz (parameterizable).
//              The TMDS outputs lag the pixel inputs by two pixel clocks (the encoder's output
//              register and, for a faster clock, its PIPELINE register).
//
// References:  DVI 1.0 specification, section 3.2.2 — TMDS encoding algorithm
//---------------------------------------------------------------------------------------
`default_nettype none
module hdmi
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int H_ACTIVE = 640,       // Horizontal active pixels
    parameter int H_FP     = 16,        // Horizontal front porch
    parameter int H_SYNC   = 96,        // Horizontal sync pulse width (active-low)
    parameter int H_BP     = 48,        // Horizontal back porch
    parameter int V_ACTIVE = 480,       // Vertical active lines
    parameter int V_FP     = 10,        // Vertical front porch
    parameter int V_SYNC   = 2,         // Vertical sync pulse width (active-low)
    parameter int V_BP     = 33         // Vertical back porch
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire        clk_pixel,       // Pixel clock (e.g. 25.175 MHz for 640x480)
    input  wire        clk_5x,          // 5x pixel clock for TMDS serialisation
    input  wire        rst_n,            // Reset (active-low)
    //----------------------------------//-----------------------------------------------
    // Pixel input                      // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire [7:0]  red_i,           // Red channel (8-bit)
    input  wire [7:0]  green_i,         // Green channel (8-bit)
    input  wire [7:0]  blue_i,          // Blue channel (8-bit)
    //----------------------------------//-----------------------------------------------
    // HDMI TMDS differential output    // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        tmds_clk_p,      // TMDS clock+ (pixel clock encoded)
    output wire        tmds_clk_n,      // TMDS clock-
    output wire [2:0]  tmds_data_p,     // TMDS data+  [2]=R [1]=G [0]=B
    output wire [2:0]  tmds_data_n      // TMDS data-
);

    //-----------------------------------------------------------------------------------
    // Sync counter
    //-----------------------------------------------------------------------------------
    wire [10:0] h_count, v_count;
    wire        h_sync, v_sync, h_blank, v_blank, active_video;

    vga_syn_counters #(
        .H_ACTIVE(H_ACTIVE), .H_FP(H_FP), .H_SYNC(H_SYNC), .H_BP(H_BP),
        .V_ACTIVE(V_ACTIVE), .V_FP(V_FP), .V_SYNC(V_SYNC), .V_BP(V_BP),
        .H_POL(1'b0), .V_POL(1'b0)
    ) u_counters (
        .i_clk(clk_pixel), .i_rst_n(rst_n),
        .o_h_count(h_count), .o_v_count(v_count),
        .o_h_sync(h_sync),   .o_v_sync(v_sync),
        .o_h_blank(h_blank), .o_v_blank(v_blank),
        .o_active_video(active_video)
    );

    //-----------------------------------------------------------------------------------
    // Encode all three channels (DVI: blue = channel 0, green = channel 1, red = channel 2)
    //-----------------------------------------------------------------------------------
    wire [9:0] tmds_red, tmds_green, tmds_blue;

    tmds_encoder #(.PIPELINE(1'b1)) u_enc_blue
    (   .clk   ( clk_pixel    ),
        .rst_n ( rst_n        ),
        .data  ( blue_i       ),
        .c0    ( h_sync       ),
        .c1    ( v_sync       ),
        .de    ( active_video ),
        .tmds  ( tmds_blue    ));

    tmds_encoder #(.PIPELINE(1'b1)) u_enc_green
    (   .clk   ( clk_pixel    ),
        .rst_n ( rst_n        ),
        .data  ( green_i      ),
        .c0    ( 1'b0         ),
        .c1    ( 1'b0         ),
        .de    ( active_video ),
        .tmds  ( tmds_green   ));

    tmds_encoder #(.PIPELINE(1'b1)) u_enc_red
    (   .clk   ( clk_pixel    ),
        .rst_n ( rst_n        ),
        .data  ( red_i        ),
        .c0    ( 1'b0         ),
        .c1    ( 1'b0         ),
        .de    ( active_video ),
        .tmds  ( tmds_red     ));

    //-----------------------------------------------------------------------------------
    // 10:1 Serialiser — STUB (replace with OSERDESE2 / ALTLVDS_TX for synthesis)
    //-----------------------------------------------------------------------------------
    // In simulation, drive parallel data directly as pseudo-serial.
    // Bit 0 of the TMDS word drives p; complement drives n.
    assign tmds_clk_p  =  clk_pixel;
    assign tmds_clk_n  = ~clk_pixel;
    assign tmds_data_p = {tmds_red[0], tmds_green[0], tmds_blue[0]};
    assign tmds_data_n = ~tmds_data_p;

endmodule : hdmi
`default_nettype wire
