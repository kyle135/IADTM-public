//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  MIPS32_1_Sequence
// Description:  UVM master Sequence for MIPS32_1. Runs all sub-sequences
//               in order: ALU arithmetic, branches, load/store, random.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE__SVH
    `define __MIPS32_1_SEQUENCE__SVH

`include "MIPS32_1_Sequence_ALU.svh"
`include "MIPS32_1_Sequence_Branch.svh"
`include "MIPS32_1_Sequence_LoadStore.svh"
`include "MIPS32_1_Sequence_Random.svh"

class MIPS32_1_Sequence extends uvm_sequence #(MIPS32_1_SequenceItem);
    typedef MIPS32_1_Sequence this_type_t;
    `uvm_object_utils(MIPS32_1_Sequence)

    //-------------------------------------------------------------------------
    // Sub-sequences
    //-------------------------------------------------------------------------
    MIPS32_1_Sequence_ALU       alu_seq;
    MIPS32_1_Sequence_Branch    branch_seq;
    MIPS32_1_Sequence_LoadStore ls_seq;
    MIPS32_1_Sequence_Random    rand_seq;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "MIPS32_1_Sequence");
        super.new(name);
    endfunction : new

    task body();
    begin
        super.body();

        `uvm_info("MIPS32_1_Sequence", "Starting ALU sub-sequence", UVM_MEDIUM)
        alu_seq = MIPS32_1_Sequence_ALU::type_id::create("alu_seq");
        alu_seq.start(m_sequencer);

        `uvm_info("MIPS32_1_Sequence", "Starting Branch sub-sequence", UVM_MEDIUM)
        branch_seq = MIPS32_1_Sequence_Branch::type_id::create("branch_seq");
        branch_seq.start(m_sequencer);

        `uvm_info("MIPS32_1_Sequence", "Starting LoadStore sub-sequence", UVM_MEDIUM)
        ls_seq = MIPS32_1_Sequence_LoadStore::type_id::create("ls_seq");
        ls_seq.start(m_sequencer);

        `uvm_info("MIPS32_1_Sequence", "Starting Random sub-sequence", UVM_MEDIUM)
        rand_seq = MIPS32_1_Sequence_Random::type_id::create("rand_seq");
        rand_seq.start(m_sequencer);
    end
    endtask : body

endclass : MIPS32_1_Sequence
`endif // __MIPS32_1_SEQUENCE__SVH
