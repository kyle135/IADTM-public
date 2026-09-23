//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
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
    parameter     TECHNOLOGY = "GENERIC" // "GENERIC" (verified, portable) or "VIRTEX5" (unverified, see dvi_serializer.sv)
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
    wire [10:0] w_h_count, w_v_count; // unused, required by vga_syn_counters' port list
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
        .o_h_count           ( w_h_count        ), // [11] Horizontal pixel counter (unused)
        .o_v_count            ( w_v_count        ), // [11] Vertical line counter (unused)
        .o_h_sync            ( w_h_sync         ), // [ 1] Horizontal sync
        .o_v_sync            ( w_v_sync         ), // [ 1] Vertical sync
        .o_h_blank           (                  ), // [ 1] Horizontal blanking (unused)
        .o_v_blank           (                  ), // [ 1] Vertical blanking (unused)
        .o_active_video      ( w_active_video   ));// [ 1] Active display area indicator

    // Channel 2 (Red): control bits fixed 0,0 per DVI 1.0 table 3-2.
    tmds_encoder u_tmds_red
    (   .clk  ( clk_pixel ), .rst_n ( rst_n ),
        .data ( red_i     ), .c0 ( 1'b0 ), .c1 ( 1'b0 ), .de ( w_active_video ),
        .tmds ( w_tmds_red ));

    // Channel 1 (Green): control bits fixed 0,0 per DVI 1.0 table 3-2.
    tmds_encoder u_tmds_green
    (   .clk  ( clk_pixel ), .rst_n ( rst_n ),
        .data ( green_i   ), .c0 ( 1'b0 ), .c1 ( 1'b0 ), .de ( w_active_video ),
        .tmds ( w_tmds_green ));

    // Channel 0 (Blue): carries HSYNC (c0) and VSYNC (c1) per DVI 1.0 table 3-2.
    tmds_encoder u_tmds_blue
    (   .clk  ( clk_pixel ), .rst_n ( rst_n ),
        .data ( blue_i    ), .c0 ( w_h_sync ), .c1 ( w_v_sync ), .de ( w_active_video ),
        .tmds ( w_tmds_blue ));

    dvi_serializer #( .TECHNOLOGY ( TECHNOLOGY ) ) u_ser_red
    (   .clk_pixel ( clk_pixel ), .clk_5x ( clk_5x ), .rst_n ( rst_n ),
        .tmds_word ( w_tmds_red ), .serial_out ( w_ser_red ) );

    dvi_serializer #( .TECHNOLOGY ( TECHNOLOGY ) ) u_ser_green
    (   .clk_pixel ( clk_pixel ), .clk_5x ( clk_5x ), .rst_n ( rst_n ),
        .tmds_word ( w_tmds_green ), .serial_out ( w_ser_green ) );

    dvi_serializer #( .TECHNOLOGY ( TECHNOLOGY ) ) u_ser_blue
    (   .clk_pixel ( clk_pixel ), .clk_5x ( clk_5x ), .rst_n ( rst_n ),
        .tmds_word ( w_tmds_blue ), .serial_out ( w_ser_blue ) );

    dvi_serializer #( .TECHNOLOGY ( TECHNOLOGY ) ) u_ser_clk
    (   .clk_pixel ( clk_pixel ), .clk_5x ( clk_5x ), .rst_n ( rst_n ),
        .tmds_word ( CLOCK_PATTERN ), .serial_out ( w_ser_clk ) );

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
        else begin : GEN_GENERIC_PSEUDO_DIFF
            // Portable fallback: complementary single-ended pair, not a true
            // differential driver. Real boards should use TECHNOLOGY=VIRTEX5
            // (or add another technology branch with the target's differential
            // output primitive) rather than relying on this for an actual
            // physical DVI/HDMI connector.
            assign tmds_clk_p     = w_ser_clk;
            assign tmds_clk_n     = ~w_ser_clk;
            assign tmds_data_p[0] = w_ser_blue;
            assign tmds_data_n[0] = ~w_ser_blue;
            assign tmds_data_p[1] = w_ser_green;
            assign tmds_data_n[1] = ~w_ser_green;
            assign tmds_data_p[2] = w_ser_red;
            assign tmds_data_n[2] = ~w_ser_red;
        end
    endgenerate

endmodule : dvi_tx
`default_nettype wire
