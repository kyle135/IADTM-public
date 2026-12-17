// Author: Kyle D. Gilsdorf
class apb_mem_test extends uvm_test;
  `uvm_component_utils(apb_mem_test)
  apb_mem_env env;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env = apb_mem_env::type_id::create("env", this);
  endfunction

  task run_phase(uvm_phase phase);
    apb_mem_sequence seq = apb_mem_sequence::type_id::create("seq");
    seq.start(env.agent.sequencer);
  endtask
endclass : apb_mem_test