//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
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
    parameter integer   A = 32,             // Bit-Width of CPU Address Bus
    parameter bit       FAST_ADD = 1'b0     // 1: the branch target comes from a prefix adder (alu_fast_add)
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Direction, Size & Description(s)
    //--------------------------------------//-------------------------------------------
    input  wire         i_clk,                // [I][1] Core Clock
    input  wire         i_rst_n,               // [I][1] Active-Low Asynchronous Reset
    //--------------------------------------//-------------------------------------------
    // Control Signals                      // Direction, Size & Description(s)
    //--------------------------------------//-------------------------------------------
    input  wire [A-1:0] instruction,        // [I][A] RD-stage instruction (branch offset / jump target)
    input  wire [A-1:0] branch_pc,          // [I][A] Fetch PC that accompanies the RD-stage instruction
    input  wire         jump,               // [I][1] RD-stage jump instruction flag
    input  wire         redirect_fire,      // [I][1] Redirect the PC to redirect_target (overrides stall)
    input  wire [A-1:0] redirect_target,    // [I][A] Taken branch/jump target to load
    input  wire [A-1:0] jump_target,         // [I][A] Register-based jump target (JR/JALR)
    input  wire         stall,              // [I][1] Hold PC (fetch in-flight or downstream stall)
    input  wire         half_step,          // [I][1] MIPS16e mode: the PC steps by 2 (FEAT-051 step 10)
    input  wire         exception_taken,    // [I][1] CP0 commands a PC redirect this cycle
    input  wire [A-1:0] exception_vector,   // [I][A] Vector target (CP0 exception entry or EPC for ERET)
    //--------------------------------------//-------------------------------------------
    // Outputs                              // Direction, Size & Description(s)
    //--------------------------------------//-------------------------------------------
    output wire [A-1:0] branch_target,       // [O][A] Target of the RD-stage branch/jump
    output reg  [A-1:0] o_program_counter    // [O][A] Current Program counter Value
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
    assign incremented_pc    = o_program_counter + (half_step ? {{(A-2){1'b0}}, 2'b10} : PC_INCREMENT);
    assign sign_extend_offset = {{(A-16){instruction[15]}}, instruction[15:0]};
    assign pc_offset         = sign_extend_offset << 2;
    // The PC runs ahead of the RD stage, so branch targets are relative to the fetch PC that
    // travels with the branch (its address + 4), not to the current PC.
    generate
        if (FAST_ADD) begin : g_fast_branch
            alu_fast_add #(.D(A)) u_branch_add
            (   .i_a(branch_pc), .i_b(pc_offset), .i_carry(1'b0), .o_sum(branch_address), .o_carry());
        end
        else begin : g_branch
            assign branch_address = 32'(branch_pc + pc_offset);
        end
    endgenerate

    assign branch_target = !jump                                                            ? branch_address :
                           ((instruction[31:26] == J_OP) || (instruction[31:26] == JAL_OP)) ? {branch_pc[A-1:A-4], instruction[25:0], 2'b00} :
                                                                                              jump_target;

    always @* begin
        // Exception entry / ERET has the highest priority: it bypasses delay-slot
        // tracking and branch/jump arbitration and always overrides the stall hold
        // (exception_taken is gated upstream so it asserts only when a redirect is
        // actually intended this cycle).
        if (exception_taken)
            next_pc = exception_vector;
        else if (redirect_fire)
            next_pc = redirect_target;
        else
            next_pc = incremented_pc;
    end

    //-----------------------------------------------------------------------------------
    // Synchronous Logic
    //-----------------------------------------------------------------------------------
    // Exception and branch redirects override the stall hold so the new PC is loaded the
    // cycle it is signalled, even while the IF FSM holds the PC for a line refill: the
    // fetch in flight is for a wrong-path address and its line simply finishes filling
    // before the target is fetched.
    always @(posedge i_clk, negedge i_rst_n)
        if (~i_rst_n)
            // MIPS KSEG1 boot vector; the MMU maps it to physical 0x1FC00000.
            o_program_counter <= RESET_VECTOR;
        else if (exception_taken || redirect_fire || !stall)
            o_program_counter <= next_pc;

endmodule : program_counter
`default_nettype wire
