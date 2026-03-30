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
// Block Diagram:
//
//       wdata[N-1:0]                                                rdata[N-1:0]
//            |                                                           ^
//            v                                                           |
//      .-----------.       .---------------------.       .-----------.   |
//      |  ENCODER  |------>|  mem[0:D-1] (C-bit) |------>|  DECODER  |---+---> sec
//      '-----------'       '---------------------'       '-----------'   '---> ded
//            ^                   ^           ^                  ^
//            |                   |           |                  |
//          wclk                wclk        rclk               rclk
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
    parameter int N = 8,                // Data width in bits
    parameter int D = 1024,             // Memory depth (number of words)
    parameter int A = $clog2(D)         // Address width in bits (derived)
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
    output reg  [N-1:0] rdata,          // Read data (corrected)
    //----------------------------------//----------------------------------------------
    // ecc Status (read clock domain)   // Descriptions
    //----------------------------------//----------------------------------------------
    output reg          sec,            // Single Error Corrected
    output reg          ded             // Double Error Detected (uncorrectable)
);

    //=================================================================================
    // Compile-time Hamming parameter computation
    //=================================================================================
    // Returns the minimum number of Hamming parity bits P such that 2^P >= dw + P + 1.
    function automatic int calc_parity_bits(int dw);
        for (int p = 1; /* forever */; p = p + 1)
            if ((1 << p) >= dw + p + 1) return p;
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
    //  Step 1: Place data bits at non-power-of-2 positions (1-indexed).
    //  Step 2: Compute Hamming parity bits at power-of-2 positions.
    //  Step 3: Compute overall parity (position 0) for SECDED.
    //=================================================================================
    reg [C-1:0] enc_cw;

    always @* begin : encoder
        integer didx_enc;
        integer pos_enc;
        integer i_enc;

        enc_cw = {C{1'b0}};

        // Step 1 — place data bits
        didx_enc = 0;
        for (pos_enc = 1; pos_enc < C; pos_enc = pos_enc + 1) begin
            if ((pos_enc & (pos_enc - 1)) != 0) begin          // not a power of 2
                enc_cw[pos_enc] = wdata[didx_enc];
                didx_enc        = didx_enc + 1;
            end
        end

        // Step 2 — compute Hamming parity bits
        for (i_enc = 0; i_enc < P; i_enc = i_enc + 1) begin
            for (pos_enc = 1; pos_enc < C; pos_enc = pos_enc + 1) begin
                if (((pos_enc >> i_enc) & 1) && (pos_enc != (1 << i_enc)))
                    enc_cw[1 << i_enc] = enc_cw[1 << i_enc] ^ enc_cw[pos_enc];
            end
        end

        // Step 3 — overall parity (SECDED)
        enc_cw[0] = ^enc_cw;
    end

    //=================================================================================
    // WRITE PORT — store encoded codeword (gated by wrst)
    //=================================================================================
    always @(posedge wclk) begin
        if (!wrst && wena)
            mem[wadr] <= enc_cw;
    end

    //=================================================================================
    // READ PORT — register the raw codeword
    //=================================================================================
    reg [C-1:0] read_cw;

    always @(posedge rclk) begin
        if (rrst)
            read_cw <= {C{1'b0}};
        else if (rena)
            read_cw <= mem[radr];
    end

    //=================================================================================
    // DECODER — syndrome computation, correction, and data extraction
    //=================================================================================
    //  Step 1: Compute P-bit syndrome (XOR check over each parity group).
    //  Step 2: Compute overall parity of the entire codeword.
    //  Step 3: Classify error:
    //            syndrome==0 && overall==0 → no error
    //            syndrome!=0 && overall==1 → single-bit error → correct
    //            syndrome==0 && overall==1 → overall-parity-only error
    //            syndrome!=0 && overall==0 → double-bit error (uncorrectable)
    //  Step 4: Extract corrected data bits from non-power-of-2 positions.
    //=================================================================================
    reg  [P-1:0]  syndrome;
    reg           overall_parity;
    reg  [CW-1:0] corrected_cw;      // zero-padded to CW so syndrome index is always valid

    always @* begin : decoder
        integer i_dec;
        integer pos_dec;
        integer didx_dec;

        // Step 1 — syndrome
        for (i_dec = 0; i_dec < P; i_dec = i_dec + 1) begin
            syndrome[i_dec] = 1'b0;
            for (pos_dec = 1; pos_dec < C; pos_dec = pos_dec + 1) begin
                if ((pos_dec >> i_dec) & 1)
                    syndrome[i_dec] = syndrome[i_dec] ^ read_cw[pos_dec];
            end
        end

        // Step 2 — overall parity
        overall_parity = ^read_cw;

        // Step 3 — error classification and correction
        corrected_cw = {{(CW - C){1'b0}}, read_cw};
        sec = 1'b0;
        ded = 1'b0;

        if (syndrome != {P{1'b0}} && overall_parity == 1'b1) begin
            // Single-bit error at position 'syndrome' — correct it
            corrected_cw[syndrome] = ~corrected_cw[syndrome];
            sec = 1'b1;
        end
        else if (syndrome != {P{1'b0}} && overall_parity == 1'b0) begin
            // Double-bit error — uncorrectable
            ded = 1'b1;
        end
        else if (syndrome == {P{1'b0}} && overall_parity == 1'b1) begin
            // Only the overall parity bit is flipped — no data impact
            sec = 1'b1;
        end
        // else: syndrome==0 && overall==0 → no error

        // Step 4 — extract data bits
        rdata    = {N{1'b0}};
        didx_dec = 0;
        for (pos_dec = 1; pos_dec < C; pos_dec = pos_dec + 1) begin
            if ((pos_dec & (pos_dec - 1)) != 0) begin           // not a power of 2
                rdata[didx_dec] = corrected_cw[pos_dec];
                didx_dec        = didx_dec + 1;
            end
        end
    end

    //=================================================================================
    // Module instances
    //=================================================================================


endmodule : ecc_memory
`default_nettype wire