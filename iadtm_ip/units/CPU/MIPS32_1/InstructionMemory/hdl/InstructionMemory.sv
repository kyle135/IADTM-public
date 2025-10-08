`default_nettype none
module InstructionMemory
#(  //--------------------------------------//---------------------------------------
    // Parameters                           // Description(s)
    //--------------------------------------//---------------------------------------
    parameter int       A,                  // Address width in bits
    parameter int       D                   // Data width in bits
)  (//--------------------------------------//---------------------------------------
    // Global Signals                       // Direction, Size & Description(s) 
    //--------------------------------------//---------------------------------------
    input  wire         clk,                // Core Clock
    input  wire         rstn,               // Asynchronous Reset, Synchronous Set (Active-Low)
    //--------------------------------------//----------------------------------------
    // Pipeline Control                     // Direction, Size & Description(s)
    //--------------------------------------//----------------------------------------
    input  wire         Stall,              // Stall Control
    input  wire         Flush,              // Flush Control
    input  wire [A-1:0] ProgramCounter,     // Instruction Address
    //--------------------------------------//----------------------------------------
    // AHB Instruction Interface            // Direction, Size & Description(s)
    //--------------------------------------//----------------------------------------
    output wire         HSEL,               // Reqeuster Select
    output wire         HWRITE,             // Reqeuster Write Enable
    output wire [  1:0] HTRANS,             // Reqeuster Transfer Type
    output wire [  2:0] HSIZE,              // Reqeuster Burst Size
    output wire [  3:0] HPROT,              // Reqeuster Protection
    output wire [A-1:0] HADDR,              // Reqeuster Address
    output wire [D-1:0] HWDATA,             // Reqeuster Write Data
    input  wire [D-1:0] HRDATA,             // Completer Read Data
    input  wire         HREADY,             // Completer Ready
    //--------------------------------------//---------------------------------------
    // Outputs                              // Direction, Size & Description(s)
    //--------------------------------------//---------------------------------------
    output wire         InstructionValid,   // Instruction Valid
    output wire [D-1:0] Instruction         // Instruction
);

    //-----------------------------------------------------------------------------------
    // Local net declarations
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic 
    //-----------------------------------------------------------------------------------
    assign HSEL       = 1'b1;               // Always Selected
    assign HWRITE     = 1'b0;               // Instruction Memory is Read-Only
    assign HTRANS     = (Stall) ? 2'b00 :   // If Stalled, IDLE Transfer
                        (Flush) ? 2'b00 :   // If Flushed, IDLE Transfer
                                  2'b10;    // Otherwise, NON-SEQUENTIAL Transfer
    assign HSIZE      = 3'b010;             // Word (4-byte)
    assign HPROT      = 4'b0011;            // Data or Instruction, Non-Privileged, Secure, Data Access
    assign HADDR      = ProgramCounter;     // Address from Program Counter
    assign HWDATA     = {D{1'b0}};          // No Write Data (Read-Only Memory)
    assign InstructionValid = HREADY;       // Instruction Valid when HREADY is High
    assign Instruction = HRDATA;            //

endmodule : InstructionMemory
`default_nettype wire
