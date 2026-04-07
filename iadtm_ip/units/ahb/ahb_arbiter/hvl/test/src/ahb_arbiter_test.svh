//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  UVM tests for ahb_arbiter.
//-----------------------------------------------------------------------------
`ifndef __AHB_ARBITER_TEST__SVH
`define __AHB_ARBITER_TEST__SVH

class ahb_arbiter_base_test extends uvm_test;
    `uvm_component_utils(ahb_arbiter_base_test)

    ahb_arbiter_environment env;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = ahb_arbiter_environment::type_id::create("env", this);
    endfunction : build_phase

endclass : ahb_arbiter_base_test

class ahb_arbiter_smoke_test extends ahb_arbiter_base_test;
    `uvm_component_utils(ahb_arbiter_smoke_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    task run_phase(uvm_phase phase);
        ahb_arbiter_base_sequence seq;
        phase.raise_objection(this);
        seq = ahb_arbiter_base_sequence::type_id::create("seq");
        seq.num_transfers = 32;
        seq.start(env.agent.sequencer);
        phase.drop_objection(this);
    endtask : run_phase
endclass : ahb_arbiter_smoke_test

class ahb_arbiter_fairness_test extends ahb_arbiter_base_test;
    `uvm_component_utils(ahb_arbiter_fairness_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    task run_phase(uvm_phase phase);
        ahb_arbiter_fairness_sequence seq;
        phase.raise_objection(this);
        seq = ahb_arbiter_fairness_sequence::type_id::create("seq");
        seq.start(env.agent.sequencer);
        phase.drop_objection(this);
    endtask : run_phase
endclass : ahb_arbiter_fairness_test

class ahb_arbiter_backpressure_test extends ahb_arbiter_base_test;
    `uvm_component_utils(ahb_arbiter_backpressure_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    task run_phase(uvm_phase phase);
        ahb_arbiter_backpressure_sequence seq;
        phase.raise_objection(this);
        seq = ahb_arbiter_backpressure_sequence::type_id::create("seq");
        seq.start(env.agent.sequencer);
        phase.drop_objection(this);
    endtask : run_phase
endclass : ahb_arbiter_backpressure_test

`endif // __AHB_ARBITER_TEST__SVH
