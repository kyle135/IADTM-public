//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        zedboard_sd_scan_top.sv
//  Module:      zedboard_sd_scan_top
//  Description:
//      ZedBoard top for zedboard_sd_scan (BUG-101): the PmodSD in JA, the 100 MHz
//      oscillator as the clock, the LEDs, BTNC to scan again from reset, and the PS only
//      for its GPIO, which xsdb reaches over the USB-JTAG (sw/sd_scan_read.tcl):
//          EMIO 4:0 (out)   the pass o_counts shows
//          EMIO 12:8 (out)  the fast half period for the next scan (2 to 16, else 9)
//          EMIO 16 (out)    a rising edge: scan again
//          EMIO 31:0 (in, DATA_2_RO)  zedboard_sd_scan's o_status
//          EMIO 63:32 (in, DATA_3_RO) its o_counts
//      Load it with tcl/ps7_program.tcl (make program): ps7_post_config turns on the
//      PS-PL level shifters the GPIO needs. The card is only read.
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_sd_scan_top
(
    input  wire           i_clk_100,            // 100 MHz GCLK oscillator (Y9)
    input  wire           i_btn_c,              // BTNC: reset, scan again
    output wire  [7:0]    o_led,                // LD7 done, LD6 busy, LD5 error, LD4-LD2 code, LD1 v2, LD0 HC
    output wire           o_sd_cs,              // JA1
    output wire           o_sd_mosi,            // JA2
    input  wire           i_sd_miso,            // JA3
    output wire           o_sd_sclk             // JA4
);

    wire        clk = i_clk_100;
    logic [1:0] r_btn = '0;
    logic [15:0] r_por = '0;
    logic       r_rst_n = 1'b0;

    always_ff @(posedge clk) begin
        r_btn   <= {r_btn[0], i_btn_c};
        if (r_btn[1]) r_por <= '0;
        else if (r_por != 16'hFFFF) r_por <= r_por + 16'd1;
        r_rst_n <= (r_por == 16'hFFFF);
    end

    wire [63:0] w_gpio_out;
    wire [31:0] w_status, w_counts;

    zedboard_sd_scan u_scan (
        .i_clk    ( clk              ), .i_rst_n  ( r_rst_n          ),
        .i_start  ( w_gpio_out[16]   ), .i_half   ( w_gpio_out[12:8] ),
        .i_sel    ( w_gpio_out[4:0]  ),
        .o_cs     ( o_sd_cs          ), .o_sclk   ( o_sd_sclk        ),
        .o_mosi   ( o_sd_mosi        ), .i_miso   ( i_sd_miso        ),
        .o_status ( w_status         ), .o_counts ( w_counts         ),
        .o_led    ( o_led            ));

    zedboard_ps7_hp0 u_ps7 (
        .i_aclk    ( clk   ),
        .i_araddr  ( '0    ), .i_arid ( '0 ), .i_arlen ( '0 ), .i_arsize ( 2'b11 ),
        .i_arburst ( 2'b01 ), .i_arvalid ( 1'b0 ), .o_arready ( ),
        .o_rdata   (       ), .o_rid  (    ), .o_rresp ( ), .o_rlast ( ),
        .o_rvalid  (       ), .i_rready  ( 1'b1 ),
        .i_awaddr  ( '0    ), .i_awid ( '0 ), .i_awlen ( '0 ), .i_awsize ( 2'b11 ),
        .i_awburst ( 2'b01 ), .i_awvalid ( 1'b0 ), .o_awready ( ),
        .i_wdata   ( '0    ), .i_wid  ( '0 ), .i_wstrb ( 8'hFF ), .i_wlast ( 1'b0 ),
        .i_wvalid  ( 1'b0  ), .o_wready  ( ),
        .o_bid     (       ), .o_bresp   ( ), .o_bvalid  ( ),
        .i_bready  ( 1'b1  ),
        .o_fclk_resetn ( ),
        .i_gpio    ( {w_counts, w_status} ),
        .o_gpio    ( w_gpio_out ));

endmodule
`default_nettype wire
