//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        sha256_hmac_tb.sv
// Module:      sha256_hmac_tb
// Description: Self-checking testbench for the sha256_hmac SHA-256 / HMAC-SHA-256 engine.
//
// The reference model (ref_sha256, ref_hmac) works on byte queues straight from FIPS
// 180-4 and FIPS 198-1, and is itself checked against the known-answer vectors first.
// Every digest is compared with the model, or with a published vector:
//   M: the model against the NIST and RFC 4231 vectors (no DUT).
//   K: SHA-256 of "", "abc", the 448-bit and 896-bit NIST messages and one million
//      'a' (a 25-bit length); HMAC with the empty key after reset; RFC 4231 cases 1-7
//      (case 5 truncated to 128 bits; cases 6-7 hash a 131-byte key).
//   S: every message length 0-200 for SHA-256 and for HMAC, and every key length
//      0-200, so every padding case (0x80 byte in the last data word or the next one,
//      length in the same block or a further one) is hit for the message, the key
//      hash and the inner hash. Lengths that are a multiple of 4 are also sent with
//      an extra 0-byte last word, including the 64-byte key that must not be hashed.
//   L: latency of the documented 1 + min(B, 16) + 66 * (floor((B-1)/16) + P (+1 for
//      HMAC)) cycles: words after the first 16 arrive while full blocks compress.
//   C: a key and a message valid together (the key goes first), a key presented
//      during a message (it waits; the message keeps the old key), back-to-back
//      messages and keys with no idle cycle.
//   R: reset during a message, during a key and before an HMAC outer hash: no digest
//      appears, and the key is empty again.
//   X: random keys and messages, modes, lengths, valid gaps and stream switches.
// Throughout, the bytes past i_*_bytes, i_*_bytes on words before the last, the data
// on idle cycles and i_msg_hmac after the first word are random and must be ignored;
// o_digest must hold between digests, and the two readies must never both be high.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module sha256_hmac_tb;

    typedef byte unsigned bytes_t[$];

    // Cycles per compression: sha256_compress runs one round per clock, and the engine
    // acts on its result 66 cycles after entering a compression state (HW-022).
    localparam int C_CYC = 66;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic         i_clk;
    logic         i_rst_n     = 1'b0;
    logic         i_key_valid = 1'b0;
    wire          o_key_ready;
    logic [31:0]  i_key_data  = '0;
    logic         i_key_last  = 1'b0;
    logic [2:0]   i_key_bytes = '0;
    logic         i_msg_valid = 1'b0;
    wire          o_msg_ready;
    logic [31:0]  i_msg_data  = '0;
    logic         i_msg_last  = 1'b0;
    logic [2:0]   i_msg_bytes = '0;
    logic         i_msg_hmac  = 1'b0;
    wire  [255:0] o_digest;
    wire          o_digest_valid;

    initial begin
        i_clk = 1'b0;
        forever #5 i_clk = ~i_clk;
    end

    sha256_hmac u_DUT
    (
        .i_clk          (i_clk),
        .i_rst_n        (i_rst_n),
        .i_key_valid    (i_key_valid),
        .o_key_ready    (o_key_ready),
        .i_key_data     (i_key_data),
        .i_key_last     (i_key_last),
        .i_key_bytes    (i_key_bytes),
        .i_msg_valid    (i_msg_valid),
        .o_msg_ready    (o_msg_ready),
        .i_msg_data     (i_msg_data),
        .i_msg_last     (i_msg_last),
        .i_msg_bytes    (i_msg_bytes),
        .i_msg_hmac     (i_msg_hmac),
        .o_digest       (o_digest),
        .o_digest_valid (o_digest_valid)
    );

    integer n_pass = 0;
    integer n_fail = 0;

    task automatic fail(input string msg);
        n_fail++;
        if (n_fail <= 20) $display("[FAIL] %0t: %s", $time, msg);
    endtask

    //-----------------------------------------------------------------------------------
    // Reference model (FIPS 180-4, FIPS 198-1)
    //-----------------------------------------------------------------------------------
    // Packed constant tables (index 0 is the leftmost word). These were thought to cause
    // the all-X model digests under xsim (VER-025); the cause was the schedule loops below.
    localparam logic [0:63][31:0] KT = {
        32'h428a2f98, 32'h71374491, 32'hb5c0fbcf, 32'he9b5dba5, 32'h3956c25b, 32'h59f111f1, 32'h923f82a4, 32'hab1c5ed5,
        32'hd807aa98, 32'h12835b01, 32'h243185be, 32'h550c7dc3, 32'h72be5d74, 32'h80deb1fe, 32'h9bdc06a7, 32'hc19bf174,
        32'he49b69c1, 32'hefbe4786, 32'h0fc19dc6, 32'h240ca1cc, 32'h2de92c6f, 32'h4a7484aa, 32'h5cb0a9dc, 32'h76f988da,
        32'h983e5152, 32'ha831c66d, 32'hb00327c8, 32'hbf597fc7, 32'hc6e00bf3, 32'hd5a79147, 32'h06ca6351, 32'h14292967,
        32'h27b70a85, 32'h2e1b2138, 32'h4d2c6dfc, 32'h53380d13, 32'h650a7354, 32'h766a0abb, 32'h81c2c92e, 32'h92722c85,
        32'ha2bfe8a1, 32'ha81a664b, 32'hc24b8b70, 32'hc76c51a3, 32'hd192e819, 32'hd6990624, 32'hf40e3585, 32'h106aa070,
        32'h19a4c116, 32'h1e376c08, 32'h2748774c, 32'h34b0bcb5, 32'h391c0cb3, 32'h4ed8aa4a, 32'h5b9cca4f, 32'h682e6ff3,
        32'h748f82ee, 32'h78a5636f, 32'h84c87814, 32'h8cc70208, 32'h90befffa, 32'ha4506ceb, 32'hbef9a3f7, 32'hc67178f2
    };
    localparam logic [0:7][31:0] IV_W = {
        32'h6a09e667, 32'hbb67ae85, 32'h3c6ef372, 32'ha54ff53a,
        32'h510e527f, 32'h9b05688c, 32'h1f83d9ab, 32'h5be0cd19
    };

    function automatic logic [31:0] rotr(input logic [31:0] x, input int n);
        return (x >> n) | (x << (32 - n));
    endfunction

    function automatic logic [255:0] ref_sha256(input bytes_t m);
        bytes_t      p;
        logic [31:0] h [8];
        logic [31:0] w [64];
        logic [31:0] a, b, c, d, e, f, g, hh, t1, t2;
        logic [63:0] nbits;
        p     = m;
        nbits = 64'(m.size()) * 64'd8;
        p.push_back(8'h80);
        while ((p.size() % 64) != 56) p.push_back(8'h00);
        for (int i = 7; i >= 0; i--) p.push_back(8'(nbits >> (8 * i)));
        for (int i = 0; i < 8; i++) h[i] = IV_W[i];
        for (int blk = 0; blk < p.size() / 64; blk++) begin
            // begin/end on both loops: without them Vivado 2024.2 xsim computed w[16..63]
            // as X (each loop declares its own t), so every model digest was X (VER-025)
            for (int t = 0; t < 16; t++) begin
                w[t] = {p[64*blk + 4*t], p[64*blk + 4*t + 1], p[64*blk + 4*t + 2], p[64*blk + 4*t + 3]};
            end
            for (int t = 16; t < 64; t++) begin
                w[t] = (rotr(w[t-2], 17) ^ rotr(w[t-2], 19) ^ (w[t-2] >> 10)) + w[t-7]
                     + (rotr(w[t-15], 7) ^ rotr(w[t-15], 18) ^ (w[t-15] >> 3)) + w[t-16];
            end
            a = h[0]; b = h[1]; c = h[2]; d = h[3]; e = h[4]; f = h[5]; g = h[6]; hh = h[7];
            for (int t = 0; t < 64; t++) begin
                t1 = hh + (rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) + ((e & f) ^ (~e & g)) + KT[t] + w[t];
                t2 = (rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
                hh = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
            end
            h[0] += a; h[1] += b; h[2] += c; h[3] += d; h[4] += e; h[5] += f; h[6] += g; h[7] += hh;
        end
        return {h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7]};
    endfunction

    function automatic bytes_t digest_bytes(input logic [255:0] dg);
        bytes_t q;
        for (int i = 0; i < 32; i++) q.push_back(dg[255 - 8*i -: 8]);
        return q;
    endfunction

    function automatic logic [255:0] ref_hmac(input bytes_t key, input bytes_t msg);
        bytes_t k0, inner, outer, ih;
        // if/else, not ?: -- Vivado 2024.2 xsim gave an empty k0 from the conditional
        // operator on queues, so every HMAC from the model was wrong (VER-025)
        if (key.size() > 64) k0 = digest_bytes(ref_sha256(key));
        else                 k0 = key;
        while (k0.size() < 64) k0.push_back(8'h00);
        for (int i = 0; i < 64; i++) inner.push_back(k0[i] ^ 8'h36);
        foreach (msg[i]) inner.push_back(msg[i]);
        ih = digest_bytes(ref_sha256(inner));
        for (int i = 0; i < 64; i++) outer.push_back(k0[i] ^ 8'h5c);
        foreach (ih[i]) outer.push_back(ih[i]);
        return ref_sha256(outer);
    endfunction

    function automatic bytes_t str_bytes(input string s);
        bytes_t q;
        for (int i = 0; i < s.len(); i++) q.push_back(s[i]);
        return q;
    endfunction

    function automatic bytes_t fill_bytes(input byte unsigned v, input int n);
        bytes_t q;
        for (int i = 0; i < n; i++) q.push_back(v);
        return q;
    endfunction

    function automatic bytes_t rand_bytes(input int n);
        bytes_t q;
        for (int i = 0; i < n; i++) q.push_back(8'($urandom));
        return q;
    endfunction

    //-----------------------------------------------------------------------------------
    // Scoreboard: expected digests in message order
    //-----------------------------------------------------------------------------------
    logic [255:0] exp_q  [$];
    string        name_q [$];
    logic [255:0] exp_mask_q [$];          // compared bits (RFC 4231 case 5 is truncated)
    logic [255:0] last_digest = '0;
    longint       cyc;                     // posedges so far
    longint       digest_cyc = 0;          // cyc at the latest digest

    initial begin
        cyc = 0;
        forever begin
            @(posedge i_clk);
            cyc++;
        end
    end

    task automatic expect_digest(input logic [255:0] e, input string name,
                                 input logic [255:0] mask = '1);
        exp_q.push_back(e);
        name_q.push_back(name);
        exp_mask_q.push_back(mask);
    endtask

    initial begin
        logic [255:0] e, mask;
        string        name;
        forever begin
            @(posedge i_clk);
            #1;
            if (o_key_ready && o_msg_ready) fail("o_key_ready and o_msg_ready both high");
            if (!i_rst_n) begin
                if (o_digest_valid || o_digest !== '0) fail("digest not cleared in reset");
                if (o_key_ready || o_msg_ready)        fail("ready high in reset");
                last_digest = '0;
            end else if (o_digest_valid) begin
                digest_cyc = cyc;
                if (exp_q.size() == 0) begin
                    fail($sformatf("unexpected digest %h", o_digest));
                end else begin
                    e    = exp_q.pop_front();
                    name = name_q.pop_front();
                    mask = exp_mask_q.pop_front();
                    if ((o_digest & mask) !== (e & mask))
                        fail($sformatf("%s: digest %h, expected %h", name, o_digest, e));
                    else
                        n_pass++;
                end
                last_digest = o_digest;
            end else if (o_digest !== last_digest) begin
                fail($sformatf("o_digest changed to %h without o_digest_valid", o_digest));
                last_digest = o_digest;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Stream drivers: drive on the falling edge, sample 1 ns later. o_*_ready is a
    // function of the engine state only, so its value then is the one the next rising
    // edge uses.
    //-----------------------------------------------------------------------------------
    bytes_t cur_key;                       // key the engine holds (empty after reset)
    longint first_cyc = 0;                 // cyc when the latest stream's first word went out

    task automatic set_beat(input bit is_key, input bit v, input logic [31:0] d,
                            input bit l, input logic [2:0] b);
        if (is_key) begin
            i_key_valid = v; i_key_data = d; i_key_last = l; i_key_bytes = b;
        end else begin
            i_msg_valid = v; i_msg_data = d; i_msg_last = l; i_msg_bytes = b;
        end
    endtask

    task automatic set_idle(input bit is_key);
        set_beat(is_key, 1'b0, $urandom, 1'($urandom), 3'($urandom));
        if (!is_key) i_msg_hmac = 1'($urandom);
    endtask

    function automatic bit stream_ready(input bit is_key);
        return is_key ? o_key_ready : o_msg_ready;
    endfunction

    // Send a key or a message; returns once the last word is accepted. gap_pct is the
    // chance of 1-3 idle cycles before each word after the first, so a stream starts as
    // soon as it is sent. hold = 1 leaves the last word on the bus, for a further
    // stream on the same bus with no idle cycle.
    task automatic send(input bit is_key, input bytes_t q, input bit hmac, input int gap_pct,
                        input bit empty_last, input bit hold);
        int len    = q.size();
        int nw     = (len + 3) / 4;
        int nbeats = nw + (((len == 0) || (empty_last && (len % 4 == 0))) ? 1 : 0);
        for (int w = 0; w < nbeats; w++) begin
            logic [31:0] d    = $urandom;
            int          nb   = 0;
            bit          last = (w == nbeats - 1);
            logic [2:0]  bf;
            for (int k = 0; k < 4; k++) begin
                if (4*w + k < len) begin
                    d[31 - 8*k -: 8] = q[4*w + k];
                    nb++;
                end
            end
            if (last) bf = (nb == 4) ? 3'(4 + $urandom_range(0, 3)) : 3'(nb);
            else      bf = 3'($urandom);
            if (w > 0 && gap_pct > 0 && $urandom_range(0, 99) < gap_pct) begin
                repeat ($urandom_range(1, 3)) begin
                    @(negedge i_clk);
                    set_idle(is_key);
                end
            end
            @(negedge i_clk);
            if (w == 0) first_cyc = cyc;
            set_beat(is_key, 1'b1, d, last, bf);
            if (!is_key) i_msg_hmac = (w == 0) ? hmac : 1'($urandom);
            #1;
            while (!stream_ready(is_key)) begin
                @(negedge i_clk);
                #1;
            end
        end
        if (!hold) begin
            @(negedge i_clk);
            set_idle(is_key);
        end
    endtask

    task automatic send_msg_exp(input bytes_t m, input bit hmac, input logic [255:0] e,
                                input string name, input int gap_pct = 0,
                                input bit empty_last = 0, input bit hold = 0,
                                input logic [255:0] mask = '1);
        expect_digest(e, name, mask);
        send(1'b0, m, hmac, gap_pct, empty_last, hold);
    endtask

    task automatic send_msg(input bytes_t m, input bit hmac, input string name,
                            input int gap_pct = 0, input bit empty_last = 0, input bit hold = 0);
        send_msg_exp(m, hmac, hmac ? ref_hmac(cur_key, m) : ref_sha256(m), name,
                     gap_pct, empty_last, hold);
    endtask

    task automatic load_key(input bytes_t k, input int gap_pct = 0, input bit empty_last = 0,
                            input bit hold = 0);
        cur_key = k;
        send(1'b1, k, 1'b0, gap_pct, empty_last, hold);
    endtask

    task automatic wait_done();
        int c = 0;
        while (exp_q.size() != 0 && c < 2_000_000) begin
            @(posedge i_clk);
            c++;
        end
        if (exp_q.size() != 0) begin
            fail($sformatf("timeout waiting for %0d digest(s), first %s", exp_q.size(), name_q[0]));
            exp_q.delete();
            name_q.delete();
            exp_mask_q.delete();
        end
        repeat (4) @(posedge i_clk);
    endtask

    task automatic reset_dut();
        @(negedge i_clk);
        i_rst_n = 1'b0;
        set_idle(1'b1);
        set_idle(1'b0);
        exp_q.delete();
        name_q.delete();
        exp_mask_q.delete();
        cur_key.delete();
        repeat (3) @(negedge i_clk);
        i_rst_n = 1'b1;
    endtask

    function automatic int rand_len(input int max_len);
        case ($urandom_range(0, 3))
            0:       return $urandom_range(0, 8);
            1:       return 64 * $urandom_range(1, 3) - 9 + $urandom_range(0, 18);
            2:       return $urandom_range(0, 200);
            default: return $urandom_range(0, max_len);
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Known-answer vectors
    //-----------------------------------------------------------------------------------
    localparam logic [255:0] SHA_EMPTY = 256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855;
    localparam logic [255:0] SHA_ABC   = 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad;
    localparam logic [255:0] SHA_448   = 256'h248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1;
    localparam logic [255:0] SHA_896   = 256'hcf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1;
    localparam logic [255:0] SHA_MILLION_A = 256'hcdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0;
    localparam logic [255:0] HMAC_EMPTY_KEY_ABC = 256'hfd7adb152c05ef80dccf50a1fa4c05d5a3ec6da95575fc312ae7c5d091836351;
    localparam string MSG_448 = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq";
    localparam string MSG_896 = {"abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmn",
                                 "hijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu"};

    // RFC 4231 test cases 1-7
    bytes_t       rfc_key [7];
    bytes_t       rfc_msg [7];
    logic [255:0] rfc_mac [7];
    logic [255:0] rfc_mask[7];

    task automatic setup_rfc4231();
        bytes_t k4;
        for (int i = 1; i <= 25; i++) k4.push_back(8'(i));
        rfc_key[0] = fill_bytes(8'h0b, 20); rfc_msg[0] = str_bytes("Hi There");
        rfc_key[1] = str_bytes("Jefe");     rfc_msg[1] = str_bytes("what do ya want for nothing?");
        rfc_key[2] = fill_bytes(8'haa, 20); rfc_msg[2] = fill_bytes(8'hdd, 50);
        rfc_key[3] = k4;                    rfc_msg[3] = fill_bytes(8'hcd, 50);
        rfc_key[4] = fill_bytes(8'h0c, 20); rfc_msg[4] = str_bytes("Test With Truncation");
        rfc_key[5] = fill_bytes(8'haa, 131);
        rfc_msg[5] = str_bytes("Test Using Larger Than Block-Size Key - Hash Key First");
        rfc_key[6] = fill_bytes(8'haa, 131);
        rfc_msg[6] = str_bytes({"This is a test using a larger than block-size key and a larger ",
                                "than block-size data. The key needs to be hashed before being ",
                                "used by the HMAC algorithm."});
        rfc_mac[0] = 256'hb0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7;
        rfc_mac[1] = 256'h5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843;
        rfc_mac[2] = 256'h773ea91e36800e46854db8ebd09181a72959098b3ef8c122d9635514ced565fe;
        rfc_mac[3] = 256'h82558a389a443c0ea4cc819899f2083a85f0faa3e578f8077a2e3ff46729665b;
        rfc_mac[4] = {128'ha3b6167473100ee06e0c796c2955552b, 128'h0};
        rfc_mac[5] = 256'h60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54;
        rfc_mac[6] = 256'h9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2;
        for (int i = 0; i < 7; i++) rfc_mask[i] = (i == 4) ? {{128{1'b1}}, 128'h0} : '1;
    endtask

    task automatic check_model(input logic [255:0] got, input logic [255:0] e,
                               input logic [255:0] mask, input string name);
        if ((got & mask) !== (e & mask)) fail($sformatf("model %s: %h, expected %h", name, got, e));
        else                             n_pass++;
    endtask

    //-----------------------------------------------------------------------------------
    // Latency: from the first word on the bus to o_digest_valid, with no gaps
    //-----------------------------------------------------------------------------------
    // Message lengths around every padding case
    localparam int LAT_LENS [21] = '{0, 1, 3, 4, 8, 51, 52, 53, 55, 56, 57, 59, 60, 61, 63, 64, 65,
                                     119, 120, 128, 200};

    task automatic check_latency(input int len, input bit hmac, input bit empty_last);
        bytes_t m      = rand_bytes(len);
        bit     extra  = (len == 0) || (empty_last && (len % 4 == 0));
        int     nbeats = (len + 3) / 4 + (extra ? 1 : 0);
        int     nb_last = extra ? 0 : len - 4 * ((len + 3) / 4 - 1);
        int     wpos   = (nbeats - 1) % 16;
        bit     fits   = (nb_last < 4) ? (wpos + 1 <= 14) : (wpos + 1 <= 13);
        int     want   = 1 + ((nbeats < 16) ? nbeats : 16)
                       + C_CYC * ((nbeats - 1) / 16 + (fits ? 1 : 2) + (hmac ? 1 : 0));
        repeat (4) @(posedge i_clk);
        send_msg(m, hmac, $sformatf("latency len %0d hmac %0d", len, hmac), 0, empty_last);
        wait_done();
        if (digest_cyc - first_cyc != longint'(want))
            fail($sformatf("latency len %0d hmac %0d empty_last %0d: %0d cycles, expected %0d",
                           len, hmac, empty_last, digest_cyc - first_cyc, want));
        else
            n_pass++;
    endtask

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    initial begin
        int     n_start;
        bytes_t m, k, k_old;

        setup_rfc4231();
        cur_key.delete();
        set_idle(1'b1);
        set_idle(1'b0);
        repeat (3) @(negedge i_clk);
        i_rst_n = 1'b1;

        //-------------------------------------------------------------------------------
        $display("[M] reference model against the published vectors");
        n_start = n_pass;
        check_model(ref_sha256(m), SHA_EMPTY, '1, "SHA-256 \"\"");
        check_model(ref_sha256(str_bytes("abc")), SHA_ABC, '1, "SHA-256 abc");
        check_model(ref_sha256(str_bytes(MSG_448)), SHA_448, '1, "SHA-256 448-bit");
        check_model(ref_sha256(str_bytes(MSG_896)), SHA_896, '1, "SHA-256 896-bit");
        check_model(ref_hmac(m, str_bytes("abc")), HMAC_EMPTY_KEY_ABC, '1, "HMAC empty key");
        for (int i = 0; i < 7; i++)
            check_model(ref_hmac(rfc_key[i], rfc_msg[i]), rfc_mac[i], rfc_mask[i],
                        $sformatf("RFC 4231 case %0d", i + 1));
        $display("    %0d checks", n_pass - n_start);

        //-------------------------------------------------------------------------------
        $display("[K] known-answer vectors through the engine");
        n_start = n_pass;
        send_msg_exp(m, 1'b0, SHA_EMPTY, "SHA-256 \"\"");
        send_msg_exp(str_bytes("abc"), 1'b0, SHA_ABC, "SHA-256 abc");
        send_msg_exp(str_bytes(MSG_448), 1'b0, SHA_448, "SHA-256 448-bit");
        send_msg_exp(str_bytes(MSG_896), 1'b0, SHA_896, "SHA-256 896-bit");
        send_msg_exp(str_bytes("abc"), 1'b1, HMAC_EMPTY_KEY_ABC, "HMAC empty key after reset");
        for (int i = 0; i < 7; i++) begin
            load_key(rfc_key[i]);
            send_msg_exp(rfc_msg[i], 1'b1, rfc_mac[i], $sformatf("RFC 4231 case %0d", i + 1),
                         0, 0, 0, rfc_mask[i]);
        end
        wait_done();
        send_msg_exp(fill_bytes(8'h61, 1_000_000), 1'b0, SHA_MILLION_A, "SHA-256 one million a");
        wait_done();
        $display("    %0d checks", n_pass - n_start);

        //-------------------------------------------------------------------------------
        $display("[S] length sweeps");
        n_start = n_pass;
        for (int len = 0; len <= 200; len++) begin
            send_msg(rand_bytes(len), 1'b0, $sformatf("SHA-256 len %0d", len));
            if (len % 4 == 0) send_msg(rand_bytes(len), 1'b0, $sformatf("SHA-256 len %0d + empty word", len), 0, 1);
        end
        wait_done();
        load_key(rand_bytes(20));
        for (int len = 0; len <= 200; len++) begin
            send_msg(rand_bytes(len), 1'b1, $sformatf("HMAC len %0d", len));
            if (len % 4 == 0) send_msg(rand_bytes(len), 1'b1, $sformatf("HMAC len %0d + empty word", len), 0, 1);
        end
        wait_done();
        for (int len = 0; len <= 200; len++) begin
            for (int el = 0; el <= ((len % 4 == 0) ? 1 : 0); el++) begin
                load_key(rand_bytes(len), 0, el[0]);
                send_msg(rand_bytes($urandom_range(0, 70)), 1'b1,
                         $sformatf("HMAC key len %0d%s", len, (el != 0) ? string'(" + empty word") : string'("")));
            end
        end
        wait_done();
        $display("    %0d checks", n_pass - n_start);

        //-------------------------------------------------------------------------------
        $display("[L] latency");
        n_start = n_pass;
        // Wait out the key's two compressions: first_cyc is taken when the first word is
        // offered, so a message sent while they run would count them as its own latency
        load_key(rand_bytes(33));
        repeat (2 * C_CYC + 4) @(negedge i_clk);
        foreach (LAT_LENS[i]) begin
            for (int hm = 0; hm <= 1; hm++) begin
                check_latency(LAT_LENS[i], hm[0], 1'b0);
                if (LAT_LENS[i] % 4 == 0) check_latency(LAT_LENS[i], hm[0], 1'b1);
            end
        end
        $display("    %0d checks", n_pass - n_start);

        //-------------------------------------------------------------------------------
        $display("[C] stream arbitration and back-to-back streams");
        n_start = n_pass;
        // A key and a message valid in the same cycle: the key loads first
        k_old = rand_bytes(40);
        load_key(k_old);
        repeat (4) @(posedge i_clk);
        k = rand_bytes(70);
        m = rand_bytes(30);
        fork
            load_key(k);
            send_msg_exp(m, 1'b1, ref_hmac(k, m), "key and message together");
        join
        wait_done();
        // A key presented during a message waits; the message keeps the old key
        k_old = k;
        k = rand_bytes(12);
        m = rand_bytes(150);
        fork
            send_msg_exp(m, 1'b1, ref_hmac(k_old, m), "message with a key waiting", 20);
            begin
                repeat (3) @(negedge i_clk);
                load_key(k);
            end
        join
        send_msg(rand_bytes(45), 1'b1, "message after the waiting key");
        wait_done();
        // Back-to-back messages and keys with no idle cycle between them
        for (int i = 0; i < 24; i++)
            send_msg(rand_bytes(rand_len(150)), 1'($urandom), $sformatf("back-to-back message %0d", i),
                     0, 1'($urandom), i != 23);
        for (int i = 0; i < 6; i++) load_key(rand_bytes(rand_len(150)), 0, 1'($urandom), i != 5);
        send_msg(rand_bytes(77), 1'b1, "message after back-to-back keys");
        wait_done();
        $display("    %0d checks", n_pass - n_start);

        //-------------------------------------------------------------------------------
        $display("[R] reset");
        n_start = n_pass;
        // During a message (once the key's two compressions are done, so the words go in)
        load_key(rand_bytes(25));
        repeat (2 * C_CYC + 4) @(negedge i_clk);
        for (int i = 0; i < 6; i++) begin
            i_msg_valid = 1'b1; i_msg_data = $urandom; i_msg_last = 1'b0; i_msg_hmac = 1'b1;
            @(negedge i_clk);
        end
        reset_dut();
        send_msg_exp(str_bytes("abc"), 1'b1, HMAC_EMPTY_KEY_ABC, "HMAC after reset during a message");
        wait_done();
        // During a key
        @(negedge i_clk);
        for (int i = 0; i < 5; i++) begin
            i_key_valid = 1'b1; i_key_data = $urandom; i_key_last = 1'b0;
            @(negedge i_clk);
        end
        reset_dut();
        send_msg_exp(str_bytes("abc"), 1'b1, HMAC_EMPTY_KEY_ABC, "HMAC after reset during a key");
        send_msg(rand_bytes(90), 1'b0, "SHA-256 after reset during a key");
        wait_done();
        // After the inner hash, before the outer one: no digest. The last word goes in,
        // the inner hash takes one compression and the outer one more; reset half-way
        // through the outer compression.
        load_key(rand_bytes(25));
        send(1'b0, rand_bytes(5), 1'b1, 0, 1'b0, 1'b0);
        repeat (C_CYC + C_CYC / 2) @(negedge i_clk);
        reset_dut();
        repeat (6) @(posedge i_clk);
        send_msg(rand_bytes(64), 1'b1, "HMAC after reset before the outer hash");
        wait_done();
        $display("    %0d checks", n_pass - n_start);

        //-------------------------------------------------------------------------------
        $display("[X] random keys and messages");
        n_start = n_pass;
        begin
            bit next_key;
            int gap;
            int n_keys;
            next_key = 1'b0;
            n_keys   = 0;
            for (int i = 0; i < 800; i++) begin
                bit is_key;
                bit held;
                is_key   = next_key;
                next_key = ($urandom_range(0, 99) < 15);
                gap  = ($urandom_range(0, 2) == 0) ? 0 : 10 * $urandom_range(1, 6);
                // Hold the last word only when the next stream is on the same bus
                held = (is_key == next_key) && ($urandom_range(0, 1) == 1);
                if (is_key) begin
                    load_key(rand_bytes(rand_len(200)), gap, 1'($urandom), held);
                    n_keys++;
                end
                else
                    send_msg(rand_bytes(rand_len(400)), ($urandom_range(0, 99) < 60),
                             $sformatf("random %0d", i), gap, 1'($urandom), held);
                // Random idle time between streams that do not hold the bus
                if (!held && $urandom_range(0, 99) < 30) begin
                    repeat ($urandom_range(1, 5)) begin
                        @(negedge i_clk);
                        set_idle(1'b1);
                        set_idle(1'b0);
                    end
                end
            end
            // A held last word must not stay on the bus
            @(negedge i_clk);
            set_idle(1'b1);
            set_idle(1'b0);
            wait_done();
            $display("    %0d checks, %0d keys loaded", n_pass - n_start, n_keys);
        end

        //-------------------------------------------------------------------------------
        if (exp_q.size() != 0) fail($sformatf("%0d digest(s) never arrived", exp_q.size()));
        $display("SUMMARY: %0d PASS, %0d FAIL", n_pass, n_fail);
        if (n_fail == 0 && n_pass > 0) $display("[TEST] PASSED");
        else                           $display("[TEST] FAILED");
        $finish;
    end

    initial begin
        #50_000_000;
        $display("[FAIL] watchdog: simulation did not finish");
        $display("[TEST] FAILED");
        $finish;
    end

endmodule : sha256_hmac_tb
`default_nettype wire
