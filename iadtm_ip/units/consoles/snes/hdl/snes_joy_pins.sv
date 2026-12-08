//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_joy_pins.sv
//  Module:      snes_joy_pins
//  Description:
//      Controller connector pins for snes_joypad. A pad's data line is active-low and arrives
//      at any time, so it is synchronised and inverted (the registers read 1 for pressed). The
//      core's port clocks are one-clock strobes, too short for a pad's shift register, so each
//      becomes a low pulse of CLK_LOW_CLOCKS at the pin: the pad shifts on its rising edge,
//      after the core has sampled. The pulse has to end, and the pad and synchroniser answer,
//      before software can read again. Only D0 of each port has a pin; D1 reads as not pressed.
//
//  Date:        2026-11-07
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_joy_pins
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          CLK_LOW_CLOCKS = 12  // Pin clock low time: 0.56 us at 21.477 MHz
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Core side                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_latch,              // Controller latch
    input  wire           i_clk1_stb,           // Port 1 clock strobe
    input  wire           i_clk2_stb,           // Port 2 clock strobe
    output wire  [1:0]    o_port1,              // Port 1 {D1, D0}, 1 is pressed
    output wire  [1:0]    o_port2,              // Port 2 {D1, D0}, 1 is pressed
    //------------------------------------------//---------------------------------------
    // Connector pins                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pin_latch,          // Latch, high to load
    output logic          o_pin_clk1,           // Port 1 clock, idles high
    output logic          o_pin_clk2,           // Port 2 clock, idles high
    input  wire           i_pin_d1_n,           // Port 1 data, low is pressed
    input  wire           i_pin_d2_n            // Port 2 data, low is pressed
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int CNT = $clog2(CLK_LOW_CLOCKS + 1);
    localparam logic [CNT-1:0] CLK_LOW = CNT'(CLK_LOW_CLOCKS);

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [1:0]    r_sync1;                     // Port 1 data synchroniser
    logic [1:0]    r_sync2;                     // Port 2 data synchroniser
    logic [CNT-1:0] r_low1;                     // Port 1 clock low time left
    logic [CNT-1:0] r_low2;                     // Port 2 clock low time left

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_port1 = {1'b0, !r_sync1[1]};
    assign o_port2 = {1'b0, !r_sync2[1]};

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PINS
        if (!i_rst_n) begin
            // Not pressed until the first samples arrive
            r_sync1     <= 2'b11;
            r_sync2     <= 2'b11;
            r_low1      <= '0;
            r_low2      <= '0;
            o_pin_latch <= 1'b0;
            o_pin_clk1  <= 1'b1;
            o_pin_clk2  <= 1'b1;
        end
        else begin
            r_sync1     <= {r_sync1[0], i_pin_d1_n};
            r_sync2     <= {r_sync2[0], i_pin_d2_n};
            o_pin_latch <= i_latch;
            if (i_clk1_stb)           r_low1 <= CLK_LOW;
            else if (r_low1 != '0)    r_low1 <= r_low1 - 1'b1;
            if (i_clk2_stb)           r_low2 <= CLK_LOW;
            else if (r_low2 != '0)    r_low2 <= r_low2 - 1'b1;
            o_pin_clk1  <= !(i_clk1_stb || (r_low1 > CNT'(1)));
            o_pin_clk2  <= !(i_clk2_stb || (r_low2 > CNT'(1)));
        end
    end : PINS

endmodule : snes_joy_pins
`default_nettype wire
