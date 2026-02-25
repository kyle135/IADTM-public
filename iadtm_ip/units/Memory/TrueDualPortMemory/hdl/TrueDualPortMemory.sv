//-------------------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital to Me
// Company:     It's All Digital to Me
// Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//
// Module:      TrueDualPortMemory
// Description: True Dual-Port RAM with two fully independent read/write ports (Port A and
//              Port B). Each port has its own clock, address, write-enable, write-data,
//              read-enable, and read-data. Both ports can simultaneously read and/or write
//              to any address.
//
//              WRITE_FIRST mode: When a port writes, that port's read output reflects the
//              newly-written data on the same clock edge.
//
//              This coding style infers Xilinx BRAM (RAMB36E1/RAMB18E1) and Intel M20K/M10K
//              block RAM primitives when both ports use posedge-triggered registered reads.
//
// Block Diagram:
//
//       Port A                                                 Port B
//    .-------------------.     .---------------------.     .-------------------.
//    | aclk     ardat[D] |<----|                     |---->| brdat[D]    bclk  |
//    | aadr[A]           |     |   mem[0:N-1]        |     |          badr[A]  |
//    | awena             |---->|   (D bits wide)     |<----| bwena             |
//    | awdat[D]          |     |                     |     |          bwdat[D] |
//    | arena             |     '---------------------'     |          brena    |
//    '-------------------'                                 '-------------------'
//
// Simultaneous Access Rules:
//   - Both ports read different addresses  : OK — both get their data
//   - Both ports write different addresses  : OK — both writes succeed
//   - Both ports read the same address      : OK — both get the same data
//   - Port A writes addr X, Port B reads X  : Port B gets old or new data (undefined)
//   - Both ports write the same address     : UNDEFINED — one write may be lost
//
// Bugs Fixed (2026-02-25):
//   1. Module was NOT true dual-port — had only 1 write + 1 read port (simple dual-port).
//      Rewritten with 2 symmetric R/W ports (Port A and Port B).
//   2. Header/description referenced SimpleDualPortMemory everywhere.
//   3. A = $clog2(D) — derived address from data width instead of depth N.
//   4. Read on negedge — prevents BRAM inference; changed to posedge with WRITE_FIRST.
//   5. Blocking assignment in clocked write — changed to non-blocking.
//   6. rena unused — now gates each port's read register.
//   7. synthesis_translate pragma had wrong syntax.
//   8. mem [N] — changed to explicit mem [0:N-1].
//
// Date:        2025-07-24
//-------------------------------------------------------------------------------------------------
`default_nettype none
module TrueDualPortMemory
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       D = 32,         // Data bus width in bits
    parameter int       N = 1024,       // Number of elements in the RAM
    parameter int       A = $clog2(N)   // Address bus width in bits (derived from depth)
)  (//----------------------------------//--------------------------------------------------
    // Port A Interface (aclk domain)   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         aclk,           // Port A clock
    input  wire [A-1:0] aadr,           // Port A address
    input  wire         awena,          // Port A write enable
    input  wire [D-1:0] awdat,          // Port A write data
    input  wire         arena,          // Port A read enable
    output reg  [D-1:0] ardat,          // Port A read data (registered, WRITE_FIRST)
    //----------------------------------//--------------------------------------------------
    // Port B Interface (bclk domain)   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire         bclk,           // Port B clock
    input  wire [A-1:0] badr,           // Port B address
    input  wire         bwena,          // Port B write enable
    input  wire [D-1:0] bwdat,          // Port B write data
    input  wire         brena,          // Port B read enable
    output reg  [D-1:0] brdat           // Port B read data (registered, WRITE_FIRST)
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
    // Port A — WRITE_FIRST: write data is forwarded to read output on the same edge
    //-------------------------------------------------------------------------------------
    always @(posedge aclk) begin
        if (awena) begin
            mem[aadr] <= awdat;
            if (arena)
                ardat <= awdat;             // WRITE_FIRST: read sees new data
        end
        else if (arena) begin
            ardat <= mem[aadr];             // Normal read
        end
    end

    //-------------------------------------------------------------------------------------
    // Port B — WRITE_FIRST: write data is forwarded to read output on the same edge
    //-------------------------------------------------------------------------------------
    always @(posedge bclk) begin
        if (bwena) begin
            mem[badr] <= bwdat;
            if (brena)
                brdat <= bwdat;             // WRITE_FIRST: read sees new data
        end
        else if (brena) begin
            brdat <= mem[badr];             // Normal read
        end
    end

    //-------------------------------------------------------------------------------------
    // Module instances
    //-------------------------------------------------------------------------------------

endmodule : TrueDualPortMemory
`default_nettype wire