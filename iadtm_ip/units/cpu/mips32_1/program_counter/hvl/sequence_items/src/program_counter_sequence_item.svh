//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_sequence_item
// Description:  UVM Sequence Item for program_counter verification: one cycle of
//               inputs, the program counter they start from, and the outputs (the
//               program counter the next edge loads and the combinational branch
//               target).
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_SEQUENCEITEM__SVH
    `define __PROGRAM_COUNTER_SEQUENCEITEM__SVH
import mips32_1_hdl_pkg::*;
class program_counter_sequence_item extends uvm_sequence_item;
    typedef program_counter_sequence_item this_type_t;

    parameter integer A = 32;

    //-------------------------------------------------------------------------
    // Inputs (randomized)
    //-------------------------------------------------------------------------
    rand logic [A-1:0] instruction;         // RD-stage instruction
    rand logic [A-1:0] branch_pc;           // Fetch PC travelling with it
    rand logic         jump;                // RD-stage jump
    rand logic         redirect_fire;       // Redirect to redirect_target
    rand logic [A-1:0] redirect_target;     // Redirect target
    rand logic [A-1:0] jump_target;         // Register jump target (JR/JALR)
    rand logic         stall;               // Hold the PC
    rand logic         exception_taken;     // Exception entry / ERET
    rand logic [A-1:0] exception_vector;    // Its target
    //-------------------------------------------------------------------------
    // Sampled state and outputs
    //-------------------------------------------------------------------------
    logic [A-1:0] pc;                       // Program counter during this cycle
    logic [A-1:0] pc_out;                   // Program counter the next edge loads
    logic [A-1:0] branch_target;            // Branch/jump target for these inputs

    `uvm_object_utils_begin(program_counter_sequence_item)
        `uvm_field_int(instruction,      UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(branch_pc,        UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(jump,             UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(redirect_fire,    UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(redirect_target,  UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(jump_target,      UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(stall,            UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(exception_taken,  UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(exception_vector, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(pc,               UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(pc_out,           UVM_ALL_ON)
        `uvm_field_int(branch_target,    UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constraints: a mix of every case, word-aligned addresses, and the two
    // jump kinds (J/JAL take their target from the instruction, others from
    // jump_target).
    //-------------------------------------------------------------------------
    constraint c_mix {
        stall           dist {1'b0 := 7, 1'b1 := 3};
        redirect_fire   dist {1'b0 := 8, 1'b1 := 2};
        exception_taken dist {1'b0 := 9, 1'b1 := 1};
        jump            dist {1'b0 := 1, 1'b1 := 1};
        if (jump) instruction[31:26] dist {J_OP := 1, JAL_OP := 1, SPECIAL_OP := 1};
    }
    constraint c_aligned {
        branch_pc[1:0]        == 2'b00;
        redirect_target[1:0]  == 2'b00;
        jump_target[1:0]      == 2'b00;
        exception_vector[1:0] == 2'b00;
    }

    function new(string name = "program_counter_sequence_item");
        super.new(name);
    endfunction : new

    virtual function string convert2string();
        return $sformatf({"pc=%08h instr=%08h branch_pc=%08h jump=%0b redirect=%0b->%08h ",
                          "jump_target=%08h stall=%0b exception=%0b->%08h | pc_out=%08h branch_target=%08h"},
                         pc, instruction, branch_pc, jump, redirect_fire, redirect_target,
                         jump_target, stall, exception_taken, exception_vector, pc_out, branch_target);
    endfunction : convert2string

endclass : program_counter_sequence_item
`endif // __PROGRAM_COUNTER_SEQUENCEITEM__SVH
