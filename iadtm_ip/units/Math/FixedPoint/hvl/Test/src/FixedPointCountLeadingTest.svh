`ifndef __FIXEDPOINTCOUNTLEADINGTEST__SVH
    `define __FIXEDPOINTCOUNTLEADINGTEST__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointCountLeadingTest                                    ║
// ║ Description : UVM test for the FixedPointCountLeading verification env.     ║
// ║               Creates the configuration, publishes it, then runs two        ║
// ║               sequences back-to-back:                                       ║
// ║                 1. FixedPointCountLeadingDirectedSequence — boundary         ║
// ║                    vectors.                                                 ║
// ║                 2. FixedPointCountLeadingRandomSequence   — random vectors.  ║
// ║               Both sequences exercise FixedPointCountLeadingZeros and       ║
// ║               FixedPointCountLeadingOnes simultaneously (they share the     ║
// ║               same stimulus interface).                                     ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class FixedPointCountLeadingTest extends uvm_test;
    typedef FixedPointCountLeadingTest this_type_t;
    `uvm_component_utils(FixedPointCountLeadingTest)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FixedPointCountLeadingEnvironment env;
    FixedPointCountLeadingConfig      cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FixedPointCountLeadingTest", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create and publish configuration (no parent — standalone object)
        cfg = FixedPointCountLeadingConfig::type_id::create("cfg");
        cfg.DUT       = "FixedPointCountLeading";
        cfg.D         = 32;
        cfg.C         = 5;
        cfg.num_tests = 1000;

        uvm_config_db#(FixedPointCountLeadingConfig)::set(this, "*", "FixedPointCountLeadingConfig", cfg);

        env = FixedPointCountLeadingEnvironment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        FixedPointCountLeadingDirectedSequence dseq;
        FixedPointCountLeadingRandomSequence   rseq;

        phase.raise_objection(this);

        // ── Phase 1: Directed boundary / corner-case vectors ────
        `uvm_info("FixedPointCountLeadingTest", "Starting directed sequence (boundary tests)", UVM_LOW)
        dseq = FixedPointCountLeadingDirectedSequence::type_id::create("dseq");
        dseq.start(env.agt.sqr);

        // ── Phase 2: Random vectors ─────────────────────────────
        `uvm_info("FixedPointCountLeadingTest", $sformatf("Starting random sequence (%0d vectors)", cfg.num_tests), UVM_LOW)
        rseq = FixedPointCountLeadingRandomSequence::type_id::create("rseq");
        rseq.num_tests = cfg.num_tests;
        rseq.start(env.agt.sqr);

        #100ns;
        phase.drop_objection(this);
    endtask : run_phase

endclass : FixedPointCountLeadingTest
`endif // __FIXEDPOINTCOUNTLEADINGTEST__SVH
