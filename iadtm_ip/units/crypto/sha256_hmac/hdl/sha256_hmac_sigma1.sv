//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sha256_hmac_sigma1.sv
//  Module:      sha256_hmac_sigma1
//  Description:
//      SHA-256 upper-case Sigma1 (FIPS 180-4, 4.1.2):
//      ROTR6(x) ^ ROTR11(x) ^ ROTR25(x). The rotations are fixed bit selects.
//
//  Date:        2026-11-29
//---------------------------------------------------------------------------------------
`default_nettype none
module sha256_hmac_sigma1
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int N = 32                    // Datapath width in bits (> 25)
)  (//--------------------------------------//-------------------------------------------
    // Ports                                // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [N-1:0] x,                  // Operand
    output wire [N-1:0] z                   // Sigma1(x)
);

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign z = {x[5:0], x[N-1:6]}              // ROTR6
             ^ {x[10:0], x[N-1:11]}            // ROTR11
             ^ {x[24:0], x[N-1:25]};           // ROTR25

endmodule : sha256_hmac_sigma1
`default_nettype wire
