`ifndef __FIXEDPOINTADDSUBTRACTTEST__SVH
    `define __FIXEDPOINTADDSUBTRACTTEST__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointAddSubtractTest                                     ║
// ║ Description : UVM test for the FixedPointAddSubtract verification env.      ║
// ║               Creates the configuration, publishes it, then runs two        ║
// ║               sequences back-to-back:                                       ║
// ║                 1. FixedPointAddSubtractDirectedSequence — boundary vectors.║
// ║                 2. FixedPointAddSubtractRandomSequence   — random vectors.  ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class FixedPointAddSubtractTest extends uvm_test;
    typedef FixedPointAddSubtractTest this_type_t;
    `uvm_component_utils(FixedPointAddSubtractTest)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FixedPointAddSubtractEnvironment env;
    FixedPointAddSubtractConfig      cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FixedPointAddSubtractTest", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create and publish configuration (no parent — standalone object)
        cfg = FixedPointAddSubtractConfig::type_id::create("cfg");
        cfg.DUT       = "FixedPointAddSubtract";
        cfg.D         = 32;
        cfg.num_tests = 1000;

        uvm_config_db#(FixedPointAddSubtractConfig)::set(this, "*", "FixedPointAddSubtractConfig", cfg);

        env = FixedPointAddSubtractEnvironment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        FixedPointAddSubtractDirectedSequence dseq;
        FixedPointAddSubtractRandomSequence   rseq;

        phase.raise_objection(this);

        // ── Phase 1: Directed boundary / corner-case vectors ────
        `uvm_info("FixedPointAddSubtractTest", "Starting directed sequence (boundary tests)", UVM_LOW)
        dseq = FixedPointAddSubtractDirectedSequence::type_id::create("dseq");
        dseq.start(env.agt.sqr);

        // ── Phase 2: Random vectors ─────────────────────────────
        `uvm_info("FixedPointAddSubtractTest", $sformatf("Starting random sequence (%0d vectors)", cfg.num_tests), UVM_LOW)
        rseq = FixedPointAddSubtractRandomSequence::type_id::create("rseq");
        rseq.num_tests = cfg.num_tests;
        rseq.start(env.agt.sqr);

        #100ns;
        phase.drop_objection(this);
    endtask : run_phase

endclass : FixedPointAddSubtractTest
`endif // __FIXEDPOINTADDSUBTRACTTEST__SVH
