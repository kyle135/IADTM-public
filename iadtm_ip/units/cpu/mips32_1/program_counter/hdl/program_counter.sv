//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter
// Description:  Program counter for MIPS 32-bit CPU. Computes the next PC
//               based on sequential increment (+4), branch offsets, or jump
//               targets. Supports J and JAL jump instructions. Resets to the
//               MIPS KSEG1 boot vector (0xBFC00000).
//-----------------------------------------------------------------------------
`default_nettype wire
module program_counter
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Description(s)
    //--------------------------------------//-------------------------------------------
    parameter integer   A = 32              // Bit-Width of CPU Address Bus
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Direction, Size & Description(s)
    //--------------------------------------//-------------------------------------------
    input  wire         i_clk,                // [I][1] Core Clock
    input  wire         i_rst_n,               // [I][1] Active-Low Asynchronous Reset
    //--------------------------------------//-------------------------------------------
    // Control Signals                      // Direction, Size & Description(s)
    //--------------------------------------//-------------------------------------------
    input  wire [A-1:0] instruction,        // [I][A] Current instruction Word
    input  wire         zero,               // [I][1] alu zero Flag (branch condition)
    input  wire         jump,               // [I][1] jump instruction Flag
    input  wire         branch,             // [I][1] branch instruction Flag
    input  wire         delay_slot_active,  // [I][1] Delay slot instruction is in RD stage
    input  wire [A-1:0] jump_target,         // [I][A] Register-based jump target (JR/JALR)
    input  wire         stall,              // [I][1] Hold PC (fetch in-flight or downstream stall)
    input  wire         exception_taken,    // [I][1] CP0 commands a PC redirect this cycle
    input  wire [A-1:0] exception_vector,   // [I][A] Vector target (CP0 exception entry or EPC for ERET)
    //--------------------------------------//-------------------------------------------
    // Outputs                              // Direction, Size & Description(s)
    //--------------------------------------//-------------------------------------------
    output reg  [A-1:0] program_counter      // [O][A] Current Program counter Value
);

    import mips32_1_hdl_pkg::*;


    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam [A-1:0] PC_INCREMENT = {{(A-3){1'b0}}, 3'b100}; // +4 bytes per instr
    localparam [A-1:0] RESET_VECTOR = 'hBFC00000;              // MIPS KSEG1 boot vector

    //-----------------------------------------------------------------------------------
    // Signal Declarations
    //-----------------------------------------------------------------------------------
    wire [A-1:0] incremented_pc;
    wire [A-1:0] branch_address;
    wire [A-1:0] pc_offset;
    wire [A-1:0] sign_extend_offset;
    reg  [A-1:0] next_pc;

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign incremented_pc    = program_counter + PC_INCREMENT;
    assign sign_extend_offset = {{(A-16){instruction[15]}}, instruction[15:0]};
    assign pc_offset         = sign_extend_offset << 2;
    assign branch_address    = 32'(incremented_pc + pc_offset);

    always @* begin
        // Exception entry / ERET has the highest priority: it bypasses delay-slot
        // tracking and branch/jump arbitration and always overrides the stall hold
        // (exception_taken is gated upstream so it asserts only when a redirect is
        // actually intended this cycle).
        if (exception_taken)
            next_pc = exception_vector;
        // During delay slot execution (delay_slot_active=1), compute PC+4 even if a branch
        // was just decoded. This allows the delay slot instruction to execute before the
        // branch target is fetched. After the delay slot moves to EX stage, the branch target
        // will be computed and fetched in the next cycle.
        else if (delay_slot_active)
            next_pc = incremented_pc;
        else if (branch && zero)
            next_pc = branch_address;
        else if (jump && ((instruction[31:26] == J_OP) || (instruction[31:26] == JAL_OP)))
            // MIPS32 spec: jumpAddr = {PC+4[31:28], target[25:0], 2'b00}
            next_pc = {incremented_pc[A-1:A-4], instruction[25:0], 2'b00};
        else if (jump) // JR / JALR — register-based jump
            next_pc = jump_target;
        else
            next_pc = incremented_pc;
    end

    //-----------------------------------------------------------------------------------
    // Synchronous Logic
    //-----------------------------------------------------------------------------------
    // Exception redirects override the stall hold so the vector is fetched the cycle
    // it is signalled — even if the IF FSM was holding PC for an in-flight fetch, that
    // fetch is being discarded anyway by the accompanying full-pipeline flush.
    always @(posedge i_clk, negedge i_rst_n)
        if (~i_rst_n)
            // MIPS KSEG1 boot vector; the MMU maps it to physical 0x1FC00000.
            program_counter <= RESET_VECTOR;
        else if (exception_taken || !stall)
            program_counter <= next_pc;

endmodule : program_counter
`default_nettype wire
