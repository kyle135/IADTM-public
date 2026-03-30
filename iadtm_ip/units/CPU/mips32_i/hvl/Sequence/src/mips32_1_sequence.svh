//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence
// Description:  UVM master Sequence for mips32_1. Runs all sub-sequences
//               in order: alu arithmetic, branches, load/store, random.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE__SVH
    `define __MIPS32_1_SEQUENCE__SVH

`include "mips32_1_sequence_alu.svh"
`include "mips32_1_sequence_branch.svh"
`include "mips32_1_sequence_load_store.svh"
`include "mips32_1_sequence_random.svh"

class mips32_1_sequence extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence this_type_t;
    `uvm_object_utils(mips32_1_sequence)

    //-------------------------------------------------------------------------
    // Sub-sequences
    //-------------------------------------------------------------------------
    mips32_1_sequence_alu       alu_seq;
    mips32_1_sequence_branch    branch_seq;
    mips32_1_sequence_load_store ls_seq;
    mips32_1_sequence_random    rand_seq;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence");
        super.new(name);
    endfunction : new

    task body();
    begin
        super.body();

        `uvm_info("mips32_1_sequence", "Starting alu sub-sequence", UVM_MEDIUM)
        alu_seq = mips32_1_sequence_alu::type_id::create("alu_seq");
        alu_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting branch sub-sequence", UVM_MEDIUM)
        branch_seq = mips32_1_sequence_branch::type_id::create("branch_seq");
        branch_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting LoadStore sub-sequence", UVM_MEDIUM)
        ls_seq = mips32_1_sequence_load_store::type_id::create("ls_seq");
        ls_seq.start(m_sequencer);

        `uvm_info("mips32_1_sequence", "Starting Random sub-sequence", UVM_MEDIUM)
        rand_seq = mips32_1_sequence_random::type_id::create("rand_seq");
        rand_seq.start(m_sequencer);
    end
    endtask : body

endclass : mips32_1_sequence
`endif // __MIPS32_1_SEQUENCE__SVH
