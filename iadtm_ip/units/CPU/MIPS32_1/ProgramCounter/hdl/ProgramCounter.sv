//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ProgramCounter
// Description:  Program Counter for MIPS 32-bit CPU. Computes the next PC
//               based on sequential increment (+4), branch offsets, or jump
//               targets. Supports J and JAL jump instructions. Resets to the
//               MIPS boot vector (0x1FC00000).
//-----------------------------------------------------------------------------
`default_nettype none
module ProgramCounter
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Description(s)
    //--------------------------------------//-------------------------------------------
    parameter integer   A = 32              // Bit-Width of CPU Address Bus
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Direction, Size & Description(s)
    //--------------------------------------//-------------------------------------------
    input  wire         clk,                // [I][1] Core Clock
    input  wire         rstn,               // [I][1] Active-Low Asynchronous Reset
    //--------------------------------------//-------------------------------------------
    // Control Signals                      // Direction, Size & Description(s)
    //--------------------------------------//-------------------------------------------
    input  wire [A-1:0] Instruction,        // [I][A] Current Instruction Word
    input  wire         Zero,               // [I][1] ALU Zero Flag (branch condition)
    input  wire         Jump,               // [I][1] Jump Instruction Flag
    input  wire         Branch,             // [I][1] Branch Instruction Flag
    input  wire [A-1:0] JumpTarget,         // [I][A] Register-based jump target (JR/JALR)
    //--------------------------------------//-------------------------------------------
    // Outputs                              // Direction, Size & Description(s)
    //--------------------------------------//-------------------------------------------
    output reg  [A-1:0] ProgramCounter      // [O][A] Current Program Counter Value
);

    import MIPS32_1_hdl_pkg::*;

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam [A-1:0] PC_INCREMENT = {{(A-3){1'b0}}, 3'b100}; // +4 bytes per instr
    localparam [A-1:0] RESET_VECTOR = 'h1FC00000;              // MIPS boot vector

    //-----------------------------------------------------------------------------------
    // Signal Declarations
    //-----------------------------------------------------------------------------------
    wire [A-1:0] IncrementedPC;
    wire [A-1:0] BranchAddress;
    wire [A-1:0] PCOffset;
    wire [A-1:0] SignExtendOffset;
    reg  [A-1:0] nextPC;

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign IncrementedPC    = ProgramCounter + PC_INCREMENT;
    assign SignExtendOffset = {{(A-16){Instruction[15]}}, Instruction[15:0]};
    assign PCOffset         = SignExtendOffset << 2;
    assign BranchAddress    = IncrementedPC + PCOffset;

    always @* begin
        if (Branch && Zero)
            nextPC = BranchAddress;
        else if (Jump && ((Instruction[31:26] == J_OP) || (Instruction[31:26] == JAL_OP)))
            // MIPS32 spec: JumpAddr = {PC+4[31:28], target[25:0], 2'b00}
            nextPC = {IncrementedPC[A-1:A-4], Instruction[25:0], 2'b00};
        else if (Jump) // JR / JALR — register-based jump
            nextPC = JumpTarget;
        else
            nextPC = IncrementedPC;
    end

    //-----------------------------------------------------------------------------------
    // Synchronous Logic
    //-----------------------------------------------------------------------------------
    always @(posedge clk, negedge rstn)
        if (~rstn)
            // MIPS boot vector at physical address 0x1FC00000
            ProgramCounter <= RESET_VECTOR;
        else
            ProgramCounter <= nextPC;

endmodule : ProgramCounter
`default_nettype wire
