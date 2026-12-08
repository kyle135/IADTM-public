//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sha256_hmac_rnd.sv
//  Module:      sha256_hmac_rnd
//  Description:
//      One SHA-256 compression round (FIPS 180-4, 6.2.2 step 3), combinational. The
//      caller supplies h + K[t] + W[t] already summed (i_hkw), so the round itself is
//      T1 = i_hkw + Sigma1(e) + Ch(e, f, g) and T2 = Sigma0(a) + Maj(a, b, c);
//      a' = T1 + T2, e' = d + T1, and the other working variables shift down.
//
//  Date:        2026-11-29
//---------------------------------------------------------------------------------------
`default_nettype none
module sha256_hmac_rnd
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int N = 32                    // Datapath width in bits
)  (//--------------------------------------//-------------------------------------------
    // Working variables in                 // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [N-1:0] i_a,                // a
    input  wire [N-1:0] i_b,                // b
    input  wire [N-1:0] i_c,                // c
    input  wire [N-1:0] i_d,                // d
    input  wire [N-1:0] i_e,                // e
    input  wire [N-1:0] i_f,                // f
    input  wire [N-1:0] i_g,                // g
    input  wire [N-1:0] i_hkw,              // h + K[t] + W[t]
    //--------------------------------------//-------------------------------------------
    // Working variables out                // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [N-1:0] o_a,                // T1 + T2
    output wire [N-1:0] o_b,                // a
    output wire [N-1:0] o_c,                // b
    output wire [N-1:0] o_d,                // c
    output wire [N-1:0] o_e,                // d + T1
    output wire [N-1:0] o_f,                // e
    output wire [N-1:0] o_g,                // f
    output wire [N-1:0] o_h                 // g
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire [N-1:0] w_sigma0_a;                // Sigma0(a)
    wire [N-1:0] w_sigma1_e;                // Sigma1(e)
    wire [N-1:0] w_ch_efg;                  // Ch(e, f, g)
    wire [N-1:0] w_maj_abc;                 // Maj(a, b, c)
    wire [N-1:0] w_t1;                      // T1
    wire [N-1:0] w_t2;                      // T2

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_t1 = i_hkw + w_sigma1_e + w_ch_efg;
    assign w_t2 = w_sigma0_a + w_maj_abc;

    assign o_a  = w_t1 + w_t2;
    assign o_b  = i_a;
    assign o_c  = i_b;
    assign o_d  = i_c;
    assign o_e  = i_d + w_t1;
    assign o_f  = i_e;
    assign o_g  = i_f;
    assign o_h  = i_g;

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    sha256_hmac_sigma0 #(N) u_SHA256HMAC_Sigma0(i_a, w_sigma0_a);
    sha256_hmac_sigma1 #(N) u_SHA256HMAC_Sigma1(i_e, w_sigma1_e);
    ch                 #(N) u_SHA256HMAC_Ch    (i_e, i_f, i_g, w_ch_efg);
    maj                #(N) u_SHA256HMAC_Maj   (i_a, i_b, i_c, w_maj_abc);

endmodule : sha256_hmac_rnd
`default_nettype wire
