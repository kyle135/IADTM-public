//-------------------------------------------------------------------------------------------------
// Copyright:
// Company:     It's All Digital To Me Corp
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//
// Module:      ecc_memory
// Description: Dual-clock, dual-port memory with SECDED (Single Error Correction, Double Error
//              Detection) ecc using a parameterized Hamming code.
//
//              The module stores N-bit data words protected by P Hamming parity bits plus one
//              overall parity bit for SECDED, giving a total codeword width of C = N + P + 1.
//              P is the smallest integer satisfying 2^P >= N + P + 1.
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
// Optional features (all default off — when off, no extra logic):
//   SYNC_STATUS  : 1 = register `rdata` / `sec` / `ded` on rclk for one extra cycle of latency
//                  in exchange for cleaner setup-time at the integrator.
//   INJECT_PORT  : 1 = wire `i_inject_mask` into the decoder path so an external controller can
//                  XOR a one-hot (or arbitrary) bit pattern into the codeword between the memory
//                  and the decoder. Useful for self-test of single- and double-bit error paths.
//   SCRUB_ENABLE : 1 = enable a single-clock background read-modify-write scrubber. When the
//                  user is idle (`rena=0 && wena=0`) on any cycle, the scrubber walks `scrub_addr`
//                  through the memory, reads each codeword, and — when the decoder flags
//                  `sec` — writes the corrected codeword back to refresh single-bit-flipped
//                  storage. Requires `wclk == rclk` (the scrubber drives both ports on the read
//                  clock); behaviour with independent clocks is undefined.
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
    parameter int N            = 8,     // Data width in bits
    parameter int D            = 1024,  // Memory depth (number of words)
    parameter int A            = $clog2(D), // Address width in bits (derived)
    parameter bit SYNC_STATUS  = 0,     // 1 = extra rclk flop stage on rdata / sec / ded
    parameter bit INJECT_PORT  = 0,     // 1 = wire i_inject_mask XOR into the decoder path
    parameter bit SCRUB_ENABLE = 0      // 1 = idle-time read-modify-write scrubber (single-clock)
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
    output wire         sec,            // Single Error Corrected
    output wire         ded,            // Double Error Detected (uncorrectable)
    //----------------------------------//----------------------------------------------
    // Optional inject port             // Only effective when INJECT_PORT = 1
    //----------------------------------//----------------------------------------------
    input  wire [calc_codeword_width(N)-1:0] i_inject_mask, // XOR'd into codeword between mem and decoder
    //----------------------------------//----------------------------------------------
    // Optional scrubber telemetry      // Only meaningful when SCRUB_ENABLE = 1
    //----------------------------------//----------------------------------------------
    output wire         o_scrub_busy,   // 1 when scrubber is mid-iteration (not user-idle)
    output wire [A-1:0] o_scrub_addr,   // Current scrub address
    output wire         o_scrub_correct // Pulses 1 for one rclk cycle when scrubber writes back a corrected codeword
);

    //=================================================================================
    // Compile-time Hamming parameter computation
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
    function integer calc_codeword_width;
        input integer dw;
        begin
            calc_codeword_width = dw + calc_parity_bits(dw) + 1;
        end
    endfunction

    localparam int P  = calc_parity_bits(N);    // Hamming parity bits
    localparam int C  = N + P + 1;              // Total codeword width
    localparam int CW = (1 << P);               // Padded width (guarantees safe syndrome indexing)

    //=================================================================================
    // Memory array — stores ecc-protected codewords
    //=================================================================================
    reg [C-1:0] mem [0:D-1];

    //=================================================================================
    // ENCODER — map N-bit data to C-bit codeword
    //=================================================================================
    reg [C-1:0] enc_cw;
    reg [C-1:0] scrub_enc_cw;     // re-encoded scrubber data (separate to avoid loops in always_comb)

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
    // DECODER — syndrome computation, correction, and data extraction
    //=================================================================================
    reg  [P-1:0]  syndrome;
    reg           overall_parity;
    reg  [CW-1:0] corrected_cw;        // zero-padded to CW so syndrome index is always valid
    reg  [N-1:0]  decoded_data;
    reg           decoded_sec;
    reg           decoded_ded;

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

    //--- Re-encode the corrected data for the scrub write-back -----------------------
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
`ifdef SKY130_SRAM
        if (N == 8 && D == 1024) begin : gen_sky130_sram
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
        end else begin : gen_inferred_memory
`else
        if (1) begin : gen_inferred_memory
`endif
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
