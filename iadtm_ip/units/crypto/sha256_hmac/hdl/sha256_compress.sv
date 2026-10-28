//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Description: SHA-256 compression function (FIPS 180-4, 6.2.2), fully unrolled and
//               combinational: h_out = h_in + 64 rounds of compression of one 512-bit
//               block starting from the chaining value h_in. A message is hashed by
//               starting from the initial hash value and chaining h_out into h_in for
//               each padded block; sha256_hmac sequences the blocks.
//
//   Submodule topology:
//     sha256_hmac_k  — 64 K constants (ROM)
//     sha256_hmac_w  — W[0..63] message schedule expander
//     sha256_hmac_rnd (×64) — single compression round
//     sha256_hmac_sigma0/sigma1 — inside sha256_hmac_rnd
//     ch / maj / ror              — inside sha256_hmac_rnd
//---------------------------------------------------------------------------------------
`default_nettype none
module sha256_compress
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int N  = 32,                  // Datapath width in bits
    parameter int R  = 64,                  // Rounds per block (SHA-256 = 64)
    parameter int Rs = $clog2(R)            // Round-index width in bits
)  (//--------------------------------------//-------------------------------------------
    // Ports                                // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [255:0]  h_in,              // Chaining value H0..H7 (H0 in [255:224])
    input  wire [511:0]  block,             // Message block, big-endian (word 0 in [511:480])
    output wire [255:0]  h_out              // Chaining value after this block
);

    // -------------------------------------------------------------------------
    // Internal wires
    // -------------------------------------------------------------------------
    wire [N-1:0] msg_w[16];          // unpacked message words
    wire [N-1:0] H[8];               // chaining value words
    wire [N-1:0] K[R];               // K round constants
    wire [N-1:0] W[R];               // W message schedule

    // Round-chain state (index 0 = chaining value, index R = after the last round)
    wire [N-1:0] a_c[R+1];
    wire [N-1:0] b_c[R+1];
    wire [N-1:0] c_c[R+1];
    wire [N-1:0] d_c[R+1];
    wire [N-1:0] e_c[R+1];
    wire [N-1:0] f_c[R+1];
    wire [N-1:0] g_c[R+1];
    wire [N-1:0] h_c[R+1];

    // -------------------------------------------------------------------------
    // Unpack the block into 16 and the chaining value into 8 big-endian words
    // -------------------------------------------------------------------------
    genvar m;
    generate
        for (m = 0; m < 16; m++) begin : gen_msg
            assign msg_w[m] = block[511 - m*32 -: 32];
        end
        for (m = 0; m < 8; m++) begin : gen_h
            assign H[m] = h_in[255 - m*32 -: 32];
        end
    endgenerate

    // -------------------------------------------------------------------------
    // Seed the compression chain with the chaining value
    // -------------------------------------------------------------------------
    assign a_c[0] = H[0];
    assign b_c[0] = H[1];
    assign c_c[0] = H[2];
    assign d_c[0] = H[3];
    assign e_c[0] = H[4];
    assign f_c[0] = H[5];
    assign g_c[0] = H[6];
    assign h_c[0] = H[7];

    // -------------------------------------------------------------------------
    // Submodule instances
    // -------------------------------------------------------------------------
    sha256_hmac_k
    #(.N(N), .R(R), .Rs(Rs))
    u_SHA256HMAC_K
    (.K(K));

    sha256_hmac_w
    #(.N(N), .R(R), .Rs(Rs))
    u_SHA256HMAC_W
    (.msg(msg_w), .W(W));

    // -------------------------------------------------------------------------
    // 64 unrolled compression rounds
    // -------------------------------------------------------------------------
    genvar i;
    generate
        for (i = 0; i < R; i++) begin : gen_rnd
            sha256_hmac_rnd
            #(.N(N), .R(R))
            u_RND
            (
                .a     (a_c[i]),   .b     (b_c[i]),
                .c     (c_c[i]),   .d     (d_c[i]),
                .e     (e_c[i]),   .f     (f_c[i]),
                .g     (g_c[i]),   .h     (h_c[i]),
                .i     (N'(i)),
                .K     (K),        .W     (W),
                .a_out (a_c[i+1]), .b_out (b_c[i+1]),
                .c_out (c_c[i+1]), .d_out (d_c[i+1]),
                .e_out (e_c[i+1]), .f_out (f_c[i+1]),
                .g_out (g_c[i+1]), .h_out (h_c[i+1])
            );
        end
    endgenerate

    // -------------------------------------------------------------------------
    // Next chaining value = chaining value + compression outputs
    // -------------------------------------------------------------------------
    assign h_out = {H[0] + a_c[R], H[1] + b_c[R], H[2] + c_c[R], H[3] + d_c[R],
                    H[4] + e_c[R], H[5] + f_c[R], H[6] + g_c[R], H[7] + h_c[R]};

endmodule : sha256_compress
`default_nettype wire
