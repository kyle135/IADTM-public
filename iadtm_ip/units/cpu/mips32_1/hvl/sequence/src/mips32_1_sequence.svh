//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence
// Description:  UVM master Sequence for mips32_1. Runs all sub-sequences in
//               order, providing comprehensive coverage of the MIPS32 ISA.
//
//               Sub-sequence execution order:
//                 1. alu          — R-type / I-type arithmetic & logic
//                 2. branch       — BEQ, BNE, J, JAL (basic control flow)
//                 3. load_store   — LW/SW/LB/LBU/LH/LHU/SB/SH
//                 4. muldiv       — MULT/MULTU/MUL/DIV/DIVU/MADD/MADDU/
//                                   MSUB/MSUBU + MFHI/MFLO/MTHI/MTLO
//                 5. shift_var    — SLLV/SRLV/SRAV (variable-amount shifts)
//                 6. branch_ext   — BGEZ/BGTZ/BLEZ/BLTZ/BGEZAL/BLTZAL/
//                                   JALR/JR (extended control flow)
//                 7. move         — MOVZ/MOVN/CLO/CLZ/ADDI
//                 8. coprocessor  — MFC0/MTC0/MFC1/MTC1/CFC1/CTC1
//                 9. exception    — SYSCALL/BREAK (synchronous exceptions)
//                10. random       — randomised stress program
//                11. r2           — MIPS32 Release 2 instructions (FEAT-051 step 2)
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE__SVH
    `define __MIPS32_1_SEQUENCE__SVH

`include "mips32_1_sequence_alu.svh"
`include "mips32_1_sequence_branch.svh"
`include "mips32_1_sequence_load_store.svh"
`include "mips32_1_sequence_muldiv.svh"
`include "mips32_1_sequence_shift_var.svh"
`include "mips32_1_sequence_branch_ext.svh"
`include "mips32_1_sequence_move.svh"
`include "mips32_1_sequence_coprocessor.svh"
`include "mips32_1_sequence_exception.svh"
`include "mips32_1_sequence_opcode_sweep.svh"
`include "mips32_1_sequence_random.svh"
`include "mips32_1_sequence_r2.svh"

class mips32_1_sequence extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence this_type_t;
    `uvm_object_utils(mips32_1_sequence)

    //-------------------------------------------------------------------------
    // Sub-sequences
    //-------------------------------------------------------------------------
    mips32_1_sequence_alu        alu_seq;
    mips32_1_sequence_branch     branch_seq;
    mips32_1_sequence_load_store ls_seq;
    mips32_1_sequence_muldiv     muldiv_seq;
    mips32_1_sequence_shift_var  shift_var_seq;
    mips32_1_sequence_branch_ext branch_ext_seq;
    mips32_1_sequence_move       move_seq;
    mips32_1_sequence_coprocessor cop_seq;
    mips32_1_sequence_exception  exc_seq;
    mips32_1_sequence_opcode_sweep opcode_sweep_seq;
    mips32_1_sequence_random     rand_seq;
    mips32_1_sequence_r2         r2_seq;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence");
        super.new(name);
    endfunction : new

    task body();
    begin
        `uvm_info("mips32_1_sequence", "Starting alu sub-sequence", UVM_MEDIUM)
        alu_seq = mips32_1_sequence_alu::type_id::create("alu_seq");
        alu_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting branch sub-sequence", UVM_MEDIUM)
        branch_seq = mips32_1_sequence_branch::type_id::create("branch_seq");
        branch_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting LoadStore sub-sequence", UVM_MEDIUM)
        ls_seq = mips32_1_sequence_load_store::type_id::create("ls_seq");
        ls_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting MulDiv sub-sequence", UVM_MEDIUM)
        muldiv_seq = mips32_1_sequence_muldiv::type_id::create("muldiv_seq");
        muldiv_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting ShiftVar sub-sequence", UVM_MEDIUM)
        shift_var_seq = mips32_1_sequence_shift_var::type_id::create("shift_var_seq");
        shift_var_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting BranchExt sub-sequence", UVM_MEDIUM)
        branch_ext_seq = mips32_1_sequence_branch_ext::type_id::create("branch_ext_seq");
        branch_ext_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting Move sub-sequence", UVM_MEDIUM)
        move_seq = mips32_1_sequence_move::type_id::create("move_seq");
        move_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting Coprocessor sub-sequence", UVM_MEDIUM)
        cop_seq = mips32_1_sequence_coprocessor::type_id::create("cop_seq");
        cop_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting Exception sub-sequence", UVM_MEDIUM)
        exc_seq = mips32_1_sequence_exception::type_id::create("exc_seq");
        exc_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting OpcodeSweep sub-sequence", UVM_MEDIUM)
        opcode_sweep_seq = mips32_1_sequence_opcode_sweep::type_id::create("opcode_sweep_seq");
        opcode_sweep_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting Random sub-sequence", UVM_MEDIUM)
        rand_seq = mips32_1_sequence_random::type_id::create("rand_seq");
        rand_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting R2 sub-sequence", UVM_MEDIUM)
        r2_seq = mips32_1_sequence_r2::type_id::create("r2_seq");
        r2_seq.start(m_sequencer);
    end
    endtask : body

endclass : mips32_1_sequence
`endif // __MIPS32_1_SEQUENCE__SVH
