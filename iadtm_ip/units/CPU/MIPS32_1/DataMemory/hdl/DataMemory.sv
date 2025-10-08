

`default_nettype none
module DataMemory
#(  //-------------------------------------//--------------------------------------------
    // Parameter(s)                        // Description(s)
    //-------------------------------------//--------------------------------------------
    parameter int       A = 32,            // Bit-Width of Address bus
    parameter int       D = 32,            // Bit-Width of Data busses
    parameter int       R = 32,            // General Purpose Register Count (removable param)
    parameter int       O = $clog2(R)      // Register Address bus width in bits.
)  (//-------------------------------------//--------------------------------------------
    // Global Signals                      // Description(s)
    //-------------------------------------//--------------------------------------------
    input  wire         clk,               // Core Clock
    input  wire         rstn,              // Asynchronous Reset, Synchronous Set (Active-Low)
    //-------------------------------------//--------------------------------------------
    // ALU Interface                       // Description(s)
    //-------------------------------------//--------------------------------------------
    input  wire [A-1:0] MemoryAddress,     // Memory Address
    input  wire [D-1:0] MemoryWriteData,   // Memory Write Data
    input  wire         MemoryRead,        // Memory Read Enable
    input  wire         MemoryWrite,       // Memory Write Enable
    output wire [D-1:0] MemoryReadData,    // Memory Read Data
    output wire         MemoryStall,       // Memory Stall Signal
    // ------------------------------------//--------------------------------------------
    // AHB Memory Interface                // Descriptions
    // ------------------------------------//--------------------------------------------
    output wire         HSEL,              // Select
    output wire         HWRITE,            // Write Enable
    output wire [  1:0] HTRANS,            // Transfer Type
    output wire [  2:0] HSIZE,             // Burst Size
    output wire [  3:0] HPROT,             // Protection
    output wire [A-1:0] HADDR,             // Address
    output wire [D-1:0] HWDATA,            // Write Data
    input  wire [D-1:0] HRDATA,            // Read Data
    input  wire         HREADY             // Ready
);


    //-----------------------------------------------------------------------------------
    // Local net declarations
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic 
    //-----------------------------------------------------------------------------------
    assign HSEL           = 1'b1;               // Always Selected
    assign HWRITE         = MemoryWrite;        // Write when MemoryWrite is High
    assign HTRANS         = (MemoryRead | MemoryWrite) ? 2'b10 : 2'b00; // NON-SEQUENTIAL for Read/Write, IDLE otherwise
    assign HSIZE          = 3'b010;             // Word (4-byte)
    assign HPROT          = 4'b0011;            // Data or Instruction, Non-Privileged, Secure, Data Access
    assign HADDR          = MemoryAddress;      // Address from ALU
    assign HWDATA         = MemoryWriteData;    // Write Data from ALU
    assign MemoryReadData = HRDATA;             // Read Data to ALU
    assign MemoryStall    = ~HREADY;            // Stall when not ready

endmodule : DataMemory
`default_nettype wire
