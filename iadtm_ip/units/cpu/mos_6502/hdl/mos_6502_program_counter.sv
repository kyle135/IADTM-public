//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_program_counter.sv
//  Module:      mos_6502_program_counter
//  Description:
//      Program counter for the MOS 6502 core. Computes the next PC value based
//      on control state, jump/branch targets, and return addresses. Also handles
//      increment and explicit load with reset to the 6502 reset vector address.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_program_counter
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16                    // Address width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Control signals                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_inc,                 // Program counter increment enable
    input  wire          i_load,                // Program counter load enable
    input  wire  [4:0]   i_ctrl_state,          // Control FSM state
    input  wire          i_is_jump,             // Jump instruction flag
    input  wire          i_is_branch,           // Branch instruction flag
    input  wire          i_is_rts,              // RTS instruction flag
    //------------------------------------------//---------------------------------------
    // Branch and jump targets                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_branch_taken,        // Branch taken flag
    input  wire  [A-1:0] i_branch_target,       // Computed branch target address
    input  wire  [A-1:0] i_eff_addr_final,      // Indexed effective address (jump target)
    input  wire  [A-1:0] i_pc_return,           // Return address (from RTS/RTI stack read)
    //------------------------------------------//---------------------------------------
    // Operand and vector latches               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [7:0]   i_op_lo,               // Latched operand low byte
    input  wire  [7:0]   i_op_hi,               // Latched operand high byte
    input  wire  [7:0]   i_ind_lo,              // Latched indirect low byte
    input  wire  [7:0]   i_ind_hi,              // Latched indirect high byte
    //------------------------------------------//---------------------------------------
    // Inputs and outputs                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [A-1:0] i_next_pc,             // External next PC (for compatibility)
    input  wire  [7:0]   i_read_data,           // Data bus byte (JMP abs/ind and BRK load PC from it)
    output logic [A-1:0] o_pc                   // Current program counter
);

    //-----------------------------------------------------------------------------------
    // PC next-value computation
    //-----------------------------------------------------------------------------------
    logic [A-1:0] w_pc_next;                    // Computed next PC value
    logic [A-1:0] r_branch_target;               // Final target held across page-fix cycle
    localparam [A-1:0] PC_ONE = 1;
    localparam [A-1:0] RESET_VECTOR = 16'hFFFC;
    logic         w_unused;                     // Sink for unused input ports

    // Sink unused input ports to silence UNUSED lint (no functional effect)
    assign w_unused = &{1'b0, i_next_pc};

    always_comb begin : PC_NEXT_COMPUTE
        // Default: increment PC by 1
        w_pc_next = o_pc + PC_ONE;

        case (i_ctrl_state)
            5'd5:  begin
                if      (i_is_jump)   w_pc_next = i_eff_addr_final;  // Jump execute
                else if (i_is_branch) w_pc_next = i_branch_taken
                                                ? {o_pc[A-1:8], i_branch_target[7:0]} : o_pc;
            end
            5'd6:  begin
                if (i_is_branch) w_pc_next = r_branch_target;
            end
            5'd4:  w_pc_next = {i_read_data, i_op_lo};  // JMP abs: high byte arrives now
            5'd9:  w_pc_next = i_eff_addr_final;  // JSR target
            5'd17: w_pc_next = {i_read_data, i_op_lo};  // BRK: vector high byte arrives now
            5'd12: w_pc_next = i_is_rts ? (i_pc_return + PC_ONE) : i_pc_return;  // RTS adds 1; RTI uses exact return
            5'd18, 5'd22: w_pc_next = {i_op_hi, i_op_lo};  // Vector/indirect read
            5'd26: w_pc_next = {i_read_data, i_ind_lo};    // JMP (ind): target high byte arrives now
            5'd27: w_pc_next = {i_ind_hi, i_ind_lo};       // Indirect jump pointer
            default: w_pc_next = o_pc + PC_ONE;
        endcase
    end : PC_NEXT_COMPUTE

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PC_REG
        if (!i_rst_n) begin
            o_pc <= RESET_VECTOR;
            r_branch_target <= '0;
        end else begin
            if (i_load)
                o_pc <= w_pc_next;
            else if (i_inc)
                o_pc <= o_pc + PC_ONE;
            if (i_load && (i_ctrl_state == 5'd5) && i_is_branch)
                r_branch_target <= i_branch_target;
        end
    end : PC_REG

endmodule : mos_6502_program_counter
`default_nettype wire
