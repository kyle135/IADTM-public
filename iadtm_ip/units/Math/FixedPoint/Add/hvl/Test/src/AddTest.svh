`ifndef __ADDTEST__SVH
    `define __ADDTEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM test for the adder verification environment.
//              Runs two sequences back-to-back:
//                1. AddDirectedSequence  — 20 hand-picked boundary vectors.
//                2. AddRandomSequence    — cfg.num_tests random vectors.
//              Both sequences exercise all 7 adder architectures
//              simultaneously (they share the same stimulus interface).
//-----------------------------------------------------------------------------
class AddTest extends uvm_test;
    typedef AddTest this_type_t;
    `uvm_component_utils(AddTest)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    AddEnvironment env;
    AddConfig      cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AddTest", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(AddConfig)::get(this, "", "cfg", cfg))
            `uvm_fatal("AddTest", {"Configuration must be set for ", get_full_name(), ".cfg"})
        env = AddEnvironment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        AddDirectedSequence dseq;
        AddRandomSequence   rseq;

        phase.raise_objection(this);

        // ── Phase 1: Directed boundary / corner-case vectors ────
        `uvm_info("AddTest", "Starting directed sequence (boundary tests)", UVM_LOW)
        dseq = AddDirectedSequence::type_id::create("dseq");
        dseq.start(env.agt.sqr);

        // ── Phase 2: Random vectors ─────────────────────────────
        `uvm_info("AddTest", $sformatf("Starting random sequence (%0d vectors)", cfg.num_tests), UVM_LOW)
        rseq = AddRandomSequence::type_id::create("rseq");
        rseq.num_tests = cfg.num_tests;
        rseq.start(env.agt.sqr);

        #100ns;
        phase.drop_objection(this);
    endtask : run_phase

endclass : AddTest
`endif // __ADDTEST__SVH
