`ifndef __COMPARETEST__SVH
    `define __COMPARETEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM test that runs directed and random sequences against
//              the compare DUT.
//-----------------------------------------------------------------------------
class compare_test extends uvm_test;
    typedef compare_test this_type_t;
    `uvm_component_utils(compare_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    compare_config      cfg;
    compare_environment env;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create and configure
        cfg = compare_config::type_id::create("cfg");
        cfg.DUT       = "compare";
        cfg.D         = 32;
        cfg.num_tests = 1000;

        // Publish configuration
        uvm_config_db#(compare_config)::set(this, "*", "compare_config", cfg);

        // Create environment
        env = compare_environment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        CompareDirectedSequence directed_seq;
        CompareRandomSequence   random_seq;

        phase.raise_objection(this);
        `uvm_info(get_name(), "Starting compare Test", UVM_LOW)

        // Phase 1: Directed tests
        `uvm_info(get_name(), "Running Directed Sequence...", UVM_LOW)
        directed_seq = CompareDirectedSequence::type_id::create("directed_seq");
        directed_seq.start(env.agt.sqr);

        // Phase 2: Random tests
        `uvm_info(get_name(), "Running Random Sequence...", UVM_LOW)
        random_seq = CompareRandomSequence::type_id::create("random_seq");
        random_seq.num_tests = cfg.num_tests;
        random_seq.start(env.agt.sqr);

        `uvm_info(get_name(), "compare Test Complete", UVM_LOW)
        phase.drop_objection(this);
    endtask : run_phase

endclass : compare_test
`endif // __COMPARETEST__SVH
