//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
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
//      A stream is accepted one cycle after it is first seen valid, each full 64-byte
//      block costs one compression, and the padding one or two. o_digest_valid pulses
//      for one cycle with each message's digest, and o_digest holds it until the next
//      one.
//
//      Each compression is sha256_compress, one round per clock: a compression state
//      starts it, waits while its 64 rounds run, and acts on its result, 66 cycles
//      after entering the state (HW-022). Both streams wait meanwhile.
//
//   Submodule topology:
//     sha256_compress (×1)       — shared by the key, inner and outer hashes
//       sha256_hmac_k            — 64 K constants (ROM)
//       sha256_hmac_sigma0/1     — upper sigma 0 and 1
//---------------------------------------------------------------------------------------
`default_nettype none
module sha256_hmac
(   //--------------------------------------//-------------------------------------------
    // Global                               // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          i_clk,             // Clock
    input  wire          i_rst_n,           // Active-low asynchronous reset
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
        S_FULL,                      // compress a full block of stream words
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
    // r_blk alone), so a 0-byte last word is not written.
    wire w_short_key = r_key && w_last && ((r_len + 61'(w_nbytes)) <= 61'd64);
    wire w_skip      = w_short_key && (r_len == 61'd64);

    wire [31:0] w_word = (w_data & w_mask) | ((w_last && !w_short_key) ? w_pad : 32'h0);

    // r_blk with this word written; word 0 starts a new block, so clear the others
    logic [0:15][31:0] w_blk_wr;
    always_comb begin
        w_blk_wr = (r_widx == 5'd0) ? '0 : r_blk;
        w_blk_wr[r_widx[3:0]] = w_word;
    end

    // -------------------------------------------------------------------------
    // Compression input
    // -------------------------------------------------------------------------
    // S_PAD: the 0x80 byte goes in word r_widx if it is not in r_blk yet, and the
    // 64-bit bit length in words 14-15 if they are free; otherwise this block is
    // compressed without the length and a further block follows.
    wire        w_fits     = r_placed ? (r_widx <= 5'd14) : (r_widx <= 5'd13);
    wire [63:0] w_len_bits = {r_len, 3'b000};

    logic [0:15][31:0] w_block;
    logic [255:0]      w_h_out;
    wire               w_c_busy;     // compression rounds running
    wire               w_c_done;     // compression result in w_h_out this cycle
    // The compression states start the core once, then act on w_h_out when it is done
    wire               w_c_state = (r_state == S_KEY_IPAD) || (r_state == S_KEY_OPAD) ||
                                   (r_state == S_FULL)     || (r_state == S_PAD);
    wire               w_c_start = w_c_state && !w_c_busy && !w_c_done;
    always_comb begin
        w_block = r_blk;
        case (r_state)
            S_KEY_IPAD: w_block = r_blk ^ IPAD;
            S_KEY_OPAD: w_block = r_blk ^ OPAD;
            S_PAD: begin
                if (!r_placed && r_widx != 5'd16) w_block[r_widx[3:0]] = 32'h8000_0000;
                if (w_fits) begin
                    w_block[14] = w_len_bits[63:32];
                    w_block[15] = w_len_bits[31:0];
                end
            end
            default: ;
        endcase
    end

    sha256_compress
    u_SHA256_COMPRESS
    (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),
        .i_start (w_c_start),
        .i_h     (r_h),
        .i_block (w_block),
        .o_busy  (w_c_busy),
        .o_done  (w_c_done),
        .o_h     (w_h_out)
    );

    // -------------------------------------------------------------------------
    // Sequencer
    // -------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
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
            o_digest       <= '0;
            o_digest_valid <= 1'b0;
        end else begin
            o_digest_valid <= 1'b0;
            case (r_state)
                S_KEY_IPAD: begin
                    if (w_c_done) begin
                        r_ipad_h <= w_h_out;
                        r_state  <= S_KEY_OPAD;
                    end
                end
                S_KEY_OPAD: begin
                    if (w_c_done) begin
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
                            r_h     <= IV;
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
                    if (w_c_done) begin
                        r_h     <= w_h_out;
                        r_widx  <= '0;
                        r_state <= S_ABSORB;
                    end
                end
                S_PAD: begin
                    if (!w_c_done) begin
                        // compression running
                    end else if (!w_fits) begin
                        r_h      <= w_h_out;
                        r_blk    <= '0;
                        r_widx   <= '0;
                        r_placed <= r_placed || (r_widx != 5'd16);
                    end else if (r_key) begin
                        // Key longer than 64 bytes: K0 = SHA-256(key), zero-padded
                        r_blk   <= {w_h_out, 256'h0};
                        r_h     <= IV;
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
    end

    /* verilator lint_on ASCRANGE */

endmodule : sha256_hmac
`default_nettype wire
