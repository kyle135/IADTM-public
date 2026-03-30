`ifndef __COUNTLEADINGTEST__SVH
    `define __COUNTLEADINGTEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM test for the count_leading verification environment.
//              Runs two sequences back-to-back:
//                1. CountLeadingDirectedSequence — 15 hand-picked boundary
//                   vectors.
//                2. CountLeadingRandomSequence   — cfg.num_tests random
//                   vectors.
//              Both sequences exercise count_leading_zeros and
//              count_leading_ones simultaneously (they share the same
//              stimulus interface).
//-----------------------------------------------------------------------------
class count_leading_test extends uvm_test;
    typedef count_leading_test this_type_t;
    `uvm_component_utils(count_leading_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    count_leading_environment env;
    count_leading_config      cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "count_leading_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(count_leading_config)::get(this, "", "count_leading_config", cfg))
            `uvm_fatal("count_leading_test", {"Configuration must be set for ", get_full_name(), ".cfg"})
        env = count_leading_environment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        CountLeadingDirectedSequence dseq;
        CountLeadingRandomSequence   rseq;

        phase.raise_objection(this);

        // ── Phase 1: Directed boundary / corner-case vectors ────
        `uvm_info("count_leading_test", "Starting directed sequence (boundary tests)", UVM_LOW)
        dseq = CountLeadingDirectedSequence::type_id::create("dseq");
        dseq.start(env.agt.sqr);

        // ── Phase 2: Random vectors ─────────────────────────────
        `uvm_info("count_leading_test", $sformatf("Starting random sequence (%0d vectors)", cfg.num_tests), UVM_LOW)
        rseq = CountLeadingRandomSequence::type_id::create("rseq");
        rseq.num_tests = cfg.num_tests;
        rseq.start(env.agt.sqr);

        #100ns;
        phase.drop_objection(this);
    endtask : run_phase

endclass : count_leading_test
`endif // __COUNTLEADINGTEST__SVH
