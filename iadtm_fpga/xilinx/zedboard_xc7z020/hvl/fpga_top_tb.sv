//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        fpga_top_tb.sv
//  Module:      fpga_top_tb
//  Description:
//      Smoke bench for the ZedBoard PL shell (hdl/fpga_top.sv) with the behavioural
//      clock model. Checks the 640 x 480 VGA timing (HSYNC 96 of 800 pixel clocks,
//      VSYNC 2 of 525 lines), pixels of all four test patterns at known positions,
//      blanking, the LED switch mirror, the button inversion, the heartbeat, and
//      BTNC reset. Prints PASS or FAIL and the error count.
//
//  Date:        2026-12-03
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module fpga_top_tb;

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int H_TOTAL         = 800;       // Pixel clocks per line
    localparam int V_TOTAL         = 525;       // Lines per frame
    localparam int H_SYNC          = 96;        // HSYNC low width (pixel clocks)
    localparam int V_SYNC          = 2;         // VSYNC low width (lines)
    // From the HSYNC fall to the first active pixel of the next line: sync 96 + back
    // porch 48. The design registers colour and syncs alike, so this holds at the pins.
    localparam int HS_TO_PIXEL     = 144;
    // VSYNC falls in line 490; the n-th HSYNC fall after it (n from 0) precedes line
    // (491 + n) mod 525, so line y follows HSYNC fall y + 34.
    localparam int VS_TO_LINE      = 34;
    localparam int DEBOUNCE_TICKS  = 4;         // Short debounce for simulation
    localparam int HEARTBEAT_TICKS = 1000;      // Short heartbeat for simulation
    localparam int SETTLE_CLKS     = 64;        // Pixel clocks to let inputs debounce

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic        r_clk_100 = 1'b0;              // 100 MHz board clock
    logic        r_btn_c   = 1'b1;              // BTNC (reset), pressed at time 0
    logic [3:0]  r_btn     = 4'h0;              // {BTNU, BTND, BTNL, BTNR}
    logic [7:0]  r_sw      = 8'h00;             // SW7-SW0
    wire  [7:0]  w_led;                         // LD7-LD0
    wire  [3:0]  w_vga_r;                       // VGA red
    wire  [3:0]  w_vga_g;                       // VGA green
    wire  [3:0]  w_vga_b;                       // VGA blue
    wire         w_vga_hs;                      // VGA HSYNC
    wire         w_vga_vs;                      // VGA VSYNC
    wire         w_clk_pix;                     // DUT pixel clock (hierarchical)
    int          errors = 0;                    // Failed checks
    // Sync monitors (blocking updates only: see VER-022)
    logic        r_hs_prev = 1'b1;              // HSYNC at the previous pixel clock
    logic        r_vs_prev = 1'b1;              // VSYNC at the previous pixel clock
    int          hs_count  = 0;                 // Pixel clocks since the last HSYNC fall
    int          vs_count  = 0;                 // Pixel clocks since the last VSYNC fall
    int          hs_low    = 0;                 // Last HSYNC low width
    int          hs_period = 0;                 // Last HSYNC period
    int          vs_low    = 0;                 // Last VSYNC low width
    int          vs_period = 0;                 // Last VSYNC period
    int          vs_falls  = 0;                 // VSYNC falls seen
    int          blank_errors = 0;              // Non-black pixels during HSYNC

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_clk_pix = u_dut.w_clk_pix;

    always #5 r_clk_100 = ~r_clk_100;

    //-----------------------------------------------------------------------------------
    // Monitors
    //-----------------------------------------------------------------------------------
    always @(posedge w_clk_pix) begin : SYNC_MONITOR
        if (r_hs_prev && !w_vga_hs) begin
            hs_period = hs_count;
            hs_count  = 0;
        end
        if (!r_hs_prev && w_vga_hs) hs_low = hs_count;
        if (r_vs_prev && !w_vga_vs) begin
            vs_period = vs_count;
            vs_count  = 0;
            vs_falls  = vs_falls + 1;
        end
        if (!r_vs_prev && w_vga_vs) vs_low = vs_count;
        // The colour must be black whenever HSYNC is asserted (it lies in blanking).
        if (!w_vga_hs && ({w_vga_r, w_vga_g, w_vga_b} != 12'h000))
            blank_errors = blank_errors + 1;
        hs_count  = hs_count + 1;
        vs_count  = vs_count + 1;
        r_hs_prev = w_vga_hs;
        r_vs_prev = w_vga_vs;
    end : SYNC_MONITOR

    //-----------------------------------------------------------------------------------
    // Tasks
    //-----------------------------------------------------------------------------------
    task automatic check(input string what, input logic [31:0] got, input logic [31:0] exp);
        if (got !== exp) begin
            errors = errors + 1;
            $display("[%0t] FAIL: %s: got 0x%0h, expected 0x%0h", $time, what, got, exp);
        end
        else begin
            $display("[%0t] ok:   %s = 0x%0h", $time, what, got);
        end
    endtask : check

    // Colour of pixel (x, y) in the next frame, as {R, G, B}.
    task automatic sample_pixel(input int x, input int y, output logic [11:0] rgb);
        @(negedge w_vga_vs);
        repeat (y + VS_TO_LINE + 1) @(negedge w_vga_hs);
        repeat (HS_TO_PIXEL + x) @(posedge w_clk_pix);
        @(negedge w_clk_pix);
        rgb = {w_vga_r, w_vga_g, w_vga_b};
    endtask : sample_pixel

    task automatic check_pixel(input int x, input int y, input logic [11:0] exp);
        logic [11:0] rgb;
        sample_pixel(x, y, rgb);
        check($sformatf("pixel (%0d, %0d)", x, y), {20'd0, rgb}, {20'd0, exp});
    endtask : check_pixel

    task automatic set_inputs(input logic [7:0] sw, input logic [3:0] btn);
        r_sw  = sw;
        r_btn = btn;
        repeat (SETTLE_CLKS) @(posedge w_clk_pix);
    endtask : set_inputs

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    // Each pixel check waits for the next frame (16.8 ms); about 25 frames run in all.
    initial begin : TIMEOUT
        #1s;
        $display("FAIL: timeout (errors=%0d)", errors);
        $finish;
    end : TIMEOUT

    initial begin : STIMULUS
        logic hb_first;
        logic hb_toggled;

        repeat (200) @(posedge r_clk_100);
        r_btn_c = 1'b0;

        // Let two frames go by so the sync monitor has whole periods.
        wait (vs_falls >= 3);
        check("HSYNC low width",  32'(hs_low),    32'(H_SYNC));
        check("HSYNC period",     32'(hs_period), 32'(H_TOTAL));
        check("VSYNC low width",  32'(vs_low),    32'(V_SYNC * H_TOTAL));
        check("VSYNC period",     32'(vs_period), 32'(V_TOTAL * H_TOTAL));

        // Pattern 0: colour bars, 80 pixels each.
        check_pixel( 40, 100, 12'hFFF);         // white
        check_pixel(120, 100, 12'hFF0);         // yellow
        check_pixel(200, 100, 12'h0FF);         // cyan
        check_pixel(280, 100, 12'h0F0);         // green
        check_pixel(360, 100, 12'hF0F);         // magenta
        check_pixel(440, 100, 12'hF00);         // red
        check_pixel(520, 100, 12'h00F);         // blue
        check_pixel(600, 100, 12'h000);         // black
        check_pixel( 79, 479, 12'hFFF);         // last pixel of bar 0, last line
        check_pixel( 80,   0, 12'hFF0);         // first pixel of bar 1, first line

        // LEDs after reset: switches all off, heartbeat running.
        check("LD6-LD0 (switches off)", {25'd0, w_led[6:0]}, 32'h00);
        hb_first   = w_led[7];
        hb_toggled = 1'b0;
        repeat (3 * HEARTBEAT_TICKS) begin
            @(posedge w_clk_pix);
            if (w_led[7] != hb_first) hb_toggled = 1'b1;
        end
        check("LD7 heartbeat toggles", {31'd0, hb_toggled}, 32'h1);

        // Pattern 1: checkerboard (32 x 32) with a red border.
        set_inputs(8'h40, 4'h0);
        check_pixel(  0, 100, 12'hF00);         // left border
        check_pixel(639, 100, 12'hF00);         // right border
        check_pixel(300,   0, 12'hF00);         // top border
        check_pixel(300, 479, 12'hF00);         // bottom border
        check_pixel( 40, 100, 12'h000);         // h[5] = 1, v[5] = 1
        check_pixel( 40, 130, 12'hFFF);         // h[5] = 1, v[5] = 0

        // Pattern 2: sixteen-step grey ramp, 40 pixels a step.
        set_inputs(8'h80, 4'h0);
        check_pixel( 20, 100, 12'h000);
        check_pixel(300, 100, 12'h777);
        check_pixel(620, 100, 12'hFFF);

        // Pattern 3: solid colour, SW5-SW0 = B 10, G 01, R 11.
        set_inputs(8'hE7, 4'h0);
        check_pixel(320, 240, 12'hF5A);
        check("LD6-LD0 mirror SW6-SW0", {25'd0, w_led[6:0]}, 32'h67);

        // BTNU inverts LD3 while held.
        set_inputs(8'hE7, 4'b1000);
        check("LD6-LD0 with BTNU held", {25'd0, w_led[6:0]}, 32'h6F);
        // BTNR inverts LD0 (SW0 is on, so LD0 goes off).
        set_inputs(8'hE7, 4'b0001);
        check("LD6-LD0 with BTNR held", {25'd0, w_led[6:0]}, 32'h66);
        set_inputs(8'hE7, 4'h0);

        // BTNC holds the design in reset: LEDs off, VGA black.
        r_btn_c = 1'b1;
        repeat (SETTLE_CLKS) @(posedge w_clk_pix);
        check("LEDs in reset", {24'd0, w_led}, 32'h00);
        check("VGA colour in reset", {20'd0, w_vga_r, w_vga_g, w_vga_b}, 32'h000);
        r_btn_c = 1'b0;
        repeat (SETTLE_CLKS) @(posedge w_clk_pix);

        check("non-black pixels during HSYNC", 32'(blank_errors), 32'd0);

        if (errors == 0) $display("PASS: fpga_top_tb (zedboard_xc7z020)");
        else             $display("FAIL: fpga_top_tb (zedboard_xc7z020), %0d errors", errors);
        $finish;
    end : STIMULUS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    fpga_top
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .DEBOUNCE_TICKS     ( DEBOUNCE_TICKS    ), // Short debounce
        .HEARTBEAT_TICKS    ( HEARTBEAT_TICKS   )) // Short heartbeat
    u_dut                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk_100          ( r_clk_100         ), // [I][1] 100 MHz
        .i_btn_c            ( r_btn_c           ), // [I][1] BTNC reset
        .i_btn              ( r_btn             ), // [I][4] Buttons
        .i_sw               ( r_sw              ), // [I][8] Switches
        .o_led              ( w_led             ), // [O][8] LEDs
        .o_vga_r            ( w_vga_r           ), // [O][4] Red
        .o_vga_g            ( w_vga_g           ), // [O][4] Green
        .o_vga_b            ( w_vga_b           ), // [O][4] Blue
        .o_vga_hs           ( w_vga_hs          ), // [O][1] HSYNC
        .o_vga_vs           ( w_vga_vs          )); // [O][1] VSYNC

endmodule : fpga_top_tb
`default_nettype wire
