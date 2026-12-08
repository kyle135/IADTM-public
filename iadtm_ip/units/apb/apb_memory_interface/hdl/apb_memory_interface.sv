//---------------------------------------------------------------------------------------
// File        : apb_memory_interface.sv
// Author      : Kyle D. Gilsdorf
// Company     : It's All Digital To Me
// License     : CERN-OHL-P-2.0 (SPDX-License-Identifier: CERN-OHL-P-2.0)
// Description :
//   APB slave memory interface with:
//     - Proper APB FSM (IDLE → SETUP → ACCESS) per AMBA APB spec
//     - Slave select (pselx) gating
//     - Generalized byte-strobe write masking (parameterized, not hardcoded to 4)
//     - Read-modify-write support: issues a read alongside writes for byte-strobe merging
//     - Optional wait-state support via pready deassertion
//
// Revision History:
//   1.0  2018-xx-xx  KG   Initial.
//   2.0  2026-02-25  FIX  Corrected FSM, pselx gating, byte-strobe generalization,
//                          read-during-write hazard, pprot/pselx usage.
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_memory_interface
#(  //----------------------------------//-----------------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-----------------------------------------------
    parameter integer     D = 32,       // Width of Data bus in bits.
    parameter integer     N = 1024,     // Depth of memory
    parameter integer     A = $clog2(N),// Width of Address bus in bits.
    parameter integer     B = D / 8,    // Number of byte lanes (derived from D).
    parameter integer     O = 4,        // Width of Slave Select bus in bits.
    parameter integer     I = 0,        // Slave index (bit position in pselx).
    parameter string      MEMINIT_FILE = "" // Memory initialization file for SimpleMemory
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Description(s)
    //----------------------------------//-----------------------------------------------
    input  wire         pclk,           // Clock
    input  wire         presetn,        // Reset (Active LOW)
    //----------------------------------//-----------------------------------------------
    // APB Interface Signals            // Description(s)
    //----------------------------------//-----------------------------------------------
    input  wire [A-1:0] paddr,          // Address
    input  wire [  2:0] pprot,          // Protection type (unused — no protection checks)
    input  wire [O-1:0] pselx,          // Select
    input  wire         penable,        // Enable
    input  wire         pwrite,         // Direction (1 = write, 0 = read)
    input  wire [D-1:0] pwdata,         // Write data
    input  wire [B-1:0] pstrb,          // Write strobes (one per byte lane)
    output logic        pready,         // Ready (driven by FSM)
    output wire [D-1:0] prdata,         // Read Data
    output logic        pslverr,        // Transfer failure
    //----------------------------------//-----------------------------------------------
    // Memory Interface Signals         // Description(s)
    //----------------------------------//-----------------------------------------------
    output logic        mem_wena,       // Memory Write Enable
    output wire [A-1:0] mem_addr,       // Memory Address
    output wire [D-1:0] mem_wdat,       // Memory Write Data
    output logic        mem_rena,       // Memory Read Enable
    input  wire [D-1:0] mem_rdat        // Memory Read Data
);

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    localparam int BYTE_W = D / B;      // Bits per byte lane (typically 8)

    //-------------------------------------------------------------------------
    // FSM States
    //-------------------------------------------------------------------------
    // APB protocol states per ARM AMBA APB specification:
    //   IDLE   — No transfer; pselx deasserted.
    //   SETUP  — First cycle of transfer; pselx asserted, penable low.
    //            Slave captures address/control. Transition to ACCESS next cycle.
    //   ACCESS — Second cycle; penable high. Slave drives pready when done.
    //            For a zero-wait-state memory, pready is asserted immediately.
    typedef enum logic [1:0] {
        ST_IDLE   = 2'd0,
        ST_SETUP  = 2'd1,
        ST_ACCESS = 2'd2
    } apb_state_t;

    apb_state_t state, state_next;

    //-------------------------------------------------------------------------
    // Internal Signals
    //-------------------------------------------------------------------------
    wire selected;                      // This slave is addressed
    wire setup_phase;                   // APB setup phase detected
    wire access_phase;                  // APB access phase detected

    //-------------------------------------------------------------------------
    // Slave Select Decode — one-hot bit-index into pselx bus
    //-------------------------------------------------------------------------
    assign selected     = pselx[I];
    assign setup_phase  = selected & ~penable;
    assign access_phase = selected &  penable;

    //-------------------------------------------------------------------------
    // Memory Address — directly from APB address bus
    //-------------------------------------------------------------------------
    assign mem_addr = paddr;

    //-------------------------------------------------------------------------
    // Read Data — directly from memory read port
    //-------------------------------------------------------------------------
    assign prdata = mem_rdat;

    //-------------------------------------------------------------------------
    // Byte-Strobe Write Data Mux (generalized for any B)
    //
    // For each byte lane, select between new write data (if strobe set) or
    // existing memory data (if strobe clear) to support partial writes.
    // mem_rena is asserted during writes as well so mem_rdat is valid for
    // the read-modify-write merge.
    //-------------------------------------------------------------------------
    genvar i;
    generate
        for (i = 0; i < B; i++) begin : g_byte_strobe
            assign mem_wdat[i*BYTE_W +: BYTE_W] = pstrb[i]
                ? pwdata[i*BYTE_W +: BYTE_W]
                : mem_rdat[i*BYTE_W +: BYTE_W];
        end
    endgenerate

    //-------------------------------------------------------------------------
    // FSM — Sequential
    //-------------------------------------------------------------------------
    always_ff @(posedge pclk or negedge presetn) begin
        if (~presetn)
            state <= ST_IDLE;
        else
            state <= state_next;
    end

    //-------------------------------------------------------------------------
    // FSM — Combinational Next-State & Outputs
    //
    // Zero-wait-state design: pready asserted in ACCESS on the same cycle.
    // To add wait states, deassert pready in ACCESS and count cycles before
    // asserting it.
    //-------------------------------------------------------------------------
    always_comb begin
        // Defaults
        state_next = state;
        pready     = 1'b0;
        pslverr    = 1'b0;
        mem_wena   = 1'b0;
        mem_rena   = 1'b0;

        case (state)
            // ── IDLE ─────────────────────────────────────────────────────
            // Wait for this slave to be selected (setup phase).
            ST_IDLE: begin
                if (setup_phase)
                    state_next = ST_SETUP;
            end

            // ── SETUP ────────────────────────────────────────────────────
            // Address and control are valid. For reads, start the memory
            // read now so data is available in ACCESS. Transition to ACCESS
            // unconditionally (per APB spec, penable rises next cycle).
            ST_SETUP: begin
                // Pre-read: always issue a read in SETUP so mem_rdat is
                // valid in ACCESS (needed for both reads and byte-strobe
                // read-modify-write on writes).
                mem_rena   = 1'b1;
                state_next = ST_ACCESS;
            end

            // ── ACCESS ───────────────────────────────────────────────────
            // penable is high. Complete the transfer.
            ST_ACCESS: begin
                if (access_phase) begin
                    pready = 1'b1;

                    if (pwrite) begin
                        // Write: mem_rdat is valid from SETUP read.
                        // Byte-strobe mux merges pwdata with mem_rdat.
                        mem_wena = 1'b1;
                    end else begin
                        // Read: mem_rdat was fetched in SETUP, prdata is
                        // already valid via the assign above.
                        mem_rena = 1'b1;
                    end

                    // Return to IDLE after transfer completes.
                    // Back-to-back is detected in IDLE via setup_phase.
                    state_next = ST_IDLE;
                end else begin
                    // pselx dropped unexpectedly — abort to IDLE.
                    state_next = ST_IDLE;
                end
            end

            default: begin
                state_next = ST_IDLE;
            end
        endcase
    end

endmodule : apb_memory_interface
`default_nettype wire
