//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: 
//
//-----------------------------------------------------------------------------
`default_nettype none
module ProgramCounter
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           //
    //--------------------------------------//-------------------------------------------
    parameter integer   A = 32              // Bit-Width of CPU
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // 
    //--------------------------------------//-------------------------------------------
    input  wire         clk,                // Core Clock
    input  wire         rstn,               // Asynchronous Reset, Synchronous Set (Active-Low)
    //--------------------------------------//-------------------------------------------
    //                                      //
    //--------------------------------------//-------------------------------------------
    input  wire [A-1:0] Instruction,        //
    input  wire         Zero,               //
    input  wire         Jump,               //
    input  wire         Branch,             //
    //---------------------------
    output reg  [A-1:0] ProgramCounter      //
);

    import MIPS32_1_hdl_pkg::*;
    
    //-----------------------------------------------------------------------------------
    // Signal Declarations
    //-----------------------------------------------------------------------------------
    // wire [31:0] pcInc;
    // wire [31:0] Branch1;
    // reg  [31:0] branchAdd1;
    // reg  [31:0] mux1; 
    // wire        select1;
    // wire [31:0] jumpAdd;
    // wire        ov;
    wire [A-1:0] IncrementedPC;
    wire [A-1:0] BranchAddress;
    wire [A-1:0] PCOffset;
    wire [A-1:0] SignExtendOffset;
    reg  [A-1:0] nextPC;

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combintational Logic
    //-----------------------------------------------------------------------------------
    assign IncrementedPC    = ProgramCounter + 32'h00000004;
    assign SignExtendOffset = {{16{ Instruction[15]}}, Instruction[15:0]};
    assign PCOffset         = SignExtendOffset << 2;
    assign BranchAddress    = IncrementedPC + PCOffset;
    // assign select1 = Branch & Zero;
    //    assign Branch1 = Instruction[15] ? {16'hFFFF, Instruction[15:0]} : {16'h0000, Instruction[15:0]}; // sign extension
    //    assign {ov,branchAdd} = pcInc + (Branch1 << 2); 
    //    assign jumpAdd = {pcInc[31:28],(Instruction[25:0] << 2 )};
    //
    
    always @ *
        if      (Branch & Zero                        ) nextPC = BranchAddress;
        else if (Jump   & Instruction[31:26] == J_OP  ) nextPC = { ProgramCounter[31:28], Instruction[25:0], 2'b00 };
        else if (Jump   & Instruction[31:26] == JAL_OP) nextPC = { ProgramCounter[31:28], Instruction[25:0], 2'b00 };
        // else if (Jump   & Instruction[31:26] == JR_OP ) nextPC = reg_jump_address_i;
        else                                            nextPC = IncrementedPC;
    
    
    //-----------------------------------------------------------------------------------
    // Synchronous Logic
    //-----------------------------------------------------------------------------------
    always @(posedge clk, negedge rstn)
        if (~rstn) 
            // This address is known as the "Boot Vector" or the "Reset Vector". The MIPS
            // processors' boot vector is located at physical address 0x1FC00000
            ProgramCounter <= 32'h1FC00000;
        else
            ProgramCounter <= nextPC;


endmodule : ProgramCounter
`default_nettype wire
