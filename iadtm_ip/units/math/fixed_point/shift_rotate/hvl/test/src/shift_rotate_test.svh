`ifndef __SHIFTROTATETEST__SVH
    `define __SHIFTROTATETEST__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_test                                               ║
// ║ Description : UVM test for the shift_rotate verification environment.        ║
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
class shift_rotate_test extends uvm_test;
    typedef shift_rotate_test this_type_t;
    `uvm_component_utils(shift_rotate_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    shift_rotate_environment env;
    shift_rotate_config      cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "shift_rotate_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create and publish configuration
        cfg = shift_rotate_config::type_id::create("cfg");
        cfg.DUT       = "shift_rotate";
        cfg.D         = 32;
        cfg.S         = 5;
        cfg.num_tests = 1000;

        uvm_config_db#(shift_rotate_config)::set(this, "*", "shift_rotate_config", cfg);

        env = shift_rotate_environment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        ShiftRotateDirectedSequence dseq;
        ShiftRotateRandomSequence   rseq;

        phase.raise_objection(this);

        // ── Phase 1: Directed boundary / corner-case vectors ────
        `uvm_info("shift_rotate_test", "Starting directed sequence (boundary tests)", UVM_LOW)
        dseq = ShiftRotateDirectedSequence::type_id::create("dseq");
        dseq.start(env.agt.sqr);

        // ── Phase 2: Random vectors ─────────────────────────────
        `uvm_info("shift_rotate_test", $sformatf("Starting random sequence (%0d vectors)", cfg.num_tests), UVM_LOW)
        rseq = ShiftRotateRandomSequence::type_id::create("rseq");
        rseq.num_tests = cfg.num_tests;
        rseq.start(env.agt.sqr);

        #100ns;
        phase.drop_objection(this);
    endtask : run_phase

endclass : shift_rotate_test
`endif // __SHIFTROTATETEST__SVH
