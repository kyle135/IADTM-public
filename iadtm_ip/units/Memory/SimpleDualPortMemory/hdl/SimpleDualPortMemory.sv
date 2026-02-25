//-------------------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital to Me
// Company:     It's All Digital to Me
// Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//
// Module:      SimpleDualPortMemory
// Description: Simple Dual-Port RAM with independent read and write clock domains.
//              One port is write-only (wclk domain) and the other is read-only (rclk domain).
//              The memory array is inferred as Block RAM (BRAM) on Xilinx / Intel FPGAs.
//
//              This is NOT a True Dual-Port RAM — there is no read-during-write hazard to
//              manage because each port serves a single function.
//
// Block Diagram:
//
//       wdat[D-1:0]                                     rdat[D-1:0]
//            |                                               ^
//            v                                               |
//      .-----------.       .---------------------.     .-----------.
//      | WRITE     |------>|  mem[0:N-1] (D-bit) |---->| READ      |
//      | PORT      |       '---------------------'     | PORT      |
//      '-----------'                                   '-----------'
//         ^    ^                                          ^    ^
//         |    |                                          |    |
//       wclk  wena                                      rclk  rena
//
// Bugs Fixed (2026-02-25):
//   1. A = $clog2(D) — derived address from data width instead of depth N.
//   2. Single clk/rstn ports — testbench expects independent wclk/rclk; no reset needed.
//   3. Read on negedge clk — prevents BRAM inference; changed to posedge rclk.
//   4. rena declared but never used — read now gated by rena.
//   5. Blocking assignment in clocked write — changed to non-blocking (<=).
//   6. rstn declared but unused — removed (memory doesn't need reset).
//   7. synthesis_translate pragma had wrong syntax.
//   8. WRITE_FIRST description was misleading for a simple dual-port with separate clocks.
//
// Date:        2025-07-24
//-------------------------------------------------------------------------------------------------
`default_nettype none
module SimpleDualPortMemory
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       D = 32,         // Data bus width in bits
    parameter int       N = 1024,       // Number of elements in the RAM
    parameter int       A = $clog2(N)   // Address bus width in bits (derived from depth)
)  (//----------------------------------//--------------------------------------------------
    // Write Interface (wclk domain)    // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         wclk,           // Write clock
    input  wire [A-1:0] wadr,           // Write address
    input  wire         wena,           // Write enable
    input  wire [D-1:0] wdat,           // Write data bus
    //----------------------------------//--------------------------------------------------
    // Read Interface (rclk domain)     // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         rclk,           // Read clock
    input  wire [A-1:0] radr,           // Read address
    input  wire         rena,           // Read enable
    output reg  [D-1:0] rdat            // Read data bus (registered)
);

    //-------------------------------------------------------------------------------------
    // Memory array
    //-------------------------------------------------------------------------------------
    reg [D-1:0] mem [0:N-1];

    //-------------------------------------------------------------------------------------
    // Simulation-only initialization
    //-------------------------------------------------------------------------------------
    // synthesis translate_off
    initial begin
        for (int i = 0; i < N; i++) begin
            mem[i] = {D{1'b0}};
        end
    end
    // synthesis translate_on

    //-------------------------------------------------------------------------------------
    // Write port (wclk domain)
    //-------------------------------------------------------------------------------------
    always @(posedge wclk) begin
        if (wena)
            mem[wadr] <= wdat;
    end

    //-------------------------------------------------------------------------------------
    // Read port (rclk domain) — registered output for BRAM inference
    //-------------------------------------------------------------------------------------
    always @(posedge rclk) begin
        if (rena)
            rdat <= mem[radr];
    end

    //-------------------------------------------------------------------------------------
    // Module instances
    //-------------------------------------------------------------------------------------

endmodule : SimpleDualPortMemory
`default_nettype wire