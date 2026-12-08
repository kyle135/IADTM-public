//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        kypd_zedboard.sv
//  Module:      kypd_zedboard
//  Description:
//      Digilent PmodKYPD plugged straight into the ZedBoard's JA: columns on JA1-JA4,
//      rows on JA7-JA10. kypd_demo runs unchanged at 100 MHz (0.5 ms per column, 2 ms
//      per scan, 10 ms debounce); the ZedBoard has no 7-segment display, so its LEDs
//      are the output:
//        LD3-LD0  value of the last key typed (0-F)
//        LD6      more than one key held (that press is ignored)
//        LD7      any key held
//      BTNC clears the last key.
//
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
module kypd_zedboard
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: clear
    output wire  [7:0]    o_led,                // LD7-LD0
    //------------------------------------------//---------------------------------------
    // Digilent PmodKYPD on JA                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [3:0]    o_kp_col,             // [0] COL1 (left) .. [3] COL4; low or Z
    input  wire  [3:0]    i_kp_row              // [0] ROW1 (top) .. [3] ROW4
);

    kypd_demo #(.COL_CLKS(50_000)) u_kypd_demo (    // 0.5 ms per column at 100 MHz
        .mclk     ( i_clk_100 ), // [I][1]
        .btn0     ( i_btn_c   ), // [I][1] Clear
        .kp_col   ( o_kp_col  ), // [O][4]
        .kp_row   ( i_kp_row  ), // [I][4]
        .led      ( o_led     ), // [O][8]
        .seg      (           ), // [O][7] (Basys 2 only)
        .dp       (           ), // [O][1]
        .an       (           )); // [O][4]

endmodule
`default_nettype wire
