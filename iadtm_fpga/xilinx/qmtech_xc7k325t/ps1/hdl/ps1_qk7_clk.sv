//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ps1_qk7_clk.sv
//  Module:      ps1_qk7_clk
//  Description:
//      Clocks and resets for the PS1 on the XC7K325T board, from the 50 MHz oscillator
//      through a global buffer (its pin's own MMCM is qk7_clk_rst's). Two MMCMs:
//      50 x 40.625 / 2 = VCO 1015.625 MHz, then
//        * o_clk     / 30     = 33.854 MHz: the PS1 (CPU, GPU, SPU) and the memory port. A
//                    real PS1 runs at 33.8688 MHz; this is 0.04% slow.
//        * o_clk_aud / 45     = 22.569 MHz: the I2S (adau1761_out, 512 x fs).
//      50 x 20.125 = VCO 1006.25 MHz, then
//        * o_clk_vga / 40     = 25.156 MHz: the scan-out (640 x 480 at 59.9 Hz).
//        * o_clk_5x  / 8      = five times it, for DVI.
//      The PS1 and codec clocks are exactly 3:2, the SPU's 768 clocks a sample to the
//      codec's 512, so the codec's frame rate equals the SPU's sample rate
//      (33.854 MHz / 768 = 44.08 kHz) and no sample is ever dropped or repeated.
//      Each reset asserts while SW2 is pressed or an MMCM is unlocked and releases
//      four clocks of its own domain later. Outside Vivado the clocks are behavioural,
//      made from delays at the same periods (the PS1 and codec clocks rising together
//      every three PS1 clocks), so a bench needs no unisim library.
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_qk7_clk
(   //------------------------------------------//---------------------------------------
    // Board inputs                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_50,             // 50 MHz oscillator (F22)
    input  wire           i_rst_btn,            // Reset request, active high (SW2)
    //------------------------------------------//---------------------------------------
    // Generated clocks and resets              // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_clk,                // 33.854 MHz PS1 clock
    output wire           o_rst_n,              // Active low, released on o_clk
    output wire           o_clk_aud,            // 22.569 MHz codec MCLK
    output wire           o_rst_aud_n,          // Active low, released on o_clk_aud
    output wire           o_clk_vga,            // 25.156 MHz pixel clock
    output wire           o_clk_5x,             // 125.781 MHz, five times it
    output wire           o_locked              // Both MMCMs locked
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
    wire                  w_clk_50, w_fb, w_fb_vid, w_lock_sys, w_lock_vid;
    wire                  w_clk_unbuf, w_clk_aud_unbuf, w_clk_vga_unbuf, w_clk_5x_unbuf;
    BUFG u_bufg_50 ( .I ( i_clk_50 ), .O ( w_clk_50 ) );
    assign w_locked = w_lock_sys && w_lock_vid;

    // VCO 600-1200 MHz at speed grade -1; CLKFBOUT's multiplier in steps of 0.125
    MMCME2_BASE #(
        .CLKIN1_PERIOD      ( 20.000        ),
        .DIVCLK_DIVIDE      ( 2             ),
        .CLKFBOUT_MULT_F    ( 40.625        ),
        .CLKOUT1_DIVIDE     ( 30            ),  // 33.854 MHz PS1
        .CLKOUT2_DIVIDE     ( 45            )   // 22.569 MHz I2S
    ) u_mmcm (
        .CLKIN1   ( w_clk_50        ), .CLKFBIN  ( w_fb        ), .CLKFBOUT ( w_fb ),
        .CLKOUT1  ( w_clk_unbuf     ), .CLKOUT2  ( w_clk_aud_unbuf ),
        .CLKFBOUTB ( ), .CLKOUT0 ( ), .CLKOUT0B ( ), .CLKOUT1B ( ), .CLKOUT2B ( ),
        .CLKOUT3  ( ), .CLKOUT3B ( ), .CLKOUT4 ( ), .CLKOUT5 ( ), .CLKOUT6 ( ),
        .LOCKED   ( w_lock_sys      ), .PWRDWN   ( 1'b0 ), .RST ( 1'b0 ));
    MMCME2_BASE #(
        .CLKIN1_PERIOD      ( 20.000        ),
        .DIVCLK_DIVIDE      ( 1             ),
        .CLKFBOUT_MULT_F    ( 20.125        ),
        .CLKOUT1_DIVIDE     ( 8             ),  // 125.781 MHz DVI bits, two a clock
        .CLKOUT2_DIVIDE     ( 40            )   // 25.156 MHz pixels
    ) u_mmcm_vid (
        .CLKIN1   ( w_clk_50        ), .CLKFBIN  ( w_fb_vid    ), .CLKFBOUT ( w_fb_vid ),
        .CLKOUT1  ( w_clk_5x_unbuf  ), .CLKOUT2  ( w_clk_vga_unbuf ),
        .CLKFBOUTB ( ), .CLKOUT0 ( ), .CLKOUT0B ( ), .CLKOUT1B ( ), .CLKOUT2B ( ),
        .CLKOUT3  ( ), .CLKOUT3B ( ), .CLKOUT4 ( ), .CLKOUT5 ( ), .CLKOUT6 ( ),
        .LOCKED   ( w_lock_vid      ), .PWRDWN   ( 1'b0 ), .RST ( 1'b0 ));

    BUFG u_bufg     ( .I ( w_clk_unbuf     ), .O ( w_clk     ) );
    BUFG u_bufg_aud ( .I ( w_clk_aud_unbuf ), .O ( w_clk_aud ) );
    BUFG u_bufg_vga ( .I ( w_clk_vga_unbuf ), .O ( w_clk_vga ) );
    BUFG u_bufg_5x  ( .I ( w_clk_5x_unbuf  ), .O ( o_clk_5x  ) );
`else
    // Simulation only: the same periods from delays (PS1 29.540 ns, codec 1.5 times
    // that, pixels 39.750 ns, no DVI bits); lock after 16 PS1 clocks
    logic                 r_sim_clk = 1'b0, r_sim_aud = 1'b0, r_sim_vga = 1'b0;
    logic [3:0]           r_sim_lock = 4'd0;
    always #14.770 r_sim_clk = !r_sim_clk;
    always #22.155 r_sim_aud = !r_sim_aud;
    always #19.875 r_sim_vga = !r_sim_vga;
    assign w_clk     = r_sim_clk;
    assign w_clk_aud = r_sim_aud;
    assign w_clk_vga = r_sim_vga;
    always @(posedge w_clk) if (r_sim_lock != 4'hF) r_sim_lock <= r_sim_lock + 4'd1;
    assign w_locked = (r_sim_lock == 4'hF);
    assign o_clk_5x = r_sim_vga;
    wire w_unused = i_clk_50;
`endif

endmodule : ps1_qk7_clk
`default_nettype wire
