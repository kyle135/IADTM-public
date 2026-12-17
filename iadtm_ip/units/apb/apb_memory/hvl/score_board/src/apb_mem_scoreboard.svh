// Author: Kyle D. Gilsdorf
class apb_mem_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(apb_mem_scoreboard)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  // Implement analysis_imp and checking logic here
endclass