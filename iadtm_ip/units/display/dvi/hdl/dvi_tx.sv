//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// File:        dvi_tx.sv
// Module:      dvi_tx
// Description: Single-link DVI-D transmitter: video timing generator (reuses
//              display/vga's vga_syn_counters) + 3 real TMDS encoders (with
//              running-disparity DC-balance, see tmds_encoder.sv) + a real
//              10:1 serializer per channel (see dvi_serializer.sv) + the
//              fixed clock-channel training pattern, driving differential
//              TMDS outputs.
//
//              Channel/control-bit assignment per DVI 1.0 table 3-2: only
//              TMDS channel 0 (Blue) carries HSYNC/VSYNC during control
//              periods; channels 1 (Green) and 2 (Red) carry fixed 0,0. The
//              existing display/hdmi unit feeds h_sync/v_sync into all three
//              channels identically, which is not spec-correct - fixed here.
//
//              Pixel position: pixel_x_o / pixel_y_o / pixel_de_o give the
//              raster position the timing generator is at. The colour for
//              that pixel is expected on red_i/green_i/blue_i PIXEL_LATENCY
//              clk_pixel cycles later (0: combinational from x/y; 1, the
//              default: one register stage, and so on); sync and DE are
//              delayed by the same amount inside, so they stay aligned.
//              ENCODER_PIPELINE = 1 makes all three TMDS words one clk_pixel
//              cycle later, colour, sync and DE alike.
//
//              clk_5x must be a real 5x clk_pixel (e.g. via a PLL/DCM/MMCM
//              external to this module - not generated here, since that is
//              inherently technology-specific).
//---------------------------------------------------------------------------------------
`default_nettype none
module dvi_tx
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int H_ACTIVE   = 640,     // Horizontal active pixels
    parameter int H_FP       = 16,      // Horizontal front porch
    parameter int H_SYNC     = 96,      // Horizontal sync pulse width
    parameter int H_BP       = 48,      // Horizontal back porch
    parameter int V_ACTIVE   = 480,     // Vertical active lines
    parameter int V_FP       = 10,      // Vertical front porch
    parameter int V_SYNC     = 2,       // Vertical sync pulse width
    parameter int V_BP       = 33,      // Vertical back porch
    parameter int PIXEL_LATENCY = 1,    // clk_pixel cycles from pixel_x/y_o to red/green/blue_i
    parameter bit ENCODER_PIPELINE = 1'b0, // 1 = two-clock TMDS encoders, for a faster clk_pixel
    parameter     TECHNOLOGY = "GENERIC" // "GENERIC" (portable), "SERIES7" (ODDR outputs) or "VIRTEX5" (OSERDES pair)
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire        clk_pixel,       // Pixel clock (e.g. 25.175 MHz for 640x480)
    input  wire        clk_5x,          // 5x pixel clock for TMDS serialization
    input  wire        rst_n,           // Reset (active-low)
    //----------------------------------//-----------------------------------------------
    // Pixel input                      // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire [7:0]  red_i,           // Red channel (8-bit)
    input  wire [7:0]  green_i,         // Green channel (8-bit)
    input  wire [7:0]  blue_i,          // Blue channel (8-bit)
    //----------------------------------//-----------------------------------------------
    // Pixel position                   // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire [10:0] pixel_x_o,       // Horizontal position (0..H_TOTAL-1)
    output wire [10:0] pixel_y_o,       // Vertical position (0..V_TOTAL-1)
    output wire        pixel_de_o,      // pixel_x/y_o is inside the active area
    //----------------------------------//-----------------------------------------------
    // DVI-D TMDS differential output   // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        tmds_clk_p,      // TMDS clock+ (fixed 10-bit training pattern)
    output wire        tmds_clk_n,      // TMDS clock-
    output wire [2:0]  tmds_data_p,     // TMDS data+  [2]=R [1]=G [0]=B
    output wire [2:0]  tmds_data_n      // TMDS data-
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire        w_h_sync, w_v_sync, w_active_video;
    wire [10:0] w_h_count, w_v_count;
    wire        w_hs, w_vs, w_de;     // Delayed to match the pixel pipeline
    wire        w_ser_red_n, w_ser_green_n, w_ser_blue_n, w_ser_clk_n;
    wire [9:0]  w_tmds_red, w_tmds_green, w_tmds_blue;
    wire        w_ser_red, w_ser_green, w_ser_blue, w_ser_clk;

    // Fixed clock-channel training pattern (DVI 1.0 s4.2.3): continuously
    // repeating 0000011111, sent through the same 10:1 serializer path as
    // the data channels - not TMDS-encoded (it is not pixel data).
    localparam [9:0] CLOCK_PATTERN = 10'b0000011111;

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    vga_syn_counters
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .H_ACTIVE            ( H_ACTIVE         ), // Horizontal active pixels
        .H_FP                ( H_FP             ), // Horizontal front porch
        .H_SYNC              ( H_SYNC           ), // Horizontal sync pulse width
        .H_BP                ( H_BP             ), // Horizontal back porch
        .V_ACTIVE            ( V_ACTIVE         ), // Vertical active lines
        .V_FP                ( V_FP             ), // Vertical front porch
        .V_SYNC              ( V_SYNC           ), // Vertical sync pulse width
        .V_BP                ( V_BP             ), // Vertical back porch
        .H_POL               ( 1'b0             ), // HSync active-low
        .V_POL               ( 1'b0             )) // VSync active-low
    u_timing                                       //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk               ( clk_pixel        ), // [ 1] Pixel clock
        .i_rst_n             ( rst_n            ), // [ 1] Active-low asynchronous reset
        //-----------------------------------------//------------------------------------
        // Outputs                                 // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_h_count           ( w_h_count        ), // [11] Horizontal pixel counter
        .o_v_count           ( w_v_count        ), // [11] Vertical line counter
        .o_h_sync            ( w_h_sync         ), // [ 1] Horizontal sync
        .o_v_sync            ( w_v_sync         ), // [ 1] Vertical sync
        .o_h_blank           (                  ), // [ 1] Horizontal blanking (unused)
        .o_v_blank           (                  ), // [ 1] Vertical blanking (unused)
        .o_active_video      ( w_active_video   ));// [ 1] Active display area indicator

    assign pixel_x_o  = w_h_count;
    assign pixel_y_o  = w_v_count;
    assign pixel_de_o = w_active_video;

    // Sync and DE delayed PIXEL_LATENCY cycles, to meet the colour for the same pixel
    generate
        if (PIXEL_LATENCY == 0) begin : GEN_NO_DELAY
            assign {w_hs, w_vs, w_de} = {w_h_sync, w_v_sync, w_active_video};
        end
        else begin : GEN_DELAY
            reg [2:0] r_ctl [0:PIXEL_LATENCY-1];
            always @(posedge clk_pixel or negedge rst_n) begin
                if (!rst_n) begin
                    for (int k = 0; k < PIXEL_LATENCY; k++) r_ctl[k] <= 3'b110; // syncs idle (active-low)
                end
                else begin
                    r_ctl[0] <= {w_h_sync, w_v_sync, w_active_video};
                    for (int k = 1; k < PIXEL_LATENCY; k++) r_ctl[k] <= r_ctl[k-1];
                end
            end
            assign {w_hs, w_vs, w_de} = r_ctl[PIXEL_LATENCY-1];
        end
    endgenerate

    // Channel 2 (Red): control bits fixed 0,0 per DVI 1.0 table 3-2.
    tmds_encoder #( .PIPELINE ( ENCODER_PIPELINE ) ) u_tmds_red
    (   .clk  ( clk_pixel ), .rst_n ( rst_n ),
        .data ( red_i     ), .c0 ( 1'b0 ), .c1 ( 1'b0 ), .de ( w_de ),
        .tmds ( w_tmds_red ));

    // Channel 1 (Green): control bits fixed 0,0 per DVI 1.0 table 3-2.
    tmds_encoder #( .PIPELINE ( ENCODER_PIPELINE ) ) u_tmds_green
    (   .clk  ( clk_pixel ), .rst_n ( rst_n ),
        .data ( green_i   ), .c0 ( 1'b0 ), .c1 ( 1'b0 ), .de ( w_de ),
        .tmds ( w_tmds_green ));

    // Channel 0 (Blue): carries HSYNC (c0) and VSYNC (c1) per DVI 1.0 table 3-2.
    tmds_encoder #( .PIPELINE ( ENCODER_PIPELINE ) ) u_tmds_blue
    (   .clk  ( clk_pixel ), .rst_n ( rst_n ),
        .data ( blue_i    ), .c0 ( w_hs ), .c1 ( w_vs ), .de ( w_de ),
        .tmds ( w_tmds_blue ));

    dvi_serializer #( .TECHNOLOGY ( TECHNOLOGY ) ) u_ser_red
    (   .clk_pixel ( clk_pixel ), .clk_5x ( clk_5x ), .rst_n ( rst_n ),
        .tmds_word ( w_tmds_red ), .serial_out ( w_ser_red ), .serial_out_n ( w_ser_red_n ) );

    dvi_serializer #( .TECHNOLOGY ( TECHNOLOGY ) ) u_ser_green
    (   .clk_pixel ( clk_pixel ), .clk_5x ( clk_5x ), .rst_n ( rst_n ),
        .tmds_word ( w_tmds_green ), .serial_out ( w_ser_green ), .serial_out_n ( w_ser_green_n ) );

    dvi_serializer #( .TECHNOLOGY ( TECHNOLOGY ) ) u_ser_blue
    (   .clk_pixel ( clk_pixel ), .clk_5x ( clk_5x ), .rst_n ( rst_n ),
        .tmds_word ( w_tmds_blue ), .serial_out ( w_ser_blue ), .serial_out_n ( w_ser_blue_n ) );

    dvi_serializer #( .TECHNOLOGY ( TECHNOLOGY ) ) u_ser_clk
    (   .clk_pixel ( clk_pixel ), .clk_5x ( clk_5x ), .rst_n ( rst_n ),
        .tmds_word ( CLOCK_PATTERN ), .serial_out ( w_ser_clk ), .serial_out_n ( w_ser_clk_n ) );

    //-----------------------------------------------------------------------------------
    // Differential output buffering
    //-----------------------------------------------------------------------------------
    generate
        if (TECHNOLOGY == "VIRTEX5") begin : GEN_VIRTEX5_OBUFDS
            OBUFDS u_obufds_clk   (.O(tmds_clk_p),    .OB(tmds_clk_n),    .I(w_ser_clk));
            OBUFDS u_obufds_data0 (.O(tmds_data_p[0]), .OB(tmds_data_n[0]), .I(w_ser_blue));
            OBUFDS u_obufds_data1 (.O(tmds_data_p[1]), .OB(tmds_data_n[1]), .I(w_ser_green));
            OBUFDS u_obufds_data2 (.O(tmds_data_p[2]), .OB(tmds_data_n[2]), .I(w_ser_red));
        end
        else if (TECHNOLOGY == "SERIES7") begin : GEN_SERIES7_PSEUDO_DIFF
            // Pseudo-differential (two LVCMOS33 outputs per pair, as the Sipeed
            // PMOD DVI expects): each wire comes straight from its own ODDR in
            // dvi_serializer, so P and N switch together.
            assign tmds_clk_p     = w_ser_clk;
            assign tmds_clk_n     = w_ser_clk_n;
            assign tmds_data_p[0] = w_ser_blue;
            assign tmds_data_n[0] = w_ser_blue_n;
            assign tmds_data_p[1] = w_ser_green;
            assign tmds_data_n[1] = w_ser_green_n;
            assign tmds_data_p[2] = w_ser_red;
            assign tmds_data_n[2] = w_ser_red_n;
        end
        else begin : GEN_GENERIC_PSEUDO_DIFF
            // Portable fallback: complementary single-ended pair, not a true
            // differential driver. Real boards should use TECHNOLOGY=VIRTEX5
            // (or add another technology branch with the target's differential
            // output primitive) rather than relying on this for an actual
            // physical DVI/HDMI connector.
            assign tmds_clk_p     = w_ser_clk;
            assign tmds_clk_n     = w_ser_clk_n;
            assign tmds_data_p[0] = w_ser_blue;
            assign tmds_data_n[0] = w_ser_blue_n;
            assign tmds_data_p[1] = w_ser_green;
            assign tmds_data_n[1] = w_ser_green_n;
            assign tmds_data_p[2] = w_ser_red;
            assign tmds_data_n[2] = w_ser_red_n;
        end
    endgenerate

endmodule : dvi_tx
`default_nettype wire
