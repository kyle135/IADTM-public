`ifndef __COUNTLEADINGTEST__SVH
    `define __COUNTLEADINGTEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM test for the CountLeading verification environment.
//              Runs two sequences back-to-back:
//                1. CountLeadingDirectedSequence — 15 hand-picked boundary
//                   vectors.
//                2. CountLeadingRandomSequence   — cfg.num_tests random
//                   vectors.
//              Both sequences exercise CountLeadingZeros and
//              CountLeadingOnes simultaneously (they share the same
//              stimulus interface).
//-----------------------------------------------------------------------------
class CountLeadingTest extends uvm_test;
    typedef CountLeadingTest this_type_t;
    `uvm_component_utils(CountLeadingTest)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    CountLeadingEnvironment env;
    CountLeadingConfig      cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "CountLeadingTest", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(CountLeadingConfig)::get(this, "", "CountLeadingConfig", cfg))
            `uvm_fatal("CountLeadingTest", {"Configuration must be set for ", get_full_name(), ".cfg"})
        env = CountLeadingEnvironment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        CountLeadingDirectedSequence dseq;
        CountLeadingRandomSequence   rseq;

        phase.raise_objection(this);

        // ── Phase 1: Directed boundary / corner-case vectors ────
        `uvm_info("CountLeadingTest", "Starting directed sequence (boundary tests)", UVM_LOW)
        dseq = CountLeadingDirectedSequence::type_id::create("dseq");
        dseq.start(env.agt.sqr);

        // ── Phase 2: Random vectors ─────────────────────────────
        `uvm_info("CountLeadingTest", $sformatf("Starting random sequence (%0d vectors)", cfg.num_tests), UVM_LOW)
        rseq = CountLeadingRandomSequence::type_id::create("rseq");
        rseq.num_tests = cfg.num_tests;
        rseq.start(env.agt.sqr);

        #100ns;
        phase.drop_objection(this);
    endtask : run_phase

endclass : CountLeadingTest
`endif // __COUNTLEADINGTEST__SVH
