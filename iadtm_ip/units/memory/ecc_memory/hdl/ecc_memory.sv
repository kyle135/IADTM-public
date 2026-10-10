//-------------------------------------------------------------------------------------------------
// Copyright:
// Company:     It's All Digital To Me Corp
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//
// Module:      ecc_memory
// Description: Dual-clock, dual-port memory with error-correcting code protection. Two codes are
//              selectable at elaboration time:
//
//              CODE = 0 (default) : parameterized Hamming SECDED (Single Error Correction, Double
//                                   Error Detection).
//              CODE = 1           : Reed-Solomon symbol code over GF(2^SYM) correcting up to RS_T
//                                   (1 or 2) wrong SYM-bit symbols per word, so a burst confined to
//                                   a symbol (or to two symbols with RS_T = 2) is corrected.
//
//              Hamming (CODE = 0)
//              The module stores N-bit data words protected by P Hamming parity bits plus one
//              overall parity bit for SECDED, giving a total codeword width of C = N + P + 1.
//              P is the smallest integer satisfying 2^P >= N + P + 1.
//
//              Reed-Solomon (CODE = 1)
//              The N data bits are split into K = ceil(N / SYM) symbols of SYM bits (the unused
//              top bits of the last symbol are stored as zeros). R = 2 * RS_T check symbols are
//              appended by a systematic encoder using the generator polynomial
//              g(x) = (x + a^1)(x + a^2) ... (x + a^R), a being the root of the primitive
//              polynomial of GF(2^SYM). The codeword is C = (K + R) * SYM bits and must not exceed
//              2^SYM - 1 symbols.
//
//              Write Path:  wdata[N-1:0] ──> Encoder ──> mem[wadr] (C bits stored)
//              Read  Path:  mem[radr] ──> Decoder ──> rdata[N-1:0] + {sec, ded}
//
// Hamming Code Position Layout (1-indexed):
//              Position 0          : Overall parity (SECDED)
//              Position 2^i        : Hamming parity bit i  (i = 0..P-1)
//              All other positions : Data bits (placed sequentially)
//
// Syndrome Interpretation:
//              syndrome == 0, overall == 0  : No error
//              syndrome != 0, overall == 1  : Single-bit error — corrected (sec = 1)
//              syndrome == 0, overall == 1  : Overall-parity-only error (sec = 1)
//              syndrome != 0, overall == 0  : Double-bit error — uncorrectable (ded = 1)
//
// Reed-Solomon Codeword Layout (symbol index = position, SYM bits per symbol, position 0 lowest):
//              Positions 0 .. R-1      : check symbols (remainder of d(x) * x^R modulo g(x))
//              Positions R .. R+K-1    : data symbols (data bits [i*SYM +: SYM] of data symbol i)
//
// Reed-Solomon Decoding (CODE = 1):
//              The R syndromes S_j = c(a^j) are computed (j = 1..R). All zero : no error. RS_T = 1 :
//              the single error position is log(S2 / S1) and the value S1 * a^-position; a
//              position outside the codeword raises ded. RS_T = 2 : the 2x2 determinant
//              S1*S3 + S2^2 selects the two-error solution (error locator polynomial by Cramer's
//              rule, roots by Chien search, values from the linear system) or the single-error
//              solution when it is zero; the corrected word must have all-zero syndromes, otherwise
//              ded is raised. When N is not a multiple of SYM the pad bits of the last data symbol
//              are known zeros (shortened code), so a word whose corrected pad bits are not zero is
//              also reported as ded. sec = 1 whenever at least one symbol was corrected; ded = 1
//              when the error pattern was detected as uncorrectable. Patterns of more than RS_T
//              wrong symbols are detected only when they do not alias onto another valid codeword.
//
// Optional features (all default off — when off, no extra logic):
//   SYNC_STATUS   : 1 = register `rdata` / `sec` / `ded` on rclk for one extra cycle of latency
//                   in exchange for cleaner setup-time at the integrator.
//   INJECT_PORT   : 1 = wire `i_inject_mask` into the decoder path so an external controller can
//                   XOR a one-hot (or arbitrary) bit pattern into the codeword between the memory
//                   and the decoder. Useful for self-test of single- and double-bit error paths.
//   SCRUB_ENABLE  : 1 = enable a single-clock background read-modify-write scrubber. When the
//                   user is idle (`rena=0 && wena=0`) on any cycle, the scrubber walks `scrub_addr`
//                   through the memory, reads each codeword, and — when the decoder flags
//                   `sec` — writes the corrected codeword back to refresh single-bit-flipped
//                   storage. Requires `wclk == rclk` (the scrubber drives both ports on the read
//                   clock); behaviour with independent clocks is undefined.
//   SPLIT_STORAGE : 1 = store the data part and the check part of every codeword in two separate
//                   arrays (mem_d, CD bits wide; mem_c, CC bits wide) that are addressed in
//                   parallel, instead of one C-bit array. Lets the data array map onto its own
//                   (possibly narrower, vendor) RAM and the check bits onto another. Behaviour is
//                   identical to the joint array; the Sky130 macro path is not used.
//
// Bugs Fixed (2026-02-25):
//   1. Module name mismatch: declared ECCMemory_NxD but endmodule said ecc_memory.
//   2. Body was uncompilable pseudocode / design notes — not synthesizable RTL.
//   3. No actual memory array instantiated.
//   4. Hardcoded for N=8 — not parameterized.
//   5. rdata output declared as wire but never driven.
//   6. No ecc status outputs (sec/ded) existed.
//   7. bram_wdata unreferenced; check_word/data/codeword/syndrome undeclared.
//
//-------------------------------------------------------------------------------------------------
`default_nettype none
module ecc_memory
#(  //----------------------------------//----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//----------------------------------------------
    parameter int N             = 8,     // Data width in bits
    parameter int D             = 1024,  // Memory depth (number of words)
    parameter int A             = $clog2(D), // Address width in bits (derived)
    parameter bit SYNC_STATUS   = 0,     // 1 = extra rclk flop stage on rdata / sec / ded
    parameter bit INJECT_PORT   = 0,     // 1 = wire i_inject_mask XOR into the decoder path
    parameter bit SCRUB_ENABLE  = 0,     // 1 = idle-time read-modify-write scrubber (single-clock)
    parameter int CODE          = 0,     // 0 = Hamming SECDED, 1 = Reed-Solomon symbol code
    parameter int SYM           = 4,     // CODE=1: symbol width in bits (3..8)
    parameter int RS_T          = 1,     // CODE=1: correctable wrong symbols per word (1 or 2)
    parameter bit SPLIT_STORAGE = 0      // 1 = separate data-part and check-part storage arrays
)  (//----------------------------------//----------------------------------------------
    // Write Interface                  // Descriptions
    //----------------------------------//----------------------------------------------
    input  wire         wclk,           // Write clock
    input  wire         wrst,           // Write reset (active-high, gates writes)
    input  wire [A-1:0] wadr,           // Write address
    input  wire         wena,           // Write enable
    input  wire [N-1:0] wdata,          // Write data (unprotected)
    //----------------------------------//----------------------------------------------
    // Read Interface                   // Descriptions
    //----------------------------------//----------------------------------------------
    input  wire         rclk,           // Read clock
    input  wire         rrst,           // Read reset (active-high, clears read reg)
    input  wire [A-1:0] radr,           // Read address
    input  wire         rena,           // Read enable
    output wire [N-1:0] rdata,          // Read data (corrected)
    //----------------------------------//----------------------------------------------
    // ecc Status (read clock domain)   // Descriptions
    //----------------------------------//----------------------------------------------
    output wire         sec,            // Single Error Corrected (CODE=1: >= 1 symbol corrected)
    output wire         ded,            // Double Error Detected (CODE=1: uncorrectable detected)
    //----------------------------------//----------------------------------------------
    // Optional inject port             // Only effective when INJECT_PORT = 1
    //----------------------------------//----------------------------------------------
    input  wire [calc_codeword_width(N, CODE, SYM, RS_T)-1:0] i_inject_mask, // XOR'd into codeword between mem and decoder
    //----------------------------------//----------------------------------------------
    // Optional scrubber telemetry      // Only meaningful when SCRUB_ENABLE = 1
    //----------------------------------//----------------------------------------------
    output wire         o_scrub_busy,   // 1 when scrubber is mid-iteration (not user-idle)
    output wire [A-1:0] o_scrub_addr,   // Current scrub address
    output wire         o_scrub_correct // Pulses 1 for one rclk cycle when scrubber writes back a corrected codeword
);

    //=================================================================================
    // Compile-time code parameter computation
    //=================================================================================
    // Written in Verilog-2001 form so both sv2v-fronted Yosys (yosys-synth) and Yosys's
    // native Verilog frontend (orfs_synth, constant-function eval) accept it.
    function integer calc_parity_bits;
        input integer dw;
        integer found;
        integer p;
        begin
            found = 32;
            for (p = 1; p < 32; p = p + 1)
                if (((1 << p) >= dw + p + 1) && (p < found))
                    found = p;
            calc_parity_bits = found;
        end
    endfunction

    // Codeword width helper — exported via $function name so the port list above can use it.
    // code 0: Hamming SECDED, N + P + 1 bits. code 1: Reed-Solomon, (ceil(N / sym) + 2 * t) symbols.
    function integer calc_codeword_width;
        input integer dw;
        input integer code;
        input integer sym;
        input integer t;
        begin
            if (code == 0)
                calc_codeword_width = dw + calc_parity_bits(dw) + 1;
            else
                calc_codeword_width = ((dw + sym - 1) / sym + 2 * t) * sym;
        end
    endfunction

    // Primitive polynomial (including the x^m term) of GF(2^m), m = 3..8.
    function integer prim_poly;
        input integer m;
        begin
            case (m)
                3:       prim_poly = 11;    // x^3 + x + 1
                4:       prim_poly = 19;    // x^4 + x + 1
                5:       prim_poly = 37;    // x^5 + x^2 + 1
                6:       prim_poly = 67;    // x^6 + x + 1
                7:       prim_poly = 137;   // x^7 + x^3 + 1
                8:       prim_poly = 285;   // x^8 + x^4 + x^3 + x^2 + 1
                default: prim_poly = 19;
            endcase
        end
    endfunction

    localparam int P    = calc_parity_bits(N);               // Hamming parity bits
    localparam int K    = (N + SYM - 1) / SYM;               // RS data symbols
    localparam int R    = 2 * RS_T;                          // RS check symbols
    localparam int NS   = K + R;                             // RS codeword symbols
    localparam int C    = calc_codeword_width(N, CODE, SYM, RS_T);  // Total codeword width
    localparam int CD   = (CODE == 0) ? N : K * SYM;         // Data-part bits of the codeword
    localparam int CC   = C - CD;                            // Check-part bits of the codeword
    localparam int CIW  = (C > 1) ? $clog2(C) : 1;          // Width of a codeword bit index
    localparam int NF   = (1 << SYM) - 1;                    // Non-zero elements of GF(2^SYM)
    localparam int PRIM = prim_poly(SYM);                    // Primitive polynomial of the field
    localparam int DJ   = SPLIT_STORAGE ? 1 : D;             // Depth of the joint array
    localparam int DS   = SPLIT_STORAGE ? D : 1;             // Depth of the split arrays

    // Elaboration-time configuration check.
    generate
        if (CODE != 0 && (SYM < 3 || SYM > 8 || RS_T < 1 || RS_T > 2 || NS > NF)) begin : gen_bad_rs_cfg
            initial $error("ecc_memory: invalid Reed-Solomon configuration (SYM=%0d RS_T=%0d N=%0d needs %0d symbols, field allows %0d)",
                           SYM, RS_T, N, NS, NF);
        end
        if (CODE != 0 && CODE != 1) begin : gen_bad_code
            initial $error("ecc_memory: CODE must be 0 (Hamming) or 1 (Reed-Solomon)");
        end
    endgenerate

    //=================================================================================
    // GF(2^SYM) arithmetic (CODE = 1). Powers of alpha and the inverse come from tables built
    // at elaboration; the multiplier is a shift-and-add network so constant operands fold away.
    //=================================================================================
    localparam [SYM:0] PRIMV = PRIM[SYM:0];                  // primitive polynomial, field-width form

    // alpha^e for e = 0 .. 2*NF-1 (the sequence repeats after NF entries, so exponents below 2*NF
    // need no modulo reduction).
    function [2*NF*SYM-1:0] build_alpha;
        input integer n;                                      // number of table entries (2 * NF)
        integer e;
        reg [SYM:0] x;
        reg [2*NF*SYM-1:0] tab;
        begin
            x   = 1;
            tab = {2*NF*SYM{1'b0}};
            for (e = 0; e < n; e = e + 1) begin
                tab[e*SYM +: SYM] = x[SYM-1:0];
                x = {x[SYM-1:0], 1'b0};
                if (x[SYM]) x = x ^ PRIMV;
            end
            build_alpha = tab;
        end
    endfunction

    localparam [2*NF*SYM-1:0] ALPHA_TAB = build_alpha(2 * NF);

    // 1 / x for x = 1 .. NF (entry 0 is 0): the inverse of alpha^e is alpha^(NF-e).
    function [(NF+1)*SYM-1:0] build_inv;
        input integer n;                                      // NF
        integer e;
        reg [SYM-1:0] v;
        reg [(NF+1)*SYM-1:0] tab;
        begin
            tab = {(NF+1)*SYM{1'b0}};
            for (e = 0; e < n; e = e + 1) begin
                v = ALPHA_TAB[e*SYM +: SYM];
                tab[v*SYM +: SYM] = ALPHA_TAB[((n - e) % n)*SYM +: SYM];
            end
            build_inv = tab;
        end
    endfunction

    localparam [(NF+1)*SYM-1:0] INV_TAB = build_inv(NF);

    function [SYM-1:0] gf_alpha;                              // alpha^e for 0 <= e < 2*NF
        input integer e;
        begin
            gf_alpha = ALPHA_TAB[e*SYM +: SYM];
        end
    endfunction
    function [SYM-1:0] gf_mul;
        input [SYM-1:0] a;
        input [SYM-1:0] b;
        integer i;
        reg [SYM:0]   aa;
        reg [SYM-1:0] r;
        begin
            r  = {SYM{1'b0}};
            aa = {1'b0, a};
            for (i = 0; i < SYM; i = i + 1) begin
                if (b[i]) r = r ^ aa[SYM-1:0];
                aa = {aa[SYM-1:0], 1'b0};
                if (aa[SYM]) aa = aa ^ PRIMV;
            end
            gf_mul = r;
        end
    endfunction

    function [SYM-1:0] gf_inv;                                // 1 / a (0 for a = 0)
        input [SYM-1:0] a;
        begin
            gf_inv = INV_TAB[a*SYM +: SYM];
        end
    endfunction
    // Generator polynomial coefficients g_0 .. g_R (g_R = 1) of (x + a^1) ... (x + a^R).
    function [(R+1)*SYM-1:0] build_gen;
        input integer nroots;                                 // R
        integer i;
        integer j;
        reg [SYM-1:0]       root;
        reg [(R+1)*SYM-1:0] g;
        begin
            g = {(R+1)*SYM{1'b0}};
            g[0 +: SYM] = {{(SYM-1){1'b0}}, 1'b1};
            for (i = 1; i <= nroots; i = i + 1) begin
                root = gf_alpha(i);
                for (j = i; j >= 1; j = j - 1)
                    g[j*SYM +: SYM] = g[(j-1)*SYM +: SYM] ^ gf_mul(root, g[j*SYM +: SYM]);
                g[0 +: SYM] = gf_mul(root, g[0 +: SYM]);
            end
            build_gen = g;
        end
    endfunction

    localparam [(R+1)*SYM-1:0] GEN_POLY = build_gen(R);

    // Systematic RS encoder: {data symbols, check symbols}; the check symbols are the remainder
    // of d(x) * x^R modulo g(x), produced by the usual LFSR division.
    function [NS*SYM-1:0] rs_encode;
        input [K*SYM-1:0] d;
        integer i;
        integer j;
        reg [SYM-1:0]   fb;
        reg [R*SYM-1:0] p;
        begin
            p = {R*SYM{1'b0}};
            for (i = K - 1; i >= 0; i = i - 1) begin
                fb = d[i*SYM +: SYM] ^ p[(R-1)*SYM +: SYM];
                for (j = R - 1; j >= 1; j = j - 1)
                    p[j*SYM +: SYM] = p[(j-1)*SYM +: SYM] ^ gf_mul(fb, GEN_POLY[j*SYM +: SYM]);
                p[0 +: SYM] = gf_mul(fb, GEN_POLY[0 +: SYM]);
            end
            rs_encode = {d, p};
        end
    endfunction

    // Syndromes S_1 .. S_4 packed S_1 in the low symbol (S_3 / S_4 are zero when R = 2).
    function [4*SYM-1:0] rs_syn;
        input [NS*SYM-1:0] cw;
        integer j;
        integer pos;
        reg [SYM-1:0]   acc;
        reg [4*SYM-1:0] res;
        begin
            res = {4*SYM{1'b0}};
            for (j = 1; j <= R; j = j + 1) begin
                acc = {SYM{1'b0}};
                for (pos = 0; pos < NS; pos = pos + 1)
                    acc = acc ^ gf_mul(cw[pos*SYM +: SYM], gf_alpha((j * pos) % NF));
                res[(j-1)*SYM +: SYM] = acc;
            end
            rs_syn = res;
        end
    endfunction

    // RS decoder: {ded, sec, corrected codeword}.
    function [NS*SYM+1:0] rs_decode;
        input [NS*SYM-1:0] cw;
        integer pos;
        integer cnt;
        integer p1;
        integer p2;
        reg                found;
        reg                ok_sec;
        reg                ok_ded;
        reg [NS*SYM-1:0]   fixed;
        reg [4*SYM-1:0]    syn;
        reg [SYM-1:0]      s1, s2, s3, s4;
        reg [SYM-1:0]      dlt, idlt, l1, l2, x, v, x1, x2, e1, e2;
        begin
            fixed  = cw;
            ok_sec = 1'b0;
            ok_ded = 1'b0;
            syn    = rs_syn(cw);
            s1     = syn[0*SYM +: SYM];
            s2     = syn[1*SYM +: SYM];
            s3     = syn[2*SYM +: SYM];
            s4     = syn[3*SYM +: SYM];
            if (syn != {4*SYM{1'b0}}) begin
                // Single-symbol hypothesis: S2 / S1 = a^position.
                found = 1'b0;
                p1    = 0;
                if (s1 != {SYM{1'b0}} && s2 != {SYM{1'b0}}) begin
                    for (pos = 0; pos < NS; pos = pos + 1)
                        if (!found && s2 == gf_mul(s1, gf_alpha(pos))) begin
                            found = 1'b1;
                            p1    = pos;
                        end
                end
                dlt = gf_mul(s1, s3) ^ gf_mul(s2, s2);
                if (RS_T == 1 || dlt == {SYM{1'b0}}) begin
                    if (found) begin
                        e1 = gf_mul(s1, gf_alpha(NF - p1));
                        fixed[p1*SYM +: SYM] = fixed[p1*SYM +: SYM] ^ e1;
                        ok_sec = 1'b1;
                    end else begin
                        ok_ded = 1'b1;
                    end
                end else begin
                    // Two-symbol hypothesis: error locator 1 + l1*x + l2*x^2 (Cramer's rule).
                    idlt = gf_inv(dlt);
                    l1   = gf_mul(gf_mul(s3, s2) ^ gf_mul(s1, s4), idlt);
                    l2   = gf_mul(gf_mul(s2, s4) ^ gf_mul(s3, s3), idlt);
                    cnt  = 0;
                    p1   = 0;
                    p2   = 0;
                    for (pos = 0; pos < NS; pos = pos + 1) begin
                        x = gf_alpha(NF - pos);
                        v = {{(SYM-1){1'b0}}, 1'b1} ^ gf_mul(l1, x) ^ gf_mul(l2, gf_mul(x, x));
                        if (v == {SYM{1'b0}}) begin
                            if (cnt == 0) p1 = pos;
                            if (cnt == 1) p2 = pos;
                            cnt = cnt + 1;
                        end
                    end
                    if (cnt == 2) begin
                        x1 = gf_alpha(p1);
                        x2 = gf_alpha(p2);
                        e2 = gf_mul(s2 ^ gf_mul(x1, s1), gf_inv(gf_mul(x2, x1 ^ x2)));
                        e1 = gf_mul(s1 ^ gf_mul(e2, x2), gf_inv(x1));
                        fixed[p1*SYM +: SYM] = fixed[p1*SYM +: SYM] ^ e1;
                        fixed[p2*SYM +: SYM] = fixed[p2*SYM +: SYM] ^ e2;
                        ok_sec = 1'b1;
                    end else begin
                        ok_ded = 1'b1;
                    end
                end
                // A corrected word must be a codeword; otherwise the pattern is uncorrectable.
                if (RS_T == 2 && ok_sec) begin
                    if (rs_syn(fixed) != {4*SYM{1'b0}}) begin
                        ok_sec = 1'b0;
                        ok_ded = 1'b1;
                        fixed  = cw;
                    end
                end
            end
            // Shortened code: the unused top bits of the last data symbol are always written as
            // zeros, so a word whose (corrected) pad bits are not zero cannot be a valid stored word.
            if (K * SYM > N) begin
                if ((fixed[R*SYM +: K*SYM] >> N) != {K*SYM{1'b0}}) begin
                    ok_sec = 1'b0;
                    ok_ded = 1'b1;
                end
            end
            rs_decode = {ok_ded, ok_sec, fixed};
        end
    endfunction

    //=================================================================================
    // Data-part / check-part mapping of a codeword (SPLIT_STORAGE)
    //   Hamming : data part = the N data positions in order, check part = {position 2^(P-1) ..
    //             position 2, position 1, position 0 (overall parity)} (P + 1 bits)
    //   RS      : data part = the K data symbols, check part = the R check symbols
    //=================================================================================
    // Hamming only: codeword position of data bit i (the positions that are not a power of two, in order).
    function [16*N-1:0] build_dpos;
        input integer cwidth;                                 // Hamming codeword width
        integer pos;
        integer di;
        reg [16*N-1:0] tab;
        begin
            tab = {16*N{1'b0}};
            di  = 0;
            for (pos = 1; pos < cwidth; pos = pos + 1)
                if ((pos & (pos - 1)) != 0) begin
                    tab[di*16 +: 16] = pos[15:0];
                    di = di + 1;
                end
            build_dpos = tab;
        end
    endfunction

    localparam [16*N-1:0] DPOS_TAB = build_dpos(N + P + 1);

    function [CD-1:0] cw_dpart;
        input [C-1:0] cw;
        integer i;
        reg [CIW-1:0] dpos;
        begin
            cw_dpart = {CD{1'b0}};
            if (CODE == 0) begin
                for (i = 0; i < N; i = i + 1) begin
                    dpos = DPOS_TAB[i*16 +: CIW];
                    cw_dpart[i] = cw[dpos];
                end
            end else begin
                cw_dpart = cw[C-1 -: CD];
            end
        end
    endfunction
    function [CC-1:0] cw_cpart;
        input [C-1:0] cw;
        integer pos;
        begin
            cw_cpart = {CC{1'b0}};
            if (CODE == 0) begin
                cw_cpart[0] = cw[0];
                for (pos = 0; pos < P; pos = pos + 1)
                    if ((1 << pos) < C)
                        cw_cpart[1 + pos] = cw[1 << pos];
            end else begin
                cw_cpart = cw[CC-1:0];
            end
        end
    endfunction

    function [C-1:0] cw_join;
        input [CD-1:0] dp;
        input [CC-1:0] cp;
        integer pos;
        integer i;
        reg [CIW-1:0] dpos;
        begin
            cw_join = {C{1'b0}};
            if (CODE == 0) begin
                cw_join[0] = cp[0];
                for (pos = 0; pos < P; pos = pos + 1)
                    if ((1 << pos) < C)
                        cw_join[1 << pos] = cp[1 + pos];
                for (i = 0; i < N; i = i + 1) begin
                    dpos = DPOS_TAB[i*16 +: CIW];
                    cw_join[dpos] = dp[i];
                end
            end else begin
                cw_join = {dp, cp};
            end
        end
    endfunction

    //=================================================================================
    // Memory array — stores ecc-protected codewords (joint form)
    //=================================================================================
    reg [C-1:0] mem [0:DJ-1];

    //=================================================================================
    // Encoder / decoder interface signals (driven by the code-specific blocks below)
    //=================================================================================
    reg [C-1:0] enc_cw;
    reg [C-1:0] scrub_enc_cw;     // re-encoded scrubber data (separate to avoid loops in always_comb)

    //=================================================================================
    // Effective port multiplexers (user vs. scrubber)
    //=================================================================================
    wire         effective_rena;
    wire [A-1:0] effective_radr;
    wire         effective_wena;
    wire [A-1:0] effective_wadr;
    wire [C-1:0] effective_wdat;

    //=================================================================================
    // READ PORT — register the raw codeword (using muxed address / enable)
    //=================================================================================
    reg [C-1:0] read_cw;

    //=================================================================================
    // OPTIONAL INJECT — XOR the i_inject_mask into the codeword before the decoder.
    // When INJECT_PORT = 0, i_inject_mask is ignored and the decoder sees read_cw unmodified.
    //=================================================================================
    wire [C-1:0] decoder_input = INJECT_PORT ? (read_cw ^ i_inject_mask) : read_cw;

    //=================================================================================
    // DECODER outputs (shared by both codes)
    //=================================================================================
    reg  [N-1:0]  decoded_data;
    reg           decoded_sec;
    reg           decoded_ded;

    generate
        if (CODE == 0) begin : gen_hamming
            //=========================================================================
            // HAMMING SECDED
            //=========================================================================
            localparam int CW = (1 << P);               // Padded width (guarantees safe syndrome indexing)

            reg [P-1:0]  syndrome;
            reg          overall_parity;
            reg [CW-1:0] corrected_cw;        // zero-padded to CW so syndrome index is always valid

            // ENCODER — map N-bit data to C-bit codeword
            always @* begin : encoder
                integer didx_enc;
                integer pos_enc;
                integer i_enc;

                enc_cw = {C{1'b0}};
                didx_enc = 0;
                for (pos_enc = 1; pos_enc < C; pos_enc = pos_enc + 1) begin
                    if ((pos_enc & (pos_enc - 1)) != 0) begin
                        enc_cw[pos_enc] = wdata[didx_enc];
                        didx_enc        = didx_enc + 1;
                    end
                end
                for (i_enc = 0; i_enc < P; i_enc = i_enc + 1) begin
                    for (pos_enc = 1; pos_enc < C; pos_enc = pos_enc + 1) begin
                        if (((pos_enc >> i_enc) & 1) && (pos_enc != (1 << i_enc)))
                            enc_cw[1 << i_enc] = enc_cw[1 << i_enc] ^ enc_cw[pos_enc];
                    end
                end
                enc_cw[0] = ^enc_cw;
            end

            // DECODER — syndrome computation, correction, and data extraction
            always @* begin : decoder
                integer i_dec;
                integer pos_dec;
                integer didx_dec;

                // Step 1 — syndrome
                for (i_dec = 0; i_dec < P; i_dec = i_dec + 1) begin
                    syndrome[i_dec] = 1'b0;
                    for (pos_dec = 1; pos_dec < C; pos_dec = pos_dec + 1) begin
                        if ((pos_dec >> i_dec) & 1)
                            syndrome[i_dec] = syndrome[i_dec] ^ decoder_input[pos_dec];
                    end
                end
                overall_parity = ^decoder_input;

                // Step 2 — error classification and correction
                corrected_cw = {{(CW - C){1'b0}}, decoder_input};
                decoded_sec = 1'b0;
                decoded_ded = 1'b0;
                if (syndrome != {P{1'b0}} && overall_parity == 1'b1) begin
                    corrected_cw[syndrome] = ~corrected_cw[syndrome];
                    decoded_sec = 1'b1;
                end
                else if (syndrome != {P{1'b0}} && overall_parity == 1'b0) begin
                    decoded_ded = 1'b1;
                end
                else if (syndrome == {P{1'b0}} && overall_parity == 1'b1) begin
                    decoded_sec = 1'b1;
                end

                // Step 3 — extract data bits
                decoded_data = {N{1'b0}};
                didx_dec = 0;
                for (pos_dec = 1; pos_dec < C; pos_dec = pos_dec + 1) begin
                    if ((pos_dec & (pos_dec - 1)) != 0) begin
                        decoded_data[didx_dec] = corrected_cw[pos_dec];
                        didx_dec               = didx_dec + 1;
                    end
                end
            end

            // Re-encode the corrected data for the scrub write-back
            always @* begin : scrub_encoder
                integer didx_e;
                integer pos_e;
                integer i_e;
                scrub_enc_cw = {C{1'b0}};
                didx_e = 0;
                for (pos_e = 1; pos_e < C; pos_e = pos_e + 1) begin
                    if ((pos_e & (pos_e - 1)) != 0) begin
                        scrub_enc_cw[pos_e] = decoded_data[didx_e];
                        didx_e              = didx_e + 1;
                    end
                end
                for (i_e = 0; i_e < P; i_e = i_e + 1) begin
                    for (pos_e = 1; pos_e < C; pos_e = pos_e + 1) begin
                        if (((pos_e >> i_e) & 1) && (pos_e != (1 << i_e)))
                            scrub_enc_cw[1 << i_e] = scrub_enc_cw[1 << i_e] ^ scrub_enc_cw[pos_e];
                    end
                end
                scrub_enc_cw[0] = ^scrub_enc_cw;
            end
        end else begin : gen_rs
            //=========================================================================
            // REED-SOLOMON SYMBOL CODE
            //=========================================================================
            reg [K*SYM-1:0]  dpad_w;
            reg [K*SYM-1:0]  dpad_s;
            reg [NS*SYM+1:0] rs_res;

            always @* begin : rs_encoder
                dpad_w         = {K*SYM{1'b0}};
                dpad_w[N-1:0]  = wdata;
                enc_cw         = rs_encode(dpad_w);
            end

            always @* begin : rs_scrub_encoder
                dpad_s         = {K*SYM{1'b0}};
                dpad_s[N-1:0]  = decoded_data;
                scrub_enc_cw   = rs_encode(dpad_s);
            end

            always @* begin : rs_decoder
                rs_res       = rs_decode(decoder_input);
                decoded_data = rs_res[CC +: N];
                decoded_sec  = rs_res[NS*SYM];
                decoded_ded  = rs_res[NS*SYM+1];
            end
        end
    endgenerate

    //=================================================================================
    // OPTIONAL SYNC_STATUS — one extra rclk flop stage on the decoder outputs.
    //=================================================================================
    reg [N-1:0] rdata_r;
    reg         sec_r;
    reg         ded_r;

    always @(posedge rclk) begin
        if (rrst) begin
            rdata_r <= {N{1'b0}};
            sec_r   <= 1'b0;
            ded_r   <= 1'b0;
        end else begin
            rdata_r <= decoded_data;
            sec_r   <= decoded_sec;
            ded_r   <= decoded_ded;
        end
    end

    assign rdata = SYNC_STATUS ? rdata_r : decoded_data;
    assign sec   = SYNC_STATUS ? sec_r   : decoded_sec;
    assign ded   = SYNC_STATUS ? ded_r   : decoded_ded;

    //=================================================================================
    // OPTIONAL SCRUB_ENABLE — single-clock idle-time read-modify-write scrubber.
    //
    // FSM phases (advances on each rclk when user is idle):
    //   IDLE     : wait for user to be idle, then issue a scrub read at scrub_addr.
    //   WAIT     : let the decoder settle on the captured read_cw.
    //   WRITEBK  : if `decoded_sec`, write the corrected codeword back to mem[scrub_addr].
    //              `o_scrub_correct` pulses high for this cycle so external trackers can
    //              count corrections. Then advance scrub_addr.
    //
    // The scrubber muxes onto the EXISTING read / write ports — there's no extra port for
    // the scrub flow. When SCRUB_ENABLE=0, the effective_* signals pass user signals straight
    // through.
    //=================================================================================
    reg [A-1:0] scrub_addr_r;
    reg [1:0]   scrub_state_r;
    localparam logic [1:0] SCRUB_IDLE    = 2'd0;
    localparam logic [1:0] SCRUB_WAIT    = 2'd1;
    localparam logic [1:0] SCRUB_WRITEBK = 2'd2;

    wire user_idle = ~rena & ~wena & ~wrst;

    always @(posedge rclk) begin
        if (rrst) begin
            scrub_addr_r  <= {A{1'b0}};
            scrub_state_r <= SCRUB_IDLE;
        end else if (SCRUB_ENABLE) begin
            case (scrub_state_r)
                SCRUB_IDLE:    if (user_idle) scrub_state_r <= SCRUB_WAIT;
                SCRUB_WAIT:    scrub_state_r <= SCRUB_WRITEBK;
                SCRUB_WRITEBK: begin
                    scrub_addr_r  <= scrub_addr_r + {{(A-1){1'b0}}, 1'b1};
                    scrub_state_r <= SCRUB_IDLE;
                end
                default:       scrub_state_r <= SCRUB_IDLE;
            endcase
        end
    end

    wire scrub_issue_read = SCRUB_ENABLE & (scrub_state_r == SCRUB_IDLE) & user_idle;
    wire scrub_writeback  = SCRUB_ENABLE & (scrub_state_r == SCRUB_WRITEBK) & decoded_sec;

    //--- Effective port multiplexers --------------------------------------------------
    assign effective_rena = rena | scrub_issue_read;
    assign effective_radr = scrub_issue_read ? scrub_addr_r : radr;
    assign effective_wena = (!wrst && wena) | scrub_writeback;
    assign effective_wadr = scrub_writeback ? scrub_addr_r : wadr;
    assign effective_wdat = scrub_writeback ? scrub_enc_cw : enc_cw;

    //--- Telemetry --------------------------------------------------------------------
    assign o_scrub_busy    = SCRUB_ENABLE & (scrub_state_r != SCRUB_IDLE);
    assign o_scrub_addr    = scrub_addr_r;
    assign o_scrub_correct = scrub_writeback;

    //=================================================================================
    // STORAGE — use hard Sky130 SRAMs for the default ASIC geometry.
    // Other parameterizations and simulation retain the inferred array.
    //=================================================================================
    generate
        if (SPLIT_STORAGE) begin : gen_split_storage
            // Data part and check part in two arrays addressed in parallel.
            reg [CD-1:0] mem_d [0:DS-1];
            reg [CC-1:0] mem_c [0:DS-1];

            always @(posedge rclk) begin
                if (rrst)
                    read_cw <= {C{1'b0}};
                else if (effective_rena)
                    read_cw <= cw_join(mem_d[effective_radr], mem_c[effective_radr]);
            end

            always @(posedge wclk) begin
                if (effective_wena) begin
                    mem_d[effective_wadr] <= cw_dpart(effective_wdat);
                    mem_c[effective_wadr] <= cw_cpart(effective_wdat);
                end
            end
        end
`ifdef SKY130_SRAM
        else if (CODE == 0 && N == 8 && D == 1024) begin : gen_sky130_sram
            wire [15:0] macro_wdat = effective_wdat;
            wire [15:0] macro_rdat;

            always @* begin
                read_cw = rrst ? {C{1'b0}} : macro_rdat[C-1:0];
            end

            for (genvar slice = 0; slice < 2; slice = slice + 1) begin : gen_slice
                sky130_sram_1kbyte_1rw1r_8x1024_8 ram (
                    .clk0   (wclk),
                    .csb0   (!effective_wena),
                    .web0   (1'b0),
                    .wmask0 (1'b1),
                    .addr0  (effective_wadr),
                    .din0   (macro_wdat[slice*8 +: 8]),
                    .dout0  (),
                    .clk1   (rclk),
                    .csb1   (!effective_rena),
                    .addr1  (effective_radr),
                    .dout1  (macro_rdat[slice*8 +: 8])
                );
            end
        end
`endif
        else begin : gen_inferred_memory
            always @(posedge rclk) begin
                if (rrst)
                    read_cw <= {C{1'b0}};
                else if (effective_rena)
                    read_cw <= mem[effective_radr];
            end

            always @(posedge wclk) begin
                if (effective_wena)
                    mem[effective_wadr] <= effective_wdat;
            end
        end
    endgenerate

endmodule : ecc_memory
`default_nettype wire
