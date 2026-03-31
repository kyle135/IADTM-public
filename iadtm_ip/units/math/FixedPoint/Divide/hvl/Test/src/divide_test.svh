`ifndef __DIVIDETEST__SVH
    `define __DIVIDETEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM test that runs directed and random sequences against
//              the divide DUT.
//-----------------------------------------------------------------------------
class divide_test extends uvm_test;
    typedef divide_test this_type_t;
    `uvm_component_utils(divide_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    divide_config      cfg;
    divide_environment env;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create and configure
        cfg = divide_config::type_id::create("cfg");
        cfg.DUT       = "divide";
        cfg.D         = 32;
        cfg.R         = 64;
        cfg.num_tests = 1000;

        // Publish configuration
        uvm_config_db#(divide_config)::set(this, "*", "divide_config", cfg);

        // Create environment
        env = divide_environment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        DivideDirectedSequence directed_seq;
        DivideRandomSequence   random_seq;

        phase.raise_objection(this);
        `uvm_info(get_name(), "Starting divide Test", UVM_LOW)

        // Phase 1: Directed tests
        `uvm_info(get_name(), "Running Directed Sequence...", UVM_LOW)
        directed_seq = DivideDirectedSequence::type_id::create("directed_seq");
        directed_seq.start(env.agt.sqr);

        // Phase 2: Random tests
        `uvm_info(get_name(), "Running Random Sequence...", UVM_LOW)
        random_seq = DivideRandomSequence::type_id::create("random_seq");
        random_seq.num_tests = cfg.num_tests;
        random_seq.start(env.agt.sqr);

        `uvm_info(get_name(), "divide Test Complete", UVM_LOW)
        phase.drop_objection(this);
    endtask : run_phase

endclass : divide_test
`endif // __DIVIDETEST__SVH
