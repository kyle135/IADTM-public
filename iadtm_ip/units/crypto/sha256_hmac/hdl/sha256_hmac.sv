//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Description: SHA-256 hash core (fully-unrolled combinational pipeline).
//               Accepts a pre-padded 512-bit message block, produces a 256-bit
//               SHA-256 digest on the cycle following `start`.
//               For HMAC, the caller pre-pads with ipad/opad as per FIPS 198-1.
//
//   Submodule topology:
//     sha256_hmac_k  — 64 K constants (ROM)
//     sha256_hmac_w  — W[0..63] message schedule expander
//     sha256_hmac_rnd (×64) — single compression round
//     sha256_hmac_sigma0/sigma1 — inside sha256_hmac_rnd
//     ch / maj / ror              — inside sha256_hmac_rnd
//---------------------------------------------------------------------------------------
`default_nettype none
module sha256_hmac
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int N  = 32,                  // Datapath width in bits
    parameter int R  = 64,                  // Rounds per hash (SHA-256 = 64)
    parameter int Rs = $clog2(R)            // Round-index width in bits
)  (//--------------------------------------//-------------------------------------------
    // Global                               // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          clk,               // Clock
    input  wire          rst_n,              // Active-low synchronous reset
    //--------------------------------------//-------------------------------------------
    // Control                              // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          start,             // Pulse: latch msg and compute new hash
    input  wire [511:0]  msg,               // 512-bit message block (big-endian, pre-padded)
    //--------------------------------------//-------------------------------------------
    // Result                               // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic [255:0] hash,              // SHA-256 digest (valid one cycle after start)
    output logic         done               // Pulses one cycle after start
);

    // -------------------------------------------------------------------------
    // SHA-256 initial hash values H0–H7 (first 32 bits of fractional parts
    // of the square roots of the first 8 prime numbers)
    // -------------------------------------------------------------------------
    localparam [N-1:0] H0 = 32'h6A09E667;
    localparam [N-1:0] H1 = 32'hBB67AE85;
    localparam [N-1:0] H2 = 32'h3C6EF372;
    localparam [N-1:0] H3 = 32'hA54FF53A;
    localparam [N-1:0] H4 = 32'h510E527F;
    localparam [N-1:0] H5 = 32'h9B05688C;
    localparam [N-1:0] H6 = 32'h1F83D9AB;
    localparam [N-1:0] H7 = 32'h5BE0CD19;

    // -------------------------------------------------------------------------
    // Internal wires
    // -------------------------------------------------------------------------
    wire [N-1:0] msg_w[16];          // unpacked message words
    wire [N-1:0] K[R];               // K round constants
    wire [N-1:0] W[R];               // W message schedule

    // Round-chain state (index 0 = init values, index R = final values)
    wire [N-1:0] a_c[R+1];
    wire [N-1:0] b_c[R+1];
    wire [N-1:0] c_c[R+1];
    wire [N-1:0] d_c[R+1];
    wire [N-1:0] e_c[R+1];
    wire [N-1:0] f_c[R+1];
    wire [N-1:0] g_c[R+1];
    wire [N-1:0] h_c[R+1];

    // -------------------------------------------------------------------------
    // Unpack 512-bit message block into 16 big-endian 32-bit words
    // -------------------------------------------------------------------------
    genvar m;
    generate
        for (m = 0; m < 16; m++) begin : gen_msg
            assign msg_w[m] = msg[511 - m*32 -: 32];
        end
    endgenerate

    // -------------------------------------------------------------------------
    // Seed the compression chain with initial hash values
    // -------------------------------------------------------------------------
    assign a_c[0] = H0;
    assign b_c[0] = H1;
    assign c_c[0] = H2;
    assign d_c[0] = H3;
    assign e_c[0] = H4;
    assign f_c[0] = H5;
    assign g_c[0] = H6;
    assign h_c[0] = H7;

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
    // Register final hash = H_init + compression outputs
    // -------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            hash <= 256'd0;
            done <= 1'b0;
        end else begin
            done <= start;
            if (start)
                hash <= {H0 + a_c[R], H1 + b_c[R], H2 + c_c[R], H3 + d_c[R],
                         H4 + e_c[R], H5 + f_c[R], H6 + g_c[R], H7 + h_c[R]};
        end
    end

endmodule : sha256_hmac
`default_nettype wire
