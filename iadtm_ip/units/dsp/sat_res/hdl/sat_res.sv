//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sat_res.sv
//  Module:      sat_res
//  Description:
//      Combinational signed resize of a W_INT-bit value to W_OUT bits:
//
//        widening (W_OUT > W_INT)  sign-extends
//        equal widths              passes the value through
//        narrowing (W_OUT < W_INT) a value that fits in W_OUT signed bits passes
//                                  through; one that does not is clamped to the
//                                  W_OUT range (SATURATE = 1: +MAX for a positive
//                                  value, -MIN for a negative one) or wraps to its
//                                  low W_OUT bits (SATURATE = 0)
//
//      o_overflow is high when i_x does not fit in W_OUT signed bits, in either mode.
//      The logic is in inc/sat_res.svh (sat_resize, sat_resize_overflow), which other
//      modules can include to use it inline.
//---------------------------------------------------------------------------------------
`default_nettype none

module sat_res
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int W_INT    = 18,                // Input width (signed), at least 1
    parameter int W_OUT    = 16,                // Output width (signed), at least 1
    parameter bit SATURATE = 1'b1               // 1: clamp on overflow; 0: keep the low W_OUT bits
)  (//------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire signed [W_INT-1:0] i_x,         // Value to resize
    output wire signed [W_OUT-1:0] o_y,         // Resized value
    output wire                    o_overflow   // i_x does not fit in W_OUT signed bits
);

    `include "sat_res.svh"

    assign o_y        = sat_resize(i_x);
    assign o_overflow = sat_resize_overflow(i_x);

endmodule : sat_res
`default_nettype wire
