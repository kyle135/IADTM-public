



//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Description: SHA-256 message schedule (W) expander.
//               Converts 16 input message words W[0..15] into the full 64-word
//               schedule W[0..63] used during SHA-256 compression.
//
//               Lowercase sigma functions (message schedule):
//                 σ0(x) = ROTR7(x)  ⊕ ROTR18(x) ⊕ (x >> 3)
//                 σ1(x) = ROTR17(x) ⊕ ROTR19(x) ⊕ (x >> 10)
//               W[t]   = σ1(W[t-2]) + W[t-7] + σ0(W[t-15]) + W[t-16]  for t=16..63
//---------------------------------------------------------------------------------------
`default_nettype none
module sha256_hmac_w
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int N  = 32,                  // Datapath width in bits
    parameter int R  = 64,                  // Total schedule words (rounds)
    parameter int Rs = $clog2(R)            // Iterator width
)  (//--------------------------------------//-------------------------------------------
    // Inputs                               // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [N-1:0] msg[16],            // 16 big-endian message words from the block
    //--------------------------------------//-------------------------------------------
    // Outputs                              // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [N-1:0] W[R]               // 64 message schedule words
);

    // -------------------------------------------------------------------------
    // W[0..15] = message words directly
    // -------------------------------------------------------------------------
    genvar m;
    generate
        for (m = 0; m < 16; m++) begin : gen_w_msg
            assign W[m] = msg[m];
        end
    endgenerate

    // -------------------------------------------------------------------------
    // W[16..63] = σ1(W[t-2]) + W[t-7] + σ0(W[t-15]) + W[t-16]
    //   ROTR_n(x) = {x[n-1:0], x[31:n]}
    //   σ0: ROTR7 ^ ROTR18 ^ SHR3
    //   σ1: ROTR17 ^ ROTR19 ^ SHR10
    // -------------------------------------------------------------------------
    genvar t;
    generate
        for (t = 16; t < R; t++) begin : gen_w_ext
            wire [N-1:0] s0 = {W[t-15][ 6:0], W[t-15][31: 7]}   // ROTR7
                             ^{W[t-15][17:0], W[t-15][31:18]}    // ROTR18
                             ^(W[t-15] >> 3);                     // SHR3
            wire [N-1:0] s1 = {W[t- 2][16:0], W[t- 2][31:17]}   // ROTR17
                             ^{W[t- 2][18:0], W[t- 2][31:19]}    // ROTR19
                             ^(W[t- 2] >> 10);                    // SHR10
            assign W[t] = s1 + W[t-7] + s0 + W[t-16];
        end
    endgenerate

endmodule : sha256_hmac_w
`default_nettype wire
`default_nettype wire