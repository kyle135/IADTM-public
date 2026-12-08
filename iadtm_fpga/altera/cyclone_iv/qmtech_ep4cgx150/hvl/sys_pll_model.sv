//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sys_pll_model.sv
//  Module:      sys_pll
//
//  Description:
//      Behavioral stand-in for the sys_pll ALTPLL (ip/sys_pll.v) in Verilator benches,
//      which cannot elaborate altera_mf. Same ports and output frequencies: c0 = 100 MHz,
//      c1 = 50 MHz, c2 = 25 MHz, phase-aligned. inclk0 is not used; the outputs come from
//      delays. areset is active high, as on the ALTPLL: locked falls while it is high and
//      rises LOCK_CYCLES c2 cycles after it falls.
//
//  Date:        2026-10-31
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sys_pll
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int  LOCK_CYCLES = 20         // c2 cycles from areset low to locked
)  (//--------------------------------------//-------------------------------------------
    // Ports                                // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        areset,              // PLL reset (active high)
    input  wire        inclk0,              // 50 MHz reference (unused by the model)
    output wire        c0,                  // 100 MHz
    output wire        c1,                  // 50 MHz
    output wire        c2,                  // 25 MHz
    output wire        locked               // outputs stable
);
    logic r_c0 = 1'b0;
    logic r_c1 = 1'b0;
    logic r_c2 = 1'b0;
    int   r_lock_cnt = 0;

    always #5.0  r_c0 = ~r_c0;
    always #10.0 r_c1 = ~r_c1;
    always #20.0 r_c2 = ~r_c2;

    always @(posedge r_c2 or posedge areset)
        if (areset)                         r_lock_cnt <= 0;
        else if (r_lock_cnt < LOCK_CYCLES)  r_lock_cnt <= r_lock_cnt + 1;

    assign c0     = r_c0;
    assign c1     = r_c1;
    assign c2     = r_c2;
    assign locked = (r_lock_cnt == LOCK_CYCLES);

    wire unused = &{1'b0, inclk0};
endmodule : sys_pll
`default_nettype wire
