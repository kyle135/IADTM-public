//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Description: SHA-256 compression function (FIPS 180-4, 6.2.2), one round per clock:
//               o_h = i_h + 64 rounds of compression of one 512-bit block starting from
//               the chaining value i_h. A message is hashed by starting from the initial
//               hash value and chaining o_h into i_h for each padded block; sha256_hmac
//               sequences the blocks.
//
//      Handshake: in a cycle with i_start high and o_busy and o_done low, the core loads
//      i_h and i_block. The 64 rounds run in the next 64 cycles (o_busy high), and o_done
//      is high for the one cycle after them, with o_h valid. A compression therefore
//      takes 66 cycles from the start cycle to the cycle after o_done. i_start is
//      ignored while o_busy or o_done is high, and i_h and i_block are needed only in the
//      start cycle.
//
//      The message schedule is a 16-word window: in round t, r_w[0] holds W[t] and
//      r_w[j] W[t+j], and W[t+16] = s1(W[t+14]) + W[t+9] + s0(W[t+1]) + W[t] enters at
//      r_w[15]. (HW-022: this replaces the fully unrolled 64-round datapath, which took
//      22,303 LUTs and closed at 2.45 MHz on an Artix-7.)
//
//   Submodule topology:
//     sha256_hmac_k              — 64 K constants (ROM), indexed by the round counter
//     sha256_hmac_sigma0/sigma1  — upper sigma 0 and 1 of the round
//     ch / maj                   — round choice and majority (crypto/common)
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
    input  wire          i_clk,             // Clock
    input  wire          i_rst_n,           // Active-low asynchronous reset
    input  wire          i_start,           // Load i_h and i_block and start (when idle)
    input  wire [255:0]  i_h,               // Chaining value H0..H7 (H0 in [255:224])
    input  wire [511:0]  i_block,           // Message block, big-endian (word 0 in [511:480])
    output wire          o_busy,            // The 64 rounds are running
    output wire          o_done,            // One cycle after the last round; o_h is valid
    output wire [255:0]  o_h                // Chaining value after this block
);

    // -------------------------------------------------------------------------
    // State
    // -------------------------------------------------------------------------
    logic          r_busy;                  // rounds running
    logic          r_done;                  // result cycle
    logic [Rs-1:0] r_round;                 // round being computed
    logic [N-1:0]  r_hin [8];               // chaining value the block started from
    logic [N-1:0]  r_s   [8];               // working variables a..h
    logic [N-1:0]  r_w   [16];              // message schedule window, W[t]..W[t+15]

    // -------------------------------------------------------------------------
    // Round t: T1 = h + S1(e) + Ch(e,f,g) + K[t] + W[t], T2 = S0(a) + Maj(a,b,c)
    // -------------------------------------------------------------------------
    wire [N-1:0] K [R];                     // round constants
    wire [N-1:0] w_sigma0_a;                // S0(a)
    wire [N-1:0] w_sigma1_e;                // S1(e)
    wire [N-1:0] w_ch_efg;                  // Ch(e, f, g)
    wire [N-1:0] w_maj_abc;                 // Maj(a, b, c)
    wire [N-1:0] w_t1 = r_s[7] + w_sigma1_e + w_ch_efg + K[r_round] + r_w[0];
    wire [N-1:0] w_t2 = w_sigma0_a + w_maj_abc;

    sha256_hmac_k      #(.N(N), .R(R), .Rs(Rs)) u_SHA256HMAC_K      (.K(K));
    sha256_hmac_sigma0 #(N)                     u_SHA256HMAC_Sigma0 (r_s[0], w_sigma0_a);
    sha256_hmac_sigma1 #(N)                     u_SHA256HMAC_Sigma1 (r_s[4], w_sigma1_e);
    ch                 #(N)                     u_SHA256HMAC_Ch     (r_s[4], r_s[5], r_s[6], w_ch_efg);
    maj                #(N)                     u_SHA256HMAC_Maj    (r_s[0], r_s[1], r_s[2], w_maj_abc);

    // -------------------------------------------------------------------------
    // Schedule: W[t+16] = s1(W[t+14]) + W[t+9] + s0(W[t+1]) + W[t]
    //   s0 = ROTR7 ^ ROTR18 ^ SHR3, s1 = ROTR17 ^ ROTR19 ^ SHR10
    // -------------------------------------------------------------------------
    wire [N-1:0] w_s0 = {r_w[ 1][ 6:0], r_w[ 1][31: 7]}
                      ^ {r_w[ 1][17:0], r_w[ 1][31:18]}
                      ^ (r_w[ 1] >> 3);
    wire [N-1:0] w_s1 = {r_w[14][16:0], r_w[14][31:17]}
                      ^ {r_w[14][18:0], r_w[14][31:19]}
                      ^ (r_w[14] >> 10);
    wire [N-1:0] w_next = w_s1 + r_w[9] + w_s0 + r_w[0];

    // -------------------------------------------------------------------------
    // Outputs
    // -------------------------------------------------------------------------
    assign o_busy = r_busy;
    assign o_done = r_done;
    assign o_h    = {r_hin[0] + r_s[0], r_hin[1] + r_s[1], r_hin[2] + r_s[2], r_hin[3] + r_s[3],
                     r_hin[4] + r_s[4], r_hin[5] + r_s[5], r_hin[6] + r_s[6], r_hin[7] + r_s[7]};

    // -------------------------------------------------------------------------
    // Sequencer
    // -------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_busy  <= 1'b0;
            r_done  <= 1'b0;
            r_round <= '0;
            for (int j = 0; j < 8; j++) begin
                r_hin[j] <= '0;
                r_s[j]   <= '0;
            end
            for (int j = 0; j < 16; j++)
                r_w[j] <= '0;
        end else begin
            r_done <= 1'b0;
            if (r_busy) begin
                // a..h after round r_round
                r_s[0] <= w_t1 + w_t2;
                r_s[1] <= r_s[0];
                r_s[2] <= r_s[1];
                r_s[3] <= r_s[2];
                r_s[4] <= r_s[3] + w_t1;
                r_s[5] <= r_s[4];
                r_s[6] <= r_s[5];
                r_s[7] <= r_s[6];
                // slide the schedule window
                for (int j = 0; j < 15; j++)
                    r_w[j] <= r_w[j + 1];
                r_w[15] <= w_next;
                r_round <= r_round + 1'b1;
                if (r_round == Rs'(R - 1)) begin
                    r_busy <= 1'b0;
                    r_done <= 1'b1;
                end
            end else if (i_start && !r_done) begin
                for (int j = 0; j < 8; j++) begin
                    r_hin[j] <= i_h[255 - 32*j -: 32];
                    r_s[j]   <= i_h[255 - 32*j -: 32];
                end
                for (int j = 0; j < 16; j++)
                    r_w[j] <= i_block[511 - 32*j -: 32];
                r_round <= '0;
                r_busy  <= 1'b1;
            end
        end
    end

endmodule : sha256_compress
`default_nettype wire
