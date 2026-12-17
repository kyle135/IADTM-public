// Author: Kyle D. Gilsdorf
class apb_mem_env extends uvm_env;
  `uvm_component_utils(apb_mem_env)
  apb_mem_agent agent;
  apb_mem_scoreboard scoreboard;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    agent = apb_mem_agent::type_id::create("agent", this);
    scoreboard = apb_mem_scoreboard::type_id::create("scoreboard", this);
  endfunction
endclass
