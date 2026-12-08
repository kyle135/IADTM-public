//---------------------------------------------------------------------------------------
//  File:        count_leading_zeros.sv
//  Module:      count_leading_zeros
//  Description: Parameterized leading-zero counter for D-bit input. Outputs the number
//               of consecutive 0s starting from the MSB of 'a'.
//
//  Implementation history: this was originally a hierarchical pairwise-encode-and-
//  combine reduction tree (generate-for over genvar), which had two independent
//  problems discovered while bringing up ml505_xc5vlx50t (the first XST-targeted
//  consumer of this module - previously only exercised via Quartus):
//    1. XST 14.7's Verilog parser rejects the localparam-based genvar lowering
//       sv2v emits for a generate-for with an indexed part-select in the loop body.
//    2. The tree's final combining stage was hardcoded for exactly 2 elements,
//       which only happens to be correct when D=32 (2^5, needing exactly 5 binary
//       reduction stages, of which only 4 were generated plus one hardcoded final
//       stage) - it silently dropped information for any other D, including D=48
//       as used by floating_point_multiply's product normalization.
//  Replaced with a direct definitional scan (a `for` loop in a function, the same
//  XST-compatible pattern used by math_common_pkg::clog2): genuinely correct for
//  any D, not just D=32, and avoids generate-for/genvar entirely.
//
//  Output width: S = clog2(D+1), not clog2(D). The count can be D itself (an all-zero
//  or all-one input), which needs one more bit than clog2(D) when D is a power of two;
//  with clog2(D) a count of 32 for D=32 wrapped to 0.
//
//  Parameters:  D                - Input width in bits (default: 32)
//  Inputs:      a [D-1:0]        - Input vector
//  Outputs:     c [S-1:0]        - Number of leading zeros (S = clog2(D+1), 0..D)
//
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  Date:        2025-08-08
//---------------------------------------------------------------------------------------
`default_nettype wire
import math_common_pkg::clog2;
module count_leading_zeros
#(  //----------------------------------//-------------------------------------
    // Parameter(s)                     // Descriptions
    //----------------------------------//-------------------------------------
    parameter int D = 32,               // Integer Width in bits.
    parameter int S = clog2(D+1)        // Output width in bits.
)  (//----------------------------------//-------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//-------------------------------------
    input  wire [D-1:0] a,              // Input vector
    //----------------------------------//-------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//-------------------------------------
    output wire [S-1:0] c               // Number of leading zeros
);

    //-----------------------------------------------------------------------------------
    // Combinational Logic
    //-----------------------------------------------------------------------------------
    function automatic [S-1:0] count_leading_zeros_fn(input [D-1:0] value);
        integer i;
        reg found_one;
        begin
            count_leading_zeros_fn = 0;
            found_one = 1'b0;
            for (i = D - 1; i >= 0; i = i - 1) begin
                if (!found_one && !value[i])
                    count_leading_zeros_fn = count_leading_zeros_fn + 1;
                else
                    found_one = 1'b1;
            end
        end
    endfunction

    assign c = count_leading_zeros_fn(a);

    //-----------------------------------------------------------------------------------
    // Parameter Checks
    //-----------------------------------------------------------------------------------
    initial begin
        if (D < 1) begin
            $error("Error: Parameter D must be at least 1. Current value: %0d", D);
            $finish;
        end
        if (S != clog2(D+1)) begin
            $error("Error: Parameter S must be equal to clog2(D+1). Current value: S=%0d, D=%0d", S, D);
            $finish;
        end
    end
endmodule : count_leading_zeros
`default_nettype wire
