//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        vga_controller.sv
//  Module:      vga_controller
//  Description:
//      VGA controller top. Integrates sync counter generation and a framebuffer
//      read path. Provides either framebuffer-driven pixel output or passthrough
//      RGB input output, selected by USE_FRAMEBUFFER.
//
//  Date:        2026-06-03
//---------------------------------------------------------------------------------------
`default_nettype none
module vga_controller
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int H_ACTIVE = 640,               // Horizontal active pixels
    parameter int H_FP = 16,                    // Horizontal front porch
    parameter int H_SYNC = 96,                  // Horizontal sync pulse width
    parameter int H_BP = 48,                    // Horizontal back porch
    parameter int V_ACTIVE = 480,               // Vertical active lines
    parameter int V_FP = 10,                    // Vertical front porch
    parameter int V_SYNC = 2,                   // Vertical sync pulse width
    parameter int V_BP = 33,                    // Vertical back porch
    parameter int MAX_W = 640,                  // Framebuffer width in pixels
    parameter int MAX_H = 480,                  // Framebuffer height in pixels
    parameter int MAX_WxH = MAX_W * MAX_H,      // Total pixels in frame
    // XST doesn't support $clog2; must equal ceil(log2(MAX_WxH)) (19 for the
    // 640x480 default). Update by hand if MAX_W/MAX_H ever change.
    parameter int FB_ADDR_W = 19,                // Framebuffer address width
    parameter int FB_DATA_W = 30,              // Framebuffer data width (10 bits per color)
    parameter bit USE_FRAMEBUFFER = 1'b1,       // 1: RAM source, 0: RGB passthrough
    parameter bit H_POL           = 1'b0,       // HSync polarity (0=active-low)
    parameter bit V_POL           = 1'b0        // VSync polarity (0=active-low)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                 i_clk,          // Pixel clock
    input  wire                 i_rst_n,         // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // RGB passthrough input                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [          9:0] i_red,          // Passthrough red channel
    input  wire [          9:0] i_green,        // Passthrough green channel
    input  wire [          9:0] i_blue,         // Passthrough blue channel
    output wire [          9:0] o_coord_x,      // Active pixel X coordinate
    output wire [          9:0] o_coord_y,      // Active pixel Y coordinate
    //------------------------------------------//---------------------------------------
    // Framebuffer write interface              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                 i_fb_wr_en,     // Framebuffer write enable
    input  wire [FB_ADDR_W-1:0] i_fb_wr_addr,   // Write address
    input  wire [FB_DATA_W-1:0] i_fb_wr_data,   // Write data {R,G,B}
    //------------------------------------------//---------------------------------------
    // VGA interface                            // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [          9:0] o_vga_r,        // VGA red output
    output wire [          9:0] o_vga_g,        // VGA green output
    output wire [          9:0] o_vga_b,        // VGA blue output
    output wire                 o_hsync,        // Horizontal sync
    output wire                 o_vsync,        // Vertical sync
    output wire                 o_vga_sync,     // Composite sync
    output wire                 o_vga_blank,    // Active video qualifier
    output wire                 o_vga_clock     // Pixel clock output
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // 
    logic [10:0] w_h_count;                     // Horizontal pixel counter
    logic [10:0] w_v_count;                     // Vertical line counter
    logic        w_h_sync_raw;                  // Raw horizontal sync from counters
    logic        w_v_sync_raw;                  // Raw vertical sync from counters
    logic        w_h_blank;                     // Horizontal blanking signal
    logic        w_v_blank;                     // Vertical blanking signal
    logic        w_active_video;                // High during active video region
    //
    logic        w_fb_in_bounds;                // Framebuffer in-bounds signal
    logic        w_fb_fetch_en;                 // Framebuffer fetch enable
    logic [FB_ADDR_W-1:0] w_fb_rd_addr;         // Framebuffer read address
    logic [FB_ADDR_W-1:0] c_fb_rd_addr_calc;    // Calculated framebuffer read address
    logic [29:0] w_fb_rd_data;                  // Framebuffer read data
    //
    logic        r_h_sync_d;                    // Delayed HSync for alignment with pixel data
    logic        r_v_sync_d;                    // Delayed VSync for alignment with pixel data
    logic        r_active_video_d;              // Delayed active video for alignment with pixel data
    logic [9:0]  r_coord_x_d;                   // Delayed X coordinate for alignment with pixel data
    logic [9:0]  r_coord_y_d;                   // Delayed Y coordinate for alignment with pixel data

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_fb_in_bounds   = (w_h_count < 11'(MAX_W)) && (w_v_count < 11'(MAX_H));
    assign w_fb_fetch_en    = w_active_video && w_fb_in_bounds;
    assign c_fb_rd_addr_calc = FB_ADDR_W'((w_v_count * MAX_W) + 32'(w_h_count));
    assign w_fb_rd_addr      = w_fb_fetch_en ? c_fb_rd_addr_calc : '0;

    assign o_coord_x = USE_FRAMEBUFFER ? r_coord_x_d
                                       : (w_active_video ? w_h_count[9:0] : '0);
    assign o_coord_y = USE_FRAMEBUFFER ? r_coord_y_d
                                       : (w_active_video ? w_v_count[9:0] : '0);

    assign o_hsync = USE_FRAMEBUFFER ? r_h_sync_d : w_h_sync_raw;
    assign o_vsync = USE_FRAMEBUFFER ? r_v_sync_d : w_v_sync_raw;

    generate
        if (USE_FRAMEBUFFER) begin : G_FB_PIXELS
            assign o_vga_r = r_active_video_d ? w_fb_rd_data[29:20] : '0;
            assign o_vga_g = r_active_video_d ? w_fb_rd_data[19:10] : '0;
            assign o_vga_b = r_active_video_d ? w_fb_rd_data[ 9: 0] : '0;
        end
        else begin : G_PASSTHRU_PIXELS
            assign o_vga_r = w_active_video ? i_red   : '0;
            assign o_vga_g = w_active_video ? i_green : '0;
            assign o_vga_b = w_active_video ? i_blue  : '0;
        end
    endgenerate

    assign o_vga_sync  = o_hsync & o_vsync;
    assign o_vga_blank = USE_FRAMEBUFFER ? r_active_video_d : w_active_video;
    assign o_vga_clock = i_clk;

    // Sink signals unused in some configurations (blanking taps, FB read data
    // when USE_FRAMEBUFFER=0) to keep lint clean without altering behavior.
    wire w_unused_vga = &{1'b0, w_h_blank, w_v_blank, w_fb_rd_data};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : VGA_ALIGN
        if (!i_rst_n) begin
            r_h_sync_d       <= ~H_POL;
            r_v_sync_d       <= ~V_POL;
            r_active_video_d <= 1'b0;
            r_coord_x_d      <= '0;
            r_coord_y_d      <= '0;
        end
        else begin
            r_h_sync_d       <= w_h_sync_raw;
            r_v_sync_d       <= w_v_sync_raw;
            r_active_video_d <= w_fb_fetch_en;
            r_coord_x_d      <= w_fb_fetch_en ? w_h_count[9:0] : '0;
            r_coord_y_d      <= w_fb_fetch_en ? w_v_count[9:0] : '0;
        end
    end : VGA_ALIGN

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    vga_syn_counters
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .H_ACTIVE            ( H_ACTIVE          ), // Horizontal active pixels
        .H_FP                ( H_FP              ), // Horizontal front porch
        .H_SYNC              ( H_SYNC            ), // Horizontal sync pulse width
        .H_BP                ( H_BP             ), // Horizontal back porch
        .V_ACTIVE            ( V_ACTIVE         ), // Vertical active lines
        .V_FP                ( V_FP             ), // Vertical front porch
        .V_SYNC              ( V_SYNC           ), // Vertical sync pulse width
        .V_BP                ( V_BP             ), // Vertical back porch
        .H_POL               ( H_POL            ), // HSync polarity
        .V_POL               ( V_POL            )) // VSync polarity
    u_vga_syn_counters
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk               ( i_clk            ), // [ 1] Pixel clock
        .i_rst_n              ( i_rst_n           ), // [ 1] Active-low reset
        .o_h_count           ( w_h_count        ), // [11] Horizontal count
        .o_v_count           ( w_v_count        ), // [11] Vertical count
        .o_h_sync            ( w_h_sync_raw     ), // [ 1] Raw HSync
        .o_v_sync            ( w_v_sync_raw     ), // [ 1] Raw VSync
        .o_h_blank           ( w_h_blank        ), // [ 1] Horizontal blank
        .o_v_blank           ( w_v_blank        ), // [ 1] Vertical blank
        .o_active_video      ( w_active_video   ));// [ 1] Active video window

    // vga_pixel_ram is a full-frame memory (MAX_W*MAX_H words); only instantiate it
    // when framebuffer mode is actually used, so passthrough-only configurations
    // (USE_FRAMEBUFFER=0) don't pay for storage nothing reads.
    generate
        if (USE_FRAMEBUFFER) begin : G_FB_RAM
            vga_pixel_ram
            #(  //-----------------------------------------//------------------------------------
                // Parameters                              // Descriptions
                //-----------------------------------------//------------------------------------
                .MAX_W               ( MAX_W            ), // Framebuffer width
                .MAX_H               ( MAX_H            )) // Framebuffer height
            u_vga_pixel_ram                                //------------------------------------
            (   //-----------------------------------------//------------------------------------
                // Ports                                   // Direction, width, description
                //-----------------------------------------//------------------------------------
                .i_clk               ( i_clk            ), // [ 1] RAM clock
                .i_rst_n              ( i_rst_n           ), // [ 1] Reset
                .i_wr_en             ( i_fb_wr_en       ), // [ 1] Write enable
                .i_wr_addr           ( i_fb_wr_addr     ), // [ A] Write address
                .i_wr_data           ( i_fb_wr_data     ), // [30] Write RGB data
                .i_rd_addr           ( w_fb_rd_addr     ), // [ A] Read address
                .o_rd_data           ( w_fb_rd_data     ));// [30] Registered read data
        end
        else begin : G_NO_FB_RAM
            assign w_fb_rd_data = '0;
        end
    endgenerate

endmodule : vga_controller
`default_nettype wire
