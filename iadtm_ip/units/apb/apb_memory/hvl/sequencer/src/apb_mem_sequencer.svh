// Author: Kyle D. Gilsdorf
class apb_mem_sequencer extends uvm_sequencer #(apb_mem_seq_item);
  `uvm_component_utils(apb_mem_sequencer)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass