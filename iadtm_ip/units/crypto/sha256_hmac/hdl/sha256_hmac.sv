//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Author: Kyle D. Gilsdorf
//  Description: SHA-256 (FIPS 180-4) and HMAC-SHA-256 (FIPS 198-1) engine.
//
//      A key and a message arrive on two valid/ready streams of 32-bit big-endian
//      words: the first byte of the stream is bits [31:24] of the first word. The last
//      word of a stream carries i_*_last and the number of valid bytes in i_*_bytes,
//      0 to 4 (values above 4 mean 4); the valid bytes are the high-order ones, and
//      the others are ignored. A last word with 0 bytes ends a stream after the words
//      before it, or is an empty stream on its own. i_*_bytes is ignored on the
//      other words, which always carry 4 bytes.
//
//      Key stream: loads the HMAC key. A key of up to 64 bytes is zero-padded to the
//      64-byte block K0; a longer key is hashed first (K0 = SHA-256(key), zero-padded).
//      The engine then compresses K0 ^ ipad and K0 ^ opad once and keeps the two
//      chaining values for every later message, so loading a key costs the key's own
//      hashing plus two compressions. After reset the key is empty (K0 = 0).
//
//      Message stream: hashes one message. i_msg_hmac is sampled with the message's
//      first word (it travels with that word: hold it with i_msg_valid until the word
//      is accepted). 1: o_digest = HMAC-SHA-256(key, message), the inner hash
//      SHA-256((K0 ^ ipad) || message) followed by the outer hash
//      SHA-256((K0 ^ opad) || inner). 0: o_digest = SHA-256(message). The engine adds
//      the SHA-256 padding and the length itself; any message length is accepted.
//
//      One stream is open at a time. In idle the engine starts the key stream if
//      i_key_valid is high, else the message stream if i_msg_valid is high, and
//      takes one word per cycle from it until its last word: the other stream waits.
//      A stream is accepted one cycle after it is first seen valid.
//      o_digest_valid pulses for one cycle with each message's digest, and o_digest
//      holds it until the next one.
//
//      Each compression is sha256_compress, one round per cycle: 66 cycles from one
//      block's start to the next. A full 64-byte block of stream words starts its
//      compression and the engine goes on taking the next block's words meanwhile
//      (the compressor keeps its own copy of the block); the next compression waits
//      for it. The padding blocks, the key blocks and the outer hash each wait for
//      their own compression to finish.
//
//   Submodule topology:
//     sha256_compress (×1)       — shared by the key, inner and outer hashes
//       sha256_hmac_k            — 64 K constants (ROM)
//       sha256_hmac_rnd (×1)     — one compression round
//---------------------------------------------------------------------------------------
`default_nettype none
module sha256_hmac
(   //--------------------------------------//-------------------------------------------
    // Global                               // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          i_clk,             // Clock
    input  wire          i_rst_n,           // Active-low synchronous reset
    //--------------------------------------//-------------------------------------------
    // Key stream                           // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          i_key_valid,       // Key word valid
    output wire          o_key_ready,       // Key word accepted this cycle when valid
    input  wire [31:0]   i_key_data,        // Key word, big-endian
    input  wire          i_key_last,        // Last key word
    input  wire [2:0]    i_key_bytes,       // Valid bytes in the last key word (0..4)
    //--------------------------------------//-------------------------------------------
    // Message stream                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          i_msg_valid,       // Message word valid
    output wire          o_msg_ready,       // Message word accepted this cycle when valid
    input  wire [31:0]   i_msg_data,        // Message word, big-endian
    input  wire          i_msg_last,        // Last message word
    input  wire [2:0]    i_msg_bytes,       // Valid bytes in the last message word (0..4)
    input  wire          i_msg_hmac,        // With the first word: 1 = HMAC, 0 = SHA-256
    //--------------------------------------//-------------------------------------------
    // Result                               // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic [255:0] o_digest,          // Digest, H0 in [255:224]
    output logic         o_digest_valid     // Pulses for one cycle with each digest
);

    // -------------------------------------------------------------------------
    // Constants
    // -------------------------------------------------------------------------
    // SHA-256 initial hash value H0..H7 (FIPS 180-4, 5.3.3)
    localparam logic [255:0] IV = {32'h6a09e667, 32'hbb67ae85, 32'h3c6ef372, 32'ha54ff53a,
                                   32'h510e527f, 32'h9b05688c, 32'h1f83d9ab, 32'h5be0cd19};
    // HMAC pads (FIPS 198-1)
    localparam logic [511:0] IPAD = {64{8'h36}};
    localparam logic [511:0] OPAD = {64{8'h5c}};

    typedef enum logic [2:0] {
        S_KEY_IPAD,                  // compress K0 ^ ipad
        S_KEY_OPAD,                  // compress K0 ^ opad
        S_IDLE,                      // wait for a key or a message
        S_ABSORB,                    // take words from the open stream
        S_FULL,                      // start compressing a full block of stream words
        S_PAD                        // compress the padded last block(s)
    } state_t;

    // Blocks are [0:15] word arrays so that word 0, the first big-endian word, is
    // also the most significant word of the 512-bit block
    /* verilator lint_off ASCRANGE */

    // -------------------------------------------------------------------------
    // State
    // -------------------------------------------------------------------------
    state_t            r_state;
    logic              r_key;        // the open stream is the key (else the message)
    logic              r_hmac;       // the message is HMAC
    logic              r_outer;      // HMAC outer hash in progress
    logic [0:15][31:0] r_blk;        // block being filled; K0 in S_KEY_IPAD/S_KEY_OPAD
    logic [4:0]        r_widx;       // next word of r_blk to write, 0..16
    logic              r_placed;     // the 0x80 padding byte is in r_blk
    logic [60:0]       r_len;        // bytes hashed, including the HMAC K0 ^ ipad block
    logic [255:0]      r_h;          // chaining value
    logic [255:0]      r_ipad_h;     // compression of K0 ^ ipad from IV
    logic [255:0]      r_opad_h;     // compression of K0 ^ opad from IV
    logic              r_wait;       // S_KEY_IPAD/S_KEY_OPAD/S_PAD: compression started
    logic              r_chain;      // S_FULL's compression is running, result to r_h

    // -------------------------------------------------------------------------
    // Open stream
    // -------------------------------------------------------------------------
    assign o_key_ready = (r_state == S_ABSORB) &&  r_key;
    assign o_msg_ready = (r_state == S_ABSORB) && !r_key;

    wire        w_valid = r_key ? i_key_valid : i_msg_valid;
    wire [31:0] w_data  = r_key ? i_key_data  : i_msg_data;
    wire        w_last  = r_key ? i_key_last  : i_msg_last;
    wire [2:0]  w_bytes = r_key ? i_key_bytes : i_msg_bytes;

    logic [2:0]  w_nbytes;           // bytes in this word, 0..4
    logic [31:0] w_mask;             // keeps the valid bytes
    logic [31:0] w_pad;              // 0x80 just after the valid bytes (none in a full word)
    always_comb begin
        w_nbytes = (w_last && w_bytes < 3'd4) ? w_bytes : 3'd4;
        case (w_nbytes)
            3'd0:    begin w_mask = 32'h0000_0000; w_pad = 32'h8000_0000; end
            3'd1:    begin w_mask = 32'hff00_0000; w_pad = 32'h0080_0000; end
            3'd2:    begin w_mask = 32'hffff_0000; w_pad = 32'h0000_8000; end
            3'd3:    begin w_mask = 32'hffff_ff00; w_pad = 32'h0000_0080; end
            default: begin w_mask = 32'hffff_ffff; w_pad = 32'h0000_0000; end
        endcase
    end

    // A key of at most 64 bytes is K0 itself: it ends with this word and is not
    // padded or hashed. After exactly 64 bytes r_blk holds all of it (S_FULL leaves
    // r_blk alone), so a 0-byte last word is not written. The key words before the
    // last carry 4 bytes each, so r_len is a multiple of 4 here and
    // r_len + w_nbytes <= 64 needs no adder.
    wire w_len_lt64  = (r_len[60:6] == '0);
    wire w_len_eq64  = (r_len == 61'd64);
    wire w_short_key = r_key && w_last && (w_len_lt64 || (w_len_eq64 && w_nbytes == 3'd0));
    wire w_skip      = w_short_key && w_len_eq64;

    wire [31:0] w_word = (w_data & w_mask) | ((w_last && !w_short_key) ? w_pad : 32'h0);

    // r_blk with this word written; word 0 starts a new block, so clear the others.
    // Built word by word: XST takes no variable index on the left of an assignment,
    // and sv2v's genvar loops (localparams in generate blocks) do not parse in XST.
    logic [0:15][31:0] w_blk_wr;
    always_comb begin : BLK_WR
        for (int i = 0; i < 16; i++) begin
            w_blk_wr[i] = (r_widx[3:0] == 4'(i)) ? w_word :
                          (r_widx == 5'd0)       ? 32'h0  : r_blk[i];
        end
    end : BLK_WR
    // -------------------------------------------------------------------------
    // Compression input
    // -------------------------------------------------------------------------
    // S_PAD: the 0x80 byte goes in word r_widx if it is not in r_blk yet, and the
    // 64-bit bit length in words 14-15 if they are free; otherwise this block is
    // compressed without the length and a further block follows.
    wire        w_fits     = r_placed ? (r_widx <= 5'd14) : (r_widx <= 5'd13);
    wire [63:0] w_len_bits = {r_len, 3'b000};

    logic [0:15][31:0] c_pad_blk;
    wire  [0:15][31:0] w_block;
    wire  [255:0]      w_h_out;
    wire               w_busy;
    wire               w_done;

    // The padded-key blocks are compressed from IV, the others from r_h
    wire         w_key_blk = (r_state == S_KEY_IPAD) || (r_state == S_KEY_OPAD);
    wire [255:0] w_h_in    = w_key_blk ? IV : r_h;

    // S_FULL starts and moves on; the other compressing states start, then wait
    wire w_start = !w_busy && ((r_state == S_FULL) ||
                               ((w_key_blk || r_state == S_PAD) && !r_wait));
    wire w_mine  = r_wait && w_done;     // this state's compression has finished

    always_comb begin : PAD_BLK
        for (int i = 0; i < 16; i++) begin
            c_pad_blk[i] = (!r_placed && r_widx == 5'(i)) ? 32'h8000_0000 : r_blk[i];
        end
        if (w_fits) begin
            c_pad_blk[14] = w_len_bits[63:32];
            c_pad_blk[15] = w_len_bits[31:0];
        end
    end : PAD_BLK

    assign w_block = (r_state == S_KEY_IPAD) ? (r_blk ^ IPAD) :
                     (r_state == S_KEY_OPAD) ? (r_blk ^ OPAD) :
                     (r_state == S_PAD)      ? c_pad_blk      : r_blk;

    sha256_compress
    u_SHA256_COMPRESS                       //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Compressor                       // Direction, width, description
        //----------------------------------//-------------------------------------------
        .i_clk      ( i_clk     ),          // [I][1]   Clock
        .i_rst_n    ( i_rst_n   ),          // [I][1]   Synchronous reset, active-low
        .i_start    ( w_start   ),          // [I][1]   Capture w_h_in and w_block
        .i_h        ( w_h_in    ),          // [I][256] Chaining value
        .i_block    ( w_block   ),          // [I][512] Block
        .o_busy     ( w_busy    ),          // [O][1]   Compressing
        .o_done     ( w_done    ),          // [O][1]   w_h_out valid
        .o_h        ( w_h_out   ));         // [O][256] Chaining value after the block

    // -------------------------------------------------------------------------
    // Sequencer
    // -------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : SEQUENCER
        if (!i_rst_n) begin
            r_state        <= S_KEY_IPAD;          // derive the empty-key states (K0 = 0)
            r_key          <= 1'b0;
            r_hmac         <= 1'b0;
            r_outer        <= 1'b0;
            r_blk          <= '0;
            r_widx         <= '0;
            r_placed       <= 1'b0;
            r_len          <= '0;
            r_h            <= IV;
            r_ipad_h       <= '0;
            r_opad_h       <= '0;
            r_wait         <= 1'b0;
            r_chain        <= 1'b0;
            o_digest       <= '0;
            o_digest_valid <= 1'b0;
        end else begin
            o_digest_valid <= 1'b0;
            if (w_start && r_state != S_FULL) r_wait <= 1'b1;
            if (w_mine)  r_wait <= 1'b0;
            // A full block's result arrives in whatever state the stream is in. No
            // other compression runs meanwhile, and no state below writes r_h then.
            if (r_chain && w_done) begin
                r_h     <= w_h_out;
                r_chain <= 1'b0;
            end
            case (r_state)
                S_KEY_IPAD: begin
                    if (w_mine) begin
                        r_ipad_h <= w_h_out;
                        r_state  <= S_KEY_OPAD;
                    end
                end
                S_KEY_OPAD: begin
                    if (w_mine) begin
                        r_opad_h <= w_h_out;
                        r_state  <= S_IDLE;
                    end
                end
                S_IDLE: begin
                    r_widx  <= '0;
                    r_outer <= 1'b0;
                    if (i_key_valid) begin
                        r_key   <= 1'b1;
                        r_hmac  <= 1'b0;
                        r_len   <= '0;
                        r_h     <= IV;
                        r_state <= S_ABSORB;
                    end else if (i_msg_valid) begin
                        r_key   <= 1'b0;
                        r_hmac  <= i_msg_hmac;
                        r_len   <= i_msg_hmac ? 61'd64 : 61'd0;  // HMAC: the K0 ^ ipad block
                        r_h     <= i_msg_hmac ? r_ipad_h : IV;
                        r_state <= S_ABSORB;
                    end
                end
                S_ABSORB: begin
                    if (w_valid) begin
                        r_len <= r_len + 61'(w_nbytes);
                        if (w_short_key) begin
                            if (!w_skip) begin
                                r_blk <= w_blk_wr;
                            end
                            r_state <= S_KEY_IPAD;
                        end else begin
                            r_blk  <= w_blk_wr;
                            r_widx <= r_widx + 5'd1;
                            if (w_last) begin
                                r_placed <= (w_nbytes != 3'd4);
                                r_state  <= S_PAD;
                            end else if (r_widx == 5'd15) begin
                                r_state  <= S_FULL;
                            end
                        end
                    end
                end
                S_FULL: begin
                    if (w_start) begin
                        r_chain <= 1'b1;
                        r_widx  <= '0;
                        r_state <= S_ABSORB;
                    end
                end
                S_PAD: begin
                    if (!w_mine) begin
                        // compression not started or not finished
                    end else if (!w_fits) begin
                        r_h      <= w_h_out;
                        r_blk    <= '0;
                        r_widx   <= '0;
                        r_placed <= r_placed || (r_widx != 5'd16);
                    end else if (r_key) begin
                        // Key longer than 64 bytes: K0 = SHA-256(key), zero-padded
                        r_blk   <= {w_h_out, 256'h0};
                        r_state <= S_KEY_IPAD;
                    end else if (r_hmac && !r_outer) begin
                        // Inner hash done: outer = SHA-256((K0 ^ opad) || inner), whose
                        // single remaining block is the inner digest, padded, 96 bytes long
                        r_blk    <= {w_h_out, 256'h0};
                        r_widx   <= 5'd8;
                        r_placed <= 1'b0;
                        r_len    <= 61'd96;
                        r_h      <= r_opad_h;
                        r_outer  <= 1'b1;
                    end else begin
                        o_digest       <= w_h_out;
                        o_digest_valid <= 1'b1;
                        r_state        <= S_IDLE;
                    end
                end
                default: r_state <= S_IDLE;
            endcase
        end
    end : SEQUENCER

    /* verilator lint_on ASCRANGE */

endmodule : sha256_hmac
`default_nettype wire
