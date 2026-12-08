//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sha256_hmac_sigma0.sv
//  Module:      sha256_hmac_sigma0
//  Description:
//      SHA-256 upper-case Sigma0 (FIPS 180-4, 4.1.2):
//      ROTR2(x) ^ ROTR13(x) ^ ROTR22(x). The rotations are fixed bit selects.
//
//  Date:        2026-11-29
//---------------------------------------------------------------------------------------
`default_nettype none
module sha256_hmac_sigma0
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int N = 32                    // Datapath width in bits (> 22)
)  (//--------------------------------------//-------------------------------------------
    // Ports                                // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [N-1:0] x,                  // Operand
    output wire [N-1:0] z                   // Sigma0(x)
);

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign z = {x[1:0], x[N-1:2]}              // ROTR2
             ^ {x[12:0], x[N-1:13]}            // ROTR13
             ^ {x[21:0], x[N-1:22]};           // ROTR22

endmodule : sha256_hmac_sigma0
`default_nettype wire
