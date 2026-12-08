//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sha256_compress.sv
//  Module:      sha256_compress
//  Description:
//      SHA-256 compression function (FIPS 180-4, 6.2.2), one round per cycle. A cycle
//      with i_start high (allowed only while o_busy is low) captures the chaining
//      value i_h and the 512-bit block i_block; the next 64 cycles run rounds 0-63,
//      and in the cycle after them o_done is high and o_h = i_h + the compression
//      output. o_busy is high from the cycle after i_start through the o_done cycle,
//      so a new block can start in the cycle after o_done: 66 cycles per block from
//      one i_start to the next. o_h is valid only while o_done is high. i_h and
//      i_block need not be held after i_start.
//
//      The message schedule is a 16-word window: round t uses its first word, W[t],
//      and appends W[t+16] = s1(W[t+14]) + W[t+9] + s0(W[t+1]) + W[t]. The sum
//      h + K[t] + W[t] of each round is formed one cycle ahead, from g, K[t+1] and
//      W[t+1], so the round path is three additions to T1 and one more to a and e.
//
//   Submodule topology:
//     sha256_hmac_k    — 64 K constants (ROM)
//     sha256_hmac_rnd  — one compression round (Sigma0/Sigma1, Ch, Maj)
//
//  Date:        2026-11-29
//---------------------------------------------------------------------------------------
`default_nettype none
module sha256_compress
(   //--------------------------------------//-------------------------------------------
    // Clocks and resets                    // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          i_clk,             // Clock
    input  wire          i_rst_n,           // Active-low synchronous reset
    //--------------------------------------//-------------------------------------------
    // Block in                             // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          i_start,           // Capture i_h and i_block (o_busy low)
    input  wire [255:0]  i_h,               // Chaining value H0..H7 (H0 in [255:224])
    input  wire [511:0]  i_block,           // Block, big-endian (word 0 in [511:480])
    //--------------------------------------//-------------------------------------------
    // Result                               // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic         o_busy,            // A block is being compressed
    output logic         o_done,            // o_h is valid this cycle
    output logic [255:0] o_h                // Chaining value after the block
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int N      = 32;             // Word width
    localparam int R      = 64;             // Rounds per block
    localparam int RS     = $clog2(R);      // Round-index width
    localparam int W_LAST = 15;             // Last word of the schedule window

    // Words are [0:n] arrays so that word 0 is also the most significant word
    /* verilator lint_off ASCRANGE */

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic                r_active;          // compressing (o_busy)
    logic [RS:0]         r_rnd;             // round in progress, R in the o_done cycle
    logic [0:7][N-1:0]   r_hin;             // chaining value at i_start
    logic [0:7][N-1:0]   r_v;               // working variables a..h
    logic [0:15][N-1:0]  r_w;               // schedule window, W[t]..W[t+15]
    logic [N-1:0]        r_hkw;             // h + K[t] + W[t] for round t

    wire  [N-1:0]        w_k[R];            // round constants
    wire  [0:7][N-1:0]   w_h_in;            // i_h as words
    wire  [0:15][N-1:0]  w_blk_in;          // i_block as words
    wire  [0:7][N-1:0]   w_v_nxt;           // working variables after round r_rnd
    wire  [N-1:0]        w_k_nxt;           // K[t+1] (K[0] after the last round: unused)
    wire  [N-1:0]        w_s0;              // s0(W[t+1])
    wire  [N-1:0]        w_s1;              // s1(W[t+14])
    wire  [N-1:0]        w_w_new;           // W[t+16]

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_h_in   = i_h;
    assign w_blk_in = i_block;

    assign w_k_nxt  = w_k[RS'(r_rnd[RS-1:0] + 1'b1)];

    // Lowercase sigmas of the message schedule
    assign w_s0     = {r_w[1][6:0],   r_w[1][31:7]}
                    ^ {r_w[1][17:0],  r_w[1][31:18]}
                    ^ (r_w[1] >> 3);
    assign w_s1     = {r_w[14][16:0], r_w[14][31:17]}
                    ^ {r_w[14][18:0], r_w[14][31:19]}
                    ^ (r_w[14] >> 10);
    assign w_w_new  = w_s1 + r_w[9] + w_s0 + r_w[0];

    assign o_busy   = r_active;
    assign o_done   = r_active && r_rnd[RS];

    always_comb begin : RESULT
        for (int i = 0; i < 8; i++) o_h[255 - 32*i -: 32] = r_hin[i] + r_v[i];
    end : RESULT

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : ROUNDS
        if (!i_rst_n) begin
            r_active <= 1'b0;
            r_rnd    <= '0;
            r_hin    <= '0;
            r_v      <= '0;
            r_w      <= '0;
            r_hkw    <= '0;
        end
        else if (i_start && !r_active) begin
            r_active <= 1'b1;
            r_rnd    <= '0;
            r_hin    <= w_h_in;
            r_v      <= w_h_in;
            r_w      <= w_blk_in;
            r_hkw    <= w_h_in[7] + w_k[0] + w_blk_in[0];
        end
        else if (r_active) begin
            if (r_rnd[RS]) begin
                r_active <= 1'b0;
            end
            else begin
                r_rnd    <= r_rnd + 1'b1;
                r_v      <= w_v_nxt;
                r_w      <= {r_w[1:W_LAST], w_w_new};
                r_hkw    <= r_v[6] + w_k_nxt + r_w[1];   // next round's h is this g
            end
        end
    end : ROUNDS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    sha256_hmac_k
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .N          ( N         ),          // Word width
        .R          ( R         ))          // Rounds
    u_SHA256HMAC_K                          //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Constants                        // Direction, width, description
        //----------------------------------//-------------------------------------------
        .K          ( w_k       ));         // [O][N]x64 K[0..63]

    sha256_hmac_rnd
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .N          ( N         ))          // Word width
    u_SHA256HMAC_RND                        //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Working variables                // Direction, width, description
        //----------------------------------//-------------------------------------------
        .i_a        ( r_v[0]    ),          // [I][N]   a
        .i_b        ( r_v[1]    ),          // [I][N]   b
        .i_c        ( r_v[2]    ),          // [I][N]   c
        .i_d        ( r_v[3]    ),          // [I][N]   d
        .i_e        ( r_v[4]    ),          // [I][N]   e
        .i_f        ( r_v[5]    ),          // [I][N]   f
        .i_g        ( r_v[6]    ),          // [I][N]   g
        .i_hkw      ( r_hkw     ),          // [I][N]   h + K[t] + W[t]
        .o_a        ( w_v_nxt[0]),          // [O][N]   a'
        .o_b        ( w_v_nxt[1]),          // [O][N]   b'
        .o_c        ( w_v_nxt[2]),          // [O][N]   c'
        .o_d        ( w_v_nxt[3]),          // [O][N]   d'
        .o_e        ( w_v_nxt[4]),          // [O][N]   e'
        .o_f        ( w_v_nxt[5]),          // [O][N]   f'
        .o_g        ( w_v_nxt[6]),          // [O][N]   g'
        .o_h        ( w_v_nxt[7]));         // [O][N]   h'

    /* verilator lint_on ASCRANGE */

endmodule : sha256_compress
`default_nettype wire
