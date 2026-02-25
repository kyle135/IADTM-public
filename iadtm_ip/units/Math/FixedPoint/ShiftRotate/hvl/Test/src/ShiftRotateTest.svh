`ifndef __SHIFTROTATETEST__SVH
    `define __SHIFTROTATETEST__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : ShiftRotateTest                                               ║
// ║ Description : UVM test for the ShiftRotate verification environment.        ║
// ║               Creates the configuration, publishes it, then runs two        ║
// ║               sequences back-to-back:                                       ║
// ║                 1. ShiftRotateDirectedSequence — boundary vectors.          ║
// ║                 2. ShiftRotateRandomSequence   — random vectors.            ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class ShiftRotateTest extends uvm_test;
    typedef ShiftRotateTest this_type_t;
    `uvm_component_utils(ShiftRotateTest)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    ShiftRotateEnvironment env;
    ShiftRotateConfig      cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ShiftRotateTest", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create and publish configuration
        cfg = ShiftRotateConfig::type_id::create("cfg");
        cfg.DUT       = "ShiftRotate";
        cfg.D         = 32;
        cfg.S         = 5;
        cfg.num_tests = 1000;

        uvm_config_db#(ShiftRotateConfig)::set(this, "*", "ShiftRotateConfig", cfg);

        env = ShiftRotateEnvironment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        ShiftRotateDirectedSequence dseq;
        ShiftRotateRandomSequence   rseq;

        phase.raise_objection(this);

        // ── Phase 1: Directed boundary / corner-case vectors ────
        `uvm_info("ShiftRotateTest", "Starting directed sequence (boundary tests)", UVM_LOW)
        dseq = ShiftRotateDirectedSequence::type_id::create("dseq");
        dseq.start(env.agt.sqr);

        // ── Phase 2: Random vectors ─────────────────────────────
        `uvm_info("ShiftRotateTest", $sformatf("Starting random sequence (%0d vectors)", cfg.num_tests), UVM_LOW)
        rseq = ShiftRotateRandomSequence::type_id::create("rseq");
        rseq.num_tests = cfg.num_tests;
        rseq.start(env.agt.sqr);

        #100ns;
        phase.drop_objection(this);
    endtask : run_phase

endclass : ShiftRotateTest
`endif // __SHIFTROTATETEST__SVH
