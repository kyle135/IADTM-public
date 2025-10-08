//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        SimpleDualPortMemory.sv
//  Module:      SimpleDualPortMemory
//  Description: Simple Dual-Port RAM: This type allows read access through one port and
//               write access through the other. However, the same memory location cannot
//               be accessed simultaneously through both ports, as a write operation 
//               modifies the data and needs to be synchronized with a read or another 
//               write operation.
//               WRITE_FIRST enabled by default.
//  Date:        2025-07-24
//---------------------------------------------------------------------------------------
`default_nettype none
module TrueDualPortMemory
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int       D = 32,         // Data bus width in bits
    parameter int       N = 1024,       // Number of elements in the RAM (must be power of 2)
    parameter int       A = $clog2(D)   // Address bus width in bits
)  (//----------------------------------//-------------------------------------
    // Write Interface                  // Descriptions
    //----------------------------------//-------------------------------------
    input wire          wclk,           // Write Core clock
    input  wire [A-1:0] wadr,           // Write address
    input  wire         wena,           // Write enable
    input  wire [D-1:0] wdat,           // Write data bus
    //----------------------------------//-------------------------------------
    // Read Interface                   // Descriptions
    //----------------------------------//-------------------------------------
    input wire          rclk,           // Read Core clock
    input  wire [A-1:0] radr,           // Read address
    input  wire         rena,           // Read enable
    output reg  [D-1:0] rdat            // Read data bus
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg [D-1:0] mem [N];

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // always @* rdat = mem[radr];

    // synthesis_translate off
    initial begin
        for (int i = 0; i < N; i++) begin
            mem[i] = {D{1'b0}}; // Initialize memory to zero
        end
    end
    // synthesis_translate on    

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge wclk)
        if (wena) mem[wadr] = wdat;

    always @(negedge rclk)
        rdat <= mem[radr];

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------

endmodule : TrueDualPortMemory
`default_nettype wire