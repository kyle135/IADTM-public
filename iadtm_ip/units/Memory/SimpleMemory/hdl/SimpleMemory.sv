//------------------------------------------------------------------------------
//  File        : SimpleMemory.sv
//  Author      : (add as needed)
//  Description : Simple parameterizable single-port memory.
//                - Asynchronous (combinational) read via addr -> rdat
//                - Synchronous write on clk when wena asserted
//                - Active-low reset loads optional hex file or clears to 0
//  Parameters  :
//     D            Data width in bits (default 32)
//     N            Number of memory locations (power of 2, default 1024)
//     A            Address width (auto = $clog2(N))
//     MEMINIT_FILE Optional hex file for $readmemh during reset
//  Ports       :
//     clk          Clock
//     rstn         Active-low reset
//     addr [A-1:0] Address (used for both read and write)
//     wena         Write enable (write wdat to mem[addr])
//     wdat [D-1:0] Write data
//     rena         Read enable (currently not gating read; reserved for future)
//     rdat [D-1:0] Read data output (combinational)
//  Notes       :
//     - rena is present for interface consistency; read is always active.
//     - Memory model uses a packed array: reg [D-1:0] mem [N].
//     - For synthesis, initialization inside reset may be ignored depending
//       on tool; MEMINIT_FILE intended primarily for simulation.
//------------------------------------------------------------------------------
`default_nettype none
module SimpleMemory
#(  //------------------------------------------//-----------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//-----------------------------
    parameter int       D = 32,                 // Data bus width in bits
    parameter int       N = 1024,               // Number of elements in the RAM (must be power of 2)
    parameter int       A = $clog2(N),          // Address bus width in bits
    parameter string    MEMINIT_FILE = ""       // Memory initialization file (if any)
)  (//------------------------------------------//-----------------------------
    // Global Signals                           // Descriptions
    //------------------------------------------//-----------------------------
    input  wire         clk,                    // Core clock
    input  wire         rstn,                   // Core reset (active-low)
    //------------------------------------------//-----------------------------
    // RAM Interface                            // Descriptions
    //------------------------------------------//-----------------------------
    input  wire [A-1:0] addr,                    // Write address
    input  wire         wena,                   // Write enable
    input  wire [D-1:0] wdat,                   // Write data bus
    input  wire         rena,                   // Read enable
    output reg  [D-1:0] rdat                    // Read data bus
);

    //-------------------------------------------------------------------------
    // Local nets
    //-------------------------------------------------------------------------
    reg [D-1:0] mem [N];

    //-------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-------------------------------------------------------------------------
    always_comb rdat = mem[addr];

    //-------------------------------------------------------------------------
    // Sequential logic
    //-------------------------------------------------------------------------
    always @(posedge clk, negedge rstn) begin
        if (~rstn) begin
            // synthesis_translate off
            if (MEMINIT_FILE != "") begin
                // Load memory initialization file
                $readmemh(MEMINIT_FILE, mem);
            end
            else begin
                for (int i = 0; i < N; i++) begin
                    mem[i] = {D{1'b0}}; // Initialize memory to zero
                end
            end
            // synthesis_translate on 
        end
        else if (wena) begin
            mem[addr] <= wdat;
        end
    end

endmodule : SimpleMemory
`default_nettype wire
