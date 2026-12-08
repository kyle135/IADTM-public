//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        rzrd_vga_colour_bars.sv
//  Module:      rzrd_vga_colour_bars
//  Description:
//      Bring-up test for the RZRD board's own VGA connector (1 bit per colour, not
//      the OMDAZZ module). Divides the 50 MHz oscillator by two for a 25 MHz pixel
//      clock and drives 640x480 at 60 Hz through the shared vga_syn_counters: eight
//      vertical bars (white, yellow, cyan, green, magenta, red, blue, black) inside
//      a one-pixel white border, so a monitor shows colour order and framing. LED0
//      blinks at about 1.5 Hz once configured; the reset key restarts the timing.
//
//  Date:        2026-11-24
//---------------------------------------------------------------------------------------
`default_nettype none

module rzrd_vga_colour_bars
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // 50 MHz oscillator           | PIN_23
    input  wire            i_rst_n,             // Reset key, active low        | PIN_25
    //------------------------------------------//---------------------------------------
    // On-board VGA                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_vga_hsync,         // Horizontal sync, active low  | PIN_101
    output logic           o_vga_vsync,         // Vertical sync, active low    | PIN_103
    output logic           o_vga_r,             // Red                          | PIN_106
    output logic           o_vga_g,             // Green                        | PIN_105
    output logic           o_vga_b,             // Blue                         | PIN_104
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_led_n              // LED0, active low (blinks)    | PIN_87
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int H_ACTIVE = 640;
    localparam int V_ACTIVE = 480;
    localparam int BAR_W    = H_ACTIVE / 8;     // 80 pixels per bar

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic                  r_pix_clk;           // 25 MHz pixel clock (50 MHz / 2)
    logic [1:0]            r_rst_sync_n;        // Reset key synchronised to r_pix_clk
    logic [23:0]           r_blink;             // Heartbeat divider
    logic [2:0]            r_rgb;               // Registered pixel colour
    logic                  r_hsync;             // Syncs delayed to match r_rgb
    logic                  r_vsync;
    logic [2:0]            c_rgb;
    logic [2:0]            c_bar;
    wire  [10:0]           w_h_count;
    wire  [10:0]           w_v_count;
    wire                   w_h_sync;
    wire                   w_v_sync;
    wire                   w_h_blank;
    wire                   w_v_blank;
    wire                   w_active;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Bar index 0..7 left to right; colour {R,G,B} = white, yellow, cyan, green,
    // magenta, red, blue, black (the usual colour-bar order).
    always_comb begin : PIXEL_COLOUR
        c_bar = 3'(w_h_count / BAR_W);
        case (c_bar)
            3'd0:    c_rgb = 3'b111;
            3'd1:    c_rgb = 3'b110;
            3'd2:    c_rgb = 3'b011;
            3'd3:    c_rgb = 3'b010;
            3'd4:    c_rgb = 3'b101;
            3'd5:    c_rgb = 3'b100;
            3'd6:    c_rgb = 3'b001;
            default: c_rgb = 3'b000;
        endcase
        if ((w_h_count == 11'd0) || (w_h_count == 11'(H_ACTIVE - 1)) ||
            (w_v_count == 11'd0) || (w_v_count == 11'(V_ACTIVE - 1))) begin
            c_rgb = 3'b111;
        end
        if (!w_active) begin
            c_rgb = 3'b000;
        end
    end : PIXEL_COLOUR

    assign o_vga_r     = r_rgb[2];
    assign o_vga_g     = r_rgb[1];
    assign o_vga_b     = r_rgb[0];
    assign o_vga_hsync = r_hsync;
    assign o_vga_vsync = r_vsync;
    assign o_led_n     = ~r_blink[23];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PIXEL_CLOCK_DIVIDE
        r_pix_clk <= ~r_pix_clk;
    end : PIXEL_CLOCK_DIVIDE

    always_ff @(posedge i_clk) begin : HEARTBEAT
        r_blink <= r_blink + 1'b1;
    end : HEARTBEAT

    always_ff @(posedge r_pix_clk) begin : RESET_SYNC
        r_rst_sync_n <= {r_rst_sync_n[0], i_rst_n};
    end : RESET_SYNC

    always_ff @(posedge r_pix_clk) begin : OUTPUT_REG
        if (!r_rst_sync_n[1]) begin
            r_rgb   <= 3'b000;
            r_hsync <= 1'b1;
            r_vsync <= 1'b1;
        end
        else begin
            r_rgb   <= c_rgb;
            r_hsync <= w_h_sync;
            r_vsync <= w_v_sync;
        end
    end : OUTPUT_REG

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    vga_syn_counters #(
        .H_ACTIVE       ( H_ACTIVE      ),
        .V_ACTIVE       ( V_ACTIVE      )
    ) u_timing (
        .i_clk          ( r_pix_clk     ),
        .i_rst_n        ( r_rst_sync_n[1] ),
        .o_h_count      ( w_h_count     ),
        .o_v_count      ( w_v_count     ),
        .o_h_sync       ( w_h_sync      ),
        .o_v_sync       ( w_v_sync      ),
        .o_h_blank      ( w_h_blank     ),
        .o_v_blank      ( w_v_blank     ),
        .o_active_video ( w_active      )
    );

endmodule : rzrd_vga_colour_bars
`default_nettype wire
