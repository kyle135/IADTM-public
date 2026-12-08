//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ps1_zedboard_clk.sv
//  Module:      ps1_zedboard_clk
//  Description:
//      Clocks and resets for the PS1 on the ZedBoard. One MMCME2_BASE on the 100 MHz
//      GCLK: 100 x 40.625 / 4 = VCO 1015.625 MHz, then
//        * o_clk     / 30     = 33.854 MHz: the PS1 (CPU, GPU, SPU) and HP0. A real
//                    PS1 runs at 33.8688 MHz; this is 0.04% slow.
//        * o_clk_aud / 45     = 22.569 MHz: the codec's MCLK (adau1761_out, 512 x fs).
//        * o_clk_vga / 40.375 = 25.155 MHz: the VGA scan-out (640 x 480 at 59.9 Hz).
//      The PS1 and codec clocks are exactly 3:2, the SPU's 768 clocks a sample to the
//      codec's 512, so the codec's frame rate equals the SPU's sample rate
//      (33.854 MHz / 768 = 44.08 kHz) and no sample is ever dropped or repeated.
//      Each reset asserts while BTNC is pressed or the MMCM is unlocked and releases
//      four clocks of its own domain later. Outside Vivado the clocks are behavioural,
//      made from delays at the same periods (the PS1 and codec clocks rising together
//      every three PS1 clocks), so a bench needs no unisim library.
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_zedboard_clk
(   //------------------------------------------//---------------------------------------
    // Board inputs                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK oscillator (Y9)
    input  wire           i_rst_btn,            // Reset request, active high (BTNC)
    //------------------------------------------//---------------------------------------
    // Generated clocks and resets              // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_clk,                // 33.854 MHz PS1 clock
    output wire           o_rst_n,              // Active low, released on o_clk
    output wire           o_clk_aud,            // 22.569 MHz codec MCLK
    output wire           o_rst_aud_n,          // Active low, released on o_clk_aud
    output wire           o_clk_vga,            // 25.155 MHz VGA pixel clock
    output wire           o_locked              // MMCM locked
);

    localparam int RST_STAGES = 4;

    wire                  w_clk, w_clk_aud, w_clk_vga, w_locked;
    wire                  w_rst_async_n = w_locked & ~i_rst_btn;
    (* ASYNC_REG = "TRUE" *) logic [RST_STAGES-1:0] r_rst_sync, r_rst_aud_sync;

    assign o_clk       = w_clk;
    assign o_clk_aud   = w_clk_aud;
    assign o_clk_vga   = w_clk_vga;
    assign o_locked    = w_locked;
    assign o_rst_n     = r_rst_sync[RST_STAGES-1];
    assign o_rst_aud_n = r_rst_aud_sync[RST_STAGES-1];

    // async reset: reset synchronisers (asserted at once, released on each clock)
    always_ff @(posedge w_clk, negedge w_rst_async_n) begin : RST_SYNC
        if (!w_rst_async_n) r_rst_sync <= '0;
        else                r_rst_sync <= {r_rst_sync[RST_STAGES-2:0], 1'b1};
    end : RST_SYNC

    always_ff @(posedge w_clk_aud, negedge w_rst_async_n) begin : RST_AUD_SYNC
        if (!w_rst_async_n) r_rst_aud_sync <= '0;
        else                r_rst_aud_sync <= {r_rst_aud_sync[RST_STAGES-2:0], 1'b1};
    end : RST_AUD_SYNC

`ifdef XILINX_VIVADO
    wire                  w_clk_fb, w_clk_unbuf, w_clk_aud_unbuf, w_clk_vga_unbuf;

    // PFD 25 MHz (10-450), VCO 1015.625 MHz (600-1200, speed grade -1). Fractional
    // dividers are allowed on CLKFBOUT and CLKOUT0, in steps of 0.125.
    MMCME2_BASE #(
        .BANDWIDTH          ( "OPTIMIZED"   ),
        .CLKIN1_PERIOD      ( 10.000        ),
        .DIVCLK_DIVIDE      ( 4             ),
        .CLKFBOUT_MULT_F    ( 40.625        ),
        .CLKOUT0_DIVIDE_F   ( 40.375        ),  // 25.155 MHz VGA
        .CLKOUT1_DIVIDE     ( 30            ),  // 33.854 MHz PS1
        .CLKOUT2_DIVIDE     ( 45            ),  // 22.569 MHz codec
        .STARTUP_WAIT       ( "FALSE"       )
    ) u_mmcm (
        .CLKIN1   ( i_clk_100       ), .CLKFBIN  ( w_clk_fb        ), .CLKFBOUT ( w_clk_fb ),
        .CLKOUT0  ( w_clk_vga_unbuf ), .CLKOUT1  ( w_clk_unbuf     ),
        .CLKOUT2  ( w_clk_aud_unbuf ),
        .CLKFBOUTB ( ), .CLKOUT0B ( ), .CLKOUT1B ( ), .CLKOUT2B ( ),
        .CLKOUT3  ( ), .CLKOUT3B ( ), .CLKOUT4 ( ), .CLKOUT5 ( ), .CLKOUT6 ( ),
        .LOCKED   ( w_locked        ), .PWRDWN   ( 1'b0 ), .RST ( 1'b0 ));

    BUFG u_bufg     ( .I ( w_clk_unbuf     ), .O ( w_clk     ) );
    BUFG u_bufg_aud ( .I ( w_clk_aud_unbuf ), .O ( w_clk_aud ) );
    BUFG u_bufg_vga ( .I ( w_clk_vga_unbuf ), .O ( w_clk_vga ) );
`else
    // Simulation only: the same periods from delays (PS1 29.540 ns, codec 1.5 times
    // that, VGA 39.754 ns); lock after 16 PS1 clocks
    logic                 r_sim_clk = 1'b0, r_sim_aud = 1'b0, r_sim_vga = 1'b0;
    logic [3:0]           r_sim_lock = 4'd0;
    always #14.770 r_sim_clk = !r_sim_clk;
    always #22.155 r_sim_aud = !r_sim_aud;
    always #19.877 r_sim_vga = !r_sim_vga;
    assign w_clk     = r_sim_clk;
    assign w_clk_aud = r_sim_aud;
    assign w_clk_vga = r_sim_vga;
    always @(posedge w_clk) if (r_sim_lock != 4'hF) r_sim_lock <= r_sim_lock + 4'd1;
    assign w_locked = (r_sim_lock == 4'hF);
    wire w_unused = i_clk_100;
`endif

endmodule : ps1_zedboard_clk
`default_nettype wire
