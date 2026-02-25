//-------------------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital to Me
// Company:     It's All Digital to Me
// Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//
// Module:      SimpleMemory
// Description: Parameterizable single-port memory (register-file style).
//              - Combinational (asynchronous) read: addr → rdat (no clock latency)
//              - Synchronous write on posedge clk when wena is asserted
//              - Active-low asynchronous reset initializes memory from an optional hex file
//                (MEMINIT_FILE) or clears to zero. Initialization is simulation-only.
//
//              This coding style infers Distributed RAM (LUT-RAM) on Xilinx FPGAs and
//              register-based memory on Intel FPGAs. It does NOT infer Block RAM because
//              the read path is combinational (not registered).
//
// Block Diagram:
//
//       wdat[D-1:0] ──┐          ┌──────────────┐
//                     ├─────────>│              │
//       addr[A-1:0] ──┼─────────>│  mem[0:N-1]  ├──────> rdat[D-1:0]
//                     │    ┌────>│  (D bits)    │  (combinational)
//       wena ─────────┘    │     └──────────────┘
//                          │           ^
//       clk ───────────────┘           │
//       rstn ──────────────────────────┘ (async clear / init)
//
// Parameters:
//   D              Data width in bits (default 32)
//   N              Number of memory locations (default 1024)
//   A              Address width (auto-derived: $clog2(N))
//   MEMINIT_FILE   Optional hex file path for $readmemh during reset (sim only)
//
// Port Notes:
//   - rena is present for interface consistency with other memory modules but does NOT
//     gate the read. The output rdat always reflects mem[addr] combinationally.
//
// Bugs Fixed (2026-02-25):
//   1. synthesis_translate pragma had wrong syntax — guards were non-functional, exposing
//      simulation-only $readmemh and for-loop initialization to the synthesizer.
//   2. Mixed blocking/non-blocking assignments in async-reset always block (cosmetic).
//
//-------------------------------------------------------------------------------------------------
`default_nettype none
module SimpleMemory
#(  //------------------------------------------//-----------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//-----------------------------
    parameter int       D = 32,                 // Data bus width in bits
    parameter int       N = 1024,               // Number of elements in the RAM
    parameter int       A = $clog2(N),          // Address bus width in bits
    parameter string    MEMINIT_FILE = ""       // Memory initialization file (sim only)
)  (//------------------------------------------//-----------------------------
    // Global Signals                           // Descriptions
    //------------------------------------------//-----------------------------
    input  wire         clk,                    // Core clock
    input  wire         rstn,                   // Core reset (active-low, asynchronous)
    //------------------------------------------//-----------------------------
    // RAM Interface                            // Descriptions
    //------------------------------------------//-----------------------------
    input  wire [A-1:0] addr,                   // Address (shared read/write)
    input  wire         wena,                   // Write enable
    input  wire [D-1:0] wdat,                   // Write data bus
    input  wire         rena,                   // Read enable (reserved — not used)
    output reg  [D-1:0] rdat                    // Read data bus (combinational)
);

    //-------------------------------------------------------------------------
    // Memory array
    //-------------------------------------------------------------------------
    reg [D-1:0] mem [0:N-1];

    //-------------------------------------------------------------------------
    // Combinational read — always reflects mem[addr]
    //-------------------------------------------------------------------------
    always_comb rdat = mem[addr];

    //-------------------------------------------------------------------------
    // Synchronous write with async reset (simulation initialization)
    //-------------------------------------------------------------------------
    always @(posedge clk, negedge rstn) begin
        if (~rstn) begin
            // synthesis translate_off
            if (MEMINIT_FILE != "") begin
                $readmemh(MEMINIT_FILE, mem);
            end
            else begin
                for (int i = 0; i < N; i++) begin
                    mem[i] <= {D{1'b0}};
                end
            end
            // synthesis translate_on
        end
        else if (wena) begin
            mem[addr] <= wdat;
        end
    end

endmodule : SimpleMemory
`default_nettype wire
