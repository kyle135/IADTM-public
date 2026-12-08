//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        ch7301c_dvi_tx.sv
// Module:      ch7301c_dvi_tx
// Description: Top-level driver for a board with a Chrontel CH7301C DVI
//              transmitter chip fed by a 12-bit DDR RGB666 parallel bus
//              (e.g. ML505's on-board DVI connector - see this unit's
//              README for why that board does NOT take raw TMDS from the
//              FPGA, unlike display/dvi's dvi_tx).
//
//              Combines: video timing (reuses display/vga's
//              vga_syn_counters), the parallel/DDR video interface
//              (ch7301c_video_if), and the one-shot I2C power-up/mode
//              register sequence (ch7301c_init) the chip requires before
//              it produces any usable output.
//
//              i_start_init should be pulsed once after reset (or tied to
//              a synchronized power-on-reset release) to bring the chip up;
//              o_init_done/o_init_bus_err report the result.
//---------------------------------------------------------------------------------------
`default_nettype none
module ch7301c_dvi_tx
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
    parameter     TECHNOLOGY = "GENERIC" // "GENERIC" (verified, portable) or "VIRTEX5"
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire        clk_pixel,        // Pixel clock (e.g. 25.175 MHz for 640x480)
    input  wire        rst_n,            // Reset (active-low)
    //----------------------------------//-----------------------------------------------
    // Pixel input                      // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire [5:0]  red_i,            // Red channel (6-bit)
    input  wire [5:0]  green_i,          // Green channel (6-bit)
    input  wire [5:0]  blue_i,           // Blue channel (6-bit)
    //----------------------------------//-----------------------------------------------
    // I2C init control                 // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire        i_start_init,     // 1-cycle pulse: run the CH7301C power-up sequence
    output wire        o_init_done,      // 1 = CH7301C configured and ready
    output wire        o_init_bus_err,   // I2C bus error during init
    //----------------------------------//-----------------------------------------------
    // CH7301C parallel interface       // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        dvi_clk_p,        // Differential pixel clock+
    output wire        dvi_clk_n,        // Differential pixel clock-
    output wire [11:0] dvi_data,         // 12-bit DDR video data bus
    output wire        dvi_hsync,        // HSync to the chip
    output wire        dvi_vsync,        // VSync to the chip
    output wire        dvi_de,           // DataEnable to the chip
    //----------------------------------//-----------------------------------------------
    // Timing (for an optional caller-side test-pattern generator)  // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire [10:0] h_count,          // Horizontal pixel counter
    output wire [10:0] v_count,          // Vertical line counter
    output wire        active_video,     // 1 = within the active display area
    //----------------------------------//-----------------------------------------------
    // CH7301C I2C control bus          // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        dvi_scl_oen,      // SCL drive (0 = pull low, 1 = release)
    input  wire        dvi_scl_in,       // SCL bus value
    output wire        dvi_sda_oen,      // SDA drive (0 = pull low, 1 = release)
    input  wire        dvi_sda_in        // SDA bus value
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire        w_h_sync, w_v_sync;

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
        .o_h_count           ( h_count          ), // [11] Horizontal pixel counter
        .o_v_count            ( v_count          ), // [11] Vertical line counter
        .o_h_sync            ( w_h_sync         ), // [ 1] Horizontal sync
        .o_v_sync            ( w_v_sync         ), // [ 1] Vertical sync
        .o_h_blank           (                  ), // [ 1] Horizontal blanking (unused)
        .o_v_blank           (                  ), // [ 1] Vertical blanking (unused)
        .o_active_video      ( active_video     ));// [ 1] Active display area indicator

    ch7301c_video_if
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .TECHNOLOGY          ( TECHNOLOGY       )) // "GENERIC" or "VIRTEX5"
    u_video_if                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .clk_pixel           ( clk_pixel        ), // [ 1] Pixel clock
        .rst_n               ( rst_n            ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // Video input                             // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .red_i               ( red_i            ), // [ 6] Red channel
        .green_i             ( green_i          ), // [ 6] Green channel
        .blue_i              ( blue_i           ), // [ 6] Blue channel
        .hsync_i             ( w_h_sync         ), // [ 1] Horizontal sync
        .vsync_i             ( w_v_sync         ), // [ 1] Vertical sync
        .de_i                ( active_video     ), // [ 1] Data enable
        //-----------------------------------------//------------------------------------
        // CH7301C parallel interface              // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .dvi_clk_p           ( dvi_clk_p        ), // [ 1] Differential pixel clock+
        .dvi_clk_n           ( dvi_clk_n        ), // [ 1] Differential pixel clock-
        .dvi_data            ( dvi_data         ), // [12] DDR video data bus
        .dvi_hsync           ( dvi_hsync        ), // [ 1] HSync to the chip
        .dvi_vsync           ( dvi_vsync        ), // [ 1] VSync to the chip
        .dvi_de              ( dvi_de           ));// [ 1] DataEnable to the chip

    ch7301c_init u_init                            //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk               ( clk_pixel        ), // [ 1] System clock
        .i_rst_n             ( rst_n            ), // [ 1] Active-low asynchronous reset
        //-----------------------------------------//------------------------------------
        // Control                                 // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_start             ( i_start_init     ), // [ 1] Run the init sequence
        .o_done              ( o_init_done      ), // [ 1] Sequence complete
        .o_bus_err           ( o_init_bus_err   ), // [ 1] I2C bus error during init
        //-----------------------------------------//------------------------------------
        // I2C Bus                                 // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_scl_oen           ( dvi_scl_oen      ), // [ 1] SCL drive
        .i_scl_in            ( dvi_scl_in       ), // [ 1] SCL bus value
        .o_sda_oen           ( dvi_sda_oen      ), // [ 1] SDA drive
        .i_sda_in            ( dvi_sda_in       ));// [ 1] SDA bus value

endmodule : ch7301c_dvi_tx
`default_nettype wire
